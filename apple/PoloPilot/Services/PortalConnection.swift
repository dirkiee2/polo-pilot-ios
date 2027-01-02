import BackgroundTasks
import Foundation
import Observation
import PoloCore

/// Haalt nieuwe bestanden van het EU Data Act-portaal. De sessie duurt hooguit een uur. Vulde je je inloggegevens in
/// de app in, dan logt hij daarna zelf weer in; anders log je op de pagina van Volkswagen in.
/// Het chassisnummer is alleen tijdens het ophalen in het geheugen.
@MainActor
@Observable
final class PortalConnection {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    /// Waar de sessie en de inloggegevens staan. In tests een geheugen in plaats van de sleutelhanger.
    struct Vault {
        var load: @MainActor () -> Data? = { Keychain.load(.volkswagen) }
        var save: @MainActor (Data?) -> Void = { Keychain.save($0, as: .volkswagen) }
        var loadLogin: @MainActor () -> Data? = { Keychain.load(.volkswagenLogin) }
        var saveLogin: @MainActor (Data?) -> Void = { Keychain.save($0, as: .volkswagenLogin) }
        var hasLogin: @MainActor () -> Bool = { Keychain.exists(.volkswagenLogin) }
    }

    /// Waarom de app niet meer vanzelf inlogt. Blijft na een herstart staan.
    enum AccountProblem: String {
        case rejected, needsUser

        var text: String {
            switch self {
            case .rejected: "Volkswagen accepteert je e-mailadres of wachtwoord niet. Vul ze opnieuw in."
            case .needsUser: "Volkswagen vraagt iets wat de app niet voor je kan doen, zoals een code. Log één keer in op de website."
            }
        }
    }

    struct Update: Equatable {
        var result: PortalImport.Result
        /// `nil` als er niets in stond om over te nemen.
        var outcome: TripController.PortalOutcome?
        var news = CarData.News(odometer: false, fuel: false)
    }

    private enum Problem: Error { case signedOut, tooMany(TimeInterval?), missing, unavailable }

    private(set) var session: PortalSession?
    /// Of er inloggegevens in de sleutelhanger staan. Ze worden pas gelezen om in te loggen.
    private(set) var hasLogin = false
    private(set) var account: AccountProblem? { didSet { defaults.set(account?.rawValue, forKey: "portalAccount") } }
    private(set) var isBusy = false
    private(set) var message: String?
    /// Wanneer het portaal voor het laatst antwoordde, en tot welk bestand alles is ingelezen.
    private(set) var lastChecked: Date? { didSet { defaults.set(lastChecked, forKey: "portalChecked") } }
    private var lastFile: String? { didSet { defaults.set(lastFile, forKey: "portalFile") } }
    /// Blijft na het uitloggen door Volkswagen staan, om te zien hoe lang een sessie werkt.
    private(set) var endedSession: DateInterval?
    private var blockedUntil: Date?
    /// Begin van de laatste poging, ook een mislukte.
    private var lastTry: Date?
    /// Einde van de rit waarvan de meting van aankomst nog niet binnen is. Blijft na een herstart staan.
    private var tripEnd: Date? { didSet { defaults.set(tripEnd, forKey: "portalTripEnd") } }
    private var isResaved = false
    /// Storingen bij het inloggen op rij, en vanaf wanneer de app het vanzelf weer probeert.
    private var failures = 0 { didSet { defaults.set(failures, forKey: "portalLoginFailures") } }
    private var loginWait: Date? { didSet { defaults.set(loginWait, forKey: "portalLoginWait") } }
    /// Verandert bij zelf in- en uitloggen. Wat dan nog onderweg was, telt niet meer.
    private var generation = 0

    var isConnected: Bool { session != nil || hasLogin }

    nonisolated static let taskID = "nl.polopilot.app.volkswagen"
    /// Vraagt iOS om de app rond dit moment even wakker te maken. Voor tests te vervangen.
    @ObservationIgnored var schedule: (Date) -> Void = { date in
        let request = BGAppRefreshTaskRequest(identifier: PortalConnection.taskID)
        request.earliestBeginDate = date
        // Staat verversen op de achtergrond uit, dan kijkt de app bij het openen.
        try? BGTaskScheduler.shared.submit(request)
    }

