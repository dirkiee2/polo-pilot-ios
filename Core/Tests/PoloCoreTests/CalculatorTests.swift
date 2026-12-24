import Foundation
import Testing
@testable import PoloCore

private let utc = TimeZone(identifier: "UTC")!
private let t0 = Date(timeIntervalSince1970: 1_798_264_800) // 26 december 2026, 06:00 UTC

@Suite struct Rekenen {
    @Test func voorbeeldenUitHetConcept() {
        #expect(StopCheck.margin(rangeKm: 310, stopKm: 235, reserveKm: 60) == 15)
        #expect(StopCheck.margin(rangeKm: 310, stopKm: 260, reserveKm: 60) == -10)
        #expect(StopCheck.isTooFar(margin: 0))
        #expect(!StopCheck.isTooFar(margin: 15))
        let d = Detour(routePrice: 1.899, detourPrice: 1.749, liters: 30, extraKm: 6, consumption: 6)
        #expect(Dutch.euro(d.gross) == "€ 4,50")
        #expect(Dutch.euro(d.net!) == "€ 3,82")
    }

    @Test func ongunstigeOmwegEnOntbrekendeAfstand() {
        let loss = Detour(routePrice: 1.80, detourPrice: 1.79, liters: 10, extraKm: 20, consumption: 6)
        #expect(loss.net! < 0)
        #expect(Detour(routePrice: 1.8, detourPrice: 1.7, liters: 10, extraKm: nil, consumption: 6).net == nil)
    }
}

@Suite struct Notatie {
    @Test func leestNederlandseGetallen() {
        #expect(Dutch.decimal("1,899") == 1.899)
        #expect(Dutch.decimal(" 1.899 ") == 1.899)
        #expect(Dutch.decimal("310") == 310)
        for bad in ["", "abc", "-5", "1,2,3", "nan", "1e5", ","] { #expect(Dutch.decimal(bad) == nil) }
        #expect(Dutch.whole("48.215") == 48215)
        for bad in ["", "12,5", "-1", "123456789"] { #expect(Dutch.whole(bad) == nil) }
    }

    @Test func schrijftNederlandseGetallen() {
        #expect(Dutch.number(48215) == "48.215")
        #expect(Dutch.number(1234567.5, decimals: 1) == "1.234.567,5")
        #expect(Dutch.number(-3.815, decimals: 2) == "-3,81" || Dutch.number(-3.815, decimals: 2) == "-3,82")
        #expect(Dutch.number(-0.001, decimals: 2) == "0,00")
        #expect(Dutch.duration(45 * 60) == "45 min")
        #expect(Dutch.duration(125 * 60) == "2 u 05")
        #expect(Dutch.duration(120 * 60) == "2 uur")
    }
}

@Suite struct Status {
    private func status(range: Double?, stop: Double? = nil, after seconds: Double = 0) -> TripStatus {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        if let range { a.setRange(km: range, at: t0) }
        a.setStop(km: stop, name: nil, at: t0)
        return TripStatus(a, at: t0 + seconds)
    }

    @Test func toontPauzetijdEnWaarschuwingen() {
        #expect(status(range: 310).headline(timeZone: utc) == "Pauze om 08:00")
        #expect(status(range: 310, after: 7200).alert == .breakDue)
        #expect(status(range: 310, stop: 260).alert == .stopTooFar)
        #expect(status(range: 310, stop: 250).alert == .stopTooFar)
        #expect(status(range: 310, stop: 235).alert == nil)
        #expect(status(range: 60, stop: 235, after: 7200).alert == .lowRange)
        #expect(status(range: nil).rangeText == nil)
        #expect(status(range: 310.9).rangeText == "±310 km")
    }

    @Test func pauzeStaatVoorop() {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        a.pause(at: t0 + 8000)
        #expect(TripStatus(a, at: t0 + 8100).headline(timeZone: utc) == "Pauze sinds 08:13")
    }
}

@Suite struct Ritten {
    @Test func kilometertellerGaatVoorGPS() {
        var t = Trip(startedAt: t0, startOdometer: 48_000)
        t.gpsMeters = 812_400
        #expect(t.distanceKm == 812.4)
        t.endOdometer = 48_820
        #expect(t.distanceKm == 820)
        t.endOdometer = 47_000
        #expect(t.distanceKm == 812.4)
        t.endOdometer = 48_820
        t.consumption = 6
        #expect(t.fuelCost == nil)
        t.pricePerLiter = 1.8
        #expect(abs(t.liters! - 49.2) < 0.001)
        #expect(abs(t.fuelCost! - 88.56) < 0.001)
    }

    @Test func exportIsLeesbaarEnVeilig() {
        var t = Trip(purpose: .business, startedAt: t0, startOdometer: 48_000)
        t.endedAt = t0 + 7200
        t.endOdometer = 49_100
        t.start = Place(latitude: 52, longitude: 5, address: "Dorpsstraat 1; Utrecht")
        t.end = Place(latitude: 47.5, longitude: 12.1)
        t.note = "=1+1 \"x\""
        let lines = TripExport.csv([t], timeZone: utc).components(separatedBy: "\r\n")
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("\u{FEFF}Datum;"))
        #expect(lines[1] == "2026-12-26;06:00;08:00;48000;49100;\"Dorpsstraat 1; Utrecht\";47.5000, 12.1000;Zakelijk;1100,0;kilometerteller;120;0;;;\"'=1+1 \"\"x\"\"\";")
    }
}

@Suite struct Tanken {
    @Test func oostenrijk() throws {
        let json = #"[{"id":1,"name":"JET","location":{"address":"Weg 1","city":"Kufstein","latitude":47.5,"longitude":12.1},"distance":1.2,"open":true,"prices":[{"fuelType":"SUP","amount":1.668,"label":"Super 95"}]},{"id":2,"name":"BP","location":{"latitude":47.5,"longitude":12.1},"distance":0.8,"open":true,"prices":[]}]"#
        let list = try FuelSource.austria.decode([Data(json.utf8)], grade: .e10)
        #expect(list.count == 2)
        #expect(FuelSource.ranked(list).map(\.name) == ["JET"])
    }

