import Foundation
import Testing
@testable import PoloCore

@Suite struct PortaalVeldTests {
    private let early = Date(timeIntervalSince1970: 1_780_000_000)
    private var late: Date { early.addingTimeInterval(3600) }

    private func entry(_ name: String, _ value: String, key: String? = nil, _ time: String = "2026-11-07T17:46:56Z") -> String {
        let id = key.map { "\"key\":\"\($0)\"," } ?? ""
        return "{\(id)\"dataFieldName\":\"\(name)\",\"value\":\(value),\"timestampUtc\":\"\(time)\"}"
    }

    private func file(_ entries: [String], vin: String = "VERZONNENVIN00001") -> Data {
        Data("{\"vin\":\"\(vin)\",\"user_id\":\"verzonnen-gebruiker\",\"Data\":[\(entries.joined(separator: ","))]}".utf8)
    }

    @Test func leestAlleVeldenPerNummerEnNaam() {
        let summary = PortalData.read(archives: [[file([
            entry("value", "\"1\"", key: "a"), entry("value", "\"2\"", key: "b"),
            entry("los", "\"oud\"", "2026-10-01T08:00:00Z"), entry("los", "\"nieuw\""),
            entry("getal", "12"), entry("aan", "true"), entry("leeg", "\"\""), entry("geen", "\"4294967295\""), entry("lijst", "[1]"),
        ])]])
        let found = Dictionary(uniqueKeysWithValues: summary.fields.map { ($0.id, $0.value) })
        #expect(found == ["a": "1", "b": "2", "los": "nieuw", "getal": "12", "aan": "true"])
    }

    @Test func persoonlijkeGegevensVallenWeg() {
        let summary = PortalData.read(archives: [[file([
            entry("vin", "\"x\""), entry("user_id", "\"x\""), entry("userId", "\"x\""), entry("contact.email", "\"x\""),
            entry("iets", "\"VERZONNENVIN00001\""), entry("post", "\"a@b.nl\""), entry("wie", "\"verzonnen-gebruiker\""),
            entry("code", "\"0ca40e18-0564-3eda-bcc0-7aee9ef44f04\""), entry("veld_VERZONNENVIN00001", "\"1\""),
            entry("breedte", "\"52.123456789012\""), entry("driving_mode_state", "\"eco\""),
        ])]])
        #expect(summary.fields.map(\.name).sorted() == ["breedte", "driving_mode_state"])
    }

    @Test func verschillendeAutosGevenGeenVelden() {
        let summary = PortalData.read(archives: [[file([entry("mileage", "\"1\"")])],
                                                 [file([entry("mileage", "\"2\"")], vin: "DEMO0000000000002")]])
        #expect(summary.differentCars && summary.fields.isEmpty)
    }

    @Test func samenvoegenHoudtDeNieuwste() {
        let old = [PortalField(name: "a", value: "1", measuredAt: late)]
        #expect(PortalData.merge(old, with: [PortalField(name: "a", value: "2", measuredAt: early)]) == old)
        #expect(PortalData.merge(old, with: [PortalField(name: "a", value: "2")]) == old)
        #expect(PortalData.merge(old, with: []) == old)
        #expect(PortalData.merge(old, with: old) == old)
        let newer = PortalField(name: "a", value: "3", measuredAt: late.addingTimeInterval(1))
        #expect(PortalData.merge(old, with: [newer]) == [newer])
        #expect(PortalData.merge([PortalField(name: "a", value: "9")], with: old) == old)
        #expect(PortalData.merge(old, with: [PortalField(key: "k", name: "a", value: "2")]).count == 2)
    }

    @Test func bekendeWaardenUitBewaardeVelden() {
        let values = PortalData.values(of: [
            PortalField(name: "mileage", value: "12345", measuredAt: late),
            PortalField(name: "maintenance_interval_distance_until_inspection", value: "-1000", measuredAt: late),
            PortalField(name: "fuel_level_current_level", value: "40", measuredAt: late),
        ])
        #expect(values.odometer?.value == 12_345 && values.fuelPercent?.value == 40)
        #expect(values.nextService(km: values.inspectionKm, days: nil, calendar: .current).km == 13_345)
        var apart = values
        apart.odometer = .init(12_345, at: late.addingTimeInterval(2 * 86_400))
        #expect(apart.nextService(km: apart.inspectionKm, days: nil, calendar: .current).km == nil)
    }

    @Test func naamEnKopje() {
        #expect(PortalData.title("driving_mode_state") == "Driving mode state")
        #expect(PortalData.title("battery_level_HV.value") == "Battery level HV value")
        #expect(PortalData.title("mileage") == "Kilometerstand")
        #expect(PortalData.group("driving_mode_state") == .driving)
        #expect(PortalData.group("short_term.fuel_consumption") == .driving)
        #expect(PortalData.group("cruising_range_primary_engine") == .fuel)
        #expect(PortalData.group("maintenance_interval__time_until_oil_change") == .maintenance)
        #expect(PortalData.group("oil_level_warning") == .warnings)
        #expect(PortalData.group("door_lock_front_left") == .status)
        #expect(PortalData.group("iets_nieuws") == .other)
    }

    @Test func waardeOpmaken() {
        func show(_ name: String, _ value: String, miles: Bool = false) -> String {
            PortalData.display(PortalField(name: name, value: value), miles: miles)
        }
        #expect(show("x", "true") == "Ja")
        #expect(show("x", "FALSE") == "Nee")
        #expect(show("x", "12345") == "12.345")
        #expect(show("x", "5.90") == "5,90")
        #expect(show("x", "007") == "007")
        #expect(show("model_year", "2021") == "2021")
        #expect(show("x", "ECO_MODE") == "ECO_MODE")
        #expect(show("mileage", "12345") == "12.345 km")
        #expect(show("mileage", "12345", miles: true) == "12.345")
        #expect(show("fuel_level_current_level", "62") == "62%")
        #expect(show("maintenance_interval_distance_until_inspection", "-11400") == "nog 11.400 km")
        #expect(show("maintenance_interval__time_until_oil_change", "1") == "1 dag te laat")
    }

    @Test func groeperenEnZoeken() {
        let fields = [PortalField(name: "iets", value: "1"), PortalField(name: "mileage", value: "12345"),
                      PortalField(name: "fuel_level_current_level", value: "62")]
        #expect(PortalData.grouped(fields).map(\.group) == [.driving, .fuel, .other])
        #expect(PortalData.grouped(fields, query: "tankinh").flatMap(\.fields).map(\.name) == ["fuel_level_current_level"])
        #expect(PortalData.grouped(fields, query: "12.345").flatMap(\.fields).map(\.name) == ["mileage"])
        #expect(PortalData.grouped(fields, query: "bestaat niet").isEmpty)
    }
}
