// TapTargetGeometry.swift
// 「その座標を撃つと本当に狙った物へ当たるか」を木の幾何だけで判定する共有ロジック。
// **MCP(RefGuard)と DSL(StepExecutor)の両方が使う** —— 別々に持つと、同じ画面で
// 「危ないタップ」の定義が食い違う(塗り順を PaintOrder へ寄せたのと同じ理由)。
//
// ここにあるのは**幾何と木の形だけ**で、警告するか・拒否するか・注記に留めるかは呼び出し側が決める。

import Foundation

public enum TapTargetGeometry {

    /// 完全包含でも「容器」とみなす面積比の下限。実測: app bar (0,0 1080x290) は画面
    /// (1080x2424) の約 12% で、これを容器扱いすると下に潜った行への遮蔽が丸ごと無警告になる。
    /// 全画面の toolbar/collectionView・`#AdditionalDimmingOverlay` は 100% なので下回らない
    public static let fullScreenContainerAreaRatio = 0.5

    /// 「見えている部分」を撃つと言えるだけの最小の幅・高さ。**単位は pt/dp**(物理では約 1.25mm。
    /// iOS の pt = 1/163 inch と Android の dp = 1/160 inch はほぼ同じ大きさなので同じ数で足りる)。
    /// 容器の推測が外れたときに、わずかな重なりへ突っ込まないための床。
    /// **木の単位へは呼び手が換算する**(`visibleTapRect(scale:)` = `AppDriver.pointScale`)——
    /// Android の木は px なので、そのまま比べると密度ぶん床が緩む
    static let minimumVisibleTapExtent: Double = 8

    /// タップを受け止める型(ブリッジの型語彙。`other` は含めない)
    public static let interactiveTypes: Set<String> = [
        "clickable", "button", "cell", "link", "switch", "checkBox", "radioButton", "tab",
    ]

    /// 対象の枠が画面の端を越えているか(木の事実だけ。覆いの有無は言わない = 覆われつつ端を越える形と見分けられない)。
    /// 縁の丸め差(1)は越えたと言わない。両端とも越えるなら大きい方
    public enum ScreenEdgeOverrun: Equatable {
        case below(edge: Double, screen: Double)
        case above(edge: Double, screen: Double)
    }

    public static func screenEdgeOverrun(of frame: FTRect, screen: FTRect) -> ScreenEdgeOverrun? {
        let below = (frame.y + frame.height) - (screen.y + screen.height)
        let above = screen.y - frame.y
        if below > 1, below >= above { return .below(edge: frame.y + frame.height, screen: screen.y + screen.height) }
        if above > 1 { return .above(edge: frame.y, screen: screen.y) }
        return nil
    }

    /// outer が inner を完全に含むか(縁の丸め差 1pt は許容)
    public static func contains(_ outer: FTRect, _ inner: FTRect) -> Bool {
        outer.x <= inner.x + 1 && outer.y <= inner.y + 1
            && outer.x + outer.width >= inner.x + inner.width - 1
            && outer.y + outer.height >= inner.y + inner.height - 1
    }

