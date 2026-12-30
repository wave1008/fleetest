// 判定用の絵が読めなかった(`UnreadableScreenshot`)ときは、赤にも「確かめた緑」にもせず注記を残す。
import XCTest
@testable import FTCore

final class UnreadableJudgmentScreenshotTests: XCTestCase {
    private final class UnreadableShotDriver: AppDriver {
        let base: FakeAppDriver
        init(_ base: FakeAppDriver) { self.base = base }
        func status() async throws -> StatusResponse { try await base.status() }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func clearAppData(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse { try await base.snapshot() }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { throw UnreadableScreenshot(byteCount: 0) }
        func terminate() async throws {}
    }

    func testVisibilityCheckPassesWithANoteAndWithoutAskingFM() async {
        let element = ElementInfo(ref: 1, type: "staticText", identifier: "msg", label: "A", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 0)
        let driver = UnreadableShotDriver(FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element]]))
        let delegate = FakeVisibilityDelegate(visible: false)
        let executor = StepExecutor(driver: driver, delegate: delegate, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "msg"),
                                                      timeout: 1, occlusionGuard: true))
        guard case .passed = outcome.status else { return XCTFail("撮れなかったことを赤の根拠にした: \(outcome.status)") }
        XCTAssertEqual(delegate.visibleCalls, 0)
        XCTAssertTrue(outcome.notes.contains(.screenshotUnreadable), "\(outcome.notes)")
    }

    /// 続けて2ステップ: 2つ目も撮り直して注記を付ける(空の絵を使い回すと、2つ目は注記の無い緑になる)。
    /// ドライバが投げる形と、空のまま返す形の両方
    func testEveryStepSaysSoWhenTheScreenshotIsMissing() async {
        let element = ElementInfo(ref: 1, type: "staticText", identifier: "msg", label: "A", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 0)
        func base() -> FakeAppDriver {
            FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element]], screenshots: [Data()])
        }
        for (form, driver) in [("throws", UnreadableShotDriver(base())), ("returns empty", base())] as [(String, AppDriver)] {
            let delegate = FakeVisibilityDelegate(visible: false)
            let executor = StepExecutor(driver: driver, delegate: delegate, isAndroid: false, tunables: RunTunables())
            for round in 1...2 {
                let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "msg"),
                                                              timeout: 1, occlusionGuard: true))
                guard case .passed = outcome.status else { XCTFail("\(form) #\(round): \(outcome.status)"); continue }
                XCTAssertTrue(outcome.notes.contains(.screenshotUnreadable), "\(form) #\(round): \(outcome.notes)")
                XCTAssertNil(executor.cachedScreenshot, "\(form) #\(round): 空の絵を使い回しの控えに入れた")
                XCTAssertTrue(executor.lastGuardFrameRecord == nil, "\(form) #\(round): 空の絵を古い絵の基準にした")
            }
            XCTAssertEqual(delegate.visibleCalls, 0, form)
        }
    }

    private final class MismatchDelegate: ReplayDelegate {
        var acceptsImages: Bool { true }
        private(set) var calls = 0
        func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? {
            calls += 1
            return (false, "a different screen")
        }
        func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                                  screenshotPNG: Data) async
            -> (visible: Bool, state: String, reason: String, observedText: String)? { nil }
    }

    /// screenLooksLike は撮れなかった絵を FM に渡さず、確かめていないと言う
    func testScreenLooksLikeIsSkippedWithoutAskingFM() async {
        for (form, driver) in [
            ("throws", UnreadableShotDriver(FakeAppDriver(name: "primary", log: CallLog()))),
            ("returns empty", FakeAppDriver(name: "primary", log: CallLog(), screenshots: [Data()])),
        ] as [(String, AppDriver)] {
            let delegate = MismatchDelegate()
            let executor = StepExecutor(driver: driver, delegate: delegate, isAndroid: true, tunables: RunTunables())
            let outcome = await executor.execute(FlowStep(assert: "screenMatches", expected: "ホーム画面"))
            guard case .skipped(let reason) = outcome.status else { XCTFail("\(form): \(outcome.status)"); continue }
            XCTAssertEqual(reason, "the screenshot could not be read, so the screen was not verified", form)
            XCTAssertEqual(delegate.calls, 0, form)
            XCTAssertTrue(outcome.notes.contains(.screenshotUnreadable), "\(form): \(outcome.notes)")
        }
    }

    /// 撮り直しだけが撮れなかったなら、1枚目の不一致を返す(空の絵を FM に渡さない)
    func testScreenLooksLikeKeepsTheFirstMismatchWhenTheRetakeIsMissing() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), screenshots: [FindImageTests.screenPNG(), Data()])
        let delegate = MismatchDelegate()
        let executor = StepExecutor(driver: driver, delegate: delegate, isAndroid: true, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(assert: "screenMatches", expected: "ホーム画面"))
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("a different screen"), reason)
        XCTAssertEqual(delegate.calls, 1)
    }

    /// 画面全体の絵が読めなければ、主ドライバの絵に落ちる(空の絵で判定しない)
    func testUnreadableWholeScreenFallsBackToThePrimary() async throws {
        let primary = FakeAppDriver(name: "inapp", log: CallLog(), screenshots: [Data([1])])
        let whole = UnreadableShotDriver(FakeAppDriver(name: "xcuitest", log: CallLog()))
        let executor = StepExecutor(driver: primary, fallbackDriver: whole, primaryCaptureOmitsSystemUI: true,
                                    isAndroid: false, tunables: RunTunables())
        let shot = try await executor.judgmentCapture(wholeScreen: true)
        XCTAssertEqual(shot.data, Data([1]))
        XCTAssertFalse(executor.noteCodesThisStep.contains(.screenshotUnreadable))
    }

    func testNoteCodeIsPersisted() {
        XCTAssertEqual(StepNote.screenshotUnreadable.rawValue, "screenshot-unreadable")
    }
}
