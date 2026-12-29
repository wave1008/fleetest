// サーバーの代役(stub / fake)を使ったシナリオを run の出口で数える。読み手は `fleetest run` の末尾の1行と
// run の要約(`RunSummaryReport`)。合否は変えない

import Foundation

public enum StandInScenarios {

    public struct Usage: Equatable, Sendable {
        /// 使われた印(`[STUB]/[FAKE]`)
        public var marks: String
        /// 使ったシナリオ(開始の順・重複なし)
        public var names: [String]
        /// 記録のあるシナリオの数
        public var total: Int
    }

    /// 使ったシナリオが無ければ nil
    public static func usage(records: [ScenarioRunRecord]) -> Usage? {
        var all: Set<String> = []
        var names: [String] = []
        var stub = false, fake = false
        for record in records.sorted(by: { ($0.startedAt, $0.scenarioID) < ($1.startedAt, $1.scenarioID) }) {
            let name = record.unitKey.description
            all.insert(name)
            guard let used = record.stubUsage, !used.marks.isEmpty else { continue }
            stub = stub || used.stubs > 0
            fake = fake || !used.fakes.isEmpty
            if !names.contains(name) { names.append(name) }
        }
        guard !names.isEmpty else { return nil }
        let marks = [stub ? StubUsage.stubMark : nil, fake ? StubUsage.fakeMark : nil].compactMap { $0 }
        return Usage(marks: marks.joined(separator: "/"), names: names, total: all.count)
    }

    public static func summaryLine(records: [ScenarioRunRecord]) -> String? {
        usage(records: records).map {
            "Server stand-ins: \($0.names.count) of \($0.total) scenarios used \($0.marks): \($0.names.joined(separator: ", "))"
        }
    }
}
