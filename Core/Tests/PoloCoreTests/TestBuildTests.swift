import Foundation
import Testing
@testable import PoloCore

struct TestBuildTests {
    /// 1 januari 2030, 12:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_893_499_200)

    @Test func teltVanafDeBouwdatum() {
        #expect(TestBuild.daysLeft(buildDate: "2030-01-01", now: now) == 90)
        #expect(TestBuild.daysLeft(buildDate: "2029-12-22", now: now) == 80)
        #expect(TestBuild.daysLeft(buildDate: "2029-10-15", now: now) == 12)
    }

    @Test func verlopenIsNul() {
        #expect(TestBuild.daysLeft(buildDate: "2029-01-01", now: now) == 0)
    }

    @Test func zonderGeldigeDatumOnbekend() {
        for text in ["", "$(BUILD_DATE)", "2030-13-01", "2030-02-30", "30-01-01", "2030-01"] {
            #expect(TestBuild.daysLeft(buildDate: text, now: now) == nil)
        }
    }
}
