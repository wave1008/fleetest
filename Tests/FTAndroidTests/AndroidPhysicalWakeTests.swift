// Android 実機の画面は端末の設定で消える(ツールは消灯を抑止しない = 2026-09-05 ユーザー決定)。
// 起こすのが run 開始時の1回だけだと、途中で1回消えた後の全シナリオが launch 500 で落ち、
// 消灯に一言も触れなかった(2026-09-11 Pixel 4a: 22/24 赤)。そこでシナリオごと(子プロセス)と
// MCP の呼び出しごとに1往復で確かめ、消灯・ロック中のときだけ起こす。
// adb の実体は要るので、ここで固めるのは出力の読み方と配線(ソース走査)

import XCTest
@testable import FTAndroid
import FTCore

final class AndroidPhysicalWakeTests: XCTestCase {

    // MARK: - 確認の出力(実機の dumpsys の行をそのまま)

    func testAwakeWithAResumedActivityNeedsNothing() {
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: """
              mWakefulness=Awake
                topResumedActivity=ActivityRecord{b20cf3e u0 com.ftester.e2e.android/.MainActivity t1167}
            """), true)
    }

    /// Android 11 は topResumedActivity= を出さず mResumedActivity: を出す(無いと読むと、点いている端末を毎シナリオ最大 20 秒待つ)。
    /// 消灯中も残る ResumedActivity: は数えない
    func testAndroid11UsesTheOlderResumedActivityLine() {
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: """
              mWakefulness=Awake
                mResumedActivity: ActivityRecord{2aad40e u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity t5}
            """), true)
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: """
              mWakefulness=Awake
              ResumedActivity: ActivityRecord{2aad40e u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity t5}
            """), false)
    }

    func testDozingIsAsleep() {
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: "  mWakefulness=Dozing\n"), false)
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: "  mWakefulness=Asleep\n"), false)
    }

    /// 点いていてもロック画面ならどのアクティビティも resume されない = 起こす(解除する)側
    func testAwakeOnTheLockScreenStillNeedsUnlocking() {
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: "  mWakefulness=Awake\n"), false)
    }

    /// ロック中(topResumedActivity の行が無い)でも確認コマンドが 0 で終わること。非ゼロだと
    /// `outputIfSucceeded` が捨て、ロック中ほど「不明 = 起こさない」に倒れる。端末の sh の代わりに
    /// ホストの sh で dumpsys を差し替えて、production の文字列そのものを走らせる
    func testCheckCommandSucceedsOnTheLockScreen() throws {
        let stub = "dumpsys() { if [ \"$1\" = power ]; then echo '  mWakefulness=Awake'; "
            + "else echo '  mFocusedApp=null'; fi; }; "
        let result = try Shell.run(["/bin/sh", "-c", stub + AndroidPhysicalDevice.screenCheckCommand], timeout: 10)
        let output = try XCTUnwrap(result.outputIfSucceeded)
        XCTAssertEqual(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: output), false)
    }

    // MARK: - 前面のアプリの切り替え中(点灯したまま resume 済みの行が一瞬無い)

    private static let noResumed = "  mWakefulness=Awake\n"
    private static let resumed = "  mWakefulness=Awake\n    topResumedActivity=ActivityRecord{1 u0 a/.B t1}\n"

    /// `outputs` を順に返す(尽きたら最後を繰り返す)。時計は読みの間の pause ごとに 0.5 秒進む
    private func confirm(_ outputs: [String?], seconds: TimeInterval = 1.5) -> (answer: Bool?, reads: Int) {
        var reads = 0
        var clock = Date(timeIntervalSince1970: 0)
        let answer = AndroidPhysicalDevice.confirmedAwakeAndUnlocked(
            confirmSeconds: seconds, now: { clock }, pause: { clock.addTimeInterval(0.5) },
            read: { defer { reads += 1 }; return outputs[min(reads, outputs.count - 1)] })
        return (answer, reads)
    }

    func testAnAppSwitchIsNotReadAsALockedScreen() {
        let switching = confirm([Self.noResumed, Self.noResumed, Self.resumed])
        XCTAssertEqual(switching.answer, true)
        XCTAssertEqual(switching.reads, 3)
    }

    /// 行が無いままなら従来どおりロック中(消灯・解除済み・読めないは1回で答える)
    func testALockedOrDarkScreenIsStillReported() {
        let locked = confirm([Self.noResumed])
        XCTAssertEqual(locked.answer, false)
        XCTAssertEqual(locked.reads, 4, "上限まで読み直す")
        XCTAssertEqual(confirm([Self.noResumed], seconds: 0).reads, 1, "解除を待ち切れた端末は読み直さない")
        let dark = confirm(["  mWakefulness=Dozing\n", Self.resumed])
        XCTAssertEqual(dark.answer, false)
        XCTAssertEqual(dark.reads, 1)
        XCTAssertEqual(confirm([Self.resumed]).reads, 1)
        XCTAssertNil(confirm([Self.noResumed, nil]).answer)
        XCTAssertEqual(AndroidPhysicalDevice.noResumedActivityConfirmSeconds, 1.5)
    }

    /// 取れなかったときは起こさない(確かめられないのに撃たない)
    func testUnreadableOutputIsUnknown() {
        XCTAssertNil(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: ""))
        XCTAssertNil(AndroidPhysicalDevice.awakeAndUnlocked(checkOutput: "error: device offline"))
    }

    /// 待ち切れた控えは、解除できていると読めた回だけ捨てる(読めない・ロック中は残す)
    func testAnObservedUnlockForgetsThatTheWaitWasGivenUp() {
        let serial = "wake-\(UUID().uuidString)"
        AndroidPhysicalDevice.noteUnlockGaveUp(serial: serial, at: Date())
        AndroidPhysicalDevice.noteScreenState(serial: serial, unlocked: nil)
        AndroidPhysicalDevice.noteScreenState(serial: serial, unlocked: false)
        XCTAssertNotNil(AndroidPhysicalDevice.unlockGaveUpAt(serial: serial))
        AndroidPhysicalDevice.noteScreenState(serial: serial, unlocked: true)
        XCTAssertNil(AndroidPhysicalDevice.unlockGaveUpAt(serial: serial))
    }

    /// `wakeIfAsleep` が確認の結果を必ず控えへ渡す(adb の実体を差し替えられないのでソース走査)
    func testWakeIfAsleepFeedsTheObservationBack() throws {
        let code = try source("Sources/FTAndroid/AndroidPhysicalDevice.swift")
        XCTAssertTrue(code.contains("noteScreenState(serial: serial, unlocked: unlocked)\n        guard unlocked == false"))
    }

    // MARK: - deep idle(Doze)の状態(dumpsys deviceidle get deep)

    func testKnownStatesAreReadBack() {
        for state in ["ACTIVE", "INACTIVE", "IDLE_PENDING", "SENSING", "LOCATING",
                      "IDLE", "IDLE_MAINTENANCE", "OVERRIDE"] {
            XCTAssertEqual(AndroidPhysicalDevice.deepIdleState(checkOutput: "\(state)\n"), state)
        }
    }

    /// 未知の出力(フォーマット変化・エラー文言)は既知の状態と誤読しない = 不明
    func testUnknownDeepIdleOutputIsUnknown() {
        XCTAssertNil(AndroidPhysicalDevice.deepIdleState(checkOutput: ""))
        XCTAssertNil(AndroidPhysicalDevice.deepIdleState(checkOutput: "error: device offline"))
    }

    /// 画面・入力に実際に影響する状態だけを「アイドル」と呼ぶ。判定に至る前の段階(SENSING 等)は
    /// 端末が通常どおり動いているので含めない
    func testOnlyIdleAndIdleMaintenanceCountAsDeepIdle() {
        XCTAssertTrue(AndroidPhysicalDevice.isDeepIdle("IDLE"))
        XCTAssertTrue(AndroidPhysicalDevice.isDeepIdle("IDLE_MAINTENANCE"))
        for state in ["ACTIVE", "INACTIVE", "IDLE_PENDING", "SENSING", "LOCATING", "OVERRIDE"] {
            XCTAssertFalse(AndroidPhysicalDevice.isDeepIdle(state), state)
        }
    }

    // MARK: - 配線(ソース走査)

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// シナリオの子プロセスが、Android の実機に限って、ドライバを作る前に確かめること
    func testEveryScenarioChecksThePhysicalScreenBeforeDriving() throws {
        let code = try source("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
        guard let branch = code.range(of: "case \"android\":"),
              let driver = code.range(of: "try AndroidDriver(serial: serial)",
                                      range: branch.upperBound..<code.endIndex) else {
            return XCTFail("Android の分岐が見つからない = 走査を見直す")
        }
        let between = String(code[branch.upperBound..<driver.lowerBound])
        XCTAssertFalse(between.contains("AndroidPhysicalness"),
                       "実機に絞っている(エミュレータのロック画面を起こさない。2026-10-01 実測)")
        XCTAssertTrue(between.contains("AndroidPhysicalDevice.wakeIfAsleep(serial: serial"),
                      "シナリオごとに画面を確かめていない")
    }

    /// 実行中に消えた1本は前の確認では救えないので、**落ちたときだけ**画面を見て名指しする
    /// (緑では撃たない = 失敗経路だけの費用)
    func testAFailedScenarioNamesAScreenThatWentOff() throws {
        let code = try source("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
        guard let gate = code.range(of: "if !passed, runPlatform == \"android\", let serial,\n"
                                         + "           AndroidPhysicalDevice.screenAwakeAndUnlocked") else {
            return XCTFail("失敗時の確認が無い(実機に絞らないこと)(実行中に消えた1本の失敗文が消灯に触れない)")
        }
        let tail = code[gate.upperBound...].prefix(400)
        XCTAssertTrue(tail.contains("(serial: serial) == false"), String(tail))
    }

    /// deep idle の判定も「落ちたときだけ」の同じ形で名指しする(緑では撃たない)
    func testAFailedScenarioNamesDeepIdle() throws {
        let code = try source("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
        guard let gate = code.range(of: "if !passed, runPlatform == \"android\", let serial,"
                                         + " AndroidPhysicalness.resolve(serial: serial) != false,"
                                         + "\n           let idleState = AndroidPhysicalDevice.deepIdleState(serial: serial),") else {
            return XCTFail("失敗時の deep idle 確認が無い")
        }
        let tail = code[gate.upperBound...].prefix(400)
        XCTAssertTrue(tail.contains("AndroidPhysicalDevice.isDeepIdle(idleState)"), String(tail))
    }

    /// 起こした「✔」の情報行は流さない(子の stderr は errorLogs の枠を1行ずつ取る)
    func testWakeDoesNotSpendAnErrorLogSlotOnSuccess() throws {
        let code = try source("Sources/FTAndroid/AndroidPhysicalDevice.swift")
        XCTAssertTrue(code.contains("if !line.hasPrefix(\"✔\") { log(line) }"), "成功行を流している")
    }

    /// **stayon は true も false も撃たない**(持ち主の「充電中はスリープしない」を消していた)
    func testNeverTouchesTheStayOnSetting() throws {
        let code = try source("Sources/FTAndroid/AndroidPhysicalDevice.swift")
        XCTAssertFalse(code.contains("\"stayon\""), "svc power stayon を撃っている")
    }

    /// 読めなかった確認を「ロック中」と言わない(居ない serial で PIN の文言が出ていた)
    func testUnlockFailureMessageDoesNotBlameALockWhenTheCheckWasUnreadable() {
        let unreadable = AndroidPhysicalDevice.unlockFailureMessage(serial: "S1", lastCheckReadable: false)
        XCTAssertFalse(unreadable.contains("PIN"), unreadable)
        XCTAssertTrue(unreadable.contains("could not confirm"), unreadable)
        let locked = AndroidPhysicalDevice.unlockFailureMessage(serial: "S1", lastCheckReadable: true)
        XCTAssertTrue(locked.contains("PIN/pattern lock"), locked)
    }

    func testUnreachableMessageCarriesTheAdbReason() {
        let text = AndroidPhysicalDevice.unreachableMessage(serial: "ZZZ", adbTail: "error: device 'ZZZ' not found\n")
        XCTAssertEqual(text, "⚠️ ZZZ: adb cannot reach this device (error: device 'ZZZ' not found) — it was not woken or unlocked")
    }
}
