#if DEBUG
import Foundation
import PoloCore

/// Fictieve gegevens voor schermafdrukken. Start met `-demo rit`, `-demo startvenster`, enzovoort.
@MainActor
enum Demo {
    private nonisolated static var argument: String? { UserDefaults.standard.string(forKey: "demo") }
    /// Met `-licht` erachter toont hetzelfde scherm het lichte thema.
    nonisolated static var screen: String? { argument.map { $0.replacingOccurrences(of: "-licht", with: "") } }

    static func apply(to controller: TripController) {
        guard let screen else { return }
        // Altijd zetten: de instelling blijft anders staan voor de volgende schermafdruk.
        controller.settings.theme = argument?.hasSuffix("-licht") == true ? .light : .dark
        let isNew = screen == "auto-instellen" || screen == "auto-leeg"
        controller.settings.hidesSetup = !isNew
        controller.settings.lastStartShortcut = isNew ? nil : Date().addingTimeInterval(-3600)
        if screen == "rijden" {
            // Een echte rit met gesimuleerde GPS, om opname op de achtergrond te controleren.
            controller.discard()
            controller.start(TripStart(rangeKm: 310, stopKm: 235, stopName: "Rustplaats"))
            return
        }
        let now = Date()
        var active: ActiveTrip?
        if ["rit", "waarschuwing", "pauze", "auto-rijdt", "ritten-rijdt"].contains(screen) { active = trip(now: now, low: screen == "waarschuwing") }
        if screen == "pauze" { active?.pause(at: now.addingTimeInterval(-600)) }
        if screen == "auto-leeg" { return }
        var car = Car()
        // Klinkers komen niet voor op Nederlandse kentekens, dus dit is van niemand.
        car.plate = "PO-LO-26"
        if screen == "auto-instellen" { car.plate = "" }
        car.inspectionDue = now.addingTimeInterval(400 * 86_400)
        car.serviceKm = 60_000
        car.serviceDate = now.addingTimeInterval(24 * 86_400)
        if screen == "rapport" {
            car.availableFrom = now.addingTimeInterval(-500 * 86_400)
            car.kmRate = 0.25
        }
        let isLease = screen == "leaseauto" || screen == "rapport-lease"
        if isLease {
            car.availableFrom = now.addingTimeInterval(-500 * 86_400)
            (car.isCompanyCar, car.tracksPersonalLimit) = (true, true)
        }
        let showsVolkswagen = screen == "auto-volkswagen" || screen == "auto-midden"
        if showsVolkswagen {
            car.portalFuelPercent = 62
            car.portalFuelReadAt = now.addingTimeInterval(-7200)
        }
        controller.save(car)
        if screen == "getankt" { controller.showsRefuel = true }
        controller.garage.loadDemo(garage(now: now))
        controller.vehicle.loadDemo(vehicle(now: now))
        controller.loadDemo(portalFields: screen.hasPrefix("autodata") || showsVolkswagen ? portalFields(now: now) : [])
        // Alleen in het geheugen, zodat de andere schermen van een vorige start niets overhouden.
        let showsPlaces = screen == "plekken" || screen == "nakijken"
        var all = trips(now: now) + (showsPlaces ? placeTrips(now: now) : [])
        if screen == "auto-volkswagen" {
            // Een korte rit na de meting, zodat de herkomst ook de gereden kilometers noemt.
            var drive = Trip(startedAt: now.addingTimeInterval(-3600))
            drive.endedAt = drive.startedAt.addingTimeInterval(900)
            drive.gpsMeters = 12_000
            all.append(drive)
        }
        if isLease { all = leaseTrips(now: now) }
        controller.loadDemo(active: active, trips: all.sorted { $0.startedAt > $1.startedAt }, refuels: refuels(now: now),
                            route: route(now: now), places: showsPlaces ? places : [])
        // Echt verwijderen, zodat het scherm Onlangs verwijderd iets toont.
        if screen == "verwijderd", let trip = controller.trips.last { controller.delete(trip) }
    }

    static func trip(now: Date, low: Bool) -> ActiveTrip {
        let start = now.addingTimeInterval(-85 * 60)
        var active = ActiveTrip(trip: Trip(startedAt: start, startOdometer: 48_215), plan: TripPlan())
        active.setRange(km: low ? 200 : 430, at: start)
        active.setStop(km: low ? nil : 235, name: low ? nil : "Rustplaats", at: start)
        for minute in 0...84 {
            _ = active.receive([GeoSample(time: start.addingTimeInterval(Double(minute) * 60), latitude: 50 + Double(minute) * 0.0156,
                                          longitude: 9, accuracy: 8, speed: 29)], now: start.addingTimeInterval(Double(minute) * 60))
        }
        return active
    }

