import XCTest
@testable import FTCore

final class StableBeforeTouchTests: XCTestCase {
    func testHeaderParsing() {
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: nil), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "abc"), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: ""), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "0"), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "-1"), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "nan"), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "5"), 2.0)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "inf"), 0.65)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: "0.3"), 0.3)
        XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: " 1.5 "), 1.5)
    }

    func testHistoryEmptyHasNoStableTime() {
        let history = StableBeforeTouch.History()
        XCTAssertEqual(history.stableFor(now: Date()), 0)
        XCTAssertFalse(StableBeforeTouch.isStable(history, now: Date(), threshold: 0.65))
    }

    func testSameSignatureKeepsStableSinceAndChangeResetsIt() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var history = StableBeforeTouch.History()
        history.observe("a", at: t0)
        history.observe("a", at: t0.addingTimeInterval(0.5))
        XCTAssertEqual(history.stableSince, t0)
        XCTAssertEqual(history.stableFor(now: t0.addingTimeInterval(0.7)), 0.7, accuracy: 1e-3)
        XCTAssertTrue(StableBeforeTouch.isStable(history, now: t0.addingTimeInterval(0.7), threshold: 0.65))
        history.observe("b", at: t0.addingTimeInterval(0.8))
        XCTAssertEqual(history.stableSince, t0.addingTimeInterval(0.8))
        XCTAssertEqual(history.stableFor(now: t0.addingTimeInterval(0.9)), 0.1, accuracy: 1e-3)
        XCTAssertFalse(StableBeforeTouch.isStable(history, now: t0.addingTimeInterval(0.9), threshold: 0.65))
    }

    func testKeepWaitingStopsAtTheCap() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var history = StableBeforeTouch.History()
        history.observe("a", at: t0)
        let now = t0.addingTimeInterval(0.1)
        XCTAssertTrue(StableBeforeTouch.shouldKeepWaiting(history, now: now, threshold: 0.65, elapsed: 0.1))
        XCTAssertFalse(StableBeforeTouch.shouldKeepWaiting(history, now: now, threshold: 0.65,
                                                           elapsed: StableBeforeTouch.waitCapSeconds))
        XCTAssertFalse(StableBeforeTouch.shouldKeepWaiting(history, now: t0.addingTimeInterval(0.7),
                                                           threshold: 0.65, elapsed: 0.7))
    }

    func testProfileRange() {
        XCTAssertTrue(StableBeforeTouch.isValidProfileSeconds(0.65))
        XCTAssertTrue(StableBeforeTouch.isValidProfileSeconds(2.0))
        XCTAssertFalse(StableBeforeTouch.isValidProfileSeconds(0))
        XCTAssertFalse(StableBeforeTouch.isValidProfileSeconds(-0.1))
        XCTAssertFalse(StableBeforeTouch.isValidProfileSeconds(2.01))
        XCTAssertFalse(StableBeforeTouch.isValidProfileSeconds(.nan))
    }

    /// 既定は他のテストが差し替え口で明示すると production を通らないのでリテラルで固定する
    func testConstantsArePinned() {
        XCTAssertEqual(StableBeforeTouch.defaultSeconds, 0.65)
        XCTAssertEqual(StableBeforeTouch.maxSeconds, 2.0)
        XCTAssertEqual(StableBeforeTouch.waitCapSeconds, 3.0)
        XCTAssertEqual(StableBeforeTouch.pollSeconds, 0.1)
        XCTAssertEqual(RunTunables().stableBeforeTouchSeconds, 0.65)
        XCTAssertEqual(StableBeforeTouchOverride.seconds, 0.65)
        XCTAssertEqual(BridgeAPI.stableBeforeTouchHeader, "X-FT-Stable-Before-Touch")
    }
}
