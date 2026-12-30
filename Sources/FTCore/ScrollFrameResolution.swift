// ScrollFrameResolution.swift
// scrollFrame のロケータを今の木で引く唯一の入口(DSL の探索・scroll 系・MCP の救済が共有する)

import Foundation

public enum ScrollFrameResolution {

    /// scrollFrame の容器。基本は `LocatorResolver.match`(先頭の一致)と同じ。
    /// **例外は1つ**: 添字・相対の無い指定が複数に当たり、先頭が scrollable を申告せず、子孫にも枠の内側にも
    /// scrollable が無い(= 払っても何も動かない)のに、ほかの一致が scrollable を申告しているときは、その先頭を採る。
    /// 実測(Apple マップの経路一覧): `#RoutePlanningOverviewViewController` が pageIndicator(先頭)と scrollView に当たり、
    /// 先頭を払って何も動かなかった。**「重なる scrollable」で除外しない** —— 先頭を包む外側の領域(同じ画面の
    /// `#IOSRoutePlanningOverview`)に当たって変わらなかった(実測)。コーパスで変わる画面は0件。
    /// **scrollable が1つも無い画面では変えない**(申告できないブリッジでは全部 nil で、先頭が動かないとは言えない)。
    /// 先頭も scrollable の重複(Apple マップの `#MUScrollableStackView` ×2)は区別する材料が無いので先頭のまま
    public static func resolve(_ locator: FlowLocator, in snapshot: SnapshotResponse) -> ElementInfo? {
        guard let first = LocatorResolver.match(locator, in: snapshot) else { return nil }
        guard locator.index == nil, locator.relative?.isEmpty ?? true,
              snapshot.elements.contains(where: { $0.scrollable == true }),
              first.scrollable != true,
              !LocatorResolver.descendants(of: first, in: snapshot.elements).contains(where: { $0.scrollable == true }),
              !snapshot.elements.contains(where: {
                  $0.ref != first.ref && $0.scrollable == true && first.frame.contains($0.frame)
              }),
              let scrollable = (LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen) ?? [])
                  .first(where: { $0.scrollable == true })
        else { return first }
        return scrollable
    }

    /// 払う軸(`vertical`)が決まっている呼び手(flick)の解決。`resolve` に加えて、**添字・相対の無い指定が複数に当たり、先頭が
    /// 払う軸と違う軸だけを申告する**ときは、払う軸を申告する最初の一致へ移す(型だけの `.other` が全画面の縦の列とページャに当たり、
    /// 先頭の縦の列を横に払って何も動かなかった)。**申告が無い・払う軸を申告する一致が無いときは `resolve` のまま**
    /// (木の形・型の名前から軸を補わない)。移したかは `skippedFirstPhrase` の位置で呼び手が注記する
    /// **向きの申告が無い木(in-app の CMP 等)では、容器自身が申告する内容の広さ(`scrollExtent`)でも同じことをする**:
    /// 先頭の中身が払う軸に見えている幅を越えず(送れない)、後ろの一致の中身がその軸に越える(送れる)ときだけ移す
    /// (実測 E2EX-CMP の iOS・inapp-boost: 縦の列 content 370x682 = visible 370x682・ページャ content 1850x240 > visible 370x240)。
    /// 広さが無い要素は送れるとも送れないとも言わない(従来どおり)
    public static func resolve(_ locator: FlowLocator, in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        guard let picked = resolve(locator, in: snapshot) else { return nil }
        guard locator.index == nil, locator.relative?.isEmpty ?? true else { return picked }
        let candidates = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen) ?? []
        if ScrollActionsAxis.declaresOnlyOtherAxis(picked.scrollActions, vertical: vertical),
           let onAxis = candidates.first(where: { $0.scrollable == true && ScrollActionsAxis.declares($0.scrollActions, vertical: vertical) }) {
            return onAxis
        }
        // ブリッジが軸を申告する木(Android の `scrollAxis`)は、先頭が別の軸と申告し払う軸と申告する一致があればそちらへ移す
        // (汎用の forward だけの RecyclerView が並ぶ画面で、先頭の横のチップ行を掴んで断らない)
        let wanted = vertical ? "vertical" : "horizontal"
        if let axis = picked.scrollAxis, axis != wanted,
           let onAxis = candidates.first(where: { $0.scrollable == true && $0.scrollAxis == wanted }) {
            return onAxis
        }
        if extentOverflows(picked, vertical: vertical) == false,
           let onAxis = candidates.first(where: { $0.scrollable == true && extentOverflows($0, vertical: vertical) == true }) {
            return onAxis
        }
        return picked
    }

    /// 広さを持たない木(XCUITest の木)で `resolve(_:in:vertical:)` を引く。広さの無い一致へ、`extentsFrom`(同じ画面の in-app の木 =
    /// 同じ pt の座標)で**枠が同じ(1pt 以内)要素がちょうど1つ**広さを持つときだけ、その広さを借りる(2つ以上なら割れうるので借りない)。
    /// 実測(E2EY-RN の iOS 入れ子・inapp-boost): in-app の型は全部 `other` で `.scrollView` が当たらず XCUITest の木で解くが、XCUITest の木は
    /// 向きも広さも申告せず、先頭の縦の一覧(370x701)を横に払った。in-app の木の同じ枠は縦の一覧 content 370 = visible 370・棚 740 > 370
    public static func resolve(_ locator: FlowLocator, in tree: SnapshotResponse, vertical: Bool,
                               extentsFrom inApp: SnapshotResponse) -> ElementInfo? {
        let donors = inApp.elements.filter { $0.scrollExtent != nil }
        guard !donors.isEmpty else { return resolve(locator, in: tree, vertical: vertical) }
        var borrowed = tree
        borrowed.elements = tree.elements.map { element in
            guard element.scrollExtent == nil else { return element }
            let same = donors.filter { sameFrame($0.frame, element.frame) }
            guard same.count == 1 else { return element }
            var copy = element
            copy.scrollExtent = same[0].scrollExtent
            return copy
        }
        guard let picked = resolve(locator, in: borrowed, vertical: vertical) else { return nil }
        return tree.elements.first { $0.ref == picked.ref } ?? picked
    }

    /// XCUITest の木で解いた容器を払ってよいか(DR-241 の照会の門)。in-app の木が scrollable を申告しているのに、その枠と同じ枠(1pt 以内)の
    /// scrollable が in-app に1つも無いなら false = アプリの中で動く容器ではない。実測: CMP の入れ子で XCUITest の scrollView は全画面
    /// (0,0 402x874)の1つだけ(in-app が中身 0x0 として外す Compose の容器)で、その中央の別の棚を払った(OI-448)。SwiftUI の `TabView(.page)`
    /// (XCUITest `collectionView#pager_main` 16,132 370x240)と RN の棚6つは in-app に同じ枠の scrollable がある。
    /// **in-app の木が scrollable を1つも申告しないときは true**(申告できない木で門にしない)
    public static func xcuitestFrameIsAppScroller(_ frame: FTRect, inApp: SnapshotResponse) -> Bool {
        let scrollers = inApp.elements.filter { $0.scrollable == true }
        guard !scrollers.isEmpty else { return true }
        return scrollers.contains { sameFrame($0.frame, frame) }
    }

    private static func sameFrame(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= 1 && abs(a.y - b.y) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    /// 容器の中身が払う軸に見えている広さを越えるか(1 = 端数の遊び。座標系は枠と同じ)。広さの申告が無ければ nil
    static func extentOverflows(_ element: ElementInfo, vertical: Bool) -> Bool? {
        guard let e = element.scrollExtent else { return nil }
        return vertical ? e.contentHeight > e.visibleHeight + 1 : e.contentWidth > e.visibleWidth + 1
    }

    /// 先頭を飛ばして採ったときの言い方(DSL の注記と MCP のヒントが共有する)。position は候補列の 0 始まり・文言は DSL の `[n]` と同じ 1 始まり
    public static func skippedFirstPhrase(_ position: Int) -> String {
        "match [\(position + 1)] (the first that scrolls — the first match does not scroll)"
    }

    /// scrollFrame に渡された要素が**自身はスクロールを申告せず**、申告した容器の中の行のとき、払う場所にすべき容器。
    /// 行は中身と一緒に動くので、行の枠で払うと回を重ねるごとに細く・画面の外へずれ「何も動かなかった」へ落ちる。
    /// 木で最も近い祖先を優先し(枠が行を収めるときだけ)、無ければ行を収める最小の申告容器。
    /// **要素が scrollable・申告した容器が収めない・子孫に scrollable がある(`resolve` の領分)ときは nil = 従来どおり**
    /// (Android の申告の無い一覧を変えない)。DSL の探索と MCP の ref 解決が共有する。
    /// **容器が払う向き(`vertical`)に行より長いときだけ**切り替える: 申告の無い横の列(CMP iOS のタブ列 `#stab_row`)は縦の一覧の
    /// 中にあり、縦の一覧へ切り替えると横に払えなかった(回帰で実測)。行の向きの長さは容器と同じなので外れる
    /// **要素の中身が枠の外へ続く(行が縁を跨ぐ・はみ出す)なら切り替えない** —— それは行ではなく申告の無い一覧(XCUITest の木の
    /// CMP の `#list_rows` / `#list_chat` は scrollable を申告せず、行が枠の外へはみ出す)。切り替えると画面全体の容器を払い「何も動かなかった」で赤になった(回帰で実測)。
    /// **縁の行を枠で切って載せる木(XCUITest の CMP)は縁を跨ぐ物が無い**ので、縁で切られた子の中身が同じ縁の外へ続くことでも一覧と見る
    /// (`clippedEdgeChildContinues`。回帰で実測: `#row_09` 16,678 370x14 = 下端 692 で切られ、その子の文字 696 は枠の外)
    /// 切られた子の中身が枠の中に収まる浅い切れ方は、等間隔に並ぶ同じ形の行の端の1つだけが短いことで見る(`edgeRowIsShorterThanItsStack`)
    /// **容器は払う向きへ動くと言えるものだけ**: 向きの申告が払う軸と違う側だけなら外し、横は申告か子の横の並びがあるときだけ(DR-190 と同じ。
    /// 画面全体の縦の容器へ横のページャ `#pager_main` を切り替え、横に払えなかった)
    public static func enclosingScrollable(of element: ElementInfo, in elements: [ElementInfo], vertical: Bool) -> ElementInfo? {
        let descendants = LocatorResolver.descendants(of: element, in: elements)
        guard element.scrollable != true,
              !descendants.contains(where: { $0.scrollable == true }),
              !ViewportCount.contentContinuesPastEdge(of: element, in: elements),
              !clippedEdgeChildContinues(descendants, of: element, vertical: vertical),
              !edgeRowIsShorterThanItsStack(descendants, of: element, vertical: vertical) else { return nil }
        func holds(_ c: ElementInfo) -> Bool {
            guard c.ref != element.ref, c.scrollable == true, c.frame.width > 0, c.frame.height > 0,
                  c.frame.contains(element.frame),
                  vertical ? c.frame.height > element.frame.height + 1 : c.frame.width > element.frame.width + 1,
                  !ScrollActionsAxis.declaresOnlyOtherAxis(c.scrollActions, vertical: vertical),
                  c.scrollAxis != (vertical ? "horizontal" : "vertical") else { return false }  // Android の申告(汎用の forward だけの横の RecyclerView)
            if !vertical, !ScrollActionsAxis.declares(c.scrollActions, vertical: false),
               ContainerGeometry.childrenFlow(of: c, in: elements) != .alongX { return false }
            return true
        }
        if let index = elements.firstIndex(where: { $0.ref == element.ref }),
           let ancestor = ContainerGeometry.nearestScrollableAncestor(of: element, at: index, in: elements),
           holds(ancestor) { return ancestor }
        return elements.filter(holds).min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// スクロールを申告しない要素の中身が枠の外へ続くか(申告の無い一覧の形。`enclosingScrollable` が行と見ない条件と同じ3つ)。
    /// MCP の ft_swipe の下書きが「申告が無い = スクロールしない領域」と決める前に見る(続くならスクロールしうる = 決めない)
    public static func contentContinuesPastFrame(of element: ElementInfo, in elements: [ElementInfo], vertical: Bool) -> Bool {
        let descendants = LocatorResolver.descendants(of: element, in: elements)
        return ViewportCount.contentContinuesPastEdge(of: element, in: elements)
            || clippedEdgeChildContinues(descendants, of: element, vertical: vertical)
            || edgeRowIsShorterThanItsStack(descendants, of: element, vertical: vertical)
    }

    /// 払う軸の縁で切られて載る子孫(枠の中で縁に接する)があり、その子孫の子孫が同じ縁の外へ続いているか(1 = 端数の遊び)。
    /// **「子孫が枠の外にある」だけに広げない** —— 深さで取る子孫が枠に収まらない木は普通にある(Android の Web の木の文字・リンク。
    /// 広げた版は実アプリのコーパスで行の切り替えを広く止めた)
    static func clippedEdgeChildContinues(_ descendants: [ElementInfo], of element: ElementInfo, vertical: Bool) -> Bool {
        let f = element.frame
        let slack = 1.0
        let (lo, hi) = vertical ? (f.y, f.y + f.height) : (f.x, f.x + f.width)
        func span(_ r: FTRect) -> (Double, Double) { vertical ? (r.y, r.y + r.height) : (r.x, r.x + r.width) }
        for (i, d) in descendants.enumerated() where d.frame.width > 0 && d.frame.height > 0 {
            let (dlo, dhi) = span(d.frame)
            guard dlo >= lo - slack, dhi <= hi + slack else { continue }
            let atLow = abs(dlo - lo) <= slack, atHigh = abs(dhi - hi) <= slack
            guard atLow != atHigh else { continue }  // 両縁に接する(枠いっぱい)子は切られたとは言えない
            var j = descendants.index(after: i)
            while j < descendants.endIndex, descendants[j].depth > d.depth {
                let g = descendants[j]
                if g.frame.width > 0, g.frame.height > 0 {
                    let (glo, ghi) = span(g.frame)
                    if atHigh ? ghi > hi + slack : glo < lo - slack { return true }
                }
                j = descendants.index(after: j)
            }
        }
        return false
    }

    /// 等間隔に並ぶ同じ形の子(深さ・型・直交する向きの位置と広さが同じ)のうち、**枠の縁に接する端の1つだけが他より短い**か = 縁で切られた行。
    /// 実測(iPhone SE の CMP `#list_rows` 下端 511): 切られた行 468〜511 は文字 486〜506 が枠の中に残り、`clippedEdgeChildContinues` では見えない。
    /// 画面全体の容器へ切り替え、一覧の枠の外 519 の行を「見つかった」にしてから隣の棚を押した。
    /// 限界: スクロールしない区画の最後の行を**外側の容器**が切った形も一覧と読む。最後の行だけ低いカード(副題が無い等)・id の無い見出しも同じ。
    /// 同じ長さの隣が2つ以上・間隔も同じ(1 = 端数の遊び)を求める —— カードの中の文字の並びは長さも間隔も揃わない
    static func edgeRowIsShorterThanItsStack(_ descendants: [ElementInfo], of element: ElementInfo, vertical: Bool) -> Bool {
        let slack = 1.0
        func along(_ r: FTRect) -> (lo: Double, hi: Double) { vertical ? (r.y, r.y + r.height) : (r.x, r.x + r.width) }
        func across(_ r: FTRect) -> (Double, Double) { vertical ? (r.x, r.width) : (r.y, r.height) }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= slack }
        let frame = along(element.frame)
        for edge in descendants where edge.frame.width > 0 && edge.frame.height > 0 {
            let e = along(edge.frame)
            let atLow = near(e.lo, frame.lo), atHigh = near(e.hi, frame.hi)
            guard atLow != atHigh else { continue }
            // 縁の子から内側へ向かう順。gap は隣との間
            let stack = descendants.filter {
                let s = along($0.frame)
                return $0.ref != edge.ref && $0.depth == edge.depth && $0.type == edge.type && near(across($0.frame).0, across(edge.frame).0)
                    && near(across($0.frame).1, across(edge.frame).1) && (atHigh ? s.hi <= e.lo + slack : s.lo >= e.hi - slack)
            }.sorted { atHigh ? along($0.frame).hi > along($1.frame).hi : along($0.frame).lo < along($1.frame).lo }
            guard stack.count >= 2 else { continue }
            // 隣どうしが同じ id(行の部品名)なのに縁の子だけ違うなら、一覧の行でなく見出し(実アプリのコーパス: 見出し 42.6 + 行 46.4 が2つ)
            if let id = stack[0].identifier, !id.isEmpty, stack[1].identifier == id, edge.identifier != id { continue }
            let (first, second) = (along(stack[0].frame), along(stack[1].frame))
            let length = first.hi - first.lo
            let gap = atHigh ? e.lo - first.hi : first.lo - e.hi
            let nextGap = atHigh ? first.lo - second.hi : second.lo - first.hi
            if near(second.hi - second.lo, length), near(gap, nextGap), e.hi - e.lo < length - slack { return true }
        }
        return false
    }

    /// 注記の見分けの鍵(`StepExecutor.scrollFrameSwitchNote` が読む)
    /// 渡した要素は行とは限らない(スクロールを申告しない CMP の一覧 `#list_rows` も来る)ので「行」と呼ばない(呼ぶと作成者が指定を誤ったと受け取った)
    static let enclosingScrollableMarker = "does not scroll itself and sits inside a scroll container"

    /// `enclosingScrollable` へ切り替えたときの注記(DSL と MCP が共有)
    public static func enclosingScrollableNote(frame: String, container: ElementInfo) -> String {
        "scrollFrame \(frame) " + enclosingScrollableMarker + ", which moves with the content — searched inside the container"
            + " [\(container.ref)] instead"
    }
}

