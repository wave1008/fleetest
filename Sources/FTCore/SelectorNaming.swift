// SelectorNaming.swift
// 「この要素をセレクタとしてどう綴るか」の唯一の実装。**MCP(ft_tap 等の推奨セレクタ・注記)と
// DSL/StepExecutor(自己修復の書き戻し)の両方が使う** —— 別々に持つと、同じ画面で
// 「書けるセレクタ」の判定が食い違う(幾何を TapTargetGeometry へ寄せたのと同じ理由)。
// FTCore に置く理由: 自己修復(StepExecutor+Actions.swift)が修復結果を利用者の .swift ソースへ
// 書き戻す経路でも同じ「書けるか」の判定が要るため。MCPServer 側は typealias + 転送だけを残す
// (RefGuard.swift が TapTargetGeometry/OcclusionGeometry へ転送しているのと同じ形)。

import Foundation

/// セレクタの壊れにくさ。**綴りからは判定しない**。
/// 位置で選ぶ式は必ずしも `[n]` を含まない —— `#容器 >> .clickable` は「容器の中の最初の
/// clickable」で、`[1]` を書いたのと同じ意味だが綴りに添字が出ない。
/// 綴りで見ると**この形だけが「安定」と誤って印無しになる**ので、
/// どの候補から採ったか(id/ラベル か スコープ記法 か)を持ち回る
public enum Durability {
    /// `#id` / 一意ラベル。木が変わっても指し続ける
    case stable
    /// `#container >> .type[n]`。同じ型の兄弟が1つ増減すると別要素を指す
    case indexed
    /// `近傍:方向[型]`(相対セレクタ)。近傍との位置関係が変わると別要素を指す。
    /// 索引形と分けるのは、書けなかった要素を救う最後の候補で、索引形の割合の砦(MCPSelectorDurabilityTests)に混ぜないため
    case relative

    /// 位置に依存する(印と但し書きを付ける)側か
    public var isPositional: Bool { self != .stable }

    /// 一覧に添える印。安定側は無印(印が付くのは注意が要るものだけ、が読みやすい)
    public var mark: String { isPositional ? "~" : "" }

    /// 1つだけ返すとき(ft_tap の戻り値)の但し書き。**id を足せとは命じない**(相手は手を入れられない
    /// アプリのことがある = Apple マップに「id を足せ」と勧めて的外れと指摘された)
    public var caution: String {
        switch self {
        case .stable: return ""
        case .indexed:
            return " — index-based, so it breaks if the number of same-type siblings changes;"
                + " if you can change the app, an id would make it stable"
        case .relative:
            return " — relative to a nearby element, so it breaks if the layout around it changes;"
                + " if you can change the app, an id would make it stable"
        }
    }
}

/// **シナリオにそのまま書けるセレクタ**を1つ決める。書けないときは nil ——
/// 「無い」を黙らず言うのが要点で、ref はセッション限りの番号なのでシナリオには書けない。
///
/// 優先順(B-1・E-1・自己修復の書き戻しで共有。**2つ目の実装を作らない**):
///   1. 画面で一意な `#id` —— いちばん短く、他の画面でも通りやすい
///   2. 画面で一意なラベル —— id を持たない要素でも書ける
///   3. スコープ記法 `#容器 >> .型[n]` —— id を持つ一意な祖先があるときだけ
///   4. それ以外は nil
///
/// **一意性は「今撮った画面の中で」**。他の画面まで保証はできないので、そこは
/// ft_dry_run(SelectorInventory の突き合わせ)と実行に委ねる
public struct SelectorNaming {
    private let idCounts: [String: Int]
    private let labelCounts: [String: Int]
    /// 文の部分でない要素のラベル(画像を除く)。部分がこのラベルを名乗ると、本物を指す
    private let wholeLabels: Set<String>
    /// 「型 × ラベル」の出現数。**候補を組む前のゲート**で、これが 1 のときだけ
    /// `.型&&ラベル` を試す —— 数え上げは木1周(O(N))で済むのに対し、候補の検証は
    /// `matchDetailed` + `resolvedCandidates` の2周を候補ごとに払う。
    /// 入れ忘れると注記1本の生成が実アプリ画面で 29ms → 116ms になる(実測)
    private let typeLabelCounts: [String: Int]

    public init(_ snapshot: SnapshotResponse) {
        var ids: [String: Int] = [:]
        var labels: [String: Int] = [:]
        var typeLabels: [String: Int] = [:]
        // 解決側と同じく、ほかに同じラベルの要素があれば文の部分を数えない(`LocatorResolver.droppingSentenceParts`)
        var partLabels: [String: Int] = [:], partTypeLabels: [String: Int] = [:]
        for e in snapshot.elements {
            if let id = e.identifier, !id.isEmpty { ids[id, default: 0] += 1 }
            let label = SnapshotRenderer.displayText(e.label ?? "")
            if !label.isEmpty, e.sentencePart == true {
                partLabels[label, default: 0] += 1
                partTypeLabels[Self.typeLabelKey(e.type, label), default: 0] += 1
            } else if !label.isEmpty {
                // 素のラベルは画像に当たらない(DR-270)ので、素の形の一意性にも画像を数えない(数えると文字に `.staticText&&…` を勧め続ける)
                if e.type != LocatorResolver.imageType { labels[label, default: 0] += 1 }
                typeLabels[Self.typeLabelKey(e.type, label), default: 0] += 1
            }
        }
        idCounts = ids
        wholeLabels = Set(labels.keys)
        labelCounts = labels.merging(partLabels) { whole, _ in whole }
        typeLabelCounts = typeLabels.merging(partTypeLabels) { whole, _ in whole }
    }

