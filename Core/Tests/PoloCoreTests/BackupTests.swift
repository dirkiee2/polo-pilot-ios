import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)

private func id(_ number: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-00000000000\(number)")! }

private func fullTrip() -> Trip {
    var trip = Trip(id: id(1), purpose: .business, startedAt: t, startOdometer: 1000)
    trip.endedAt = t + 3600
    trip.endOdometer = 1080
    trip.start = Place(latitude: 52, longitude: 5, address: "Voorbeeldstraat 1, Voorbeeldstad")
    trip.end = Place(latitude: 52.5, longitude: 5.5)
    trip.gpsMeters = 79_500
    trip.hasGap = true
    trip.breaks = [Break(start: t + 600, end: t + 900, automatic: true)]
    trip.consumption = 5.5
    trip.pricePerLiter = 1.899
    trip.note = "Omweg"
    return trip
}

private let fullRefuel = Refuel(id: id(3), date: t, liters: 35.5, total: 67.41, odometer: 1080, isFull: false,
                                missedPrevious: true, station: "Voorbeeldpomp", place: Place(latitude: 52, longitude: 5))

private func fullCar() -> Car {
    var car = Car()
    car.name = "Testauto"
    car.plate = "PO-LO-26"
    car.tankLiters = 45
    car.inspectionDue = t
    car.hasRecall = true
    car.serviceKm = 30_000
    return car
}

private let fullPlace = KnownPlace(id: id(5), name: "Thuis", latitude: 52, longitude: 5, radius: 200, kind: .home)

@Suite struct Reservekopie {
    private func sample() -> Backup {
        Backup(createdAt: Date(timeIntervalSince1970: 1_780_000_000.123456), trips: [fullTrip()], refuels: [fullRefuel], car: fullCar(),
               routes: [id(1).uuidString: "\n1780000000.0,52.00000,5.00000,30.0,1"], photo: Data([0, 1, 2, 255]),
               places: [fullPlace])
    }

    @Test func heenEnTerugIsExactGelijk() throws {
        let backup = sample()
        #expect(try Backup.decode(backup.encoded()) == backup)
        let empty = Backup(createdAt: t, trips: [], refuels: [], car: nil, routes: [:], photo: nil)
        #expect(try Backup.decode(empty.encoded()) == empty)
    }

    @Test func backupZonderPlekkenBlijftLeesbaar() throws {
        let old = #"{"version":1,"createdAt":801692800,"trips":[],"refuels":[],"routes":{}}"#
        let backup = try Backup.decode(Data(old.utf8))
        #expect(backup.places == nil)
        #expect(backup.restore(into: [], refuels: [], car: Car(), places: [fullPlace], existingRoutes: []).places == [fullPlace])
    }

    @Test func nieuwereVersieIsNietKapot() {
        // Ook als de rest van het bestand er in die versie heel anders uitziet.
        #expect(throws: BackupError.newerVersion(2)) { try Backup.decode(Data(#"{"version":2,"trips":"anders"}"#.utf8)) }
    }

    @Test func kapotBestandGeeftDuidelijkeFout() throws {
        let half = try sample().encoded().dropLast(10)
        for data in [Data("kapot".utf8), Data(), Data("[]".utf8), Data(#"{"version":1}"#.utf8), Data(half)] {
            #expect(throws: BackupError.unreadable) { try Backup.decode(data) }
        }
    }

    @Test func bestandsnaamDraagtDeDatum() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Amsterdam"))
        // 23.30 uur UTC is in Nederland al de volgende dag.
        #expect(Backup.fileName(at: Date(timeIntervalSince1970: 1_769_815_800), timeZone: zone) == "PoloPilot-2026-01-31.json")
    }

    /// Letterlijk zoals build 3 ze wegschreef. Pas deze teksten nooit aan.
    @Test func bestandenVanBuild3BlijvenLeesbaar() throws {
        let trips = #"[{"start":{"longitude":5,"address":"Voorbeeldstraat 1, Voorbeeldstad","latitude":52},"endOdometer":1080,"consumption":5.5,"end":{"latitude":52.5,"longitude":5.5},"startedAt":801692800,"hasGap":true,"gpsMeters":79500,"startOdometer":1000,"breaks":[{"automatic":true,"start":801693400,"end":801693700}],"purpose":"business","pricePerLiter":1.899,"note":"Omweg","id":"00000000-0000-0000-0000-000000000001","endedAt":801696400},{"gpsMeters":0,"startedAt":801692800,"note":"","hasGap":false,"id":"00000000-0000-0000-0000-000000000002","purpose":"personal","breaks":[]}]"#
        let refuels = #"[{"station":"Voorbeeldpomp","missedPrevious":true,"place":{"latitude":52,"longitude":5},"id":"00000000-0000-0000-0000-000000000003","liters":35.5,"date":801692800,"isFull":false,"odometer":1080,"total":67.41}]"#
        let car = #"{"name":"Testauto","tankLiters":45,"hasRecall":true,"plate":"PO-LO-26","inspectionDue":801692800,"serviceKm":30000}"#
        let newCar = #"{"plate":"","name":"Mijn Polo","hasRecall":false,"tankLiters":40}"#
        let active = #"{"pendingRoute":[{"longitude":5,"speed":30,"time":801692800,"startsSegment":true,"latitude":52},{"longitude":5,"speed":30,"time":801692810,"startsSegment":false,"latitude":52.003}],"pausedAt":801693400,"legStartedAt":801692800,"lowRangeReported":false,"plan":{"breakMinutes":120,"reserveKm":60},"parkedReported":false,"anchor":{"longitude":5,"speed":30,"accuracy":5,"time":801692810,"latitude":52.003},"stopName":"Rustplaats","range":{"atMeters":0,"time":801692800,"km":300},"lastRouteTime":801692810,"breakReminders":0,"trip":{"gpsMeters":333.5847799336888,"startedAt":801692800,"start":{"latitude":52,"longitude":5},"id":"00000000-0000-0000-0000-000000000004","startOdometer":1080,"purpose":"personal","hasGap":false,"breaks":[],"note":""},"stop":{"atMeters":0,"time":801692800,"km":200}}"#

        func read<T: Decodable>(_ type: T.Type, _ text: String) throws -> T { try JSONDecoder().decode(type, from: Data(text.utf8)) }

        #expect(try read([Trip].self, trips) == [fullTrip(), Trip(id: id(2), startedAt: t)])
        #expect(try read([Refuel].self, refuels) == [fullRefuel])
        #expect(try read(Car.self, car) == fullCar())
        #expect(try read(Car.self, newCar) == Car())

        var expected = ActiveTrip(trip: Trip(id: id(4), startedAt: t, startOdometer: 1080), plan: TripPlan())
        expected.setRange(km: 300, at: t)
        expected.setStop(km: 200, name: "Rustplaats", at: t)
        _ = expected.receive([GeoSample(time: t, latitude: 52, longitude: 5, accuracy: 5, speed: 30),
                              GeoSample(time: t + 10, latitude: 52.003, longitude: 5, accuracy: 5, speed: 30)], now: t + 10)
        expected.pause(at: t + 600)
        // Build 3 hield nog niet bij wanneer welke afstand was gereden.
        expected.trip.progress = nil
        #expect(try read(ActiveTrip.self, active) == expected)
        // Build 4 schreef `isManual` mee, maar nog niet `needsReview` en de vlag van *Auto verlaten*.
        let fromBuild4 = try read(ActiveTrip.self, active.replacingOccurrences(of: #""note":""}"#, with: #""note":"","isManual":false}"#))
        #expect(fromBuild4 == expected)
        #expect(!fromBuild4.finishesWhenParked && !fromBuild4.trip.needsReview)
    }

    @Test func ontbrekendeVeldenKrijgenDeStandaardwaarde() throws {
        #expect(try JSONDecoder().decode(Car.self, from: Data("{}".utf8)) == Car())
        let trip = #"{"id":"00000000-0000-0000-0000-000000000002","startedAt":801692800,"gpsMeters":0}"#
        #expect(try JSONDecoder().decode(Trip.self, from: Data(trip.utf8)) == Trip(id: id(2), startedAt: t))
        let refuel = #"{"id":"00000000-0000-0000-0000-000000000003","date":801692800,"liters":30}"#
        #expect(try JSONDecoder().decode(Refuel.self, from: Data(refuel.utf8)) == Refuel(id: id(3), date: t, liters: 30))
        // Zonder liters is het geen tankbeurt.
        let empty = #"{"id":"00000000-0000-0000-0000-000000000003","date":801692800}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Refuel.self, from: Data(empty.utf8)) }
    }
}
