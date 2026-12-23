import Foundation
import Testing
@testable import PoloCore

/// De veldnamen en vorm komen uit echte antwoorden. Namen, adressen en plekken zijn verzonnen.
@Suite struct BuitenlandsePrijzen {
    let now = ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z")!

    let french = #"{"total_count": 3, "results": [{"id": 67000001, "adresse": "1 Rue Exemple", "ville": "Strasbourg", "pop": "R", "geom": {"lon": 7.75, "lat": 48.59}, "e10_prix": 1.837, "e10_maj": "2026-12-23T00:01:00+00:00", "sp95_prix": null, "sp95_maj": null, "sp98_prix": 1.957, "sp98_maj": "2026-12-23T00:01:00+00:00"}, {"id": 67000002, "adresse": "Aire Exemple", "ville": "Ville", "pop": "A", "geom": {"lon": 7.7, "lat": 48.6}, "e10_prix": 1.9, "e10_maj": "2026-12-22T20:30:00+00:00", "sp95_prix": 1.95, "sp95_maj": "2026-12-22T20:30:00+00:00", "sp98_prix": null, "sp98_maj": null}, {"id": 67000003, "adresse": "Oud", "ville": "Ville", "pop": "R", "geom": {"lon": 7.7, "lat": 48.6}, "e10_prix": 1.2, "e10_maj": "2026-11-01T10:00:00+00:00", "sp95_prix": null, "sp95_maj": null, "sp98_prix": null, "sp98_maj": null}]}"#

    let registry = """
    Estrazione del 2026-12-22
    idImpianto|Gestore|Bandiera|Tipo Impianto|Nome Impianto|Indirizzo|Comune|Provincia|Latitudine|Longitudine
    1|ESEMPIO S.R.L.|Q8|Stradale|A1|VIA ESEMPIO 1 39041|BRENNERO|BZ|47.00|11.50
    2|"ESEMPIO" S.A.S.|Pompe Bianche|Stradale|STOIL SIMPLE | gestori.example|STATALE 12|BRENNERO|BZ|46.99|11.50
    3|LONTANO|Esso|Stradale|ROMA|VIA LONTANA|ROMA|RM|41.90|12.50
    4|SENZA POSTO|Shell|Stradale||VIA X|BRENNERO|BZ||
    """

    let prices = """
    Estrazione del 2026-12-22
    idImpianto|descCarburante|prezzo|isSelf|dtComu
    1|Benzina|2.249|0|22/12/2026 07:00:06
    1|Benzina|1.899|1|22/12/2026 07:00:04
    1|Gasolio|1.699|1|22/12/2026 07:00:05
    1|Benzina speciale|1.100|1|22/12/2026 07:00:05
    2|Benzina|1.950|0|18/12/2026 20:00:00
    3|Benzina|1.500|1|22/12/2026 07:00:00
    """

    @Test func frankrijk() throws {
        let list = try FuelSource.france.decode([Data(french.utf8)], grade: .e10, latitude: 48.58, longitude: 7.75, now: now)
        #expect(list.map(\.price) == [1.837, 1.9])
        #expect(list[0].name == "Tankstation Strasbourg")
        #expect(list[1].name == "Tankstation langs de snelweg")
        #expect(list[0].address == "1 Rue Exemple, Strasbourg")
        #expect(list[0].product == "SP95-E10")
        #expect(list[0].isOpen == nil)
        #expect(abs(list[0].distanceKm - 1.11) < 0.02)
        // 00:01 in Parijs is 's winters 23:01 UTC.
        #expect(list[0].updatedAt == ISO8601DateFormatter().date(from: "2026-12-22T23:01:00Z"))
        #expect(FuelSource.ranked(list).count == 2)
    }

    @Test func frankrijkE5NeemtSP95EnAndersSP98() throws {
        let list = try FuelSource.france.decode([Data(french.utf8)], grade: .e5, latitude: 48.58, longitude: 7.75, now: now)
        #expect(list.map(\.product) == ["SP98", "SP95"])
        #expect(list.map(\.price) == [1.957, 1.95])
    }

