// SpringBoard が落ち続けているかの判定(`SimulatorSpringBoard.crashLoopVerdict`)。読みの形は 11/19 に開いた iPhone Duo で採った実物
import XCTest
@testable import FTCore

final class SimulatorSpringBoardCrashLoopTests: XCTestCase {

    private typealias R = SimulatorSpringBoard.Reading

    func testParsesTheSpringBoardLineOfLaunchctlList() {
        let output = "PID\tStatus\tLabel\n123\t0\tcom.apple.backboardd\n61929\t0\tcom.apple.SpringBoard\n-\t0\tcom.apple.SpringBoardSettings\n"
        XCTAssertEqual(SimulatorSpringBoard.parse(launchctlList: output), R(pid: 61929, lastExit: 0))
        XCTAssertEqual(SimulatorSpringBoard.parse(launchctlList: "-\t-5\tcom.apple.SpringBoard\n"), R(pid: nil, lastExit: -5))
        XCTAssertNil(SimulatorSpringBoard.parse(launchctlList: "-\t0\tcom.apple.SpringBoardSettings\n"))
    }

    /// 実測の形: 約 17 秒おきに pid が変わり、前回の終了状態は毎回 -5
    func testRestartingEveryFewSecondsWithAbnormalExitIsCrashing() {
        let readings: [R?] = [R(pid: 67839, lastExit: -5), R(pid: 67839, lastExit: -5), R(pid: 68581, lastExit: -5),
                              nil, R(pid: 69359, lastExit: -5)]
        XCTAssertEqual(SimulatorSpringBoard.crashLoopVerdict(readings), .crashing(restarts: 2, lastExit: -5))
        XCTAssertTrue(SimulatorSpringBoard.crashLoopVerdict(readings).isUnusable)
    }

    /// 1回落ちて起き直しただけ(意図した起こし直しも同じ形)は止めない
    func testASingleRestartIsHealthy() {
        let readings: [R?] = [R(pid: 1, lastExit: -9), R(pid: 2, lastExit: -9), R(pid: 2, lastExit: -9)]
        XCTAssertEqual(SimulatorSpringBoard.crashLoopVerdict(readings), .healthy)
    }

    func testStoppedAfterAnAbnormalExitIsUnusable() {
        XCTAssertEqual(SimulatorSpringBoard.crashLoopVerdict([R(pid: nil, lastExit: -5), R(pid: nil, lastExit: -5)]),
                       .stopped(lastExit: -5))
    }

    func testNormalExitStatusIsHealthyEvenIfThePidChanged() {
        XCTAssertEqual(SimulatorSpringBoard.crashLoopVerdict([R(pid: 1, lastExit: 0), R(pid: 2, lastExit: 0), R(pid: 3, lastExit: 0)]),
                       .healthy)
    }

    /// 読めなかったときは止めない(材料なし)
    func testNothingReadIsUnreadableAndNotUnusable() {
        XCTAssertEqual(SimulatorSpringBoard.crashLoopVerdict([nil, nil]), .unreadable)
        XCTAssertFalse(SimulatorSpringBoard.CrashLoopVerdict.unreadable.isUnusable)
    }

    /// 落ちたことの無い台は窓を払わない(1回読んで返る)
    func testAHealthyFirstReadingReturnsWithoutSampling() async {
        let calls = LockedValue(0)
        let watched = LockedValue(false)
        let verdict = await SimulatorSpringBoard.probeCrashLoop(udid: "X", reader: { _ in
            calls.withLock { $0 += 1 }
            return R(pid: 10, lastExit: 0)
        }, onWatch: { _ in watched.withLock { $0 = true } })
        XCTAssertEqual(verdict, .healthy)
        XCTAssertEqual(calls.withLock { $0 }, 1)
        XCTAssertFalse(watched.withLock { $0 })
    }

