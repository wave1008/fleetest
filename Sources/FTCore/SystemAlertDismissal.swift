// iOS のシステム許可アラート(位置情報・通知など)を自動で押すときの「どれを押すか」。
//
// **ツールは推測しない**。位置情報の許可は「1回だけ許可 / Appの使用中は許可 /
// 許可しない」のように**どれが是認かが文脈で変わる**うえ、並び順もラベルもロケールと OS 版で
// 変わる。既定ボタンを当てにいくと、取り違えたときの症状が「テストが意図しない権限状態で
// 走り続ける」= 沈黙になる。だから押してよいラベルは**登録(iosAlertHandler)された分だけ**
// とし、登録が無ければ何もしない(シナリオが自分で閉じる)。
//
// 「自動許可」も「自動拒否」もこの1つの仕組みで書ける ——
// 並べるラベルを是認側にするか拒否側にするかの違いしかない。

import Foundation

/// `iosAlertHandler`(DSL)の登録1件 = **これから出るアラートの予告**(`times` 枚まで)。
/// `alert`(どのアラートか)は必須 —— ボタンのラベルだけでは「なんのウィンドウの
/// 許可ボタンか」が読めず、無関係のアラート(別アプリの許可要求が前面に出る形)を
/// 押し得る。`times` 枚押したら台帳から外れる(`SystemAlertWatchlist`)。
/// 台帳が空の間は監視そのものが走らない = 判定の往復(約 73ms/ステップ)を払わない。
///
/// **`alert` も `button` もセレクタと同じ記法**: `||` で候補を並べ(日英両対応)、
/// `*` で一致方法を選ぶ(bare = 完全一致 / `x*` = 前方 / `*x` = 後方 / `*x*` = 部分)。
///
///     alert: "*トラッキング*||*track your activity*", button: "許可||Allow"
///
/// 題名にはアプリ名が埋め込まれる(「“アプリ名”が…トラッキングすることを…」)ので、
/// 実用上 alert は `*x*` で書くことになる。button の bare = 完全一致は
/// `"許可"` が「許可しない」を押す事故を防ぐ —— `*許可*` と書けば部分一致になるが、
/// その危険も含めて書き手の選択になる(セレクタと同じ)
public struct SystemAlertRule: Sendable, Equatable {
    /// 登録が外れるまでに押す枚数の既定(ユーザー決定 DR-372。同じアラートの出し直しまで1回の登録で拾う)
    public static let defaultTimes = 2

    /// アラートの題名に当てるパターン
    public let alert: String
    /// 押すボタンのラベルに当てるパターン
    public let button: String
    /// この登録が外れるまでに押す合計の枚数(1以上。0以下は1と読む)。`irregularHandler` の `times` と同じ意味
    public let times: Int

    public init(alert: String, button: String, times: Int = SystemAlertRule.defaultTimes) {
        self.alert = alert
        self.button = button
        self.times = max(1, times)
    }

    /// 失敗メッセージ・ログ用の表示形
    public var described: String {
        "\(alert)→\(button)" + (times == Self.defaultTimes ? "" : " (times: \(times))")
    }
}

/// `iosAlertHandler` の登録と発火をまとめて持つ台帳。
/// StepExecutor はこれを1つ持つだけで、登録の列・除去・監視判定を個別に持たない。
///
/// 登録ごとに残りの枚数を持ち、**押すたびに減らして 0 で外す**。台帳が**空なら監視しない**
/// = 判定の往復を1回も払わない。シナリオの書き手はアラートが出る操作の**前に**登録する。
///
/// 値型で実装する(状態を共有する必要が無く、持ち主は StepExecutor の1箇所だけ)。
/// 寿命は StepExecutor と同じ = シナリオ1本。`beforeEach()` に書けば各 @Test の前に登録される
public struct SystemAlertWatchlist: Sendable {
    private var watches: [(rule: SystemAlertRule, remaining: Int)]
    /// 押した登録の表示形(押した順・1枚1件)。`isWatching == false` だけでは「登録が無かった」と「使い切った」を分けられない
    /// (失敗文が言い分ける)。ft_batch の下書きは、どの宣言が押したかをここから引く
    public private(set) var pressedRules: [String] = []
    public var pressedCount: Int { pressedRules.count }
    /// `times` 枚押して外れた登録(「登録が無い」と「使い切った」を、いま前面のアラートについて言い分ける)
    public private(set) var usedUpRules: [SystemAlertRule] = []

    public init(rules: [SystemAlertRule] = []) {
        watches = rules.map { ($0, $0.times) }
    }

    /// 登録(DSL の `iosAlertHandler` から。宣言順を保って末尾へ足す)
    public mutating func register(_ rule: SystemAlertRule) {
        watches.append((rule, rule.times))
    }

    /// まだ見張る必要があるか。**空 = 監視しない**(判定の往復を払わない)
    public var isWatching: Bool { !watches.isEmpty }

