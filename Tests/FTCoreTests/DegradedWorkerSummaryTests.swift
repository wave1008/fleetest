// run の終わりの離脱の要約は、同じ文言の行を回数を添えて1行に畳む(見出しの件数は離脱の総数)。
// 破ると: 同じ台が2回離脱した run で同じ行が2行並び、2回なのか重複なのか読めない

import XCTest
@testable import FTCore

final class DegradedWorkerSummaryTests: XCTestCase {
    func testRepeatedDropoutsFoldWithACount() {
        let a = "Pixel-02(android:emulator-5556): dropped out because of 3 consecutive worker failures"
        let b = "Pixel-03(android:emulator-5558): dropped out because of a frozen screen"
        XCTAssertEqual(DegradedWorkerSummary.lines([a, b, a]), [
            "⚠️ Degraded or dropped workers (3):",
            "   - \(a) (×2)",
            "   - \(b)",
        ])
    }

    func testNoEntriesPrintsNothing() {
        XCTAssertEqual(DegradedWorkerSummary.lines([]), [])
    }
}
