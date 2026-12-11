// 素の scroll / scrollToEdge / swipe / flick の前に前面にあったダイアログ・シートが送った後に消えていたら、✅ のまま注記
// modal-gone-after-scroll を立てる(DR-311。断らない・読みを足さない・因果は言わない)。判定は `FrontModalWatch`(MCP と共有)
import XCTest
import FTTestSupport
@testable import FTCore

final class ScrollModalGoneNoteTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, _ frame: FTRect, type: String = "button") -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 2)
    }
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)  // 偽ドライバの画面
    private let dialogFrame = FTRect(x: 60, y: 300, width: 280, height: 200)
    private var dialogTree: [ElementInfo] { [el(1, "dlg_ok", FTRect(x: 100, y: 440, width: 100, height: 40))] }
    private var behindTree: [ElementInfo] {
        [el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40)), el(11, "btn_behind", FTRect(x: 16, y: 600, width: 370, height: 44))]
    }
    private var scope: ModalScopeCover { ModalScopeCover(droppedCount: 2, frames: [dialogFrame]) }

    private func run(_ step: FlowStep, trees: [[ElementInfo]], isAndroid: Bool = false,
                     configure: (FakeAppDriver) -> Void) async -> StepOutcome {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: trees)
        driver.advancesOnSends = true
        configure(driver)
        return await StepExecutor(driver: driver, isAndroid: isAndroid, tunables: RunTunables()).execute(step)
    }
    private func gone(_ outcome: StepOutcome) -> Bool { outcome.notes.contains(.modalGoneAfterScroll) }

    // MARK: iOS inapp-boost(modalScope)

    func testScrollNotesWhenTheModalScopeDisappearsAndOutsideElementsReturn() async {
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, behindTree]) {
            $0.modalScopeBySends = [self.scope, nil]
        }
        XCTAssertTrue(StepExecutor.isSuccess(outcome.status), "\(outcome.status)")
        XCTAssertTrue(gone(outcome), "\(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("a modal at"), outcome.driverFallback ?? "")
    }

    func testScrollToEdgeNotesWhenTheModalScopeDisappears() async {
        let outcome = await run(FlowStep(action: "scrollToEdge", direction: "down"), trees: [dialogTree, behindTree]) {
            $0.modalScopeBySends = [self.scope, nil]
        }
        XCTAssertTrue(StepExecutor.isSuccess(outcome.status), "\(outcome.status)")
        XCTAssertTrue(gone(outcome), "\(outcome.notes)")
    }

    func testSwipeNotesWhenTheModalScopeDisappears() async {
        let outcome = await run(FlowStep(action: "swipe", direction: "up"), trees: [dialogTree, behindTree]) {
            $0.modalScopeBySends = [self.scope, nil]
        }
        XCTAssertTrue(gone(outcome), "\(outcome.notes)")
    }

    func testFlickNotesWhenTheModalScopeDisappears() async {
        let outcome = await run(FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue), trees: [dialogTree, behindTree]) {
            $0.modalScopeBySends = [self.scope, nil]
        }
        XCTAssertTrue(gone(outcome), "\(outcome.notes)")
    }

    /// 反例: 申告が残る(ダイアログの中の一覧を送った)
    func testNoNoteWhenTheDeclarationStays() async {
        let list = [el(2, "dlg_row_9", FTRect(x: 100, y: 330, width: 100, height: 40))]
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, list]) {
            $0.modalScopeBySends = [self.scope, self.scope]
        }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    /// 反例: 申告は消えたが枠の外の要素が戻っていない(全画面のカバーが階層から外れただけの形)
    func testNoNoteWhenNothingOutsideReturned() async {
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, dialogTree]) {
            $0.modalScopeBySends = [self.scope, nil]
        }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    /// settle: false の最後の送りの後は木を撮らないので言わない
    func testNoNoteWithoutTheSettleRead() async {
        var step = FlowStep(action: "scroll", direction: "down")
        step.settle = false
        let outcome = await run(step, trees: [dialogTree, behindTree]) { $0.modalScopeBySends = [self.scope, nil] }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    /// 前後でアプリが替わった(前面を離れた)ときは言わない
    func testNoNoteWhenTheForegroundAppChanged() async {
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, behindTree]) {
            $0.modalScopeBySends = [self.scope, nil]
            $0.sessionBundleIDs = ["com.app", "com.app", "com.other"]
        }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    func testNoNoteWhenTheAfterTreeIsEmpty() async {
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, []]) {
            $0.modalScopeBySends = [self.scope, nil]
        }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    // MARK: Android(浮いた窓)

    func testAndroidFloatingWindowClosedIsNoted() async {
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, behindTree], isAndroid: true) {
            $0.activeWindowFrames = [self.dialogFrame, self.screen]
        }
        XCTAssertTrue(gone(outcome), "\(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("window smaller than the screen"), outcome.driverFallback ?? "")
    }

    func testAndroidFloatingWindowStayingOpenIsNotNoted() async {
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [dialogTree, dialogTree], isAndroid: true) {
            $0.activeWindowFrames = [self.dialogFrame, self.dialogFrame]
        }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    // MARK: iOS xcuitest(木の sheet)

    func testActionSheetClosedIsNotedInATreeOnlyShape() async throws {
        let sheet = try TreeCoverageTrees.load("ios-action-sheet").elements
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [sheet, behindTree]) { _ in }
        XCTAssertTrue(gone(outcome), "\(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("an action sheet"), outcome.driverFallback ?? "")
    }

    func testActionSheetStayingIsNotNoted() async throws {
        let sheet = try TreeCoverageTrees.load("ios-action-sheet").elements
        let outcome = await run(FlowStep(action: "scroll", direction: "down"), trees: [sheet, sheet + behindTree]) { _ in }
        XCTAssertFalse(gone(outcome), "\(outcome.notes)")
    }

    // MARK: 判定の純粋関数(`FrontModalWatch`)

    private func snap(_ elements: [ElementInfo], scope: ModalScopeCover? = nil, window: FTRect? = nil, bundle: String? = nil) -> SnapshotResponse {
        var s = SnapshotResponse(sessionBundleID: bundle, screen: screen, elements: elements, truncatedCount: 0, activeWindowFrame: window)
        s.modalScope = scope
        return s
    }

    func testPureSheetCoverAndGone() throws {
        let before = try TreeCoverageTrees.load("ios-action-sheet")
        let cover = try XCTUnwrap(FrontModalWatch.cover(before: before, isAndroid: false))
        XCTAssertTrue(cover.describe.hasPrefix("an action sheet"), cover.describe)
        XCTAssertTrue(FrontModalWatch.gone(cover, before: before, after: snap(behindTree)))
        XCTAssertFalse(FrontModalWatch.gone(cover, before: before, after: before), "開いたまま")
        XCTAssertFalse(FrontModalWatch.gone(cover, before: before, after: snap([])), "空の木では言わない")
    }

    func testPureNoCoverWithoutEvidence() {
        XCTAssertNil(FrontModalWatch.cover(before: snap(behindTree), isAndroid: false))
        XCTAssertNil(FrontModalWatch.cover(before: snap([], scope: scope), isAndroid: false), "空の木")
        XCTAssertNil(FrontModalWatch.cover(before: snap(dialogTree, scope: ModalScopeCover(droppedCount: 0, frames: [dialogFrame])),
                                           isAndroid: false), "droppedCount 0")
    }

    func testPureBundleChangeSuppresses() {
        let before = snap(dialogTree, scope: scope, bundle: "a")
        let cover = FrontModalWatch.cover(before: before, isAndroid: false)!
        XCTAssertTrue(FrontModalWatch.gone(cover, before: before, after: snap(behindTree, bundle: "a")))
        XCTAssertFalse(FrontModalWatch.gone(cover, before: before, after: snap(behindTree, bundle: "b")))
    }
}
