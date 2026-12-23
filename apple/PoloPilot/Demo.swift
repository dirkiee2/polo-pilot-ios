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
        if screen == "rijden" {
            // Een echte rit met gesimuleerde GPS, om opname op de achtergrond te controleren.
            controller.discard()
            controller.start(TripStart(rangeKm: 310, stopKm: 235, stopName: "Rustplaats"))
            return
        }
        let now = Date()
        var active: ActiveTrip?
        if ["rit", "waarschuwing", "pauze", "auto-rijdt"].contains(screen) { active = trip(now: now, low: screen == "waarschuwing") }
        if screen == "pauze" { active?.pause(at: now.addingTimeInterval(-600)) }
        if screen == "auto-leeg" { return }
        var car = Car()
        // Klinkers komen niet voor op Nederlandse kentekens, dus dit is van niemand.
        car.plate = "PO-LO-26"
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
            (car.isCompanyCar, car.tracksPersonalLimit, car.hasFuelCard) = (true, true, true)
        }
        if screen == "auto-volkswagen" {
            car.portalFuelPercent = 62
            car.portalRangeKm = 480
            car.portalFuelReadAt = now.addingTimeInterval(-7200)
        }
        controller.save(car)
        // Altijd zetten, net als het thema.
        controller.settings.destination = screen == "omrijden" ? destination : nil
        // Het tankformulier opent met een verzonnen bon.
        if screen == "bon" { controller.showsRefuel = true }
        controller.garage.loadDemo(garage(now: now))
        controller.vehicle.loadDemo(vehicle(now: now))
        controller.parking.loadDemo(["auto", "auto-onder", "parkeren"].contains(screen) ? parking(now: now) : nil)
        // Alleen in het geheugen, zodat de andere schermen van een vorige start niets overhouden.
        let showsPlaces = screen == "plekken" || screen == "nakijken"
        var all = trips(now: now) + (showsPlaces ? placeTrips(now: now) : [])
        var journeys: [Journey] = []
        var extraRoutes: [UUID: [RoutePoint]] = [:]
        if screen == "reizen" || screen == "reis" {
            let back = returnTrip(now: now)
            // Het vignet is voor vertrek gekocht en daarom zelf aangezet.
            let vignette = controller.garage.data.expenses.filter { $0.kind == .vignette }.map(\.id)
            journeys = [Journey(name: "Wintersport", tripIDs: [all[0].id, back.id], addedCosts: vignette),
                        Journey(name: "Klus Amersfoort", tripIDs: [all[1].id])]
            extraRoutes[back.id] = returnRoute(now: now)
            all.append(back)
        }
        if screen == "auto-volkswagen" {
            // Een korte rit na de meting, zodat de herkomst ook de gereden kilometers noemt.
            var drive = Trip(startedAt: now.addingTimeInterval(-3600))
            drive.endedAt = drive.startedAt.addingTimeInterval(900)
            drive.gpsMeters = 12_000
            all.append(drive)
        }
        // Zonder tankbeurten staan de prijzen en de kaart op de schermafdruk in beeld.
        let fills = ["tanken-kaart", "tanken-grens", "omrijden"].contains(screen) ? [] : refuels(now: now)
        if isLease { all = leaseTrips(now: now) }
        controller.loadDemo(active: active, trips: all.sorted { $0.startedAt > $1.startedAt }, refuels: fills,
                            route: route(now: now), places: showsPlaces ? places : [], journeys: journeys, extraRoutes: extraRoutes)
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

    /// De terugweg van de lange rit, voor de reis.
    static func returnTrip(now: Date) -> Trip {
        var trip = Trip(startedAt: now.addingTimeInterval(-86_400), startOdometer: 47_512)
        trip.endedAt = trip.startedAt.addingTimeInterval(4.5 * 3600)
        trip.endOdometer = 47_924
        trip.start = Place(latitude: 50.09, longitude: 8.6, address: "Musterstraße 2, Frankfurt")
        trip.end = Place(latitude: 52.06, longitude: 5.11, address: "Voorbeeldstraat 1, Utrecht")
        return trip
    }

    static func returnRoute(now: Date) -> [RoutePoint] {
        let points = route(now: now)
        return points.indices.map { index in
            var point = points[points.count - 1 - index]
            point.time = now.addingTimeInterval(-86_400 + points[index].time.timeIntervalSince(points[0].time))
            return point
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
                // Verzonnen heuvels, voor het hoogteprofiel.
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

    /// Verzonnen scan van een bon, met een onzeker veld.
    static func receipt(now: Date) -> Receipt {
        Receipt(liters: 31.2, pricePerLiter: 1.789, total: 55.82, date: now.addingTimeInterval(-86_400), station: "Shell",
                uncertain: [.date])
    }

    /// Verzonnen gegevens uit het portaal van Volkswagen.
    static func carData(now: Date) -> CarData {
        let measured = now.addingTimeInterval(-7200)
        func reading(_ value: Int) -> CarData.Reading { CarData.Reading(value, at: measured) }
        return CarData(odometer: reading(48_600), fuelPercent: reading(62), inspectionKm: reading(11_400),
                       inspectionDays: reading(214), oilKm: reading(1200), oilDays: reading(40), rangeKm: reading(480))
    }

    static let destination = Place(latitude: 47.000, longitude: 11.500, address: "Voorbeeldplein 1, Brenner")

    /// Verzonnen omwegen, zodat de vergelijking zonder netwerk te zien is.
    static var detourOptions: [DetourRanking.Option] {
        let extra: [(km: Double, minutes: Double)] = [(6, 9), (0.4, 1), (11, 14)]
        let chosen = [borderStations[0], borderStations[2], borderStations[0]]
        return extra.indices.map { index in
            var station = chosen[index]
            if index == 2 { (station.id, station.name, station.price) = ("at-3", "Tankstelle Beispiel", 1.629) }
            return DetourRanking.Option(station: station, viaKm: 60 + extra[index].km, viaMinutes: 45 + extra[index].minutes,
                                        directKm: 60, directMinutes: 45)
        }
    }

    /// Verzonnen onderhoud, uitgaven en papieren.
    static func garage(now: Date) -> GarageData {
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        var glovebox = Glovebox()
        (glovebox.frontNormal, glovebox.rearNormal, glovebox.frontLoaded, glovebox.rearLoaded) = (2.3, 2.1, 2.5, 2.9)
        glovebox.oil = "5W-30"
        glovebox.tireSize = "185/65 R15"
        glovebox.assistanceName = "Voorbeeld Wegenhulp"
        glovebox.assistancePhone = "0800 0000"
        glovebox.insurer = "Voorbeeld Verzekeringen"
        glovebox.policyNumber = "VB-000000"
        glovebox.documents = [Glovebox.Document(name: "Polisblad", fileName: "demo.pdf")]
        return GarageData(entries: [
            MaintenanceEntry(date: ago(40), kind: .tires, odometer: 46_300, cost: 89, garage: "Garage Voorbeeld",
                             note: "Winterbanden gemonteerd", treadDepths: [5.5, 5.4, 3.8, 3.9]),
            MaintenanceEntry(date: ago(150), kind: .service, odometer: 44_900, cost: 245, garage: "Garage Voorbeeld", note: "Olie en filters"),
            MaintenanceEntry(date: ago(320), kind: .inspection, odometer: 40_100, cost: 39.5, garage: "Garage Voorbeeld"),
        ], expenses: [
            Expense(name: "Autoverzekering", kind: .insurance, amount: 48.2, date: ago(400), repeats: .monthly),
            Expense(name: "Wegenbelasting", kind: .tax, amount: 118, date: ago(400), repeats: .quarterly),
            Expense(name: "Vignet Oostenrijk", kind: .vignette, amount: 12.4, date: ago(5)),
            Expense(name: "Wasstraat", kind: .wash, amount: 11, date: ago(12)),
        ], glovebox: glovebox)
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

    static func parking(now: Date) -> Parking {
        Parking(place: Place(latitude: 52.060, longitude: 5.110, address: "Voorbeeldstraat 1, Utrecht"),
                parkedAt: now.addingTimeInterval(-40 * 60), level: "2", spot: "14", note: "Bij de lift",
                expiresAt: now.addingTimeInterval(50 * 60))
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
