import XCTest
@testable import FTCore

/// tap の送りの探索が in-app の木で見つけられないとき、失敗の直前に XCUITest の木を1回照会して押す(DR-254)
final class XCUITestTreeTapAfterSearchTests: XCTestCase {

    private static let row = ElementInfo(ref: 1, type: "clickable", identifier: nil, label: "FT評価タスク、未実行、今日 7:30",
                                         value: nil, placeholder: nil, enabled: true,
                                         frame: FTRect(x: 0, y: 100, width: 400, height: 60), depth: 1)
    private static let circle = ElementInfo(ref: 9, type: "button", identifier: nil, label: "円", value: nil, placeholder: nil,
                                            enabled: true, frame: FTRect(x: 10, y: 110, width: 40, height: 40), depth: 2)

    private struct Setup {
        var inApp: [ElementInfo] = [row]
        var xcuitest: [ElementInfo] = [row, circle]
        var hittable: HitTestAnswer = .hittable(true)
        var isAndroid = false
        var withTypeDriver = true
        var pressAccepted = true
        var keyboard: FTRect?
        var modalScope: ModalScopeCover?
        var modalScopeSequence: [ModalScopeCover?]?
    }

    private func run(_ s: Setup = Setup(), locator: FlowLocator = FlowLocator(label: "円"), hold: Double? = nil) async -> (StepOutcome, FakeAppDriver, FakeAppDriver) {
        let log = CallLog()
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [s.inApp])
        inApp.keyboardFrame = s.keyboard
        inApp.modalScope = s.modalScope
        inApp.modalScopeSequence = s.modalScopeSequence
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [s.xcuitest])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = s.hittable
        xcuitest.acceptsCoordinatePress = s.pressAccepted
        let executor = StepExecutor(driver: inApp, typeDriver: s.withTypeDriver ? xcuitest : nil, occlusionOCRMode: .off,
                                    isAndroid: s.isAndroid, tunables: RunTunables())
        executor.launchedBundleID = "com.example.reminders"
        let step = FlowStep(action: "tap", locator: locator, direction: "down", maxSwipes: 1, occlusionGuard: false)
        var held = step
        held.duration = hold
        return (await executor.execute(held), inApp, xcuitest)
    }

    func testUniqueHittableUncoveredMatchIsPressedAtItsCentre() async {
        let (outcome, _, xcuitest) = await run()
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(xcuitest.coordinateTaps.map { [$0.x, $0.y] }, [[30, 130]])
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeTap), "\(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("located by the app's XCUITest tree (not in the in-app tree) at (30, 130)"),
                      outcome.driverFallback ?? "nil")
    }

    func testNotHittableIsNotPressedAndTheFactIsAppended() async {
        var s = Setup()
        s.hittable = .hittable(false)
        let (outcome, _, xcuitest) = await run(s)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("does not report it hittable there, so it was not pressed"), message.description)
        XCTAssertTrue(message.description.contains("element not found"), message.description)
    }

    func testUnansweredHitTestIsNotPressed() async {
        var s = Setup()
        s.hittable = .unavailable
        let (outcome, _, xcuitest) = await run(s)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
    }

    func testCoveredByTheKeyboardInTheInAppTreeIsNotPressed() async {
        var s = Setup()
        s.keyboard = FTRect(x: 0, y: 90, width: 400, height: 200)
        let (outcome, _, xcuitest) = await run(s)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("under the software keyboard in the in-app tree"), message.description)
        XCTAssertFalse(message.description.contains("the link"), "文中リンクの対処文を流用しない: \(message.description)")
    }

    /// モーダルの枠の外の点は押さない(Compose のポップアップは外の触れで閉じ、裏の物を押して緑になる)。
    /// 申告の枠が押す点を含めば押す(陽性対照)
    func testPointOutsideTheOpenModalIsNotPressed() async {
        var s = Setup()
        s.modalScope = ModalScopeCover(droppedCount: 2, frames: [FTRect(x: 50, y: 300, width: 300, height: 200)])
        let (outcome, _, xcuitest) = await run(s)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("outside the open modal's frame"), message.description)

        var inside = Setup()
        inside.modalScope = ModalScopeCover(droppedCount: 2, frames: [FTRect(x: 0, y: 0, width: 400, height: 800)])
        let (passed, _, x2) = await run(inside)
        guard case .passed = passed.status else { return XCTFail("\(passed.status)") }
        XCTAssertEqual(x2.coordinateTaps.count, 1)
    }

    /// 探索の始めに開いていたモーダルが、押す前の in-app の木で消えていたら押さない(探索の送りが閉じた後の画面を押すことになる。CMP のメニューの形)。
    /// 開いたままの画面全体のモーダルの中は押す(上の陽性対照)
    func testModalGoneSinceTheSearchBeganIsNotPressed() async {
        var s = Setup()
        let menu = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 300, width: 400, height: 200)])  // 閉じた後の行 (0,100) は枠の外 = 戻った
        s.modalScopeSequence = [menu, menu, nil]
        let (outcome, _, xcuitest) = await run(s)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("that was open when the search began is gone"), message.description)
    }

    /// 申告の無い in-app の木で探索の始めに控えたシートの暗幕(DR-331)が、押す前の in-app の木で消えていたら押さない(探索の止めの後に裏を押す口)
    func testSheetScrimGoneSinceTheSearchBeganIsNotPressed() async {
        let scrim = ElementInfo(ref: 30, type: "button", identifier: nil, label: "シートを閉じる", value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 0, y: 0, width: 402, height: 437), depth: 1)
        let sheetRow = ElementInfo(ref: 31, type: "button", identifier: "row_sheet_00", label: "シート行 00", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 16, y: 573, width: 370, height: 56), depth: 1)
        let log = CallLog()
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[sheetRow, scrim], [Self.row]])
        inApp.advancesOnSends = true
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [[Self.row, Self.circle]])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = .hittable(true)
        xcuitest.acceptsCoordinatePress = true
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.reminders"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "円"), direction: "down", maxSwipes: 1,
                                                      occlusionGuard: false))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty, "裏を押した")
        XCTAssertTrue(message.description.contains("the sheet's dimmed background at (0,0 402x437) that was in front when the search began is gone"),
                      message.description)
    }

    func testAmbiguousMatchIsNotPressed() async {
        var s = Setup()
        var twin = Self.circle
        twin.ref = 10
        twin.frame = FTRect(x: 10, y: 400, width: 40, height: 40)
        s.xcuitest = [Self.row, Self.circle, twin]
        let (outcome, _, xcuitest) = await run(s)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("matched 2 elements"), message.description)
    }

    func testAmbiguousFallbackMatchIsNotPressed() async {
        var s = Setup()
        var twin = Self.circle
        twin.ref = 10
        twin.frame = FTRect(x: 10, y: 400, width: 40, height: 40)
        s.xcuitest = [Self.row, Self.circle, twin]
        var step = FlowStep(action: "tap", locator: FlowLocator(label: "存在しない"), direction: "down", maxSwipes: 1, occlusionGuard: false)
        step.fallbacks = [FlowLocator(label: "円")]
        let log = CallLog()
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [s.inApp])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [s.xcuitest])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = s.hittable
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.reminders"
        let outcome = await executor.execute(step)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("matched 2 elements"), message.description)
    }

    func testOrdinalWithoutScopeIsNotConsulted() async {
        let (outcome, _, xcuitest) = await run(locator: FlowLocator(label: "円", index: 1))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertEqual(xcuitest.snapshotCallCount, 0, "序数だけのセレクタでは XCUITest の木を読まない")
    }

    func testAndroidAndNoTypeDriverAreUnchanged() async {
        var android = Setup()
        android.isAndroid = true
        let (a, _, xa) = await run(android)
        guard case .failed(let message) = a.status else { return XCTFail("\(a.status)") }
        XCTAssertTrue(xa.coordinateTaps.isEmpty)
        XCTAssertFalse(message.description.contains("XCUITest"), message.description)
        var none = Setup()
        none.withTypeDriver = false
        let (b, _, xb) = await run(none)
        guard case .failed = b.status else { return XCTFail("\(b.status)") }
        XCTAssertTrue(xb.coordinateTaps.isEmpty)
    }

    func testTargetInTheInAppTreeNeverReadsTheXCUITestTree() async {
        var s = Setup()
        s.inApp = [Self.row, Self.circle]
        let (outcome, _, xcuitest) = await run(s)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(xcuitest.snapshotCallCount, 0)
        XCTAssertFalse(outcome.notes.contains(.xcuitestTreeTap))
    }

    /// 長押し(holdSeconds:)の tap が救済へ回っても長押しのまま送る。普通のタップに落とすと効かないのに ✅ になる
    func testHoldIsMirroredAsALongPressNotAPlainTap() async {
        let (outcome, _, xcuitest) = await run(hold: 1.0)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty, "長押しを普通のタップで送らない")
        XCTAssertEqual(xcuitest.lastCoordinatePress?.duration, 1.0)
        XCTAssertEqual(xcuitest.lastCoordinatePress.map { [$0.x, $0.y] }, [30, 130])
        XCTAssertTrue((outcome.driverFallback ?? "").contains("hold 1.0s"), outcome.driverFallback ?? "nil")
    }

    /// 陽性対照(普通のタップは長押しにならない)
    func testPlainTapStaysAPlainTap() async {
        let (_, _, xcuitest) = await run()
        XCTAssertNil(xcuitest.lastCoordinatePress)
        XCTAssertEqual(xcuitest.coordinateTaps.count, 1)
    }

    /// 長押しを送れない XCUITest なら普通のタップへ落とさず、撃ち直さずに赤
    func testHoldThatCannotBeSentIsNotDowngradedToATap() async {
        var s = Setup()
        s.pressAccepted = false
        let (outcome, _, xcuitest) = await run(s, hold: 1.0)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("it was not retried"), message.description)
    }
}
