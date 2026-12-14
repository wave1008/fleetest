// 木が画面を覆わない疑い(`TreeCoverage.underreports`)の案内を、失敗文の対処の行の先頭へ差し込む(呼び手が案内の文を渡す)。

import Foundation

public enum UnderreportedTreeAdvice {
    /// `advice`(事実 + `remedyLine`)の事実を `text` の1行目の末尾へ、対処を**既にある対処の行より前**へ置く。
    /// 末尾へ足す `FailureTextLayout.appending` では「waitSeconds: を足せ」「scroll: .up で探せ」の後ろになり、従っても出ない形で先に案内してしまう。
    /// 既に同じ事実が載っている文は変えない
    public static func leading(_ advice: String, in text: String) -> String {
        let adviceParts = FailureTextLayout.splitRemedy(advice)
        guard !adviceParts.fact.isEmpty, !text.contains(adviceParts.fact) else { return text }
        let parts = FailureTextLayout.splitRemedy(text)
        return parts.fact + adviceParts.fact + adviceParts.remedyLines + parts.remedyLines
    }
}