    /// 祖先を**近い順**に(preorder + depth から復元する)。
    /// `paintOrderIsReal`(`PaintOrder.isReal`)が true の木では、**z が対象より大きい候補を祖先と数えない**(本物の親は子より奥 = z が小さい。
    /// RN の Android のボトムシートの全画面の幕が、depth が浅いだけで背面の要素の祖先に化けた)。false(z の無い木・塗り順でない木)は今のまま
    public static func ancestors(of element: ElementInfo, in elements: [ElementInfo],
                                 paintOrderIsReal: Bool = false) -> [ElementInfo] {
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return [] }
        var depth = element.depth
        var result: [ElementInfo] = []
        for ancestor in elements[..<index].reversed() where ancestor.depth < depth {
            if paintOrderIsReal, let az = ancestor.z, let ez = element.z, az > ez { continue }
            result.append(ancestor)
            depth = ancestor.depth
        }
        return result
    }

    /// 自分・祖先・子孫の ref(preorder + depth から復元する)。**子孫は `LocatorResolver.scopeDescendants`(木に出した祖先の数)で引く** ——
    /// depth は出さなかった入れ物も数えるので、要素の直後に並ぶ別の層が子孫に見え、覆う側から外れる
    /// (E2EY-RN の半分のシート `slider` d16 が本文の一覧 d15 の子孫になり、一覧を払う窓からシートを外せなかった)。keptDepth の無い木は depth
    public static func lineage(of element: ElementInfo, in elements: [ElementInfo],
                               paintOrderIsReal: Bool = false) -> Set<Int> {
        var result: Set<Int> = [element.ref]
        result.formUnion(ancestors(of: element, in: elements, paintOrderIsReal: paintOrderIsReal).map(\.ref))
        result.formUnion(LocatorResolver.scopeDescendants(of: element, in: elements).map(\.ref))
        return result
    }

    /// 木の並び(preorder + depth)で葉か。**bulk 集約の前提**: 子を持つ要素を1行に畳むと
    /// 子の行だけが親を失って残る
    public static func isLeaf(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return true }
        let next = elements.index(after: index)
        return next >= elements.endIndex || elements[next].depth <= element.depth
    }

    /// ghost ではないが**別の物に当たったかもしれない**2形の注記。空文字なら心当たり無し。
    ///
    /// ghostWarning と同じ方針で**撃ってから言う**(拒否しない)。木の幾何だけでは
    /// 「本当に描かれているか」を決められないという結論は、この2形にも効く。
    /// **中身のどこでもない点を叩こうとしている**か。対話的でない容器(`other`)で、
    /// 子孫を持つのに**中心がそのどれの上にも無い**とき、タップは背後(地図・背景)へ抜ける。
    ///
    /// 実測(Google マップ Android): `#layers_fab_button` は全幅 (0,442 1080x157) の
    /// 非 clickable コンテナで、中身は右端の FAB 1つだけ。中心 (540,520) は地図の上にあり、
    /// `ft_tap` は "done" を返しながら**海上の座標にピンを落として place page を開いた**。
    /// 名前が `..._button` で終わるのでエージェントが選びがちな形。
    ///
    /// **子の中心へ寄せる自動補正はしない** —— 黙って別の物を叩くのと同じになる。
    /// 遮蔽でも ghost でも積み重なりでもないので、既存の3つには1つも掛からない
    public static func missesItsOwnContent(_ element: ElementInfo, in elements: [ElementInfo],
                                    screen: FTRect) -> ElementInfo? {
        guard element.type == "other" else { return nil }
        let children = LocatorResolver.descendants(of: element, in: elements)
        guard !children.isEmpty else { return nil }
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        func covers(_ e: ElementInfo) -> Bool {
            e.frame.x <= cx && cx <= e.frame.x + e.frame.width
                && e.frame.y <= cy && cy <= e.frame.y + e.frame.height
        }
        guard !children.contains(where: covers) else { return nil }
        guard !centreIsInContentGap(cx: cx, cy: cy,
                                    children.filter { contains(element.frame, $0.frame) })
        else { return nil }
        // **囲っている対話要素がタップを受け止めるなら黙る**: 中心が空白でも、外側の
        // 行やカードが clickable なら押した結果は妥当。**画面規模のものは数えない** ——
        // 地図やキャンバスは全画面 clickable で、そこへ抜けること自体が今回の実害
        // (実測: `#business_place_card` の中心は空白だが、包む place card が clickable で
        // 正しく開く。一方 `#layers_fab_button` を包むのは全画面の地図だけだった)
        let screenArea = screen.width * screen.height
        let absorbed = lineage(of: element, in: elements).contains { ref in
            guard ref != element.ref, let ancestor = elements.first(where: { $0.ref == ref }),
                  interactiveTypes.contains(ancestor.type), covers(ancestor) else { return false }
            let area = ancestor.frame.width * ancestor.frame.height
            return screenArea <= 0 || area < screenArea * fullScreenContainerAreaRatio
        }
        guard !absorbed else { return nil }
        // 「代わりにこれを狙え」は**自分の矩形の内側にある子**から選ぶ。木の depth だけで
        // 子孫を採ると、間引きの副作用で**視覚的に無関係な要素**が混ざる
        // (実測: `#search_omnibox_container` の子孫にページ下端のカード束が入っていた)
        return children
            .filter { contains(element.frame, $0.frame) }
            .max { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }
    }

    /// **文字だけの塊の隙間に中心が落ちた**か(子が全部 staticText・中心がその外接矩形の内側)。
    /// 文字の塊の隙間を押すと塊を載せた行が受けるので「背後へ抜けた」は言わない。
    /// 実測(Apple マップの経路カード): `#TitleLabel-SubtitleLabel` (38,723 201x46) の中心 (138,746) は
    /// 「54分」(38,723 48x25)の右の余白・「発車時刻…」(38,750 201x19)の 4pt 上に落ち、タップは
    /// 正しく詳細を開いたのに警告した。**緩めると真陽性まで黙る**(実アプリのコーパスで確認):
    /// 子までの距離(子の短辺未満)では `#footer_container` の FAB(中心から 111px・短辺 147)、
    /// 型を問わない外接矩形ではボタン群の隙間(`#MUActionGroupSectionView`・カメラのズーム切替)まで黙った
    static func centreIsInContentGap(cx: Double, cy: Double, _ children: [ElementInfo]) -> Bool {
        guard children.count >= 2,
              children.allSatisfy({ ElementInfo.normalizedType($0.type) == "staticText" })
        else { return false }
        let frames = children.map(\.frame).filter { $0.width > 0 && $0.height > 0 }
        guard frames.count >= 2 else { return false }
        let minX = frames.map(\.x).min()!, maxX = frames.map { $0.x + $0.width }.max()!
        let minY = frames.map(\.y).min()!, maxY = frames.map { $0.y + $0.height }.max()!
        return minX <= cx && cx <= maxX && minY <= cy && cy <= maxY
    }

    /// 入れ子の別アクションとみなす面積比の上限。**0.25** は実測で決めた:
    /// 行を丸ごと包み直すだけのラッパー(`#Maps.PlaceTableViewCell` の中の無名 button は 0.99)と、
    /// 行の主ラベル(`#MultiTextView` は 0.31〜0.49 で、押しても行と同じ場所が開く)を外し、
    /// **行の中に別の遷移先を持つ小さな帯**だけを残す値。実アプリのコーパス全数(18枚)に当てて
    /// 発火は1件(`#PinnedItemSection` の中心が `#PinnedTile` に乗る = 真陽性)
    public static let nestedActionAreaRatio = 0.25

    /// **自分の子孫が中心を横取りしている**か。`occluder` は祖先と子孫を除外するので
    /// (親子の重なりは正常な入れ子で、数えると何でも遮蔽になる)、この形を1つも捕まえない。
    ///
    /// 実測(Apple マップの検索候補): `#Maps.PlaceTableViewCell` (20,138 362x155) の
    /// 中心 (201,215) は、同じセルの中の `#FeaturedInMultipleGuidesContextLineItem`
    /// (80,202 205x18) の内側にある。ref タップは**場所カードではなくガイド一覧を開き**、
    /// 警告は一切出なかった(兄弟の重なりである `#FavoriteButton` × `#TransitDepartureRow` では
    /// 出ていたので、差は「子孫かどうか」だけだった)。
    ///
    /// **対話的な親にだけ言う**: 非対話の容器が中身を外す形は `missesItsOwnContent` の担当で、
    /// あちらは「中心がどの子にも乗らない」= ここと排他。両方に数えられることはない
    public static func nestedActionCoveringCentre(_ element: ElementInfo,
                                                  in elements: [ElementInfo]) -> ElementInfo? {
        guard interactiveTypes.contains(element.type) else { return nil }
        let area = element.frame.width * element.frame.height
        guard area > 0 else { return nil }
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        return LocatorResolver.descendants(of: element, in: elements)
            .filter { child in
                guard interactiveTypes.contains(child.type) else { return false }
                let f = child.frame
                guard f.width * f.height < area * nestedActionAreaRatio else { return false }
                return f.x <= cx && cx <= f.x + f.width && f.y <= cy && cy <= f.y + f.height
            }
            .min { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }
    }

    /// **スクロール容器の外へ送り出された要素**。返すのはその容器(名指しに使う)。
    ///
    /// `ContainerGeometry.isOutsideContainer` とは**容器の採り方が違う**: あちらは申告が無い
    /// Compose/Flutter のために「木の並びから容器を推測する」ので、推測が当たらない木では
    /// nil に落ちる。ここは逆に **`scrollable` を申告している祖先だけ**を見る ——
    /// 推測しないぶん取りこぼすが、当たったときは確実で、実アプリのコーパス全数で
    /// タップ対象の誤検知が0件だった。
    ///
    /// 実測(Apple マップの場所カード): カードを送ると `#MUScrollableStackView` (0,72 402x802) の
    /// **上へ抜けた行が frame ごと木に残る**(`#PlaceCollectionCell` (16,-169 171x217) 等)。
    /// 一覧では可視の行と見分けが付かず、ref タップは "done" を返して何も起きない
    ///
    /// **容器の外側の帯に固定された chrome は除く**(`ContainerGeometry.isChromePinnedOutside` の doc)。
    /// ここで見つかる `scroller` は定義上 `scrollable == true` を申告しているので、
    /// `containerIsViewport` は常に true(推測容器と違い viewport かどうかで悩む余地が無い)
    public static func outsideDeclaredScroller(_ element: ElementInfo,
                                               in elements: [ElementInfo],
                                               screen: FTRect) -> ElementInfo? {
        guard element.frame.width > 0, element.frame.height > 0 else { return nil }
        let chain = ancestors(of: element, in: elements)
        // **横一列の容器から上下にだけ外れた要素には、その容器を飛ばして次のスクロール容器で判定する**(`isOffTheRowAxis`。
        // 間引きで繋がっただけの偽の親なので、本当の親 = 外側の一覧の外に出た送り残しは見逃さない)
        guard let nearest = chain.firstIndex(where: { $0.scrollable == true }),
              let scrollerIndex = chain[nearest...].firstIndex(where: {
                  $0.scrollable == true && !isOffTheRowAxis(element, of: $0, in: elements)
              }) else { return nil }
        let scroller = chain[scrollerIndex]
        guard isKeptDescendant(element, of: scroller, in: elements) else { return nil }
        // 中間ノードの交わりを見るのは最寄りの容器より手前だけ(飛ばした容器より上は偽の親の祖先で、要素と交わらなくて当然)
        guard ScrollGeometry.intersection(element.frame, scroller.frame) == nil,
              chainIsTrustworthy(chain[..<nearest], for: element),
              !isDisplacedHorizontally(scroller.frame, screen: screen),
              hasSiblingsInside(at: element.depth, inside: scroller, in: elements),
              !ContainerGeometry.isChromePinnedOutside(element, container: scroller.frame,
                                                  containerIsViewport: true,
                                                  in: elements, screen: screen)
        else { return nil }
        return scroller
    }

    /// 要素の中心が、属する最寄りのスクロール容器の枠の外 = 容器に切られて見えない。可視性検証の赤に添える事実と、
    /// checkIsON / OFF が絵を分類器へ渡さない判定(`CheckStateImageEligibility`)に使う。
    /// 木だけで言える(容器と子孫の枠)。例: SUT Store のアカウント画面の `#btn_logout (16,717 370x43)` は容器 `(0,188 402x538)`
    /// (下端 726)の子孫で、文字は 728〜752 = 描かれない。送れば出るので「scrollTo で送る」と言える
    public static func centreOutsideScrollContainer(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard element.frame.width > 0, element.frame.height > 0,
              let scroller = ancestors(of: element, in: elements).first(where: { $0.scrollable == true }),
              scroller.frame.width > 0, scroller.frame.height > 0,
              isKeptDescendant(element, of: scroller, in: elements) else { return nil }
        let f = element.frame
        let centre = FTRect(x: f.x + f.width / 2, y: f.y + f.height / 2, width: 0, height: 0)
        return scroller.frame.contains(centre) ? nil : scroller
    }

    /// ブリッジの keptDepth で見て `element` が `container` の部分木に居るか(`LocatorResolver.scopeDescendants`)。
    /// 木に keptDepth の無い要素があれば(固定コーパス・ホストで組んだ木。3 ブリッジは全要素に送る)判断できないので true = 従来の depth の判定に任せる
    static func isKeptDescendant(_ element: ElementInfo, of container: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard container.keptDepth != nil, elements.allSatisfy({ $0.keptDepth != nil }) else { return true }
        return LocatorResolver.scopeDescendants(of: container, in: elements).contains { $0.ref == element.ref }
    }

    /// 要素と容器のあいだの復元した祖先(中間ノード)が、どれも要素の枠と交わるか。
    /// 実測(Emulator の E2EX/E2EY ホーム): 題名 d11 が容器(d9)の最後の子 nav_links(d10・y=1188)の
    /// 直後に出るが、本物の親(間のノード)は間引かれて木に無く、nav_links は題名(y=204)と交わらない。
    /// 入れ子の行は親の枠の中に描かれる(親子が離れて描かれる形は容器の外へ出た本物の行でも親子ごと動く)ので、
    /// **交わらない中間の祖先がいる = 復元した鎖は間引きで繋がっただけの嘘**。容器自身は対象外
    /// (容器の外に出た行は容器と交わらないのが本題)。枠が空の中間ノードは材料にしない
    static func chainIsTrustworthy(_ intermediates: ArraySlice<ElementInfo>, for element: ElementInfo) -> Bool {
        intermediates.allSatisfy { node in
            node.frame.width <= 0 || node.frame.height <= 0
                || ScrollGeometry.intersection(element.frame, node.frame) != nil
        }
    }

    /// 容器の枠が画面の左右にはみ出しているか(許容 1)。実測(iOS Simulator の遷移中の木):
    /// 旧画面の collectionView が (-121,0 402x874) にずれたまま、後ろに並ぶ新画面の要素(それより浅い
    /// 要素を挟まない)が全部その子孫に復元され、容器と交わらない要素に印が付いた(落ち着いた木では消える)。
    /// 画面からずれた viewport は遷移・ページ送りの途中で、中身の「外」を言う根拠にならない。縦は見ない
    /// (下端が画面外へ伸びるシートは正常にある)
    static func isDisplacedHorizontally(_ frame: FTRect, screen: FTRect) -> Bool {
        screen.width > 0
            && (frame.x < screen.x - 1 || frame.x + frame.width > screen.x + screen.width + 1)
    }

    /// **祖先を depth から復元するのは、ブリッジが中間ノードを間引くと嘘になる**
    /// (`clippingContainer` が同じ理由で「中に居る兄弟が2つ以上」を要求している)。
    ///
    /// 実測(Google マップ Android の検索結果): スポンサーカードの本文
    /// (`"5.0 星 (25)"` 等・depth 20〜22)は、カード容器が間引かれた結果、直前に並ぶ
    /// **写真カルーセル `#recycler_view` (0,975 1080x352)・depth 19** の子孫に見える。
    /// 本物の子は写真3枚(depth 24)だけで、本文は容器の外に落ちるため、素の判定では
    /// **10件まとめて「スクロールで抜けた」**になっていた。
    ///
    /// そこで「その depth の兄弟が2つ以上、容器の中に居る」ことを条件にする ——
    /// 間引きで繋がっただけの相手は、その depth の仲間が容器の中に1つも居ない
    static func hasSiblingsInside(at depth: Int, inside scroller: ElementInfo,
                                   in elements: [ElementInfo]) -> Bool {
        siblingsInside(at: depth, inside: scroller, in: elements).count >= 2
    }

    /// 容器の子孫のうち、その深さで容器と交わるもの(`hasSiblingsInside` と `isOffTheRowAxis` が共有する)
    static func siblingsInside(at depth: Int, inside scroller: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        LocatorResolver.descendants(of: scroller, in: elements)
            .filter { $0.depth == depth && ScrollGeometry.intersection($0.frame, scroller.frame) != nil }
    }

    /// 容器の中の兄弟(その深さ・容器と交わるもの)が**横一列**に並ぶ(全組が縦に重なり、横は重ならない)のに、要素は容器と
    /// 交わらず、横の範囲が重なったまま上下にだけ外れているか。横一列の容器は横に送るので、送り残しは左右へずれる ——
    /// 上下にだけ外れた要素はその容器の中身ではなく、間引きで繋がっただけ(`hasSiblingsInside` は兄弟の深さが偶然そろうと通る)。
    /// 実測(Google マップ Android の公共交通の経路一覧): 経路カード d23 の直前に条件の横カルーセル
    /// `#query_options_filter_carousel` d22 (0,1690 1280x144) が並び、その本物の子 Switch 4つも d23 だったので、
    /// 縦の一覧 `#directions_group_list` d19 の中の見えているカード2枚(子孫を含め12件)に scroll-leftover が付いた
    static func isOffTheRowAxis(_ element: ElementInfo, of scroller: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard ScrollGeometry.intersection(element.frame, scroller.frame) == nil else { return false }
        let inside = siblingsInside(at: element.depth, inside: scroller, in: elements)
        guard inside.count >= 2,
              // 容器が2行目を収められない高さのときだけ横一列と読む。縦のグリッドで見えている行が1行だけの形(兄弟は横に並ぶ)は、
              // 下へ押し出された本物の送り残しを持つ(ChromePinnedOutsideTests の2列グリッド)
              let shortest = inside.map(\.frame.height).min(), scroller.frame.height < shortest * 2 else { return false }
        func overlaps(_ a: Double, _ aLength: Double, _ b: Double, _ bLength: Double) -> Bool {
            a < b + bLength && b < a + aLength
        }
        for (index, a) in inside.enumerated() {
            for b in inside[(index + 1)...] {
                guard overlaps(a.frame.y, a.frame.height, b.frame.y, b.frame.height),
                      !overlaps(a.frame.x, a.frame.width, b.frame.x, b.frame.width) else { return false }
            }
        }
        return overlaps(element.frame.x, element.frame.width, scroller.frame.x, scroller.frame.width)
    }

    /// **プラットフォームに「引き当てられない」と言われて意味がある要素か**。
    ///
    /// ライブのクエリ(`GET /hittable`)は identifier / label + frame で**一意に**引き当てるので、
    /// **名前を持たない容器は覆いが無くても普通に引き当てられない** —— 実測(覆いの無い
    /// iOS 設定 root)で 53 要素中 12 件が unresolved だった。そのまま信号にすると
    /// 誤検知だらけになる。
    ///
    /// 操作可能型かつ名前を持つものに絞ると分離する: **13 画面・111 件で誤検知 0** /
    /// アプリスイッチャーで覆うと同じ画面の **12/12 が unresolvable**。
    /// 型の集合は `BridgeSnapshotThinning.operableTypes` の1箇所を使う(2つ目を作らない)
    public static func platformShouldResolve(_ element: ElementInfo) -> Bool {
        guard BridgeSnapshotThinning.operableTypes.contains(element.type) else { return false }
        let name = (element.identifier ?? "") + (element.label ?? "")
        return !FlowMatchMode.normalizeInvisibleCharacters(name).isEmpty
    }

    /// **撃つ前に言える「たぶん何も起きない/別の物に当たる」**を1文にする。空 = 心当たり無し。
    /// **帯の警告(`topSafeAreaAdvisory`)は最後** —— disabled・遮蔽などより具体的な事実を隠さない。
    /// **申告由来(keyboard → overlay window)を先頭**に合成する —— どちらも木の遮蔽判定では
    /// 原理的に拾えず(覆っている実体が `elements` に載っていない)、確度が最も高いため。
    /// `keyboardFrame` を渡さない呼び出しは disabled から始まる。
    ///
    /// 判断はしない —— 呼び出し側が注記に混ぜるか警告にするかを決める。
    /// DSL は**ステップ注記**に混ぜる(失敗にはしない): 無効な要素をわざと叩いて
    /// 「反応しないこと」を確かめる書き方は正当で、`enabledIsFalse` も用意されている。
    ///
    /// keyboard/disabled は座標に依らず言えるので先頭に残す。座標に依る残り(zero-frame〜sliver)は
    /// `occlusionAdvisory` へ委ねる(実測は各判定関数の doc を参照)
    /// **`overlayWindows` に既定値を置かない** —— 呼び忘れはコンパイルで止める。
    /// 申告が無い経路(iOS・旧ブリッジ)は呼び出し側が `.none` を明示的に渡す
    public static func advisory(for element: ElementInfo, in elements: [ElementInfo],
                                screen: FTRect,
                                keyboardOcclusion: KeyboardOcclusion,
                                overlayWindows: OverlayWindowOcclusion,
                                safeAreaTop: SafeAreaTop,
                                isAndroid: Bool,
                                framework: AppUIFramework?) -> String? {
        advisoryResult(for: element, in: elements, screen: screen, keyboardOcclusion: keyboardOcclusion,
                       overlayWindows: overlayWindows, safeAreaTop: safeAreaTop,
                       isAndroid: isAndroid, framework: framework).text
    }

    /// `advisory` の答えに、名指しを抑えたか(`OccluderNaming`)を添える。抑えたかは座標の段まで届いたときだけ言う
    public static func advisoryResult(for element: ElementInfo, in elements: [ElementInfo],
                                      screen: FTRect,
                                      keyboardOcclusion: KeyboardOcclusion,
                                      overlayWindows: OverlayWindowOcclusion,
                                      safeAreaTop: SafeAreaTop,
                                      isAndroid: Bool,
                                      framework: AppUIFramework?) -> OcclusionAdvisory {
        advisoryResult(for: element, in: elements, screen: screen, keyboardOcclusion: keyboardOcclusion,
                       overlayWindows: overlayWindows, safeAreaTop: safeAreaTop,
                       naming: OccluderNamingContext(isAndroid: isAndroid, framework: framework, paintRanks: nil))
    }

    /// `naming` に塗り順の答え(DR-235)を載せられる版。OS とアプリの答えは `naming` の欄を使う
    public static func advisoryResult(for element: ElementInfo, in elements: [ElementInfo],
                                      screen: FTRect,
                                      keyboardOcclusion: KeyboardOcclusion,
                                      overlayWindows: OverlayWindowOcclusion,
                                      safeAreaTop: SafeAreaTop,
                                      naming: OccluderNamingContext) -> OcclusionAdvisory {
        if let early = keyboardOcclusion.advisory(for: element)
            ?? overlayWindows.advisory(for: element)
            ?? disabledAdvisory(for: element) {
            return OcclusionAdvisory(text: early, namingSuppressed: false)
        }
        let occ = occlusionAdvisoryResult(for: element, in: elements, screen: screen, naming: naming)
        return OcclusionAdvisory(
            text: occ.text ?? topSafeAreaAdvisory(for: element, safeAreaTop: safeAreaTop, screen: screen),
            namingSuppressed: occ.namingSuppressed)
    }

    /// 文言と、覆いの名指しを抑えたか(`advisoryKindResult.namingSuppressed`)
    public struct OcclusionAdvisory {
        public let text: String?
        public let namingSuppressed: Bool
    }

    /// **座標に依る警告の優先順チェーン、当たった形**(強い事実から先に、最初の1件だけ)。
    /// `occlusionAdvisory`(DSL)と `RefGuard.overlapWarning`(MCP)は**両方これを呼ぶ**
    /// —— 順序と当たり判定はここに1箇所だけ置き、文言は呼び出し側がそれぞれ持つ
    /// (同じ判定に対して言い回しが違うため。詳細は各呼び出し側)
    public enum TapAdvisoryKind {
        case zeroFrame
        /// 枠が画面の原点に貼り付いた小さな要素 = 描かれている位置が申告されていない(`isPinnedToScreenOrigin`)
        case originPinned
        case offscreen
        case scrolledOut(ElementInfo)
        case overlayCovering(ElementInfo)
        case missedContent(ElementInfo)
        case nestedAction(ElementInfo)
        case stacked
        case clippedByContainer(ElementInfo)
        /// 中の文字の子だけが床より薄く潰れている(容器の縁が木に無い形。`collapsedLabelInside`)
        case collapsedLabel(ElementInfo)
        case sliver
    }

    /// `advisoryKindResult` の答え。`namingSuppressed` = overlayCovering の段が覆いを見つけたが、名指してはいけない組
    /// (`OccluderNaming`)だったので飛ばした(後段の答えは今どおり評価した結果)。呼び手が事実として残す
    public struct TapAdvisoryResult {
        public let kind: TapAdvisoryKind?
        public let namingSuppressed: Bool
    }

    /// **座標に依る警告の優先順チェーン**(強い事実から先に、最初の1件だけ)。
    /// 順序: zeroFrame → originPinned → offscreen → scrolledOut → overlayCovering → missedContent →
    /// nested → stacked → clippedByContainer → collapsedLabel → sliver。**frame の中心を撃つ経路でしか言えない**
    /// (`TapTargetGeometry.visibleTapRect` で寄せた場合は呼ばない —— 撃つ点が変わるので嘘になる)。
    /// **`naming` に既定値を置かない**: 偽の組は overlayCovering の段だけ飛ばす(後段は今どおり)。
    /// 撃ち方に使う呼び手は `.alwaysName` を渡す
    /// `paintOrderIsReal` = `PaintOrder.isReal`(覆いの探索で z の逆転した「祖先」を除く。`ancestors`)。既定 false = 渡さない呼び手は従来どおり
    public static func advisoryKind(for element: ElementInfo, in elements: [ElementInfo],
                                    screen: FTRect, naming: OccluderNamingContext,
                                    paintOrderIsReal: Bool = false) -> TapAdvisoryKind? {
        advisoryKindResult(for: element, in: elements, screen: screen, naming: naming,
                           paintOrderIsReal: paintOrderIsReal).kind
    }

    public static func advisoryKindResult(for element: ElementInfo, in elements: [ElementInfo],
                                          screen: FTRect, naming: OccluderNamingContext,
                                          paintOrderIsReal: Bool = false) -> TapAdvisoryResult {
        var suppressed = false
        func result(_ kind: TapAdvisoryKind?) -> TapAdvisoryResult {
            TapAdvisoryResult(kind: kind, namingSuppressed: suppressed)
        }
        if element.frame.width <= 0 || element.frame.height <= 0 { return result(.zeroFrame) }
        if isPinnedToScreenOrigin(element, screen: screen) { return result(.originPinned) }
        if offscreenAdvisory(for: element, screen: screen) != nil { return result(.offscreen) }
        if let scroller = outsideDeclaredScroller(element, in: elements, screen: screen) {
            return result(.scrolledOut(scroller))
        }
        if let chosen = OcclusionGeometry.overlayCovering(element, in: elements, screen: screen,
                                                          paintOrderIsReal: paintOrderIsReal),
           // 塗り順が「覆いは奥」と答えた組は同じ点の他の候補で見直し、全部が奥なら疑いごと外す(DR-235)
           let over = naming.reconsideredCover(chosen, target: element, candidates: OcclusionGeometry.overlayCoverings(
               element, in: elements, screen: screen, paintOrderIsReal: paintOrderIsReal)) {
            if naming.mayName(over, element) { return result(.overlayCovering(over)) }
            suppressed = true
        }
        if let inner = missesItsOwnContent(element, in: elements, screen: screen) {
            return result(.missedContent(inner))
        }
        if let nested = nestedActionCoveringCentre(element, in: elements) {
            return result(.nestedAction(nested))
        }
        if OcclusionGeometry.stackedRefs(elements).contains(element.ref) { return result(.stacked) }
        if let container = clippedAtContainerEdge(element, in: elements) {
            return result(.clippedByContainer(container))
        }
        if let label = collapsedLabelInside(element, in: elements) {
            return result(.collapsedLabel(label))
        }
        if isClippedSliver(element, screen: screen) { return result(.sliver) }
        return result(nil)
    }

    /// 枠が画面の原点(±0.5)から始まり、幅が画面の半分未満・高さが 1/4 未満の要素か。実測(iPhone SE3・XCUITest・メモの編集中):
    /// チェックリストのチェックボックスが `(0,0 25x25)` で返り、ref の tap がステータスバーの「◀前のアプリ」を押してアプリが背面へ回った。
    /// 固定コーパス(実アプリ 53 画面)にこの形の要素は 0 件 = 描かれた位置としての原点ではない。全画面の容器・本文(幅か高さが大きい)は外れる。
    /// 要素へ撃つ操作は断る(DR-203。`StepExecutor.originPinnedRefusal`・MCP の `aboveScreenRefusal`)
    public static func isPinnedToScreenOrigin(_ element: ElementInfo, screen: FTRect) -> Bool {
        let f = element.frame
        return screen.width > 0 && screen.height > 0
            && abs(f.x - screen.x) <= 0.5 && abs(f.y - screen.y) <= 0.5
            && f.width < screen.width / 2 && f.height < screen.height / 4
    }

    /// 縁で切り詰められた高さの実質的な下限差(pt/dp)。**4pt 以下は丸め・padding の差**として
    /// 広さの根拠にしない(実測: 実機 iPhone 13 の witness で同型ボタン間の丸め差は
    /// 数pt 未満、48→43 の 5pt が有意)
    static let containerEdgeShortfallFloor: Double = 4

    /// 「行の高さ」を借りてよい兄弟の幅の比(両方向)。同じ列に並ぶ行は幅が揃う(実測: ログアウト
    /// 358=358・Android 設定行 1080=1080)が、幅 22 の「広告」バッジは同じ depth の
    /// リンク(幅 41〜176)と高さを比べる意味が無い(ios-browser_nationwide で誤検知になった形)
    static let sameRowWidthRatio: Double = 0.8

    /// **容器の縁で切り詰められたタップ対象**(返すのは容器 = 名指し用)。
    ///
    /// 実測(実機 iPhone 13, 390x844, XCUITest, Compose): アカウント画面の
    /// `#screen_account` (0,47 390x683) の下端で `button "ログアウト" id=btn_logout` が
    /// 43pt(スクロール前は 48pt)しか報告されない —— 同じ画面の他のボタンは56/48pt。
    /// 中心 (195,708)・(195,725) いずれを撃っても何も起きなかった(ブリッジは frame を
    /// **容器で切ってから**送るので、overflow していた分の座標はどこにも残らず、
    /// `isClippedByViewport` も `straddleJump` も既存の遮蔽判定も1つも発火しない)。
    ///
    /// **「縁が一致 + 高さ不足」でしか判定できない**(overflow を直接見る手が無い)。
    /// 高さ不足の根拠(shortfall witness)は2通り: ⒜ 同じ depth・同じ型の兄弟が2件以上、
    /// 容器の中に収まっていて自分より `containerEdgeShortfallFloor` を超えて高い
    /// (「本来の行の高さ」を他の行から推測する)/ ⒝ 子孫のラベルが同じ縁で
    /// `TapTargetGeometry.minimumVisibleTapExtent` 未満に潰れている(実測: `#btn_save` (16,759 358x48)
    /// の中の staticText "保存" (181,755 28x3) — 行自体は普通の高さでも中の文字だけが
    /// 縁で潰れる形。⒜ が使えない)。
    ///
    /// 撃つのは止めない。警告のほか、下端の見切れを戻す送りの判定にも使う(`bottomEdgeClip`)
    static func clippedAtContainerEdge(_ element: ElementInfo,
                                       in elements: [ElementInfo]) -> ElementInfo? {
        guard platformShouldResolve(element) else { return nil }
        return containerClippingAnyType(element, in: elements)
    }

    /// `clippedAtContainerEdge` の型の門(押せる型・名前あり)を通さない版。ランチャーのアイコンは staticText で門に掛からないが、
    /// 縁で切れた行を戻す(`StepExecutor.revealClippedAppIcon`)には要る。警告には使わない(門の理由は clippedAtContainerEdge の doc)
    static func containerClippingAnyType(_ element: ElementInfo,
                                         in elements: [ElementInfo]) -> ElementInfo? {
        // **容器は「要素を幾何的に含む祖先」を近い順に**(`ContainerGeometry.clippingContainer` は
        // 使わない): あちらの「直前で depth が浅い要素 = 親」の近似は、平坦化された Compose の木で
        // 直前の見出しラベル(実測: `staticText "アカウント"` d11・95x22)を親と誤認して nil を返す。
        // 含んでいない祖先は縁の一致を論じる相手ではない
        let candidates = ancestors(of: element, in: elements).filter {
            $0.frame.width > 0 && $0.frame.height > 0 && contains($0.frame, element.frame)
        }
        for container in candidates
        where clippedAtEdge(of: container.frame, element: element, in: elements) {
            return container
        }
        return nil
    }

    private static func clippedAtEdge(of containerFrame: FTRect, element: ElementInfo,
                                      in elements: [ElementInfo]) -> Bool {
        flushClippedEdges(of: containerFrame, element: element, in: elements) != nil
    }

    /// 容器の上端/下端に付いた(≤1)うえで高さ不足の根拠(`clippedAtContainerEdge` の ⒜ ⒝)がある縁。無ければ nil。
    /// 判定の実装はここ1つ(警告・`bottomEdgeClipLift`・スクロール探索の見切れの門 `flushClipEstimate` が共有する)
    public static func flushClippedEdges(of containerFrame: FTRect, element: ElementInfo,
                                         in elements: [ElementInfo]) -> (top: Bool, bottom: Bool)? {
        let elementBottom = element.frame.y + element.frame.height
        let containerBottom = containerFrame.y + containerFrame.height
        let atBottom = abs(elementBottom - containerBottom) <= 1
        let atTop = abs(element.frame.y - containerFrame.y) <= 1
        guard atBottom || atTop else { return nil }

        if shortfallWitnesses(of: containerFrame, element: element, in: elements).count >= 2 { return (atTop, atBottom) }

        let tol = 1.0
        let collapsedChildAtEdge = LocatorResolver.descendants(of: element, in: elements).contains { child in
            guard let label = child.label,
                  !FlowMatchMode.normalizeInvisibleCharacters(label).isEmpty,
                  child.frame.height < TapTargetGeometry.minimumVisibleTapExtent,
                  child.frame.x >= element.frame.x - tol,
                  child.frame.x + child.frame.width <= element.frame.x + element.frame.width + tol
            else { return false }
            let childBottom = child.frame.y + child.frame.height
            return (atBottom && abs(childBottom - containerBottom) <= 1)
                || (atTop && abs(child.frame.y - containerFrame.y) <= 1)
        }
        return collapsedChildAtEdge ? (atTop, atBottom) : nil
    }

    /// 高さ不足の根拠 ⒜: 同じ depth・同じ型・同じ行幅で、容器の中に収まり自分より `containerEdgeShortfallFloor` を超えて高い兄弟
    private static func shortfallWitnesses(of containerFrame: FTRect, element: ElementInfo,
                                           in elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter { sibling in
            sibling.ref != element.ref && sibling.depth == element.depth
                && sibling.type == element.type && contains(containerFrame, sibling.frame)
                && sibling.frame.height > element.frame.height + containerEdgeShortfallFloor
                && sameRowWidth(sibling.frame.width, element.frame.width)
        }
    }

    /// **スクロール探索の見切れの門用**: 枠が「容器の縁に付くまで切り詰められた」行(Flutter の in-app の木は見切れた行の枠を
    /// 見えている部分へ詰めて出す。実測 `#msg_50 (0,186 402x22)` の容器 `list_chat (0,186 402x616)`・兄弟は 56)の
    /// **切られる前の枠の推定**を載せた要素を返す(上端に付く = 欠けは上・下端に付く = 欠けは下。高さは背の高い兄弟の最大)。
    /// 根拠は兄弟の高さ(⒜)だけ = 子のラベルが潰れた形(⒝)は欠けた高さを言えないので nil。両縁に付く・縁に付かない・
    /// 同じ高さの行が縁に付いただけの形(兄弟が背高でない)も nil
    public static func flushClipEstimate(of containerFrame: FTRect, element: ElementInfo,
                                         in elements: [ElementInfo]) -> ElementInfo? {
        guard let edges = flushClippedEdges(of: containerFrame, element: element, in: elements),
              edges.top != edges.bottom else { return nil }
        let taller = shortfallWitnesses(of: containerFrame, element: element, in: elements)
        guard taller.count >= 2, let rowHeight = taller.map(\.frame.height).max() else { return nil }
        var estimate = element
        let missing = rowHeight - element.frame.height
        if edges.top { estimate.frame.y -= missing }
        estimate.frame.height = rowHeight; estimate.visibleFrame = nil  // 申告の可視域は元の枠に対するもの
        return estimate
    }

    /// **容器の縁が木に無いまま切られた押せる要素**: 中の文字の子(ラベルあり・要素の幅の内側)の高さだけが
    /// `minimumVisibleTapExtent` 未満に潰れている。XCUITest の木は CMP の容器を全画面 `scrollView (0,0 402x874)` と申告するので
    /// `clippedAtContainerEdge` の「縁の一致」が成り立たない(実測・SUT Store の住所フォーム・xcuitest モード:
    /// `button "保存" id=btn_save (16,789 370x48)` の中の `staticText "保存" (187,801 28x4)`。中心を押しても保存されない =
    /// 中心は見えている帯の外)。in-app の木では同じボタンの下端が容器の下端に張り付き、こちらより前の段で拾う。
    /// 高さ 0 の子は数えない(描かれていない子を「潰れた」と言わない)。要素が床の2倍に満たなければ言わない(要素ごと小さい)。
    /// 固定の実アプリのコーパスで発火は1件(Android の画面の最下端で切れた行 = 真陽性。`SweepHarnessTests` が件数で固定)。
    /// Android は文言を弱める(枠が見えている所に切られて届く)。床は pt の値のまま = px の Android の木では出にくい(漏れる側・誤って出す側ではない)。**警告専用**
    static func collapsedLabelInside(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard platformShouldResolve(element),
              element.frame.height >= 2 * minimumVisibleTapExtent else { return nil }
        let tol = 1.0
        return LocatorResolver.descendants(of: element, in: elements).first { child in
            guard let label = child.label,
                  !FlowMatchMode.normalizeInvisibleCharacters(label).isEmpty,
                  child.frame.height > 0,
                  child.frame.height < minimumVisibleTapExtent,
                  child.frame.x >= element.frame.x - tol,
                  child.frame.x + child.frame.width <= element.frame.x + element.frame.width + tol,
                  child.frame.y >= element.frame.y - tol,
                  child.frame.y + child.frame.height <= element.frame.y + element.frame.height + tol
            else { return false }
            return true
        }
    }

    static func sameRowWidth(_ a: Double, _ b: Double) -> Bool {
        guard a > 0, b > 0 else { return false }
        return min(a, b) / max(a, b) >= sameRowWidthRatio
    }

    /// `clippedByContainer` の文言専用: 当たった縁が下端か(判定自体は
    /// `clippedAtContainerEdge` で確定済みなので、ここは表示のための再計算)
    public static func isClippedAtBottomEdge(_ element: ElementInfo, container: ElementInfo) -> Bool {
        abs((element.frame.y + element.frame.height)
            - (container.frame.y + container.frame.height)) <= 1
    }

    /// **DSL 用の文言**(ステップ注記なので主語は "the target")。`advisoryKind` の kind ごとに
    /// 写すだけで、判定そのものはしない
    public static func occlusionAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                         screen: FTRect, isAndroid: Bool, framework: AppUIFramework?) -> String? {
        occlusionAdvisoryResult(for: element, in: elements, screen: screen,
                                isAndroid: isAndroid, framework: framework).text
    }

    public static func occlusionAdvisoryResult(for element: ElementInfo, in elements: [ElementInfo],
                                               screen: FTRect, isAndroid: Bool,
                                               framework: AppUIFramework?) -> OcclusionAdvisory {
        occlusionAdvisoryResult(for: element, in: elements, screen: screen,
                                naming: OccluderNamingContext(isAndroid: isAndroid, framework: framework, paintRanks: nil))
    }

    /// `naming` に塗り順の答え(DR-235)を載せられる版。OS とアプリの答えは `naming` の欄を使う
    public static func occlusionAdvisoryResult(for element: ElementInfo, in elements: [ElementInfo],
                                               screen: FTRect, naming: OccluderNamingContext) -> OcclusionAdvisory {
        let result = advisoryKindResult(for: element, in: elements, screen: screen, naming: naming,
                                        paintOrderIsReal: PaintOrder.isReal(in: elements, isAndroid: naming.isAndroid,
                                                                            framework: naming.framework))
        let named = result.kind.flatMap { occlusionAdvisoryText(kind: $0, for: element, in: elements, screen: screen,
                                                                naming: naming) }
        return OcclusionAdvisory(
            text: named ?? (result.namingSuppressed ? unnamedCoverCaution : nil),
            namingSuppressed: result.namingSuppressed)
    }

    /// 名指しを抑えた(`OccluderNaming`)ときの、相手を名指さない注意(DR-230)。覆いの判定は何かを中心の手前に見つけているが、
    /// この木では手前がどちらか分からないので相手の名前は言わない。後段に言うことが無いときだけ出す
    public static let unnamedCoverCaution = "the target's centre may be covered by another element (this app's"
        + " accessibility tree does not tell which one is drawn in front), so this may have hit that element instead"

    /// 覆いが文字の型で、枠が対象の1.5倍以上の高さ = 折り返した文字の外接矩形(2行ぶんの枠が1行目のリンクの中心を含む形。Android の Flutter の文中リンク)。
    /// 本当に覆う文字との区別は木の枠だけでは付かない(塗り順が無い)ので、判定は変えず文言だけで可能性を言う。
    /// アプリの VM サービスの答えで同じ段落の片と分かれば、同じ比で折り返しを決めて疑いごと外す(`PaintRankAnswer.coverIsWrappedTextOfSameRun`)。
    /// 1.5 = 1行と2行の枠の高さの比の手前。Flutter の片の枠は字の外へ各辺 4 論理px 膨らむ(実測: 20 の行が 28・2行が 47)ので
    /// 比は (2L+8)/(L+8)= 行の高さ L が 8 で 1.5、20 で 1.7。8 論理px 未満の字は2行でも届かない(外さない・添え書きを付けない側)
    static let wrappedTextHeightRatio = 1.5

    static func wrappedTextCaveat(over: ElementInfo, target: ElementInfo) -> String {
        guard OcclusionEligibility.isTextType(over.type), target.frame.height > 0,
              over.frame.height >= target.frame.height * wrappedTextHeightRatio else { return "" }
        return " (its frame spans more than one line, so it may be the wrapped continuation of the same text"
            + " rather than something drawn over the target)"
    }

    private static func occlusionAdvisoryText(kind: TapAdvisoryKind, for element: ElementInfo,
                                              in elements: [ElementInfo], screen: FTRect,
                                              naming: OccluderNamingContext) -> String? {
        let isAndroid = naming.isAndroid
        switch kind {
        case .zeroFrame:
            return "its reported frame has zero width/height — the tap may land on whatever"
                + " is at that point"
        case .originPinned:
            return "its reported frame sits at the top-left corner of the screen, so the framework did not report where it is"
                + " drawn — the tap lands on that corner (the status bar), not on it"
        case .offscreen:
            return offscreenAdvisory(for: element, screen: screen)
        case .scrolledOut(let scroller):
            return "the target is reported entirely outside \(describe(scroller)), the scroll"
                + " container it belongs to — it is a leftover from scrolling, not what is"
                + " currently drawn there"
        case .overlayCovering(let over) where !naming.knowsFront(over, element, in: elements):
            return "the target's centre is inside the frame of \(describe(over)), and this screen does not tell which of the two is"
                + " drawn in front, so this may have hit \(describe(over)) instead"
                + (naming.paintRanks?.answeredDifferentTextRuns(over, element) == true ? "" : wrappedTextCaveat(over: over, target: element))
        case .overlayCovering(let over):
            return "the target's centre is covered by \(describe(over)), so this may have hit"
                + " \(describe(over)) instead"
                // アプリの答え(DR-235)が別々の段落と決めた組は折り返しの可能性を言わない。順番を答えただけ(片の形を認めなかった・
                // 片の対応づけが欠けた)組では言う
                + (naming.paintRanks?.answeredDifferentTextRuns(over, element) == true ? "" : wrappedTextCaveat(over: over, target: element))
        case .missedContent:
            return missedContentAdvisory(for: element, in: elements, screen: screen)
        case .nestedAction(let nested):
            return "\(describe(nested)) sits inside the target and covers its centre, so this"
                + " may have triggered \(describe(nested)) instead"
        case .stacked:
            // **「完全一致」と断定しない**: 判定は矩形の完全一致に加えて
            // 「原点だけが同じで大きさが違う」形も見るようになったので、断定すると
            // 広げた分について嘘になる(実アプリのフィードは行の高さがまちまち)
            return "the target is stacked on the same spot as other elements, so at most one of"
                + " them is really drawn there — the rest are clamped leftovers"
        case .clippedByContainer(let container):
            let edge = isClippedAtBottomEdge(element, container: container) ? "bottom" : "top"
            let h = Int(saturating: element.frame.height.rounded())
            if isAndroid {
                // 「たぶん当たった」と言わない: 容器の枠は送られない内側の余白を含みうり、見えている部分の中心がそこに落ちて外れた(DR-231 の追補)
                return "the target is cut off at the \(edge) edge of \(describe(container)) — only"
                    + " \(h) of its height is drawn (px); its visible centre was tapped, but the container's frame can"
                    + " include padding that does not scroll, so the tap may have landed on that padding instead of the"
                    + " target. Scroll it fully into view first"
            }
            return "the target is cut off at the \(edge) edge of \(describe(container)) — only"
                + " \(h) of its height is drawn (pt on iOS / px on Android), so the tap may land on"
                + " whatever is drawn there instead"
                + " of the target. Scroll it fully into view first"
        case .collapsedLabel(let label):
            let lh = Int(saturating: label.frame.height.rounded())
            let h = Int(saturating: element.frame.height.rounded())
            if isAndroid {
                // 「たぶん当たった」と言わない(`clippedByContainer` の Android と同じ立場・DR-231 の追補)
                return "the target's label is only \(lh) tall inside the \(h)-tall target (px) — the target is probably cut off"
                    + " at an edge; its visible centre was tapped, but that can fall on padding of the container that does not"
                    + " scroll. Scroll it fully into view first"
            }
            return "the target's label is only \(lh) tall inside the \(h)-tall target (pt) — the target is probably cut off by"
                + " the edge of a container this tree does not report, so the tap may land on whatever is drawn there"
                + " instead of the target. Scroll it fully into view first"
        case .sliver:
            return "the target is clipped to a thin sliver at the edge of its container —"
                + " it is narrower than it looks and the tap may miss"
        }
    }

    /// 人が読める名指し(`#id` があればそれ、無ければ型 + ラベル)。MCP(`RefGuard.describe`)は
    /// ここへの転送。ラベルはゼロ幅文字を除いて比較と揃える

    /// **上のクロムの下へスクロールで潜っている疑い**があるか(= `AppDriver.hittable` を
    /// 聞きに行くゲート)。**警告そのものではない** —— ここは粗くてよく、断定は
    /// プラットフォームのヒットテストに委ねる。
    ///
    /// 動機(実測・iOS カレンダーの月表示): 前月の行が y=47 に報告され、
    /// ナビゲーションバー(y=61..106)の `#BackButton` が中心を覆っているのに、
    /// **ナビバーは木の前にある**ので `PaintOrder.drawnAbove` が false になり遮蔽として
    /// 名指しされない。`ft_tap` は警告ゼロで成功を返し、実際には戻るボタンが押されて
    /// 画面が変わった(**沈黙の誤操作**)。
    ///
    /// **iOS だけに掛ける**(`z` を持たない木だけ)。Android は塗り順が実測で採れていて
    /// `drawnAbove` が権威なので、黙っているのが正しい判断であり、そもそも聞く先も無い。
    /// 実測でも Android だけで32件鳴っていた(`and-place_expanded` 17・`and-results` 15)。
    ///
    /// **条件**: ⑴ 木が z を持たない ⑵ 現状の遮蔽判定が黙っている
    /// ⑶ victim がスクロール容器の中 ⑷ 中心を覆う相手が居て、自分の子孫でも
    /// 自分を丸ごと収める相手でもなく、**木の順序ではそれが下**にある(= 木では前後を
    /// 決められない当のケース)。**相手が縁の帯に居る条件は「縁の帯に居る、または操作部品」へ緩めた**(写真の上に重ねたハートのような画像・文字の覆いは今までどおり聞かない。CMP の折りたたみヘッダで、行を覆うタブ帯・echo の帯は
    /// 帯の外に居る操作部品で ref の tap が無警告だった)。
    /// **「縁の帯に居る操作部品の自分自身」にも聞く案は採らない**: 同じコーパスで 35%(365/1050)が発火し、毎タップの照会が常時になる
    ///
    /// **費用は固定コーパスで測る**(発火した要素をタップしたときだけ 72〜146ms の照会を払う):
    /// 3094 要素中 82 件 = 2.7%。⑷ を「容器の外」にしていた頃は 14 件だったが、
    /// その条件は sticky ヘッダの形を**構造的に**取りこぼしていた(doc の実測)
    public static func suspectedHiddenUnderChrome(_ element: ElementInfo,
                                                  in elements: [ElementInfo],
                                                  screen: FTRect) -> Bool {
        // ⑴ z があるならそれが権威(Android)。聞く必要が無い
        guard elements.allSatisfy({ $0.z == nil }) else { return false }
        // ⑵ 既に遮蔽として名指しできているなら、この経路は要らない
        guard OcclusionGeometry.overlayCovering(element, in: elements, screen: screen) == nil
        else { return false }
        // ⑶ victim がスクロール容器の中(= スクロールで潜り得る位置に居る)。
        //    容器の外なら、隠れて描かれていないバーの部品の形だけ別に拾う
        guard ancestors(of: element, in: elements).contains(where: { $0.scrollable == true })
        else { return isBarControlOverScroller(element, in: elements, screen: screen) }
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        let inner = Set(LocatorResolver.descendants(of: element, in: elements).map(\.ref))
        // ⑷ 中心を覆う相手が居て、**木の順序ではそれが下**にあること(クランプ残骸は
        //    「描かれていない」ので数えない)。子孫と、**自分を丸ごと収める相手**は
        //    普通の入れ子なので除く。
        //
        //    **「容器の外に居る相手」では拾えない**(実機 iPhone 13 で実測):
        //    sticky ヘッダは victim と**同じ root scrollView の中**に居る(ヘッダ depth 10 /
        //    victim depth 12 / scrollView depth 7)。検索結果を送ると `#btn_wishlist_…` が
        //    (332,85) と報告されるがヘッダの下に潜っており、ref タップは警告ゼロで
        //    「クリア」ボタンに当たって検索語を消した。SwiftUI/Compose の sticky ヘッダは
        //    容器の内側に居るのが普通なので、外という条件ではこの形が丸ごと落ちる。
        //    **系譜で除いてもいけない**: 平坦な木では depth からの祖先復元がこの欄を
        //    victim の「親」にしてしまう(実際には収めていない)。収めているかは幾何で見る。
        //
        //    代わりに `PaintOrder.drawnAbove` が false であることを条件にする ——
        //    ⑵ を通ってここへ来た時点で「木の順序では下にある相手が中心を覆っている」形しか
        //    残っておらず、それは**木では手前/奥を決められない**当のケース。断定はしない
        return elements.contains { other in
            other.ref != element.ref && !inner.contains(other.ref)
                && !contains(other.frame, element.frame)
                && (pinnedNearScreenEdge(other, screen: screen) || interactiveTypes.contains(other.type))
                && other.frame.x <= cx && cx <= other.frame.x + other.frame.width
                && other.frame.y <= cy && cy <= other.frame.y + other.frame.height
                && !PaintOrder.drawnAbove(other, element)
                && !OcclusionGeometry.isOriginClamped(other, in: elements)
        }
    }

    /// 画面の縁に接する(または画面の外へはみ出す)**容器の外の操作部品**で、その中心が
    /// スクロール容器の枠の内側にあるもの。隠れて描かれていないバー(SwiftUI は枠が画面内に
    /// 残る)は覆う相手が木に居ないので ⑷ では拾えず、ref の tap が背後の行を押しても無警告だった。
    /// 「縁の帯の操作部品すべて」は 35% 発火で不採用 —— 接するのは `edgeContactPt` 以内に絞る
    static func isBarControlOverScroller(_ element: ElementInfo, in elements: [ElementInfo],
                                         screen: FTRect) -> Bool {
        guard interactiveTypes.contains(element.type), screen.height > 0 else { return false }
        let touchesBottom = element.frame.y + element.frame.height >= screen.y + screen.height - edgeContactPt
        let touchesTop = element.frame.y <= screen.y + edgeContactPt
        guard touchesBottom || touchesTop else { return false }
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        return elements.contains { other in
            other.scrollable == true && other.ref != element.ref
                && other.frame.x <= cx && cx <= other.frame.x + other.frame.width
                && other.frame.y <= cy && cy <= other.frame.y + other.frame.height
        }
    }

    /// 画面の縁に「接する」とみなす距離(pt / px)。測った発火率で決めた値(テストの上限 6%)
    static let edgeContactPt: Double = 1

    /// 画面の縁に貼り付いた帯(= chrome)とみなす幅。画面高に対する比。
    ///
    /// 根拠: iOS のステータス+ナビゲーションバーは最大 106pt(844pt 画面の 12.6%)、
    /// 下部のタブバー+セーフエリアは実測 100pt(11.8%)。0.2 はその 1.7 倍の余裕を見た値。
    /// **尽きたとき**(画面のもっと内側に貼り付くヘッダで見逃す)は、数字を上げる前に
    /// 「貼り付いているか」を木から言える材料(スクロールしても動かない、等)を探すこと ——
    /// 上げるほど、ただ重なっているだけの兄弟にヒットテストを払い始める
    static let chromeBandRatio: Double = 0.2

    /// 要素が**画面の縁の帯に居る**か(バー・sticky ヘッダ・タブ帯は画面に固定される)。
    /// 照会を払う範囲を「帯の操作部品」に絞る条件(全部品に付けると毎タップ払う)
    static func pinnedNearScreenEdge(_ element: ElementInfo, screen: FTRect) -> Bool {
        guard screen.height > 0 else { return false }
        let band = screen.height * chromeBandRatio
        return element.frame.y <= screen.y + band
            || element.frame.y + element.frame.height >= screen.y + screen.height - band
    }
}
