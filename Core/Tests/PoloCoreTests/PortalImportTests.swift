import Foundation
import Testing
@testable import PoloCore

/// Een ZIP met onverpakte bestanden, zonder CRC: de lezer controleert die niet.
private func zip(_ files: [(name: String, content: String)], method: Int = 0, flags: Int = 0) -> Data {
    func le(_ value: Int, _ length: Int) -> [UInt8] { (0..<length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
    var data: [UInt8] = [], directory: [UInt8] = []
    for file in files {
        let name = Array(file.name.utf8), content = Array(file.content.utf8), offset = data.count
        data += le(0x0403_4b50, 4) + le(20, 2) + le(flags, 2) + le(method, 2) + le(0, 8)
        data += le(content.count, 4) + le(content.count, 4) + le(name.count, 2) + le(0, 2) + name + content
        directory += le(0x0201_4b50, 4) + le(20, 2) + le(20, 2) + le(flags, 2) + le(method, 2) + le(0, 8)
        directory += le(content.count, 4) + le(content.count, 4) + le(name.count, 2) + le(0, 12) + le(offset, 4) + name
    }
    let start = data.count
    data += directory
    data += le(0x0605_4b50, 4) + le(0, 4) + le(files.count, 2) + le(files.count, 2) + le(directory.count, 4) + le(start, 4) + le(0, 2)
    return Data(data)
}

@Suite struct ZipTests {
    @Test func leestNamenEnInhoud() throws {
        let data = zip([("a.json", "{}"), ("map/b.txt", "hallo")])
        let entries = try Zip.entries(data)
        #expect(entries.map(\.name) == ["a.json", "map/b.txt"])
        #expect(try Zip.stored(entries[1], in: data) == Data("hallo".utf8))
    }

    @Test func kapotOfNietTeLezen() throws {
        #expect(throws: Zip.Failure.notZip) { try Zip.entries(Data()) }
        #expect(throws: Zip.Failure.notZip) { try Zip.entries(Data(repeating: 7, count: 100)) }
        #expect(throws: Zip.Failure.tooLarge) { try Zip.entries(Data(count: Zip.maxFileBytes + 1)) }
        #expect(throws: Zip.Failure.unsupported) { try Zip.entries(zip([("a", "x")], flags: 1)) }
        #expect(throws: Zip.Failure.unsupported) { try Zip.entries(zip([("a", "x")], method: 12)) }
        // Elk afgekapt of verminkt bestand geeft een fout, nooit een crash.
        let good = zip([("a.json", "{\"Data\":[]}")])
        for length in 0..<good.count { #expect(throws: (any Error).self) { try Zip.entries(good.prefix(length)) } }
        for index in good.indices {
            var broken = good
            broken[index] = 0xFF
            if let entries = try? Zip.entries(broken) {
                for entry in entries { _ = try? Zip.stored(entry, in: broken) }
            }
        }
    }
}

@Suite struct PortaalTests {
    private func entry(_ name: String, _ value: String, _ time: String? = "2026-11-07T17:46:56.000Z") -> String {
        let stamp = time.map { ",\"timestampUtc\":\"\($0)\"" } ?? ""
        return "{\"key\":\"k\",\"dataFieldName\":\"\(name)\",\"value\":\"\(value)\"\(stamp)}"
    }

    private func file(_ entries: [String]) -> Data {
        Data("{\"vin\":\"VERZONNENVIN00001\",\"user_id\":\"u\",\"Data\":[\(entries.joined(separator: ","))]}".utf8)
    }

    @Test func leestDeBekendeVelden() {
        let result = PortalData.read([file([
            entry("mileage", "12000", "2026-10-01T08:00:00Z"), entry("mileage", "12345"), entry("mileage", "4294967294", "2026-11-08T00:00:00Z"),
            entry("fuel_level_current_level", "22"),
            entry("maintenance_interval_distance_until_inspection", "-27200"), entry("maintenance_interval__time_until_inspection", "-658"),
            entry("maintenance_interval_distance_until_oil_change", "300"), entry("maintenance_interval__time_until_oil_change", "-10"),
        ])])
        let values = result.values
        #expect(values.odometer?.value == 12_345)
        #expect(values.odometer?.measuredAt == ISO8601DateFormatter().date(from: "2026-11-07T17:46:56Z"))
        #expect(values.fuelPercent?.value == 22)
        #expect(values.inspectionKm?.value == 27_200)
        #expect(values.inspectionDays?.value == 658)
        #expect(values.oilKm?.value == -300)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let plan = values.nextService(km: values.inspectionKm, days: values.inspectionDays, calendar: calendar)
        #expect(plan.km == 39_545)
        #expect(plan.date == values.odometer?.measuredAt?.addingTimeInterval(658 * 86_400))
    }

    @Test func mijlenEnOnbekendMeetmomentWordenNietVerzonnen() {
        let miles = PortalData.read([file([entry("mileage.value", "500"), entry("mileage.unit", "MILES")])])
        #expect(miles.values.odometer == nil)
        let loose = PortalData.read([file([entry("maintenance_interval__time_until_oil_change", "-30", nil)])]).values
        #expect(loose.oilDays?.value == 30)
        #expect(loose.nextService(km: nil, days: loose.oilDays, calendar: .current) == ServicePlan())
    }

    @Test func onbekendFormaatGeeftAlleenNamen() {
        let flat = PortalData.read([file([entry("iets_nieuws", "geheim")])])
        #expect(flat.values.isEmpty)
        #expect(flat.fieldNames == ["iets_nieuws"])
        let other = PortalData.read([Data(#"{"vin":"VERZONNENVIN00001","report":{"odo":5},"VERZONNENVIN00001":1,"a@b.nl":2}"#.utf8)])
        #expect(other.values.isEmpty)
        #expect(other.fieldNames == ["odo", "report", "vin", "…", "…"].sorted())
        #expect(PortalData.redacted("data_VERZONNENVIN00001_2026.json") == "data_…_2026.json")
        #expect(PortalData.redacted("maintenance_interval__time_until_inspection") == "maintenance_interval__time_until_inspection")
    }

    @Test func overgenomenStandTeltMeeEnOudeAutoBlijftLeesbaar() throws {
        var car = Car()
        #expect(try JSONDecoder().decode(Car.self, from: Data("{}".utf8)).odometerReading == nil)
        let now = Date()
        let refuel = Refuel(date: now.addingTimeInterval(-7200), liters: 30, odometer: 48_000)
        car.odometerReading = 48_100
        car.odometerReadAt = now.addingTimeInterval(-3600)
        #expect(CarEstimate.odometer(trips: [], refuels: [refuel], car: car, now: now) == 48_100)
        #expect(CarEstimate.lastReading(trips: [], refuels: [refuel], car: car)?.km == 48_100)
        #expect(try JSONDecoder().decode(Car.self, from: JSONEncoder().encode(car)) == car)
    }
}

@Suite struct NieuwereMeting {
    private let t = Date(timeIntervalSince1970: 1_796_000_000)

    @Test func alleenEenLaterMeetmomentIsNieuws() {
        let known = CarData(odometer: .init(100, at: t), fuelPercent: .init(50, at: t))
        #expect(known.news(since: CarData()) == .init(odometer: true, fuel: true))
        #expect(known.news(since: known) == .init(odometer: false, fuel: false))
        let later = CarData(odometer: .init(100, at: t + 60), fuelPercent: .init(50, at: t), rangeKm: .init(300, at: t))
        #expect(later.news(since: known) == .init(odometer: true, fuel: false))
        #expect(CarData(rangeKm: .init(300, at: t + 60)).news(since: known) == .init(odometer: false, fuel: true))
        // Zonder meetmoment is niet te zeggen of het nieuwer is.
        #expect(CarData(odometer: .init(200, at: nil)).news(since: known).odometer == false)
    }
}
