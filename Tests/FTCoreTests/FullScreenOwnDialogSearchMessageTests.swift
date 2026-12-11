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

    private func failure(windows: [String], maxSwipes: Int = 2) async -> String {
        let tree = [el(1, "list", FTRect(x: 0, y: 0, width: 400, height: 800), scrollable: true),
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
        let line = "Window{x com.app/Main} " + StepExecutor.ownDialogFrameText(FTRect(x: 0, y: 0, width: 400, height: 800))
            + StepExecutor.ownDialogWindowMarker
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
        let line = "Window{x com.app/Main} " + StepExecutor.ownDialogFrameText(FTRect(x: 0, y: 0, width: 400, height: 800))
            + StepExecutor.ownDialogWindowMarker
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
}
