// 持ち主の死んだサーバーの控え(run ボードの「サーバー(持ち主なし)」)を api monitor が背景で片付ける(DS-18.10・DR-279)。
// 周期は schedule(leases:) を呼ぶだけ(待たない)。回収は `ServicesReaper.reap(entries:)` = 次の run・`services down` と同じ
// (接頭辞の排他の中で読み直し、持ち主が死んでいると確かめてから消す・消すのはコンテナとネットワークだけ = 名前付きボリュームは残す)。
// **同じ控え(パス + 持ち主の開始時刻)は監視の生存中に1回だけ試す** —— ランタイムが止まっている等で消せなかった控えを
// 毎周期撃ち直さない。消せなかった控えは `failures()` が返し、`MonitorServicesReader` が `reapFailure` として拡張へ渡す
// (拡張はそのときだけ手での片付け方を出す)。前例: PosterBoardCrashLoopSampler。

import FTCore
import FTServices
import Foundation

/// 可変の状態(running / triggered / attempted / failed)は全部 `lock` の中でだけ読み書きする
final class MonitorServicesOrphanReaper: @unchecked Sendable {
    /// 1回の背景の結果。tried = 今回試した控えの鍵・failures = そのうち消せなかった控えの鍵 → 理由
    struct Outcome: Sendable, Equatable {
        var tried: Set<String> = []
        var failures: [String: ApiMonitorServicesReapFailure] = [:]
    }

    /// 試していない持ち主なしの控えを片付ける。引数は試し済みの鍵
    typealias Reap = @Sendable (_ attempted: Set<String>) -> Outcome

    /// running / triggered / attempted / failed を守る
    private let lock = NSLock()
    private var running = false
    /// 背景を起こした表示上の持ち主なし(pid / project / profile)。同じものが残っている間は起こし直さない
    private var triggered: Set<String> = []
    /// 背景が試した控えの鍵(`key(entry:lease:)`)
    private var attempted: Set<String> = []
    private var failed: [String: ApiMonitorServicesReapFailure] = [:]
    private let reap: Reap

    /// テストの差し替え口。本番は `init(home:log:)`
    init(reap: @escaping Reap) {
        self.reap = reap
    }

    /// `isPaused` = この機械の一時停止(`monitor pause`)。片付けの途中で止められたら残りの控えへ進まない(試していない扱い = 再開後に試す)
    convenience init(home: String, isPaused: @escaping @Sendable () -> Bool, log: @escaping @Sendable (String) -> Void) {
        self.init(reap: { attempted in Self.reapOrphans(home: home, attempted: attempted, isPaused: isPaused, log: log) })
    }

    /// 本番の1回(索引の持ち主なしのうち試していないものを1件ずつ片付け、消せなかったものの理由を集める)。差し替え口はテスト用
    static func reapOrphans(
        home: String, attempted: Set<String>, isPaused: () -> Bool = { false },
        isAlive: @escaping (Int32, String) -> Bool = ServicesProcessIdentity.isAlive,
        remover: ServicesReaper.Remover? = nil, log: @escaping @Sendable (String) -> Void
    ) -> Outcome {
        let targets = ServicesLeaseIndex.leaseURLs(home: home)
            .compactMap { ServicesLeaseStore.entry(at: $0) }
            .compactMap { entry -> (ServicesLeaseEntry, String)? in
                guard let lease = entry.lease, ServicesLeaseFile.isOrphan(lease, isAlive: isAlive) else { return nil }
                let key = Self.key(entry: entry, lease: lease)
                return attempted.contains(key) ? nil : (entry, key)
            }
        var outcome = Outcome()
        for (entry, key) in targets {
            if isPaused() { break }
            outcome.tried.insert(key)
            let warnings = LockedValue<[String]>([])
            let result = ServicesReaper.reap(entries: [entry], home: home, isAlive: isAlive, remover: remover, log: { line in
                log(line)
                if line.hasPrefix("⚠️") { warnings.withLock { $0.append(line) } }
            })
            // kept = 排他の中で読み直しても持ち主なしで、消しきれずに控えを残した(読み直しで持ち主なしでなくなったものは入らない)
            guard !result.kept.isEmpty else { continue }
            outcome.failures[key] = ApiMonitorServicesReapFailure(
                root: entry.stateDir.deletingLastPathComponent().standardizedFileURL.path,
                reason: warnings.value.first.map(Self.reasonText))
        }
        return outcome
    }

    static func key(entry: ServicesLeaseEntry, lease: ServicesLease) -> String {
        "\(entry.url.standardizedFileURL.path)#\(lease.pidStartedAt)"
    }

    static func displayKey(_ lease: ApiMonitorServicesLease) -> String {
        "\(lease.pid)#\(lease.project)#\(lease.profile)"
    }

    /// 「⚠️ services: 」を外した理由の本文(ログの行は CLI の英語のまま)
    static func reasonText(_ line: String) -> String {
        var text = Substring(line)
        if text.hasPrefix("⚠️") { text = text.dropFirst("⚠️".count) } // "⚠️" は1文字(U+26A0 U+FE0F で1書記素)
        text = text.drop(while: { $0 == " " })
        if text.hasPrefix("services: ") { text = text.dropFirst("services: ".count) }
        return String(text)
    }

    /// 消せなかった控えの鍵 → 理由(監視の生存中は持ち越す。控えが消えれば読み手が引かないので残っていても出ない)
    func failures() -> [String: ApiMonitorServicesReapFailure] {
        lock.lock()
        defer { lock.unlock() }
        return failed
    }

    /// 背景の1回が終わっているか(テストが固定の時間でなく状態で待つため)
    var isIdle: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !running
    }

    /// 呼び手は毎周期これを呼ぶ(待たない)。まだ背景を起こしていない持ち主なしがあり、前回が終わっていれば背景で1回回す。
    /// 判定と印の更新は同じロックの中。戻り値は起こしたか(テスト用)
    @discardableResult
    func schedule(leases: [ApiMonitorServicesLease]) -> Bool {
        let orphans = Set(leases.filter(\.orphan).map(Self.displayKey))
        lock.lock()
        // 消えた持ち主なしは忘れる(同じ表示の鍵で別の控えが出たら起こし直す。控えの側は attempted が1回に抑える)
        triggered.formIntersection(orphans)
        let due = !running && !orphans.isSubset(of: triggered)
        if due {
            running = true
            triggered.formUnion(orphans)
        }
        let skip = attempted
        lock.unlock()
        guard due else { return false }
        // 回収は同期でブロックする(flock の待ち・ランタイムの CLI)ので Task でなくスレッドで回す
        DispatchQueue.global(qos: .utility).async { [self] in
            let outcome = reap(skip)
            lock.lock()
            attempted.formUnion(outcome.tried)
            failed.merge(outcome.failures) { _, new in new }
            running = false
            lock.unlock()
        }
        return true
    }
}
