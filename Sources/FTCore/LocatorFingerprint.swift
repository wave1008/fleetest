// ロケータの指紋による決定的なドリフト解決。
//
// **効くのはプライマリ・フォールバックのどちらも解決できなかった失敗経路だけ**
// (StepExecutor+Actions.swift の解決分岐で、プライマリ・フォールバックの後に置く)。
// 成功経路の解決順(プライマリ → フォールバック)には一切触れないので、
// このリスクは構造的にこの1箇所に閉じる。今緑のステップの挙動は変わらない。
//
// 控える属性は type + label(+ 非nilのときだけ placeholder)。**id は控えない** —— ドリフトで
// 変わるのがまさに id なので照合の材料にならない。**value も控えない** —— 入力値は実行ごとに変わる。
//
// 一致件数が**ちょうど1件のときだけ**採用する。スコア・編集距離・重み付けは作らない
// (「根拠のない定数を置かない」方針)。0件・複数件一致は不採用(ロケータ未解決の失敗)
// —— 複数件を「もっとも近い」で選ぶと別要素へ静かに解決し、後段の検証が別要素を見て
// 誤った緑・誤った赤を作る。
public struct LocatorFingerprint: Codable, Equatable, Sendable {
    public let type: String
    public let label: String?
    public let placeholder: String?

    public init(type: String, label: String?, placeholder: String?) {
        self.type = type
        self.label = label
        self.placeholder = placeholder
    }

    /// 解決に成功した要素から指紋を採る。**呼び出し側はプライマリ/フォールバックで
    /// 素直に解決できた回だけ呼ぶこと** —— 指紋やヒールで解決した要素から採ると、
    /// 誤った解決が指紋として固定化され、以後ずっと同じ誤りを再生産する
    public init(of element: ElementInfo) {
        self.init(type: element.type, label: element.label, placeholder: element.placeholder)
    }

    /// label か placeholder の少なくとも片方が空白以外の文字を持つ。**型だけの指紋は要素を名指し
    /// していない** —— `nil == nil` で一致するので、ラベル無しのアイコンボタンが消える回帰でも、
    /// 画面に残った別のラベル無しボタンが「ちょうど1件」になれば叩いて緑にしてしまう。記録も照合もしない
    public var isIdentifying: Bool {
        func hasText(_ s: String?) -> Bool {
            !TextNormalization.isBlank(s ?? "")   // 見えない文字だけのラベルは名指していない
        }
        return hasText(label) || hasText(placeholder)
    }

    /// 現在の木から、控えた全属性に一致する要素を探す。**ちょうど1件のときだけ**返す
    /// (0件・複数件は nil = 不採用。`isIdentifying` でない指紋も nil —— 古い版が書いた控えを含む)
    public func resolve(in elements: [ElementInfo]) -> ElementInfo? {
        guard isIdentifying else { return nil }
        // 比較は画面の文字の規則(`.text`)。実データのゼロ幅の出入りで照合が外れない
        func same(_ a: String?, _ b: String?) -> Bool {
            switch (a, b) {
            case (nil, nil): return true
            case let (x?, y?): return TextNormalization.text.apply(x) == TextNormalization.text.apply(y)
            default: return false
            }
        }
        let matches = elements.filter {
            $0.sentencePart != true && $0.type == type && same($0.label, label)
                && (placeholder == nil || same($0.placeholder, placeholder))
        }
        return matches.count == 1 ? matches[0] : nil
    }
}

/// 指紋で直したセレクタを書き戻してよいか。**スコープ(`.alert >> X` の `.alert`)は「その容器の中に限る」という利用者の指定**で、
/// 指紋(type+label)は容器を控えない。スコープ付きのステップを、スコープの無い書き換えで書き戻すと指定を黙って落とす
/// (モードで容器の型が割れた画面で `.alert >> X` → `X` と書き戻され、戻したモードでは裏の同ラベルを押しうる)。
/// 操作は続け、書き戻しだけ止める。
public enum HealWriteBackScope {
    public static func preservesScope(original: FlowLocator?, healed: FlowLocator?) -> Bool {
        guard let scope = original?.scope, !scope.isEmpty else { return true }
        return !(healed?.scope ?? []).isEmpty
    }
}