    static func trips(now: Date) -> [Trip] {
        var long = Trip(startedAt: now.addingTimeInterval(-3 * 86_400), startOdometer: 47_100)
        long.endedAt = long.startedAt.addingTimeInterval(4.5 * 3600)
        long.endOdometer = 47_512
        long.gpsMeters = 409_300
        long.breaks = [Break(start: long.startedAt.addingTimeInterval(7000), end: long.startedAt.addingTimeInterval(8500))]
        long.consumption = 5.9
        long.pricePerLiter = 1.899
        long.start = Place(latitude: 52.06, longitude: 5.11, address: "Voorbeeldstraat 1, Utrecht")
        long.end = Place(latitude: 50.09, longitude: 8.6, address: "Musterstraße 2, Frankfurt")
        var short = Trip(purpose: .business, startedAt: now.addingTimeInterval(-5 * 86_400))
        short.endedAt = short.startedAt.addingTimeInterval(2400)
        short.gpsMeters = 38_400
        short.start = Place(latitude: 52, longitude: 5, address: "Voorbeeldstraat 1, Utrecht")
        short.end = Place(latitude: 52, longitude: 5, address: "Kantoorweg 10, Amersfoort")
        let older = [(35, 620.0), (68, 410.0), (95, 880.0), (128, 540.0), (155, 300.0)].map { days, km in
            var trip = Trip(startedAt: now.addingTimeInterval(-Double(days) * 86_400))
            trip.endedAt = trip.startedAt.addingTimeInterval(km / 85 * 3600)
            trip.gpsMeters = km * 1000
            return trip
        }
        if screen == "sluitcontrole" {
            // Tussen deze zakelijke rit en de lange rit daarna ontbreken 162 km.
            short.startOdometer = 46_900
            short.endOdometer = 46_938
        }
        return [long, short] + older
    }

    /// Ritten van dit jaar met samen 430 km privé, waarvan één nog na te kijken.
    static func leaseTrips(now: Date) -> [Trip] {
        // Allemaal in dit jaar, ook begin januari.
        let year = Calendar.current.dateInterval(of: .year, for: now)?.start ?? now
        let step = max(60, now.timeIntervalSince(year) / 8)
        let home = Place(latitude: 52.060, longitude: 5.110, address: "Voorbeeldstraat 1, Utrecht")
        let work = Place(latitude: 52.160, longitude: 5.390, address: "Kantoorweg 10, Amersfoort")
        let drives: [(km: Double, purpose: TripPurpose, review: Bool)] = [
            (27, .business, false), (64, .personal, true), (38, .business, false), (182, .personal, false),
            (27, .business, false), (96, .personal, false), (88, .personal, false),
        ]
        var odometer = 12_000
        return drives.enumerated().map { index, drive in
            var trip = Trip(purpose: drive.purpose, startedAt: year.addingTimeInterval(Double(index) * step), startOdometer: odometer)
            odometer += Int(drive.km)
            trip.endedAt = trip.startedAt.addingTimeInterval(min(step, drive.km * 60))
            trip.endOdometer = odometer
            (trip.start, trip.end) = (home, work)
            trip.needsReview = drive.review
            return trip
        }
    }

    /// Grove lijn van Utrecht naar Frankfurt, met een halfuur pauze.
    static func route(now: Date) -> [RoutePoint] {
        let stops: [(Double, Double)] = [(52.06, 5.11), (52.00, 5.95), (51.86, 6.20), (51.53, 6.87), (50.96, 7.06), (50.78, 7.27),
                                         (50.44, 7.83), (50.40, 8.08), (50.09, 8.60)]
        let start = now.addingTimeInterval(-3 * 86_400)
        var points: [RoutePoint] = []
        for leg in 0..<(stops.count - 1) {
            for step in 0..<40 {
                let part = Double(step) / 40, index = Double(leg * 40 + step)
                let driven = index * 46
                // Verzonnen heuvels, zodat de route ook hoogtes heeft.
                let hill: Double = 160 * max(0, sin(index / 23))
                let altitude: Double = 10 + index * 0.9 + hill
                points.append(RoutePoint(time: start.addingTimeInterval(driven < 7000 ? driven : driven + 1500),
                                         latitude: stops[leg].0 + (stops[leg + 1].0 - stops[leg].0) * part,
                                         longitude: stops[leg].1 + (stops[leg + 1].1 - stops[leg].1) * part, speed: 27 + 6 * sin(index / 9),
                                         altitude: altitude))
            }
        }
        return points
    }