    /// 型名とラベルの区切りは**要素の文字に現れない値**を使う(型名に混ざると別の組を
    /// 同一視する)
    static func typeLabelKey(_ type: String, _ label: String) -> String {
        "\(type)\u{0}\(label)"
    }

    /// スコープの中でそのラベル(と 型×ラベル)が何件あるか。**スコープを跨いで数えない**
    /// のがここの要点 —— 画面全体では重複するラベルでも、容器の中では一意なことが多い。
    /// 走査は候補を組む直前の1回だけで、`uniqueScopeElement` が nil を返す要素では走らない。
    /// **scope 要素は呼び出し元(candidates)がそのまま渡す** —— id 文字列で受けて
    /// ここで `first(where:)` に掛け直すと、`uniqueScopeElement` が既に歩いた祖先探索を
    /// もう一度 O(N) で歩き直すことになる
    static func labelCountsInScope(_ scope: ElementInfo, of element: ElementInfo,
                                   in snapshot: SnapshotResponse,
                                   label: String) -> (plain: Int, typed: Int) {
        let named = LocatorResolver.scopeDescendants(of: scope, in: snapshot.elements)
            .filter { SnapshotRenderer.displayText($0.label ?? "") == label }
        return (LocatorResolver.droppingSentenceParts(named.filter { $0.type != LocatorResolver.imageType }).count,
                LocatorResolver.droppingSentenceParts(named.filter { $0.type == element.type }).count)
    }

    /// ラベルを素で書くと記法として読まれてしまう形か。`=` 逃がしはこのときだけ足す ——
    /// 常に両方を候補に入れると、**当たる方が先に通るので結果は同じなのに検証を2倍払う**
    /// 判定は2種類ある。**片方だけでは足りない**:
    /// ① 意味が変わる形(`#`/`.` 始まり・演算子)—— 往復はするが別のフィルタとして読まれる
    /// ② 綴りが往復しない形(前後の空白など)—— 意味は同じだが印字とコードが食い違う
    ///    (実測: `and-place_expanded` にラベルが空白2文字だけの要素がある)
    public static func needsEscaping(_ label: String) -> Bool {
        guard let first = label.first else { return false }
        if "#.=!*".contains(first) { return true }
        // 先頭と同じ理由で末尾の `*` も見る: `startsWith` 記法として往復してしまい
        // (`FTSelector.parse("Save*")` → serialize が同じ文字列を返す)、②の綴り往復チェックを
        // すり抜ける。だが実際の意味は「startsWith("Save")」で「完全一致 "Save*"」ではない
        if label.hasSuffix("*") { return true }
        if ["&&", ">>", "||", "[", "]", "(", ")", "|"].contains(where: label.contains) {
            return true
        }
        // **`asWritten` は使わない**: あれは空になったとき元の文字列へ落とすので、
        // 「空へ潰れる = いちばん往復しない形」を素通りさせる(実測: ラベルが
        // `" · "` や空白だけの要素)。ここは素の往復をそのまま見る
        let parsed = FTSelector.parse(label)
        return FTSelector.serialize(primary: parsed.primary, fallbacks: parsed.fallbacks) != label
    }

    /// **勧める前に自分で引いてみる**(実アプリ 18 枚へ当てて発覚): 候補を
    /// 組み立てただけでは書けているか分からない —— ラベルを `"…"` で囲んで出していた版は
    /// 引用符ごと literal になって**1件も当たらなかった**。記法の綴じ(先頭が `#`/`.`、
    /// `>>` や `||` を含む等)は場合分けで潰しきれないので、DSL 本体で解決して
    /// **当人が返ることを確かめてから**返す
    public func selector(for element: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        graded(for: element, in: snapshot)?.selector
    }

    /// `graded(for:in:)` のメモ化。**キーは ref**——この SelectorNaming は init に渡した
    /// 1つの snapshot に閉じている前提なので ref だけで一意に定まる(呼び出し規約:
    /// graded(for:in:) に渡す snapshot は必ず init と同じ木。既存の呼び出し元は全てこの
    /// 規約を守っている——別の木を渡すと ref が衝突し別要素の答えを返す)。
    /// class にして struct 自体は値型のまま(let で受けられる)保つ——`mutating` にすると
    /// 既存の `let naming = SelectorNaming(...)` 呼び出し元が軒並みコンパイルエラーになる
    private final class GradedCache {
        var storage: [Int: (selector: String, durability: Durability)?] = [:]
        /// テスト用: 実際に計算した回数(キャッシュヒットは数えない)
        var computeCount = 0
    }
    private let gradedCache = GradedCache()

