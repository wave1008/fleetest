import FTServices
import Foundation
import XCTest
@testable import fleetest

/// `services reset --force` が控えから決めること(純粋関数)。生きている run は止めない・生きている所有者は先に止める・
/// 読めない控えでもその pid が生きていれば消さない・生きている持ち主がいなければその排他の中で消す
final class ServicesResetDecisionTests: XCTestCase {
    private func lease(pid: Int32, kind: ServicesLease.Kind) -> ServicesLease {
        ServicesLease(pid: pid, pidStartedAt: "2026-10-14T00:00:00Z", kind: kind, runtime: "apple", endpoint: "apple",
                      prefix: "fleetest-ab", generation: "g", workspace: "/ws", project: "p", profile: "r", phase: .starting)
    }

    private func readable(_ lease: ServicesLease) -> ServicesLeaseEntry {
        ServicesLeaseEntry(url: URL(fileURLWithPath: "/state/services/\(lease.pid)~fleetest-ab.json"), pid: lease.pid,
                           prefix: "fleetest-ab", state: .readable(lease))
    }

    private func unreadable(pid: Int32) -> ServicesLeaseEntry {
        ServicesLeaseEntry(url: URL(fileURLWithPath: "/state/services/\(pid)~fleetest-ab.json"), pid: pid,
                           prefix: "fleetest-ab", state: .unreadable(reason: "the file cannot be decoded"))
    }

    func testLiveRunBlocksTheReset() {
        let decision = ServicesCommand.Reset.forceDecision(
            entries: [readable(lease(pid: 11, kind: .owner)), readable(lease(pid: 10, kind: .run))], isAlive: { _, _ in true })
        guard case .blockedByRun(let run) = decision else { return XCTFail("\(decision)") }
        XCTAssertEqual(run.pid, 10)
    }

    func testLiveOwnersAreStoppedFirst() {
        let decision = ServicesCommand.Reset.forceDecision(
            entries: [readable(lease(pid: 10, kind: .run)), readable(lease(pid: 11, kind: .owner)), readable(lease(pid: 12, kind: .owner))],
            isAlive: { pid, _ in pid != 10 })
        guard case .stop(let owners) = decision else { return XCTFail("\(decision)") }
        XCTAssertEqual(owners.map(\.pid), [11, 12])
    }

    func testOrphansOnlyMeansRemoveNow() {
        let orphans = ServicesCommand.Reset.forceDecision(
            entries: [readable(lease(pid: 10, kind: .run)), readable(lease(pid: 11, kind: .owner))], isAlive: { _, _ in false })
        guard case .removeNow = orphans else { return XCTFail("\(orphans)") }
        let none = ServicesCommand.Reset.forceDecision(entries: [], isAlive: { _, _ in true })
        guard case .removeNow = none else { return XCTFail("\(none)") }
    }

    /// 控えの接続先に繋がらないとき、控えを捨ててよいのは今のランタイムが別の接続先で答えた回だけ
    func testRecordsAreAbandonedOnlyWhenTheRuntimeMoved() {
        func docker(_ endpoint: String) -> LocatedRuntime {
            LocatedRuntime(kind: .docker, executable: "/bin/docker", endpoint: endpoint)
        }
        typealias Reset = ServicesCommand.Reset
        XCTAssertEqual(Reset.movedRuntime(recorded: docker("/old.sock"), current: docker("/new.sock"), runtimeIsSet: false), docker("/new.sock"))
        XCTAssertNil(Reset.movedRuntime(recorded: docker("/old.sock"), current: docker("/old.sock"), runtimeIsSet: true))
        XCTAssertNil(Reset.movedRuntime(recorded: docker("/old.sock"), current: nil, runtimeIsSet: true), "止まっているだけかもしれない")
        let apple = LocatedRuntime(kind: .apple, executable: "/bin/container", endpoint: "apple")
        XCTAssertNil(Reset.movedRuntime(recorded: docker("/old.sock"), current: apple, runtimeIsSet: false),
                     "自動選択は Docker が止まっているだけでも Apple を返す")
        XCTAssertEqual(Reset.movedRuntime(recorded: docker("/old.sock"), current: apple, runtimeIsSet: true), apple)
    }

