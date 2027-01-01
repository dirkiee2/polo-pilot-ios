import Foundation
import Testing
@testable import PoloCore

/// Alle chassisnummers en aanvragen zijn verzonnen.
@Suite struct PortalAccessTests {
    private let vin = "VERZNNENVAN000001"

    @Test func adressenBlijvenBijHetPortaal() {
        #expect(PortalAccess.vehicles.absoluteString == "https://eu-data-act.vwgroup-datahub.com/proxy_api/consent/me/vehicles?viewPosition=FRONT_LEFT")
        #expect(PortalAccess.metadata(vin: vin).path() == "/proxy_api/euda-apim/datarequest/vehicles/\(vin)/metadata/partial")
        #expect(PortalAccess.list(vin: vin, request: "a-1").path() == "/proxy_api/euda-apim/datadelivery/vehicles/\(vin)/a-1/list")
        #expect(PortalAccess.download(vin: vin, request: "a-1").path() == "/proxy_api/euda-apim/datadelivery/vehicles/\(vin)/a-1/download")
    }

    @Test func vindtDeAuto() {
        let nested = Data(#"{"data":[{"vehicle":{"vin":"\#(vin)","id":"AAAAAAAAAAAAAAAA1"}},{"vin":"\#(vin)"}]}"#.utf8)
        #expect(PortalAccess.vins(in: nested) == [vin])
        // Heet het veld anders, dan telt de vorm.
        #expect(PortalAccess.vins(in: Data(#"["\#(vin)","kort"]"#.utf8)) == [vin])
        #expect(PortalAccess.vins(in: Data("<html>".utf8)).isEmpty)
    }

    @Test func leestDeAanvraag() {
        #expect(PortalAccess.request(in: Data(#"{"Identifier":"abc-123"}"#.utf8)) == "abc-123")
        #expect(PortalAccess.request(in: Data(#"[{"identifier":42}]"#.utf8)) == "42")
        #expect(PortalAccess.request(in: Data(#"{"Identifier":""}"#.utf8)) == nil)
        #expect(PortalAccess.request(in: Data(#"{"Identifier":"../../iets"}"#.utf8)) == nil)
        #expect(PortalAccess.request(in: Data(#"{"identifier":".."}"#.utf8)) == nil)
    }

    private func list(_ names: [String]) -> Data {
        Data("[\(names.map { #"{"name":"\#($0)","createdOn":"2026-12-01T10:00:00Z","size":5}"# }.joined(separator: ","))]".utf8)
    }

    @Test func zetBestandenOpVolgorde() throws {
        let files = try #require(PortalAccess.files(in: list(["20261224150000_\(vin).zip", "20261224144500_\(vin).zip", "los.zip", "x.txt"])))
        #expect(files.map(\.stamp) == ["20261201100000", "20261224144500", "20261224150000"])
        #expect(!files.contains { $0.stamp.contains(vin) })
        #expect(PortalAccess.files(in: Data(#"{"files":[]}"#.utf8)) == [])
        #expect(PortalAccess.files(in: Data(#"{"error":"x"}"#.utf8)) == nil)
        #expect(PortalAccess.files(in: list(["\(vin)_20261224150000.zip"]))?.first?.stamp == "20261224150000")
    }

    @Test func neemtAlleenNieuweBestandenMetInhoud() throws {
        let files = try #require(PortalAccess.files(in: list(["20261224144500_a.zip", "20261224150000_a.zip", "20261224151500_no_content_found.zip"])))
        #expect(PortalAccess.new(files, after: nil).map(\.stamp) == ["20261224144500", "20261224150000"])
        #expect(PortalAccess.new(files, after: "20261224144500").map(\.stamp) == ["20261224150000"])
        #expect(PortalAccess.new(files, after: "20261224150000").isEmpty)
        let many = try #require(PortalAccess.files(in: list((10..<40).map { "202612241500\($0)_a.zip" })))
        #expect(PortalAccess.new(many, after: nil).map(\.stamp) == (30..<40).map { "202612241500\($0)" })
    }

    @Test func nietVakerDanElkKwartier() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(PortalAccess.isDue(last: nil, blockedUntil: nil, now: now))
        #expect(!PortalAccess.isDue(last: now.addingTimeInterval(-600), blockedUntil: nil, now: now))
        #expect(PortalAccess.isDue(last: now.addingTimeInterval(-900), blockedUntil: nil, now: now))
        #expect(!PortalAccess.isDue(last: nil, blockedUntil: now.addingTimeInterval(60), now: now))
        #expect(PortalAccess.isDue(last: now.addingTimeInterval(3600), blockedUntil: nil, now: now))
    }

    @Test func naEenMislukteKeerPasNaVijfMinuten() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func due(_ ago: TimeInterval, last: Date? = nil) -> Bool {
            PortalAccess.isDue(last: last, blockedUntil: nil, lastTry: now.addingTimeInterval(-ago), now: now)
        }
        #expect(!due(20) && !due(299) && due(300))
        // Een geslaagde keer houdt nog steeds een kwartier tegen.
        #expect(!due(600, last: now.addingTimeInterval(-600)))
        #expect(due(-3600))
    }

    @Test func naDeRitKijktDeAppTotDeAankomstBinnenIs() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        func next(_ after: TimeInterval, reading: TimeInterval?) -> Date? {
            PortalAccess.nextCheck(afterTrip: end, newestReading: reading.map { end.addingTimeInterval($0) },
                                   now: end.addingTimeInterval(after))
        }
        #expect(next(0, reading: nil) == end.addingTimeInterval(1200))
        #expect(next(600, reading: -60) == end.addingTimeInterval(1800))
        #expect(next(-30, reading: nil) == end.addingTimeInterval(1200))
        #expect(next(600, reading: 0) == nil && next(600, reading: 30) == nil)
        #expect(next(3 * 3600 - 1, reading: nil) != nil && next(3 * 3600, reading: nil) == nil)
    }

    @Test func sessieVerlooptEnWordtVerlengd() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var session = PortalSession(cookies: [.init(name: "access_token", value: "een", expires: now.addingTimeInterval(60)),
                                              .init(name: "taal", value: "nl")], since: now)
        #expect(session.isValid(at: now) && session.header(at: now) == "access_token=een; taal=nl")
        #expect(!session.isValid(at: now.addingTimeInterval(61)))
        session.update(with: [.init(name: "access_token", value: "twee", expires: now.addingTimeInterval(600))])
        #expect(session.isValid(at: now.addingTimeInterval(61)) && session.cookies.count == 2)
        session.update(with: [.init(name: "access_token", value: "")])
        #expect(!session.isValid(at: now))
    }
}
