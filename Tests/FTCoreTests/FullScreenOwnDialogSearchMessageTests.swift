// Android で上下いっぱいの自前のダイアログ窓(RN の Modal)が前面のまま、裏の対象を探して1度も動かなかった失敗文が、
// 窓の事実と「裏なら先に閉じる」を言う(OI-609)。破ると: 前面の窓を言わずに逆向き・maxSwipes の案内だけを出す
import XCTest
@testable import FTCore

final class FullScreenOwnDialogSearchMessageTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, _ frame: FTRect, scrollable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "view", identifier: id, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: ref)
        if scrollable { e.scrollable = true }
        return e
    }

    private func failure(windows: [String], maxSwipes: Int = 2, scrollable: Bool = true) async -> String {
        let tree = [el(1, "list", FTRect(x: 0, y: 0, width: 400, height: 800), scrollable: scrollable),
                    el(2, "dialog_title", FTRect(x: 40, y: 300, width: 320, height: 40))]
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree])
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .reactNative)
        executor.foregroundWindowLines = { _ in windows }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", maxSwipes: maxSwipes,
                                                      occlusionGuard: false))
        guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return message.description
    }

    func testFullScreenOwnDialogIsNamedWithCloseAdvice() async {
        let line = "Window{x com.app/Main} " + OwnDialogWindows.frameText(FTRect(x: 0, y: 0, width: 400, height: 800))
            + OwnDialogWindows.marker
        let message = await failure(windows: [line])
        let lines = message.components(separatedBy: "\n")
        XCTAssertTrue(lines[0].contains("nothing moved at all"), message)
        XCTAssertTrue(lines[0].contains("the app's own dialog window is in front of the screen"), message)
        XCTAssertEqual(lines.dropFirst().first, "If the target is behind it, close the dialog first — swipes do not reach what is behind it.", message)
    }

    /// 反例: 窓の申告が無ければ従来の文のまま
    func testWithoutOwnDialogWindowTheMessageIsUnchanged() async {
        let message = await failure(windows: [])
        XCTAssertTrue(message.contains("nothing moved at all"), message)
        XCTAssertFalse(message.contains("dialog"), message)
    }

    /// 止まりの判定より先に上限が尽きる1本の探索でも、払いの本数で名指しが割れない。破ると: 1行目に窓が無く対処の行も無い
    func testSingleSwipeSearchAlsoNamesTheOwnDialog() async {
        let line = "Window{x com.app/Main} " + OwnDialogWindows.frameText(FTRect(x: 0, y: 0, width: 400, height: 800))
            + OwnDialogWindows.marker
        let message = await failure(windows: [line], maxSwipes: 1)
        let lines = message.components(separatedBy: "\n")
        XCTAssertTrue(lines[0].contains("the app's own dialog window is in front of the screen"), message)
        XCTAssertEqual(lines.dropFirst().first, "If the target is behind it, close the dialog first — swipes do not reach what is behind it.", message)
    }

    /// 反例: 1本の探索でも窓の申告が無ければ窓を言わない
    func testSingleSwipeSearchWithoutOwnDialogSaysNothingOfADialog() async {
        let message = await failure(windows: [], maxSwipes: 1)
        XCTAssertFalse(message.contains("dialog"), message)
    }

    /// 上の判定が最後に読んだ木から渡る(実行機を通す)
    func testDirectionAdviceFollowsTheTreeThatWasRead() async {
        let line = "Window{x com.app/Main} " + OwnDialogWindows.frameText(FTRect(x: 0, y: 0, width: 400, height: 800))
            + OwnDialogWindows.marker
        let without = await failure(windows: [line], scrollable: false)
        XCTAssertTrue(without.contains("close the dialog first"), without)
        XCTAssertFalse(without.contains("opposite direction"), without)
        let with = await failure(windows: [line])
        XCTAssertTrue(with.contains("opposite direction"), with)
    }

    /// 最後の木に送れる容器が無い回は、窓を名指したうえで向きの案内を出さない(上限と待ちの案内は残す)。ある木では従来どおり
    func testDirectionAdviceIsDroppedOnlyWhenTheTreeHasNoScrollArea() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up")
        let result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 2,
                                        stoppedUnmoving: true, contentEverMoved: false)
        func message(dialog: String?, hasArea: Bool) -> String {
            StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8, ownDialog: dialog, treeHasScrollArea: hasArea)
        }
        let dialog = " — the app's own dialog window is in front of the screen"
        let without = message(dialog: dialog, hasArea: false)
        XCTAssertFalse(without.contains("opposite direction"), without)
        XCTAssertTrue(without.contains("close the dialog first"), without)
        XCTAssertTrue(without.contains("Raising maxSwipes will not help."), without)
        XCTAssertTrue(without.contains("waitSeconds:"), without)
        XCTAssertTrue(message(dialog: dialog, hasArea: true).contains("opposite direction"))
        XCTAssertTrue(message(dialog: nil, hasArea: false).contains("opposite direction"), "窓を名指さない回は変えない")
    }
}