    /// 動いている SpringBoard の前回の終了が SIGTERM(止めるよう求められた終了)なら窓を払わない(実測: pid 10572・status -15)
    func testRunningAfterARequestedTerminationReturnsWithoutSampling() async {
        let calls = LockedValue(0)
        let watched = LockedValue(false)
        let verdict = await SimulatorSpringBoard.probeCrashLoop(udid: "X", reader: { _ in
            calls.withLock { $0 += 1 }
            return R(pid: 10572, lastExit: -15)
        }, onWatch: { _ in watched.withLock { $0 = true } })
        XCTAssertEqual(verdict, .healthy)
        XCTAssertEqual(calls.withLock { $0 }, 1)
        XCTAssertFalse(watched.withLock { $0 })
        XCTAssertEqual(SimulatorSpringBoard.requestedTerminationStatus, -15)
    }

    /// SIGTERM の後に動いていない台は従来どおり見張る(止まったまま = 使えない、を見落とさない)
    func testStoppedAfterARequestedTerminationIsStillWatched() async {
        let task = Task { await SimulatorSpringBoard.probeCrashLoop(udid: "X", reader: { _ in R(pid: nil, lastExit: -15) },
                                                                    onWatch: { _ in }) }
        task.cancel()
        let verdict = await task.value
        XCTAssertEqual(verdict, .unreadable)
    }

    /// 窓の途中で取り消されたら判定しない(落ち続けの最中の1回の「pid 無し」を止まったままと読まない)
    func testCancelledWatchIsUnreadable() async {
        let task = Task { await SimulatorSpringBoard.probeCrashLoop(udid: "X", reader: { _ in R(pid: nil, lastExit: -5) }) }
        task.cancel()
        let verdict = await task.value
        XCTAssertEqual(verdict, .unreadable)
    }

    /// 前の個体の終了が -9 でも、今の個体が窓より長く動いていれば窓を払わない(実測: pid 22639・-9 が 8 分不変)
    func testLongLivedInstanceAfterSigkillReturnsWithoutSampling() async {
        let watched = LockedValue(false)
        let verdict = await SimulatorSpringBoard.probeCrashLoop(
            udid: "X", reader: { _ in R(pid: 22639, lastExit: -9) }, ageReader: { _ in 480 },
            onWatch: { _ in watched.withLock { $0 = true } })
        XCTAssertEqual(verdict, .healthy)
        XCTAssertFalse(watched.withLock { $0 })
    }

    /// 若い個体(落ち続けの個体は 12〜20 秒で入れ替わる)と、経過秒を読めない場合は従来どおり見張る
    func testYoungOrUnreadableAgeIsStillWatched() async {
        for age in [Optional(10.0), nil, Optional(SimulatorSpringBoard.crashLoopWindowSeconds)] {
            let watched = LockedValue(false)
            let task = Task { await SimulatorSpringBoard.probeCrashLoop(
                udid: "X", reader: { _ in R(pid: 5, lastExit: -9) }, ageReader: { _ in age },
                onWatch: { _ in watched.withLock { $0 = true } }) }
            while !watched.withLock({ $0 }) { await Task.yield() }
            task.cancel()
            _ = await task.value
            XCTAssertTrue(watched.withLock { $0 })
        }
    }

    func testParseElapsed() {
        XCTAssertEqual(SimulatorSpringBoard.parseElapsed("  00:45\n"), 45)
        XCTAssertEqual(SimulatorSpringBoard.parseElapsed("08:05"), 485)
        XCTAssertEqual(SimulatorSpringBoard.parseElapsed("01:02:03"), 3723)
        XCTAssertEqual(SimulatorSpringBoard.parseElapsed("2-01:00:00"), 2 * 86400 + 3600)
        XCTAssertNil(SimulatorSpringBoard.parseElapsed(""))
        XCTAssertNil(SimulatorSpringBoard.parseElapsed("abc"))
    }

    func testWindowConstantsArePinned() {
        XCTAssertEqual(SimulatorSpringBoard.crashLoopWindowSeconds, 45)
        XCTAssertEqual(SimulatorSpringBoard.crashLoopIntervalSeconds, 3)
        XCTAssertEqual(SimulatorSpringBoard.crashLoopMinRestarts, 2)
    }
}
