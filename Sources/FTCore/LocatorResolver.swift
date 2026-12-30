// LocatorResolver.swift
// ロケータ解決(決定的)とテキスト照合・候補ヒント。純粋な判定関数だけを持つ(instance 状態は StepExecutor.swift)

import Foundation

public enum LocatorResolver {

    // MARK: - ロケータ解決(決定的)

    /// label の一致品質。exact=完全一致、substring=部分一致(contains)。
    /// ハイブリッドで「primary の substring 解決」を「fallback の exact 解決」で上書きする判定に使う。
    /// id / type+index による一致は exact 扱い。
    public enum MatchQuality { case exact, substring }

    /// 戻り値: (要素, 使用したフォールバック)。プライマリで解決した場合フォールバックは nil
    /// strictForAssert: id も label もない(type+index のみの)フォールバックを、`FlowStep.skipsTypeOnlyAlternatives` のステップでだけ除外する
    public static func resolve(step: FlowStep, in snapshot: SnapshotResponse,
                               strictForAssert: Bool = false, tree: [ElementInfo]? = nil) -> (ElementInfo, FlowLocator?)? {
        resolveDetailed(step: step, in: snapshot, strictForAssert: strictForAssert, tree: tree)
            .map { ($0.element, $0.usedFallback) }
    }

    /// resolve に label 一致品質(quality)を添えた版。ハイブリッドの誤検知抑止に使う。
    public static func resolveDetailed(step: FlowStep, in snapshot: SnapshotResponse,
                                       strictForAssert: Bool = false, tree: [ElementInfo]? = nil)
        -> (element: ElementInfo, usedFallback: FlowLocator?, quality: MatchQuality)? {
        var chain: [(FlowLocator, isPrimary: Bool)] = []
        if let locator = step.locator { chain.append((locator, true)) }
        for fallback in step.fallbacks ?? [] {
            if strictForAssert, step.skipsTypeOnlyAlternatives, fallback.isWeakForAssert { continue }
            chain.append((fallback, false))
        }

        // **ステップの実効値を解決経路へ流す**(execute の入口で畳んである。nil = 既定 on)
        let inferring = step.containerInference ?? ContainerGeometry.containerInferenceEnabled
        // 文の一部しか当たらない節は、後ろの節に本物の一致があればそちらへ譲る。番号の無い型だけの節には譲らない(無関係な先頭のボタンを押す)
        var partOnly: (element: ElementInfo, usedFallback: FlowLocator?, quality: MatchQuality)?
        for (locator, isPrimary) in chain where partOnly == nil || locator.index != nil || !locator.isWeakForAssert {
            if let (matched, quality) = matchDetailed(locator, elements: snapshot.elements, screen: snapshot.screen, inferring: inferring, tree: tree) {
                let control = locator.label != nil && usesControl(step, from: matched) ? controlNamed(by: matched, in: snapshot.elements) : nil
                let element = control ?? (pressesInside(step) ? pressableInside(matched, in: snapshot.elements) : nil) ?? matched
                let answer = (element, isPrimary ? nil : locator, quality)
                guard element.sentencePart == true else { return answer }
                partOnly = partOnly ?? answer
            }
        }
        return partOnly
    }

    public static func match(_ locator: FlowLocator, in snapshot: SnapshotResponse) -> ElementInfo? {
        matchDetailed(locator, in: snapshot)?.0
    }

    public static func matchDetailed(_ locator: FlowLocator, in snapshot: SnapshotResponse,
                                     inferring: Bool = ContainerGeometry.containerInferenceEnabled)
        -> (ElementInfo, MatchQuality)? {
        matchDetailed(locator, elements: snapshot.elements, screen: snapshot.screen, inferring: inferring)
    }

    /// ロケータに一致する要素を 1 つ選ぶ。選択規則:
    /// 属性フィルタ(全て AND)で絞る → `[n]` 番目を採る → 相対ステップがあれば順に辿る。
    /// 相対セレクタ(`通知:rightSwitch`)では属性フィルタが**対象ではなく基準**を指す。
    public static func matchDetailed(_ locator: FlowLocator, elements: [ElementInfo],
                                     screen: FTRect? = nil,
                                     inferring: Bool = ContainerGeometry.containerInferenceEnabled,
                                     tree: [ElementInfo]? = nil)
        -> (ElementInfo, MatchQuality)? {
        guard let matches = candidates(locator, elements: elements, screen: screen, inferring: inferring, tree: tree),
              !matches.isEmpty else {
            return nil
        }
        let choices = Self.choices(matches, for: locator, in: elements)
        let index = locator.index ?? 0
        guard index < choices.count else { return nil }
        var current = choices[index]
        let baseQuality = Self.quality(of: current, for: locator)
        guard let steps = locator.relative, !steps.isEmpty else { return (current, baseQuality) }
        // 相対ステップの候補もスコープの中から採る(節の中は全部同じ pool で解決する)
        guard let pool = scopedPool(locator.scope, elements: elements, screen: screen, tree: tree) else { return nil }
        // 品質は**返す要素**の話なので、最後のステップの判定だけが残る
        // (基準や途中のステップを部分一致で書いても、最終的に掴んだ要素の一致品質とは無関係)
        var quality = MatchQuality.exact
        for step in steps {
            guard let next = resolveRelative(step, from: current, pool: pool, elements: elements, screen: screen ?? RelativeUnits.fixedExtent(of: elements), tree: tree ?? elements) else { return nil }
            current = next.element
            quality = next.quality
        }
        return (current, quality)
    }

    /// 一致品質。**記法(部分一致かどうか)ではなく掴んだ要素**で判定する
    /// (`*ログイン*` が "ログインに失敗しました" を掴めば substring、"ログイン" を掴めば exact)。
    /// 読み手はハイブリッドの誤検知抑止(fallback の exact を primary の substring より優先)だけ
    static func quality(of element: ElementInfo, for locator: FlowLocator) -> MatchQuality {
        guard let label = locator.label else { return .exact }
        return element.label == label ? .exact : .substring
    }

    /// 相対ステップ1つ分。フィルタ連鎖は `||` と同じく**候補集合の和**(Shirates 準拠)で、
    /// 節ごとに方向解決するのではなく**全節の候補を合わせてから方向で並べる**
    /// (`:right(.button||.switch)` = 「両者のうち最も近い1つ」。節の順は同着の並びにだけ効く)。
    /// フィルタ省略時は `.widget`(役割が確定した要素だけ = 容器やレイアウトノードを掴まない)
    static func resolveRelative(_ step: FlowRelativeStep, from anchor: ElementInfo,
                                pool: [ElementInfo], elements: [ElementInfo], screen: FTRect?, tree: [ElementInfo]? = nil) -> (element: ElementInfo, quality: MatchQuality)? {
        let tree = tree ?? elements
        let filters = (step.filter?.isEmpty ?? true)
            ? [FlowLocator(type: "widget")] : step.filter!
        // 文字で指した文の一部は、その方向に本物の一致が1つも無いときだけ採る(離れた行の本物を理由に、隣にある部分を「無い」と読まない)
        var (ordered, clauses) = arranged(filters, partsOnly: false, direction: step.direction, from: anchor, pool: pool, elements: elements, screen: screen, tree: tree)
        if ordered.isEmpty {
            (ordered, clauses) = arranged(filters.filter { $0.label != nil || !($0.relative?.isEmpty ?? true) }, partsOnly: true, direction: step.direction, from: anchor, pool: pool, elements: elements, screen: screen, tree: tree)
        }
        // 序数は `:right(2)` が本線。`:right(.button&&[2])` はパースが step.ordinal へ畳むので、
        // ここに残る節ごとの `[n]` は「節で違う値を手書きした」場合だけ = 最初の1つを和集合の序数に使う。
        // 節自身が相対セレクタのときの index は基準の選択で消費済みなので見ない
        let filterIndex = filters.first { ($0.relative?.isEmpty ?? true) && $0.index != nil }?.index
        let ordinal = step.ordinal ?? ((filterIndex ?? 0) + 1)
        guard ordinal >= 1, ordinal <= ordered.count else { return nil }
        let picked = ordered[ordinal - 1]
        // 一致品質は**掴んだ要素を出した節**で判定する(和集合なので節は要素ごとに違う)
        return (picked, quality(of: picked, for: clauses[picked.ref] ?? filters[0]))
    }

    /// 全節の候補の和集合をその方向の近い順に並べた列と、要素(ref)ごとの出した節。
    /// `partsOnly` = 文の一部だけ(基準の文の中にある部分は「隣」ではないので除く)。false なら部分は入れない
    private static func arranged(_ filters: [FlowLocator], partsOnly: Bool, direction: FlowDirection, from anchor: ElementInfo,
                                 pool: [ElementInfo], elements: [ElementInfo], screen: FTRect?, tree: [ElementInfo]) -> (ordered: [ElementInfo], clauses: [Int: FlowLocator]) {
        var union: [ElementInfo] = []
        var clauses: [Int: FlowLocator] = [:]
        let insideAnchor = partsOnly ? Set(scopeDescendants(of: anchor, in: pool).map(\.ref)) : []
        // 基準が文の一部なら、同じ文のほかの部分(次の行)は隣の要素として扱い、基準を包む文は候補にしない
        // (範囲の指定が文そのものを指すと pool に文が入らないので、絞る前の木で見る)
        let (holders, siblings) = anchor.sentencePart == true ? sentenceAround(anchor, in: elements) : ([], [])
        for filter in filters {
            var found = resolvedCandidates(filter, elements: pool, screen: screen, tree: tree) ?? []
            if partsOnly {
                if filter.relative?.isEmpty ?? true {
                    found = candidates(filter, elements: pool, screen: screen, includingSentenceParts: true, tree: tree) ?? []
                    found = visibleUnits(found.filter { $0.sentencePart == true }, for: filter, in: pool)
                }
                found.removeAll { $0.sentencePart != true || insideAnchor.contains($0.ref) || holders.contains($0.ref) }
            } else {
                if !siblings.isEmpty, filter.relative?.isEmpty ?? true {
                    found = candidates(filter, elements: pool, screen: screen, includingSentenceParts: true, tree: tree) ?? []
                    found.removeAll { holders.contains($0.ref) || ($0.sentencePart == true && !siblings.contains($0.ref)) }
                    found = visibleUnits(found, for: filter, in: pool)
                }
                found.removeAll { holders.contains($0.ref) || ($0.sentencePart == true && !siblings.contains($0.ref)) }
            }
            for element in found where clauses[element.ref] == nil {
                clauses[element.ref] = filter
                union.append(element)
            }
        }
        let ordered = RelativeUnits.arranged(
            directionalCandidates(union, anchor: anchor, direction: direction, inWebPage: WebContent.contains(anchor, in: tree)), anchor: anchor, direction: direction, in: pool, screen: screen)
        return (ordered, clauses)
    }