    /// `relativeAlternative` のメモ化(キーは ref。値 nil = 計算済みで無し)
    private final class AlternativeCache { var storage: [Int: String?] = [:] }
    private let alternativeCache = AlternativeCache()

    /// `anchorName` のメモ化(キーは ref。値 nil = 基準にできない)。`relativeCandidates` は対象ごとに木の全要素へ
    /// `anchorName` を引くので、外すと書けない要素の多い画面で O(N²) の `displayText` になる。
    /// 答えは要素と init の数え上げだけで決まる(文脈の足切りは呼び元の guard。木の前提は `GradedCache`)
    private final class AnchorNameCache {
        var storage: [Int: String?] = [:]
        /// テスト用: 実際に計算した回数(キャッシュヒットは数えない)
        var computeCount = 0
    }
    private let anchorNameCache = AnchorNameCache()

    /// テスト用: このインスタンスで anchorName が実際に計算された回数
    public var anchorNameComputeCount: Int { anchorNameCache.computeCount }

    /// 最良の形が索引形(`.indexed`)の要素にだけ、位置の並びに依存しない相対形
    /// (`一意な近傍:方向[型]`)を返す。**`graded` の優先順は変えない**(ft_draft_scenario 等も使う)——
    /// 曖昧ラベル・重複 id の注記だけが索引形の前に出す。実測: Google マップの検索候補
    /// (同名の行が住所行だけで区別できる)で索引形しか出ず、読み手が「Enter で先頭」へ逃げて別の駅を選んだ。
    /// 検証は `holds` と同じ(`picksOnlyOne`で当人が返る)・基準の数は `relativeAnchorLimit` で頭打ち。
    /// 索引形でない要素は検証も払わず nil
    public func relativeAlternative(for element: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        if let cached = alternativeCache.storage[element.ref] { return cached }
        var found: String?
        if graded(for: element, in: snapshot)?.durability == .indexed {
            let row = Set(Self.ownRow(of: element, in: snapshot.elements).map(\.ref))
            found = relativeCandidates(for: element, in: snapshot, anchorRefs: row)
                .first { Self.picksOnlyOne(element, with: $0, in: snapshot) }
        }
        alternativeCache.storage[element.ref] = .some(found)
        return found
    }

