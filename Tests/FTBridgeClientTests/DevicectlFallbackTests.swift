// devicectl を先に撃つ照会(インストール確認・撮影)が、失敗したら simctl へ倒れ、時間切れなら倒れない(期限を2倍・3倍に延ばさない)。
// PATH の先頭に偽の xcrun を置いて本物の経路(Shell.run = /usr/bin/env xcrun)を通す。CoreSimulator 直叩きは FT_SIMULATOR_CONTROL=simctl で止める

import XCTest
@testable import FTBridgeClient
@testable import FTCore

final class DevicectlFallbackTests: XCTestCase {
    private var dir: URL!
    private var savedPath: String?
    private var savedControl: String?

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleetest-devicectl-fallback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let xcrun = dir.appendingPathComponent("xcrun")
        // 振る舞いは dir の mode-<動詞> ファイル(fail / sleep / ok / unreadable)で決める。呼ばれた引数は calls へ1行ずつ
        try """
        #!/bin/sh
        d="\(dir.path)"
        echo "$*" >> "$d/calls"
        case "$1 $2 $3 $4" in
          "devicectl device info apps") m=$(cat "$d/mode-apps") ;;
          "devicectl device capture screenshot") m=$(cat "$d/mode-capture") ;;
          "devicectl device info displays") m=$(cat "$d/mode-displays" 2>/dev/null || echo fail) ;;
          "simctl get_app_container"*) m=$(cat "$d/mode-simctl" 2>/dev/null || echo ok) ;;
          "simctl spawn "*) [ -f "$d/launchctl" ] && cat "$d/launchctl"; m=ok ;;
          *) m=ok ;;
        esac
        case "$m" in
          sleep) exec sleep 30 ;;
          fail) echo "ERROR: x (com.apple.dt.CoreDeviceError error 1001 (0x3E9))" >&2; exit 1 ;;
          unknown) echo "ERROR: The specified device was not found. (com.apple.dt.CoreDeviceError error 1000 (0x3E8))" >&2; exit 1 ;;
          absent) echo "No such file or directory" >&2; exit 2 ;;
          unreadable) echo "not json"; exit 0 ;;
          *) exit 0 ;;
        esac
        """.write(to: xcrun, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: xcrun.path)
        savedPath = ProcessInfo.processInfo.environment["PATH"]
        savedControl = ProcessInfo.processInfo.environment[ProcessEnvironmentKey.simulatorControl]
        setenv("PATH", dir.path + ":" + (savedPath ?? "/usr/bin:/bin"), 1)
        setenv(ProcessEnvironmentKey.simulatorControl, "simctl", 1)
    }

    override func tearDownWithError() throws {
        if let savedPath { setenv("PATH", savedPath, 1) } else { unsetenv("PATH") }
        if let savedControl { setenv(ProcessEnvironmentKey.simulatorControl, savedControl, 1) }
        else { unsetenv(ProcessEnvironmentKey.simulatorControl) }
        try? FileManager.default.removeItem(at: dir)
    }

    private func mode(_ verb: String, _ value: String) throws {
        try value.write(to: dir.appendingPathComponent("mode-\(verb)"), atomically: true, encoding: .utf8)
    }

    private func calls() -> [String] {
        ((try? String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }

    /// 「デバイスを知らない」以外の失敗でも simctl で確かめ直す(読むだけなので撃ち直してよい)
    func testInstallCheckFallsBackToSimctlOnAnyDevicectlFailure() throws {
        try mode("apps", "fail")
        XCTAssertEqual(InstalledAppCheck.simulatorInstallVerdict(udid: "U1", bundleID: "b", timeout: 5), .installed)
        XCTAssertTrue(calls().contains { $0.hasPrefix("simctl get_app_container U1 b") }, "\(calls())")
    }

    /// devicectl の失敗の後に simctl も失敗したら「入っていない」と決めない(落ちかけの Simulator で両方が失敗する形)
    func testInstallCheckStaysUnknownWhenBothFail() throws {
        try mode("apps", "fail")
        try mode("simctl", "absent")
        guard case .unknown = InstalledAppCheck.simulatorInstallVerdict(udid: "U1", bundleID: "b", timeout: 5) else {
            return XCTFail("両方の失敗は .unknown")
        }
    }

    /// devicectl が「デバイスを知らない」なら simctl の非ゼロは従来どおり「入っていない」
    func testInstallCheckTrustsSimctlAfterAnUnknownDevice() throws {
        try mode("apps", "unknown")
        try mode("simctl", "absent")
        XCTAssertEqual(InstalledAppCheck.simulatorInstallVerdict(udid: "U1", bundleID: "b", timeout: 5), .notInstalled)
    }

    /// exit 0 でも一覧が読めなければ simctl で確かめ直す
    func testInstallCheckFallsBackToSimctlWhenTheListIsUnreadable() throws {
        try mode("apps", "unreadable")
        XCTAssertEqual(InstalledAppCheck.simulatorInstallVerdict(udid: "U1", bundleID: "b", timeout: 5), .installed)
        XCTAssertTrue(calls().contains { $0.hasPrefix("simctl get_app_container") }, "\(calls())")
    }

    /// devicectl の時間切れは simctl へ倒さない(倒すと呼び手の待ちが上限の2倍)
    func testInstallCheckDoesNotFallBackAfterATimeout() throws {
        try mode("apps", "sleep")
        guard case .unknown(let reason) = InstalledAppCheck.simulatorInstallVerdict(udid: "U1", bundleID: "b", timeout: 1) else {
            return XCTFail("時間切れは .unknown")
        }
        XCTAssertTrue(reason.contains("did not answer"), reason)
        XCTAssertFalse(calls().contains { $0.hasPrefix("simctl") }, "\(calls())")
    }

    /// 撮影の devicectl が時間切れなら simctl へ倒さず、待ちは期限1つ分で終わる
    func testScreenshotDoesNotFallBackAfterADevicectlTimeout() throws {
        try mode("capture", "sleep")
        let start = Date()
        XCTAssertNil(SimulatorActiveDisplay.screenshot(udid: "U1", path: dir.appendingPathComponent("s.png").path, timeout: 1))
        // 期限 1 秒 + Shell の kill の猶予(2 秒)+ 出力の回収(1 秒)まで。倒れると simctl の分がさらに足される
        XCTAssertLessThan(Date().timeIntervalSince(start), 1 + Shell.killGraceSeconds + Shell.outputDrainGraceSeconds + 1)
        XCTAssertFalse(calls().contains { $0.hasPrefix("simctl") || $0.hasPrefix("devicectl device info displays") }, "\(calls())")
    }

    /// 表示中の画面の問い合わせが残りの期限を使い切ったら simctl を撃たない(段ごとの上限なら3段の和まで待つ)
    func testScreenshotStopsWhenTheDisplayQueryUsesUpTheDeadline() throws {
        try mode("capture", "fail")
        try mode("displays", "sleep")
        XCTAssertNil(SimulatorActiveDisplay.screenshot(udid: "U1", path: dir.appendingPathComponent("s.png").path, timeout: 1))
        XCTAssertTrue(calls().contains { $0.hasPrefix("devicectl device info displays") }, "\(calls())")
        XCTAssertFalse(calls().contains { $0.hasPrefix("simctl") }, "\(calls())")
    }

    /// 撮影の devicectl が失敗(時間切れ以外)なら、表示中の画面を引いてから simctl io で撮る
    func testScreenshotFallsBackToSimctlOnFailure() throws {
        try mode("capture", "fail")
        let result = SimulatorActiveDisplay.screenshot(udid: "U1", path: dir.appendingPathComponent("s.png").path, timeout: 5)
        XCTAssertEqual(result?.status, 0)
        XCTAssertTrue(calls().contains { $0.hasPrefix("simctl io U1 screenshot") }, "\(calls())")
    }

    func testRemainingIsNilOnceTheDeadlinePasses() {
        let now = Date()
        XCTAssertEqual(SimulatorActiveDisplay.remaining(until: now.addingTimeInterval(2), now: now), 2)
        XCTAssertNil(SimulatorActiveDisplay.remaining(until: now, now: now))
        XCTAssertNil(SimulatorActiveDisplay.remaining(until: now.addingTimeInterval(-1), now: now))
    }

    /// 10004 の後: launchctl にアプリが居なければ起こし直す・居れば起こし直さない(本物の `simctl spawn … launchctl list` の経路を通す)
    func testUnconfirmedLaunchFollowUpReadsTheAppProcess() throws {
        let bundle = "com.ftester.fallback-\(UUID().uuidString)"
        try "123\t0\tcom.apple.SpringBoard\n".write(to: dir.appendingPathComponent("launchctl"), atomically: true, encoding: .utf8)
        XCTAssertEqual(InAppLauncher.followUpAfterUnconfirmedLaunch(udid: "U1", bundleID: bundle), .relaunch)
        try "123\t0\tUIKitApplication:\(bundle)[a1b2][rb-legacy]\n"
            .write(to: dir.appendingPathComponent("launchctl"), atomically: true, encoding: .utf8)
        guard case .fail(let why) = InAppLauncher.followUpAfterUnconfirmedLaunch(udid: "U1", bundleID: bundle) else {
            return XCTFail("居るアプリは起こし直さない")
        }
        XCTAssertTrue(why.contains("running"), why)
    }
}