    private let defaults: UserDefaults
    private let vault: Vault
    private let transport: Transport

    init(defaults: UserDefaults = .standard, vault: Vault = Vault(), transport: @escaping Transport = PortalConnection.live) {
        (self.defaults, self.vault, self.transport) = (defaults, vault, transport)
        lastChecked = defaults.object(forKey: "portalChecked") as? Date
        lastFile = defaults.string(forKey: "portalFile")
        tripEnd = defaults.object(forKey: "portalTripEnd") as? Date
        if let start = defaults.object(forKey: "portalStart") as? Date, let end = defaults.object(forKey: "portalEnd") as? Date, end >= start {
            endedSession = DateInterval(start: start, end: end)
        }
        session = storedSession()
        hasLogin = vault.hasLogin()
        account = defaults.string(forKey: "portalAccount").flatMap(AccountProblem.init)
        failures = defaults.integer(forKey: "portalLoginFailures")
        loginWait = defaults.object(forKey: "portalLoginWait") as? Date
    }

    /// Bij het in beeld komen. Een start op de achtergrond vóór de eerste ontgrendeling kan niets lezen, en een
    /// sessie van een eerdere versie was alleen leesbaar met een ontgrendelde iPhone. Daarom eens opnieuw bewaren.
    func becameActive() {
        if session == nil { session = storedSession() }
        if !hasLogin { hasLogin = vault.hasLogin() }
        guard session != nil, !isResaved else { return }
        isResaved = true
        saveSession()
    }

    /// Na het inloggen op de website. Bewaarde inloggegevens blijven staan.
    func signIn(_ cookies: [PortalSession.Cookie]) {
        generation += 1
        (message, blockedUntil, lastTry) = (nil, nil, nil)
        start(cookies)
    }

    func signOut() {
        generation += 1
        (session, message, lastChecked, tripEnd, account) = (nil, nil, nil, nil, nil)
        (failures, loginWait, hasLogin) = (0, nil, false)
        setEnded(nil)
        vault.save(nil)
        vault.saveLogin(nil)
    }

    /// Probeert de ingevulde gegevens meteen en bewaart ze alleen als het lukt.
    /// `nil` als het gelukt is, anders wat er onder de velden komt te staan.
    func logIn(email: String, password: String, into controller: TripController) async -> String? {
        if let blockedUntil, blockedUntil > Date() { return Self.waitText(blockedUntil) }
        guard !isBusy else { return "De app is nog bezig. Probeer het zo opnieuw." }
        isBusy = true
        defer { isBusy = false }
        let started = generation, login = PortalCredentials(email: email, password: password)
        do {
            let cookies = try await runner.run(login)
            // Sloot je het venster of logde je intussen zelf in, dan verandert er niets.
            guard !Task.isCancelled, generation == started else { return nil }
            vault.saveLogin(try? JSONEncoder().encode(login))
            hasLogin = vault.hasLogin()
            (message, blockedUntil, lastTry) = (nil, nil, nil)
            start(cookies)
            controller.logbook.log("Volkswagen: zelf ingelogd")
            return hasLogin ? nil : "Je bent ingelogd, maar bewaren in de sleutelhanger lukt niet."
        } catch PortalSignInRunner.Failure.rejected {
            controller.logbook.log("Volkswagen: inloggen geweigerd")
            return AccountProblem.rejected.text
        } catch PortalSignInRunner.Failure.needsUser(let need) {
            controller.logbook.log(Self.describe(need))
            return AccountProblem.needsUser.text
        } catch PortalSignInRunner.Failure.tooMany(let wait) {
            controller.logbook.log("Volkswagen: inloggen mislukt", code: 429)
            let until = Self.until(wait ?? PortalAccess.interval)
            blockedUntil = until
            return Self.waitText(until) + " Er is niets bewaard."
        } catch PortalSignInRunner.Failure.unavailable(let status) {
            controller.logbook.log("Volkswagen: inloggen mislukt", code: status)
            return "Inloggen bij Volkswagen lukt nu niet. Er is niets bewaard. Probeer het later opnieuw."
        } catch {
            return nil
        }
    }

