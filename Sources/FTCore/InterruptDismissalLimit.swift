// InterruptDismissalLimit.swift
// 宣言された割り込み(アプリ内メッセージ等)の宣言の形と、閉じる回数

import Foundation

public enum InterruptDismissalLimit {
    /// 1ステップで割り込みを閉じる上限(ツール内部の歯止め。利用者の指定は合計回数の `times`)。
    /// 長いステップの最中に2度目の配信が湧くので1回きりでは足りない。上限は**閉じても消えない相手に無限に付き合わない**ためだが、
    /// その役目は「閉じたのに残っている」の打ち切り(2回で見切る)が担っている。ここは「湧く回数」の上限でしかないので、
    /// **素直に湧く相手を取りこぼさない側へ寄せて 10**。尽きたときは注記に残る(黙って待ち続けない)
    public static let maxPerStep = 10
}

extension StepExecutor {
    /// 割り込みハンドラ(アプリ内メッセージ・自前のお知らせダイアログ用)。
    /// **閉じ方はアプリ作者しか知らない**ので、ツールが推測せずプロジェクト側で1回宣言してもらう
    /// (DSL の `irregularHandler`)。detect が現在のスナップショットで解決できたら dismiss をタップし、
    /// 取り直してから本来の操作を続ける。宣言が無ければ何もしない = 正常系のコストはゼロ
    /// (**追加のスナップショットを取らない**。既に手元にあるものへ照合するだけ)
    public struct InterruptHandler: Sendable {
        public let detect: FlowLocator
        public let dismiss: FlowLocator
        /// セレクタの `||` / `(a|b)` の残り(先頭は detect / dismiss)。**照合は先に書いたほうが勝つ**
        /// (他のコマンドの `||` と同じ規則)。ここを落とすと日本語版の文言だけ閉じない
        public let detectFallbacks: [FlowLocator]
        public let dismissFallbacks: [FlowLocator]
        /// この宣言が外れるまでに閉じる合計回数(`SystemAlertRule.times` と同じ意味。0以下は1)。**nil = 外れない**(既定)——
        /// 手元の木に照合するだけなので、残しても1手も遅くならない(`iosAlertHandler` は残すと毎手の照会を払うので既定が有限)
        public let times: Int?
        private var remaining: Int?
        public init(detect: FlowLocator, dismiss: FlowLocator,
                    detectFallbacks: [FlowLocator] = [], dismissFallbacks: [FlowLocator] = [],
                    times: Int? = nil) {
            self.detect = detect
            self.dismiss = dismiss
            self.detectFallbacks = detectFallbacks
            self.dismissFallbacks = dismissFallbacks
            self.times = times.map { max(1, $0) }
            remaining = self.times
        }
        /// 1回閉じたことを数える。true = 使い切った(呼び手が宣言を外す)
        mutating func noteClosed() -> Bool {
            guard let left = remaining else { return false }
            remaining = left - 1
            return left <= 1
        }
        public var detectChain: [FlowLocator] { [detect] + detectFallbacks }
        public var dismissChain: [FlowLocator] { [dismiss] + dismissFallbacks }
        /// 注記・回数の鍵。代替が無ければ `detect.summary` と同じ文字列
        public var key: String { detectChain.map(\.summary).joined(separator: "||") }
        /// 先に書いたほうが勝つ(`||` と同じ)
        public func matchDetect(in snapshot: SnapshotResponse) -> ElementInfo? {
            LocatorResolver.matchFirst(detectChain, in: snapshot)
        }
        public func matchDismiss(in snapshot: SnapshotResponse) -> ElementInfo? {
            LocatorResolver.matchFirst(dismissChain, in: snapshot)
        }
    }
}