    /// 対象「自身の行」の要素(木の pre-order + depth で決める。閾値なし)。行 = 対象の祖先(自身を含む)のうち、
    /// 同じラベル/同じ id を持つ**別の項目**(対象の祖先でも子孫でもない一致)を部分木に含まない、いちばん上のもの。
    /// 遠くの部品(ツールバー等)を基準にした相対形は、並び順に頼る索引形と変わらないので基準をここに限る
    static func ownRow(of element: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return [] }
        // ラベルも id も無い要素は**型**を素性にする(素性が無いと「別の項目」を見分けられず根まで上る。
        // 自分の中だけに絞ると、行の隣の文字を基準にした `通知:rightSwitch` の形まで消える)
        let identified = !(element.label ?? "").isEmpty || !(element.identifier ?? "").isEmpty
        func sameIdentity(_ other: ElementInfo) -> Bool {
            if !identified { return other.type == element.type }
            if let label = element.label, !label.isEmpty, other.label == label { return true }
            if let id = element.identifier, !id.isEmpty, other.identifier == id { return true }
            return false
        }
        var lineage: [ElementInfo] = [element]   // 自身から上へ
        var depth = element.depth
        for candidate in elements[..<index].reversed() where candidate.depth < depth {
            lineage.append(candidate)
            depth = candidate.depth
        }
        let lineageRefs = Set(lineage.map(\.ref))
        let own = Set(LocatorResolver.descendants(of: element, in: elements).map(\.ref)).union(lineageRefs)
        var row = element
        for ancestor in lineage {
            let subtree = LocatorResolver.descendants(of: ancestor, in: elements)
            if subtree.contains(where: { sameIdentity($0) && !own.contains($0.ref) }) { break }
            row = ancestor
        }
        return LocatorResolver.descendants(of: row, in: elements)
    }

    /// テスト用: このインスタンスで graded が実際に計算された回数
    public var gradedComputeCount: Int { gradedCache.computeCount }

    /// セレクタと**その耐久性**。「書ける」と「壊れにくい」は別物で、同じ一覧に混ぜると
    /// 生成器は先頭を採るだけになる。`#id` と一意ラベルは木が変わっても
    /// 指し続けるが、`#container >> .type[n]` の `[n]` は**同じ型の兄弟が1つ増減しただけで
    /// 別要素を指す**ので、シナリオに書くと静かに壊れる。
    /// **同じ要素は木の中で1回しか採番しない**: 曖昧ラベルと重複 id の両方の
    /// 群に出る要素(実測: `#TitleLabel` ×3 と `"経路"` ×3 が要素を共有)を、呼び出し元が
    /// 同じインスタンスを使い回せば二重に検証しない
    public func graded(for element: ElementInfo,
                       in snapshot: SnapshotResponse) -> (selector: String, durability: Durability)? {
        if let cached = gradedCache.storage[element.ref] { return cached }
        gradedCache.computeCount += 1
        let result = computeGraded(for: element, in: snapshot)
        gradedCache.storage[element.ref] = result
        return result
    }

    private func computeGraded(for element: ElementInfo,
                in snapshot: SnapshotResponse) -> (selector: String, durability: Durability)? {
        // **検査は耐久性で選ぶ**: `.stable` は「位置に依存しない」という意味なので、
        // 候補が2件以上あってはならない(先頭一致で通してしまうと、群の1件目にだけ
        // 嘘の助言が出る)。`.indexed` は添字で1つに絞る式なので `picksExactly` が正しい
        // —— `resolvedCandidates` は添字を適用する前の列で、必ず複数になる
        func holds(_ selector: String, _ durability: Durability) -> Bool {
            durability == .indexed
                ? Self.picksExactly(element, with: selector, in: snapshot)
                : Self.picksOnlyOne(element, with: selector, in: snapshot)
        }
        for candidate in candidates(for: element, in: snapshot)
        where holds(candidate.selector, candidate.durability) {
            // **勧める形と書かれる形を揃える**: 下書きは locator を
            // `FTSelector.serialize` で書き戻す(エスケープ等の綴りが揃う)。勧めた文字列をそのまま出すと
            // 注記とコードの綴りが食い違い、1箇所で決める意味が無くなる
            let written = Self.asWritten(candidate.selector)
            let agreed = holds(written, candidate.durability)
            return (agreed ? written : candidate.selector, candidate.durability)
        }
        return nil
    }

    /// 優先順に並べた候補(採否は graded(for:in:) が実際に引いて決める)。
    /// **耐久性は候補の出所で決める** —— 綴りを見ても分からない(Durability のコメント参照)
    private func candidates(for element: ElementInfo,
                            in snapshot: SnapshotResponse)
        -> [(selector: String, durability: Durability)] {
        var out: [(selector: String, durability: Durability)] = []
        // 番号入りの id(`looksNumbered`)はラベル系の stable 候補より後ろへ回す(DR-271)。ラベルが使えない要素は id が残る
        var idCandidate: (selector: String, durability: Durability)?
        if let id = element.identifier, Self.isWritableIdentifier(id), idCounts[id] == 1 {
            idCandidate = ("#\(id)", .stable)
        }
        let idDeferred = idCandidate != nil && Self.looksNumbered(element.identifier ?? "")
        if let idCandidate, !idDeferred { out.append(idCandidate) }
        // **切り詰め表示になるラベルは候補にしない**: 40字超は一覧に "…" 付きで出るので、
        // 読み手が写した完全一致は必ず外れる(SnapshotRenderer.truncatedLabelNote と同じ理由)。
        // **改行を空白へ畳んでから使う**: 改行入り a11y ラベル(実測: Safari の
        // 広告リンク)を素で勧めると Swift の1行文字列リテラルに書けない。畳んだ文字列は
        // `.selector` 照合(空白を種類問わず畳んで比較)で元のラベルに一致し続けるので安全
        let label = SnapshotRenderer.displayText(element.label ?? "")
        // 空白だけ・見えない文字だけのラベルは書けない(セレクタの空は検査が断り、一致もしない = TextNormalization.isBlank)
        let writableLabel = !TextNormalization.isBlank(label) && label.count <= SnapshotRenderer.labelDisplayLimit
        // **素の形を先に置く**(順序を入れ替えない): `asWritten` は逃がしを外した形を返すので、
        // 逃がし形を先に採ると「勧めた文字列」と「下書きに書かれる文字列」が食い違う
        // (実測: ラベル `" ·"` で `= ·` を先に置いたら、注記は `" ·"`・コードは `"·"` になった)。
        // 逃がしは**素で書けない形のときだけ**後ろに足す —— 常に両方入れると、
        // 当たる方が先に通るので結果は同じなのに候補の検証を2倍払う
        let labelForms = Self.needsEscaping(label) ? [label, "=\(label)"] : [label]
        if writableLabel, labelCounts[label] == 1 {
            out += labelForms.map { ($0, .stable) }
        }
        // **ラベルが重複していても、まず絞ってから索引に落とす**(実アプリ監査)。
        // ここが無かった版は「一意な id も一意なラベルも無い」を即 `#容器 >> .型[n]` に
        // 落としていた —— 実測(Google マップの検索候補)では `#typed_suggest_container >>
        // .clickable[3]` しか書けず、**候補の件数が変わると別の駅を選ぶ**。
        // `&&`(AND 合成)と `>>`(スコープ)は DSL の記法にあり、どちらも位置に依存しない。
        // **既存の提案は動かさない** —— 上の `#id` / 一意ラベルより後、索引形より前に置く
        // **数え上げで足切りしてから検証する**: 候補1つの検証は木2周(`matchDetailed` と
        // `resolvedCandidates`)で、当たらない候補まで並べると注記の生成が実アプリ画面で
        // 4倍になる(実測して入れ直した)。数え上げは init の1周で済む
        if writableLabel, typeLabelCounts[Self.typeLabelKey(element.type, label)] == 1 {
            out += labelForms.map { (".\(element.type)&&\($0)", .stable) }
        }
        // 祖先の walk は1回だけ払い、得た scope 要素をラベル系候補と indexed 候補の
        // 両方へ使い回す(public な `uniqueScopeID`/`scopedSelector` は他ファイル・テストが
        // 呼ぶのでシグネチャ不変)
        let scopeElement = Self.uniqueScopeElement(for: element, in: snapshot, idCounts: idCounts)
        if writableLabel, let scopeElement, let scope = scopeElement.identifier {
            let inScope = Self.labelCountsInScope(scopeElement, of: element, in: snapshot, label: label)
            if inScope.plain == 1 {
                out += labelForms.map { ("#\(scope) >> \($0)", .stable) }
            }
            if inScope.typed == 1 {
                out += labelForms.map { ("#\(scope) >> .\(element.type)&&\($0)", .stable) }
            }
        }
        if let idCandidate, idDeferred { out.append(idCandidate) }
        // **長すぎるラベルは「書けない」ではなく「部分一致でなら書ける」**。
        // ここが無い版は、40字超のラベルしか手掛かりが無い要素を**一足飛びに索引形へ落として**
        // いた(索引形すら作れなければ「安定セレクタが無い」)。実際には木に印字されている
        // 先頭部分で `*断片*` が書け、しかも**位置に依存しない** = 索引形より強い。
        // 断片は注記(`truncatedLabelNote`)と**同じ切り出し規則**を通す ——
        // 勧める断片が2つの経路で食い違うと、読み手はどちらが正しいか判断できない。
        // 長さは**木が印字する範囲(labelDisplayLimit)**に限る: それより先は読み手が
        // 出力から確かめられないので、当たっても根拠を見せられない。
        // 一意でなければ `picksOnlyOne` が落として索引形へ進むだけ
        // **絞り方は完全一致ラベルと同じ梯子を辿る**(素 → 型 → スコープ → スコープ+型)。
        // 素だけだと、行そのものと中の staticText が同じ文言を持つ形(実測:
        // ios-place_guides_scrolled の `#PlaceCollectionCell`)で必ず2件に当たり、
        // **長ラベルの行がひとつも救えない**
        if !writableLabel, !TextNormalization.isBlank(label) {
            let fragment = SnapshotRenderer.partialMatchFragment(
                String(label.prefix(SnapshotRenderer.labelDisplayLimit)))
            if !fragment.isEmpty {
                let contains = "*\(fragment)*"
                out.append((contains, .stable))
                out.append((".\(element.type)&&\(contains)", .stable))
                if let scopeElement, let scope = scopeElement.identifier {
                    out.append(("#\(scope) >> \(contains)", .stable))
                    out.append(("#\(scope) >> .\(element.type)&&\(contains)", .stable))
                }
            }
        }
        // indexed は最後の砦なので writableLabel を問わず試す
        if let scopeElement,
           let indexed = Self.scopedSelector(scope: scopeElement, for: element, in: snapshot) {
            out.append((indexed, .indexed))
        }
        // **最後の砦**: 一意に書けない要素へ、近くの一意な要素からの相対セレクタを足す。
        // 既存の候補より後ろに置く = これまで書けた要素の提案は動かさない(書けなかった要素だけが救われる)
        if !(element.identifier.map { Self.isWritableIdentifier($0) && idCounts[$0] == 1 } ?? false) {
            out += relativeCandidates(for: element, in: snapshot).map { ($0, .relative) }
        }
        return out
    }

    /// 相対セレクタで試す基準(アンカー)の数の上限。単位は個。**近い順**に試し、尽きたら書けない扱い
    /// (nil)に倒す。根拠: 候補1つの検証は `matchDetailed` 1周で、全アンカーを試すと
    /// 書けない要素の多い画面(id の無い画面)で O(N²) の検証になる。近いアンカーで当たらなければ
    /// 遠いアンカーは別の要素を先に掴むことが多い(最寄りを採る規則のため)
    static let relativeAnchorLimit = 3

    /// `一意な近傍:方向[型]`。基準は**自分より先に一意に名指しできる**要素(`#id` か一意なラベル)で、
    /// 記法は `FTSelector` の相対セレクタ(`通知:rightSwitch`)。採否は呼び元の `holds` が
    /// parse → 解決で当人が返ることを確かめて決める。耐久性は `.relative`
    /// - anchorRefs: 基準をこの集合に限る(`relativeAlternative` 用 = 対象自身の行。nil = 制限なし)。
    ///   対象を包む要素は基準にしない(容器を基準にした形は中身が並び順のままで、索引形の代わりにならない)
    private func relativeCandidates(for element: ElementInfo,
                                    in snapshot: SnapshotResponse,
                                    anchorRefs: Set<Int>? = nil) -> [String] {
        guard element.frame.width > 0, element.frame.height > 0 else { return [] }
        var anchors: [(name: String, element: ElementInfo, distance: Double)] = []
        // キーボードの範囲の要素は錨にしない(id が inputView 等でない部品も = キーボードを閉じると消えて壊れる)。
        // 隠れたキーボード(画面外の矩形)は resolve が「無し」に倒す
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                 screen: snapshot.screen)
        for other in snapshot.elements where other.ref != element.ref {
            guard other.frame.width > 0, other.frame.height > 0,
                  !keyboard.isKeyboardChrome(other),
                  anchorRefs.map({ $0.contains(other.ref)
                      && !TapTargetGeometry.contains(other.frame, element.frame) }) ?? true,
                  let name = anchorName(for: other) else { continue }
            let dx = other.frame.centerX - element.frame.centerX
            let dy = other.frame.centerY - element.frame.centerY
            anchors.append((name, other, dx * dx + dy * dy))
        }
        anchors.sort { $0.distance < $1.distance }
        let typeShorthand = FTSelector.relativeTypes.first { $0.type == element.type }?.suffix
        var out: [String] = []
        for anchor in anchors.prefix(Self.relativeAnchorLimit) {
            for (name, direction) in FTSelector.directions
            where !LocatorResolver.directionalCandidates([element], anchor: anchor.element,
                                                         direction: direction, inWebPage: false).isEmpty {  // 有無だけを見る(並びに効かない)
                let step = typeShorthand.map { ":\(name)\($0)" } ?? ":\(name)(.\(element.type))"
                out.append(anchor.name + step)
            }
        }
        return out
    }

    /// アンカーに使える**一意な名指し**(`#id` か素のラベル)。`:` を含むものは相対記法の区切りと
    /// 混ざるので使わない
    private func anchorName(for element: ElementInfo) -> String? {
        if let cached = anchorNameCache.storage[element.ref] { return cached }
        anchorNameCache.computeCount += 1
        let name = computeAnchorName(for: element)
        anchorNameCache.storage[element.ref] = .some(name)
        return name
    }

    private func computeAnchorName(for element: ElementInfo) -> String? {
        // キーボードの部品はキーボードが引っ込めば消える = 錨にすると、キーボードを出していた画面でだけ通るセレクタになる
        if let id = element.identifier, TapTargetGeometry.keyboardChromeIdentifiers.contains(id) { return nil }
        if let id = element.identifier, Self.isWritableIdentifier(id), idCounts[id] == 1, !id.contains(":") {
            return "#\(id)"
        }
        let label = SnapshotRenderer.displayText(element.label ?? "")
        guard !label.isEmpty, label.count <= SnapshotRenderer.labelDisplayLimit,
              !label.contains(":"), !Self.needsEscaping(label) else { return nil }
        // 画像は素のラベルで指せない(DR-270。同じラベルの文字が1つあると、その文字を名指すことになる)ので、
        // 型込みで1つに決まるときだけ `<.image&&ラベル>` で囲んで基準にする(囲みは基準の範囲を区切る記法 = FTSelector)
        if element.type == LocatorResolver.imageType {
            return typeLabelCounts[Self.typeLabelKey(element.type, label)] == 1 ? "<.image&&\(label)>" : nil
        }
        if element.sentencePart == true, wholeLabels.contains(label) { return nil }
        return labelCounts[label] == 1 ? label : nil
    }
}

