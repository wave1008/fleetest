// crashAnnotated が .ips 無しのとき、殺された可能性だけを言わず生死を確かめる根拠になる純粋関数。
// 実測 2026-09-17: SIGSTOP でアプリを止めても .ips は出ず、プロセスは生きたまま無応答だった。

import XCTest
@testable import FTBridgeClient

final class SimulatorAppProcessTests: XCTestCase {

    func testRunningAppIsDetected() {
        let output = "12345\t0\tUIKitApplication:com.example.app[0x1234][rb-legacy]\n"
        XCTAssertTrue(SimulatorAppProcess.processIsRunning(inLaunchctlListOutput: output, bundleID: "com.example.app"))
    }

    /// PID 列が "-" は未起動を表す(生きているとは言わない)
    func testNotRunningAppShowsDashPID() {
        let output = "-\t0\tUIKitApplication:com.example.app[0x1234][rb-legacy]\n"
        XCTAssertFalse(SimulatorAppProcess.processIsRunning(inLaunchctlListOutput: output, bundleID: "com.example.app"))
    }

    func testBundleIDNotPresentAtAll() {
        let output = "12345\t0\tUIKitApplication:com.other.app[0x1234][rb-legacy]\n"
        XCTAssertFalse(SimulatorAppProcess.processIsRunning(inLaunchctlListOutput: output, bundleID: "com.example.app"))
    }

    /// ラベルの前方一致で別 bundle ID を拾わない("com.example.app2" は "com.example.app" とは別物)
    func testDoesNotPrefixMatchOtherBundleIDs() {
        let output = "12345\t0\tUIKitApplication:com.example.app2[0x1234][rb-legacy]\n"
        XCTAssertFalse(SimulatorAppProcess.processIsRunning(inLaunchctlListOutput: output, bundleID: "com.example.app"))
    }

    func testEmptyOutput() {
        XCTAssertFalse(SimulatorAppProcess.processIsRunning(inLaunchctlListOutput: "", bundleID: "com.example.app"))
    }

    /// 記録済みでも新しく見つけても同じ形(読み手が経路で読み分けなくてよい)
    func testCrashReportLineFormat() {
        XCTAssertEqual(SimulatorAppProcess.crashReportLine(path: "/x/A.ips", reason: "EXC_CRASH SIGABRT"),
                       "crash report: /x/A.ips (EXC_CRASH SIGABRT)")
        XCTAssertEqual(SimulatorAppProcess.crashReportLine(path: "/x/A.ips", reason: nil), "crash report: /x/A.ips")
    }

    /// .ips の無い死の記録は「待った時間内に見つからなかった」事実だけで、後から書かれうることを言う
    func testProcessGoneSummaryStatesTheWaitedWindow() {
        XCTAssertTrue(SimulatorAppProcess.processGoneSummary.contains(
            "no crash report was found within 4s (a report can be written later)"), SimulatorAppProcess.processGoneSummary)
    }

    /// SpringBoard の行(実測の形: 止まっていると PID 列が "-"・状態 -5)。行が無ければ判定しない
    func testSpringBoardStoppedIsReadFromItsLaunchctlLine() {
        let stopped = "84819\t0\tcom.apple.backboardd\n-\t-5\tcom.apple.SpringBoard\n"
        XCTAssertEqual(SimulatorAppProcess.springBoardStopped(inLaunchctlListOutput: stopped), true)
        let running = "84819\t-5\tcom.apple.SpringBoard\n"
        XCTAssertEqual(SimulatorAppProcess.springBoardStopped(inLaunchctlListOutput: running), false)
        XCTAssertNil(SimulatorAppProcess.springBoardStopped(inLaunchctlListOutput: "1\t0\tcom.apple.SpringBoardFoundation\n"))
    }
}