extension ScrollFrameResolution {
    /// 明示 scrollFrame が「解決できない」ことの判定。**scrollContainer には委ねない** ——
    /// scrollContainer は殺しスイッチ(`FT_SCROLL_TARGET=legacy`)のとき常に nil を返すため、
    /// それを fail-fast の根拠にすると legacy 指定時に「セレクタが実在するのに matched nothing」
    /// と誤判定する。殺しスイッチ有効時は判定自体をスキップし、legacy 挙動へ流す。
    /// runScrollSearch(scrollTo/exist/notExist 系)と scroll/scrollToEdge/flick の両方から呼ぶ
    static func scrollFrameUnresolved(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard ScrollGeometry.coordinateScrollEnabled, let locator = step.scrollFrame else { return false }
        return ScrollFrameResolution.resolve(locator, in: snapshot) == nil
    }

    /// **明示した scrollFrame(locator)の部分木の外で当たったら、部分木の中で当たり直す**(当たらなければ match は nil =
    /// この回は見つからなかった)。部分木の外の一致は一覧の行ではないので、見切れの寄せ(`isClippedByViewport`)で
    /// 一覧の中を逆へ払うと、一覧ではなく外側(シート)を動かす。実測(Google マップの経路詳細・計測2周とも): シートの見出しの
    /// 「中央線」が #details_cardlist の上に見えていて、それを一覧の上に見切れた行と読んで指を下へ3回払い、シートを畳んでから
    /// 枠の外の見出しを「見つかった」と返した。nil = 絞らない(scrollFrame が無い・rect・解決できない・部分木が空 = 子を出さない構成・
    /// 元の一致が部分木の中・部分木の外にだけ居るページ番号の表示 = `pageIndicatorType`)。実アプリのコーパスでは、容器の枠の中で子孫でない要素は重ね物(キーボード・バー・見出し)だけだった
    struct ScrollFrameNarrowing {
        let match: (ElementInfo, FlowLocator?)?
    }

