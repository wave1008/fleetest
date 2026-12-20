import XCTest
@testable import FTCore

final class LingeringPageDetectorTests: XCTestCase {
    private func row(_ i: Int, x: Double) -> ElementInfo {
        ElementInfo(ref: i, type: "staticText", identifier: nil, label: "row \(i)", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: Double(100 + i * 50), width: 300, height: 40), depth: 1)
    }
    private func page(x: Double, count: Int = 8) -> [ElementInfo] { (0..<count).map { row($0, x: x) } }

    /// 前のページが同じ量(-121)だけずれて残っている → 読み直す。判定を常に false にすると落ちる
    func testPreviousPageShiftedByTheSameAmountLingers() {
        let new = ElementInfo(ref: 99, type: "button", identifier: "open", label: "Open", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 300, width: 100, height: 40), depth: 1)
        XCTAssertTrue(LingeringPageDetector.previousPageLingers(before: page(x: 16), after: page(x: -105) + [new]))
    }

    /// 動いていない・ずれの量がばらばら・一部だけ → 読み直さない。判定を常に true にすると落ちる
    func testUnshiftedScatteredOrPartialShiftsDoNotLinger() {
        XCTAssertFalse(LingeringPageDetector.previousPageLingers(before: page(x: 16), after: page(x: 16)))
        let scattered = (0..<8).map { row($0, x: 16 - Double($0) * 30) }
        XCTAssertFalse(LingeringPageDetector.previousPageLingers(before: page(x: 16), after: scattered))
        let partial = Array(page(x: -105).prefix(3)) + Array(page(x: 16).suffix(5))
        XCTAssertFalse(LingeringPageDetector.previousPageLingers(before: page(x: 16), after: partial))
        XCTAssertFalse(LingeringPageDetector.previousPageLingers(before: page(x: 16), after: []))
    }

    /// 丸め程度のずれ(minimumShift 未満)は数えない
    func testTinyShiftIsIgnored() {
        XCTAssertFalse(LingeringPageDetector.previousPageLingers(before: page(x: 16), after: page(x: 18)))
    }
}
