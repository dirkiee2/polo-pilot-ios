import Foundation
import Testing
@testable import PoloCore

@Suite struct TankbonTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func parse(_ lines: [String]) -> Receipt {
        ReceiptParser.parse(lines, now: moment(2026, 12, 23, 18), calendar: calendar)
    }

    @Test func nederlandseBonMetBtwEnPinbon() {
        let receipt = parse([
            "Shell Station Voorbeeld", "Snelweg 1", "Openingstijden 06:00 - 22:00",
            "Pomp 3 Euro 95 E10", "31,20 L x 1,789 EUR/L 55,82 A",
            "Totaal EUR 55,82", "BTW 21% 9,69 46,13 55,82",
            "BETAALAUTOMAAT", "Datum 22-12-2026 14:32", "Bedrag EUR 55,82",
        ])
        #expect(receipt.liters == 31.2)
        #expect(receipt.pricePerLiter == 1.789)
        #expect(receipt.total == 55.82)
        #expect(receipt.receiptTotal == nil)
        #expect(receipt.date == moment(2026, 12, 22, 14, 32))
        #expect(receipt.station == "Shell")
        #expect(receipt.uncertain.isEmpty)
    }

    @Test func duitseBonMetWinkelartikelGeeftAlleenDeBrandstof() {
        let receipt = parse([
            "ARAL Tankstelle", "*000123 Super E5", "Menge 35,04 Liter", "Preis/l EUR 1,859", "Betrag 65,14 EUR A",
            "Kaffee 2,50 EUR B", "Summe EUR 67,64", "MwSt 19,00% 10,40", "Netto 54,74", "20.12.26 08:05",
        ])
        #expect(receipt.liters == 35.04)
        #expect(receipt.pricePerLiter == 1.859)
        #expect(receipt.total == 65.14)
        #expect(receipt.receiptTotal == 67.64)
        #expect(receipt.date == moment(2026, 12, 20, 8, 5))
        #expect(receipt.station == "Aral")
    }

    @Test func oostenrijkseEnBelgischeSchrijfwijze() {
        let austria = parse(["OMV", "Diesel", "LTR 28,50", "€/L 1,699", "GESAMT € 48,42", "2026-12-21 17:40"])
        #expect(austria.liters == 28.5)
        #expect(austria.total == 48.42)
        #expect(austria.uncertain.isEmpty)
        let belgium = parse(["TotalEnergies", "Quantité 40,11 L", "Prix/L 1,745 €", "Montant TOTAL 69,99 EUR", "18/12/2026"])
        #expect(belgium.liters == 40.11)
        #expect(belgium.pricePerLiter == 1.745)
        #expect(belgium.total == 69.99)
        #expect(belgium.station == "TotalEnergies")
        // Zonder tijd is het moment onzeker.
        #expect(belgium.date == moment(2026, 12, 18))
        #expect(belgium.uncertain == [.date])
    }

    @Test func klopptDeRekensomNietDanIsHetOnzeker() {
        let receipt = parse(["Tango", "Liter 31,20", "Literprijs 1,789", "Totaal 51,00"])
        #expect(receipt.liters == 31.2)
        #expect(receipt.total == 51)
        #expect(receipt.uncertain == [.liters, .price, .total])
    }

    @Test func nietsWordtGeraden() {
        // Twee verschillende bedragen en geen liters: dan blijft alles leeg.
        let receipt = parse(["Bedankt en tot ziens", "Totaal 12,50", "Te betalen 14,00", "31.02.2026"])
        #expect(receipt.liters == nil)
        #expect(receipt.total == nil)
        #expect(receipt.date == nil)
        #expect(receipt.isEmpty)
        // Alleen liters en literprijs: het bedrag wordt niet uitgerekend.
        let half = parse(["31,20 L", "1,789 €/L"])
        #expect(half.total == nil)
        #expect(half.uncertain == [.liters, .price])
    }

    @Test func toekomstigeDatumTeltNiet() {
        #expect(parse(["Kaart geldig tot 01.01.2028", "22.12.2026 10:00"]).date == moment(2026, 12, 22, 10))
    }

    @Test func kolommenKomenWeerOpEenRegel() {
        let rows = ReceiptParser.rows([
            TextBox(text: "55,82", x: 0.7, midY: 0.501, height: 0.02),
            TextBox(text: "Shell", x: 0.3, midY: 0.9, height: 0.03),
            TextBox(text: "Totaal", x: 0.1, midY: 0.5, height: 0.02),
        ])
        #expect(rows == ["Shell", "Totaal 55,82"])
    }
}
