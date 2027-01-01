import CoreLocation
import MapKit
import Observation
import PoloCore
import UIKit

struct TripStart {
    var purpose: TripPurpose = .personal
    var odometer: Int?
    var rangeKm: Double?
    var stopKm: Double?
    var stopName: String?
}

extension TripStart {
    /// Invoer uit de tekstvelden bij vertrek. `nil` als een ingevuld veld geen geldig getal is.
    init?(purpose: TripPurpose, odometer: String, range: String) {
        let odometerValue = Dutch.whole(odometer), rangeValue = Dutch.decimal(range)
        guard odometer.isEmpty || odometerValue != nil, range.isEmpty || rangeValue != nil else { return nil }
        self.init(purpose: purpose, odometer: odometerValue, rangeKm: rangeValue)
    }
}

/// Verbindt GPS, opslag, meldingen en CarPlay met de rekenregels in `ActiveTrip`.
@MainActor
@Observable
final class TripController: NSObject {
    private(set) var active: ActiveTrip?
    private(set) var trips: [Trip] = [] {
        didSet {
            guard trips != oldValue else { return }
            autoBackup.schedule()
            refreshWidget()
            checkPersonalLimit(before: oldValue)
        }
    }
    /// De prullenbak, laatst verwijderd eerst.
    private(set) var deletedTrips: [DeletedTrip] = []
    private(set) var refuels: [Refuel] = [] {
        didSet {
            guard refuels != oldValue else { return }
            autoBackup.schedule()
            refreshWidget()
        }
    }
    private(set) var places: [KnownPlace] = [] { didSet { if places != oldValue { autoBackup.schedule() } } }
    private(set) var journeys: [Journey] = [] { didSet { if journeys != oldValue { autoBackup.schedule() } } }
    private(set) var car = Car() {
        didSet {
            guard car != oldValue else { return }
            autoBackup.schedule()
            planReminders()
            refreshWidget()
        }
    }
    /// Wat er uit de bestanden van Volkswagen is bewaard.
    private(set) var portalFields: [PortalField] = []
    private(set) var carPhoto: UIImage? { didSet { if carPhoto != oldValue { autoBackup.schedule() } } }
    private(set) var authorization: CLAuthorizationStatus
    private(set) var isPrecise = true
    private(set) var isTracking = false
    var problem: String?
    /// De opdracht *Getankt* opent hiermee het tankvenster.
    var showsRefuel = false
    /// Opent het venster van de lopende rit, bijvoorbeeld vanuit het Bedieningspaneel.
    var showsTrip = false
    /// Tijdens het eerste laden is de stand voor de widgets nog niet compleet.
    private var isLoaded = false
    /// Ritten die uit een bestand komen, zijn niet net bewaard en geven dus geen melding.
    private var isLoading = false
    /// Voor tests te vervangen.
    @ObservationIgnored var notifyLimit: (_ title: String, _ body: String, _ id: String) -> Void = { _, _, _ in }
    @ObservationIgnored let addresses = AddressBook()
    /// Elke tik van de klok tijdens een rit met tracking.
    @ObservationIgnored var duringTrip: () -> Void = {}
    /// Na het bewaren van een afgeronde rit, met het moment van aankomst.
    @ObservationIgnored var tripArchived: ((Date) -> Void)? {
        didSet {
            guard let end = unreportedEnd else { return }
            unreportedEnd = nil
            tripArchived?(end)
        }
    }
    /// Een rit die al tijdens `init` werd afgerond, komt zo na het aankoppelen alsnog.
    @ObservationIgnored private var unreportedEnd: Date?

    let settings: Settings
    let logbook: Logbook
    let autoBackup: AutoBackup
    let garage: GarageController
    let vehicle: VehicleService
    private let store: TripStore
    private let display: LiveTripDisplay
    private let announcer: Announcer
    private let manager = CLLocationManager()
    private var backgroundSession: CLBackgroundActivitySession?
    private var clock: Task<Void, Never>?
    private var lastSave = Date.distantPast
    /// De geplande pauzemelding is ingetrokken omdat de auto al een tijd stilstaat.
    private var isParked = false
    /// Een bestand was niet te lezen, bijvoorbeeld vlak na een herstart van de iPhone. Later opnieuw proberen.
    private var needsReload = false
    private var lastGPSError: Int?
    /// Iedereen die op de eerstvolgende positie wacht.
    private var locationRequests: [CheckedContinuation<CLLocation?, Never>] = []
    private var locationTimeout: Task<Void, Never>?

    init(store: TripStore = .standard, settings: Settings = Settings()) {
        self.store = store
        self.settings = settings
        let announcer = Announcer()
        self.announcer = announcer
        let logbook = Logbook(file: store.folder.appending(path: "logboek.txt"))
        self.logbook = logbook
        autoBackup = AutoBackup(store: store, defaults: settings.defaults, logbook: logbook)
        display = LiveTripDisplay(announcer: announcer, logbook: logbook)
        garage = GarageController(store: store, logbook: logbook)
        vehicle = VehicleService(folder: store.folder)
        authorization = manager.authorizationStatus
        super.init()
        notifyLimit = { announcer.notify($0, $1, id: $2) }
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 25
        manager.pausesLocationUpdatesAutomatically = false
        display.completeWidget = { [weak self] in self?.widgetSnapshot($0) ?? $0 }
        load()
        isLoaded = true
        logbook.log(active == nil ? "app gestart" : "app gestart met lopende rit")
        logbook.log(Self.describe(authorization))
        autoBackup.content = { [weak self] in
            // Zijn de garagegegevens nog niet gelezen, dan is een back-up niet compleet.
            guard let self, !garage.needsReload else { return nil }
            return AutoBackup.Content(trips: trips, refuels: refuels, car: car, places: places, garage: garage.data,
                                      journeys: journeys)
        }
        garage.onChange = { [weak self] in self?.autoBackup.schedule() }
        BreakRelay.handler = { [weak self] paused in
            guard let self, setBreak(paused) else { return false }
            await display.settle()
            return true
        }
        TripRelay.controller = self
        ControlRelay.handler = { [weak self] in self?.open($0) }
        registerNotificationActions()
        // Stopte iOS de app na *Auto verlaten*, dan kan de rit inmiddels klaar zijn.
        finishIfParked()
        purgeDeleted()
        if active != nil {
            beginTracking()
        } else {
            watchForRestart()
            display.end(last: lastTrip)
        }
    }