    static func matchInsideScrollFrame(_ step: FlowStep, matched element: ElementInfo,
                                       in snapshot: SnapshotResponse) -> ScrollFrameNarrowing? {
        guard step.scrollFrameRect == nil, let locator = step.scrollFrame,
              let container = ScrollFrameResolution.resolve(locator, in: snapshot) else { return nil }
        let inside = LocatorResolver.descendants(of: container, in: snapshot.elements)
        guard !inside.isEmpty, !inside.contains(where: { $0.ref == element.ref }) else { return nil }
        var scoped = snapshot
        scoped.elements = inside
        var local = step
        local.locator = step.locator.map { droppingOuterScopes($0, container: container, in: snapshot) }
        local.fallbacks = step.fallbacks?.map { droppingOuterScopes($0, container: container, in: snapshot) }
        if let match = LocatorResolver.resolve(step: local, in: scoped, strictForAssert: true, tree: snapshot.elements) {
            // 呼び手へ返す代替のロケータは書かれたとおりの形
            let used = match.1.map { found in
                local.fallbacks?.firstIndex(of: found).flatMap { step.fallbacks?[$0] } ?? found
            }
            return ScrollFrameNarrowing(match: (match.0, used))
        }
        return isOnlyPageIndicator(element, in: snapshot) ? nil : ScrollFrameNarrowing(match: nil)
    }