    /// Een nieuwe sessie: wat er eerder misging, telt niet meer.
    private func start(_ cookies: [PortalSession.Cookie]) {
        (account, failures, loginWait) = (nil, 0, nil)
        setEnded(nil)
        session = PortalSession(cookies: cookies, since: Date())
        saveSession()
    }

    /// Na het wissen van de gegevens mag alles opnieuw worden gelezen.
    func forgetFiles() { lastFile = nil }

    // MARK: - Tijdens en na een rit

    /// Haalt ook tijdens en na de ritten van deze controller op. Dit hangt niet aan een scherm,
    /// want iOS kan de app op de achtergrond starten.
    func follow(_ controller: TripController) {
        controller.duringTrip = { [self, weak controller] in
            guard let controller else { return }
            Task { await refresh(into: controller, automatic: true) }
        }
        controller.tripArchived = { [self, weak controller] end in
            guard let controller else { return }
            Task { await tripEnded(at: end, into: controller) }
        }
    }

    func tripEnded(at end: Date, into controller: TripController) async {
        guard isConnected else { return }
        tripEnd = end
        // Eerst plannen: iOS kan de app al tijdens het ophalen laten slapen.
        planCheck(for: controller)
        await followUp(into: controller)
    }

    /// Ook de achtergrondtaak van iOS, een tijdje na een rit.
    func followUp(into controller: TripController) async {
        await refresh(into: controller, automatic: true)
        planCheck(for: controller)
    }

    /// Plant de volgende controle na een rit, of vergeet de rit als die niet meer nodig is.
    private func planCheck(for controller: TripController) {
        guard let tripEnd else { return }
        guard isConnected, let next = PortalAccess.nextCheck(afterTrip: tripEnd, newestReading: controller.car.odometerReadAt,
                                                                 now: Date()) else {
            self.tripEnd = nil
            return
        }
        // Tijdens een nieuwe rit kijkt de app al elk kwartier.
        if controller.active == nil { schedule(next) }
    }

    /// `automatic` als je er niet om vroeg: hooguit elk kwartier, en zonder melding als er geen internet is.
    /// Is de sessie voorbij en staan je inloggegevens bewaard, dan logt de app eerst zelf in.
    @discardableResult
    func refresh(into controller: TripController, automatic: Bool) async -> Update? {
        let now = Date()
        guard !isBusy, isConnected else { return nil }
        if automatic {
            guard PortalAccess.isDue(last: lastChecked, blockedUntil: blockedUntil, lastTry: lastTry, now: now),
                  session?.isValid(at: now) == true || !hasLogin || mayLogIn(at: now) else { return nil }
        } else if let blockedUntil, blockedUntil > now {
            message = Self.waitText(blockedUntil)
            return nil
        }
        lastTry = now
        isBusy = true
        defer { isBusy = false }
        message = nil
        let started = generation
        var update: Update?
        do {
            var isFresh = false
            if hasLogin, session?.isValid(at: now) != true {
                try await renew(started, logbook: controller.logbook)
                isFresh = true
            }
            do {
                try await collect(started, into: controller, update: &update)
            } catch Problem.signedOut where hasLogin && !isFresh && (!automatic || mayLogIn(at: now)) && generation == started {
                // Eerder voorbij dan verwacht: één keer opnieuw inloggen en nog eens ophalen.
                drop()
                try await renew(started, logbook: controller.logbook)
                try await collect(started, into: controller, update: &update)
            }
        } catch let problem as Problem {
            if generation == started { handle(problem, automatic: automatic, logbook: controller.logbook) }
        } catch let failure as PortalSignInRunner.Failure {
            if generation == started { handle(failure, automatic: automatic, logbook: controller.logbook) }
        } catch is PortalImport.Failure {
            controller.logbook.log("Volkswagen: ophalen mislukt")
            message = "Samen zijn de nieuwe bestanden te groot om te lezen."
        } catch {
            // Stopt iOS de achtergrondtaak, dan is er niets mis.
            if !Task.isCancelled, !(error is CancellationError) {
                controller.logbook.log("Volkswagen: ophalen mislukt", code: (error as NSError).code)
                if !automatic { message = "Het portaal van Volkswagen is niet bereikbaar. Controleer je internet en probeer het opnieuw." }
            }
        }
        return update
    }