public extension SelectorNaming {

    /// このセレクタが**その要素ただ1つ**を選ぶか。判定は DSL 本体(`matchDetailed`)に委ねる ——
    /// `resolvedCandidates` は `[n]` を適用する前の候補列なので、ここで使うと
    /// 添字付きのスコープ記法を「曖昧」と誤判定する。
    /// フォールバック(`a||b`)を含む式は「1つを選ぶ」と言えないので採らない
    static func picksExactly(_ element: ElementInfo, with selector: String,
                             in snapshot: SnapshotResponse) -> Bool {
        let parsed = FTSelector.parse(selector)
        guard parsed.fallbacks.isEmpty else { return false }
        return LocatorResolver.matchDetailed(parsed.primary,
                                          elements: snapshot.elements, screen: snapshot.screen)?.0.ref == element.ref
    }

    /// **その要素**を選び、かつ**候補が1件しかない**か。`picksExactly` は `matchDetailed` の
    /// 先頭一致を見るだけなので、**曖昧な式でも先頭の要素に対しては true を返す** ——
    /// 添字なしの式(`.型&&ラベル` など)をそれだけで採ると、群の1件目にだけ
    /// 「一意に指せる」と嘘の助言を出す(`MCPWritableSelectorTests` が捕まえた)。
    /// **`[n]` を含む式には使わない**: `resolvedCandidates` は添字を適用する前の候補列なので、
    /// 添字付きのスコープ記法を「曖昧」と誤判定する(`picksExactly` のコメント参照)
    public static func picksOnlyOne(_ element: ElementInfo, with selector: String,
                             in snapshot: SnapshotResponse) -> Bool {
        guard picksExactly(element, with: selector, in: snapshot) else { return false }
        let parsed = FTSelector.parse(selector)
        return LocatorResolver.resolvedCandidates(parsed.primary, elements: snapshot.elements, screen: snapshot.screen)?.count == 1
    }