    /// scrollFrame 自身かその祖先を指すスコープは外す(部分木の中はもうそのスコープの中で、絞った一覧には容器が居ないので
    /// 残すと必ず不一致になる)
    private static func droppingOuterScopes(_ locator: FlowLocator, container: ElementInfo,
                                            in snapshot: SnapshotResponse) -> FlowLocator {
        guard var scope = locator.scope else { return locator }
        var pool = snapshot.elements
        while let first = scope.first,
              let (outer, _) = LocatorResolver.matchDetailed(first, elements: pool, screen: snapshot.screen, tree: snapshot.elements) {
            let below = LocatorResolver.scopeDescendants(of: outer, in: snapshot.elements)
            guard outer.ref == container.ref || below.contains(where: { $0.ref == container.ref }) else { break }
            scope.removeFirst()
            pool = below
        }
        var result = locator
        result.scope = scope.isEmpty ? nil : scope
        return result
    }

    /// ページ番号の表示の型名。**枠の外の一致のうちこれだけは見つかったにする** —— 一覧の行ではありえず、「3ページ目」になるまで送る探索では
    /// ページャの枠の外に置かれたこの表示が目印になる(外すと目的のページを通り過ぎて端まで送った。Apple マップの経路一覧)
    static let pageIndicatorType = "pageIndicator"

