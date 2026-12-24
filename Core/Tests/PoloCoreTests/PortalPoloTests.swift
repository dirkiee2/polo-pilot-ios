import Foundation
import Testing
@testable import PoloCore

/// De velden zoals een Polo op benzine ze echt levert. Alle waarden en nummers zijn verzonnen.
@Suite struct PortalPoloTests {
    private func file(_ fields: [(String, String?)]) throws -> Data {
        let list = fields.enumerated().map { index, field in
            var item = ["key": "00000000-0000-0000-0000-\(String(format: "%012d", index))", "dataFieldName": field.0,
                        "timestampUtc": "2026-12-10T14:00:00.000Z"]
            item["value"] = field.1
            return item
        }
        return try JSONSerialization.data(withJSONObject: ["vin": "VERZONNENVIN00001", "user_id": "verzonnen-gebruiker", "Data": list])
    }

    private var polo: [(String, String?)] {
        [("mileage", "30500"), ("fuel_level_current_level", "100"), ("fuel_level__accuracy", "1"), ("clampstate", "clamp_S_off"),
         ("cng_gas_level", nil), ("scr_range", ""), ("outside_temperature", "2831"), ("current_speed", "0"),
         ("maintenance_interval_distance_until_inspection", "-12000"), ("maintenance_interval__time_until_inspection", "-300"),
         ("maintenance_interval_distance_until_oil_change", "-12000"), ("maintenance_interval__time_until_oil_change", "-300"),
         ("oil_level_actual_level", "75.0"), ("oil_level_total_max", "1.0"),
         ("short_term_data_average_fuel_consumption", "111"), ("short_term_data_start_mileage", "30495"), ("short_term_data_mileage", "5"),
         ("short_term_data_travel_time", "25"), ("short_term_data_average_speed", "14"),
         ("cycle_data_average_fuel_consumption", "62"), ("long_term_data_average_fuel_consumption", "58"),
         ("long_term_data_average_gas_consumption", "0"), ("long_term_data_zero_emission_distance", "0")]
    }

    private func shown(_ name: String, in summary: PortalData.Summary) -> String? {
        summary.fields.first { $0.name == name }.map { "\(PortalData.title(name)): \(PortalData.display($0, miles: false))" }
    }

    @Test func leestDeBekendeWaarden() throws {
        let summary = PortalData.read(archives: [[try file(polo)]])
        #expect(summary.values.odometer?.value == 30_500)
        #expect(summary.values.fuelPercent?.value == 100)
        #expect(summary.values.inspectionKm?.value == 12_000 && summary.values.oilDays?.value == 300)
        #expect(summary.values.rangeKm == nil)
        // Lege velden vallen weg, de rest blijft.
        #expect(summary.fields.count == polo.count - 2)
        #expect(PortalData.values(of: summary.fields) == summary.values)
    }

    @Test func toontNamenEnEenheden() throws {
        let summary = PortalData.read(archives: [[try file(polo)]])
        #expect(shown("outside_temperature", in: summary) == "Buitentemperatuur: 10 °C")
        #expect(shown("oil_level_actual_level", in: summary) == "Oliepeil: 75%")
        #expect(shown("clampstate", in: summary) == "Contact: Uit")
        #expect(shown("current_speed", in: summary) == "Snelheid: 0 km/u")
        #expect(shown("short_term_data_average_fuel_consumption", in: summary) == "Sinds vertrek, verbruik: 11,1 l/100 km")
        #expect(shown("short_term_data_start_mileage", in: summary) == "Sinds vertrek, beginstand: 30.495 km")
        #expect(shown("short_term_data_travel_time", in: summary) == "Sinds vertrek, rijtijd: 25 min")
        #expect(shown("short_term_data_average_speed", in: summary) == "Sinds vertrek, gemiddelde snelheid: 14 km/u")
        // Wat niet zeker is, houdt de naam van Volkswagen en krijgt geen eenheid.
        #expect(shown("oil_level_total_max", in: summary) == "Oil level total max: 1,0")
        #expect(PortalData.display(PortalField(name: "outside_temperature", value: "7.5"), miles: false) == "7,5")
        // In mijlen is de eenheid van deze velden niet bekend.
        #expect(PortalData.display(PortalField(name: "cycle_data_mileage", value: "12"), miles: true) == "12")
    }

    @Test func nullenVanAndereAandrijvingStaanOnderaan() throws {
        let groups = PortalData.grouped(PortalData.read(archives: [[try file(polo)]]).fields)
        let other = groups.first { $0.group == .other }?.fields.map(\.name) ?? []
        #expect(Set(other) == ["long_term_data_average_gas_consumption", "long_term_data_zero_emission_distance"])
        #expect(PortalData.group("short_term_data_travel_time") == .driving)
        #expect(PortalData.group("clampstate") == .status)
    }

    @Test func beginschermToontHetBelangrijkste() throws {
        let card = PortalHighlights(PortalData.read(archives: [[try file(polo)]]).fields)
        #expect(card.warnings.isEmpty)
        #expect(card.values == [
            .init(title: "Inspectie", value: "nog 12.000 km · nog 300 dagen"),
            .init(title: "Olie verversen", value: "nog 12.000 km · nog 300 dagen"),
            .init(title: "Oliepeil", value: "75%"),
            .init(title: "Verbruik sinds vertrek", value: "11,1 l/100 km"),
            .init(title: "Verbruik sinds tanken", value: "6,2 l/100 km"),
            .init(title: "Verbruik lange termijn", value: "5,8 l/100 km"),
        ])
    }
}