    private func open(_ action: ControlAction) {
        switch action {
        case .startTrip:
            logbook.log("knop start rit")
            if startAutomatically() == .unreadable {
                problem = "Je gegevens zijn nog niet te lezen. Ontgrendel je iPhone en probeer het opnieuw."
            } else {
                showsTrip = true
            }
        case .refuel: showsRefuel = true
        }
    }

    // MARK: - Auto van de zaak

    /// De privékilometers van dit jaar, met de lopende rit. `nil` als de app de grens niet bewaakt.
    var personalUse: PersonalUse? {
        guard car.watchesPersonalLimit else { return nil }
        let calendar = Calendar.current
        return PersonalUse(trips: trips, active: active?.trip, year: calendar.component(.year, from: Date()), car: car, calendar: calendar)
    }

    /// Eén centrale plek: elke manier om een rit te bewaren of te wijzigen komt langs `trips`.
    private func checkPersonalLimit(before old: [Trip]) {
        guard !isLoading, car.watchesPersonalLimit else { return }
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let was = PersonalUse(trips: old, year: year, car: car, calendar: calendar).status
        let use = PersonalUse(trips: trips, year: year, car: car, calendar: calendar)
        // Na een correctie weer onder een grens: dan mag de echte melding later alsnog komen.
        var passed: [String] = []
        if use.status < .late { passed.append("\(year)-boven") }
        if use.status == .good { passed.append("\(year)-bijna") }
        if settings.sentLimitNotices.contains(where: passed.contains) {
            settings.sentLimitNotices.removeAll(where: passed.contains)
        }
        guard use.status > was else { return }
        let id = "\(year)-\(use.status == .late ? "boven" : "bijna")"
        guard !settings.sentLimitNotices.contains(id) else { return }
        // In één keer over de grens: de eerste melding heeft daarna geen zin meer.
        let done = use.status == .late ? [id, "\(year)-bijna"] : [id]
        settings.sentLimitNotices += done.filter { !settings.sentLimitNotices.contains($0) }
        let title = use.status == .late ? "Boven je grens voor privé" : "Je nadert je grens voor privé"
        notifyLimit(title, "Dit jaar staat de teller op \(use.text) privé.", "privegrens-\(id)")
    }

    // MARK: - Widgets

    func refreshWidget() {
        guard isLoaded else { return }
        display.refreshWidget(active == nil ? WidgetSnapshot(last: lastTrip) : WidgetSnapshot(status: status))
    }

    /// Zet de autogegevens en het thema bij de stand van de rit.
    func widgetSnapshot(_ base: WidgetSnapshot, now: Date = Date()) -> WidgetSnapshot {
        var snapshot = base
        snapshot.theme = settings.theme.rawValue
        // Zijn de bestanden nog niet te lezen, dan blijven de cijfers van de vorige keer staan.
        snapshot.car = needsReload ? SharedStore.load().car
            : WidgetCar(trips: trips, car: car, odometer: odometer(active: active?.trip), fuel: fuelEstimate, now: now, calendar: .current)
        return snapshot
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        func read(_ message: String, _ work: () throws -> Void) {
            do { try work() } catch {
                problem = message
                // Een onleesbare inhoud is al apart gezet. Elke andere fout kan later wel lukken.
                if !(error is DecodingError) { needsReload = true }
                logbook.log("leesfout", code: (error as NSError).code)
            }
        }
        read("De eerdere ritten zijn onleesbaar. Het bestand is apart bewaard.") { trips = try store.loadTrips() }
        read("De verwijderde ritten zijn onleesbaar. Het bestand is apart bewaard.") { deletedTrips = try store.loadDeleted() }
        read("De tankbeurten zijn onleesbaar. Het bestand is apart bewaard.") { refuels = try store.loadRefuels() }
        read("De vaste plekken zijn onleesbaar. Het bestand is apart bewaard.") { places = try store.loadPlaces() }
        read("De reizen zijn onleesbaar. Het bestand is apart bewaard.") { journeys = try store.loadJourneys() }
        read("De gegevens van je auto zijn onleesbaar. Vul ze opnieuw in.") { car = try store.loadCar() ?? Car() }
        read("De gegevens uit Volkswagen zijn onleesbaar. Het bestand is apart bewaard.") { portalFields = try store.loadPortalFields() }
        carPhoto = store.loadPhoto().flatMap(UIImage.init)
        // Een rit die al loopt, is nieuwer dan het bestand.
        if active == nil { read("De lopende rit is onleesbaar. Het bestand is apart bewaard.") { active = try store.loadActive() } }
    }