    /// 文の一部を包む物(文・外側の部分・部分を直に持つ押せるカード)と、同じ文のほかの部分(基準の中と外側は除く)。
    /// 同じ文 = 部分でない最も内側の祖先の中(文が2つあるカードで、別の文の行まで隣にしない)
    private static func sentenceAround(_ part: ElementInfo, in elements: [ElementInfo]) -> (holders: Set<Int>, siblings: Set<Int>) {
        let around = elements.filter { $0.web == true && $0.ref != part.ref }
            .map { (element: $0, inside: scopeDescendants(of: $0, in: elements)) }
            .filter { $0.inside.contains { $0.ref == part.ref } }
        guard let owner = around.filter({ $0.element.sentencePart != true }).min(by: { $0.inside.count < $1.inside.count }) else { return ([], []) }
        let holders = Set(around.map(\.element).filter(isWebSentence).map(\.ref)).union([owner.element.ref])
        let parts = Set(owner.inside.filter { $0.sentencePart == true }.map(\.ref))
        return (holders, parts.subtracting(holders).subtracting(scopeDescendants(of: part, in: elements).map(\.ref)).subtracting([part.ref]))
    }

    /// 節連鎖(`||`)が指す候補集合。**Shirates 準拠の和集合**で、順序は「節の順 → 節内のツリー順」、
    /// 同一要素(ref)は先に現れた節のものだけを残す(Shirates の filterBySelector と同じ規則)。
    /// 要素を1つ選ぶ経路(resolveDetailed)が「最初に解決した節」を採るのと優先順位が一致するので、
    /// `#id||ラベル` のヒール連鎖は和集合にしても先頭が変わらない。
    /// **節ごとの `[n]` はここでは見ない**(集合を数える用途では `.button[2]` も全 button を指す)
    public static func unionCandidates(_ chain: [FlowLocator], elements: [ElementInfo], screen: FTRect? = nil)
        -> [ElementInfo] {
        unionByClause(chain, elements: elements, screen: screen).flatMap(\.elements)
    }

    /// 「親子で重ねて数えている」ときだけ付ける案内。**直し方(型で絞る)まで書く**。
    /// 文字で指した節は `visibleUnits` が1つに数えるので、残るのは id・型だけの節と、`||` で外側と内側を別の節に書いた形
    static func nestingHint(_ matched: [ElementInfo], in all: [ElementInfo]) -> String {
        let outer = outermostCount(matched, in: all)
        guard outer != matched.count, outer > 0 else { return "" }
        // 外側だけに残る型が1つなら、そのまま書ける形で提案する
        let matchedRefs = Set(matched.map(\.ref))
        var nested: Set<Int> = []
        for element in matched {
            for descendant in descendants(of: element, in: all)
            where matchedRefs.contains(descendant.ref) { nested.insert(descendant.ref) }
        }
        let outerTypes = Set(matched.filter { !nested.contains($0.ref) }.map(\.type))
        let suggestion = outerTypes.count == 1 ? " (e.g. `.\(outerTypes.first!)&&…`)" : ""
        return ". **Parent and child are being counted as the same element** — narrowing by type gives \(outer)"
            + suggestion + ". A button and the label inside it are separate elements and both appear in the tree"
    }

    /// 数えた要素の中に**親子関係のもの**(ボタンとその内側の Text 等)が混ざっていないか。
    /// 返すのは「子孫を除いた件数」で、元の件数と違えばラベルだけで数えている疑いが濃い。
    /// **フレームワーク一般の性質**(Compose / SwiftUI / Flutter とも、ボタンとラベルが
    /// 別要素として両方ツリーに載る)なので、利用者は必ず一度は踏む。型で絞れば解決する
    public static func outermostCount(_ matched: [ElementInfo], in all: [ElementInfo]) -> Int {
        guard matched.count > 1 else { return matched.count }
        let matchedRefs = Set(matched.map(\.ref))
        var nested: Set<Int> = []
        for element in matched {
            for descendant in descendants(of: element, in: all)
            where descendant.ref != element.ref && matchedRefs.contains(descendant.ref) {
                nested.insert(descendant.ref)
            }
        }
        return matched.count - nested.count
    }

    /// 和集合を**節ごとの寄与に分けて**返す(countIs の失敗メッセージの内訳用)。
    /// 重複は先に現れた節に数えるので、**各節の件数の合計 = 和集合の総数**になる
    /// (合計が表示件数と合わないと、内訳がかえって混乱のもとになる)
    public static func unionByClause(_ chain: [FlowLocator], elements: [ElementInfo], screen: FTRect? = nil)
        -> [(clause: FlowLocator, elements: [ElementInfo])] {
        var result: [(clause: FlowLocator, elements: [ElementInfo])] = []
        var seen: Set<Int> = []
        for locator in chain {
            var mine: [ElementInfo] = []
            for element in resolvedCandidates(locator, elements: elements, screen: screen) ?? [] {
                guard seen.insert(element.ref).inserted else { continue }
                mine.append(element)
            }
            result.append((locator, mine))
        }
        guard result.contains(where: { $0.elements.contains { $0.sentencePart != true } }) else { return result }
        return result.map { ($0.clause, $0.elements.filter { $0.sentencePart != true }) }
    }

    /// 節が指す候補集合。**相対ステップ付きは解決結果の 0 or 1 件**になる
    /// (`candidates` は属性フィルタしか見ないので、countIs のような「集合を数える」用途が
    /// `通知:rightSwitch` を基準の個数で数えてしまうのを防ぐ)。
    /// 相対ステップのフィルタ自身がさらに相対セレクタでもよい(連鎖は有限なので停止する)
    public static func resolvedCandidates(_ locator: FlowLocator, elements: [ElementInfo], screen: FTRect? = nil, tree: [ElementInfo]? = nil)
        -> [ElementInfo]? {
        guard locator.relative?.isEmpty ?? true else {
            return matchDetailed(locator, elements: elements, screen: screen, tree: tree).map { [$0.0] } ?? []
        }
        return candidates(locator, elements: elements, screen: screen, tree: tree).map { visibleUnits($0, for: locator, in: elements) }
    }

    /// 1件を選ぶときの並び。`[n]` を書いた節は見えている単位で数え、書かない節は木の先頭(アプリの選び方は変えない)。
    /// Web の文だけは、中に当たる部品があれば部品を選ぶ(`*予約*` が「残り3室 予約」の文でなく「予約」を押す)
    private static func choices(_ all: [ElementInfo], for locator: FlowLocator, in elements: [ElementInfo]) -> [ElementInfo] {
        let matches = droppingUnwrittenNames(all, for: locator, in: elements)
        if locator.index != nil { return visibleUnits(matches, for: locator, in: elements) }
        guard matches.count > 1, let first = matches.first, isWebSentence(first), first.label != locator.label else { return matches }
        return visibleUnits(matches, for: locator, in: elements)
    }

    /// WebView の DOM から組んだ文字の要素。文の全体は中の部品(リンク・押せる語)を子に持つ
    static func isWebSentence(_ element: ElementInfo) -> Bool { element.web == true && element.type == "staticText" }

    /// 文の一部だけを写した要素は、ほかに一致が無いときだけ候補にする(文の中の太字「保存」が、後ろの「保存」ボタンの代わりに押されない・
    /// `夕食:right` がセルの1行目でなくセルの文を指す・件数と `[n]` が増えない)。`candidates` の出口で外す = 選ぶ・替える・数える経路は全部通る。在る・無いの判定と、相対セレクタでその方向に本物が無いときだけ `includingSentenceParts`
    public static func droppingSentenceParts(_ matches: [ElementInfo]) -> [ElementInfo] {
        let whole = matches.filter { $0.sentencePart != true }
        return whole.isEmpty ? matches : whole
    }