    /// Verzonnen gegevens uit het portaal van Volkswagen.
    static func portalFields(now: Date) -> [PortalField] {
        let measured = now.addingTimeInterval(-7200)
        return [
            // Dezelfde velden als een echte Polo, met verzonnen waarden. Die levert geen bereik, deuren of waarschuwingen.
            ("mileage", "48600"), ("fuel_level_current_level", "62"), ("fuel_level__accuracy", "1"),
            ("maintenance_interval_distance_until_inspection", "-11400"), ("maintenance_interval__time_until_inspection", "-214"),
            ("maintenance_interval_distance_until_oil_change", "-11400"), ("maintenance_interval__time_until_oil_change", "-214"),
            ("oil_level_actual_level", "75.0"), ("oil_level_additional_oil_level", "75.0"), ("oil_level_total_max", "1.0"),
            ("short_term_data_average_fuel_consumption", "52"), ("short_term_data_mileage", "212"),
            ("short_term_data_start_mileage", "48388"), ("short_term_data_travel_time", "135"), ("short_term_data_average_speed", "94"),
            ("cycle_data_average_fuel_consumption", "55"), ("cycle_data_mileage", "250"),
            ("cycle_data_start_mileage", "48350"), ("cycle_data_travel_time", "180"), ("cycle_data_average_speed", "83"),
            ("long_term_data_average_fuel_consumption", "58"), ("long_term_data_mileage", "1840"),
            ("long_term_data_start_mileage", "46760"), ("long_term_data_travel_time", "1650"), ("long_term_data_average_speed", "67"),
            ("long_term_data_average_gas_consumption", "0"), ("long_term_data_zero_emission_distance", "0"),
            ("outside_temperature", "2806"), ("current_speed", "0"), ("clampstate", "clamp_S_off"),
        ].map { PortalField(name: $0.0, value: $0.1, measuredAt: measured) }
    }

    /// Verzonnen onderhoud.
    static func garage(now: Date) -> GarageData {
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        return GarageData(entries: [
            MaintenanceEntry(date: ago(40), kind: .tires, odometer: 46_300, cost: 89, garage: "Garage Voorbeeld",
                             note: "Winterbanden gemonteerd", treadDepths: [5.5, 5.4, 3.8, 3.9]),
            MaintenanceEntry(date: ago(150), kind: .service, odometer: 44_900, cost: 245, garage: "Garage Voorbeeld", note: "Olie en filters"),
            MaintenanceEntry(date: ago(320), kind: .inspection, odometer: 40_100, cost: 39.5, garage: "Garage Voorbeeld"),
        ])
    }

    /// Verzonnen antwoord van de RDW, met een open en een herstelde terugroepactie.
    static func vehicle(now: Date) -> VehicleDetails {
        var details = VehicleDetails()
        details.plate = "POLO26"
        details.fetchedAt = now
        (details.brand, details.model, details.color) = ("Volkswagen", "Polo", "grijs")
        details.firstAdmission = now.addingTimeInterval(-5 * 365 * 86_400)
        (details.listPrice, details.massReady, details.towBraked, details.towUnbraked) = (22_000, 1100, 1000, 560)
        details.insured = true
        details.odometerVerdict = "Logisch"
        details.inspectionDue = now.addingTimeInterval(400 * 86_400)
        details.openRecallIndicator = true
        (details.fuel, details.consumption, details.powerKW) = ("Benzine", 5.4, 70)
        (details.emissionCode, details.emissionLevel) = ("6", "EURO 6")
        details.recalls = [
            Recall(code: "DEMO-02", statusCode: "O", status: "Openstaande terugroepactie",
                   defect: "Voorbeeld: een onderdeel van de gordel kan loslaten.",
                   consequences: "De gordel houdt je dan minder goed tegen bij een botsing.",
                   remedy: "De dealer controleert het onderdeel en vervangt het gratis.", phone: "0800-0000000",
                   risk: "Letsel bij een ongeval", announcedAt: now.addingTimeInterval(-60 * 86_400)),
            Recall(code: "DEMO-01", statusCode: "P", status: "Producent heeft herstel gemeld", defect: "Voorbeeld: software van de motor."),
        ]
        details.recallsCheckedAt = now
        return details
    }

