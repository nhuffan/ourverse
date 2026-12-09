import XCTest
import Shared

/// Proves the iOS app links and calls the same Kotlin calculator as Android (Stage 1 gate).
final class SharedCalculatorTests: XCTestCase {
    func testFacadeComputesFromSharedKotlin() {
        let facade = LoveCounterFacade()
        let s = facade.summary(startedOnIso: "2023-07-10", timeZoneId: "Asia/Ho_Chi_Minh")
        XCTAssertGreaterThanOrEqual(s.daysTogether, 1248)
        XCTAssertEqual(s.startedOnIso, "2023-07-10")
        XCTAssertGreaterThanOrEqual(s.nextAnniversaryYears, 4)
    }
}