    /// まだ残っている登録(登録順)
    public var rules: [SystemAlertRule] { watches.map(\.rule) }

    /// この木で押すべきボタン(登録順・先に成立したもの)。枚数は減らさない ——
    /// タップは失敗し得るので、**押せたと確定してから** `notePressed` で減らす
    /// `screen` を渡さないと、中心がアラートの外のボタンは候補に入らない(`SystemAlertDismissal.pressableFrame`)
    public func buttonToTap(in elements: [ElementInfo], screen: FTRect? = nil) -> (button: ElementInfo, index: Int, alert: ElementInfo)? {
        SystemAlertDismissal.ruleToApply(in: elements, rules: rules, screen: screen)
            .map { ($0.button, $0.ruleIndex, $0.alert) }
    }

    /// `SystemAlertDismissal.matchedButtonOutsideFrame` の台帳版
    public func matchedButtonOutsideFrame(in elements: [ElementInfo], screen: FTRect? = nil) -> ElementInfo? {
        SystemAlertDismissal.matchedButtonOutsideFrame(in: elements, rules: rules, screen: screen)
    }

    /// 押せたことを記録し、残りの枚数を減らす。使い切った登録は台帳から外す
    public mutating func notePressed(_ index: Int) {
        guard watches.indices.contains(index) else { return }
        pressedRules.append(watches[index].rule.described)
        watches[index].remaining -= 1
        if watches[index].remaining <= 0 { usedUpRules.append(watches.remove(at: index).rule) }
    }

    /// 失敗メッセージ用の表示形(登録順)
    public var describedRules: [String] { watches.map { $0.rule.described } }
}

public enum SystemAlertDismissal {
    /// 登録の列から押すべきボタンを1つ選ぶ(登録された順・先に成立したものを採る)。
    /// **題名が読めるアラート**にだけ当てる(題名が読めないアラートに当てると意図しない
    /// アラートを閉じ得る)。押すボタンは**題名が一致したアラートの枠の中**から選ぶ ——
    /// アラートが重なっているとき(位置情報の直後に ATT など)、木の全ボタンから選ぶと
    /// 「題名は A に一致したのに B のボタンを押す」= `alert:` を必須にした意味が消える
    public static func ruleToApply(in elements: [ElementInfo], rules: [SystemAlertRule], screen: FTRect? = nil)
        -> (button: ElementInfo, ruleIndex: Int, alert: ElementInfo)? {
        guard !rules.isEmpty else { return nil }
        let alerts = elements.filter { $0.type == "alert" && !($0.label ?? "").isEmpty }
        guard !alerts.isEmpty else { return nil }
        for (index, rule) in rules.enumerated() {
            for alert in alerts where ValuePattern.patternMatches(rule.alert, value: alert.label) {
                let inside = descendantRefs(of: alert, in: elements)
                let scoped = elements.filter {
                    pressableFrame(of: $0, inAlert: alert, isDescendant: inside.contains($0.ref), screen: screen) != nil
                }
                if let hit = buttonToTap(in: scoped, pattern: rule.button) { return (hit, index, alert) }
            }
        }
        return nil
    }

    /// アラートのボタンを押す枠(その中心を押す)。押せなければ nil。DSL(`ruleToApply`)と MCP(`ft_tap alertButton`)が同じ関数で選ぶ。
    /// - 枠の中心がアラートの中なら、そのまま(`FTRect.contains` は中心の判定)
    /// - 中心が外なら、`/systemui/tap` が押すのと同じ見えている部分(`BridgeAPI.pressableSystemFrame`)。**アラートの子孫だけ**(ランナーが
    ///   直すのも子孫だけ・重なった別のアラートのボタンを拾わない)で、**縦長の画面だけ**(横向きの SpringBoard は縦の座標のまま回った枠を
    ///   返すので、交わっていても押す点が合わない)
    ///
    /// ランナーは `/systemui/snapshot` の ref に直した枠を控えている。その ref で押す呼び手は、この枠の中心へ直さない
    public static func pressableFrame(of element: ElementInfo, inAlert alert: ElementInfo, isDescendant: Bool,
                                      screen: FTRect?) -> FTRect? {
        if alert.frame.contains(element.frame) { return element.frame }
        guard isDescendant, let screen, screen.height > screen.width else { return nil }
        let frame = BridgeAPI.pressableSystemFrame(element.frame, inAlert: alert.frame)
        return alert.frame.contains(FTRect(x: frame.centerX, y: frame.centerY, width: 0, height: 0)) ? frame : nil
    }

    /// 木の順で、アラートより深い続きの要素(ランナーの `handleSystemUISnapshot` と同じ取り方)
    private static func descendantRefs(of alert: ElementInfo, in elements: [ElementInfo]) -> Set<Int> {
        guard let start = elements.firstIndex(where: { $0.ref == alert.ref }) else { return [] }
        return Set(elements[(start + 1)...].prefix { $0.depth > alert.depth }.map(\.ref))
    }

