import Foundation
import XCTest
import FTCore
@testable import fleetest

/// 終了スクリプトの孤児回収(`RunHookRunner.reapOrphans`)は、同じ置き場にあるサービスの控え(`<pid>~<prefix>.json`)を
/// 「読めない記録」として消してはいけない(消すと、生きている run のサービスが回収不能になる。回収は `ServicesReaper` の役目)
final class RunHookRunnerServicesLeaseTests: XCTestCase {
    func testReapOrphansLeavesServicesLeasesAlone() throws {
        let stateDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-hooks-reap-\(UUID().uuidString)")
        let hooks = stateDir.appendingPathComponent("hooks")
        try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stateDir) }

        // サービスの控え(中身は RunHookLeaseInfo として decode できない形)と、旧形式の壊れた控え
        let services = hooks.appendingPathComponent("4242~fleetest-0123456789ab.json")
        let broken = hooks.appendingPathComponent("4243.json")
        try Data("{\"schemaVersion\":1,\"pid\":4242}".utf8).write(to: services)
        try Data("not json".utf8).write(to: broken)

        _ = RunHookRunner.reapOrphans(stateDir: stateDir) { _ in }

        XCTAssertTrue(FileManager.default.fileExists(atPath: services.path),
                      "a services lease must survive the teardown-script reaper")
        XCTAssertFalse(FileManager.default.fileExists(atPath: broken.path),
                       "an unreadable old-style lease is still removed")
    }

    /// 代行中の孤児を別の回収が重ねて起こさない(ssh の時限の後、向こうの代行と run の開始時の回収が並ぶ)。空いたら回収する
    func testAnOrphanAlreadyBeingReapedIsNotStartedAgain() throws {
        let stateDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-hooks-claim-\(UUID().uuidString)")
        let hooks = RunHookLease.directory(stateDir: stateDir)
        try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stateDir) }
        let dead: Int32 = 99_999_999  // macOS の pid の上限を超える = 生きていない
        let lease = RunHookLease.leaseURL(stateDir: stateDir, pid: dead)
        let info = RunHookLeaseInfo.now(pid: dead, project: "P", profile: "prof",
                                        teardown: stateDir.appendingPathComponent("missing.sh"), workspace: stateDir)
        try XCTUnwrap(RunHookLease.encode(info)).write(to: lease, atomically: true, encoding: .utf8)

        let claim = try XCTUnwrap(RunHookReapClaim(lease: lease))
        var lines: [String] = []
        XCTAssertEqual(RunHookRunner.reapOrphans(stateDir: stateDir) { lines.append($0) }, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: lease.path), "代行中の控えは残す")
        XCTAssertTrue(lines.contains { $0.contains("already being run") }, "\(lines)")

        claim.release()
        XCTAssertEqual(RunHookRunner.reapOrphans(stateDir: stateDir) { lines.append($0) }, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: hooks.path), [], "ロックのファイルも残さない")
    }
}
