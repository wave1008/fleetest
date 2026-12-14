// アプリを離れる・止める・URL で移すコマンドの後は、直前の type の「キーボードが出るのを待つ」印を持ち越さない
// (持ち越すと次のロケータ操作が上限まで待って事実と違う keyboard-not-shown-after-type を立てた)。
// back() がキーボードを閉じただけ・戻っていないと言えるとき、後続の失敗の ⚠️ がそれを名指す。

import XCTest
import FTCore
@testable import FTCore
@testable import FTDSL

final class KeyboardMarksAndBackKeyboardTests: XCTestCase {
    private final class StubDriver: AppDriver, @unchecked Sendable {
        /// true の間は画面の中にキーボードの枠を載せる。`back()` が false にする(キーボードを閉じただけで同じ画面に留まる形)
        var keyboardUp = false
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            var snapshot = SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "button", identifier: screenID, label: screenID.uppercased(), value: nil,
                                                    placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)],
                             truncatedCount: 0)
            snapshot.keyboardFrame = keyboardUp ? FTRect(x: 0, y: 500, width: 400, height: 300) : nil
            snapshot.keyboardShown = keyboardUp
            return snapshot
        }
        /// true なら in-app の申告が「戻る身振りが無い」(深さ 1 のスタックだけ)と答え、back() は左端のドラッグを撃たない(back-no-gesture)
        var noBackGesture = false
        /// true なら back() が左端のドラッグで押せる要素を横切り(back-crossed-tappables)、木が別の画面に替わる
        var crossesTappables = false
        private(set) var lastBackCrossedTappables = false
        private var screenID = "a"
        func inAppBackGesture() async -> BackGestureFactsResponse? {
            noBackGesture ? BackGestureFactsResponse(stacks: [.init(depth: 1, popEnabled: true)], leftEdgeRecognizers: [], flutterSurface: false) : nil
        }
        func back() async throws {
            if noBackGesture, await BackGestureGate.current?.skipsDrag() == true { return }
            if crossesTappables { lastBackCrossedTappables = true; screenID = "z" }
            keyboardUp = false
        }
        func home() async throws {}
        func openURL(_ url: String, bundleID: String?) async throws {}
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(platform: String = "ios", keyboardUp: Bool = false, noBackGesture: Bool = false, crossesTappables: Bool = false,
                     _ body: (FTDriveCore) -> Void) -> (core: FTDriveCore, events: [ScenarioEvent]) {
        var events: [ScenarioEvent] = []
        let driver = StubDriver()
        driver.keyboardUp = keyboardUp
        driver.noBackGesture = noBackGesture
        driver.crossesTappables = crossesTappables
        let core = FTDriveCore(driver: driver, platform: platform, app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-keyboard-marks-test.json"),
                               emit: { events.append($0) })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        body(core)
        return (core, events)
    }

    private func armedAfter(_ command: () -> Void) -> Bool {
        run { core in
            core.executor.pendingTypeKeyboard = .init(keyboardBefore: nil, endedWithNewline: false, followsFieldTap: true)
            command()
        }.core.executor.pendingTypeKeyboard != nil
    }

    func testOpenURLAndHomeAndSwitcherDropTheKeyboardWaitMark() {
        XCTAssertFalse(armedAfter { openURL("myapp://x") }, "openURL の後に印が残った")
        XCTAssertFalse(armedAfter { home() }, "home の後に印が残った")
        XCTAssertFalse(armedAfter { terminateApp() }, "terminateApp の後に印が残った")
    }

    /// 対照: キーボードを残す操作(ロケータ操作 = 検証)は印を捨てない(消費する側が扱う)
    func testACommandThatKeepsTheKeyboardDoesNotDropTheMark() {
        let keptByWait = run { core in
            core.executor.pendingTypeKeyboard = .init(keyboardBefore: nil, endedWithNewline: false, followsFieldTap: false)
            FTDSL.wait(0)
        }.core.executor.pendingTypeKeyboard != nil
        XCTAssertTrue(keptByWait, "wait は印を捨ててはいけない")
    }

    func testTheCommandSetPinsTheKeyboardLeavingCommands() {
        XCTAssertEqual(FTDriveCore.keyboardDismissingCommands,
                       ["home", "appSwitcher", "tapAppIcon", "openURL", "terminateApp", "removeApp"])
    }

    /// back() がキーボードを閉じただけ(Android)なら、続く失敗の ⚠️ が直前の back() を名指す。間に別のステップが挟まれば名指さない
    func testFailureAfterABackThatOnlyClosedTheKeyboardNamesTheBack() {
        let named = run(platform: "android", keyboardUp: true) { _ in
            back()
            exist("#gone", waitSeconds: 0)
        }.events.filter { $0.kind == "log" }.compactMap(\.message)
        XCTAssertTrue(named.contains { $0.contains("The preceding back() only closed the soft keyboard") }, "\(named)")
        XCTAssertFalse(named.contains { $0.contains("closed the soft keyboard: back closed") }, "前置きと本文が重なっている: \(named)")

        let between = run(platform: "android", keyboardUp: true) { _ in
            back()
            tap("#a")
            exist("#gone", waitSeconds: 0)
        }.events.filter { $0.kind == "log" }.compactMap(\.message)
        XCTAssertFalse(between.contains { $0.contains("The preceding back() only closed the soft keyboard") }, "\(between)")
    }

    /// 対照: キーボードが出ていなかった back() の後の失敗には言わない
    func testNotSaidWhenTheBackDidNotCloseTheKeyboard() {
        let logs = run(platform: "android", keyboardUp: false) { _ in
            back()
            exist("#gone", waitSeconds: 0)
        }.events.filter { $0.kind == "log" }.compactMap(\.message)
        XCTAssertFalse(logs.contains { $0.contains("only closed the soft keyboard") }, "\(logs)")
    }

    /// 戻っていない形の back() の後の失敗は、⚠️ が直前の back() を名指す(撃っていない no-gesture は言い切り・木が同一の ineffective は推量)。
    /// 間に別のステップが挟まれば名指さない。キーボードを閉じただけ・言い切らない注記(back-crossed-tappables)の back() には言わない
    func testFailureAfterABackThatStayedNamesTheBack() {
        let noGesture = "The preceding back() did not swipe"
        let ineffective = "The preceding back() appears not to have moved the app off"
        func logs(platform: String = "android", keyboardUp: Bool = false, noBackGesture: Bool = false, crossesTappables: Bool = false,
                  _ body: () -> Void) -> [String] {
            run(platform: platform, keyboardUp: keyboardUp, noBackGesture: noBackGesture, crossesTappables: crossesTappables) { _ in body() }
                .events.filter { $0.kind == "log" }.compactMap(\.message)
        }
        let afterIneffective = logs { back(); exist("#gone", waitSeconds: 0) }
        XCTAssertTrue(afterIneffective.contains { $0.contains(ineffective) }, "\(afterIneffective)")
        XCTAssertFalse(afterIneffective.contains { $0.contains(noGesture) }, "\(afterIneffective)")

        let afterNoGesture = logs(platform: "ios", noBackGesture: true) { back(); exist("#gone", waitSeconds: 0) }
        XCTAssertTrue(afterNoGesture.contains { $0.contains(noGesture) }, "\(afterNoGesture)")
        XCTAssertFalse(afterNoGesture.contains { $0.contains(ineffective) }, "\(afterNoGesture)")

        let between = logs { back(); tap("#a"); exist("#gone", waitSeconds: 0) }
        XCTAssertFalse(between.contains { $0.contains("The preceding back()") && !$0.contains("soft keyboard") }, "\(between)")

        let keyboardOnly = logs(keyboardUp: true) { back(); exist("#gone", waitSeconds: 0) }
        XCTAssertFalse(keyboardOnly.contains { $0.contains(ineffective) || $0.contains(noGesture) }, "\(keyboardOnly)")

        let crossed = logs(platform: "ios", crossesTappables: true) { back(); exist("#gone", waitSeconds: 0) }
        XCTAssertFalse(crossed.contains { $0.contains(ineffective) || $0.contains(noGesture) }, "\(crossed)")
    }

    /// Android の回転で Activity が作り直されキーボードが消えた(回した後の木がキーボード無し)なら印を捨てる。
    /// 対照: キーボードが残っている・iOS・木が読めないときは捨てない
    func testRotationDropsTheMarkOnlyWhenAndroidTreeHasNoKeyboard() {
        let screen = FTRect(x: 0, y: 0, width: 800, height: 400)
        func snap(keyboard: Bool) -> SnapshotResponse {
            var s = SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: [], truncatedCount: 0)
            s.keyboardFrame = keyboard ? FTRect(x: 0, y: 200, width: 800, height: 200) : nil
            return s
        }
        func armedAfter(android: Bool, _ snapshot: SnapshotResponse?) -> Bool {
            run { core in
                core.executor.pendingTypeKeyboard = .init(keyboardBefore: nil, endedWithNewline: false, followsFieldTap: false)
                core.executor.dropKeyboardMarksIfRotationRemovedKeyboard(isAndroid: android, after: snapshot)
            }.core.executor.pendingTypeKeyboard != nil
        }
        XCTAssertFalse(armedAfter(android: true, snap(keyboard: false)), "キーボードが消えたのに印が残った")
        XCTAssertTrue(armedAfter(android: true, snap(keyboard: true)), "キーボードが残るのに印を捨てた")
        XCTAssertTrue(armedAfter(android: false, snap(keyboard: false)), "iOS の印を捨てた")
        XCTAssertTrue(armedAfter(android: true, nil), "木が読めないのに印を捨てた")
    }
}