    /// 繋がらない回は、force でなければ探しもせず控えを残す。移っていないと判断した回は理由と抜け道を言う
    func testUnreachableRuntimeKeepsTheRecordsAndSaysTheWayOut() {
        let recorded = LocatedRuntime(kind: .docker, executable: "/bin/docker", endpoint: "/old.sock")
        let apple = LocatedRuntime(kind: .apple, executable: "/bin/container", endpoint: "apple")
        var located = 0
        func decide(force: Bool, isSet: Bool, _ locate: @escaping () throws -> LocatedRuntime) -> (moved: LocatedRuntime?, message: String) {
            ServicesCommand.Reset.unreachableDecision(recorded: recorded, force: force, runtimeIsSet: isSet, configPath: "/c.json") {
                located += 1
                return try locate()
            }
        }
        let plain = decide(force: false, isSet: true) { apple }
        XCTAssertNil(plain.moved)
        XCTAssertEqual(located, 0)
        XCTAssertTrue(plain.message.contains("rerun with --force"), plain.message)
        let picked = decide(force: true, isSet: false) { apple }
        XCTAssertNil(picked.moved)
        XCTAssertTrue(picked.message.contains("apple answers, but the settings do not name it"), picked.message)
        XCTAssertTrue(picked.message.contains("/c.json"), picked.message)
        let failed = decide(force: true, isSet: false) { throw ServicesError(phase: .check, detail: "both are usable") }
        XCTAssertNil(failed.moved)
        XCTAssertTrue(failed.message.contains("(both are usable)"), failed.message)
        XCTAssertEqual(decide(force: true, isSet: true) { apple }.moved, apple)
    }

    /// 控えは接続先ごとの組で掃除する(先頭の接続先だけを見て残りの控えを捨てない)
    func testLeasesAreSweptPerRuntime() {
        var docker = lease(pid: 2, kind: .run)
        docker.runtime = "docker"
        docker.endpoint = "/d.sock"
        let groups = ServicesCommand.Reset.runtimeGroups(
            [readable(lease(pid: 1, kind: .run)), readable(docker), unreadable(pid: 9), readable(lease(pid: 3, kind: .owner))])
        XCTAssertEqual(groups.map { $0.map(\.pid) }, [[1, 3], [2]])
        XCTAssertEqual(ServicesCommand.Reset.runtimeGroups([unreadable(pid: 9)]).map(\.count), [0],
                       "読める控えが無くても今の設定のランタイムは掃除する")
    }

    /// force が後始末まで届くこと・掃除できた組の控えだけを消すこと
    func testResetWiring() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ServicesCommand.swift"), encoding: .utf8)
        for needed in ["if listing.unreachable, !group.isEmpty {", "sweepRuntime(of: group, target: target, force: force)",
                       "removeEverything(target: target, force: true, stoppedOwners: stoppedOwners)",
                       "cli = RuntimeCLI(runtime: moved)\n                    listing = ServicesCommand.list(",
                       "if result.failed.isEmpty { clear(group) }"] {
            XCTAssertTrue(source.contains(needed), needed)
        }
    }

    /// 接続の確認に使ったコンテナは、消せたと確かめた回だけ控えから外す
    func testUDPCheckEchoStaysInTheLeaseUntilRemoved() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ServicesSession.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "lease.udpCheck = nil").count - 1, 1)
        let guarded = #"if ServicesTeardown\.removedOrAbsent\([^{]*\{\s*lease\.udpCheck = nil"#
        XCTAssertNotNil(source.range(of: guarded, options: .regularExpression))
    }

    /// 読めない控え(不正な JSON 等)は種別も所有も確かめられない。ファイル名の pid が生きていれば消さない・死んでいれば孤児として消す
    func testUnreadableLeaseOfALiveProcessBlocksTheReset() {
        let blocked = ServicesCommand.Reset.forceDecision(entries: [unreadable(pid: 20)], isAlive: { pid, _ in pid == 20 })
        guard case .blockedByUnreadable(let entry) = blocked else { return XCTFail("\(blocked)") }
        XCTAssertEqual(entry.pid, 20)
        let dead = ServicesCommand.Reset.forceDecision(entries: [unreadable(pid: 20), readable(lease(pid: 11, kind: .owner))],
                                                       isAlive: { _, _ in false })
        guard case .removeNow = dead else { return XCTFail("\(dead)") }
    }
}