    /// id が「データで変わる番号」を持つ形か(`_` `-` `.` で区切られた数字だけの節。`row_25` `item-3` `slot_07`)。
    /// DR-271: ツールは番号がデータで変わるかを知れない(材料は形だけ)ので、形で一律に画面の文字を先に勧める。
    /// 英字と数字が地続きの `v2` `btn_2fa` `h1title` は節ではないので false。**判定はここの1箇所**
    static func looksNumbered(_ id: String) -> Bool {
        id.range(of: "(^|[_.\\-])[0-9]+($|[_.\\-])", options: .regularExpression) != nil
    }

    /// 要素自身のラベルが使えないとき、**中の文字**で指す形(`tap("商品名")`)。文字は要素の枠の内側なので、押す所は要素の中。
    /// 候補: 文字の型の子孫で、枠が要素の枠に収まり、ラベルが書けて画面で一意(文字を指して当人が1件だけ返る)もの。
    /// **除くもの**: 入力欄など押せる型の文字(`BridgeSnapshotThinning.operableTypes`)と、中の別の押せる要素(ボタン等)の
    /// 内側の文字 —— どちらも指すと要素ではなくその部品を押す。
    /// 選ぶ順: 数字を含まない文字が先(価格・件数はデータで変わる = DR-271 が番号入りの id を避けたのと同じ理由)→
    /// ラベルが長い順 → 木の順。要素自身が文字・該当なしは nil。
    /// **使ってよいのは「押す」手だけ** —— 自己修復の書き戻し(同じ要素を指し続ける)・入力・値の検査には使わない
    public func innerTextAlternative(for element: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        guard !OcclusionEligibility.isTextType(element.type) else { return nil }
        var best: (label: String, text: ElementInfo, hasDigit: Bool)?
        // 中の別の押せる要素の深さ(その内側の子孫は候補にしない)。木は深さ優先の順なので、深さが戻ったら抜けた
        var insideOperableDepth: Int?
        for child in LocatorResolver.descendants(of: element, in: snapshot.elements) {
            if let depth = insideOperableDepth, child.depth <= depth { insideOperableDepth = nil }
            if insideOperableDepth != nil { continue }
            if BridgeSnapshotThinning.operableTypes.contains(child.type) {
                insideOperableDepth = child.depth
                continue
            }
            guard OcclusionEligibility.isTextType(child.type) else { continue }
            let label = SnapshotRenderer.displayText(child.label ?? "")
            guard !TextNormalization.isBlank(label), label.count <= SnapshotRenderer.labelDisplayLimit,
                  labelCounts[label] == 1,
                  element.frame.contains(child.frame) else { continue }
            // 十進の数字だけ(全角を含む)。`isNumber` は漢数字(一・十・万)も数え、「一覧」「万年筆」まで後回しになる
            let hasDigit = label.unicodeScalars.contains { $0.properties.numericType == .decimal }
            if let current = best {
                let better = current.hasDigit != hasDigit ? !hasDigit : label.count > current.label.count
                guard better else { continue }
            }
            best = (label, child, hasDigit)
        }
        guard let best else { return nil }
        let forms = Self.needsEscaping(best.label) ? [best.label, "=\(best.label)"] : [best.label]
        return forms.first { Self.picksOnlyOne(best.text, with: $0, in: snapshot) }.map(Self.asWritten)
    }

