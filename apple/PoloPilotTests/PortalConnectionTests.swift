import Foundation
import PoloCore
import Testing
@testable import PoloPilot

/// Een nagebootst portaal. Er gaat in deze tests niets naar internet en alle nummers zijn verzonnen.
actor FakePortal {
    struct Answer { var status = 200, headers = ["Content-Type": "application/json"], body = Data() }

    private(set) var requests: [URLRequest] = []
    private var answers: [String: Answer] = [:]
    private var isOffline = false
    /// Antwoorden die maar één keer komen, vóór de gewone.
    private var queued: [String: [Answer]] = [:]

    func once(_ part: String, _ answer: Answer) { queued[part, default: []].append(answer) }
    func forgetRequests() { requests = [] }
    func set(_ part: String, _ answer: Answer) { answers[part] = answer }
    func set(_ part: String, _ json: String) { answers[part] = Answer(body: Data(json.utf8)) }
    func goOffline() { isOffline = true }
    func goOnline() { isOffline = false }
    func count(_ part: String) -> Int { requests.filter { $0.url?.path().hasSuffix(part) == true }.count }

    func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !isOffline, let url = request.url else { throw URLError(.notConnectedToInternet) }
        let file = request.value(forHTTPHeaderField: "filename")
        // Voor het inloggen telt ook de manier en de host, zoals "GET host/pad".
        let exact = "\(request.httpMethod ?? "GET") \(url.host() ?? "")\(url.path())"
        let key = file ?? (answers[exact] != nil || queued[exact] != nil ? exact : (Set(answers.keys).union(queued.keys)).first {
            url.path().hasSuffix($0)
        } ?? "")
        let next = queued[key]?.isEmpty == false ? queued[key]?.removeFirst() : nil
        let answer = next ?? answers[key] ?? Answer(status: 404)
        return (answer.body, HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!)
    }
}

@MainActor final class MemoryVault {
    var data: Data?
    var login: Data?

    var vault: PortalConnection.Vault {
        .init(load: { self.data }, save: { self.data = $0 }, loadLogin: { self.login }, saveLogin: { self.login = $0 },
              hasLogin: { self.login != nil })
    }
}

@MainActor final class Planned {
    var dates: [Date] = []
}

@MainActor
@Suite struct PortalConnectionTests {
    private let vin = "VERZNNENVAN000001"
    private let portal = FakePortal()
    private let memory = MemoryVault()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let planned = Planned()
    private let controller: TripController

