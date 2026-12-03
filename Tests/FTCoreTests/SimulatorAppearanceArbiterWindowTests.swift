// SpringBoard の起動が統合ログの窓(24 時間)の外なら、起動の行を待たずに「確かめない」にする。
// 窓の内側で起動直後の SpringBoard は従来どおり立ち上がりを待つ。

import XCTest
@testable import FTCore

final class SimulatorAppearanceArbiterWindowTests: XCTestCase {
    func testParseElapsedSeconds() {
        XCTAssertEqual(SimulatorAppearanceArbiter.parseElapsedSeconds("   03:22\n"), 202)
        XCTAssertEqual(SimulatorAppearanceArbiter.parseElapsedSeconds("05:03:22"), 5 * 3600 + 3 * 60 + 22)
        XCTAssertEqual(SimulatorAppearanceArbiter.parseElapsedSeconds("41-05:03:22"), 41 * 86_400 + 5 * 3600 + 3 * 60 + 22)
        XCTAssertNil(SimulatorAppearanceArbiter.parseElapsedSeconds(""))
        XCTAssertNil(SimulatorAppearanceArbiter.parseElapsedSeconds("garbage"))
    }

    /// 窓の境目: ちょうど 24 時間は窓の外・1 秒手前は内
    func testWindowBoundaryUsesTheLookbackHours() {
        func outside(_ etime: String) -> Bool {
            SimulatorAppearanceArbiter.springBoardIsOutsideLogWindow(pid: 7) { _, _ in Shell.Result(status: 0, output: etime) }
        }
        XCTAssertTrue(outside("1-00:00:00"))
        XCTAssertFalse(outside("23:59:59"))
        XCTAssertFalse(SimulatorAppearanceArbiter.springBoardIsOutsideLogWindow(pid: 7) { _, _ in Shell.Result(status: 1, output: "1-00:00:00") },
                       "失敗した ps の出力から窓の外とは言わない")
    }

    private final class Fake {
        var etime: String
        var sleeps = 0
        init(etime: String) { self.etime = etime }
        func run(_ args: [String], _ timeout: Double) throws -> Shell.Result {
            if args.suffix(2) == ["launchctl", "list"] { return Shell.Result(status: 0, output: "PID\tStatus\tLabel\n100\t0\tcom.apple.SpringBoard\n") }
            if args.first == "ps" { return Shell.Result(status: 0, output: etime) }
            if args.contains("log") { return Shell.Result(status: 0, output: "Timestamp\n") }
            return Shell.Result(status: 0, output: "")
        }
    }

    private func verdict(_ fake: Fake) -> SimulatorAppearanceArbiter.Verdict {
        var t = Date(timeIntervalSince1970: 0)
        return SimulatorAppearanceArbiter.ensureResponsive(
            udid: "U", restartAllowed: true, log: { _ in }, run: fake.run,
            restart: { _ in XCTFail("起こし直した"); return (true, "") },
            now: { t }, sleep: { fake.sleeps += 1; t = t.addingTimeInterval($0) })
    }

    func testOutsideTheWindowDoesNotWaitForTheStartLine() {
        let fake = Fake(etime: "41-05:03:22")
        guard case .unchecked(let reason) = verdict(fake) else { return XCTFail("確かめずに判断した") }
        XCTAssertEqual(fake.sleeps, 0, "窓の外は待たない")
        XCTAssertTrue(reason.contains("24h ago"), reason)
    }

    func testInsideTheWindowStillWaitsUntilTheDeadline() {
        let fake = Fake(etime: "00:12")
        guard case .unchecked(let reason) = verdict(fake) else { return XCTFail("確かめずに判断した") }
        XCTAssertEqual(fake.sleeps, Int(SimulatorAppearanceArbiter.arbiterStartWaitSeconds / SimulatorAppearanceArbiter.reactionWaitSeconds))
        XCTAssertTrue(reason.contains("within 30s"), reason)
    }
}