    /// `graded` の結果が番号入りの `#id`・位置に依る形(索引形 `#list >> .cell[3]`・相対セレクタ)・無しのとき、
    /// 中の文字へ置き換えた形(`innerTextAlternative`)。位置に依る形は件数・並びが変わると黙って別の行を押すが、
    /// 中の文字はデータが変わると「見つからない」で止まる(DR-271)。
    /// 置き換えが同じ操作になる呼び手(タップ系の推奨・下書き)だけが使う。自己修復の書き戻しは `graded` のまま
    public func gradedPreferringInnerText(for element: ElementInfo, in snapshot: SnapshotResponse)
        -> (selector: String, durability: Durability)? {
        let best = graded(for: element, in: snapshot)
        let replaceable = best.map {
            $0.durability.isPositional
                || ($0.durability == .stable && $0.selector.hasPrefix("#") && !$0.selector.contains(" >> ")
                    && Self.looksNumbered(String($0.selector.dropFirst())))
        } ?? true
        guard replaceable, let inner = innerTextAlternative(for: element, in: snapshot) else { return best }
        return (inner, .stable)
    }

    /// セレクタに書いてよい id か。**メモリアドレス入りの id は書かない** —— `IOSChromeViewController<0x808a60000>` の
    /// ように起動のたびに変わる値で、シナリオに書いた瞬間に壊れる(実測: Apple の Chrome 系 UI)。
    /// アドレスとみなすのは `0x` + 16進9桁以上: 64 ビットの heap アドレスは 4GB を超えるので9桁以上で印字される。
    /// 8桁以下(`0xFF336699` のような色の値)は外さない
    static func isWritableIdentifier(_ id: String) -> Bool {
        !id.isEmpty && id.range(of: "0x[0-9a-fA-F]{9,}", options: .regularExpression) == nil
    }

