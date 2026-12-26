// iPad のテンキーの吹き出しだけの木(XCUITest。裏のアプリの要素が1つも載らない)で、見えている要素への notExist が
// 緑になった(実測・iPad Pro 11)。両方向: 吹き出しだけの木では通さない / 要素が戻った木・普通の木は従来どおり。

import XCTest
@testable import FTCore

private final class PopoverDriver: AppDriver {
    let app: [ElementInfo]
    let popover: ElementInfo
    var open = true
    var closesOnTap = true
    var emptyWhenClosed = false
    /// この回数の読みまでは吹き出しの前(アプリの木)を返す
    var opensAfterReads = 0
    private var reads = 0
    private(set) var taps: [(x: Double, y: Double)] = []
    init(app: [ElementInfo], popover: ElementInfo) { self.app = app; self.popover = popover }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func snapshot() async throws -> SnapshotResponse {
        reads += 1
        let elements = open && reads > opensAfterReads ? [popover] : (emptyWhenClosed ? [] : app)
        return SnapshotResponse(sessionBundleID: nil, screen: KeypadPopoverTests.screen, elements: elements,
                                truncatedCount: 0, keyboardShown: false)
    }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws { taps.append((x, y)); if closesOnTap { open = false } }
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class KeypadPopoverTests: XCTestCase {
    static let screen = FTRect(x: 0, y: 0, width: 834, height: 1210)
    private let popover = ElementInfo(ref: 1, type: "other", identifier: "UIKeyboardLayoutStar Preview", label: nil, value: nil,
                                      placeholder: nil, enabled: true, frame: FTRect(x: 8, y: 143, width: 320, height: 220), depth: 5)
    private let field = ElementInfo(ref: 2, type: "textField", identifier: "field_bottom", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 16, y: 900, width: 800, height: 40), depth: 5)

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: elements, truncatedCount: 0)
    }
    private func run(_ step: FlowStep, _ driver: PopoverDriver) async -> StepOutcome {
        await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
    }
    private func reason(_ outcome: StepOutcome) -> String {
        if case .failed(let r) = outcome.status { return r }
        return ""
    }

    func testOnlyAPopoverAloneHidesTheApp() {
        XCTAssertTrue(KeypadPopover.hidesApp(snapshot([popover])))
        XCTAssertFalse(KeypadPopover.hidesApp(snapshot([])))
        XCTAssertFalse(KeypadPopover.hidesApp(snapshot([popover, field])), "アプリの要素が読めている")
        XCTAssertFalse(KeypadPopover.hidesApp(snapshot([field])))
        XCTAssertTrue(EmptyTreeAbsence.isEmpty(snapshot([popover])))
        XCTAssertFalse(EmptyTreeAbsence.isEmpty(snapshot([popover, field])))
        XCTAssertFalse(EmptyTreeAbsence.isAwaitingRead(snapshot([popover])), "閉じるまで戻らない木を待たない")
    }

    func testAbsenceAndZeroCountAreNotConcludedBehindThePopover() async {
        let absent = FlowStep(assert: "notExists", locator: FlowLocator(id: "field_bottom"), timeout: 0, occlusionGuard: false)
        let count = FlowStep(assert: "count", locator: FlowLocator(id: "field_bottom"), timeout: 0, expectedCount: 0)
        for step in [absent, count] {
            let behind = await run(step, PopoverDriver(app: [field], popover: popover))
            XCTAssertTrue(reason(behind).contains("cannot decide") && reason(behind).contains("popover"), "\(behind.status)")
            XCTAssertFalse(reason(behind).contains("0 elements"), "木に要素はある: \(behind.status)")
        }
        let other = PopoverDriver(app: [ElementInfo(ref: 3, type: "button", identifier: "x", label: nil, value: nil, placeholder: nil,
                                                    enabled: true, frame: field.frame, depth: 1)], popover: popover)
        other.open = false
        let passes = await run(absent, other)
        XCTAssertTrue(passes.status.isSuccess, "\(passes.status)")
    }

    func testAMissingElementNamesThePopover() async {
        let outcome = await run(FlowStep(assert: "exists", locator: FlowLocator(id: "field_bottom"), timeout: 0, occlusionGuard: false),
                                PopoverDriver(app: [field], popover: popover))
        XCTAssertTrue(reason(outcome).contains("popover"), "\(outcome.status)")
        let tap = await run(FlowStep(action: "tap", locator: FlowLocator(id: "field_bottom"), timeout: 0),
                            PopoverDriver(app: [field], popover: popover))
        XCTAssertTrue(reason(tap).contains("popover") && !reason(tap).contains("add waitSeconds"), "\(tap.status)")
    }

    func testTheKeypadCountsAsAShownKeyboard() async {
        let hidden = await run(FlowStep(assert: "keyboardNotShown", timeout: 0), PopoverDriver(app: [field], popover: popover))
        XCTAssertTrue(reason(hidden).contains("still shown"), "\(hidden.status)")
        let closed = PopoverDriver(app: [field], popover: popover)
        closed.open = false
        let passes = await run(FlowStep(assert: "keyboardNotShown", timeout: 0), closed)
        XCTAssertTrue(passes.status.isSuccess, "\(passes.status)")
    }

    func testHideKeyboardTapsOutsideThePopoverAndMeasures() async {
        let driver = PopoverDriver(app: [field], popover: popover)
        let outcome = await run(FlowStep(action: "hideKeyboard"), driver)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.taps.count, 1)
        XCTAssertEqual(driver.taps.first?.x ?? 0, 581, accuracy: 0.1)
        XCTAssertEqual(driver.taps.first?.y ?? 0, 253, accuracy: 0.1)

        let stuck = PopoverDriver(app: [field], popover: popover)
        stuck.closesOnTap = false
        let failed = await run(FlowStep(action: "hideKeyboard"), stuck)
        XCTAssertTrue(reason(failed).contains("still shown"), "\(failed.status)")
        XCTAssertEqual(stuck.taps.count, 1, "撃ち直さない")
    }

    /// 失敗のときだけ「Enter なら閉じるかも」を止める印を立てる
    func testFailureTellsCallersNotToSuggestEnter() async {
        for closes in [true, false] {
            let driver = PopoverDriver(app: [field], popover: popover)
            driver.closesOnTap = closes
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            _ = await executor.execute(FlowStep(action: "hideKeyboard"))
            XCTAssertEqual(executor.hideKeyboardLeftStranded, !closes)
        }
    }

    /// 期待が 1 以上でも「件数が違う」と言わない。普通の木の不一致は従来の文
    func testANonzeroCountIsNotReportedAsAMismatchBehindThePopover() async {
        let count = FlowStep(assert: "count", locator: FlowLocator(id: "field_bottom"), timeout: 0, expectedCount: 3)
        let behind = await run(count, PopoverDriver(app: [field], popover: popover))
        XCTAssertTrue(reason(behind).contains("cannot decide the count"), "\(behind.status)")
        let closed = PopoverDriver(app: [field], popover: popover)
        closed.open = false
        let mismatch = await run(count, closed)
        XCTAssertTrue(reason(mismatch).contains("count mismatch"), "\(mismatch.status)")
    }

    /// ifCanSelect / repeatWhileCanSelect / select の「無い」
    func testBranchesDoNotConcludeAbsenceBehindThePopover() async {
        let step = FlowStep(action: "select", locator: FlowLocator(id: "field_bottom"), timeout: 0)
        for open in [true, false] {
            let driver = PopoverDriver(app: [], popover: popover)
            driver.open = open
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            let tree = snapshot(open ? [popover] : [field])
            let branch = await executor.branchAbsenceReading(snapshot: tree, step: step, subject: "the condition")
            XCTAssertEqual(branch.undecidable?.contains(KeypadPopover.fact) ?? false, open)
        }
        let executor = StepExecutor(driver: PopoverDriver(app: [field], popover: popover), isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(step)
        let after = await executor.branchAbsenceReadingAfterSelect(step: step)
        XCTAssertTrue(after?.undecidable?.contains(KeypadPopover.fact) ?? false, "\(String(describing: after))")
    }

    /// 0 要素の木は「閉じてアプリが読めた」と言わない
    func testHideKeyboardDoesNotPassOnATreeWithNoElements() async {
        let driver = PopoverDriver(app: [field], popover: popover)
        driver.emptyWhenClosed = true
        let outcome = await run(FlowStep(action: "hideKeyboard"), driver)
        XCTAssertTrue(reason(outcome).contains("0 elements"), "\(outcome.status)")
        XCTAssertEqual(driver.taps.count, 1)
    }

    /// MCP の「not shown; nothing was sent」は、吹き出しを閉じた手には出さない
    func testClosingThePopoverIsNotReportedAsNoKeyboard() async {
        for open in [true, false] {
            let driver = PopoverDriver(app: [field], popover: popover)
            driver.open = open
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            _ = await executor.execute(FlowStep(action: "hideKeyboard"))
            XCTAssertEqual(executor.hideKeyboardFoundNoKeyboard, !open)
        }
    }

    func testKeyboardIsShownPassesForThePopover() async {
        for open in [true, false] {
            let driver = PopoverDriver(app: [field], popover: popover)
            driver.open = open
            let outcome = await run(FlowStep(assert: "keyboardShown", timeout: 0), driver)
            XCTAssertEqual(outcome.status.isSuccess, open, "\(outcome.status)")
        }
    }

    /// 待ちの途中で吹き出しが開いて読めなくなった赤は「画面から消えた」と言わない
    func testAnElementHiddenDuringTheWaitNamesThePopover() async {
        let driver = PopoverDriver(app: [field], popover: popover)
        driver.opensAfterReads = 1
        let step = FlowStep(assert: "valueEquals", locator: FlowLocator(id: "field_bottom"), expected: "x", timeout: 0.5, occlusionGuard: false)
        let outcome = await run(step, driver)
        XCTAssertTrue(reason(outcome).contains(KeypadPopover.fact), "\(outcome.status)")
        XCTAssertFalse(reason(outcome).contains("then left it"), "\(outcome.status)")
    }

    /// 送りの探索の赤(xcuitest モード = 主の木が吹き出し)
    func testAScrollSearchNamesThePopover() async {
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "field_bottom"), timeout: 0)
        step.direction = "down"
        step.maxSwipes = 1
        let outcome = await run(step, PopoverDriver(app: [field], popover: popover))
        XCTAssertEqual(reason(outcome).components(separatedBy: KeypadPopover.fact).count - 1, 1, "\(outcome.status)")
    }

    func testDismissPointPicksTheWiderSideOrNothing() {
        let right = KeypadPopover.dismissPoint(popover: FTRect(x: 506, y: 100, width: 320, height: 200), screen: Self.screen)
        XCTAssertEqual(right?.x ?? 0, 253, accuracy: 0.1)
        XCTAssertNil(KeypadPopover.dismissPoint(popover: FTRect(x: 10, y: 100, width: 814, height: 200), screen: Self.screen))
    }
}
