import BackgroundTasks
import Foundation
import Observation
import PoloCore

/// Haalt nieuwe bestanden van het EU Data Act-portaal met de sessie waarmee je op de pagina van Volkswagen inlogde.
/// De app kent je wachtwoord niet. Het chassisnummer is alleen tijdens het ophalen in het geheugen.
@MainActor
@Observable
final class PortalConnection {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    /// Waar de sessie staat. In tests een geheugen in plaats van de sleutelhanger.
    struct Vault {
        var load: @MainActor () -> Data? = { Keychain.load(.volkswagen) }
        var save: @MainActor (Data?) -> Void = { Keychain.save($0, as: .volkswagen) }
    }

    struct Update: Equatable {
        var result: PortalImport.Result
        /// `nil` als er niets in stond om over te nemen.
        var outcome: TripController.PortalOutcome?
    }

    private enum Problem: Error { case signedOut, tooMany(TimeInterval?), missing, unavailable }

    private(set) var session: PortalSession?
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
    }

    /// Bij het in beeld komen. Een start op de achtergrond vóór de eerste ontgrendeling kan niets lezen, en een
    /// sessie van een eerdere versie was alleen leesbaar met een ontgrendelde iPhone. Daarom eens opnieuw bewaren.
    func becameActive() {
        if session == nil { session = storedSession() }
        guard session != nil, !isResaved else { return }
        isResaved = true
        saveSession()
    }

    func signIn(_ cookies: [PortalSession.Cookie]) {
        (message, blockedUntil, lastTry) = (nil, nil, nil)
        setEnded(nil)
        session = PortalSession(cookies: cookies, since: Date())
        saveSession()
    }

    func signOut() {
        (session, message, lastChecked, tripEnd) = (nil, nil, nil, nil)
        setEnded(nil)
        vault.save(nil)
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
        guard session != nil else { return }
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
        guard session != nil, let next = PortalAccess.nextCheck(afterTrip: tripEnd, newestReading: controller.car.odometerReadAt,
                                                                 now: Date()) else {
            self.tripEnd = nil
            return
        }
        // Tijdens een nieuwe rit kijkt de app al elk kwartier.
        if controller.active == nil { schedule(next) }
    }

    /// `automatic` als je er niet om vroeg: hooguit elk kwartier, en zonder melding als er geen internet is.
    @discardableResult
    func refresh(into controller: TripController, automatic: Bool) async -> Update? {
        let now = Date()
        guard !isBusy, let started = session else { return nil }
        if automatic {
            guard PortalAccess.isDue(last: lastChecked, blockedUntil: blockedUntil, lastTry: lastTry, now: now) else { return nil }
        } else if let blockedUntil, blockedUntil > now {
            message = "Volkswagen vraagt om even te wachten. Probeer het na \(Dutch.clock(blockedUntil)) opnieuw."
            return nil
        }
        lastTry = now
        isBusy = true
        defer { isBusy = false }
        message = nil
        var update: Update?
        do {
            guard started.isValid(at: now) else { throw Problem.signedOut }
            let (zips, reached, stopped) = try await newFiles()
            // Tijdens het ophalen kun je zijn uitgelogd.
            guard session?.since == started.since else { return nil }
            saveSession()
            if !zips.isEmpty {
                controller.logbook.log("Volkswagen: nieuwe bestanden opgehaald")
                update = try await read(zips, reached: reached, into: controller)
            } else if stopped == nil {
                controller.logbook.log("Volkswagen: niets nieuws")
            }
            if let stopped { throw stopped }
        } catch let problem as Problem {
            handle(problem, started: started, logbook: controller.logbook)
        } catch is PortalImport.Failure {
            controller.logbook.log("Volkswagen: ophalen mislukt")
            message = "Samen zijn de nieuwe bestanden te groot om te lezen."
        } catch {
            // Stopt iOS de achtergrondtaak, dan is er niets mis.
            if !Task.isCancelled {
                controller.logbook.log("Volkswagen: ophalen mislukt", code: (error as NSError).code)
                if !automatic { message = "Het portaal van Volkswagen is niet bereikbaar. Controleer je internet en probeer het opnieuw." }
            }
        }
        return update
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
            update.outcome = controller.importPortal(result.measurements, values: result.values)
        }
        // Lukt bewaren niet, dan komen dezelfde bestanden de volgende keer terug.
        if update.outcome?.stored != false, let reached, !reached.isEmpty { lastFile = reached }
        return update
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

    private func handle(_ problem: Problem, started: PortalSession, logbook: Logbook) {
        switch problem {
        case .signedOut:
            guard session?.since == started.since else { return }
            let worked = defaults.object(forKey: "portalWorked") as? Date ?? started.since
            setEnded(DateInterval(start: started.since, end: max(started.since, worked)))
            logbook.log("Volkswagen: uitgelogd")
            (session, tripEnd) = (nil, nil)
            vault.save(nil)
        case .tooMany(let wait):
            let until = Date().addingTimeInterval(min(max(wait ?? PortalAccess.interval, 60), 86_400))
            blockedUntil = until
            logbook.log("Volkswagen: ophalen mislukt", code: 429)
            message = "Volkswagen vraagt om even te wachten. Probeer het na \(Dutch.clock(until)) opnieuw."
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

    /// Zonder eigen koekjes of cache, en zonder een doorverwijzing te volgen: de sessie gaat alleen naar het portaal.
    nonisolated static let live: Transport = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        return { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }()

    #if DEBUG
    func loadDemo(now: Date) {
        session = PortalSession(cookies: [], since: now.addingTimeInterval(-2 * 86_400))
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