    static func refuels(now: Date) -> [Refuel] {
        [Refuel(date: now.addingTimeInterval(-3 * 86_400 + 7300), liters: 31.2, total: 55.85, odometer: 47_290, station: "Aral"),
         Refuel(date: now.addingTimeInterval(-13 * 86_400), liters: 33.4, total: 62.76, odometer: 46_760, station: "Tango"),
         Refuel(date: now.addingTimeInterval(-24 * 86_400), liters: 35.1, total: 66.30, odometer: 46_190, station: "Shell"),
         Refuel(date: now.addingTimeInterval(-45 * 86_400), liters: 36.8, total: 69.10, odometer: 45_560, station: "Shell"),
         Refuel(date: now.addingTimeInterval(-70 * 86_400), liters: 33.0, total: 61.05, odometer: 45_020, station: "Tango")]
    }

    /// Verzonnen plekken rond Utrecht en Amersfoort.
    static let places = [
        KnownPlace(name: "Thuis", latitude: 52.060, longitude: 5.110, kind: .home),
        KnownPlace(name: "Werk", latitude: 52.160, longitude: 5.390, radius: 200, kind: .work),
    ]

    /// Drie ritten om na te kijken, en vaak genoeg bij dezelfde naamloze plek voor een voorstel.
    static func placeTrips(now: Date) -> [Trip] {
        let home = Place(latitude: 52.060, longitude: 5.110, address: "Voorbeeldstraat 1, Utrecht")
        let work = Place(latitude: 52.160, longitude: 5.390, address: "Kantoorweg 10, Amersfoort")
        let club = Place(latitude: 52.090, longitude: 5.180, address: "Sportlaan 3, Zeist")
        let drives: [(hoursAgo: Double, from: Place, to: Place, km: Double, review: Bool)] = [
            (3, work, home, 27.4, true), (12, home, work, 27.1, true), (27, home, club, 8.2, true),
            (75, home, club, 8.4, false), (170, home, club, 8.1, false),
        ]
        return drives.map { drive in
            var trip = Trip(purpose: drive.review && drive.to != club ? .business : .personal,
                            startedAt: now.addingTimeInterval(-drive.hoursAgo * 3600))
            trip.endedAt = trip.startedAt.addingTimeInterval(drive.km * 75)
            trip.gpsMeters = drive.km * 1000
            trip.start = drive.from
            trip.end = drive.to
            trip.needsReview = drive.review
            // Eén rit waarvan de opname onderweg stopte.
            if drive.hoursAgo == 27 { trip.endMissing = true }
            return trip
        }
    }

    static let stations = [
        FuelStation(id: "1", name: "JET Tankstelle", address: "Musterweg 4, Kufstein", latitude: 47.58, longitude: 12.17,
                    distanceKm: 1.1, price: 1.668, isOpen: true, product: "Super 95"),
        FuelStation(id: "2", name: "eni", address: "Beispielstraße 12, Kufstein", latitude: 47.57, longitude: 12.16,
                    distanceKm: 1.8, price: 1.669, isOpen: true, product: "Super 95"),
    ]

    /// Verzonnen stations aan twee kanten van de Brenner.
    static var borderStations: [FuelStation] {
        let yesterday = Date().addingTimeInterval(-86_400)
        return [
            FuelStation(id: "at-1", name: "Tankstelle Muster", address: "Musterweg 4, Gries", latitude: 47.035, longitude: 11.480,
                        distanceKm: 3.9, price: 1.649, isOpen: true, product: "Super 95"),
            FuelStation(id: "it-1", name: "Stazione Esempio", address: "Via Esempio 1, Brennero", latitude: 46.995, longitude: 11.503,
                        distanceKm: 0.9, price: 1.789, isOpen: nil, product: "Benzina, zelf tanken", updatedAt: yesterday),
            FuelStation(id: "at-2", name: "Autohof Beispiel", address: "Beispielstraße 2, Steinach", latitude: 47.075, longitude: 11.465,
                        distanceKm: 8.4, price: 1.819, isOpen: true, product: "Super 95"),
            FuelStation(id: "it-2", name: "Stazione Prova", address: "Statale 12, Colle Isarco", latitude: 46.940, longitude: 11.445,
                        distanceKm: 8.1, price: 1.899, isOpen: nil, product: "Benzina, bediend", updatedAt: yesterday),
        ]
    }
}
#endif
