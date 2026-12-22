import Foundation

/// run 1回ぶんの LPT の実績。最初に要った側が1回だけ走査し、投入順(`LPTOrdering`)・残り見積もり(`RunOrchestrator`)・
/// 親の見積もり(`DeviceMachineRunner.estimationInputs`)が同じ記録を見る。
/// **共有するのは記録で、中央値ではない** —— 同じマシンの実績を優先するのは投入順だけで、中央値を共有すると見積もりの値が変わる。
/// **run をまたいで持ち回らない**(一度読むと読み直さないので、後の run が古い実績で並べる)
public final class LPTHistory: Sendable {
    /// シナリオ1本あたり新しい方から読む件数。1 未満は 1(0 や負値でも「実績なし = 元の順序」の側へ倒れる)
    public let runs: Int
    private let projectRoot: URL
    private let cached = LockedValue<[ScenarioRunRecord]?>(nil)

    public init(projectRoot: URL, runs: Int) {
        self.projectRoot = projectRoot
        self.runs = max(1, runs)
    }

    public func records() -> [ScenarioRunRecord] {
        cached.withLock { cached in
            if let cached { return cached }
            let loaded = RunResultsStore.scanRecords(
                resultsDir: RunResultsStore.resultsDir(projectRoot: projectRoot),
                since: RunResultsStore.lptHistorySince(), maxObservationsPerScenario: runs)
            cached = loaded
            return loaded
        }
    }
}