    private func collect(_ started: Int, into controller: TripController, update: inout Update?) async throws {
        guard session?.isValid(at: Date()) == true else { throw Problem.signedOut }
        let (zips, reached, stopped) = try await newFiles()
        // Tijdens het ophalen kun je zijn uitgelogd.
        guard generation == started else { return }
        saveSession()
        if !zips.isEmpty {
            controller.logbook.log("Volkswagen: nieuwe bestanden opgehaald")
            if let found = try await read(zips, reached: reached, into: controller) { update = found }
        } else if stopped == nil {
            controller.logbook.log("Volkswagen: niets nieuws")
        }
        if let stopped { throw stopped }
        (failures, loginWait) = (0, nil)
    }

    // MARK: - Zelf weer inloggen

    private var runner: PortalSignInRunner { PortalSignInRunner(transport: transport, userAgent: Self.userAgent) }

    private func mayLogIn(at now: Date) -> Bool {
        // Een tijd ver in de toekomst, na het verzetten van de klok, houdt niets tegen.
        account != .needsUser && (loginWait.map { $0 <= now || $0.timeIntervalSince(now) > 86_400 } ?? true)
    }

    /// Eén poging met de bewaarde gegevens. Die worden hier gelezen en niet vastgehouden.
    private func renew(_ started: Int, logbook: Logbook) async throws {
        // Vóór de eerste ontgrendeling is de sleutelhanger dicht. Dan gebeurt er niets.
        guard let login = vault.loadLogin().flatMap({ try? JSONDecoder().decode(PortalCredentials.self, from: $0) }) else {
            throw CancellationError()
        }
        let cookies = try await runner.run(login)
        guard !Task.isCancelled, generation == started else { throw CancellationError() }
        // Het aantal storingen blijft tellen tot het ophalen ook lukt.
        let before = failures
        start(cookies)
        failures = before
        logbook.log("Volkswagen: zelf ingelogd")
    }

    /// De sessie is voorbij, maar de app kan zelf weer inloggen.
    private func drop() {
        session = nil
        vault.save(nil)
    }

    /// Na een storing steeds langer wachten, of zo lang als Volkswagen vraagt.
    private func backOff(_ wait: TimeInterval? = nil) {
        failures += 1
        loginWait = Self.until(wait ?? PortalSignIn.backoff(failures: failures))
    }

    private func handle(_ failure: PortalSignInRunner.Failure, automatic: Bool, logbook: Logbook) {
        let unavailable = "Inloggen bij Volkswagen lukt nu niet. Probeer het later opnieuw."
        switch failure {
        case .rejected:
            // Meteen weg: nog eens proberen kan je account blokkeren.
            logbook.log("Volkswagen: inloggen geweigerd")
            vault.saveLogin(nil)
            (hasLogin, account, tripEnd) = (false, .rejected, nil)
            drop()
        case .needsUser(let need):
            logbook.log(Self.describe(need))
            account = .needsUser
        case .unavailable(let status):
            logbook.log("Volkswagen: inloggen mislukt", code: status)
            backOff()
            if !automatic { message = unavailable }
        case .tooMany(let wait):
            logbook.log("Volkswagen: inloggen mislukt", code: 429)
            backOff(wait)
            if wait != nil { blockedUntil = loginWait }
            if !automatic { message = loginWait.map(Self.waitText) }
        }
    }