    /// 文字で指した節の一致を、**画面に見えている1つを1つ**に数え直す。ボタンと中の文字・リンクとその文字・文の全体と中の部品は
    /// 木では別の要素だが、見えている文字は1つ。中に一致した子孫を持つ要素は数えず、いちばん内側の一致だけを数える。
    /// 返すのは内側から上げた外側(ボタン・行)= 押せる物の側: 同じラベルの祖先か、一致を1つしか含まない祖先まで上げる。
    /// Web の文は中の部品より広いので、同じラベルのときだけ上げる。型や id だけの節は要素そのものを数えるので変えない
    static func visibleUnits(_ all: [ElementInfo], for locator: FlowLocator, in elements: [ElementInfo]) -> [ElementInfo] {
        let matches = droppingUnwrittenNames(all, for: locator, in: elements)
        guard locator.label != nil, matches.count > 1 else { return matches }
        let position = Dictionary(matches.enumerated().map { ($0.element.ref, $0.offset) }, uniquingKeysWith: { first, _ in first })
        // 近い順の「一致した祖先」。matches は木の並び(祖先が先)なので、外側から足していくと遠い順に積まれる
        var ancestors = [[Int]](repeating: [], count: matches.count)
        var inside = [Int](repeating: 0, count: matches.count)   // 中に含むいちばん内側の一致の数
        var isInnermost = [Bool](repeating: true, count: matches.count)
        for (outer, element) in matches.enumerated() {
            for descendant in scopeDescendants(of: element, in: elements) {
                guard let inner = position[descendant.ref] else { continue }
                ancestors[inner].insert(outer, at: 0)
                isInnermost[outer] = false
            }
        }
        for index in matches.indices where isInnermost[index] {
            for outer in ancestors[index] { inside[outer] += 1 }
        }
        return matches.indices.filter { isInnermost[$0] }.map { index in
            var shown = matches[index]
            for outer in ancestors[index] {
                let candidate = matches[outer]
                guard inside[outer] == 1, candidate.label == matches[index].label || !isWebSentence(candidate) else { break }
                shown = candidate
            }
            return shown
        }
    }

    /// 名前が枠の中に描かれない部品(Web の欄・チェック等)。名前は隣の文字を結び付けた物なので、画面に見える文字は隣の1つだけ
    private static let unwrittenNameTypes: Set<String> = [
        "textField", "secureTextField", "textView", "picker", "slider", "checkBox", "switch", "other",
    ]

    static func isNamed(_ control: ElementInfo, by text: ElementInfo, in elements: [ElementInfo]) -> Bool {
        control.web == true && unwrittenNameTypes.contains(control.type) && text.label == control.label
            && !isInsidePressable(text, without: control, in: elements)
            && !scopeDescendants(of: control, in: elements).contains { $0.ref == text.ref }
    }

    /// 欄を含まないボタン・リンクの中の文字か(その文字はボタンの物で、同じ名前の欄(`aria-label="検索"`)の名前ではない)。
    /// 欄ごと包む押せる行(文字とスイッチの行)の中の文字は、欄の名前
    private static func isInsidePressable(_ text: ElementInfo, without control: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard let at = elements.firstIndex(where: { $0.ref == text.ref }) else { return false }
        var depth = elements[at].keptDepth ?? elements[at].depth
        for outer in elements[..<at].reversed() where (outer.keptDepth ?? outer.depth) < depth {
            if outer.type == "button" || outer.type == "link" {
                return !scopeDescendants(of: outer, in: elements).contains { $0.ref == control.ref }
            }
            depth = outer.keptDepth ?? outer.depth
        }
        return false
    }

    /// 欄の名前と、その名前の元になった隣の文字の両方に一致したら、描かれている文字のほうだけを残す(見える1つを1つと数え、
    /// 相対セレクタの基準と可視性の検証を文字の位置で行う)。操作する欄のほうは `controlNamed` が選ぶ
    private static func droppingUnwrittenNames(_ matches: [ElementInfo], for locator: FlowLocator, in elements: [ElementInfo]) -> [ElementInfo] {
        guard locator.label != nil, matches.count > 1 else { return matches }
        let texts = matches.filter(isWebSentence)
        guard !texts.isEmpty else { return matches }
        return matches.filter { match in !texts.contains { isNamed(match, by: $0, in: elements) } }
    }

    /// 欄そのものを相手にするステップか(押す・打つ・値や状態を見る)。文字の検証は描かれている文字のほうを見る。
    /// 当たったのが押せる物(押せる文字・押せる行)なら、押す・有効かは押せる物のまま。打つ・値・チェックは押せる物が持たないので欄へ移る
    /// (移らないと、状態を申告しないボタンへの checkIsOFF が、隣のチェックがオンでも通る)
    private static func usesControl(_ step: FlowStep, from matched: ElementInfo) -> Bool {
        if matched.type == "button" || matched.type == "link" {
            if ["checked", "notChecked"].contains(step.assert) { return matched.checked == nil }
            if ["enabled", "disabled"].contains(step.assert) || ["tap", "doubleTap"].contains(step.action) { return false }
        }
        if let assert = step.assert { return assert.hasPrefix("value") || ["checked", "notChecked", "enabled", "disabled"].contains(assert) }
        return ["tap", "doubleTap", "type", "clearInput", "setSliderValue", "setPickerValue"].contains(step.action) && step.linkText == nil
    }

    /// 文字で名前を付けた Web の部品。同じ名前が並ぶ画面では、文字にいちばん近い物
    static func controlNamed(by text: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard text.web == true, ["staticText", "button", "link"].contains(text.type), !(text.label ?? "").isEmpty else { return nil }
        func distance(_ e: ElementInfo) -> Double {
            hypot(e.frame.x + e.frame.width / 2 - text.frame.x - text.frame.width / 2,
                  e.frame.y + e.frame.height / 2 - text.frame.y - text.frame.height / 2)
        }
        return elements.filter { isNamed($0, by: text, in: elements) }.min { distance($0) < distance($1) }
    }

    /// 文を指したら中の押せる部品を押す操作か(語を名指した `linkText:` は別の経路)
    private static func pressesInside(_ step: FlowStep) -> Bool { step.action == "tap" && step.linkText == nil }

    /// tap が `pressed` を選んだのが、指した文の中の部品だったからなら、その文(注記の材料)
    static func sentenceHolding(_ pressed: ElementInfo, for step: FlowStep, in elements: [ElementInfo]) -> ElementInfo? {
        guard pressesInside(step) else { return nil }
        return step.locatorChain.lazy.compactMap { matchDetailed($0, elements: elements)?.0 }.first
            .flatMap { $0.ref != pressed.ref && pressableInside($0, in: elements)?.ref == pressed.ref ? $0 : nil }
    }

    /// Web の文を押すときに実際に押す所。中に押せる部品(リンク・ボタン)がちょうど1つなら、それ(人は文を見て、押せる所を押す)。
    /// 無い・2つ以上なら nil = 文の中心のまま
    static func pressableInside(_ sentence: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard isWebSentence(sentence) else { return nil }
        let inside = scopeDescendants(of: sentence, in: elements).filter { ["link", "button"].contains($0.type) }
        return inside.count == 1 ? inside[0] : nil
    }

    /// スコープ連鎖(`#list >> ...`)を外側から順に適用した候補プール。
    /// 途中の容器が解決できなければ nil(= その節は不一致)
    /// 画面の大きさ(`screen`)は**絞る前の木**で決める(絞った後の要素から見積もると、カードの面が画面いっぱいの暗幕に見える)
    static func scopedPool(_ scope: [FlowLocator]?, elements: [ElementInfo], screen: FTRect? = nil, tree: [ElementInfo]? = nil) -> [ElementInfo]? {
        guard let scope, !scope.isEmpty else { return elements }
        let screen = screen ?? RelativeUnits.fixedExtent(of: elements)
        var pool = elements
        for scopeLocator in scope {
            guard let (container, _) = matchDetailed(scopeLocator, elements: pool, screen: screen, tree: tree ?? elements) else { return nil }
            pool = scopeDescendants(of: container, in: elements)
        }
        return pool
    }

    /// スコープの容器のうち、**解決できたのに木に子孫を1つも持たない**もの(外側から最初の1つ)。無ければ nil。
    /// iOS の Compose Multiplatform は testTag だけの Row/Column を子の無い葉で出し、中身を兄弟へ繰り上げる
    /// (CMP 1.11 の AX を直に読んで確認)。中身を矩形で補う案は実測で無関係な重なりを拾ったので採らず(DR-181)、
    /// 「見つからない」の失敗文でこの事実を言うだけにする(DSL と MCP が共有する判定・文言は呼び手ごと)
    public static func childlessScopeContainer(of locator: FlowLocator, in elements: [ElementInfo], screen: FTRect? = nil) -> ElementInfo? {
        guard let scope = locator.scope, !scope.isEmpty else { return nil }
        let screen = screen ?? RelativeUnits.fixedExtent(of: elements)
        var pool = elements
        for scopeLocator in scope {
            guard let (container, _) = matchDetailed(scopeLocator, elements: pool, screen: screen, tree: elements) else { return nil }
            let inside = scopeDescendants(of: container, in: elements)
            if inside.isEmpty { return container }
            pool = inside
        }
        return nil
    }

    /// 対象を探す手がかり(スコープの容器・相対セレクタの基準)が木に無いか。無ければ対象が見えていても一致は0件になる
    static func referenceIsAbsent(_ locator: FlowLocator, in elements: [ElementInfo], screen: FTRect? = nil) -> Bool {
        guard let pool = scopedPool(locator.scope, elements: elements, screen: screen) else { return true }
        guard locator.relative?.isEmpty == false else { return false }
        var base = locator
        base.relative = nil; base.scope = nil
        return matchDetailed(base, elements: pool, screen: screen, tree: elements) == nil
    }

    /// 中身の無い容器が「入れ物の型」か(`other` = 型の無い group)。それ以外(文字・ボタン・画像など)は元から中身を
    /// 持たない葉で、iOS の CMP の平坦化(上の doc)では説明できない = 失敗文は CMP を持ち出さず「葉を容器にした」と言う
    public static func childlessContainerIsGroup(_ container: ElementInfo) -> Bool {
        container.type == "other"
    }

    /// iOS で、入れ物の中身が「下でなく横に並ぶ」説明(Compose Multiplatform の平坦化)を言ってよいか。**アプリが Compose と分かっているときだけ**
    /// (RN・SwiftUI・Flutter の入れ物の兄弟並びに CMP の事情を言わない。分からなければ「中身が無い」の事実だけ言う)。DSL と MCP の失敗文が共有する
    public static func childlessScopeMayBeComposeFlattening(isAndroid: Bool, framework: AppUIFramework?) -> Bool {
        !isAndroid && framework == .compose
    }