    /// 画面内の id 出現回数。**uniqueScopeID とページャ案内(pagerScrollFrameHint)が共有する
    /// 唯一の数え方** —— 別々に書くと「一意」の定義がずれる
    static func idCounts(in snapshot: SnapshotResponse) -> [String: Int] {
        var counts: [String: Int] = [:]
        for e in snapshot.elements {
            guard let id = e.identifier, !id.isEmpty else { continue }
            counts[id, default: 0] += 1
        }
        return counts
    }

    /// `uniqueScopeID` / `scopedSelector` が共有する探索本体。**要素そのものを返す**のは
    /// `scopedSelector` 側の `snapshot.elements.first(where:)` 再検索(2つ目の O(N))を
    /// 無くすため —— 見つけた祖先を id 経由で index-of-id 検索し直す必要が無くなる。
    /// `idCounts` を呼び出し元(`SelectorNaming`)から受け取れるときは渡す ——
    /// 渡さなければその場で数え直す(2引数のみの外部呼び出しと出力互換)
    private static func uniqueScopeElement(for element: ElementInfo, in snapshot: SnapshotResponse,
                                           idCounts precomputed: [String: Int]? = nil) -> ElementInfo? {
        let counts = precomputed ?? idCounts(in: snapshot)
        return TapTargetGeometry.ancestors(of: element, in: snapshot.elements)
            .first { ancestor in
                guard let id = ancestor.identifier, isWritableIdentifier(id), counts[id] == 1,
                      ancestor.frame.width > 0, ancestor.frame.height > 0 else { return false }
                return TapTargetGeometry.contains(ancestor.frame, element.frame)
            }
    }

    /// スコープに使える最も近い祖先の id。**条件は3つ**: ① id を持つ祖先が居る
    /// ② **その id が画面で一意**(重複していると `#recycler_view` のように4つある画面で
    /// 別の容器を掴む) ③ **その祖先の frame が対象を包含する**。`TapTargetGeometry.ancestors` は
    /// preorder+depth だけから祖先を再構成し frame も親ポインタも見ないので、木が間引かれると
    /// 実際の親より手前に並ぶ叔父を祖先と誤認しうる(実測: Google マップの時刻ピッカーで、
    /// 分の入力欄の祖先として無関係な `#divider`(「:」1文字)が選ばれた)。
    /// `#容器 >> …` を組む者はすべてここを通す —— スコープの規則を2箇所に持つと、
    /// `.型[n]` 版とラベル版で別の容器を指しはじめる。
    /// `idCounts:` は `SelectorNaming` が保持済みの数え上げを渡すための省略可能引数
    /// (省略時はその場で数え直す。graded 1要素あたり最大2回この経路が呼ばれるため、
    /// 2回目以降の再計算を避けたい呼び出し元だけが渡す)
    static func uniqueScopeID(for element: ElementInfo, in snapshot: SnapshotResponse,
                              idCounts precomputed: [String: Int]? = nil) -> String? {
        uniqueScopeElement(for: element, in: snapshot, idCounts: precomputed)?.identifier
    }

    /// `#container >> .type[n]` を組み立てる。**書けないときは nil**(嘘の助言を出さない)。
    ///
    /// 条件は `uniqueScopeElement` に委ねる(id の一意性・frame の包含)。
    /// 添字はスコープ内・同じ型の中での順番で、記法は **1 オリジン**(FlowLocator.index の規約)。
    /// `idCounts:` は `uniqueScopeID` と同じ省略可能引数(意味・省略時の挙動も同じ)
    static func scopedSelector(for element: ElementInfo, in snapshot: SnapshotResponse,
                               idCounts precomputed: [String: Int]? = nil) -> String? {
        guard let scope = uniqueScopeElement(for: element, in: snapshot, idCounts: precomputed)
        else { return nil }
        return scopedSelector(scope: scope, for: element, in: snapshot)
    }

    /// scope 解決済みの呼び手用(`SelectorNaming.candidates` が walk を1回で済ませる入口)。
    /// 組み立てはここだけに置く —— 2箇所に持つと添字規則がズレて別の要素を指しはじめる
    static func scopedSelector(scope: ElementInfo, for element: ElementInfo,
                               in snapshot: SnapshotResponse) -> String? {
        guard let scopeID = scope.identifier else { return nil }
        let siblings = LocatorResolver.droppingSentenceParts(LocatorResolver.scopeDescendants(of: scope, in: snapshot.elements)
            .filter { $0.type == element.type })
        guard let position = siblings.firstIndex(where: { $0.ref == element.ref }) else { return nil }
        return "#\(scopeID) >> .\(element.type)[\(position + 1)]"
    }

    /// 下書き・注記に書かれる形。`FTSelector` を通して往復させ、**ScenarioCodeGen が出す綴りに
    /// 揃える**(あちらも `serialize` で書き戻すので、ここを通せば注記とコードが必ず一致する)
    static func asWritten(_ selector: String) -> String {
        let parsed = FTSelector.parse(selector)
        let serialized = FTSelector.serialize(primary: parsed.primary, fallbacks: parsed.fallbacks)
        return serialized.isEmpty ? selector : serialized
    }
}