    var status: TripStatus? { active.map { TripStatus($0, at: Date()) } }
    var hasLocationAccess: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }
    /// Schatting van de stand bij vertrek: de laatst ingevulde stand plus wat daarna is gereden.
    var suggestedOdometer: Int? { odometer() }

    /// Wat er naar schatting in de tank zit. Tijdens een rit gaat de ingevulde actieradius voor.
    var fuelEstimate: CarEstimate.Fuel? {
        if let active, let range = active.rangeKm, !active.rangeIsEstimate {
            return CarEstimate.fuel(rangeKm: range, refuels: refuels, tankLiters: car.tankLiters,
                                    factory: car.factory ?? CarEstimate.measuredConsumption(car))
        }
        return CarEstimate.current(car: car, trips: trips, refuels: refuels, active: active?.trip, now: Date())
    }

    private func odometer(active trip: Trip? = nil) -> Int? {
        CarEstimate.odometer(trips: trips, refuels: refuels, active: trip, car: car, now: Date())
    }
    private var lastTrip: LastTrip? {
        trips.first.map { LastTrip(km: $0.distanceKm, endedAt: $0.endedAt ?? $0.startedAt) }
    }

    // MARK: - Rit

    func start(_ input: TripStart, automatically: Bool = false) {
        finishIfParked()
        guard active == nil else { return }
        let now = Date()
        var new = ActiveTrip(trip: Trip(purpose: input.purpose, startedAt: now, startOdometer: input.odometer), plan: settings.plan)
        new.trip.needsReview = automatically
        // Zonder actieradius van het dashboard begint de rit met de schatting van nu, van vóór deze rit.
        if let range = input.rangeKm ?? fuelEstimate?.rangeKm {
            new.setRange(km: range, at: now, estimated: input.rangeKm == nil)
        }
        new.setStop(km: input.stopKm, name: input.stopName, at: now)
        active = new
        logbook.log("rit gestart")
        beginTracking()
        changed(force: true)
        if let status { display.renew(status, tripID: new.trip.id, always: true) }
        #if DEBUG
        // De systeemvraag blijft in de simulator anders over alle schermafdrukken staan.
        if Demo.screen != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        #endif
        Task { await Announcer.askPermission() }
    }

    @discardableResult
    func setBreak(_ paused: Bool) -> Bool {
        finishIfParked()
        guard active != nil else { return false }
        if paused { active?.pause(at: Date()) } else { active?.resume(at: Date()) }
        logbook.log(paused ? "rit gepauzeerd" : "rit hervat")
        if !paused { beginTracking() }
        changed(force: true)
        // Elke pauze geeft een verse Live Activity, zodat de limiet van 8 uur op een lange rit niet in zicht komt.
        if let active, let status { display.renew(status, tripID: active.trip.id) }
        return true
    }

    func update(rangeKm: Double?, stopKm: Double?, stopName: String?) {
        let now = Date()
        if let rangeKm { active?.setRange(km: rangeKm, at: now) }
        active?.setStop(km: stopKm, name: stopName, at: now)
        changed(force: true)
    }

    func applySettings() {
        guard active != nil else { return }
        active?.setPlan(settings.plan, at: Date())
        changed(force: true)
    }

    /// `startOdometer` verbetert de stand bij vertrek, bijvoorbeeld als die een te hoge schatting was.
    func finish(odometer: Int?, startOdometer: Int? = nil, consumption: Double?, price: Double?) {
        guard var trip = active?.finished(at: Date()) else { return }
        saveRoute(closing: true)
        if let startOdometer { trip.startOdometer = startOdometer }
        trip.endOdometer = odometer
        trip.consumption = consumption
        trip.pricePerLiter = price
        archive(trip, log: "rit afgerond")
    }

    @discardableResult
    private func archive(_ trip: Trip, log event: StaticString) -> Bool {
        var trip = trip
        // Alleen vanzelf begonnen ritten. Wie zelf startte, heeft de soort al gekozen.
        if active?.trip.needsReview == true, let purpose = PlaceRules.suggestedPurpose(for: trip, places: places, history: trips) {
            trip.purpose = purpose
        }
        let updated = [trip] + trips
        // Eerst de rit veilig wegschrijven, daarna pas de lopende rit wissen.
        guard save(trips: updated) else { return false }
        trips = updated
        logbook.log(event)
        close()
        if let end = trip.endedAt {
            if let tripArchived { tripArchived(end) } else { unreportedEnd = end }
        }
        Task { await fillAddresses() }
        return true
    }

    func discard() {
        if let id = active?.trip.id { store.deleteRoute(id) }
        logbook.log("rit weggegooid")
        close()
    }

    private func close() {
        active = nil
        save { try store.save(active: nil) }
        endTracking()
        watchForRestart()
        announcer.cancelBreak()
        announcer.cancelGPSWarning()
        display.end(last: lastTrip)
    }

    // MARK: - Ritten vanzelf

    enum AutoStart { case started, resumed, alreadyRunning, unreadable }

    /// Voor de opdracht *Start rit* en de knop in de melding.
    @discardableResult
    func startAutomatically() -> AutoStart {
        reloadIfNeeded()
        // Met een onleesbare lopende rit zou een nieuwe rit die overschrijven.
        guard !needsReload else { return .unreadable }
        finishIfParked()
        if let current = active {
            guard current.finishesWhenParked else { return .alreadyRunning }
            active?.returnToCar(at: Date())
            logbook.log("rit hervat na verbinden")
            beginTracking()
            changed(force: true)
            if let status { display.renew(status, tripID: current.trip.id) }
            return .resumed
        }
        // Geen kilometerstand: een schatting mag nooit als echte stand in de rit komen.
        start(TripStart(), automatically: true)
        // Weigert iOS de GPS op de achtergrond, dan slaapt de app. Een geplande melding komt dan toch.
        announcer.scheduleGPSWarning(after: 90)
        return .started
    }

    /// De telefoon verliest de auto. Pas na 30 minuten stilstand is de rit klaar.
    @discardableResult
    func leaveCar() -> Bool {
        reloadIfNeeded()
        finishIfParked()
        guard let id = active?.trip.id else { return false }
        active?.leaveCar(at: Date())
        logbook.log("auto verlaten, rit gepauzeerd")
        changed(force: true)
        if let status { display.renew(status, tripID: id) }
        return true
    }

    /// Rondt af op het moment van aankomst, zonder kilometerstand. De soort moet nog nagekeken worden.
    @discardableResult
    func finishAutomatically() -> Trip? {
        reloadIfNeeded()
        guard var trip = active?.finished(at: Date()) else { return nil }
        trip.needsReview = true
        saveRoute(closing: true)
        return archive(trip, log: "rit vanzelf afgerond") ? trip : nil
    }

    @discardableResult
    private func finishIfParked() -> Bool {
        guard let current = active, current.isFinishDue(at: Date()), let trip = finishAutomatically() else { return false }
        let distance = trip.distanceKm > 0 ? "\(Dutch.number(trip.distanceKm)) km" : "afstand onbekend"
        let body = if trip.endMissing == true {
            "De opname stopte tijdens het rijden. Kijk de rit na."
        } else if current.finishesWhenParked {
            "Klopt de soort?"
        } else {
            "Je was vergeten af te ronden. Kijk de rit na."
        }
        announcer.notify("Rit bewaard: \(distance)", body, id: "bewaard")
        return true
    }

    /// Alleen een voorstel: je kunt ook in de trein zitten.
    private func suggestDrive(_ samples: [GeoSample]) {
        guard settings.detectsDrives, authorization == .authorizedAlways, UIApplication.shared.applicationState != .active,
              let sample = samples.last,
              DriveDetection.shouldSuggest(sample, lastArrival: trips.first?.end, lastSuggestion: settings.lastDriveSuggestion,
                                           now: Date()) else { return }
        settings.lastDriveSuggestion = Date()
        announcer.suggestDrive()
        logbook.log("rit voorgesteld na verplaatsing")
    }

    /// Na het wijzigen van de instelling *Herken ritten zonder CarPlay*.
    func applyDriveDetection() { watchForRestart() }

    /// Een opdracht op de achtergrond mag de app pas laten slapen als de Live Activity bij is.
    func settle() async { await display.settle() }

    // MARK: - Rittenregistratie

    private func update(_ trip: Trip) {
        guard let index = trips.firstIndex(where: { $0.id == trip.id }), trips[index] != trip else { return }
        trips[index] = trip
        save(trips: trips)
    }

    /// Naar de prullenbak, met behoud van de route. Eerst daar wegschrijven, dan pas uit de lijst.
    func delete(_ trip: Trip) {
        guard let current = trips.first(where: { $0.id == trip.id }) else { return }
        let before = deletedTrips
        guard replace(deleted: [DeletedTrip(trip: current, deletedAt: Date())] + before.filter { $0.id != current.id }) else { return }
        let updated = trips.filter { $0.id != current.id }
        guard save(trips: updated) else {
            replace(deleted: before)
            return
        }
        trips = updated
        if active == nil { display.end(last: lastTrip) }
    }

    @discardableResult
    func restoreDeleted(_ id: UUID) -> Bool {
        guard let entry = deletedTrips.first(where: { $0.id == id }) else { return false }
        // Kwam de rit al terug uit een back-up, dan alleen de prullenbak opruimen.
        if !trips.contains(where: { $0.id == id }) {
            let updated = Self.newestFirst(trips + [entry.trip])
            guard save(trips: updated) else { return false }
            trips = updated
            if active == nil { display.end(last: lastTrip) }
        }
        return replace(deleted: deletedTrips.filter { $0.id != id })
    }

    func emptyDeleted() { remove(deleted: deletedTrips) }

    /// Na 30 dagen verdwijnt een verwijderde rit echt, met zijn route.
    func purgeDeleted(now: Date = Date()) {
        // Nog niet alles gelezen: dan wacht opruimen, zonder melding.
        guard !needsReload else { return }
        remove(deleted: deletedTrips.filter { $0.isExpired(now: now) })
    }

    private func remove(deleted gone: [DeletedTrip]) {
        let ids = Set(gone.map(\.id))
        guard !ids.isEmpty, replace(deleted: deletedTrips.filter { !ids.contains($0.id) }) else { return }
        // Een rit die ook weer in de lijst staat, houdt zijn route.
        for id in ids where !trips.contains(where: { $0.id == id }) { store.deleteRoute(id) }
    }

    @discardableResult
    private func replace(deleted list: [DeletedTrip]) -> Bool {
        guard saveList({ try store.save(deleted: list) }) else { return false }
        deletedTrips = list
        return true
    }

    /// Andere vertrek- en aankomsttijd. De lijst blijft op begintijd gesorteerd.
    @discardableResult
    func setTimes(_ id: UUID, start: Date, end: Date) -> Bool {
        guard let current = trips.first(where: { $0.id == id }),
              let changed = TripEditing.retimed(current, start: start, end: end, now: Date()) else { return false }
        let updated = Self.newestFirst(trips.filter { $0.id != id } + [changed])
        guard save(trips: updated) else { return false }
        trips = updated
        if active == nil { display.end(last: lastTrip) }
        return true
    }

    /// Een achteraf ingevoerde rit.
    @discardableResult
    func add(_ trip: Trip) -> Bool {
        let updated = Self.newestFirst(trips + [trip])
        guard save(trips: updated) else { return false }
        trips = updated
        if active == nil { display.end(last: lastTrip) }
        return true
    }

    /// Voegt twee ritten met hun routes samen onder het id van de vroegste.
    /// Eerst de nieuwe route, dan de rittenlijst, pas daarna verdwijnt de oude route.
    @discardableResult
    func merge(_ a: Trip, _ b: Trip, purpose: TripPurpose? = nil) async -> Bool {
        let store = store, idA = a.id, idB = b.id
        let read = Task.detached {
            let textA = try store.routeText(idA), textB = try store.routeText(idB)
            return (a: textA, b: textB, both: Route.merged(textA, textB))
        }
        guard let texts = try? await read.value else { return routeUnreadable() }
        // Tijdens het lezen kan er iets zijn veranderd, dus reken met de ritten van nu.
        guard let nowA = trips.first(where: { $0.id == idA }), let nowB = trips.first(where: { $0.id == idB }),
              let merged = TripEditing.merge(nowA, nowB, purpose: purpose) else { return false }
        let absorbed = merged.id == idA ? idB : idA
        let previous = merged.id == idA ? texts.a : texts.b
        if !texts.both.isEmpty {
            guard save({ try store.save(routeText: texts.both, for: merged.id) }) else { return false }
        }
        let updated = Self.newestFirst(trips.filter { $0.id != idA && $0.id != idB } + [merged])
        // Eerst de reizen: een id te veel doet niets, een rit die uit zijn reis valt wel.
        guard extendJourneys(with: merged.id, ifContains: [idA, idB]) else { return false }
        guard save(trips: updated) else {
            // De ritten zijn niet veranderd, dus de route van de eerste ook niet.
            if previous.isEmpty { store.deleteRoute(merged.id) } else { try? store.save(routeText: previous, for: merged.id) }
            return false
        }
        trips = updated
        store.deleteRoute(absorbed)
        if active == nil { display.end(last: lastTrip) }
        return true
    }

    /// Knipt een rit in twee. Het eerste deel houdt het id, het tweede krijgt een nieuw id.
    @discardableResult
    func split(_ trip: Trip, at time: Date) async -> Bool {
        let store = store, id = trip.id
        let read = Task.detached { Route(text: try store.routeText(id)) }
        guard let route = try? await read.value else { return routeUnreadable() }
        guard let current = trips.first(where: { $0.id == id }),
              let parts = TripEditing.split(current, at: time, route: route) else { return false }
        let halves = route.split(at: parts.second.startedAt)
        if !halves.second.isEmpty {
            guard save({ try store.save(routeText: halves.second, for: parts.second.id) }) else { return false }
        }
        let updated = Self.newestFirst(trips.filter { $0.id != current.id } + [parts.first, parts.second])
        guard extendJourneys(with: parts.second.id, ifContains: [current.id]) else { return false }
        guard save(trips: updated) else {
            store.deleteRoute(parts.second.id)
            return false
        }
        trips = updated
        // Pas nu de oude route inkorten. Mislukt dat, dan staat er een stuk te veel op de kaart en is er niets weg.
        if !halves.second.isEmpty { save { try store.save(routeText: halves.first, for: current.id) } }
        if active == nil { display.end(last: lastTrip) }
        return true
    }

    private func routeUnreadable() -> Bool {
        problem = "De route is niet te lezen. Je ritten zijn niet veranderd."
        return false
    }

    private static func newestFirst(_ trips: [Trip]) -> [Trip] { trips.sorted { $0.startedAt > $1.startedAt } }

    /// Leest de route buiten het hoofdscherm om, want een dag rijden is een flink bestand.
    func route(of id: UUID) async -> Route {
        let store = store
        return await Task.detached { store.loadRoute(id) }.value
    }

    /// Schrijft alles behalve de lopende rit naar één bestand om te delen.
    func backupFile() async throws -> URL {
        let store = store, trips = trips, refuels = refuels, car = car, places = places, garageData = garage.data, journeys = journeys
        return try await Task.detached {
            let now = Date()
            let data = try store.backup(trips: trips, refuels: refuels, car: car, places: places, garage: garageData,
                                        journeys: journeys, at: now).encoded()
            let file = URL.temporaryDirectory.appending(path: Backup.fileName(at: now, timeZone: .current))
            // Met documenten erin is het bestand net zo gevoelig als de documenten zelf.
            try data.write(to: file, options: [.atomic, garageData.attachmentNames.isEmpty ? .completeFileProtectionUntilFirstUserAuthentication : .completeFileProtection])
            return file
        }.value
    }

    // MARK: - Terugzetten

    /// Leest een back-upbestand en rekent uit wat erbij zou komen. Er verandert nog niets.
    func inspect(backup url: URL) async throws -> (Backup, Backup.Restore) {
        let backup = try await Task.detached { try Backup.decode(BackupFiles.read(url)) }.value
        return (backup, plan(restoring: backup))
    }

    /// Rekent opnieuw, want sinds de controle kan er een rit zijn bijgekomen. De lopende rit blijft zoals hij is.
    func apply(_ backup: Backup) -> Bool {
        let restore = plan(restoring: backup)
        // De ritten als laatste, net als bij het bewaren daarvan.
        guard !needsReload, garage.restore(backup), save({ try store.save(restore: restore, photo: backup.photo) }) else { return false }
        trips = restore.trips
        refuels = restore.refuels
        car = restore.car
        places = restore.places
        journeys = restore.journeys
        carPhoto = store.loadPhoto().flatMap(UIImage.init)
        // Een rit die uit de back-up terugkwam, hoort niet ook nog in de prullenbak.
        let present = Set(trips.map(\.id))
        if deletedTrips.contains(where: { present.contains($0.id) }) {
            replace(deleted: deletedTrips.filter { !present.contains($0.id) })
        }
        logbook.log("back-up teruggezet")
        if active == nil { display.end(last: lastTrip) }
        return true
    }

    private func plan(restoring backup: Backup) -> Backup.Restore {
        backup.restore(into: trips, refuels: refuels, car: car, places: places, journeys: journeys,
                       existingRoutes: store.existingRoutes())
    }

    // MARK: - Herinneringen aan APK en onderhoud

    func planReminders() {
        guard settings.garageReminders else { return }
        GarageNotifications.schedule(GarageNotifications.plan(car: car, odometer: odometer(), settings: settings, now: Date()))
    }

    /// Geeft `false` als meldingen voor de app uit staan.
    @discardableResult
    func setGarageReminders(_ on: Bool) async -> Bool {
        guard on else {
            settings.garageReminders = false
            GarageNotifications.cancel(settings: settings)
            return true
        }
        guard await testPermission() else { return false }
        settings.garageReminders = true
        planReminders()
        return true
    }

    // MARK: - Vaste plekken

    /// Voegt een plek toe of werkt hem bij.
    @discardableResult
    func save(_ place: KnownPlace) -> Bool {
        var updated = places
        if let index = updated.firstIndex(where: { $0.id == place.id }) { updated[index] = place } else { updated.append(place) }
        return replace(places: updated)
    }

    func delete(_ place: KnownPlace) { replace(places: places.filter { $0.id != place.id }) }

    @discardableResult
    private func replace(places list: [KnownPlace]) -> Bool {
        guard saveList({ try store.save(places: list) }) else { return false }
        places = list
        return true
    }

    // MARK: - Reizen

    /// Reizen zijn niet meer te zien, maar een samengevoegde of gesplitste rit blijft bij zijn reis horen.
    private func extendJourneys(with new: UUID, ifContains old: [UUID]) -> Bool {
        var updated = journeys
        for index in updated.indices { updated[index].include(new, ifContains: old) }
        guard updated != journeys else { return true }
        guard saveList({ try store.save(journeys: updated) }) else { return false }
        journeys = updated
        return true
    }

    // MARK: - Auto

    func save(_ new: Car) {
        guard new != car else { return }
        car = new
        vehicle.plateChanged(to: new.plate)
        save { try store.save(car: new) }
    }

    func setCarPhoto(_ data: Data?) {
        guard save({ try store.save(photo: data) }) else { return }
        carPhoto = data.flatMap(UIImage.init)
    }

    // MARK: - Gegevens uit het portaal van Volkswagen

    enum Adoption: Equatable { case adopted, lower(known: Int), older, failed }

    /// Wat er na een import is gebeurd. `nil` bij een onderdeel dat ontbreekt of geen meetmoment heeft.
    struct PortalOutcome: Equatable {
        var stored = true
        var odometer: Adoption?
        var fuel: FuelAdoption?
    }

    /// Bewaart de metingen en neemt kilometerstand en tank meteen over. Onderhoud niet: dat vervangt wat je zelf invulde.
    func importPortal(_ fields: [PortalField], values: CarData) -> PortalOutcome {
        var outcome = PortalOutcome()
        let merged = PortalData.merge(portalFields, with: fields)
        if merged != portalFields {
            outcome.stored = saveList { try store.save(portalFields: merged) }
            if outcome.stored { portalFields = merged }
        }
        if let reading = values.odometer, let date = reading.measuredAt { outcome.odometer = adoptOdometer(reading.value, at: date) }
        if let measurement = values.fuelMeasurement { outcome.fuel = adoptFuel(measurement) }
        return outcome
    }

    /// Wat je al hebt overgenomen, blijft bij de auto staan.
    func clearPortalData() {
        guard save({ try store.deletePortalFields() }) else { return }
        portalFields = []
    }

    /// Alleen als de stand niet lager is dan wat je al noteerde.
    func adoptOdometer(_ km: Int, at date: Date) -> Adoption {
        // Dezelfde stand nog eens uit een ouder bestand mag het moment niet terugzetten.
        if car.odometerReading == km, let saved = car.odometerReadAt, saved >= date { return .adopted }
        let all = trips + (active.map { [$0.trip] } ?? [])
        if let last = CarEstimate.lastReading(trips: all, refuels: refuels, car: car) {
            guard km >= last.km else { return .lower(known: last.km) }
            // Een latere stand gaat bij het rekenen voor, dus deze zou niets doen.
            guard date >= last.date || km == last.km else { return .older }
        }
        var new = car
        new.odometerReading = km
        new.odometerReadAt = min(date, Date())
        guard saveList({ try store.save(car: new) }) else { return .failed }
        car = new
        return .adopted
    }

    enum FuelAdoption: Equatable { case adopted, refuelled(at: Date), older, failed }

    /// Niet als er na de meting al is getankt, of als er een nieuwere meting is bewaard.
    func adoptFuel(_ measurement: CarData.FuelMeasurement) -> FuelAdoption {
        if let later = refuels.map(\.date).filter({ $0 > measurement.readAt }).max() { return .refuelled(at: later) }
        if let saved = car.portalFuelReadAt, saved > measurement.readAt { return .older }
        var new = car
        new.portalFuelPercent = measurement.percent
        new.portalRangeKm = measurement.rangeKm
        new.portalFuelReadAt = min(measurement.readAt, Date())
        new.fuelFromDashboard = nil
        guard saveList({ try store.save(car: new) }) else { return .failed }
        car = new
        // Wat je zelf van het dashboard invulde, gaat voor. Was er nog geen bereik, dan is er nu wel een.
        if let active, active.rangeKm == nil || active.rangeIsEstimate { estimateRange() }
        return .adopted
    }

    // MARK: - Van het dashboard

    /// Zelf overgetikte standen van nu. Een van beide mag ontbreken.
    @discardableResult
    func saveDashboard(odometer: Int?, rangeKm: Int?) -> Bool {
        finishIfParked()
        let now = Date()
        var new = car
        if let odometer {
            new.odometerReading = odometer
            new.odometerReadAt = now
        }
        if let rangeKm {
            new.portalRangeKm = rangeKm
            new.portalFuelPercent = nil
            new.portalFuelReadAt = now
            new.fuelFromDashboard = true
        }
        guard saveList({ try store.save(car: new) }) else { return false }
        car = new
        if let rangeKm, active != nil {
            active?.setRange(km: Double(rangeKm), at: now)
            changed(force: true)
        }
        return true
    }

    /// Vervangt alleen wat bekend is: de kilometers, de datum of allebei.
    func adoptService(_ plan: ServicePlan) -> Bool {
        var new = car
        new.serviceKm = plan.km ?? car.serviceKm
        new.serviceDate = plan.date ?? car.serviceDate
        guard saveList({ try store.save(car: new) }) else { return false }
        car = new
        return true
    }

    // MARK: - Tanken

    /// Voegt een tankbeurt toe of werkt hem bij. Een nieuwe actieradius geldt meteen voor de lopende rit.
    /// Zonder actieradius schat de app het bereik van die rit opnieuw.
    @discardableResult
    func save(_ refuel: Refuel, rangeKm: Double? = nil) -> Bool {
        let isNew = !refuels.contains { $0.id == refuel.id }
        let updated = (refuels.filter { $0.id != refuel.id } + [refuel]).sorted { $0.date > $1.date }
        guard save(refuels: updated) else { return false }
        refuels = updated
        if let rangeKm, active != nil {
            active?.setRange(km: rangeKm, at: Date())
            changed(force: true)
        } else if let current = active, current.rangeIsEstimate || isNew && refuel.date >= current.trip.startedAt {
            // Het bewerken van een oude bon mag een zelf ingevulde actieradius niet vervangen.
            estimateRange()
        }
        return true
    }

    private func estimateRange() {
        guard let current = active else { return }
        let now = Date()
        if let fuel = CarEstimate.current(car: car, trips: trips, refuels: refuels, active: current.trip, now: now) {
            active?.setRange(km: fuel.rangeKm, at: now, estimated: true)
        } else if current.rangeIsEstimate {
            active?.clearRange()
        } else {
            return
        }
        changed(force: true)
    }

    func delete(_ refuel: Refuel) {
        let updated = refuels.filter { $0.id != refuel.id }
        guard save(refuels: updated) else { return }
        refuels = updated
        if active?.rangeIsEstimate == true { estimateRange() }
    }

    func refuels(during trip: Trip) -> [Refuel] {
        refuels.filter { $0.date >= trip.startedAt && $0.date <= (trip.endedAt ?? .distantFuture) }
    }

    /// Stand tijdens een rit, ook zonder ingevulde beginstand. Alleen een schatting; de teller in de auto is leidend.
    var estimatedOdometer: Int? {
        active.flatMap { odometer(active: $0.trip) }
    }

    /// Zoekt het tankstation waar je nu staat. De plek gaat daarvoor naar Apple Kaarten.
    func stationHere() async -> (name: String, place: Place)? {
        guard let location = await currentLocation() else { return nil }
        let here = Place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 250)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation])
        guard let items = try? await MKLocalSearch(request: request).start().mapItems,
              let nearest = items.min(by: { $0.location.distance(from: location) < $1.location.distance(from: location) }) else {
            return ("", here)
        }
        return (nearest.name ?? "", Place(latitude: nearest.location.coordinate.latitude, longitude: nearest.location.coordinate.longitude,
                                          address: nearest.address?.fullAddress.replacingOccurrences(of: "\n", with: ", ")))
    }

    /// Bevestigt in één keer de soort van de nagekeken ritten, met één keer opslaan.
    @discardableResult
    func confirmReview(_ purposes: [UUID: TripPurpose]) -> Bool {
        let updated = TripReview.apply(purposes, to: trips)
        guard updated != trips else { return true }
        guard save(trips: updated) else { return false }
        trips = updated
        return true
    }

    /// Zoekt ontbrekende adressen van ritten en tankbeurten op.
    func fillAddresses() async { await addresses.run(self) }

    func edit(_ id: UUID, _ change: (inout Trip) -> Void) {
        guard var trip = trips.first(where: { $0.id == id }) else { return }
        change(&trip)
        update(trip)
    }

    // MARK: - Levensloop

    func becameActive() {
        logbook.log("app in beeld")
        reloadIfNeeded()
        garage.reloadIfNeeded()
        planReminders()
        Task { await vehicle.checkIfDue(using: self) }
        autoBackup.retryIfNeeded()
        announcer.cancelGPSWarning()
        finishIfParked()
        purgeDeleted()
        if let active {
            // Een GPS-sessie die op de achtergrond begon, kan door iOS beperkt zijn. In beeld start hij opnieuw.
            if active.stillSeconds(at: Date()) < ActiveTrip.abandonSeconds {
                if isTracking { endTracking() }
                beginTracking()
            }
            tick()
            if let status { display.renew(status, tripID: active.trip.id) }
        }
        Task { await fillAddresses() }
    }

    private func reloadIfNeeded() {
        guard needsReload else { return }
        needsReload = false
        problem = nil
        load()
    }

    func enteredBackground() {
        saveActive()
        autoBackup.flush()
        planReminders()
    }

    // MARK: - Opnemen na een herstart

    var wakesAfterRestart: Bool { authorization == .authorizedAlways }
    /// iOS toont de vraag om Altijd maar één keer. Daarna kan het alleen nog via Instellingen.
    var canAskAlways: Bool { !settings.askedAlways && (authorization == .notDetermined || authorization == .authorizedWhenInUse) }

    func requestAlways() {
        settings.askedAlways = true
        manager.requestAlwaysAuthorization()
    }

    /// Met Altijd start iOS een afgesloten app weer na een grotere verplaatsing. Alleen tijdens een rit,
    /// of zonder rit als *Herken ritten zonder CarPlay* aan staat.
    private func watchForRestart() {
        let needed = active.map { $0.stillSeconds(at: Date()) < ActiveTrip.abandonSeconds } ?? settings.detectsDrives
        if authorization == .authorizedAlways, needed {
            manager.startMonitoringSignificantLocationChanges()
        } else {
            manager.stopMonitoringSignificantLocationChanges()
        }
    }

    private static func describe(_ status: CLAuthorizationStatus) -> StaticString {
        switch status {
        case .authorizedAlways: "toestemming locatie: altijd"
        case .authorizedWhenInUse: "toestemming locatie: bij gebruik"
        case .denied: "toestemming locatie: geweigerd"
        case .restricted: "toestemming locatie: beperkt"
        case .notDetermined: "toestemming locatie: nog niet gevraagd"
        @unknown default: "toestemming locatie: onbekend"
        }
    }

    private func beginTracking() {
        guard active != nil else { return }
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        if hasLocationAccess, !isTracking {
            isTracking = true
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            backgroundSession = CLBackgroundActivitySession()
            manager.startUpdatingLocation()
            logbook.log("tracking begonnen")
        }
        watchForRestart()
        if clock == nil {
            // In de file komen er geen nieuwe GPS-punten. De klok houdt de pauzemelding dan op tijd.
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(20))
                    guard !Task.isCancelled else { return }
                    self?.tick()
                }
            }
        }
    }

    private func endTracking() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        if isTracking { logbook.log("tracking gestopt") }
        isTracking = false
        clock?.cancel()
        clock = nil
    }

    private func tick() {
        // Eerst: na uren stilstand moet de rit afgerond worden, niet alleen gepauzeerd.
        guard !finishIfParked(), let current = active else { return }
        let now = Date()
        if current.stillSeconds(at: now) >= ActiveTrip.abandonSeconds {
            // Alleen als het bewaren niet lukte: spaar dan in elk geval de accu.
            if isTracking {
                endTracking()
                watchForRestart()
            }
            return
        }
        handle(active?.check(at: now) ?? [])
        if active != nil, isTracking { duringTrip() }
    }

    func receive(_ samples: [GeoSample]) {
        guard active != nil else { return suggestDrive(samples) }
        let hadPosition = active?.anchor != nil
        let events = active?.receive(samples, now: Date()) ?? []
        if !hadPosition, active?.anchor != nil { announcer.cancelGPSWarning() }
        handle(events)
    }

    private func handle(_ events: [TripEvent]) {
        for event in events {
            switch event {
            case .breakDue(let minutes):
                announce("Tijd voor een pauze", "Je rijdt \(Dutch.duration(Double(minutes) * 60)) zonder pauze.",
                         spoken: "Tijd voor een pauze. Je rijdt al \(Self.spoken(minutes)).")
            case .lowRange(let km):
                announce("Bereik laag", "Nog ongeveer \(km) km. Kijk op het dashboard en ga tanken.",
                         spoken: "Je geschatte bereik is nog \(km) kilometer. Tijd om te tanken.")
            case .automaticBreak:
                logbook.log("rit gepauzeerd na stilstand")
                changed(force: true)
            case .automaticResume:
                logbook.log("rit hervat door wegrijden")
                changed(force: true)
            case .stillParked:
                announcer.notify("Ben je aangekomen?", "Rond je rit af in Polo Pilot, of rijd straks gewoon verder.", id: "aankomst")
            case .finishDue:
                finishIfParked()
            }
        }
        changed(force: false)
    }

    private func announce(_ title: String, _ body: String, spoken: String) {
        guard let active, let status else { return }
        announcer.cancelBreak()
        display.show(status, tripID: active.trip.id, alert: (title, body))
        if settings.speaks { announcer.speak(spoken) }
    }

    func testAnnouncement() { announcer.speak("Dit is Polo Pilot. Zo klinkt een melding onderweg.") }

    /// Vraagt toestemming voor meldingen. `false` als ze uit staan.
    func testPermission() async -> Bool { await Announcer.askPermission() }

    func testNotification() async -> Bool {
        guard await testPermission() else { return false }
        announcer.notify("Polo Pilot", "Zo ziet een melding over je rit eruit.", id: Announcer.testID)
        return true
    }

    private static func spoken(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        let restText = rest == 0 ? "" : rest == 1 ? "1 minuut" : "\(rest) minuten"
        guard hours > 0 else { return restText }
        return "\(hours) uur" + (rest == 0 ? "" : " en " + restText)
    }

    private func changed(force: Bool) {
        guard let active, let status else { return }
        display.show(status, tripID: active.trip.id, force: force)
        // Wie al een kwartier stilstaat, krijgt geen geplande aansporing. Rijdt hij weer, dan komt die terug.
        let parked = active.idleSeconds(at: Date()) >= ActiveTrip.autoBreakSeconds
        if force || parked != isParked {
            isParked = parked
            announcer.scheduleBreak(at: active.pausedAt == nil && !parked ? active.breakDueAt : nil)
        }
        if force || Date().timeIntervalSince(lastSave) >= 15 { saveActive() }
    }

    private func saveActive() {
        // Eerst de route, dan de rit. Andersom zou een crash ertussen een stuk route kosten.
        saveRoute()
        guard let active else { return }
        lastSave = Date()
        save { try store.save(active: active) }
    }

    private func saveRoute(closing: Bool = false) {
        guard settings.recordsRoute else {
            active?.skipRoute()
            return
        }
        guard var current = active else { return }
        let points = current.takeRoute(closing: closing)
        guard !points.isEmpty else { return }
        // Lukt het wegschrijven niet, dan blijven de punten in de lopende rit staan voor de volgende poging.
        guard save({ try store.append(route: points, to: current.trip.id) }) else { return }
        active = current
    }

    @discardableResult
    private func save(trips list: [Trip]) -> Bool { saveList { try store.save(trips: list) } }

    @discardableResult
    private func save(refuels list: [Refuel]) -> Bool { saveList { try store.save(refuels: list) } }

    /// Was een bestand nog niet te lezen, dan is de lijst in de app niet compleet en mag hij het bestand niet overschrijven.
    private func saveList(_ work: () throws -> Void) -> Bool {
        guard !needsReload else {
            problem = "Je gegevens zijn nog niet geladen. Sluit de app en open hem opnieuw."
            return false
        }
        return save(work)
    }

    @discardableResult
    private func save(_ work: () throws -> Void) -> Bool {
        do {
            try work()
            return true
        } catch {
            logbook.log("opslagfout", code: (error as NSError).code)
            problem = "Opslaan lukt niet. Controleer de vrije ruimte op je iPhone."
            return false
        }
    }

    // MARK: - Eenmalige positie voor tankprijzen

    func currentLocation() async -> CLLocation? {
        if let anchor = active?.anchor, Date().timeIntervalSince(anchor.time) < 120 {
            return CLLocation(latitude: anchor.latitude, longitude: anchor.longitude)
        }
        // Tijdens een rit loopt de GPS al. Staat de auto stil, dan klopt de laatste plek nog.
        if isTracking { return manager.location }
        guard authorization != .denied, authorization != .restricted else { return nil }
        return await withCheckedContinuation { continuation in
            locationRequests.append(continuation)
            // Loopt er al een aanvraag, dan wacht deze gewoon mee.
            guard locationRequests.count == 1 else { return }
            if authorization == .notDetermined {
                manager.requestWhenInUseAuthorization()
                // Lezen en beantwoorden van de toestemmingsvraag kost tijd.
                expireLocationRequests(after: .seconds(60))
            } else {
                requestLocation()
            }
        }
    }

    private func requestLocation() {
        manager.requestLocation()
        expireLocationRequests(after: .seconds(15))
    }

    private func expireLocationRequests(after limit: Duration) {
        locationTimeout?.cancel()
        locationTimeout = Task { [weak self] in
            try? await Task.sleep(for: limit)
            guard !Task.isCancelled else { return }
            self?.answer(nil)
        }
    }

    /// Hervat elke wachtende precies één keer. Een late melding van de GPS vindt een lege lijst.
    private func answer(_ location: CLLocation?) {
        locationTimeout?.cancel()
        locationTimeout = nil
        let waiting = locationRequests
        locationRequests = []
        for request in waiting { request.resume(returning: location) }
    }

    #if DEBUG
    func loadDemo(portalFields: [PortalField]) { self.portalFields = portalFields }

    func loadDemo(active: ActiveTrip?, trips: [Trip], refuels: [Refuel], route: [RoutePoint], places: [KnownPlace]) {
        self.active = active
        self.trips = trips
        self.refuels = refuels
        self.places = places
        if let id = trips.first?.id {
            store.deleteRoute(id)
            try? store.append(route: route, to: id)
        }
        if let active, let status { display.renew(status, tripID: active.trip.id, always: true) }
    }
    #endif
}

