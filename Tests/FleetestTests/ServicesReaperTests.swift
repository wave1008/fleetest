import FTServices
import FTTestSupport
import Foundation
import XCTest
@testable import fleetest

/// 控えの読み取りと孤児の選別。削除の実行は差し替え口(クロージャ)で受けて記録する = 実行基盤には触れない。
final class ServicesReaperTests: XCTestCase {

    private var root: URL!
    private var stateDir: URL!
    private var home: String!
    private let prefix = "fleetest-0123456789ab"
    private let deadPid: Int32 = 4_000_000
    private let livePid: Int32 = 4_000_001

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("services-reaper-\(UUID().uuidString)")
        stateDir = root.appendingPathComponent(".fleetest")
        home = root.appendingPathComponent("home").path
        try FileManager.default.createDirectory(at: ServicesLeaseFile.directory(stateDir: stateDir), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func lease(pid: Int32, schema: Int = 2, kind: ServicesLease.Kind = .run) -> ServicesLease {
        ServicesLease(
            schemaVersion: schema, pid: pid, pidStartedAt: "2026-10-14T00:00:00Z", kind: kind, runtime: "docker",
            endpoint: "/sock", prefix: prefix, generation: "g", workspace: "/ws", project: "p", profile: "r",
            containers: ["\(prefix)-db": "c1"], networks: [prefix: "n1"], phase: .running)
    }

    @discardableResult
    private func place(_ lease: ServicesLease, named name: String? = nil) throws -> URL {
        let url = ServicesLeaseFile.directory(stateDir: stateDir)
            .appendingPathComponent(name ?? ServicesLeaseFile.fileName(pid: lease.pid, prefix: lease.prefix))
        try ServicesLeaseStore.write(lease, to: url, home: home)
        return url
    }

    private func makePrivate(pid: Int32) throws -> String {
        let dir = ServicesSecretsLayoutProbe.privateDirectory(home: home, pid: pid)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try "x".write(toFile: dir + "/db.env", atomically: true, encoding: .utf8)
        return dir
    }

    private func isAlive(_ pid: Int32, _ startedAt: String) -> Bool { pid == livePid }

    func testDeadOwnersLeaseIsRemovedByItsRecordedIDsAndPrivateDirectoryGoes() throws {
        let url = try place(lease(pid: deadPid))
        let privateDir = try makePrivate(pid: deadPid)
        let removed = LockedBox<[ServicesLease]>([])
        let result = ServicesReaper.reap(stateDir: stateDir, home: home, isAlive: isAlive,
                                         remover: { lease in removed.mutate { $0.append(lease) }; return nil },
                                         log: { _ in })
        XCTAssertEqual(result.reaped, 1)
        XCTAssertTrue(result.unreadable.isEmpty)
        XCTAssertEqual(removed.value.count, 1)
        XCTAssertEqual(removed.value.first?.containers, ["\(prefix)-db": "c1"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: privateDir))
    }

    /// 持ち主なしがあるときの排他の待ち = 既定 + 片付けの上限(宣言の猶予が無ければ既定の猶予 + 余裕)。生きている持ち主の控えは足さない
    func testLockWaitGrowsByTheTeardownBudgetOfAnOrphanOnly() throws {
        XCTAssertEqual(ServicesLock.acquireTimeoutSeconds(stateDir: stateDir, prefix: prefix, isAlive: isAlive), 30)
        try place(lease(pid: livePid))
        XCTAssertEqual(ServicesLock.acquireTimeoutSeconds(stateDir: stateDir, prefix: prefix, isAlive: isAlive), 30)
        var long = lease(pid: deadPid)
        long.stopGraceSeconds = ["\(prefix)-db": 50]
        try place(long)
        XCTAssertEqual(ServicesLock.acquireTimeoutSeconds(stateDir: stateDir, prefix: prefix, isAlive: isAlive), 30 + 50 + 30)
        XCTAssertEqual(ServicesLock.acquireTimeoutSeconds(stateDir: stateDir, prefix: "fleetest-other", isAlive: isAlive), 30,
                       "other prefixes are not counted")
    }

    /// 監視の本番の1回: 消せなかった持ち主なしにだけ、控えのあるクローンと最初の警告を付ける。試し済みの控えは撃たない
    func testMonitorReapRecordsRootAndReasonOnlyForWhatItCouldNotRemove() throws {
        let deadURL = try place(lease(pid: deadPid))
        try place(lease(pid: livePid))
        let removed = LockedBox<[Int32]>([])
        let outcome = MonitorServicesOrphanReaper.reapOrphans(
            home: home, attempted: [], isAlive: isAlive,
            remover: { lease in removed.mutate { $0.append(lease.pid) }; return lease }, log: { _ in })
        XCTAssertEqual(removed.value, [deadPid])
        let entry = try XCTUnwrap(ServicesLeaseStore.entry(at: deadURL))
        let key = MonitorServicesOrphanReaper.key(entry: entry, lease: try XCTUnwrap(entry.lease))
        XCTAssertEqual(outcome.tried, [key])
        XCTAssertEqual(outcome.failures[key]?.root, root.standardizedFileURL.path, "the clone that holds .fleetest")
        XCTAssertEqual(outcome.failures[key]?.reason,
                       "some resources of pid \(deadPid) could not be removed; the lease is kept for the next attempt")
        let again = MonitorServicesOrphanReaper.reapOrphans(
            home: home, attempted: outcome.tried, isAlive: isAlive,
            remover: { lease in removed.mutate { $0.append(lease.pid) }; return nil }, log: { _ in })
        XCTAssertEqual(again, .init(), "an attempted lease is not tried again")
        XCTAssertEqual(removed.value, [deadPid])
        let removedNow = MonitorServicesOrphanReaper.reapOrphans(
            home: home, attempted: [], isAlive: isAlive, remover: { _ in nil }, log: { _ in })
        XCTAssertEqual(removedNow.tried, [key])
        XCTAssertTrue(removedNow.failures.isEmpty, "a lease that was removed is not a failure")
    }

    /// 一時停止されたら残りの控えへ進まず、試していない扱い(tried に入れない)にする
    func testMonitorReapStopsBeforeTheNextLeaseWhenPaused() throws {
        try place(lease(pid: deadPid))
        let removed = LockedBox<Int>(0)
        let outcome = MonitorServicesOrphanReaper.reapOrphans(
            home: home, attempted: [], isPaused: { true }, isAlive: isAlive,
            remover: { _ in removed.mutate { $0 += 1 }; return nil }, log: { _ in })
        XCTAssertEqual(outcome, .init())
        XCTAssertEqual(removed.value, 0)
    }

    /// 監視の形(機械共通の索引から引いた控え)も、控えの置き場の `ServicesLock` を取ってから読み直して消す
    func testEntriesFromTheIndexAreReapedUnderTheirOwnWorkspaceLock() throws {
        let url = try place(lease(pid: deadPid))
        try place(lease(pid: livePid))
        let entries = ServicesLeaseIndex.leaseURLs(home: home).compactMap { ServicesLeaseStore.entry(at: $0) }
        XCTAssertEqual(entries.count, 2)
        var lockHeldInside = false
        let removed = LockedBox<[Int32]>([])
        let result = ServicesReaper.reap(entries: entries, home: home, isAlive: isAlive,
                                         remover: { lease in removed.mutate { $0.append(lease.pid) }; return nil },
                                         afterLock: { _ in
                                             lockHeldInside = ServicesLock.currentHolder(prefix: prefix, stateDir: stateDir) != nil
                                         }, log: { _ in })
        XCTAssertTrue(lockHeldInside, "the lock is taken in the lease's own .fleetest")
        XCTAssertEqual(removed.value, [deadPid], "only the dead owner's lease is reaped")
        XCTAssertEqual(result.reaped, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// 排他の中で控えを読み直す: 一覧を取った後・排他を取った後に他者が消した控えには reapOne を呼ばない(書き戻さない)
    func testLeaseRemovedBeforeTheLockedRereadIsNotReaped() throws {
        let url = try place(lease(pid: deadPid))
        let removed = LockedBox<Int>(0)
        var lockHeldInside = false
        let result = ServicesReaper.reap(stateDir: stateDir, home: home, isAlive: isAlive,
                                         remover: { _ in removed.mutate { $0 += 1 }; return nil },
                                         afterLock: { leaseURL in
                                             lockHeldInside = ServicesLock.currentHolder(prefix: prefix, stateDir: stateDir) != nil
                                             ServicesLeaseStore.remove(at: leaseURL, home: home)
                                         }, log: { _ in })
        XCTAssertTrue(lockHeldInside, "the re-read happens inside the prefix lock")
        XCTAssertEqual(removed.value, 0, "a lease that vanished before the re-read is not reaped")
        XCTAssertEqual(result.reaped, 0)
        XCTAssertTrue(result.kept.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "nothing is written back")
    }

    func testLiveOwnersLeaseIsLeftAlone() throws {
        let url = try place(lease(pid: livePid))
        let removed = LockedBox<Int>(0)
        let result = ServicesReaper.reap(stateDir: stateDir, home: home, isAlive: isAlive,
                                         remover: { _ in removed.mutate { $0 += 1 }; return nil }, log: { _ in })
        XCTAssertEqual(result.reaped, 0)
        XCTAssertEqual(removed.value, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testUnreadableLeasesAreReportedAndNeverRemoved() throws {
        let dir = ServicesLeaseFile.directory(stateDir: stateDir)
        let garbage = dir.appendingPathComponent(ServicesLeaseFile.fileName(pid: deadPid, prefix: prefix))
        try "{not json".write(to: garbage, atomically: true, encoding: .utf8)
        let otherSchema = try place(lease(pid: 4_000_002, schema: 99))
        // ファイル名の pid と中身が食い違う
        let mismatched = try place(lease(pid: 4_000_003), named: ServicesLeaseFile.fileName(pid: 4_000_004, prefix: prefix))
        let removed = LockedBox<Int>(0)
        let logs = LockedBox<[String]>([])
        let result = ServicesReaper.reap(stateDir: stateDir, home: home, isAlive: isAlive,
                                         remover: { _ in removed.mutate { $0 += 1 }; return nil },
                                         log: { line in logs.mutate { $0.append(line) } })
        XCTAssertEqual(Set(result.unreadable.map(\.lastPathComponent)),
                       Set([garbage, otherSchema, mismatched].map(\.lastPathComponent)))
        XCTAssertEqual(result.reaped, 0)
        XCTAssertEqual(removed.value, 0)
        for url in [garbage, otherSchema, mismatched] { XCTAssertTrue(FileManager.default.fileExists(atPath: url.path)) }
        XCTAssertEqual(logs.value.filter { $0.contains("unreadable lease") }.count, 3)
    }

    func testFilesInTheOldHookLeaseFormAreNotOurs() throws {
        let old = ServicesLeaseFile.directory(stateDir: stateDir).appendingPathComponent("\(deadPid).json")
        try "{}".write(to: old, atomically: true, encoding: .utf8)
        let result = ServicesReaper.reap(stateDir: stateDir, home: home, isAlive: isAlive,
                                         remover: { _ in nil }, log: { _ in })
        XCTAssertEqual(result.reaped, 0)
        XCTAssertTrue(result.unreadable.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path))
    }

    func testFailedRemovalKeepsTheLeaseWithOnlyWhatRemains() throws {
        let url = try place(lease(pid: deadPid))
        let privateDir = try makePrivate(pid: deadPid)
        var leftover = lease(pid: deadPid)
        leftover.containers = [:]
        let result = ServicesReaper.reap(stateDir: stateDir, home: home, isAlive: isAlive,
                                         remover: { _ in leftover }, log: { _ in })
        XCTAssertEqual(result.reaped, 0)
        XCTAssertEqual(result.kept.map(\.lastPathComponent), [url.lastPathComponent])
        let reread = ServicesLeaseStore.entries(stateDir: stateDir, prefix: prefix).first?.lease
        XCTAssertEqual(reread?.containers, [:])
        XCTAssertEqual(reread?.networks, [prefix: "n1"])
        // 資源が残る間は親専用の領域も残す(次の回収が使う)
        XCTAssertTrue(FileManager.default.fileExists(atPath: privateDir))
    }

    func testEntriesFilterByPrefix() throws {
        try place(lease(pid: deadPid))
        var other = lease(pid: deadPid)
        other.prefix = "fleetest-ffffffffffff"
        try place(other)
        XCTAssertEqual(ServicesLeaseStore.entries(stateDir: stateDir).count, 2)
        XCTAssertEqual(ServicesLeaseStore.entries(stateDir: stateDir, prefix: prefix).count, 1)
    }

    /// 削除の失敗の文言が「無い」を表さない(Apple)ときの実在確認。一覧に無いときだけ消えたと言う。
    func testAbsenceIsConfirmedOnlyByAListingThatLacksTheResource() {
        let full = String(repeating: "0123456789ab", count: 5) + "0123"
        let docker = [(id: "0123456789ab", name: "fleetest-x-web"), (id: "fedcba987654", name: "fleetest-x-relay")]
        XCTAssertFalse(ServicesTeardown.absenceConfirmed(name: "fleetest-x-web", reference: full, listing: docker))
        // 中継は名前の代わりに ID を持つ: 短縮 ID の前方一致で「ある」
        XCTAssertFalse(ServicesTeardown.absenceConfirmed(name: "\u{0}relay", reference: "fedcba987654" + full.dropFirst(12), listing: docker))
        XCTAssertTrue(ServicesTeardown.absenceConfirmed(name: "fleetest-x-db", reference: String(repeating: "a", count: 64), listing: docker))
        // Apple は id == name。名前の前方一致では「ある」と言わない(fleetest-x-we と fleetest-x-web)
        let apple = [(id: "fleetest-x-we", name: "fleetest-x-we")]
        XCTAssertTrue(ServicesTeardown.absenceConfirmed(name: "fleetest-x-web", reference: "fleetest-x-web", listing: apple))
        XCTAssertFalse(ServicesTeardown.absenceConfirmed(name: "fleetest-x-we", reference: "fleetest-x-we", listing: apple))
        // 一覧が取れなければ「ある」
        XCTAssertFalse(ServicesTeardown.absenceConfirmed(name: "n", reference: "n", listing: nil))
    }

    func testRemainingResources() {
        var l = lease(pid: deadPid)
        XCTAssertTrue(l.hasResources)
        l.containers = [:]
        l.networks = [:]
        XCTAssertFalse(l.hasResources)
        l.relay = "r"
        XCTAssertTrue(l.hasResources)
    }

    /// 削除も一覧もデーモンに繋がらない(文言は "no such file or directory" を含む)なら、控えの資源は全部残る
    func testUnreachableDaemonKeepsEveryResource() throws {
        let cli = try fakeDocker("""
            echo 'Cannot connect to the Docker daemon: dial unix /sock: connect: no such file or directory' >&2
            exit 1
            """)
        let before = lease(pid: deadPid)
        let remaining = ServicesTeardown.remove(lease: before, cli: cli, log: { _ in })
        XCTAssertEqual(remaining.containers, before.containers)
        XCTAssertEqual(remaining.networks, before.networks)
        XCTAssertFalse(ServicesTeardown.removedOrAbsent(
            cli.run(cli.commands.volumeRemove("v")), name: "v", reference: "v", cli: cli, listArgv: cli.commands.listVolumes))
    }

    /// 削除は失敗したが一覧は読めて載っていない = 消えている
    func testFailedRemovalOfAnAbsentResourceCountsAsRemoved() throws {
        let cli = try fakeDocker("""
            case "$*" in
              ps*|"network ls"*|"volume ls"*) exit 0 ;;
              *) echo failed >&2; exit 1 ;;
            esac
            """)
        let remaining = ServicesTeardown.remove(lease: lease(pid: deadPid), cli: cli, log: { _ in })
        XCTAssertFalse(remaining.hasResources)
        XCTAssertTrue(ServicesTeardown.removedOrAbsent(
            cli.run(cli.commands.volumeRemove("v")), name: "v", reference: "v", cli: cli, listArgv: cli.commands.listVolumes))
    }

    func testUnreadableAppleListingIsNotAnEmptyListing() {
        XCTAssertNil(RuntimeListing.parse("Error: the service is not running", isDocker: false))
        XCTAssertNil(RuntimeListing.parse(#"[{"unexpected":1}]"#, isDocker: false))
        XCTAssertEqual(RuntimeListing.parse("[]", isDocker: false)?.count, 0)
    }

    private func fakeDocker(_ body: String) throws -> RuntimeCLI {
        let url = root.appendingPathComponent("docker-\(UUID().uuidString)")
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return RuntimeCLI(runtime: LocatedRuntime(kind: .docker, executable: url.path, endpoint: "/sock"))
    }

    func testTeardownBudgetUsesTheLongestDeclaredGrace() {
        var l = lease(pid: 1)
        XCTAssertEqual(ServicesTeardown.teardownBudgetSeconds(lease: l), 40, "default grace 10 + stop overhead 30")
        l.stopGraceSeconds = ["\(prefix)-db": 25, "\(prefix)-api": 5]
        XCTAssertEqual(ServicesTeardown.teardownBudgetSeconds(lease: l), 55)
    }
}

/// 親専用の領域のパスをテストでも同じ規則で作る(production の定数は参照せずリテラルで書く)。
private enum ServicesSecretsLayoutProbe {
    static func privateDirectory(home: String, pid: Int32) -> String { home + "/.config/fleetest/private/\(pid)" }
}
