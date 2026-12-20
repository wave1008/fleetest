// MCP の構成(窓の口は関所の `dialogSearchGateWindowLines` だけ・同期の `foregroundWindowLines` は渡さない)でも、Android の
// 見つからない失敗(tap・exist・探索)がアプリ自身のダイアログを名指す(`ownDialogHintOffPool`)。DSL の構成(同期の口がある)では
// 関所の口を失敗文のために引かない。破ると: ft_batch・ft_scroll_to の失敗がダイアログに触れず待ち・送りを勧める
import XCTest
@testable import FTCore

final class OwnDialogHintOffPoolTests: XCTestCase {
    private typealias Calls = LockedValue<Int>

    private let dialogLine = "com.example.app/Dialog " + OwnDialogWindows.marker

    private func el(_ ref: Int, _ id: String, _ frame: FTRect, scrollable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "view", identifier: id, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: ref)
        if scrollable { e.scrollable = true }
        return e
    }

    /// MCP の構成の executor(関所の口だけ)。`dsl: true` で同期の口も持たせる(DSL の構成)
    private func executor(_ tree: [ElementInfo], windows: [String], isAndroid: Bool = true, dsl: Bool = false,
                          calls: Calls) -> StepExecutor {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, releasesScrollTouch: true, isAndroid: isAndroid,
                                    tunables: RunTunables())
        executor.dialogSearchGateWindowLines = { _ in calls.withLock { $0 += 1 }; return windows }
        if dsl { executor.foregroundWindowLines = { _ in [] } }
        return executor
    }

    private func message(_ outcome: StepOutcome) -> String {
        guard case .failed(let message) = outcome.status else { return "not failed: \(outcome.status)" }
        return message.description
    }

    private var plainTree: [ElementInfo] { [el(1, "btn_open", FTRect(x: 0, y: 100, width: 200, height: 60))] }

    func testTapMissNamesTheDialogWithOnlyTheGateLines() async {
        let calls = Calls(0)
        let e = executor(plainTree, windows: [dialogLine], calls: calls)
        let text = message(await e.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_behind"), timeout: 0, occlusionGuard: false)))
        XCTAssertTrue(text.contains("the app's own dialog window is in front"), text)
    }

    func testExistFailureNamesTheDialogWithOnlyTheGateLines() async {
        let calls = Calls(0)
        let e = executor(plainTree, windows: [dialogLine], calls: calls)
        let text = message(await e.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_behind"), timeout: 0)))
        XCTAssertTrue(text.contains("the app's own dialog window is in front"), text)
    }

    /// 探索の失敗(上下いっぱいの窓 = 関所に掛からない形。OI-609 の文と同じ)
    func testScrollSearchFailureNamesTheDialogWithOnlyTheGateLines() async {
        let calls = Calls(0)
        let line = "Window{x com.app/Main} " + OwnDialogWindows.frameText(FTRect(x: 0, y: 0, width: 400, height: 800))
            + OwnDialogWindows.marker
        let tree = [el(1, "list", FTRect(x: 0, y: 0, width: 400, height: 800), scrollable: true),
                    el(2, "dialog_title", FTRect(x: 40, y: 300, width: 320, height: 40))]
        let e = executor(tree, windows: [line], calls: calls)
        let text = message(await e.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", maxSwipes: 2,
                                                    occlusionGuard: false)))
        XCTAssertTrue(text.contains("the app's own dialog window is in front of the screen"), text)
        XCTAssertTrue(text.contains("swipes do not reach what is behind it"), "探索の失敗文の分岐(関所の断りではない): \(text)")
        XCTAssertFalse(text.contains("no scroll was sent"), text)
    }

    /// 関所が払わずに断るとき、窓に送れる一覧が無ければ scrollFrame: を勧めない(名指す相手が無い)。一覧が2つなら勧める
    func testGateRefusalOffersScrollFrameOnlyWhenTheDialogHasLists() async {
        let window = FTRect(x: 20, y: 300, width: 360, height: 200)
        let line = "Window{x AlertDialog} " + OwnDialogWindows.frameText(window) + OwnDialogWindows.marker
        let title = el(1, "dialog_title", FTRect(x: 40, y: 310, width: 320, height: 40))
        let lists = [el(2, "list_a", FTRect(x: 30, y: 360, width: 160, height: 120), scrollable: true),
                     el(3, "list_b", FTRect(x: 210, y: 360, width: 160, height: 120), scrollable: true)]
        for (tree, offered) in [([title], false), ([title] + lists, true)] {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree])
            driver.activeWindowFrames = [window]
            let e = StepExecutor(driver: driver, occlusionOCRMode: .off, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables())
            e.dialogSearchGateWindowLines = { _ in [line] }
            let text = message(await e.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", maxSwipes: 2,
                                                        occlusionGuard: false)))
            XCTAssertTrue(text.contains("no scroll was sent"), "関所の断りに着いた: \(text)")
            XCTAssertEqual(text.contains("To scroll one of the lists inside the dialog, name it by wrapping the step in withScrollDown(scrollFrame: …) { }"), offered, text)
        }
    }

    /// 同期の口がある構成(DSL)は、同期の口が空でも関所の口を失敗文のために引かない(= 名指さない)。iOS も引かない
    func testGateLinesAreNotQueriedForTheMessageInDSLOrOnIOS() async {
        let dslCalls = Calls(0)
        let dsl = executor(plainTree, windows: [dialogLine], dsl: true, calls: dslCalls)
        let text = message(await dsl.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_behind"), timeout: 0)))
        XCTAssertFalse(text.contains("dialog window"), text)
        XCTAssertEqual(dslCalls.value, 0)
        let iosCalls = Calls(0)
        let ios = executor(plainTree, windows: [dialogLine], isAndroid: false, calls: iosCalls)
        _ = await ios.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_behind"), timeout: 0))
        XCTAssertEqual(iosCalls.value, 0)
    }

    /// 探索の失敗文は、名指しを使う分岐(1度も動かなかった停止)を通らない失敗では引かない(scrollFrame の容器が無い fail-fast)
    func testScrollFailureOutsideTheDialogBranchDoesNotQuery() async {
        let calls = Calls(0)
        let e = executor(plainTree, windows: [dialogLine], calls: calls)
        let text = message(await e.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", maxSwipes: 2,
                                                    occlusionGuard: false, scrollFrame: FlowLocator(id: "no_such_list"))))
        XCTAssertTrue(text.contains("matched nothing on this screen"), "scrollFrame の容器が無い文に着いた: \(text)")
        XCTAssertFalse(text.contains("dialog window"), text)
        XCTAssertEqual(calls.value, 0, text)
    }

    /// DSL の点の無い失敗は、入力中のカーソルのつまみ(NOT_TOUCH_MODAL の PopupWindow 120x120。Emulator で実測)をダイアログと呼ばない。
    /// メニュー・ドロップダウンの窓(touch modal)は呼ぶ
    func testDSLDoesNotCallTheCursorHandleADialog() async {
        let handle = "PopupWindow:bdcb3a3 " + OwnDialogWindows.frameText(FTRect(x: 208, y: 814, width: 120, height: 120), notTouchModal: true)
            + OwnDialogWindows.marker
        let menu = "PopupWindow:bc7be37 " + OwnDialogWindows.frameText(FTRect(x: 48, y: 541, width: 588, height: 480))
            + OwnDialogWindows.marker
        for (windows, named) in [([handle], false), ([menu], true)] {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [plainTree])
            let e = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: true, tunables: RunTunables())
            e.foregroundWindowLines = { _ in windows }
            let text = message(await e.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_behind"), timeout: 0)))
            XCTAssertEqual(text.contains("the app's own dialog window is in front"), named, text)
            // MCP の構成(関所の口だけ)の tap の失敗も同じ境界
            let mcp = executor(plainTree, windows: windows, calls: Calls(0))
            let tap = message(await mcp.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_behind"), timeout: 0, occlusionGuard: false)))
            XCTAssertEqual(tap.contains("the app's own dialog window is in front"), named, tap)
        }
    }

    /// 本番の DSL の構成(同期の口だけ)は、同期の版が空でも2回目の問い合わせをしない(関所の口が無い = 何も撃たない)
    func testDSLConfigQueriesTheSyncLinesOnlyOnce() async {
        let calls = Calls(0)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [plainTree])
        let e = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: true, tunables: RunTunables())
        e.foregroundWindowLines = { _ in calls.withLock { $0 += 1 }; return [] }
        _ = await e.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_behind"), timeout: 0))
        XCTAssertEqual(calls.value, 1)
    }
}
