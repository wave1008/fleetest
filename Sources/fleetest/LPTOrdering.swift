// LPT 投入順の適用(過去実績の読み込み + 並べ替え)。
// 並べ替えの規則そのものは FTCore の LPTScheduler(純関数・単体テスト済み)にあり、
// ここは実績(`LPTHistory`)を渡して並べ替えるだけ。
//
// 実績は結果 JSON(TestProjects/<p>/results/runs/**/scenarios/*.json)の durationMs。
// 読む範囲は次のように絞る:
//   - 直近 RunResultsStore.lptHistoryDays 日: 古い実績はアプリもシナリオも変わっていて代表値にならない
//   - **シナリオごとに直近 `LPTHistory.runs` 観測**: 結果 JSON は run × シナリオ数で増え続ける(実測で
//     1 プロジェクト 3,500〜4,500 件)。毎 run 全件読むと run の固定費になるため上限を付ける
//     (中央値の代表性は 5 観測で十分)。**数えるのは run ではなくシナリオごとの観測**
//     (RunResultsStore.scanRecords の maxObservationsPerScenario)。run で数えると、
//     調査中の 1 シナリオだけの run が窓を食い潰して直前のフル run の実績が消える。
//     platform 別に数えるので、混在プロジェクトで他 platform に窓を食われることも無い
//   - **machine 優先**: リモート実行の回収記録(machine = 相手のホスト名)が
//     混ざるため、並べ替えは同一 machine の実績を優先し、無ければ全 machine 混合へフォールバック
//     する(LPTScheduler.durations の preferringMachine)。観測窓も machine 別に数える
//     (RunResultsStore.scanRecords)。FleetSplit(フリート割り当て)側は MachineContext 経由で
//     machine 別見積りを使う

import FTCore
import Foundation

enum LPTOrdering {
    /// **シナリオ1本あたり**読み込む実績の件数(新しい方から)の既定値。I/O の頭打ち。
    /// **VSCode 設定 fleetest.lptHistoryRuns の既定値・CLI --lpt-history-runs の既定値と同じ値**
    /// (3箇所で一致させる。片方だけ変えると設定タブが表示する件数と実際に走る件数が食い違う。
    /// `lptDefaultSync.test.mjs` が検出する)
    static let defaultHistoryRuns = 5

    /// enabled=false ならそのまま返す(既定順 = シナリオ ID 順)。
    /// 実績が 1 件も無いときも並べ替えない(全件「実績なし」で元の順序と同じになるが、
    /// 紛らわしいログを避けるため早期に返す)。
    ///
    /// - defaultPlatform: platform 未指定シナリオが走る platform。実績は platform ごとに
    ///   分けて集計するため、ここが RunOrchestrator.run の defaultPlatform とズレると
    ///   別 platform の実績で並べてしまう。
    /// - history: この run の実績。残り見積もりへも同じものを渡す(走査は1回)。
    /// - machine: 中央値の算出で優先する machine(既定は RunRecorder.currentMachine() =
    ///   この呼び出しが走っている機械自身)。同一 machine の実績が無いシナリオは全 machine 混合の
    ///   中央値へフォールバックする。
    static func apply(_ items: [ScenarioRunItem], history: LPTHistory, defaultPlatform: String,
                      enabled: Bool,
                      machine: String = RunRecorder.currentMachine(),
                      log: (String) -> Void) -> [ScenarioRunItem] {
        guard enabled, items.count > 1 else { return items }

        let records = history.records()
        guard !records.isEmpty else { return items }

        let durations = LPTScheduler.durations(from: records, preferringMachine: machine)
        guard !durations.isEmpty else { return items }

        let ordered = LPTScheduler.order(items, durations: durations,
                                         defaultPlatform: defaultPlatform)
        let known = Set(durations.map { "\($0.scenarioID)\u{1}\($0.variant ?? "")\u{1}\($0.platform)" })
        let withHistory = items.filter {
            let platform = $0.info.platform ?? defaultPlatform
            // バリアントの履歴が無ければバリアント無しの履歴(LPTScheduler.order と同じ)
            return known.contains("\($0.info.id)\u{1}\($0.variant ?? "")\u{1}\(platform)")
                || known.contains("\($0.info.id)\u{1}\u{1}\(platform)")
        }.count
        log("🔀 LPT ordering: \(withHistory)/\(items.count) with history"
            + " (up to \(history.runs) run(s) per scenario in the last \(Int(RunResultsStore.lptHistoryDays)) day(s), "
            + "descending per-platform median (same-machine runs preferred); "
            + "scenarios without history go first)")
        return ordered
    }
}
