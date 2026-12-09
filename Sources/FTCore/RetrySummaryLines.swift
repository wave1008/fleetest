// run の終わりのコンソール要約のうち、振り直し(結果を捨てて再キュー)と上限到達の見出し。3つの出口
// (`fleetest run` / 実行プロファイルの run / `api run`)が同じ関数を呼ぶ。数えるのは構造で分けた2つの配列で、文言では振り分けない。

import Foundation

public enum RetrySummaryLines {
    public static func lines(requeued: [String], retryLimitReached: [String]) -> [String] {
        var out: [String] = []
        if !requeued.isEmpty {
            out.append("🔁 Results discarded and requeued (\(requeued.count)):")
            out += requeued.map { "   - \($0)" }
        }
        if !retryLimitReached.isEmpty {
            out.append("⛔ Retry limit reached, failed result kept (\(retryLimitReached.count)):")
            out += retryLimitReached.map { "   - \($0)" }
        }
        return out
    }
}