    /// 木にただ1つのページ番号の表示か。2つ以上あると、どれが scrollFrame のページャのものか言えない(隣のページャの「3ページ目」で1度も送らずに成功する)
    static func isOnlyPageIndicator(_ element: ElementInfo, in snapshot: SnapshotResponse) -> Bool {
        element.type == pageIndicatorType && snapshot.elements.filter { $0.type == pageIndicatorType }.count == 1
    }

    /// `element` が、明示した scrollFrame の部分木の外の(ただ1つの)ページ番号の表示か。true なら見切れを枠で量らない(枠の外に居るのが正しい位置)
    public static func isPageIndicatorOutsideFrame(_ element: ElementInfo, step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard isOnlyPageIndicator(element, in: snapshot), step.scrollFrameRect == nil, let locator = step.scrollFrame,
              let container = ScrollFrameResolution.resolve(locator, in: snapshot) else { return false }
        return !LocatorResolver.descendants(of: container, in: snapshot.elements).contains { $0.ref == element.ref }
    }

    /// 探索の1回の読みの解決(前向き・逆走査で同じ)。`outside` = 枠の外にだけ居て見つからなかった扱いにした一致(記録用)・
    /// `inTree` = 枠で絞る前に一致があったか
    static func searchMatch(_ step: FlowStep, in snapshot: SnapshotResponse)
        -> (match: (ElementInfo, FlowLocator?)?, outside: ElementInfo?, inTree: Bool) {
        // スクロール探索でも type+index フォールバックは誤検知のもとなので使わない
        guard let found = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) else { return (nil, nil, false) }
        guard let narrowed = matchInsideScrollFrame(step, matched: found.0, in: snapshot) else { return (found, nil, true) }
        return (narrowed.match, narrowed.match == nil ? found.0 : nil, true)
    }
}