    /// ロケータの属性フィルタに一致する全要素(スナップショットのツリー順)。
    /// **フィルタは全て AND**。一致ゼロなら空、絞り込み条件が1つも無ければ nil
    /// (スコープだけは条件として認める。`#list >> [2]` を書けるようにするため)。
    /// 相対ステップ(`relative`)と序数(`index`)はここでは見ない —
    /// 呼び手(matchDetailed)が基準を決めてから辿る。
    /// `tree` = スコープで絞る前の木(`elements` に絞った後の物を渡す呼び手が渡す。WebView 自身は絞った中に入らない)
    public static func candidates(_ locator: FlowLocator, elements: [ElementInfo], screen: FTRect? = nil,
                                  inferring: Bool = ContainerGeometry.containerInferenceEnabled,
                                  includingSentenceParts: Bool = false, tree: [ElementInfo]? = nil) -> [ElementInfo]? {
        candidates(locator, elements: elements, screen: screen, inferring: inferring, excludesImagesForLabel: true, tree: tree ?? elements)
            .map { includingSentenceParts ? $0 : droppingSentenceParts($0) }
    }

    /// ホスト側の画像の型名(ブリッジの `Image` を小文字化したもの。iOS・Android・WebView の DOM で共通)
    public static let imageType = "image"

    /// 型を書かずにラベル(`text` 系)で指した節か = 画像を候補から外す節か(DR-270)
    public static func labelSkipsImages(_ locator: FlowLocator) -> Bool {
        locator.label != nil && locator.type == nil
    }

    /// ラベルで指して見つからず、**外した画像なら一致する**ときの書き方の案内(DR-270)。DSL と MCP が共有する
    public static func imageLabelHint(for locator: FlowLocator, in elements: [ElementInfo]) -> String? {
        // 画像を外した形で何かに当たるなら、外れた理由は画像ではない(序数・相対・スコープ)ので言わない
        guard labelSkipsImages(locator), let label = locator.label,
              candidates(locator, elements: elements)?.isEmpty != false else { return nil }
        var typed = locator
        typed.type = imageType
        guard candidates(typed, elements: elements)?.isEmpty == false else { return nil }
        return "only an image has this label, and a label without a type does not match images"
            + " — " + imageTypeAdvice(for: locator, label: label)
    }

    /// ラベルで指して見つからず、**同じ文字をプレースホルダーに持つ入力欄なら居る**ときの書き方の案内。DSL と MCP が共有する。
    /// 代わりにその欄を押す受け皿にはしない: 値が入った欄のプレースホルダーは画面に出ていないので、同じ名前のボタンが
    /// 遅れて出る・出ない画面で別の要素(欄)を押して緑になる。
    /// 示すのは**読み直して1件に決まる書き方だけ**
    public static func placeholderHint(for locator: FlowLocator, in elements: [ElementInfo]) -> String? {
        guard let (field, written) = placeholderField(for: locator, in: elements) else { return nil }
        let holds = field.value.map { !$0.isEmpty } ?? false
        return "an input field has this text as its placeholder"
            + (holds ? " (it holds a value now, so the placeholder is not shown)" : "")
            + ", and a label selector does not match placeholders — to use that field, write \"\(written)\""
    }

    /// 待っているラベルを、いま画面に**出ている**プレースホルダーに持つ欄(値の入った欄は出ていないので返さない)。待ちを早く終える判断に使う。
    /// 見つかった扱いにはしない(DR-378)
    public static func shownPlaceholderField(for locators: [FlowLocator], in elements: [ElementInfo]) -> ElementInfo? {
        locators.lazy.compactMap { placeholderField(for: $0, in: elements)?.field }.first { $0.value?.isEmpty ?? true }
    }

    private static func placeholderField(for locator: FlowLocator, in elements: [ElementInfo]) -> (field: ElementInfo, written: String)? {
        guard let label = locator.label, locator.placeholder == nil, locator.index == nil, locator.relative?.isEmpty ?? true,
              candidates(locator, elements: elements)?.isEmpty != false else { return nil }
        var asField = locator
        asField.label = nil
        asField.labelMatch = nil
        asField.placeholder = label
        asField.placeholderMatch = locator.labelMatch
        guard let fields = candidates(asField, elements: elements), fields.count == 1, let field = fields.first else { return nil }
        let written = FTSelector.serialize(primary: asField, fallbacks: [])
        guard !written.isEmpty, candidates(FTSelector.parse(written).primary, elements: elements)?.map(\.ref) == [field.ref] else { return nil }
        return (field, written)
    }

    /// `.image&&…` の案内の後半(DSL の失敗文・dry-run の警告が共有)。書き方を示せないときは型を書けとだけ言う
    public static func imageTypeAdvice(for locator: FlowLocator, label: String) -> String {
        if let written = typedImageSelector(for: locator) { return "to tap or check the image, write \"\(written)\"" }
        return "to tap or check the image, add its type (.image) to the selector for \"\(label)\""
    }

    /// 元の節に型 `.image` だけを足した書き方。照合の形(完全一致・`*x*` 等)とほかの条件は元のまま。
    /// **読み直して同じ意味に戻るときだけ**返す(`&&` `||` `>>` を含むラベルは `=` で逃がしても節が割れる = 貼っても当たらない形を示さない)。
    /// 照合の形の nil と `.exact` は同じ意味なので揃えてから比べる
    public static func typedImageSelector(for locator: FlowLocator) -> String? {
        var typed = locator
        typed.type = imageType
        let written = FTSelector.serialize(primary: typed, fallbacks: [])
        func normalized(_ value: FlowLocator) -> FlowLocator {
            var value = value
            if value.labelMatch == .exact { value.labelMatch = nil }
            return value
        }
        guard !written.isEmpty, normalized(FTSelector.parse(written).primary) == normalized(typed) else { return nil }
        return written
    }

    /// 状態を持たない文字が、オン(一部だけの選択を含む)の部品の中の同じ文字か。CMP は選択中のボタンの中に状態の無い文字を出し、
    /// `日&&checked=false` がその文字に一致して、選んである「日」を押した
    private static func isTextOfACheckedControl(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard element.type == "staticText", element.checked == nil, let label = element.label, !label.isEmpty else { return false }
        return (keptAncestors(of: element, in: elements) ?? TapTargetGeometry.ancestors(of: element, in: elements)).contains {
            $0.label == label && CheckStateReading.onOrIndeterminate($0) != nil
        }
    }

    private static func candidates(_ locator: FlowLocator, elements: [ElementInfo], screen: FTRect? = nil, inferring: Bool,
                                   excludesImagesForLabel: Bool, tree: [ElementInfo]) -> [ElementInfo]? {
        guard var pool = scopedPool(locator.scope, elements: elements, screen: screen, tree: tree) else { return [] }
        if locator.hasNoFilter, locator.scope?.isEmpty ?? true { return nil }
        // 素の文字列は**完全一致**。部分一致は `*x*` 等で明示したときだけ
        func narrow(_ text: String?, _ mode: FlowMatchMode?, _ attribute: @escaping (ElementInfo) -> String?) {
            guard let text else { return }
            let mode = mode ?? .exact
            pool = pool.filter { mode.matches(attribute($0), text) }
        }
        if let type = locator.type {
            // エイリアス(input/widget)はここで実型集合へ展開する
            pool = pool.filter { FlowTypeAlias.matches(type, $0, in: tree) }
        }
        // **`#x` は identifier だけでなく placeholder も引く**(ユーザー指示)。
        // 入力欄は指す手段が経路で割れる: HTML の id は XCUITest が読む a11y には出ないが
        // placeholder は出る / Android は WebView の版で id と placeholder が入れ替わる
        // ([[webview-support]])。同じ欄が**モードやOS版によって指せたり指せなかったり**するのを
        // セレクタ側で吸収する。
        // **identifier が1件でも当たったらそちらだけ**(placeholder は id で引けなかったときの
        // 受け皿)。混ぜると `#x[2]` の序数や count が経路で変わる
        if let id = locator.id {
            let mode = locator.idMatch ?? .exact
            let byIdentifier = pool.filter { mode.matches($0.identifier, id) }
            pool = byIdentifier.isEmpty ? pool.filter { mode.matches($0.placeholder, id) } : byIdentifier
        }
        narrow(locator.label, locator.labelMatch) { $0.label }
        // **型を書かないラベル指定は画像に当てない**(DR-270。画像のラベルは読み上げ用で画面に文字として出ず、
        // 同じ名前の文字より木で先に来ると商品画像を押していた)。画像しか持たないラベル(Android の ︙ = ImageView)も外す
        // = `.image&&…` と書く(見つからない文言は imageLabelHint が言う)。否定フィルタの内側では外さない
        // (`.image&&!X` の除外集合から画像が消えて除外が効かなくなる)
        if excludesImagesForLabel, Self.labelSkipsImages(locator) {
            pool = pool.filter { $0.type != Self.imageType }
        }
        narrow(locator.value, locator.valueMatch) { $0.value }
        narrow(locator.placeholder, locator.placeholderMatch) { $0.placeholder }
        // `checked=false` は「オフ、または状態を持たない要素」(indeterminate は含めない)。判定は CheckStateReading
        if let checked = locator.checked {
            pool = pool.filter { checked ? CheckStateReading.onOrIndeterminate($0) == .on
                : CheckStateReading.onOrIndeterminate($0) == nil && !isTextOfACheckedControl($0, in: elements) }
        }
        if let enabled = locator.enabled { pool = pool.filter { $0.enabled == enabled } }
        // 除外条件(`text!=キャンセル`)は**肯定フィルタで絞ったあと**に引く。
        // 否定だけの節は上の hasNoFilter で既に nil を返しているので、ここには来ない
        for exclusion in locator.not ?? [] {
            let excluded = Set(candidates(exclusion, elements: pool, inferring: inferring,
                                          excludesImagesForLabel: false, tree: tree)?.map(\.ref) ?? [])
            if excluded.isEmpty { continue }
            pool = pool.filter { !excluded.contains($0.ref) }
        }
        // **座標が壊れている要素は候補にしない**(hasClampedCoordinates 参照)。
        // 最後に引くのは、絞り込みで1〜数件になってからでないと走査が無駄になるため。
        // **他に候補が無いときも引く** —— 残すと「見つかったのにタップが別の場所へ落ちる」
        // 沈黙の誤りになり、`exist` も画面外の要素で真を返す(契約は「現在画面のみ判定」)。
        // 計算量は O(|pool| × |elements|) だが、要素数の多い WebView 画面(200 程度)でも
        // 数万回の矩形比較 = 1ms 未満で、snapshot 1枚の往復(数百 ms)に対して無視できる。
        // 群ごとに1回だけ判定する形へ畳むこともできるが、規則の実装が2つに割れる方が高くつく
        return pool.filter { !ContainerGeometry.hasClampedCoordinates($0, in: elements, inferring: inferring) }
    }

