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

/// Verbindt GPS, opslag, meldingen en CarPlay met de rekenregels in `ActiveTrip`.
@MainActor
@Observable
final class TripController: NSObject {
    private(set) var active: ActiveTrip?
    private(set) var trips: [Trip] = []
    private(set) var refuels: [Refuel] = []
    private(set) var car = Car()
    private(set) var carPhoto: UIImage?
    private(set) var authorization: CLAuthorizationStatus
    private(set) var isPrecise = true
    private(set) var isTracking = false
    var problem: String?

    let settings: Settings
    private let store: TripStore
    private let display: LiveTripDisplay
    private let announcer: Announcer
    private let manager = CLLocationManager()
    private var backgroundSession: CLBackgroundActivitySession?
    private var clock: Task<Void, Never>?
    private var lastSave = Date.distantPast
    private var locationRequest: CheckedContinuation<CLLocation?, Never>?

    init(store: TripStore = .standard, settings: Settings = Settings()) {
        self.store = store
        self.settings = settings
        let announcer = Announcer()
        self.announcer = announcer
        display = LiveTripDisplay(announcer: announcer)
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 25
        manager.pausesLocationUpdatesAutomatically = false
        do { trips = try store.loadTrips() } catch { problem = "De eerdere ritten zijn onleesbaar. Het bestand is apart bewaard." }
        do { refuels = try store.loadRefuels() } catch { problem = "De tankbeurten zijn onleesbaar. Het bestand is apart bewaard." }
        do { car = try store.loadCar() ?? Car() } catch { problem = "De gegevens van je auto zijn onleesbaar. Vul ze opnieuw in." }
        carPhoto = store.loadPhoto().flatMap(UIImage.init)
        do { active = try store.loadActive() } catch { problem = "De lopende rit is onleesbaar. Het bestand is apart bewaard." }
        BreakRelay.handler = { [weak self] paused in
            guard let self, setBreak(paused) else { return false }
            await display.settle()
            return true
        }
        if active != nil { beginTracking() } else { display.end(last: lastTrip) }
    }