    init() {
        controller = TripController(store: TripStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString)),
                                    settings: Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!))
    }

    private func connection() -> PortalConnection {
        let portal = portal, memory = memory, planned = planned
        let connection = PortalConnection(defaults: defaults, vault: memory.vault, transport: { try await portal.answer($0) })
        connection.schedule = { planned.dates.append($0) }
        return connection
    }

    /// Wacht op werk dat de app zelf in een taak begon.
    private func wait(until done: () -> Bool) async throws {
        for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        let finished = done()
        #expect(finished)
    }

    private func signedIn() -> PortalConnection {
        let connection = connection()
        connection.signIn([.init(name: "access_token", value: "geheim"), .init(name: "taal", value: "nl")])
        return connection
    }

    private func name(_ stamp: String) -> String { "\(stamp)_\(vin).zip" }

    private func addFile(_ stamp: String, mileage: Int, time: String) async throws {
        let json = "{\"vin\":\"\(vin)\",\"Data\":[{\"dataFieldName\":\"mileage\",\"value\":\"\(mileage)\",\"timestampUtc\":\"\(time)\"}]}"
        await portal.set(name(stamp), .init(headers: ["Content-Type": "application/zip"], body: try portalZip([("a.json", json, 8)])))
    }

    private func list(_ stamps: [String]) async {
        await portal.set("/vehicles", "[{\"vin\":\"\(vin)\"}]")
        await portal.set("/metadata/partial", "{\"Identifier\":\"aanvraag-1\"}")
        await portal.set("/list", "[\(stamps.map { "{\"name\":\"\(name($0))\",\"size\":9}" }.joined(separator: ","))]")
    }

    private func prepare() async throws {
        await list(["20261210101500", "20261210100000"])
        try await addFile("20261210100000", mileage: 48_000, time: "2026-12-10T10:00:00Z")
        try await addFile("20261210101500", mileage: 48_012, time: "2026-12-10T10:15:00Z")
    }

    @Test func haaltNieuweBestandenOpEnLeestZeEenKeer() async throws {
        try await prepare()
        let connection = signedIn()
        let update = await connection.refresh(into: controller, automatic: false)
        #expect(update?.outcome?.odometer == .adopted && update?.result.total == 2)
        #expect(controller.car.odometerReading == 48_012)
        #expect(connection.message == nil && connection.lastChecked != nil && !connection.isBusy)

        let requests = await portal.requests
        #expect(requests.allSatisfy { $0.url?.host() == PortalAccess.host && $0.value(forHTTPHeaderField: "Cookie") == "access_token=geheim; taal=nl" })
        #expect(requests.last?.value(forHTTPHeaderField: "type") == "partial")
        #expect(requests.compactMap { $0.value(forHTTPHeaderField: "filename") } == [name("20261210100000"), name("20261210101500")])

        // Ook na een herstart worden dezelfde bestanden niet opnieuw opgehaald.
        let restarted = self.connection()
        #expect(await restarted.refresh(into: controller, automatic: false) == nil)
        #expect(restarted.message?.contains("niets nieuws") == true)
        #expect(await portal.count("/download") == 2)
        restarted.forgetFiles()
        #expect(await restarted.refresh(into: controller, automatic: false)?.result.total == 2)
    }

    @Test func zegtOfErEenNieuwereStandInZat() async throws {
        try await prepare()
        let connection = signedIn()
        #expect(await connection.refresh(into: controller, automatic: false)?.news == .init(odometer: true, fuel: false))
        // Een nieuw bestand met dezelfde meting als daarvoor.
        await list(["20261210103000", "20261210101500"])
        try await addFile("20261210103000", mileage: 48_012, time: "2026-12-10T10:15:00Z")
        let second = await connection.refresh(into: controller, automatic: false)
        #expect(second?.result.total == 1 && second?.news == .init(odometer: false, fuel: false))
        controller.logbook.flush()
        let log = try String(contentsOf: controller.logbook.file, encoding: .utf8)
        #expect(log.contains("Volkswagen: nieuwere kilometerstand\n") && log.contains("geen nieuwere kilometerstand of tankinhoud"))
        #expect(!log.contains("niet overgenomen"))
        // De stand zelf hoort niet in het logboek. De regel met minuten is een ander getal.
        #expect(!log.split(separator: "\n").contains { !$0.contains("minuten") && $0.contains("48012") })
    }

    @Test func bewaartGeenChassisnummer() async throws {
        try await prepare()
        await signedIn().refresh(into: controller, automatic: false)
        #expect(!defaults.dictionaryRepresentation().values.contains { "\($0)".contains(vin) })
        #expect(memory.data.map { String(decoding: $0, as: UTF8.self).contains(vin) } == false)
    }

    @Test func vanzelfHooguitElkKwartier() async throws {
        try await prepare()
        let connection = signedIn()
        await connection.refresh(into: controller, automatic: true)
        await connection.refresh(into: controller, automatic: true)
        #expect(await portal.count("/vehicles") == 1)
        await connection.refresh(into: controller, automatic: false)
        #expect(await portal.count("/vehicles") == 2)
    }

    @Test(arguments: [401, 403, 302, 200])
    func uitgelogdDoorVolkswagen(status: Int) async throws {
        try await prepare()
        // Met 200 en een webpagina is het de inlogpagina.
        await portal.set("/vehicles", .init(status: status, headers: ["Content-Type": "text/html;charset=utf-8"], body: Data("<html>".utf8)))
        let connection = signedIn()
        #expect(await connection.refresh(into: controller, automatic: true) == nil)
        #expect(connection.session == nil && connection.endedSession != nil && memory.data == nil)
        #expect(self.connection().endedSession != nil)
        connection.signIn([.init(name: "access_token", value: "nieuw")])
        #expect(connection.endedSession == nil && self.connection().session?.isValid(at: Date()) == true)
    }

    @Test func wachtAlsVolkswagenDaaromVraagt() async throws {
        try await prepare()
        await portal.set("/list", .init(status: 429, headers: ["Retry-After": "600"]))
        let connection = signedIn()
        await connection.refresh(into: controller, automatic: false)
        #expect(connection.session != nil && connection.message?.contains("wachten") == true)
        await connection.refresh(into: controller, automatic: false)
        #expect(await portal.count("/vehicles") == 1)
    }

    @Test func stoptHetHalverwegeDanGaatNietsVerloren() async throws {
        try await prepare()
        await portal.set(name("20261210101500"), .init(status: 429))
        let connection = signedIn()
        let update = await connection.refresh(into: controller, automatic: false)
        #expect(update?.result.total == 1 && controller.car.odometerReading == 48_000)
        #expect(connection.message?.contains("wachten") == true)

        try await addFile("20261210101500", mileage: 48_012, time: "2026-12-10T10:15:00Z")
        #expect(await self.connection().refresh(into: controller, automatic: false)?.result.total == 1)
        #expect(controller.car.odometerReading == 48_012)
    }

    @Test func zonderInternetBlijfJeIngelogd() async {
        await portal.goOffline()
        let connection = signedIn()
        await connection.refresh(into: controller, automatic: true)
        #expect(connection.session != nil && connection.message == nil && connection.lastChecked == nil)
        await connection.refresh(into: controller, automatic: false)
        #expect(connection.message?.contains("niet bereikbaar") == true)
    }

    @Test func zegtWatErOntbreekt() async {
        let connection = signedIn()
        await portal.set("/vehicles", "[]")
        await connection.refresh(into: controller, automatic: false)
        #expect(connection.message?.contains("geen auto") == true)
        await portal.set("/vehicles", "[{\"vin\":\"\(vin)\"}]")
        await connection.refresh(into: controller, automatic: false)
        #expect(connection.message?.contains("geen aanvraag") == true)
        await portal.set("/metadata/partial", "{\"Identifier\":\"aanvraag-1\"}")
        await connection.refresh(into: controller, automatic: false)
        #expect(connection.message?.contains("nog geen bestanden") == true)
    }

    @Test func verlengdeSessieWordtBewaardEnUitloggenWistAlles() async throws {
        try await prepare()
        await portal.set("/vehicles", .init(headers: ["Content-Type": "application/json", "Set-Cookie": "access_token=langer; Path=/; Secure"],
                                            body: Data("[{\"vin\":\"\(vin)\"}]".utf8)))
        let connection = signedIn()
        await connection.refresh(into: controller, automatic: false)
        #expect(self.connection().session?.cookies.first { $0.name == "access_token" }?.value == "langer")
        connection.signOut()
        #expect(connection.session == nil && connection.endedSession == nil && memory.data == nil)
        #expect(await connection.refresh(into: controller, automatic: false) == nil)
    }

    @Test func tijdensEenRitVolgenStandEnGeschatBereik() async throws {
        var car = Car()
        car.tankLiters = 40
        car.portalFuelPercent = 80
        car.portalRangeKm = 600
        car.portalFuelReadAt = Date().addingTimeInterval(-3600)
        controller.save(car)
        controller.start(TripStart())
        #expect(controller.active?.rangeIsEstimate == true && controller.active?.rangeKm == 600)

        let now = Date().ISO8601Format()
        let fields = [("mileage", "48020"), ("fuel_level_current_level", "50"), ("cruising_range_combined", "370")]
            .map { "{\"dataFieldName\":\"\($0.0)\",\"value\":\"\($0.1)\",\"timestampUtc\":\"\(now)\"}" }.joined(separator: ",")
        await list(["20261210100000"])
        await portal.set(name("20261210100000"), .init(headers: ["Content-Type": "application/zip"],
                                                        body: try portalZip([("a.json", "{\"Data\":[\(fields)]}", 8)])))
        let connection = signedIn()
        connection.follow(controller)
        controller.duringTrip()
        try await wait { connection.lastChecked != nil && !connection.isBusy }
        #expect(controller.car.odometerReading == 48_020 && controller.car.portalFuelPercent == 50)
        // Het bereik komt nu uit de nieuwe meting, niet meer uit die van een uur geleden.
        let range = try #require(controller.active?.rangeKm)
        #expect(controller.active?.rangeIsEstimate == true && range < 400)
        #expect(planned.dates.isEmpty)
    }

    @Test func metingOnderwegGeeftAlsnogEenBereikMaarVervangtNooitHetJouwe() {
        controller.start(TripStart())
        #expect(controller.active?.rangeKm == nil)
        #expect(controller.adoptFuel(.init(percent: 50, rangeKm: 370, readAt: Date())) == .adopted)
        #expect(controller.active?.rangeIsEstimate == true && controller.active?.rangeKm == 370)
        controller.update(rangeKm: 300, stopKm: nil, stopName: nil)
        #expect(controller.adoptFuel(.init(percent: 49, rangeKm: 360, readAt: Date())) == .adopted)
        #expect(controller.active?.rangeIsEstimate == false && controller.active?.rangeKm == 300)
    }

    @Test func naEenMislukteKeerNietMeteenOpnieuw() async {
        await portal.goOffline()
        let connection = signedIn()
        await connection.refresh(into: controller, automatic: true)
        await connection.refresh(into: controller, automatic: true)
        #expect(await portal.count("/vehicles") == 1)
        await connection.refresh(into: controller, automatic: false)
        #expect(await portal.count("/vehicles") == 2)
    }

    @Test func naHetBewarenVanEenRitPlantDeApp() async throws {
        await list([])
        let connection = signedIn()
        connection.follow(controller)
        controller.start(TripStart())
        let before = Date()
        controller.finish(odometer: nil, consumption: nil, price: nil)
        try await wait { !planned.dates.isEmpty && connection.lastChecked != nil && !connection.isBusy }
        let first = try #require(planned.dates.first)
        #expect(first >= before.addingTimeInterval(1200) && first <= Date().addingTimeInterval(1200))
        #expect(await portal.count("/vehicles") == 1)
    }

    @Test func naDeRitKijktDeAppTotDeAankomstBinnenIs() async throws {
        await portal.goOffline()
        await signedIn().tripEnded(at: Date().addingTimeInterval(-60), into: controller)
        #expect(!planned.dates.isEmpty)

        // Ook na een herstart weet de app nog van de rit.
        await portal.goOnline()
        await list([])
        planned.dates = []
        await connection().followUp(into: controller)
        #expect(planned.dates.count == 1)

        // Een kwartier later staat de meting van aankomst klaar.
        defaults.removeObject(forKey: "portalChecked")
        await list(["20261210100000"])
        try await addFile("20261210100000", mileage: 48_000, time: Date().addingTimeInterval(-30).ISO8601Format())
        planned.dates = []
        await connection().followUp(into: controller)
        #expect(controller.car.odometerReading == 48_000)
        #expect(planned.dates.isEmpty && defaults.object(forKey: "portalTripEnd") == nil)
    }

    @Test func zonderSessieWordtNietsGepland() async {
        await connection().tripEnded(at: Date(), into: controller)
        let connection = signedIn()
        connection.signOut()
        await connection.tripEnded(at: Date(), into: controller)
        #expect(planned.dates.isEmpty && defaults.object(forKey: "portalTripEnd") == nil)
        #expect(await portal.requests.isEmpty)
    }

    @Test func leestDeSessieAlsnogBijHetInBeeldKomen() {
        _ = signedIn()
        let stored = memory.data
        // Gestart vóór de eerste ontgrendeling: de sleutelhanger geeft dan niets.
        memory.data = nil
        let connection = connection()
        #expect(connection.session == nil)
        memory.data = stored
        connection.becameActive()
        #expect(connection.session != nil && memory.data != nil)
    }

    @Test func naUitloggenKomtDeSessieNietTerug() {
        let connection = signedIn()
        connection.signOut()
        connection.becameActive()
        #expect(connection.session == nil && memory.data == nil)
    }
}