    /// 題名もボタンのラベルも登録に一致するのに、**ボタンの枠がアラートの枠からはみ出して**候補(`ruleToApply`)から落ちた形の
    /// ボタン(横向きの SpringBoard は縦の座標のまま回ったボタンの枠を返す。実測 iOS 27.2。縦向きでは見えている部分が薄すぎる形)。押す手には渡さない。
    /// 失敗文が「登録のどれも一致しない」と誤らないための事実の取り出し口。**アラートが1枚のときだけ**(重なっていると
    /// 別のアラートのボタンを拾いうる)・枠が交わるものだけ(無関係な位置の同名ボタンを拾わない)
    public static func matchedButtonOutsideFrame(in elements: [ElementInfo], rules: [SystemAlertRule], screen: FTRect? = nil) -> ElementInfo? {
        let alerts = elements.filter { $0.type == "alert" && !($0.label ?? "").isEmpty }
        guard alerts.count == 1, let alert = alerts.first else { return nil }
        func intersects(_ a: FTRect, _ b: FTRect) -> Bool {
            a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
        }
        for rule in rules where ValuePattern.patternMatches(rule.alert, value: alert.label) {
            let inside = descendantRefs(of: alert, in: elements)
            let outside = elements.filter {
                pressableFrame(of: $0, inAlert: alert, isDescendant: inside.contains($0.ref), screen: screen) == nil
                    && intersects(alert.frame, $0.frame)
            }
            if let hit = buttonToTap(in: outside, pattern: rule.button) { return hit }
        }
        return nil
    }

    /// パターン(`||` 分岐 + `*`)で押すボタンを1つ選ぶ。分岐の順に試し、先に当たったものを
    /// 採る(「Appの使用中は許可」を「許可」より前に置けば、両方あるときは前者)。
    ///
    /// 型は `button`・enabled だけが対象。別の型で出るアラートでは**発火しない**が、
    /// 縮退の向きはそれでよい(押さなければシナリオが失敗して気付ける。押し間違えると
    /// 気付けない)。bare の分岐が完全一致なのも同じ理由(`"許可"` が「許可しない」を押さない)
    public static func buttonToTap(in elements: [ElementInfo], pattern: String) -> ElementInfo? {
        let candidates = elements.filter { $0.enabled && $0.type == "button" }
        for branch in ValuePattern.alternatives(pattern) {
            if let hit = candidates.first(where: { ValuePattern.branchMatches(branch, value: $0.label) }) {
                return hit
            }
        }
        return nil
    }

    /// 木に別のアラートだけが在り、`title` のアラートは無いか。アラートが1枚も無い木は false(読み落としと見分けられない)
    static func showsOnlyOtherAlerts(in elements: [ElementInfo], than title: String) -> Bool {
        let titles = elements.filter { $0.type == "alert" }.map { $0.label ?? "" }
        return !titles.isEmpty && titles.allSatisfy { !$0.isEmpty && $0 != title }
    }

    /// 前面のアラート(題名とボタン名の照会)を、この登録が閉じるか。MCP が「続きの宣言が閉じる」と判断する2箇所が共有する
    public static func ruleApplies(_ rule: SystemAlertRule, to alert: SystemAlertProbeResponse) -> Bool {
        alert.present && ValuePattern.patternMatches(rule.alert, value: alert.title)
            && alert.buttons.contains { ValuePattern.patternMatches(rule.button, value: $0) }
    }

    /// 押したことを run ログへ残す文言。**記録が無いのは沈黙**である ——
    /// 権限という後に響く状態を自動で変えている以上、「何を押したか」はレポートから
    /// 読めなければならない。受け手報告: テスト対象アプリの前面に
    /// **マップの**許可アラートが出た = 一覧のラベルが一致すれば**無関係のアプリの権限を
    /// 自動で許可し得る**。ラベルの選び方(推測しない)は誤爆の確率を下げるだけで、
    /// 誤爆したときに気付ける保証は別に要る
    /// `alert` は `ruleToApply` が一致させたもの(枠から推し直すと、重なったアラートの別の題名を言う)
    public static func actionDescription(pressed button: ElementInfo, on alert: ElementInfo) -> String {
        let label = button.label ?? "(no label)"
        guard let title = alert.label, !title.isEmpty else {
            return "pressed \"\(label)\" on a system alert (iosAlertHandler)"
        }
        return "pressed \"\(label)\" on the system alert \"\(title)\" (iosAlertHandler)"
    }

    /// 押す要求の後に応答が無かった回の記録(押したとは言わない)
    public static func uncertainPressDescription(button: ElementInfo, on alert: ElementInfo) -> String {
        "sent a press of \"\(button.label ?? "(no label)")\" to the system alert \"\(alert.label ?? "")\" (iosAlertHandler),"
            + " but whether it reached the alert is unknown; it was not pressed again"
    }
}