    var status: TripStatus? { active.map { TripStatus($0, at: Date()) } }
    var hasLocationAccess: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }
    var suggestedOdometer: Int? { trips.first { $0.endOdometer != nil }?.endOdometer }
    private var lastTrip: LastTrip? {
        trips.first.map { LastTrip(km: $0.distanceKm, endedAt: $0.endedAt ?? $0.startedAt) }
    }

    // MARK: - Rit

    func start(_ input: TripStart) {
        guard active == nil else { return }
        let now = Date()
        var new = ActiveTrip(trip: Trip(purpose: input.purpose, startedAt: now, startOdometer: input.odometer), plan: settings.plan)
        if let range = input.rangeKm { new.setRange(km: range, at: now) }
        new.setStop(km: input.stopKm, name: input.stopName, at: now)
        active = new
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
        guard active != nil else { return false }
        if paused { active?.pause(at: Date()) } else { active?.resume(at: Date()) }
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

    func finish(odometer: Int?, consumption: Double?, price: Double?) {
        guard var trip = active?.finished(at: Date()) else { return }
        saveRoute(closing: true)
        trip.endOdometer = odometer
        trip.consumption = consumption
        trip.pricePerLiter = price
        let updated = [trip] + trips
        // Eerst de rit veilig wegschrijven, daarna pas de lopende rit wissen.
        guard save({ try store.save(trips: updated) }) else { return }
        trips = updated
        close()
        Task { await fillAddresses() }
    }

    func discard() {
        if let id = active?.trip.id { store.deleteRoute(id) }
        close()
    }

    private func close() {
        active = nil
        save { try store.save(active: nil) }
        endTracking()
        announcer.cancelBreak()
        display.end(last: lastTrip)
    }

    // MARK: - Rittenregistratie

    private func update(_ trip: Trip) {
        guard let index = trips.firstIndex(where: { $0.id == trip.id }), trips[index] != trip else { return }
        trips[index] = trip
        save { try store.save(trips: trips) }
    }

    func delete(_ trip: Trip) {
        trips.removeAll { $0.id == trip.id }
        guard save({ try store.save(trips: trips) }) else { return }
        store.deleteRoute(trip.id)
        if active == nil { display.end(last: lastTrip) }
    }

    /// Leest de route buiten het hoofdscherm om, want een dag rijden is een flink bestand.
    func route(of id: UUID) async -> Route {
        let store = store
        return await Task.detached { store.loadRoute(id) }.value
    }

    // MARK: - Auto

    func save(_ new: Car) {
        guard new != car else { return }
        car = new
        save { try store.save(car: new) }
    }

    func setCarPhoto(_ data: Data?) {
        guard save({ try store.save(photo: data) }) else { return }
        carPhoto = data.flatMap(UIImage.init)
    }

    // MARK: - Tanken

    /// Voegt een tankbeurt toe of werkt hem bij. Een nieuwe actieradius geldt meteen voor de lopende rit.
    @discardableResult
    func save(_ refuel: Refuel, rangeKm: Double? = nil) -> Bool {
        let updated = (refuels.filter { $0.id != refuel.id } + [refuel]).sorted { $0.date > $1.date }
        guard save({ try store.save(refuels: updated) }) else { return false }
        refuels = updated
        if let rangeKm, active != nil {
            active?.setRange(km: rangeKm, at: Date())
            changed(force: true)
        }
        return true
    }

    func delete(_ refuel: Refuel) {
        let updated = refuels.filter { $0.id != refuel.id }
        if save({ try store.save(refuels: updated) }) { refuels = updated }
    }

    func refuels(during trip: Trip) -> [Refuel] {
        refuels.filter { $0.date >= trip.startedAt && $0.date <= (trip.endedAt ?? .distantFuture) }
    }

    /// Kilometerstand volgens de beginstand plus GPS. Alleen een hulpje; de teller in de auto is leidend.
    var estimatedOdometer: Int? {
        guard let trip = active?.trip, let start = trip.startOdometer else { return nil }
        return start + Int((trip.gpsMeters / 1000).rounded())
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

    /// Zoekt ontbrekende adressen op. Zonder bereik lukt dat bij een volgende keer openen.
    func fillAddresses() async {
        for trip in trips.prefix(20) {
            if let place = trip.start, place.address == nil, let found = await Self.address(of: place) {
                edit(trip.id) { $0.start?.address = found }
            }
            if let place = trip.end, place.address == nil, let found = await Self.address(of: place) {
                edit(trip.id) { $0.end?.address = found }
            }
        }
    }

    func edit(_ id: UUID, _ change: (inout Trip) -> Void) {
        guard var trip = trips.first(where: { $0.id == id }) else { return }
        change(&trip)
        update(trip)
    }

    private static func address(of place: Place) async -> String? {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else { return nil }
        return item.address?.fullAddress.replacingOccurrences(of: "\n", with: ", ")
    }

    // MARK: - Levensloop

    func becameActive() {
        if let active {
            // Een GPS-sessie die op de achtergrond begon, kan door iOS beperkt zijn. In beeld start hij opnieuw.
            if active.idleSeconds(at: Date()) < ActiveTrip.abandonSeconds {
                if isTracking { endTracking() }
                beginTracking()
            }
            tick()
            if let status { display.renew(status, tripID: active.trip.id) }
        }
        Task { await fillAddresses() }
    }

    func enteredBackground() { saveActive() }

    private func beginTracking() {
        guard active != nil else { return }
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        if hasLocationAccess, !isTracking {
            isTracking = true
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            backgroundSession = CLBackgroundActivitySession()
            manager.startUpdatingLocation()
        }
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
        isTracking = false
        clock?.cancel()
        clock = nil
    }

    private func tick() {
        guard let current = active else { return }
        let now = Date()
        if current.idleSeconds(at: now) >= ActiveTrip.abandonSeconds {
            // Vergeten af te ronden: spaar de accu en bewaar het moment waarop de auto stilstond.
            if isTracking {
                if current.pausedAt == nil { active?.pause(at: current.arrival(at: now)) }
                endTracking()
                changed(force: true)
            }
            return
        }
        handle(active?.check(at: now) ?? [])
    }

    func receive(_ samples: [GeoSample]) {
        guard active != nil else { return }
        handle(active?.receive(samples, now: Date()) ?? [])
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
            case .automaticBreak, .automaticResume:
                changed(force: true)
            case .stillParked:
                announcer.notify("Ben je aangekomen?", "Rond je rit af in Polo Pilot, of rijd straks gewoon verder.", id: "aankomst")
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

    private static func spoken(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        let restText = rest == 0 ? "" : rest == 1 ? "1 minuut" : "\(rest) minuten"
        guard hours > 0 else { return restText }
        return "\(hours) uur" + (rest == 0 ? "" : " en " + restText)
    }

    private func changed(force: Bool) {
        guard let active, let status else { return }
        display.show(status, tripID: active.trip.id, force: force)
        if force { announcer.scheduleBreak(at: active.pausedAt == nil ? active.breakDueAt : nil) }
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
    private func save(_ work: () throws -> Void) -> Bool {
        do {
            try work()
            return true
        } catch {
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
        guard authorization != .denied, authorization != .restricted, locationRequest == nil else { return nil }
        return await withCheckedContinuation { continuation in
            locationRequest = continuation
            if authorization == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
        }
    }

    private func answer(_ location: CLLocation?) {
        locationRequest?.resume(returning: location)
        locationRequest = nil
    }

    #if DEBUG
    func loadDemo(active: ActiveTrip?, trips: [Trip], refuels: [Refuel], route: [RoutePoint]) {
        self.active = active
        self.trips = trips
        self.refuels = refuels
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
                      accuracy: $0.horizontalAccuracy, speed: $0.speed >= 0 ? $0.speed : nil)
        }
        Task { @MainActor in
            if let last = samples.last { self.answer(CLLocation(latitude: last.latitude, longitude: last.longitude)) }
            self.receive(samples)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let precise = manager.accuracyAuthorization == .fullAccuracy
        Task { @MainActor in
            self.authorization = status
            self.isPrecise = precise
            if self.hasLocationAccess {
                if self.active != nil, !self.isTracking, self.active?.pausedAt == nil { self.beginTracking() }
                if self.locationRequest != nil { self.manager.requestLocation() }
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
        Task { @MainActor in self.answer(nil) }
    }
}
