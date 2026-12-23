// DriverError.errorDescription は構成(プラットフォーム込みのブリッジ・実機か)ごとに
// その構成で起こりうる原因だけを並べる(DriverErrorContext/DriverErrorMessage 参照)。
//
// 2026-09-16 の負荷テストで実際に踏んだ2件:
// - Android エミュレータの adb 断に iOS の in-app ブリッジ向けの案内(「シミュレータ専用」)が付いた
// - iOS xcuitest ランナーを外から殺した接続拒否で「アプリが落ちた」が第一容疑にされた
//   (xcuitest はアプリと別プロセスなので的外れ)

import XCTest
@testable import FTCore

final class DriverErrorMessageTests: XCTestCase {

    private let iosInAppSimulator = DriverErrorContext(bridge: .iosInApp, physicalDevice: false)
    private let iosXCUITestSimulator = DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false)
    private let iosXCUITestPhysical = DriverErrorContext(bridge: .iosXCUITest, physicalDevice: true)
    private let androidEmulator = DriverErrorContext(bridge: .android, physicalDevice: false)
    private let androidPhysical = DriverErrorContext(bridge: .android, physicalDevice: true)

    // MARK: - unreachable: 構成ごとの文面を等号固定する

    func testUnreachableIOSInAppSimulator() {
        let text = DriverErrorMessage.unreachable(context: iosInAppSimulator, detail: "connection refused")
        XCTAssertEqual(text,
            "Cannot reach the driver (not running, or slow to respond). In inapp-boost mode the"
                + " backgrounded app can be suspended, so TCP is accepted but no HTTP response comes"
                + " back. Check: fleetest bridge up."
                + " connection refused")
    }

    func testUnreachableIOSXCUITestPhysical() {
        let text = DriverErrorMessage.unreachable(context: iosXCUITestPhysical, detail: "timed out")
        XCTAssertEqual(text,
            "Cannot reach the driver (not running, or slow to respond)."
                + " Check: fleetest bridge up. timed out")
    }

    func testUnreachableAndroidEmulator() {
        let text = DriverErrorMessage.unreachable(context: androidEmulator,
                                                   detail: "adb forward failed: adb: device offline")
        XCTAssertEqual(text,
            "Cannot reach the driver (not running, or slow to respond). Check: adb devices,"
                + " `fleetest doctor`, or try `fleetest bridge up --platform android --serial <serial>` (without --serial it restarts every connected Android device)."
                + " adb forward failed: adb: device offline")
    }

    func testUnreachableAndroidPhysical() {
        let text = DriverErrorMessage.unreachable(context: androidPhysical,
                                                   detail: "adb forward failed: adb: device offline")
        XCTAssertEqual(text,
            "Cannot reach the driver (not running, or slow to respond). Check: adb devices,"
                + " `fleetest doctor`, or try `fleetest bridge up --platform android --serial <serial>` (without --serial it restarts every connected Android device)."
                + " adb forward failed: adb: device offline")
    }

    /// **Android の文面には "xcuitest" も "inapp" も出ない**(2026-09-16 に実際に踏んだ
    /// 事故: Android の一時的な adb 断に iOS 向けの案内が付いた)
    func testAndroidUnreachableMessagesNeverMentionIOSBridges() {
        for context in [androidEmulator, androidPhysical] {
            let text = DriverErrorMessage.unreachable(context: context, detail: "device offline")
            XCTAssertFalse(text.lowercased().contains("xcuitest"), text)
            XCTAssertFalse(text.lowercased().contains("inapp"), text)
            XCTAssertFalse(text.lowercased().contains("hybrid"), text)
        }
    }

    // MARK: - connectionRefused: 構成ごとの文面を等号固定する

    func testConnectionRefusedIOSInApp() {
        let text = DriverErrorMessage.connectionRefused(context: iosInAppSimulator, detail: "refused")
        XCTAssertEqual(text,
            "Connection to the driver was refused (nothing listening on the port). If this happened"
                + " mid-run, the app under test most likely exited or crashed (the in-app bridge lives"
                + " inside the app, so it becomes unreachable the moment the app dies)."
                + " If the app has not been started yet, check: fleetest bridge up. Detail: refused")
    }

    /// 実機の in-app は端末との経路が間に入るので「アプリが落ちた」と言い切らない(経路の事実は detail の注記が言う)
    func testConnectionRefusedIOSInAppPhysicalDoesNotBlameTheApp() {
        let text = DriverErrorMessage.connectionRefused(
            context: DriverErrorContext(bridge: .iosInApp, physicalDevice: true), detail: "refused")
        XCTAssertFalse(text.contains("most likely exited or crashed"), text)
        XCTAssertTrue(text.contains("the link to the physical device was lost"), text)
    }

    func testConnectionRefusedIOSXCUITestPhysical() {
        let text = DriverErrorMessage.connectionRefused(context: iosXCUITestPhysical, detail: "refused")
        XCTAssertEqual(text,
            "Connection to the driver was refused (nothing listening on the port). If this happened"
                + " mid-run, either the XCUITest runner stopped or the link to the physical device"
                + " was lost (USB/Wi-Fi) — the note in the detail says which when the transport can"
                + " tell. On xcuitest the bridge runs in a separate process from the app under test,"
                + " so a crashed app alone would not explain this."
                + " If the app has not been started yet, check: fleetest bridge up. Detail: refused")
    }

    func testConnectionRefusedIOSXCUITestSimulator() {
        let text = DriverErrorMessage.connectionRefused(context: iosXCUITestSimulator, detail: "refused")
        XCTAssertEqual(text,
            "Connection to the driver was refused (nothing listening on the port). If this happened"
                + " mid-run, the XCUITest runner most likely stopped (on xcuitest the bridge runs in a"
                + " separate process from the app under test, so a crashed app alone would not explain"
                + " this). If the app has not been started yet, check: fleetest bridge up. Detail: refused")
    }

    func testConnectionRefusedAndroidEmulator() {
        let text = DriverErrorMessage.connectionRefused(context: androidEmulator, detail: "refused")
        XCTAssertEqual(text,
            "Connection to the driver was refused (nothing listening on the port). If this happened"
                + " mid-run, the Android bridge (a separate instrumentation process) most likely"
                + " stopped — it does not live inside the app under test. If the app has not been"
                + " started yet, check: adb devices. Detail: refused")
    }

    func testConnectionRefusedAndroidPhysical() {
        let text = DriverErrorMessage.connectionRefused(context: androidPhysical, detail: "refused")
        XCTAssertEqual(text,
            "Connection to the driver was refused (nothing listening on the port). If this happened"
                + " mid-run, the Android bridge (a separate instrumentation process) most likely"
                + " stopped — it does not live inside the app under test. If the app has not been"
                + " started yet, check: adb devices. Detail: refused")
    }

    /// **xcuitest の接続拒否では「アプリが落ちた」を第一容疑にしない**(2026-09-16 に実際に踏んだ:
    /// iOS 実機の xcuitest ランナーを外から殺したときにこの文言が出て誤誘導した)。
    /// xcuitest はブリッジがアプリと別プロセスなので、inapp 専用の説明を出してはいけない
    func testXCUITestConnectionRefusedDoesNotBlameTheAppFirst() {
        for context in [iosXCUITestSimulator, iosXCUITestPhysical] {
            let text = DriverErrorMessage.connectionRefused(context: context, detail: "refused")
            XCTAssertFalse(text.contains("app under test most likely exited or crashed"), text)
            XCTAssertTrue(text.contains("XCUITest runner"), text)
        }
    }

    /// **Android の接続拒否の文面にも "xcuitest" は出ない**
    func testAndroidConnectionRefusedNeverMentionsXCUITest() {
        for context in [androidEmulator, androidPhysical] {
            let text = DriverErrorMessage.connectionRefused(context: context, detail: "refused")
            XCTAssertFalse(text.lowercased().contains("xcuitest"), text)
        }
    }

    // MARK: - DriverError.errorDescription 経由でも同じ文面が出る(配線の固定)

    func testDriverErrorErrorDescriptionDelegatesToDriverErrorMessage() {
        let unreachable = DriverError.bridgeUnreachable(context: androidEmulator, detail: "device offline")
        XCTAssertEqual(unreachable.errorDescription,
                       DriverErrorMessage.unreachable(context: androidEmulator, detail: "device offline"))

        let refused = DriverError.bridgeConnectionRefused(context: iosXCUITestPhysical, detail: "refused")
        XCTAssertEqual(refused.errorDescription,
                       DriverErrorMessage.connectionRefused(context: iosXCUITestPhysical, detail: "refused"))
    }

    /// DR-283: アプリの運命の文は1行目が事実だけ・対処は次の行(起動し直せ・ブリッジを上げ直しても効かない 等)
    func testAppFateMessagesPutTheRemedyOnTheNextLine() throws {
        for fate in [AppFate.crashed, .stoppedBySession, .inBackground, .processGone] {
            let text = try XCTUnwrap(DriverErrorMessage.appFateMessage(fate, detail: "detail-fact", physicalDevice: false, refused: false))
            let split = FailureTextLayout.splitRemedy(text)
            XCTAssertFalse(split.remedyLines.isEmpty, "\(fate): \(text)")
            XCTAssertFalse(split.fact.lowercased().contains("launch the app again") || split.fact.contains("Launch it again")
                           || split.fact.contains("Bring the app back"), "\(fate): 対処が1行目に混ざった: \(split.fact)")
        }
        let crashed = try XCTUnwrap(DriverErrorMessage.appFateMessage(.crashed, detail: "detail-fact", physicalDevice: false, refused: false))
        XCTAssertTrue(FailureTextLayout.splitRemedy(crashed).fact.contains("detail-fact"), "detail は事実の側: \(crashed)")
    }

    /// 実機はクラッシュ報告を読まない(探していない)ので、「報告が無かった」と言わない。Simulator は探した事実を言う
    func testProcessGoneOnPhysicalDoesNotClaimNoCrashReport() throws {
        let physical = try XCTUnwrap(DriverErrorMessage.appFateMessage(.processGone, detail: "", physicalDevice: true, refused: false))
        XCTAssertFalse(physical.contains("no crash report was found"), physical)
        XCTAssertTrue(physical.contains("crash reports on a physical device are not read"), physical)
        let sim = try XCTUnwrap(DriverErrorMessage.appFateMessage(.processGone, detail: "", physicalDevice: false, refused: false))
        // 報告は後から書かれることがある = 「まだ」を落とさない
        XCTAssertTrue(sim.contains("no crash report was found yet"), sim)
    }

    /// 実機で接続を断られた形はトンネルが無いこともある = 「ブリッジは無事」と言わない。他の形では言う
    func testProcessGoneOnPhysicalRefusalDoesNotCallTheBridgeFine() throws {
        func text(physical: Bool, refused: Bool) throws -> String {
            try XCTUnwrap(DriverErrorMessage.appFateMessage(.processGone, detail: "", physicalDevice: physical, refused: refused))
        }
        XCTAssertFalse(try text(physical: true, refused: true).contains("the bridge itself is fine"))
        XCTAssertTrue(try text(physical: true, refused: false).contains("the bridge itself is fine"))
        XCTAssertTrue(try text(physical: false, refused: true).contains("the bridge itself is fine"))
    }

    /// プロセスが居ない(記録なし)の1行目は「ブリッジの不達」でなくアプリが居ないこと。bridge up を勧めず、入力の途中の可能性を言う
    func testProcessGoneFateLeadsWithTheAppNotTheBridge() {
        let context = DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: .processGone)
        for text in [DriverErrorMessage.unreachable(context: context, detail: "The network connection was lost."),
                     DriverErrorMessage.connectionRefused(context: context, detail: "refused")] {
            let split = FailureTextLayout.splitRemedy(text)
            XCTAssertTrue(split.fact.hasPrefix("The app under test is not running"), text)
            XCTAssertFalse(text.contains("bridge up"), text)
            XCTAssertTrue(split.remedyLines.contains("part of it may already have reached the app"), text)
        }
        let error = DriverError.bridgeUnreachable(context: context, detail: "x")
        XCTAssertEqual(error.stepFailureKind, .appNotRunning, "ブリッジの不達として振り直すと、実機のクラッシュが2回目の緑で消える")
    }

    // MARK: - アプリは生きているのに in-app ブリッジが答えなかった失敗は、注記と run の振り直しの理由でそう言う

    private func notes(fate: AppFate?) async -> [StepNote] {
        let element = ElementInfo(ref: 1, type: "button", identifier: "btn", label: "btn", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element]])
        driver.tapErrors = [DriverError.bridgeUnreachable(
            context: DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: fate), detail: "timed out")]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"))).notes
    }

    func testOnlyTheAliveButSilentAppIsNoted() async {
        let silent = await notes(fate: .aliveButNotAnswering)
        XCTAssertTrue(silent.contains(.appAliveInAppBridgeSilent), "\(silent)")
        for fate: AppFate? in [.processGone, nil] {
            let other = await notes(fate: fate)
            XCTAssertFalse(other.contains(.appAliveInAppBridgeSilent), "\(other)")
        }
    }

    func testTheRequeueReasonSaysSoOnlyWithTheNote() {
        XCTAssertEqual(ScenarioRunner.unreachableReason("an unreachable bridge", appBridgeSilent: false), "an unreachable bridge")
        XCTAssertEqual(ScenarioRunner.unreachableReason("an unreachable bridge", appBridgeSilent: true),
                       "an unreachable bridge — the app's process was still alive, but the in-app bridge inside it did not answer")
    }
}