    @Test func duitsland() throws {
        let json = #"{"ok":true,"stations":[{"id":"a","name":"A","brand":"","street":"Str.","place":"Ulm","lat":48.4,"lng":10,"dist":2,"price":1.7,"isOpen":false,"houseNumber":"","postCode":89000},{"id":"b","name":"B","brand":"Aral","street":"Str.","place":"Ulm","lat":48.4,"lng":10,"dist":2,"price":1.8,"isOpen":true,"houseNumber":"2","postCode":89000},{"id":"c","name":"C","brand":"X","street":"S","place":"Ulm","lat":48.4,"lng":10,"dist":2,"price":null,"isOpen":true}]}"#
        let ranked = FuelSource.ranked(try FuelSource.germany.decode([Data(json.utf8)], grade: .e10))
        #expect(ranked.map(\.name) == ["Aral"])
        #expect(ranked[0].address == "Str. 2, Ulm")
        #expect(throws: FuelError.refused("fout")) {
            try FuelSource.germany.decode([Data(#"{"ok":false,"message":"fout"}"#.utf8)], grade: .e10)
        }
    }

    @Test func zoekpuntIsAfgerondEnBronPastBijLand() {
        #expect(FuelSource.covering(latitude: 52.1, longitude: 5.1).isEmpty)
        #expect(FuelSource.covering(latitude: 50.1, longitude: 8.7) == [.germany])
        #expect(FuelSource.covering(latitude: 47.58, longitude: 12.17) == [.austria, .germany])
        let url = FuelSource.austria.urls(latitude: 47.58123, longitude: 12.17987, grade: .e10, key: nil)[0].absoluteString
        #expect(url.contains("latitude=47.58&longitude=12.18&"))
        #expect(FuelSource.germany.urls(latitude: 48, longitude: 11, grade: .e5, key: "geen sleutel").isEmpty)
    }
}
