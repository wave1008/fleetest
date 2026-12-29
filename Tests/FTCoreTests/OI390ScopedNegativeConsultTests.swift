// DR-199: スコープ(`>>`)の容器が in-app の木で子を持たない形(CMP の ScrollableTabRow・PullToRefreshBox)で、
// notExist / waitForClose が居る要素を「無い」と結論して緑になる誤りを、XCUITest の木の照会で塞ぐ
import XCTest
@testable import FTCore

final class OI390ScopedNegativeConsultTests: XCTestCase {

    private static func element(_ ref: Int, id: String?, type: String, depth: Int, kept: Int? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: Double(ref) * 40, width: 200, height: 30), depth: depth, keptDepth: kept)
    }

    /// in-app の木: 容器の直後に同じ枠の other が兄弟で並び、子は容器と同じ keptDepth → `scopeDescendants` が空になる
    private static let childlessInApp: [ElementInfo] = [
        element(1, id: "stab_row", type: "other", depth: 9, kept: 2),
        element(2, id: nil, type: "other", depth: 9, kept: 2),
        element(3, id: "stab_02", type: "button", depth: 10, kept: 2),
    ]

    /// 容器が子を持つ木(照会の条件に当たらない)。子は別の id
    private static let healthyInApp: [ElementInfo] = [
        element(1, id: "stab_row", type: "other", depth: 0, kept: 0),
        element(2, id: "stab_01", type: "button", depth: 1, kept: 1),
    ]

    private static let xcuitestWithTarget: [ElementInfo] = [
        element(1, id: "stab_row", type: "other", depth: 0),
        element(2, id: "stab_02", type: "button", depth: 1),
    ]
    private static let xcuitestWithoutTarget: [ElementInfo] = [
        element(1, id: "stab_row", type: "other", depth: 0),
    ]

    private static func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
    }

    private var step: FlowStep {
        FlowStep(assert: "notExists",
                 locator: FlowLocator(id: "stab_02", scope: [FlowLocator(id: "stab_row")]),
                 timeout: 0.2, occlusionGuard: false)
    }

    private func run(inApp: [ElementInfo], xcuitest: [ElementInfo], foreground: Bool = true,
                     launched: String? = "com.example.cmp")
        async -> (outcome: StepOutcome, xcuitestSnapshots: Int) {
        let inAppDriver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [inApp])
        let xcuitestDriver = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [xcuitest])
        xcuitestDriver.appForeground = foreground
        let executor = StepExecutor(driver: inAppDriver, typeDriver: xcuitestDriver, delegate: FakeVisibilityDelegate(visible: true),
                                    occlusionOCRMode: .off, fmVisibilityCheckEnabled: false, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .uikit)
        executor.launchedBundleID = launched
        let outcome = await executor.execute(step)
        return (outcome, xcuitestDriver.snapshotCallCount)
    }

    func testPrecondition_InAppScopeIsEmpty() {
        XCTAssertNil(LocatorResolver.resolve(step: step, in: Self.snapshot(Self.childlessInApp), strictForAssert: true))
        XCTAssertNotNil(LocatorResolver.resolve(step: step, in: Self.snapshot(Self.xcuitestWithTarget), strictForAssert: true))
    }

    /// 空のスコープ + XCUITest の木に居る → 緑にせず赤
    func testEmptyScopeAndPresentInXCUITestTreeFails() async {
        let (outcome, snapshots) = await run(inApp: Self.childlessInApp, xcuitest: Self.xcuitestWithTarget)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("still exists"), message.description)
        XCTAssertTrue(outcome.notes.contains(.absenceContradictedByXCUITestTree), "\(outcome.notes)")
        XCTAssertGreaterThan(snapshots, 0)
    }

    /// 中身を全部手前の窓に覆われて落とした WebView は「空に見えるだけの容器」ではない。同じ画面のほかの容器には今までどおり照会する
    func testFullyCoveredWebViewIsNotAnEmptyScope() {
        func childless(covered: [Int]?) -> Bool {
            var tree = Self.snapshot([Self.element(1, id: "stab_row", type: "webView", depth: 0, kept: 0)])
            tree.coveredWebViews = covered
            return LocatorResolver.scopeContainerIsChildless(step, in: tree)
        }
        XCTAssertFalse(childless(covered: [1]))
        XCTAssertTrue(childless(covered: nil))
        XCTAssertTrue(childless(covered: [9]), "覆われたのは別の WebView")
    }

    /// 空のスコープ + XCUITest の木にも居ない → 緑(注記で照会の結果を残す)
    func testEmptyScopeAndAbsentInXCUITestTreePasses() async {
        let (outcome, snapshots) = await run(inApp: Self.childlessInApp, xcuitest: Self.xcuitestWithoutTarget)
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeNoMatch), "\(outcome.notes)")
        XCTAssertFalse(outcome.notes.contains(.absenceContradictedByXCUITestTree))
        XCTAssertEqual(snapshots, 1)
    }

    /// XCUITest の木がテンキーの吹き出しだけ(iPad)= アプリが読めていない → 「無い」と結論しない
    func testKeypadPopoverTreeCannotProveAbsence() async {
        let popover = Self.element(1, id: KeypadPopover.layoutIdentifier, type: "other", depth: 0)
        let (outcome, snapshots) = await run(inApp: Self.childlessInApp, xcuitest: [popover])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains(KeypadPopover.fact), message.description)
        XCTAssertGreaterThan(snapshots, 0)
    }

    /// 同じ形の select は in-app の木の読み直しで「無い」と結論しない。XCUITest の木が読めていれば従来どおり空要素
    func testSelectDoesNotConcludeAbsenceBehindTheKeypadPopover() async {
        let popover = Self.element(1, id: KeypadPopover.layoutIdentifier, type: "other", depth: 0)
        let locator = FlowLocator(id: "stab_02", scope: [FlowLocator(id: "stab_row")])
        let plain = FlowStep(action: "select", locator: locator, timeout: 0)
        var searching = plain
        searching.direction = "down"
        searching.maxSwipes = 1
        for (select, tree, undecidable) in [(plain, [popover], true), (plain, Self.xcuitestWithoutTarget, false),
                                            (searching, [popover], true), (searching, Self.xcuitestWithoutTarget, false)] {
            let xcuitestDriver = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [tree])
            xcuitestDriver.appForeground = true
            let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [Self.childlessInApp]),
                                        typeDriver: xcuitestDriver, isAndroid: false, tunables: RunTunables(), uiFramework: .uikit)
            executor.launchedBundleID = "com.example.cmp"
            _ = await executor.execute(select)
            let reading = await executor.branchAbsenceReadingAfterSelect(step: select)
            XCTAssertEqual(reading?.undecidable != nil, undecidable, "\(String(describing: reading))")
        }
    }

    /// 肯定形の赤も吹き出しを名指しする(in-app の木だけを見て「見つからない」と言わない)。送りの探索の赤も同じ
    func testAMissingScopedElementNamesTheKeypadPopover() async {
        let popover = Self.element(1, id: KeypadPopover.layoutIdentifier, type: "other", depth: 0)
        let locator = FlowLocator(id: "stab_02", scope: [FlowLocator(id: "stab_row")])
        let exists = FlowStep(assert: "exists", locator: locator, timeout: 0, occlusionGuard: false)
        var searching = FlowStep(action: "scrollTo", locator: locator, timeout: 0)
        searching.direction = "down"
        searching.maxSwipes = 1
        for step in [exists, searching] {
            for (tree, named) in [([popover], 1), (Self.xcuitestWithoutTarget, 0)] {
                let xcuitestDriver = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [tree])
                xcuitestDriver.appForeground = true
                let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [Self.childlessInApp]),
                                            typeDriver: xcuitestDriver, isAndroid: false, tunables: RunTunables(), uiFramework: .uikit)
                executor.launchedBundleID = "com.example.cmp"
                let outcome = await executor.execute(step)
                guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
                XCTAssertEqual(message.description.components(separatedBy: KeypadPopover.fact).count - 1, named, message.description)
            }
        }
    }

    /// 吹き出しの控えは、読めた照会・照会しない読み・次のステップで消える(残ると、読めている画面を「判定できない」と赤にする)
    func testTheKeypadPopoverRecordDoesNotOutliveItsRead() async {
        let popover = Self.element(1, id: KeypadPopover.layoutIdentifier, type: "other", depth: 0)
        let xcuitestDriver = FakeAppDriver(name: "xcuitest", log: CallLog(),
                                           snapshotElements: [[popover], Self.xcuitestWithoutTarget, [popover], [popover]])
        xcuitestDriver.appForeground = true
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [Self.childlessInApp]),
                                    typeDriver: xcuitestDriver, isAndroid: false, tunables: RunTunables(), uiFramework: .uikit)
        executor.launchedBundleID = "com.example.cmp"
        var phase = StepExecutor.PhaseAccumulator()
        for (tree, recorded) in [(Self.childlessInApp, true), (Self.childlessInApp, false), (Self.childlessInApp, true), (Self.healthyInApp, false)] {
            _ = await executor.scopedPresenceTree(step: step, snapshot: Self.snapshot(tree), phase: &phase)
            XCTAssertEqual(executor.keypadPopoverTreeThisStep != nil, recorded)
        }
        _ = await executor.scopedPresenceTree(step: step, snapshot: Self.snapshot(Self.childlessInApp), phase: &phase)
        XCTAssertNotNil(executor.keypadPopoverTreeThisStep)
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "stab_row"), timeout: 0, occlusionGuard: false))
        XCTAssertNil(executor.keypadPopoverTreeThisStep)
    }

    /// 照会する相手が分からない(home の後など)ときは従来どおり緑で、照会しなかったと注記する
    func testNoLaunchedAppIsNotedAndNotConsulted() async {
        let (outcome, snapshots) = await run(inApp: Self.childlessInApp, xcuitest: Self.xcuitestWithTarget, launched: nil)
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeNotConsulted), "\(outcome.notes)")
        XCTAssertEqual(snapshots, 0)
        let (healthy, _) = await run(inApp: Self.healthyInApp, xcuitest: Self.xcuitestWithTarget, launched: nil)
        XCTAssertFalse(healthy.notes.contains(.xcuitestTreeNotConsulted), "照会の条件に当たらない形には付けない")
    }

    /// スコープが空でない → 照会を撃たない
    func testNonEmptyScopeDoesNotConsult() async {
        let (outcome, snapshots) = await run(inApp: Self.healthyInApp, xcuitest: Self.xcuitestWithTarget)
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertEqual(snapshots, 0)
        XCTAssertFalse(outcome.notes.contains(.xcuitestTreeNoMatch))
    }

    /// 前面に無いなど答えられない照会は従来どおり(緑のまま・居ると言わない)
    func testUnansweredConsultKeepsTheOldVerdict() async {
        let (outcome, snapshots) = await run(inApp: Self.childlessInApp, xcuitest: Self.xcuitestWithTarget, foreground: false)
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertEqual(snapshots, 0)
        XCTAssertFalse(outcome.notes.contains(.absenceContradictedByXCUITestTree))
    }
}