    /// 否定系アサート(`*Not` / `*IsEmpty` / `*IsNotEmpty`)の判定。
    /// **可視性は見ない**(見えていないことは画面照合できない)。text/value の別は呼び手が解決済み
    /// 否定系・空判定の充足。**肯定系と同じ正規化を通す** ——
    /// ここだけ素の比較のままだと、`textIs("x")` は通るのに `textIsNot("x")` も通る、という
    /// 矛盾した組が作れてしまう(実データにゼロ幅が1文字あるだけで起きる)。
    /// 空判定も同様: **ゼロ幅だけの文字列は「空」**(見た目が空だから)。
    /// `strict: true` のときは一切正規化しない
    static func negativeAssertSatisfied(_ assert: String, actual: String?,
                                        expected: String?,
                                        normalization: TextNormalization = .text) -> Bool {
        let text = normalization.apply(actual ?? "")
        let isRegex = assert == "textMatchesNot" || assert == "valueMatchesNot"
        let want = isRegex ? (expected ?? "") : normalization.apply(expected ?? "")
        switch assert {
        case "textIsEmpty", "valueIsEmpty": return text.isEmpty
        case "textIsNotEmpty", "valueIsNotEmpty": return !text.isEmpty
        case "textStartsWithNot", "valueStartsWithNot":
            return !text.hasPrefix(want)
        case "textContainsNot", "valueContainsNot":
            return !TextContainment.contains(text, want)
        case "textEndsWithNot", "valueEndsWithNot":
            return !text.hasSuffix(want)
        case "textMatchesNot", "valueMatchesNot":
            return TextNormalization.regexMatch(actual ?? "", pattern: want, under: normalization) == nil
        case "textNotEquals", "valueNotEquals":
            guard comparableText(actual, assert: assert) != nil else { return expected != nil }
            return text != want
        default:
            // 知らない否定形を「!=」として読まない(足し忘れが意図しない比較で緑になる)。満たさない = 失敗側
            return false
        }
    }

    /// 検証で比べる文字列(肯定・否定の両方がここを通る = 読み方を1か所に置く)。**値の系だけ**値の無い要素を "" と読む
    /// (未入力の欄の value は a11y で無い = `valueIs("")` と `valueIsEmpty()` が割れない)。**text 系と id は読まない**:
    /// iOS の入力欄はラベルを持たないので、"" と読むと中身の入った欄に `textIs("")` が通る(13周目 ilocal F19)
    static func comparableText(_ actual: String?, assert: String) -> String? {
        actual ?? (assert.hasPrefix("value") ? "" : nil)
    }

    /// アサート種別ごとの一致判定。戻り値は「画面上で実際に一致した文字列」(occlusion-guard 用)、
    /// 不一致なら nil。textMatches は**部分一致の正規表現**(^...$ を書けば全体一致になる)
    /// テキスト比較の判定。**正規化を通す**: 素の `==` / `contains` だと、実データに紛れた
    /// ゼロ幅1文字で `textIs` が落ちる —— セレクタ側には正規化があるのにアサーション側には
    /// 無いと、**同じ画面について経路ごとに答えが違う**ことになる。
    ///
    /// 既定は `.text`(見た目が完全に一致していれば同じ)。`strict: true` を明示したときだけ
    /// `.strict`(一切正規化しない)。**返す文字列は正規化前の actual 由来**にする ——
    /// occlusion-guard は画面と照合するので、実際に描かれている文字列でなければ意味が無い
    public static func matchedText(_ actual: String?, expected: String, assert: String,
                                   normalization: TextNormalization = .text) -> String? {
        guard let actual = comparableText(actual, assert: assert) else { return nil }
        // 日付書式だけは書式文字列であって「テキスト」ではないので正規化しない
        if assert == "textMatchesDateFormat" || assert == "valueMatchesDateFormat" {
            return matchesDateFormat(actual, format: expected) ? actual : nil
        }
        let a = normalization.apply(actual)
        // 正規表現のパターンは書き換えない(照合は `TextNormalization.regexMatch` = 素の値と正規化した値の両方に当てる)
        let e = normalization.apply(expected)
        switch assert {
        case "textContains", "valueContains":
            return TextContainment.contains(a, e) ? expected : nil
        case "textStartsWith", "valueStartsWith":
            return a.hasPrefix(e) ? expected : nil
        case "textEndsWith", "valueEndsWith":
            return a.hasSuffix(e) ? expected : nil
        case "textMatches", "valueMatches":
            return TextNormalization.regexMatch(actual, pattern: expected, under: normalization)
        default:
            return a == e ? expected : nil
        }
    }

    /// DateFormatter の解釈は桁の不足・前後の空白を通すので、同じ書式で書き戻して元と一致したときだけ成功。
    /// 書き戻しで元に戻らない書式は、解釈できれば成功: 引用符の外にタイムゾーンの記号がある(この Mac のタイムゾーンになる)・
    /// `S` が4つ以上続く(DateFormatter はミリ秒までしか持たない)
    /// 曜日は日付と合わなくても解釈できる = 書き戻しの曜日名は7通りのどれでもよい
    /// 空白は種類を問わない(iOS の時刻は AM/PM の前が U+202F。書き戻しは U+0020)。個数と両端は見る
    public static func matchesDateFormat(_ actual: String, format: String) -> Bool {
        let formatter = dateFormatter(format)
        guard let date = formatter.date(from: actual) else { return false }
        let symbols = unquotedSymbols(format)
        if namesTimeZone(format) || symbols.contains("SSSS") { return true }
        func plainSpaces(_ text: String) -> String { String(text.map { $0.isWhitespace ? " " : $0 }) }
        let written = plainSpaces(actual)
        func writesBackTheSame() -> Bool { plainSpaces(formatter.string(from: date)) == written }
        if writesBackTheSame() { return true }
        let full: [String] = formatter.weekdaySymbols, short: [String] = formatter.shortWeekdaySymbols
        let narrow: [String] = formatter.veryShortWeekdaySymbols
        return full.indices.contains { day in
            let fulls = [String](repeating: full[day], count: 7), shorts = [String](repeating: short[day], count: 7)
            let narrows = [String](repeating: narrow[day], count: 7)
            formatter.weekdaySymbols = fulls
            formatter.standaloneWeekdaySymbols = fulls
            formatter.shortWeekdaySymbols = shorts
            formatter.shortStandaloneWeekdaySymbols = shorts
            formatter.veryShortWeekdaySymbols = narrows
            formatter.veryShortStandaloneWeekdaySymbols = narrows
            return writesBackTheSame()
        }
    }

