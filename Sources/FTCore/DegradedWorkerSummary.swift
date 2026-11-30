// run の終わりの「Degraded or dropped workers」の行(`fleetest run`・`fleetest api run`・プロファイルの run の3か所が共有する)。
// 同じ文言の行(同じ台・同じ理由の離脱が2回以上)は回数を添えて1行に畳む。並べたままだと同じ行が続き、2回離脱したのか重複なのか読めなかった。
// 見出しの件数は離脱の総数のまま(畳んだ行の数ではない)

public enum DegradedWorkerSummary {
    /// 見出しと各行(字下げ込み)。空なら空
    public static func lines(_ entries: [String]) -> [String] {
        guard !entries.isEmpty else { return [] }
        var order: [String] = []
        var counts: [String: Int] = [:]
        for entry in entries {
            if counts[entry] == nil { order.append(entry) }
            counts[entry, default: 0] += 1
        }
        return ["⚠️ Degraded or dropped workers (\(entries.count)):"]
            + order.map { entry in
                let n = counts[entry] ?? 1
                return "   - \(entry)" + (n > 1 ? " (×\(n))" : "")
            }
    }
}