    @Test func franseVraagHeeftAlleenHetAfgerondePunt() {
        let url = FuelSource.france.urls(latitude: 48.583211, longitude: 7.748755, grade: .e10, key: nil)[0].absoluteString
        #expect(url.contains("POINT(7.75%2048.58)"))
        #expect(!url.contains("748755") && !url.contains("583211"))
        #expect(url.contains("e10_prix"))
    }

    @Test func italie() throws {
        let parts = [Data(registry.utf8), Data(prices.replacingOccurrences(of: "\n", with: "\r\n").utf8)]
        let list = FuelSource.ranked(try FuelSource.italy.decode(parts, grade: .e10, latitude: 47.0, longitude: 11.5, now: now))
        #expect(list.map(\.id) == ["it-1", "it-2"])
        #expect(list[0].price == 1.899)
        #expect(list[0].product == "Benzina, zelf tanken")
        #expect(list[0].name == "Q8")
        #expect(list[0].address == "VIA ESEMPIO 1 39041, BRENNERO")
        #expect(list[1].name == "STOIL SIMPLE")
        #expect(list[1].product == "Benzina, bediend")
        #expect(list[1].address == "STATALE 12, BRENNERO")
    }

    @Test func italieWeigertEenAnderFormaat() {
        let old = "Estrazione del 2026-01-01\nidImpianto;descCarburante;prezzo;isSelf;dtComu\n1;Benzina;1.8;1;01/01/2026 08:00:00"
        #expect(throws: FuelError.unreadable) {
            try FuelSource.italy.decode([Data(registry.utf8), Data(old.utf8)], grade: .e10, now: now)
        }
    }

    @Test(arguments: [
        (52.09, 5.11, [FuelSource]()),                  // Utrecht
        (50.85, 4.35, []),                              // Brussel
        (48.85, 2.35, [.france]),                       // Parijs
        (43.60, 1.44, [.france]),                       // Toulouse
        (48.58, 7.75, [.germany, .france]),             // Straatsburg
        (43.78, 7.50, [.france, .italy]),               // Menton
        (41.90, 12.50, [.italy]),                       // Rome
        (45.07, 7.68, [.italy]),                        // Turijn
        (47.00, 11.50, [.austria, .italy]),             // Brenner
        (47.26, 11.40, [.austria, .germany]),           // Innsbruck
        (50.10, 8.70, [.germany]),                      // Frankfurt
    ])
    func alleenLandenDieHetZoekgebiedRaken(latitude: Double, longitude: Double, expected: [FuelSource]) {
        #expect(FuelSource.covering(latitude: latitude, longitude: longitude) == expected)
    }

    @Test func eenMislukteBronLaatDeAndereStaan() async {
        let reply = await FuelReply.gather([.germany, .france, .italy]) { source in
            switch source {
            case .france: [FuelStation(id: "fr", name: "A", address: "", latitude: 0, longitude: 0, distanceKm: 1,
                                       price: 1.8, isOpen: nil, product: "SP95-E10")]
            case .germany: throw FuelError.missingKey
            default: throw URLError(.timedOut)
            }
        }
        #expect(reply.stations.map(\.id) == ["fr"])
        #expect(reply.sources == [.france])
        #expect(reply.problems == ["Voor Duitse prijzen is een Tankerkönig-sleutel nodig. Die vul je in bij Instellingen.",
                                   "Italiaanse prijzen ophalen lukt nu niet."])
    }

    @Test func leeftijdVanDePrijs() {
        let zone = TimeZone(identifier: "Europe/Amsterdam")!
        #expect(FuelAge.label(now.addingTimeInterval(-600), now: now, timeZone: zone) == "prijs 10 min oud")
        #expect(FuelAge.label(now.addingTimeInterval(-3 * 3600), now: now, timeZone: zone) == "prijs 3 uur oud")
        #expect(FuelAge.label(now.addingTimeInterval(-2 * 86_400), now: now, timeZone: zone).hasPrefix("prijs van 21 dec"))
    }
}