    /// 書式にタイムゾーンが無ければ GMT で読む。この Mac のタイムゾーンで読むと、夏時間の切り替えで存在しない時刻・日付
    /// (America/New_York で時計を進める日の 02:30・切り替えが 0 時の地域の日付だけの書式)が解釈できず誤って失敗する
    private static func dateFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        if !namesTimeZone(format) { formatter.timeZone = TimeZone(secondsFromGMT: 0) }
        return formatter
    }

    private static func namesTimeZone(_ format: String) -> Bool {
        unquotedSymbols(format).contains { "zZOvVXx".contains($0) }
    }

    /// 書式のうち引用符の外の文字(引用符の中は区切りの空白1つに置く = 前後の記号をつなげない)
    private static func unquotedSymbols(_ format: String) -> String {
        format.components(separatedBy: "'").enumerated().map { $0.offset.isMultiple(of: 2) ? $0.element : " " }.joined()
    }

    /// 日付書式の不一致で、日付としては読めた回に書き戻した表記を言う(`YYYY` は週の年 = 年末年始だけ別の年になる)
    static func dateFormatMismatchHint(actual: String?, expected format: String, assert: String) -> String {
        guard assert.hasSuffix("MatchesDateFormat"), let actual else { return "" }
        let formatter = dateFormatter(format)
        guard let date = formatter.date(from: actual) else { return "" }
        return " (it can be read as a date, but written in this format it is \"\(formatter.string(from: date))\""
            + (unquotedSymbols(format).contains("Y") ? "; Y is the week-based year — use yyyy for the calendar year)" : ")")
    }

    /// 不一致で失敗するときに添える「**どちらの規則なら一致したか**」(ユーザー指示)。
    ///
    /// 読み手の次の一手がこれで決まる:
    ///   normal ○ / strict ×  → 差は不可視文字か空白の種類だけ。`strict: true` を外すか期待値を直す
    ///   両方 ×               → 本当に違う文字列。期待値そのものを見直す
    ///   normal × / strict ○  → 起こらない(normal は strict より緩い)。出たら正規化の実装が壊れている
    public static func normalizationVerdict(actual: String?, expected: String,
                                            assert: String) -> String {
        let normal = matchedText(actual, expected: expected, assert: assert, normalization: .text)
        let strict = matchedText(actual, expected: expected, assert: assert, normalization: .strict)
        let mark = { (matched: String?) in matched != nil ? "matches" : "does not match" }
        var verdict = " (normalized comparison: \(mark(normal))"
            + " / strict comparison: \(mark(strict)))"
        if normal != nil, strict == nil {
            verdict += " — they differ only by characters that do not change how the text looks"
                + " (invisible marks, or a non-breaking space); drop strict: true, or make the"
                + " expected value match exactly"
        }
        return verdict
    }

    /// 解決できなかったロケータに「惜しい候補」を最大3件添える(失敗メッセージ用)。
    /// 優先度: id/ラベルの近さ(強い一致 > 操作可能 > 文書順)→ 同じ型。1件も無ければ nil(黙って何も足さない)
    ///
    /// id/ラベルの近さの選定は MCP(`MCPServer.similarLabelsHint`)と共有する `FTCore.SimilarLabels`
    /// —— 部分文字列一致だけ・装飾葉を除かず・文書順の先着3件という単純な規則では、
    /// 地図 POI のような装飾要素が短い CJK 語の緩い一致で枠を埋め、実在する操作可能要素を
    /// 1件も出せない画面がある(実測は MCPServer+Hints.swift の similarLabelsHint 参照)。
    /// **型による候補集めはここに残す**(SimilarLabels は id/ラベルの近さしか見ないため)
    static func candidateHint(for step: FlowStep, in snapshot: SnapshotResponse) -> String? {
        guard let locator = step.locator else { return nil }
        let elements = snapshot.elements
        // **スコープの外に対象そのものが居るなら、似た名前の候補を挙げない**: 完全一致は SimilarLabels が挙げない
        // (similarityStrength は同じ語に nil)ので、候補は隣の要素だけになり、書き換えると別の要素を押すシナリオになる
        // (57周目 alocal F1: `#txt_row_selected >> #row_02` に #row_01 / #row_03 を勧めた)。居ることだけを言う
        // 理由(対象は居るがスコープの外)は呼び手が `StepExecutor.scopeReasonHint` で言う
        if targetOutsideScope(locator, in: elements) != nil { return nil }
        var picked: [ElementInfo] = []

        func add(_ candidates: [ElementInfo]) {
            for candidate in candidates where !picked.contains(where: { $0.ref == candidate.ref }) {
                picked.append(candidate)
                if picked.count >= 3 { return }
            }
        }
        func nonEmpty(_ s: String?) -> String? { (s?.isEmpty == false) ? s : nil }
        let labelTarget = nonEmpty(locator.label), idTarget = nonEmpty(locator.id)
        if labelTarget != nil || idTarget != nil {
            add(SimilarLabels.candidates(labelTarget: labelTarget, idTarget: idTarget, in: snapshot)
                .map(\.element))
        }
        if let type = locator.type, picked.count < 3 {
            // エイリアス(.input / .widget)も実型集合へ展開して候補を挙げる
            add(elements.filter { FlowTypeAlias.matches(type, $0, in: elements) })
        }
        var hints: [String] = []
        if !picked.isEmpty {
            let summaries = picked.prefix(3).map(nearMatchSummary)
            hints.append("near matches: \(summaries.joined(separator: " / "))")
        }
        if let hint = partialMatchHint(for: locator, in: elements) { hints.append(hint) }
        if let hint = idWrittenAsLabelHint(for: locator, in: elements) { hints.append(hint) }
        if let hint = imageLabelHint(for: locator, in: elements) { hints.append(hint) }
        // `||` の代替も見る(`'許可しない||*出発地を選択*'` は代替の側だけが欄のプレースホルダー)
        if let hint = step.locatorChain.lazy.compactMap({ placeholderHint(for: $0, in: elements) }).first { hints.append(hint) }
        if let hint = splitTextHint(for: locator, in: elements) { hints.append(hint) }
        if let hint = clampedStackHint(for: locator, in: elements) { hints.append(hint) }
        // 候補の区切りが " / " なので、ヒント同士は別の記号で割る(読み手が機械でも人でも混ざらない)
        return hints.isEmpty ? nil : hints.joined(separator: "; ")
    }

    /// スコープ付きのロケータで、**スコープを外せば一致する要素**(木の順の先頭)。スコープが無い・外しても一致しないなら nil。
    /// 似た名前の候補(SimilarLabels は完全一致を挙げない)の代わりに「対象は居る」と言うための判定(DSL と MCP が共有)
    public static func targetOutsideScope(_ locator: FlowLocator, in elements: [ElementInfo]) -> ElementInfo? {
        guard !(locator.scope ?? []).isEmpty, locator.index == nil else { return nil }  // 番号は数える範囲が変わると別の要素を指す
        var unscoped = locator
        unscoped.scope = nil
        return candidates(unscoped, elements: elements)?.first
    }

    /// スコープの中に一致はあるが、書かれた番号(1 始まりで `index + 1`)に足りないときの、一致の数。それ以外は nil
    public static func ordinalBeyondScope(_ locator: FlowLocator, in elements: [ElementInfo]) -> Int? {
        guard !(locator.scope ?? []).isEmpty, let index = locator.index, let matches = candidates(locator, elements: elements), !matches.isEmpty else { return nil }
        let count = choices(matches, for: locator, in: elements).count
        return count <= index ? count : nil
    }

    /// 候補の名指し(`型 #id "ラベル"`)。ゼロ幅文字は落とす(見た目が正しいのに一致しない事故を防ぐ)が、これは
    /// **「型 #id "ラベル」の複合名指し」**であって単一のセレクタ式ではない。ラベルは24字で切り詰めるので完全一致の保証も無い
    /// (SnapshotRenderer.truncate)—— `TapTargetGeometry.describe` と同じ「後者」(単なる名指し)扱いで、記法として
    /// 読まれる先頭文字のエスケープ(SelectorNaming.needsEscaping)は通していない
    static func nearMatchSummary(_ element: ElementInfo) -> String {
        var parts = [element.type]
        if let id = element.identifier, !id.isEmpty { parts.append("#\(id)") }
        if let label = element.label.map(FlowMatchMode.normalizeInvisibleCharacters), !label.isEmpty {
            parts.append("\"\(SnapshotRenderer.truncate(label, 24))\"")
        }
        return parts.joined(separator: " ")
    }

    /// **候補から外した理由**を書く(`hasClampedCoordinates` 参照)。これが無いと、画面外の行を
    /// ラベルで指した利用者には「在るのに見つからない」としか見えない —— 実際にはツリーには
    /// 在り、**座標だけが壊れている**ので候補から外した、というのが起きていること。
    /// **黙って消すのが最悪**なので、消したときは必ずここで説明する
    static func clampedStackHint(for locator: FlowLocator, in elements: [ElementInfo]) -> String? {
        // 「フィルタには一致するが座標が壊れている」要素だけを数える(素の一致は上の近傍候補が出す)
        let broken = elements.filter { element in
            guard ContainerGeometry.hasClampedCoordinates(element, in: elements) else { return false }
            if let id = locator.id, element.identifier != id { return false }
            if let label = locator.label, element.label != label { return false }
            return locator.id != nil || locator.label != nil
        }
        guard let sample = broken.first else { return nil }
        let frame = sample.frame
        // 同じ場所に積み上がっている数(**sample と同じ矩形のものだけ**を数える。
        // 画面に複数のスタックがあっても、利用者が指した要素の話に閉じる)
        let stacked = elements.filter { ContainerGeometry.sameFrame($0.frame, frame) && $0.depth == sample.depth }
        return "it is in the tree but its coordinates are unusable"
            + " — \(stacked.count) elements are"
            + " stacked at the same spot (\(Int(saturating: frame.x)),\(Int(saturating: frame.y))"
            + " \(Int(saturating: frame.width))x\(Int(saturating: frame.height)));"
            + " the framework clamps offscreen descendants to the container origin,"
            + " so scroll it into view first (scrollTo / tap(scroll:))"
    }

    /// 完全一致の指定が外れたが**部分一致なら在る**ときに書き方を示す
    /// (素の文字列は完全一致なので、部分一致で拾いたいなら記法で明示する必要がある)。
    ///
    /// **3条件そろったときだけ出す**のが要点 —— 「素の完全一致指定」「完全一致は無い」
    /// 「部分一致なら在る」。無条件に「\* で囲め」と言うと、既に `*…*` を渡した相手に同じものを
    /// 勧め、`#id` 指定にはラベル部分一致(`*foo*`)という**誤った記法**を勧める
    /// (MCP 側の無条件版で実測。id の部分一致は `#*foo*`)。
    /// **MCP もこれを呼ぶ**(fleetest-mcp/MCPServer の scrollTo/waitFor の失敗文)ので public
    ///
    /// **当たる相手を名指しする**: 部分一致は別の要素に当たりうる(Apple マップで「立川駅、立川市」を
    /// 外したとき `*立川駅、立川市*` は「西武立川駅、立川市」= 別の駅に当たる形だった)。
    /// 「would find it」とだけ言うと本命が見つかると読まれる
    /// 素のラベルとして外れたが、画面に **id がその文字と完全一致する要素**があるときの書き方の案内
    /// (`nav_collapse` と `#nav_collapse`)。素のラベル(`#`・型・値・祖先スコープ・相対なし)で、
    /// ラベルの完全一致が1つも無いときだけ。MCP も DSL もこれを呼ぶ(文言はここの1箇所)
    public static func idWrittenAsLabelHint(for locator: FlowLocator,
                                            in elements: [ElementInfo]) -> String? {
        guard let label = locator.label, !label.isEmpty,
              (locator.labelMatch ?? .exact) == .exact,
              locator.id == nil, locator.type == nil, locator.value == nil, locator.placeholder == nil,
              locator.scope?.isEmpty ?? true, locator.relative?.isEmpty ?? true,
              !elements.contains(where: { $0.label == label }),
              elements.contains(where: { $0.identifier == label }) else { return nil }
        return "\"\(label)\" is read as a label; an element with that id is on screen — write #\(label)"
    }

    /// スクロール探索を撃つ前の断り。素のラベルが画面に無く同じ文字の id が在るなら、払っても当たらない(探索の始点で決まる事実)。
    /// 判定は `idWrittenAsLabelHint` と同じ(DSL の探索と MCP の ft_scroll_to が探索の入口で共有)。`||` の代案・添字付きは対象外
    public static func idWrittenAsLabelRefusal(for locator: FlowLocator, fallbacks: [FlowLocator]?,
                                               in elements: [ElementInfo]) -> String? {
        guard fallbacks?.isEmpty ?? true, locator.index == nil,
              let hint = idWrittenAsLabelHint(for: locator, in: elements) else { return nil }
        return hint + " (nothing was scrolled: the id is already on the current screen, so swiping could not help)"
    }

    public static func partialMatchHint(for locator: FlowLocator,
                                        in elements: [ElementInfo]) -> String? {
        if let label = locator.label, !label.isEmpty,
           (locator.labelMatch ?? .exact) == .exact,
           !elements.contains(where: { $0.label == label }) {
            let hits = elements.filter { ($0.label ?? "").contains(label) }
            if let first = hits.first {
                return "present as a partial match: writing \"*\(label)*\" would find "
                    + partialMatchTarget(first, count: hits.count, name: first.label ?? "", quoted: true)
                    + inlineWordsNote(label: label, in: first)
            }
        }
        // id も同じ形で拾う。**記法は `#*foo*`**(docs/design/ の idContains)であって
        // `*foo*` ではない —— `*foo*` はラベルの部分一致なので id には一生当たらない
        if let id = locator.id, !id.isEmpty,
           (locator.idMatch ?? .exact) == .exact,
           !elements.contains(where: { $0.identifier == id }) {
            let hits = elements.filter { ($0.identifier ?? "").contains(id) }
            if let first = hits.first {
                return "present as a partial id match: writing \"#*\(id)*\" would find "
                    + partialMatchTarget(first, count: hits.count, name: first.identifier ?? "", quoted: false)
            }
        }
        return nil
    }

    /// 部分一致の相手が**もっと長い文**なら、それを押すと文の中心に当たる(探した語の上ではない)ことと、語の上を押す書き方
    /// (`linkText:`)を言う。言わないと `*利用規約*` に従った tap が段落の中心 = 別のリンクを押して ✅ になった
    /// (18周目 amax F1: E2EY-Android の文中リンクで 4/4)。文中リンクが載るのは文字の要素(`staticText`)だけ ——
    /// ボタン・行の部分一致(Apple マップの「西武立川駅、立川市」= 別の駅)に linkText を勧めると誤った助言になるので空
    static func inlineWordsNote(label: String, in element: ElementInfo) -> String {
        guard element.type == "staticText", let whole = element.label, whole != label,
              // 文の行・段落の形(横長)だけ。読み上げ用の長いラベルを持つ正方形のセル(カレンダーの日付 132x132 = 1:1)では、描かれているのは
              // 短い文字で中心を押すのが正しい。実測の文中リンクの段落は縦横比 7 以上(CMP 370x48・Flutter 379x41・RN 370x40・SwiftUI 365x33)。
              // 枠の無い木(高さ 0)は形で判断できないので従来どおり言う
              element.frame.height <= 0 || element.frame.width >= Self.inlineTextMinAspect * element.frame.height else { return "" }
        let selector = element.identifier.flatMap { $0.isEmpty ? nil : "#\($0)" } ?? "*\(label)*"
        return "; a tap on it lands on the middle of that whole text, not on these words — to tap the words inside it"
            + " (an inline link), write tap(\"\(selector)\", linkText: \"\(label)\")"
    }

    /// 文の行・段落と読む縦横比(幅 / 高さ)の下限。実測の段落の最小 7 と日付セルの 1 の間
    static let inlineTextMinAspect: Double = 2

    /// `tap("*語*")` のように語の部分一致で**もっと長い文字の要素**を引いた tap への注記(撃つ点は要素の中心 = 文の中心で、
    /// その語の上ではない)。段落の中の文中リンクを `*利用規約*` で書いた tap が中心の別のリンクを押して ✅ になった
    /// (19周目 im4 F1・iultra F1/F2: SwiftUI・CMP・E2EY で 15/15)。選び方は変えない(`*…*` は「含む要素」の意味)ので注記だけ。
    /// linkText を渡した tap・完全一致・正規表現には言わない
    public static func partialTextTapAdvisory(for locator: FlowLocator?, element: ElementInfo, linkText: String?) -> String? {
        guard linkText == nil, let locator, let label = locator.label, !label.isEmpty,
              let mode = locator.labelMatch, mode != .exact, mode != .matches else { return nil }
        let note = inlineWordsNote(label: label, in: element)
        return note.isEmpty ? nil : "matched only part of a longer text" + note
    }

    /// `型 "ラベル"` / `型 #id`(複数なら件数と先頭)。名指しであってセレクタではない(エスケープしない)
    private static func partialMatchTarget(_ element: ElementInfo, count: Int,
                                           name: String, quoted: Bool) -> String {
        let shown = SnapshotRenderer.truncate(FlowMatchMode.normalizeInvisibleCharacters(name), 40)
        let target = "\(element.type) " + (quoted ? "\"\(shown)\"" : "#\(shown)")
        return count == 1 ? target : "\(count) elements (first: \(target))"
    }

    /// 探している文字列が**隣り合う複数の要素に割れている**ときに、そのことを言う。
    ///
    /// Web の本文は `<span>` や強調で普通に割れる(受け手報告:
    /// 画面には出ている「2026年2月18日 改訂」が木では3ノードで、`*2026年2月18日*` が
    /// 両 OS とも空振りした)。**DOM 側は見た目で1つに見える文字を1件にまとめている**
    /// (`WebViewDOM.javaScript` の `addWriting`)が、文字のスタイルが違う・離れている・間に部品が
    /// 挟まる所は分ける。**畳めないものを無理に畳むと操作対象を潰す**ので、
    /// 木は変えずに「割れている」と言う。
    ///
    /// 出す条件は2つだけ: **①素の一致が1件も無い ②文書順で連続する 2〜4 件を繋ぐと含む**。
    /// 連結は「そのまま」と「空白を1つ挟む」の両方を見る(`<span>2026年</span><span>2月</span>` は
    /// 前者、`<b>改訂</b> <span>2026年</span>` は後者)
    public static func splitTextHint(for locator: FlowLocator,
                                     in elements: [ElementInfo]) -> String? {
        guard let needle = locator.label, !needle.isEmpty else { return nil }
        let target = FlowMatchMode.normalizeInvisibleCharacters(needle)
        guard !target.isEmpty else { return nil }
        // 素で当たるものがあるなら「割れている」の話ではない(近傍候補や部分一致ヒントの領分)
        let labels = elements.map { FlowMatchMode.normalizeInvisibleCharacters($0.label ?? "") }
        if labels.contains(where: { $0.contains(target) }) { return nil }

        // 文書順で連続する(空ラベルは飛ばす)要素の並び
        let sequence = elements.filter {
            !FlowMatchMode.normalizeInvisibleCharacters($0.label ?? "").isEmpty
        }
        func text(_ element: ElementInfo) -> String {
            FlowMatchMode.normalizeInvisibleCharacters(element.label ?? "")
        }
        // **少ない件数から探す**: 3件で足りるところを「先頭から4件」で答えると、
        // 関係の無い見出しまで「割れている部品」として名指ししてしまう
        for size in 2...Self.splitTextMaxPieces {
            guard sequence.count >= size else { break }
            for start in 0...(sequence.count - size) {
                let pieces = Array(sequence[start..<(start + size)])
                let texts = pieces.map(text)
                guard texts.joined().contains(target)
                        || texts.joined(separator: " ").contains(target) else { continue }
                let shown = texts.map { "\"\(SnapshotRenderer.truncate($0, 16))\"" }
                    .joined(separator: " + ")
                // **「まとめている要素に書け」と言わない**: ここへ来た時点で、全体を含む
                // ラベルを持つ要素は木に1つも無い(上のガード)。実例は表組みの行で、
                // 行そのものは要素として出ない(セルが別々に出る)。存在しない逃げ道を
                // 勧めると、利用者はそれを探して時間を捨てる(受け手データで判明)
                let sameLine = pieces.allSatisfy {
                    abs($0.frame.y - pieces[0].frame.y) <= Self.splitTextSameLineTolerance
                }
                let where_ = sameLine
                    ? " they sit on one line (separate cells of a row, most likely)"
                    : " they are separate elements"
                return "the text is split across \(size) elements (\(shown));"
                    + "\(where_), and no single element holds all of it"
                    + " — assert on one of them instead"
            }
        }
        return nil
    }

    /// 「割れている」と言うために繋いでみる最大件数。**多くすると偶然の連結で当たる** ——
    /// 4 件は「年 / 月日 / 改訂」のような分かれ方(受け手の実例は3件)を拾える最小限
    static let splitTextMaxPieces = 4

    /// 「同じ行に並んでいる」とみなす y のずれ(px/pt)。**行の高さより十分小さく**とる
    /// (受け手の実例はセル高 74 に対してずれ 0)。ここは見た目の説明にしか使わないので、
    /// 外しても照合の結果は変わらない
    static let splitTextSameLineTolerance: Double = 4

    /// ロケータのスコープ(`>>`)の最内の容器が木に在るか(スコープが無ければ偽)
    public static func scopeContainerResolves(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard let scope = step.locator?.scope, !scope.isEmpty else { return false }
        var pool = snapshot.elements
        for locator in scope {
            guard let (found, _) = matchDetailed(locator, elements: pool, screen: snapshot.screen, tree: snapshot.elements) else { return false }
            pool = scopeDescendants(of: found, in: snapshot.elements)
        }
        return true
    }

    /// スコープ `>>` の容器の子孫。**木に出した祖先の数(`ElementInfo.keptDepth`)で引く** —— `descendants` の depth は
    /// 出さなかった入れ物も数えるので、葉の直後に並ぶ「出さなかった兄弟の入れ物」の中身が葉の子孫に見え、
    /// 中身を持たない要素を容器にした `>>` が別の要素を押して ✅ になった。木に1つでも keptDepth の無い要素が
    /// あれば(ホストで組んだ木・固定コーパス)depth で引く。スコープを組む側(`SelectorNaming`)もこれを通す = 提案と解決が割れない
    public static func scopeDescendants(of element: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        guard element.keptDepth != nil, elements.allSatisfy({ $0.keptDepth != nil }) else {
            return descendants(of: element, in: elements)
        }
        guard let start = elements.firstIndex(where: { $0.ref == element.ref }),
              let own = elements[start].keptDepth else { return [] }
        var result: [ElementInfo] = []
        var index = elements.index(after: start)
        while index < elements.endIndex, let depth = elements[index].keptDepth, depth > own {
            result.append(elements[index])
            index = elements.index(after: index)
        }
        return result
    }

    /// 木に出した祖先(`keptDepth`)で引く本当の祖先を**近い順**に。木の全要素に keptDepth があるときだけ(無ければ nil =
    /// 呼び手は従来の depth の復元に任せる。XCUITest・in-app・Android は全要素に送る・固定コーパスとホストで組んだ木は無い)。
    /// 部分木は preorder で連続するので、本当の親は「直前にある keptDepth == 自分 - 1 の要素」と一意に決まる
    /// (`TapTargetGeometry.ancestors` の素の depth は出さなかった入れ物も数え、直前に並ぶ別の層を祖先に読む)。
    /// **親より浅い要素に先に当たったら nil**: ホストがブリッジの後に入れ物を外して keptDepth を詰め忘れると、本当の親が木に無く
    /// 手前の別の枝の要素を親に読む(ホストの外しは `SnapshotDedupe.removing` が部分木を下げて整合を保つ)
    public static func keptAncestors(of element: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo]? {
        guard elements.allSatisfy({ $0.keptDepth != nil }),
              let index = elements.firstIndex(where: { $0.ref == element.ref }),
              var want = elements[index].keptDepth else { return nil }
        var result: [ElementInfo] = []
        var cursor = index
        while want > 0 {
            want -= 1
            guard let found = elements[..<cursor].lastIndex(where: { ($0.keptDepth ?? 0) <= want }) else { return nil }
            guard elements[found].keptDepth == want else { return nil }
            result.append(elements[found])
            cursor = found
        }
        return result
    }

    /// 要素の子孫(スナップショットは pre-order + 元ツリーの depth を保つため、
    /// 直後から depth がその要素以下になるまでが子孫。3 ブリッジとも同じ規約で組み立てる
    /// [BridgeRouter.collect / InAppSnapshot.collect / SnapshotBuilder.collect])。
    /// **出さなかった入れ物の中身を、直前の葉の子孫に数えることがある**(depth を詰めないため)。
    /// スコープの解決は `scopeDescendants` を使う
    public static func descendants(of element: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        guard let start = elements.firstIndex(where: { $0.ref == element.ref }) else { return [] }
        var result: [ElementInfo] = []
        var index = elements.index(after: start)
        while index < elements.endIndex, elements[index].depth > element.depth {
            result.append(elements[index])
            index = elements.index(after: index)
        }
        return result
    }

    /// 相対セレクタ(`通知:rightSwitch`)の選択規則。**この 1 箇所が唯一の解釈者**で、
    /// 仕様は次の3条件のみ(調整値・閾値を持たない = 同じ画面なら常に同じ順序を返す):
    ///  1. 帯: 候補の中心が、基準の frame をその軸方向に無限に伸ばした帯に入る
    ///     (right/left なら中心 y が anchor の y..y+height、above/below なら中心 x が x..x+width)。
    ///     逆に基準の中心が候補の帯に入り、候補の手前の縁が基準の中心より先にある物も入る = 短い見出しのすぐ下の広い入力欄
    ///     (縁の条件は、基準を中に含む行や容器を「下」「右」と読まないため)
    ///  2. 向き: 候補の中心が基準の中心よりその方向にある
    ///  3. 順序: 条件を満たすものを方向軸の中心間距離の昇順に並べる。同距離はツリー順。
    ///     Web(`inWebPage` = `WebContent.contains`)では、基準を丸ごと含む物(基準の載ったカード)は最後 = カードの中の文字の「上のボタン」は、カード自身ではなくカードの中のボタン。
    ///     アプリでは、基準の帯に入る物が先・条件1の「逆」で入った物が後(書いてあるシナリオの指す先を変えない。
    ///     行の中の住所から行を指す `住所:above.clickable` が、囲む物を後にすると隣の行を指した)。
    /// 戻り値が空 = **解決失敗**。条件を満たす候補が無いとき「最も近いものを返す」ことはしない
    /// (レイアウトが変わったときに黙って別要素を掴ませないため)。序数(`:right(2)`)はこの並びの n 番目。
    /// 基準自身は候補から除く(基準の中の同じ文字・裏に隠れた候補・親子の数え方は `RelativeUnits`)。画面外要素は frame が丸められる環境があるため可視要素にのみ有効。
    static func directionalCandidates(_ candidates: [ElementInfo], anchor: ElementInfo,
                                      direction: FlowDirection, inWebPage: Bool) -> [ElementInfo] {
        let base = anchor.frame
        var scored: [(element: ElementInfo, late: Bool, distance: Double, order: Int)] = []
        for (order, candidate) in candidates.enumerated() where candidate.ref != anchor.ref {
            let frame = candidate.frame
            let inBaseBand: Bool   // 候補の中心が基準の帯に入る
            let baseInBand: Bool   // 基準の中心が候補の帯に入り、候補の手前の縁がその先にある
            let ahead: Bool
            let distance: Double
            switch direction {
            case .right, .left:
                inBaseBand = frame.centerY >= base.y && frame.centerY <= base.y + base.height
                baseInBand = base.centerY >= frame.y && base.centerY <= frame.y + frame.height
                    && (direction == .right ? frame.x >= base.centerX : frame.x + frame.width <= base.centerX)
                ahead = direction == .right
                    ? frame.centerX > base.centerX : frame.centerX < base.centerX
                distance = abs(frame.centerX - base.centerX)
            case .above, .below:
                inBaseBand = frame.centerX >= base.x && frame.centerX <= base.x + base.width
                baseInBand = base.centerX >= frame.x && base.centerX <= frame.x + frame.width
                    && (direction == .below ? frame.y >= base.centerY : frame.y + frame.height <= base.centerY)
                ahead = direction == .below
                    ? frame.centerY > base.centerY : frame.centerY < base.centerY
                distance = abs(frame.centerY - base.centerY)
            }
            guard inBaseBand || baseInBand, ahead else { continue }
            let late = inWebPage ? TapTargetGeometry.contains(frame, base) : !inBaseBand
            scored.append((candidate, late, distance, order))
        }
        return scored
            .sorted { ($0.late ? 1 : 0, $0.distance, $0.order) < ($1.late ? 1 : 0, $1.distance, $1.order) }
            .map(\.element)
    }
}

