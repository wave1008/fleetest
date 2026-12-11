// iOS でアプリ自身のアラートが木に描かれている(xcuitest モード = in-app の modalScope の申告が無い)とき、裏の要素への
// 見つからない失敗文がアラートを名指し、waitSeconds: を勧めない。アラートが無い木・Android は従来どおり

import XCTest
@testable import FTCore

final class InAppAlertNotFoundHintTests: XCTestCase {
    private final class AlertDriver: AppDriver {
        let withAlert: Bool
        let modalScope: ModalScopeCover?
        init(withAlert: Bool, modalScope: ModalScopeCover? = nil) { self.withAlert = withAlert; self.modalScope = modalScope }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            func el(_ ref: Int, _ type: String, _ label: String?, _ frame: FTRect, depth: Int) -> ElementInfo {
                ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: depth)
            }
            let elements = withAlert
                ? [el(1, "alert", "確認", FTRect(x: 60, y: 350, width: 280, height: 160), depth: 1),
                   el(2, "button", "キャンセル", FTRect(x: 60, y: 460, width: 140, height: 50), depth: 2),
                   el(3, "button", "OK", FTRect(x: 200, y: 460, width: 140, height: 50), depth: 2)]
                : [el(1, "button", "other", FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)]
            var response = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                            elements: elements, truncatedCount: 0)
            response.modalScope = modalScope
            return response
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func reason(withAlert: Bool, isAndroid: Bool,
                        step: FlowStep = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), timeout: 0),
                        modalScope: ModalScopeCover? = nil, namesAlertInSearch: Bool = true) async -> String {
        let executor = StepExecutor(driver: AlertDriver(withAlert: withAlert, modalScope: modalScope), isAndroid: isAndroid,
                                    tunables: RunTunables())
        executor.namesInAppAlertInSearchFailure = namesAlertInSearch
        let outcome = await executor.execute(step)
        if case .failed(let r) = outcome.status { return r }
        XCTFail("failed を期待: \(outcome.status)")
        return ""
    }

    func testTapBehindInAppAlertNamesTheAlertAndDoesNotSuggestWaiting() async {
        let m = await reason(withAlert: true, isAndroid: false)
        XCTAssertTrue(m.contains("alert \"確認\" (the app's own alert) is in front of the screen"), m)
        XCTAssertTrue(m.contains("\"キャンセル\" / \"OK\""), m)
        XCTAssertTrue(m.contains("close the alert first"), m)
        XCTAssertFalse(m.contains("waitSeconds:"), m)
    }

    func testNoAlertKeepsTheWaitAdvice() async {
        let m = await reason(withAlert: false, isAndroid: false)
        XCTAssertFalse(m.contains("the app's own alert"), m)
    }

    func testAndroidDoesNotUseTheIOSAlertHint() async {
        let m = await reason(withAlert: true, isAndroid: true)
        XCTAssertFalse(m.contains("the app's own alert"), m)
    }

    /// exist の失敗(操作側と別の連鎖 = r2 探索の ilocal F1)もアラートを名指す。アラートの無い木は名指さない
    func testExistBehindInAppAlertNamesTheAlert() async {
        let step = FlowStep(assert: "exists", locator: FlowLocator(id: "btn_behind"), timeout: 0)
        let m = await reason(withAlert: true, isAndroid: false, step: step)
        XCTAssertTrue(m.contains("alert \"確認\" (the app's own alert) is in front of the screen"), m)
        XCTAssertTrue(m.contains("close the alert first"), m)
        let none = await reason(withAlert: false, isAndroid: false, step: step)
        XCTAssertFalse(none.contains("the app's own alert"), none)
    }

    /// 探索(scroll:)の「何も動かなかった」失敗もアラートを名指す。Android はこの木からは言わない(窓の申告で言う)
    func testScrollSearchBehindInAppAlertNamesTheAlert() async {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", timeout: 0, maxSwipes: 2, occlusionGuard: false)
        let m = await reason(withAlert: true, isAndroid: false, step: step)
        XCTAssertTrue(m.contains("nothing moved"), "「何も動かなかった」の分岐に着いた: \(m)")
        XCTAssertTrue(m.contains("(the app's own alert) is in front of the screen"), m)
        XCTAssertTrue(m.contains("close the alert first"), m)
        XCTAssertFalse(m.contains("opposite direction"), "アラートの裏に逆向きは従えない: \(m)")
        let android = await reason(withAlert: true, isAndroid: true, step: step)
        XCTAssertFalse(android.contains("the app's own alert"), android)
    }

    /// in-app のモーダルの申告がある木(inapp-boost)の exist は、モーダルの文が言うのでアラートを重ねない
    func testExistDoesNotAddTheAlertWhenTheModalScopeSpeaks() async {
        let step = FlowStep(assert: "exists", locator: FlowLocator(id: "btn_behind"), timeout: 0)
        let modal = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 60, y: 350, width: 280, height: 160)])
        let m = await reason(withAlert: true, isAndroid: false, step: step, modalScope: modal)
        XCTAssertTrue(m.contains("modal"), "モーダルの文に着いた: \(m)")
        XCTAssertFalse(m.contains("(the app's own alert)"), m)
    }

    /// 呼び手(MCP の ft_scroll_to)が切れば、探索の失敗文はアラートを名指さない
    func testSearchFailureLeavesTheAlertToTheCallerWhenAsked() async {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", timeout: 0, maxSwipes: 2, occlusionGuard: false)
        let m = await reason(withAlert: true, isAndroid: false, step: step, namesAlertInSearch: false)
        XCTAssertTrue(m.contains("nothing moved"), m)
        XCTAssertFalse(m.contains("(the app's own alert)"), m)
    }

    /// iOS でアプリ自身のアラートが前面の「何も動かなかった」失敗は、読み込み待ち(waitSeconds:)を勧めない(名指しを呼び手が切った回も)。
    /// Android のダイアログの窓を名指した回は勧めたまま(窓の中の一覧の読み込みは待てば伸びる)。waitSeconds: を書いていない探索 = timeout nil
    func testFrontAlertDropsTheLoadingWaitAdvice() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", maxSwipes: 2)
        var result = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0, swipes: 2)
        result.stoppedUnmoving = true
        let alert = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8, ownDialog: nil, frontAlert: true)
        XCTAssertTrue(alert.contains("nothing moved"), alert)
        XCTAssertFalse(alert.contains("waitSeconds:"), alert)
        let androidDialog = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8,
                                                               ownDialog: " — the app's own dialog window is in front of the screen")
        XCTAssertTrue(androidDialog.contains("waitSeconds:"), "Android のダイアログは待ちを残す(変異の検出にも要る): \(androidDialog)")
    }

    /// iOS でアプリ自身のアラートが前面なら、止まり方に関わらずアラートを名指し、逆向き・maxSwipes・キーボードの案内を並べない
    /// (r3 探索: 「閉じよ」と同じ文で「scroll: .down を試せ」「close the keyboard」/ 上限で止まった回は名指しもしなかった)。
    /// アラートが無い回は従来どおり逆向きを勧める(変異の検出に要る)
    func testFrontAlertKeepsOnlyTheCloseAdviceInEveryStopShape() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "up", maxSwipes: 2)
        let named = " — alert \"確認\" (the app's own alert) is in front of the screen"
            + FailureTextLayout.remedyLine("If the target is behind it, close the alert first (tap one of its buttons)")
        var unmoving = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0, swipes: 2)
        unmoving.stoppedUnmoving = true
        unmoving.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        let plain = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0, swipes: 2)
        for result in [unmoving, plain] {
            let m = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8, ownDialog: named, frontAlert: true)
            XCTAssertTrue(m.contains("(the app's own alert)"), m)
            XCTAssertTrue(m.contains("close the alert first"), m)
            XCTAssertFalse(m.contains("opposite direction"), m)
            XCTAssertFalse(m.contains("close the keyboard"), m)
            XCTAssertFalse(m.contains("Raising maxSwipes"), m)
            XCTAssertEqual(m.components(separatedBy: "(the app's own alert)").count, 2, "1回だけ名指す: \(m)")
        }
        let none = StepExecutor.scrollNotFoundMessage(step, unmoving, defaultMaxSwipes: 8)
        XCTAssertTrue(none.contains("opposite direction"), none)
        // 数えた容器はアラート自身の2つの scrollView・キーボードはアラートの入力欄の物 = 1行目の事実にも添えない(r4 ilocal F2)
        var areas = unmoving
        areas.sameAxisAreas = 2
        let areasText = StepExecutor.scrollNotFoundMessage(step, areas, defaultMaxSwipes: 8, ownDialog: named, frontAlert: true)
        XCTAssertFalse(areasText.contains("scroll areas on screen"), areasText)
        XCTAssertFalse(areasText.contains("soft keyboard covers"), areasText)
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, areas, defaultMaxSwipes: 8).contains("scroll areas on screen"), "陽性対照")
        // 逆走査の後ろの「search with scroll:」の行(extraRemedyLines)も添えない
        var swept = unmoving
        swept.reverseSweepRan = true; swept.reverseSweepReachedStart = true
        let sweptText = StepExecutor.scrollNotFoundMessage(step, swept, defaultMaxSwipes: 8, ownDialog: named, frontAlert: true)
        XCTAssertFalse(sweptText.contains("search with scroll:"), sweptText)
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, swept, defaultMaxSwipes: 8).contains("search with scroll:"), "陽性対照")
        // 動いたまま使い切った回(アラートの中の一覧を送っていた)は maxSwipes の案内を残す
        var moving = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0, swipes: 2)
        moving.exhaustedWhileMoving = true
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, moving, defaultMaxSwipes: 8, ownDialog: named, frontAlert: true)
            .contains("Raise maxSwipes"))
        // 前面が別のアプリになった回はアプリへ戻す案内を残す(アラートの名指しで消さない)
        var left = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0, swipes: 2)
        left.appLeftForeground = "com.apple.springboard"
        let leftText = StepExecutor.scrollNotFoundMessage(step, left, defaultMaxSwipes: 8, ownDialog: named, frontAlert: true)
        XCTAssertFalse(leftText.contains("(the app's own alert)"), leftText)
        XCTAssertTrue(leftText.lowercased().contains("bring") || leftText.contains("launchApp"), leftText)
    }
}