    private static func describe(_ need: PortalSignIn.Need) -> StaticString {
        switch need {
        case .captcha: "Volkswagen: inloggen vraagt een captcha"
        case .code: "Volkswagen: inloggen vraagt een code"
        case .terms: "Volkswagen: inloggen vraagt akkoord op voorwaarden"
        case .consent: "Volkswagen: inloggen vraagt toestemming"
        case .unknown: "Volkswagen: inloggen stopt op een onbekende pagina"
        }
    }

    private static func until(_ wait: TimeInterval) -> Date { Date().addingTimeInterval(min(max(wait, 60), 86_400)) }

    private static func waitText(_ until: Date) -> String {
        "Volkswagen vraagt om even te wachten. Probeer het na \(Dutch.clock(until)) opnieuw."
    }

    // MARK: - Ophalen

    /// De nieuwe bestanden, tot waar dat lukte, en waarom het eventueel stopte. Zo gaat niets verloren wat al binnen is.
    private func newFiles() async throws -> (zips: [Data], reached: String?, stopped: (any Error)?) {
        let vins = PortalAccess.vins(in: try await fetch(PortalAccess.vehicles))
        lastChecked = Date()
        guard !vins.isEmpty else {
            message = "Er staat geen auto in je account op het portaal."
            return ([], nil, nil)
        }
        var requests: [(vin: String, id: String)] = []
        for vin in vins.prefix(5) {
            do {
                if let id = PortalAccess.request(in: try await fetch(PortalAccess.metadata(vin: vin))) { requests.append((vin, id)) }
            } catch Problem.missing {}
        }
        guard let request = requests.first else {
            message = "Er loopt nog geen aanvraag. Vraag op het portaal je gegevens doorlopend aan, met een kwartier als interval."
            return ([], nil, nil)
        }
        guard requests.count == 1 else {
            message = "In je account lopen aanvragen voor meer auto's. De app weet niet welke de jouwe is. Kies zelf een ZIP."
            return ([], nil, nil)
        }
        let answer: Data
        do {
            answer = try await fetch(PortalAccess.list(vin: request.vin, request: request.id), headers: ["type": "partial"])
        } catch Problem.missing {
            message = "Er staan nog geen bestanden klaar."
            return ([], nil, nil)
        }
        guard let files = PortalAccess.files(in: answer) else { throw Problem.unavailable }
        let fresh = PortalAccess.new(files, after: lastFile)
        if fresh.isEmpty { message = "Er is niets nieuws. Dat is normaal als de auto stilstaat." }
        var zips: [Data] = [], reached: String?
        for file in fresh {
            do {
                zips.append(try await fetch(PortalAccess.download(vin: request.vin, request: request.id),
                                            headers: ["type": "partial", "filename": file.name]))
                reached = file.stamp
            } catch Problem.missing {
                // Net van het portaal verdwenen.
                continue
            } catch {
                return (zips, reached, error)
            }
        }
        return (zips, reached, nil)
    }

    private func read(_ zips: [Data], reached: String?, into controller: TripController) async throws -> Update? {
        let since = session?.since
        let result = try await Task.detached { try PortalImport.read(zips: zips) }.value
        guard session?.since == since else { return nil }
        var update = Update(result: result)
        if !result.measurements.isEmpty || !result.values.isEmpty {
            update.news = result.values.news(since: PortalData.values(of: controller.portalFields))
            update.outcome = controller.importPortal(result.measurements, values: result.values)
            log(update, to: controller.logbook)
        }
        // Lukt bewaren niet, dan komen dezelfde bestanden de volgende keer terug.
        if update.outcome?.stored != false, let reached, !reached.isEmpty { lastFile = reached }
        return update
    }