extension LocatorResolver {
    /// セレクタ(主・フォールバック)のスコープ(`>>`)の容器が in-app の木で解決できたのに子孫が空か。
    /// iOS の Compose の ScrollableTabRow・PullToRefreshBox は容器の直後に同じ枠の `other` が兄弟で並び子が浅い depth になるので
    /// `scopeDescendants` が空を返し、居る要素が「無い」に見える(DR-199)。**全ての notExist に照会を足すと遅い**ので、この形だけに絞る
    /// 中身を全部手前の窓に覆われて落とした WebView(`coveredWebViews`)は空に数えない(XCUITest の木は覆われた要素を残すので、照会すると居ることになる)
    static func scopeContainerIsChildless(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        ([step.locator] + (step.fallbacks ?? []).map { Optional($0) }).contains { locator in
            guard let locator else { return false }
            guard let container = LocatorResolver.childlessScopeContainer(of: locator, in: snapshot.elements) else { return false }
            return snapshot.coveredWebViews?.contains(container.ref) != true
        }
    }

    /// ロケータ列を順に照合し、最初に当たった要素を返す(`||` の規則)
    public static func matchFirst(_ locators: [FlowLocator], in snapshot: SnapshotResponse) -> ElementInfo? {
        var partOnly: ElementInfo?
        for locator in locators where partOnly == nil || locator.index != nil || !locator.isWeakForAssert {
            guard let element = LocatorResolver.match(locator, in: snapshot) else { continue }
            guard element.sentencePart == true else { return element }
            partOnly = partOnly ?? element
        }
        return partOnly
    }
}

extension FlowStep {
    /// 相手を指すロケータの全部(書いた順。先頭が本命、残りが `||` の代替)
    var locatorChain: [FlowLocator] { [locator].compactMap { $0 } + (fallbacks ?? []) }
}