extension TripController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let samples = locations.map {
            GeoSample(time: $0.timestamp, latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude,
                      accuracy: $0.horizontalAccuracy, speed: $0.speed >= 0 ? $0.speed : nil,
                      altitude: $0.verticalAccuracy > 0 ? $0.altitude : nil)
        }
        Task { @MainActor in
            self.lastGPSError = nil
            if let last = samples.last { self.answer(CLLocation(latitude: last.latitude, longitude: last.longitude)) }
            self.receive(samples)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let precise = manager.accuracyAuthorization == .fullAccuracy
        Task { @MainActor in
            if status != self.authorization { self.logbook.log(Self.describe(status)) }
            self.authorization = status
            self.isPrecise = precise
            self.watchForRestart()
            if self.hasLocationAccess {
                if self.active != nil, !self.isTracking, self.active?.pausedAt == nil { self.beginTracking() }
                if !self.locationRequests.isEmpty { self.requestLocation() }
            } else if status != .notDetermined {
                self.answer(nil)
                if self.isTracking {
                    self.manager.stopUpdatingLocation()
                    self.isTracking = false
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as NSError).code
        Task { @MainActor in
            // Zonder ontvangst herhaalt iOS dezelfde fout; één regel per soort is genoeg.
            if code != self.lastGPSError { self.logbook.log("gps-fout", code: code) }
            self.lastGPSError = code
            self.answer(nil)
        }
    }
}
