import Foundation
import Testing
@testable import PoloCore

@Suite struct Reischecklist {
    @Test func zesLandenMetBronnen() {
        #expect(Checklist.countries.map(\.code) == ["DE", "AT", "CH", "FR", "IT", "BE"])
        let items = Checklist.countries.flatMap(\.items)
        #expect(Set(items.map(\.id)).count == items.count)
        for item in items {
            #expect(item.source?.scheme == "https", "\(item.id)")
            #expect(!item.text.isEmpty && item.sourceName?.isEmpty == false, "\(item.id)")
            #expect(!item.text.contains("—") && !item.text.contains("–"), "\(item.id)")
            // Vinkjes worden als tekst met komma's bewaard.
            #expect(!item.id.contains(","))
        }
        for country in Checklist.countries {
            let topics = Set(country.items.map(\.topic))
            #expect(topics.isSuperset(of: [.toll, .winter, .gear]), "\(country.name)")
            #expect(country.items.allSatisfy { $0.id.hasPrefix(country.code.lowercased() + "-") }, "\(country.name)")
        }
    }

    @Test func puntenVoorDeAutoVanDeZaakKomenAlleenDan() {
        for country in Checklist.countries {
            #expect(country.items(companyCar: false) == country.items)
            let extra = country.items(companyCar: true).filter { $0.topic == .company }
            #expect(extra.count == 3, "\(country.name)")
            #expect(extra.allSatisfy { $0.source == nil && $0.text.contains(country.name) && !$0.id.contains(",") })
        }
        let all = Checklist.countries.flatMap { $0.items(companyCar: true) }
        #expect(Set(all.map(\.id)).count == all.count)
    }

    /// Een bedrag zonder jaartal veroudert ongemerkt.
    @Test func bedragenHebbenEenJaartal() {
        for item in Checklist.countries.flatMap(\.items) where item.text.contains("€") || item.text.contains("CHF") {
            #expect(item.text.contains("202"), "\(item.id)")
        }
    }
}