    /// Wat het ophalen opleverde, zonder de waarden zelf. Zo is te zien wanneer de auto echt iets doorgeeft.
    private func log(_ update: Update, to logbook: Logbook) {
        switch (update.news.odometer, update.news.fuel) {
        case (true, true): logbook.log("Volkswagen: nieuwere kilometerstand en tankinhoud")
        case (true, false): logbook.log("Volkswagen: nieuwere kilometerstand")
        case (false, true): logbook.log("Volkswagen: nieuwere tankinhoud")
        case (false, false): logbook.log("Volkswagen: geen nieuwere kilometerstand of tankinhoud")
        }
        if update.news.odometer, update.outcome?.odometer != .adopted { logbook.log("Volkswagen: nieuwere kilometerstand niet overgenomen") }
        if update.news.fuel, update.outcome?.fuel != .adopted { logbook.log("Volkswagen: nieuwere tankinhoud niet overgenomen") }
        if let date = update.result.values.odometer?.measuredAt {
            logbook.log("Volkswagen: kilometerstand gemeten, minuten geleden", code: Int(Date().timeIntervalSince(date) / 60))
        }
    }

    private func fetch(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        guard let session else { throw Problem.signedOut }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.httpShouldHandleCookies = false
        request.setValue(session.header(at: Date()), forHTTPHeaderField: "Cookie")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await transport(request)
        let fields = response.allHeaderFields as? [String: String] ?? [:]
        let isPage = response.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") == true
        switch response.statusCode {
        case 200..<300 where !isPage:
            self.session?.update(with: HTTPCookie.cookies(withResponseHeaderFields: fields, for: url).map(PortalSession.Cookie.init))
            defaults.set(Date(), forKey: "portalWorked")
            return data
        // Zonder geldige sessie stuurt het portaal je naar de inlogpagina.
        case 200..<400, 401, 403: throw Problem.signedOut
        case 404: throw Problem.missing
        case 429: throw Problem.tooMany(response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
        default: throw Problem.unavailable
        }
    }

    private func handle(_ problem: Problem, automatic: Bool, logbook: Logbook) {
        switch problem {
        case .signedOut:
            // Ook na vers inloggen geen toegang: niet blijven inloggen.
            if hasLogin {
                logbook.log("Volkswagen: uitgelogd")
                drop()
                backOff()
                if !automatic { message = "Het portaal van Volkswagen geeft nu geen toegang. Probeer het later opnieuw." }
                return
            }
            guard let started = session else { return }
            let worked = defaults.object(forKey: "portalWorked") as? Date ?? started.since
            setEnded(DateInterval(start: started.since, end: max(started.since, worked)))
            logbook.log("Volkswagen: uitgelogd")
            tripEnd = nil
            drop()
        case .tooMany(let wait):
            let until = Self.until(wait ?? PortalAccess.interval)
            blockedUntil = until
            logbook.log("Volkswagen: ophalen mislukt", code: 429)
            message = Self.waitText(until)
        case .missing, .unavailable:
            logbook.log("Volkswagen: ophalen mislukt")
            message = "Het portaal van Volkswagen geeft nu geen bruikbaar antwoord. Probeer het later opnieuw, of kies zelf een ZIP."
        }
    }

    private func setEnded(_ interval: DateInterval?) {
        endedSession = interval
        defaults.set(interval?.start, forKey: "portalStart")
        defaults.set(interval?.end, forKey: "portalEnd")
    }

    private func storedSession() -> PortalSession? {
        vault.load().flatMap { try? JSONDecoder().decode(PortalSession.self, from: $0) }
    }

    private func saveSession() { vault.save(session.flatMap { try? JSONEncoder().encode($0) }) }

    private nonisolated static let userAgent = "PoloPilot/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1")"

    /// Zonder eigen koekjes of cache, en zonder een doorverwijzing te volgen: wie iets krijgt, beslist de app zelf.
    nonisolated static let live: Transport = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        return { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }()

    #if DEBUG
    func loadDemo(now: Date) {
        session = PortalSession(cookies: [], since: now.addingTimeInterval(-1800))
        hasLogin = true
        lastChecked = now.addingTimeInterval(-480)
    }
    #endif
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

extension PortalSession.Cookie {
    init(_ cookie: HTTPCookie) { self.init(name: cookie.name, value: cookie.value, expires: cookie.expiresDate) }
}
