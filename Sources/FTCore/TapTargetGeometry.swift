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

    /// 可視性検証の赤に添える事実(判定は変えない): 要素の中心が、属する最寄りのスクロール容器の枠の外 = 容器に切られて見えない。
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
    /// (`StepExecutor.visibleTapRect` で寄せた場合は呼ばない —— 撃つ点が変わるので嘘になる)。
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
    /// **警告だけ**(新しい検知)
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
    /// **警告専用**(新しい検知は拒否でなく警告から): 撃つのは止めない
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
                                                                isAndroid: naming.isAndroid, paintRanks: naming.paintRanks) }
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
                                              isAndroid: Bool, paintRanks: PaintRankAnswer?) -> String? {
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
        case .overlayCovering(let over):
            return "the target's centre is covered by \(describe(over)), so this may have hit"
                + " \(describe(over)) instead"
                // アプリの答え(DR-235)が別々の段落と決めた組は折り返しの可能性を言わない。順番を答えただけ(片の形を認めなかった・
                // 片の対応づけが欠けた)組では言う
                + (paintRanks?.answeredDifferentTextRuns(over, element) == true ? "" : wrappedTextCaveat(over: over, target: element))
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

    // MARK: - type の宛先

    /// **ブリッジのソース集合には置かない**(TypeReadback.swift はランナーが
    /// コンパイルするので、ホスト専用の関数を足すと dylib に無駄が入り指紋ゲートが鳴る)
    /// **入力欄でないものへ打とうとしている**ときの警告(内側の入力欄を名指しする)。
    ///
    /// 実測(iOS ヘルスケアの初期設定・Simulator): 行は
    /// `clickable id=…HeightEntry` が「姓/名/身長…」のラベルと入力欄を包む形で、**id を持つのは
    /// 包み側だけ**(欄は無ラベル・プレースホルダが5つとも "オプション")。素直に
    /// `type '#…HeightEntry' '170'` と書くと **ok が返るのに欄の値は "168 cm"** になった ——
    /// 行タップでホイールピッカーが開き、要求した文字とは無関係な値が確定していた。
    ///
    /// **検証が両側とも空になる**のが原因: ホスト側の読み返しは
    /// 「`!verifiesTypedText` かつ対象が入力型」でしか走らず(StepExecutor)、xcuitest は
    /// 自前検証を名乗るので前段で外れる。そのランナーの検証も、値を持たない包み要素に対しては
    /// 何とも突き合わせられない。
    ///
    /// **内側に入力欄がちょうど1つあるときだけ**言う(0個 = そもそも入力欄でない可能性が高く、
    /// Compose のように型が `clickable` で報告される本物の欄を誤って責める。2個以上 = どれを
    /// 指すべきか言えない)。**警告であって拒否ではない** —— 包みへ打って通っている既存の
    /// 書き方を壊さない
    public static func nonInputTypeTargetNote(_ target: ElementInfo,
                                          in elements: [ElementInfo]) -> String? {
        guard !TypeReadback.isTextInput(target) else { return nil }
        guard let index = elements.firstIndex(where: { $0.ref == target.ref }) else { return nil }
        var inner: [ElementInfo] = []
        var cursor = elements.index(after: index)
        while cursor < elements.endIndex, elements[cursor].depth > target.depth {
            if TypeReadback.isTextInput(elements[cursor]) { inner.append(elements[cursor]) }
            cursor = elements.index(after: cursor)
        }
        guard inner.count == 1, let field = inner.first else { return nil }
        // **書ける形で名指しする**(実画面で判明): 内側の欄は無ラベル・無 id の
        // ことが多く、素の `describe` だと "textField" としか言えない —— 同型が5つ並ぶ画面では
        // 選べないので助言にならない。包み側の id があればスコープ記法、無ければ ref を出す。
        // **id の記法エスケープは `FTSelector.serialize` に委ねる** —— 手で
        // `"#\(id)"` と組み立てると、id が(稀だが)`*` で始まる/終わるとき `#` 短縮形は
        // ワイルドカードに化ける(`FTSelector.idToken` の規約)。唯一の正しい変換元を通す
        let how: String
        if let id = target.identifier, !id.isEmpty {
            how = "\(FTSelector.serialize(FlowLocator(id: id))) >> .\(field.type)"
        } else {
            how = "ref \(field.ref)"
        }
        return "the target is \(EnglishArticle.indefinite(target.type)), not a text field — typing into a container relies"
            + " on focus landing on the field inside it, which is not guaranteed (the value can"
            + " end up something you did not type). Target the field itself: \(how)"
    }

    /// type / clear の対象の判定(DSL の `nonTextInputPreflightRefusal`・MCP の ft_type / ft_clear_input が共有。
    /// 文言と「どこまで断るか」は呼び手ごと)。入力欄でないものへ撃つと、ドライバはまず対象をタップしてから入力する =
    /// ボタンなら押してしまい、in-app では焦点のある**別の**欄へ入って黙って通る。容器(内側に入力欄がちょうど1つ)は警告して撃つ。
    /// `positively`: 型だけで入力欄でないと言い切れる(`TypeReadback.positivelyNonTextInputTypes` = ボタン等)。
    /// false は `clickable` 等 —— 自前描画の本物の欄がこの型で来ることがあるので、DSL は撃ち、MCP は断る
    public enum TypeTargetVerdict: Equatable, Sendable {
        case textInput
        case containerWithOneField(note: String)
        case notATextField(positively: Bool)
    }

    public static func typeTargetVerdict(_ target: ElementInfo, in elements: [ElementInfo]) -> TypeTargetVerdict {
        if TypeReadback.isTextInput(target) { return .textInput }
        if let note = nonInputTypeTargetNote(target, in: elements) { return .containerWithOneField(note: note) }
        return .notATextField(positively: TypeReadback.positivelyNonTextInputTypes.contains(target.type))
    }

    /// **人が読む名指しであって、セレクタとして貼れる保証はしない**。
    /// `#id` はそのまま貼れることが多いが、ラベル側は `型 "ラベル"` という複合表示で、
    /// 記法として読まれる先頭文字(`#`/`.` 等)のエスケープも通していない —— ここを直すなら
    /// `SelectorNaming` を使う経路(MCP の graded セレクタ)へ寄せるべきで、この関数は
    /// あくまで「どれの話をしているか」を短く言うためのもの
    /// **申告が無い木でキーボードの帯を推定する**(送る判断専用)。
    /// `KeyboardOcclusion` は「申告が無い = キーボード無し」の意味を守る(警告の意味を
    /// 変えないため)。しかしランナーは `elementType == .keyboard` のノードでしか申告せず、
    /// キーボードが `other id=inputView` として出る画面がある(E2E-iOS の UIKit 入力で実測:
    /// `[17] other id=inputView (0,573 402x301)`)。そこで**送る判断のときだけ** chrome から
    /// 推定する —— 送った結果は呼び手が撮り直して再判定するので、外れても撃つ前に戻せる。
    ///
    /// **画面の下端に接している帯だけ**採る(同名要素が画面の別の場所にあると矩形が暴発する。
    /// `KeyboardOcclusion.resolve` の同名 chrome の扱いと同じ警戒)
    public static func keyboardBandFromChrome(in elements: [ElementInfo], screen: FTRect,
                                              tolerance: Double = 4) -> FTRect? {
        let chrome = elements.filter {
            guard let id = $0.identifier else { return false }
            return keyboardChromeIdentifiers.contains(id)
        }
        guard let first = chrome.first else { return nil }
        let minX = chrome.reduce(first.frame.x) { min($0, $1.frame.x) }
        let minY = chrome.reduce(first.frame.y) { min($0, $1.frame.y) }
        let maxX = chrome.reduce(first.frame.x + first.frame.width) {
            max($0, $1.frame.x + $1.frame.width)
        }
        let maxY = chrome.reduce(first.frame.y + first.frame.height) {
            max($0, $1.frame.y + $1.frame.height)
        }
        // 上端が画面の下端より下 = 画面の外へ隠れたキーボードの chrome(KeyboardWait.onScreen と同じ線)
        guard maxY >= screen.y + screen.height - tolerance, minY < screen.y + screen.height else { return nil }
        return FTRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// **送るときに指を当てる領域**(覆いを避けた容器の残り)。
    /// `StepExecutor.dragGesture` は容器の下端付近から指を動かし始めるので、容器をそのまま
    /// 渡すと**覆いの上をなぞる**ことになり何も動かない(実測: キーボードが
    /// 573..874 を占める画面で、容器 117..817 の下端付近 712 から始まっていた)。
    /// 下側の帯なら覆いの上、上側の帯なら覆いの下を返す。ドラッグに足りない高さなら nil
    public static func uncoverDragArea(container: FTRect, cover: FTRect,
                                       minimumHeight: Double = 120) -> FTRect? {
        let containerBottom = container.y + container.height
        let coverBottom = cover.y + cover.height
        let area: FTRect
        if cover.y > container.y + container.height / 2 {
            area = FTRect(x: container.x, y: container.y,
                          width: container.width, height: cover.y - container.y)
        } else {
            area = FTRect(x: container.x, y: coverBottom,
                          width: container.width, height: containerBottom - coverBottom)
        }
        return area.height >= minimumHeight ? area : nil
    }

    /// 縦ドラッグの始点 y が**入力欄の上に乗るなら、入力欄の無い高さへずらす**(距離・向きは保つ)。
    /// SwiftUI の TextField から始めたドラッグはスクロールにならず、何も動かない
    /// (実測 E2EX-iOS 入力画面・XCUITest: 始点が「名」の欄 425..459 で 0pt、文字の行からなら 91pt 動いた)。
    /// `fingerUp` = 指を上へ(終点 = 始点 − distance)。ずらす先は `area` の中で終点も収まる範囲、元の始点に最も近い所。
    /// 入力欄に乗っていなければ元の y・置き場が無ければ nil(撃っても動かないので呼び手は諦める)
    public static func dragStartAvoidingTextInputs(fromY: Double, x: Double, distance: Double, fingerUp: Bool,
                                                   area: FTRect, elements: [ElementInfo]) -> Double? {
        let inputs = elements.filter {
            TypeReadback.isTextInput($0) && x >= $0.frame.x && x <= $0.frame.x + $0.frame.width
        }.map(\.frame)
        func onInput(_ y: Double) -> Bool { inputs.contains { y >= $0.y && y <= $0.y + $0.height } }
        guard onInput(fromY) else { return fromY }
        let low = fingerUp ? area.y + distance : area.y + dragStartEdgeClearance
        let high = fingerUp ? area.y + area.height - dragStartEdgeClearance : area.y + area.height - distance
        guard low <= high else { return nil }
        // 候補は欄の上下の縁のすぐ外側(欄と欄の隙間・文字の行に当たる)
        let candidates = inputs.flatMap { [$0.y - dragStartEdgeClearance, $0.y + $0.height + dragStartEdgeClearance] }
            .filter { $0 >= low && $0 <= high && !onInput($0) }
        return candidates.min { abs($0 - fromY) < abs($1 - fromY) }
    }
    /// 縦ドラッグの始点 y が**押せる要素(ボタン・行・入力欄)の上に乗るなら、要素と要素の隙間へずらす**(距離・向きは保つ)。
    /// 押せる要素の上から始めたドラッグは、スクロールが引き取らずにその要素の押下になることがある(RN の iOS の横向き:
    /// 寄せのドラッグが隣の行を押して遷移した)。ずらす先は `area` の中で終点も収まる範囲、元の始点に最も近い隙間。
    /// **隙間が無ければ元の y**(行が隙間なく並ぶ一覧では今までどおり撃つ。寄せを止めると Compose の bringIntoView で隣の行が反応する)。
    /// 容器ほどの大きさの押せる要素(一覧全体が1つの clickable)は避ける対象にしない(避けると置き場が無くなる)
    /// `reach` = 要素の左右にこの幅を足した範囲も「乗っている」とみなす(横に並んだボタンの隙間の始点は、どちらのボタンの押下にもなる。
    /// 再生ケース oi631)。0 = 枠の中だけ
    public static func dragStartOffPressables(fromY: Double, x: Double, distance: Double, fingerUp: Bool,
                                              area: FTRect, elements: [ElementInfo], reach: Double = 0) -> Double {
        let pressables = pressableFrames(x: x, area: area, elements: elements, reach: reach)
        func onPressable(_ y: Double) -> Bool { pressables.contains { y >= $0.y && y <= $0.y + $0.height } }
        guard onPressable(fromY) else { return fromY }
        let low = fingerUp ? area.y + distance : area.y + dragStartEdgeClearance
        let high = fingerUp ? area.y + area.height - dragStartEdgeClearance : area.y + area.height - distance
        guard low <= high else { return fromY }
        let candidates = pressables.flatMap { [$0.y - dragStartEdgeClearance, $0.y + $0.height + dragStartEdgeClearance] }
            .filter { $0 >= low && $0 <= high && !onPressable($0) }
        return candidates.min { abs($0 - fromY) < abs($1 - fromY) } ?? fromY
    }
    /// 始点 (x, y) が押せる要素の**枠の外・左右 `reach` 以内**(ボタンどうしの隙間)に乗っているか。避けた後もそうなら、置き場が無いまま
    /// 隣のボタンの押下にしうる(呼び手は撃たずに別の経路へ回す)。**枠の中は含めない** —— 隙間なく並ぶ一覧の行の上は従来どおり撃つ
    /// (`dragStartOffPressables` の doc。寄せを止めると Compose の bringIntoView で隣の行が反応する)
    public static func dragStartIsBesidePressable(y: Double, x: Double, area: FTRect, elements: [ElementInfo], reach: Double) -> Bool {
        let near = pressableFrames(x: x, area: area, elements: elements, reach: reach).filter { y >= $0.y && y <= $0.y + $0.height }
        return !near.isEmpty && !near.contains { x >= $0.x && x <= $0.x + $0.width }
    }

    private static func pressableFrames(x: Double, area: FTRect, elements: [ElementInfo], reach: Double) -> [FTRect] {
        elements.filter {
            (interactiveTypes.contains($0.type) || TypeReadback.isTextInput($0))
                && $0.frame.height < area.height * pressableAvoidanceMaxHeightRatio
                && x >= $0.frame.x - reach && x <= $0.frame.x + $0.frame.width + reach
        }.map(\.frame)
    }

    /// 始点の左右に足す幅(pt。Android は px に換算して渡す)。根拠: 観測した隙間 8pt(実機 SE3 横向きの送信と入力クリアの間)を
    /// 両側の押下の判定の遊びごと覆う値。尽きたとき(置き場が無い)は呼び手が撃たずに別の経路へ回す
    public static let dragStartPressableReachPt = 16.0

    /// 避ける押せる要素の高さの上限(容器の高さに対する比)。これ以上は一覧そのもの(行ではない)とみなす
    static let pressableAvoidanceMaxHeightRatio = 0.5

    /// 始点を欄の縁・領域の縁から離す量(pt / Android は px)。縁ちょうどは丸めで欄に乗りうる
    static let dragStartEdgeClearance = 4.0

    /// `advisoryKind` が `.overlayCovering` を選んだときの覆いだけを返す薄い口。
    /// **チェーンの優先順を迂回しない**ため、直接 `OcclusionGeometry.overlayCovering` を
    /// 呼ばずにここを通す(zero-frame・画面外・容器外が先に当たる形では nil)
    /// `paintOrderIsReal` = `PaintOrder.isReal`(`advisoryKind` へ転送。z の逆転した「祖先」を除く)。呼び手は木の判定を渡す
    /// (既定 false の呼び手は従来どおり)
    public static func overlayCoveringForUncover(_ element: ElementInfo, in elements: [ElementInfo],
                                                 screen: FTRect, paintOrderIsReal: Bool = false) -> ElementInfo? {
        guard case .overlayCovering(let over)? = advisoryKind(for: element, in: elements,
                                                              screen: screen, naming: .alwaysName,
                                                              paintOrderIsReal: paintOrderIsReal) else { return nil }
        return over
    }

    /// **覆いを1回のスクロールで外せるか**(外せるなら送る量。`StepExecutor.dragGesture` の
    /// jump 規約 = 正なら指を上へ = 対象は画面の上へ動く)。
    ///
    /// 対象にできるのは「容器の縁に貼り付いた**帯**が中心を覆っている」形だけ
    /// —— タブバー・下部の固定ボタン・上部のナビゲーションバーで、**実アプリで頻出**
    /// (受け手の SUT の 4.7 インチ実機で7本が巻き添えで落ちた: 画面下端の
    /// ログアウトがタブバーに潜り、タップがタブ「カート」に当たっていた)。
    ///
    /// 次の3つは**送っても外せない**ので nil を返す(呼び手は警告付きで撃つ):
    /// - 覆いが**操作可能でない**(暗幕・装飾)—— 送っても同じ物が付いてくることが多く、
    ///   「別の物に当たる」実害も薄い。**ただし容器の縁に揃った名前つきの帯(貼り付く見出し)は外す**
    ///   (`isPinnedTextBand`。見出しはタッチを吸うので対象に届かず、送れば行のほうが離れる)
    /// - 覆いが**容器の半分以上**を占める(全画面のモーダル。送っても外に出ない)
    /// - 覆いが対象の**上下どちらとも言えない**(横方向の重なり・中心を跨ぐ)
    ///
    /// `minimumJump` は `dragGesture` が 50pt 未満のドラッグを捨てるため(0.9 掛けも入る)。
    /// **足りない分を切り上げて送る**のは、送りすぎても呼び手が撮り直して再判定するから。
    public static func uncoverScrollJump(target: ElementInfo, coveredBy over: ElementInfo,
                                         container: FTRect,
                                         minimumJump: Double = 60, margin: Double = 8) -> Double? {
        // 操作可能でない覆い(暗幕・装飾)は送っても実害が薄く、送っても同じ物が付いてくる
        guard BridgeSnapshotThinning.operableTypes.contains(over.type)
            || isPinnedTextBand(over, in: container) else { return nil }
        return uncoverScrollJump(target: target, coveredBy: over.frame, container: container,
                                 minimumJump: minimumJump, margin: margin)
    }

    /// **容器の縁に貼り付いた名前つきの帯(`isPinnedTextBand`)が対象の中心を覆っているか**(覆っていればその帯)。
    /// 貼り付く見出しは木の並びでは行より前(= 奥)に出るので `OcclusionGeometry.overlayCovering` は拾えない
    /// (実測 E2EX-RN の sticky・XCUITest: 上へ探して止まった `#row_s_B1` 159..203 の中心が `#hdr_B` 157..190 の下で、
    /// 撃つと見出しに当たった)。撃つ前の送り(`StepExecutor.liftCoveredTarget`)だけが使う = 送るだけで撃たない。
    /// 自分自身・祖先・子孫と、操作できる要素(縁に寄った行もこの形に見える)は覆いにしない。
    ///
    /// **文字の幅しか申告しない見出しは帯を推定する**(`inferredPinnedBand`): Flutter の貼り付く見出しは木では文字
    /// (`#hdr_F` 16,180 83x20)だけで、描画は容器の幅いっぱい・文字の上下に同じ余白の帯(実測 170..210)。返す要素の枠は
    /// 推定した帯に置き換える(呼び手が送る量をその枠で測る)
    public static func pinnedBandCovering(_ element: ElementInfo, in elements: [ElementInfo],
                                          container: FTRect) -> ElementInfo? {
        let cx = element.frame.centerX, cy = element.frame.centerY
        // 祖先は木に出した祖先の数(`keptAncestors`)で引く。keptDepth の無い木だけ preorder + depth の復元で、木で容器の直前に並んだ
        // 貼り付く見出しが「祖先」と読まれる(Flutter)ので、本物の祖先は対象の枠を含むことを使い、含まないものは祖先に数えない
        let trueAncestors = LocatorResolver.keptAncestors(of: element, in: elements)
            ?? ancestors(of: element, in: elements).filter { frameContains($0.frame, element.frame) }
        let related = Set(trueAncestors.map(\.ref))
            .union(LocatorResolver.descendants(of: element, in: elements).map(\.ref))
        func covers(_ f: FTRect) -> Bool { cx >= f.x && cx <= f.x + f.width && cy >= f.y && cy <= f.y + f.height }
        // 操作できる要素は型か Android の `clickable` の申告で見る(押せる TextView の行は staticText に写る。キューの容器の上端に揃った
        // 裏の本文の行を見出しと読んで送り、何も押さずに ✅ だった = 37周目 amax F2・8/8)
        for band in elements where band.ref != element.ref && !related.contains(band.ref)
            && !isOperableCover(band)
            // 容器そのもの(スクロール容器・枠が容器と一致する要素)は見出しでない。縁をまたぐ行は祖先に数えられず、容器が上端に揃う帯に見えていた
            && band.scrollable != true
            && !(frameContains(band.frame, container) && frameContains(container, band.frame)) {
            if isPinnedTextBand(band, in: container), covers(band.frame) { return band }
            if let inferred = inferredPinnedBand(band, over: element, in: container), covers(inferred) {
                var widened = band
                widened.frame = inferred; widened.visibleFrame = nil
                return widened
            }
        }
        return nil
    }

    /// 容器の枠が、scrollable を申告した要素の枠と一致するか(推定した容器と申告した容器を分ける門。`pinnedBandNote` と共有)
    public static func isDeclaredScrollerFrame(_ container: FTRect, in elements: [ElementInfo]) -> Bool {
        elements.contains(where: { $0.scrollable == true && frameContains($0.frame, container) && frameContains(container, $0.frame) })
    }

    /// **貼り付く見出しが対象の中心を覆っているときの注記**(MCP の ref の経路が使う。DSL は `liftCoveredTarget` が送って外す)。
    /// 判定は `pinnedBandCovering` の1つ。容器が分からなければ nil。**警告のみ**。
    /// **容器が scrollable を申告した要素の枠のときだけ言う**: 推定の容器は行そのものになり、行の上端の題名を「容器の上端の帯」と
    /// 読んで同じ行の兄弟を見出しと名指した(固定コーパス 53 画面で 94 件・ほぼ全部が誤検知。OI-282)。
    /// 代償: 一覧が申告しない CMP iOS の貼り付く見出しには言わない(申告は画面全体の scrollView だけ)。DSL の送り(`liftCoveredTarget`)は変えない
    public static func pinnedBandNote(for element: ElementInfo, in elements: [ElementInfo],
                                      inferContainer: Bool = true, operation: String) -> String? {
        guard let band = pinnedBandInDeclaredScroller(for: element, in: elements, inferContainer: inferContainer) else { return nil }
        return " (warning: \(describe(element))'s centre is under the sticky header \(describe(band)), so this \(operation)"
            + " may land on the header instead — scroll the element clear of it first with ft_scroll_to or by dragging)"
    }

    /// MCP が見る貼り付く見出しの帯(申告された一覧の枠の中だけ = `pinnedBandNote` と撃つ点の選び直しが共有する門)
    public static func pinnedBandInDeclaredScroller(for element: ElementInfo, in elements: [ElementInfo],
                                                    inferContainer: Bool) -> ElementInfo? {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferContainer),
              isDeclaredScrollerFrame(container, in: elements) else { return nil }
        return pinnedBandCovering(element, in: elements, container: container)
    }

    /// 外枠が内枠を含むか(丸めの差を `pinnedBandEdgeTolerance` で許す)
    static func frameContains(_ outer: FTRect, _ inner: FTRect) -> Bool {
        let t = pinnedBandEdgeTolerance
        return inner.x >= outer.x - t && inner.y >= outer.y - t
            && inner.x + inner.width <= outer.x + outer.width + t
            && inner.y + inner.height <= outer.y + outer.height + t
    }

    /// 文字の幅しか申告しない貼り付く見出しの帯(容器の幅 × 文字の上下に同じ余白)。名前を持つ文字が**容器の上端から
    /// 文字の高さ以内**に居るときだけ。**対象との縦の重なりは見ない**(帯の中に中心があるかは呼び手 `pinnedBandCovering` が決める =
    /// 見出しの下に数 pt だけ残った行は文字と縦に重ならないが、帯には覆われている)。
    /// **対象自身のラベルの文字は除く** —— XCUITest の木は行のラベルを行の子でなく兄弟として出すことがあり、上端の行が自分の
    /// ラベルを見出しと読むと、覆われていない行を送ってしまう
    static func inferredPinnedBand(_ text: ElementInfo, over target: ElementInfo, in container: FTRect) -> FTRect? {
        // 推定するのは**文字(ラベル)を持つ**要素だけ。id だけの要素は文字の幅を申告している見出しではない
        // (Apple マップの経路の地点の行の中の `#RoutePlanningWaypointCell` = ラベル無しの小さな other を帯へ広げ、
        // 押せた「出発地を選択」に貼り付く見出しの警告を出した。Flutter の見出しはデバイスの木で `staticText "セクション F"`)
        // 見逃しの幅(固定コーパス RealAppSnapshots + OcclusionTrees の全要素で前後を突き合わせ): 消えた発火 102 件は全部 id だけの
        // 入れ物(地図の表示域 `ChromeViewController.Viewport` 75・設定の行 13・ズームの切替・アイコン・題の上の画像 等)で、
        // 貼り付く見出しは0件・新しい発火も0件。ラベルの無い本物の見出しはコーパスに無い = 見つけたら実例を足して測り直す
        let name = text.label ?? ""
        let gap = text.frame.y - container.y
        // 幅のある文字は推定しない(縁に揃っているかは isPinnedTextBand の側で決まる)
        guard !name.isEmpty, name != target.label,
              text.frame.width < container.width * pinnedBandMinimumWidthRatio,
              text.frame.height > 0, gap >= 0, gap <= text.frame.height,
              // 見出しの帯は容器の幅いっぱいで、対象の上に重なる = 文字は対象の横の範囲に居る。横に離れた文字(同じ行の右の
              // カウンタ等)は見出しでなく、帯と読むと覆われていない対象の手前で隠れたドラッグを撃つ
              text.frame.x < target.frame.x + target.frame.width,
              text.frame.x + text.frame.width > target.frame.x else { return nil }
        return FTRect(x: container.x, y: container.y, width: container.width, height: text.frame.height + gap * 2)
    }

    /// 覆いを**矩形**で渡す版。ソフトキーボードのように木の要素として渡せない覆い用
    /// (`KeyboardOcclusion.frame`)。操作可能かの判定は呼び手の責務 —— キーボードは
    /// 常にタッチを飲むので、呼び手はその判定を持たない
    /// 容器の上端か下端に**揃って**(差 `pinnedBandEdgeTolerance` 以内)、容器の幅の大半(`pinnedBandMinimumWidthRatio`)を
    /// 占める、**文字(ラベル)を持つ**帯か = 貼り付く見出し・固定の小見出し。文字の無い暗幕・縁から浮いたラベルは違う。
    /// **id だけの要素は見出しにしない**: Google マップの地図の部品の容器 `#compass_container`(ラベル無しの other・幅いっぱい)が
    /// 候補の一覧の上端に揃い、1行目を覆う見出しと読まれた。本物の貼り付く見出しは E2EX の全 SUT・両 OS のデバイスの木で
    /// `staticText "セクション A"` 等の文字を持つ
    static func isPinnedTextBand(_ over: ElementInfo, in container: FTRect) -> Bool {
        let named = !(over.label ?? "").isEmpty
        guard named, container.width > 0,
              over.frame.width >= container.width * pinnedBandMinimumWidthRatio else { return false }
        let atTop = abs(over.frame.y - container.y) <= pinnedBandEdgeTolerance
        let atBottom = abs((over.frame.y + over.frame.height) - (container.y + container.height))
            <= pinnedBandEdgeTolerance
        return atTop || atBottom
    }

    /// **容器の外に居る対象**(スクロールで隠れる上部バー等)が、**容器の縁に接する名前つきの物**に
    /// 中心を覆われているとき、画面の主たる縦の容器を少し戻す量(`uncoverScrollJump` と同じ符号規約)。
    /// 対象を含む容器が無いので送る容器を決められない —— 隠れるバーは「内容を少し戻すと出る」定番なので
    /// 主たる容器(`primaryScrollContainer`)を `minimumJump` だけ戻す。**送るだけで撃たないので取り消せない
    /// 操作にならない**。覆いが容器の縁に接していない・対象が容器の中に居る(= 既存の `uncoverScrollJump` の領分)
    /// 形では nil
    public static func uncoverOutsideScrollJump(target: ElementInfo, coveredBy over: ElementInfo,
                                                container: FTRect, minimumJump: Double = 60) -> Double? {
        let named = !(over.label ?? "").isEmpty || !(over.identifier ?? "").isEmpty
        guard named, container.height > 0 else { return nil }
        let targetCentreY = target.frame.y + target.frame.height / 2
        guard targetCentreY < container.y || targetCentreY > container.y + container.height else { return nil }
        let overBottom = over.frame.y + over.frame.height
        if abs(overBottom - container.y) <= pinnedBandEdgeTolerance { return -minimumJump }
        if abs(over.frame.y - (container.y + container.height)) <= pinnedBandEdgeTolerance { return minimumJump }
        return nil
    }

    /// **容器の外の対象が、容器の縁に接しない名前つきの覆いに中心を覆われている**形(`uncoverOutsideScrollJump` が nil を返す側)の覆い。
    /// 実測 E2EY-RN の折りたたみヘッダ(iOS): フォロー 83..127 がナビゲーションバー 62..116 の下・容器は 187.. で
    /// 間に縮んだヘッダの中身があり、容器を60pt戻してもヘッダは戻らない(一覧が先頭に着くまで動かない)ので、
    /// 1回の送りでは外せない。**利用者が `scroll:` を書いたときの探索が「見つかった」と言わないための判定**で、送る量は決めない
    public static func coveredOutsideContainerBeyondOneLift(_ element: ElementInfo, in elements: [ElementInfo],
                                                            screen: FTRect, inferring: Bool) -> ElementInfo? {
        guard let container = primaryScrollContainer(in: elements, screen: screen)?.frame,
              // 一覧と交わらない容器(隠れる上部バー自身 = 実測 RN iOS の #bar_top_hiding 84..140・一覧 168..)は
              // スクロールで切る容器ではない = 外の対象として扱う。一覧と交わる容器の中の対象は見切れの回収の領分
              ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring)
                .map({ ScrollGeometry.intersection($0, container) == nil }) ?? true,
              let over = overlayCoveringForUncover(element, in: elements, screen: screen),
              !(over.label ?? "").isEmpty || !(over.identifier ?? "").isEmpty else { return nil }
        let centreY = element.frame.centerY
        guard centreY < container.y || centreY > container.y + container.height,
              uncoverOutsideScrollJump(target: element, coveredBy: over, container: container) == nil
        else { return nil }
        return over
    }

    /// **入れ子のスクロールで、外側の一覧に切り取られて見えない対象**の、切り取っている外側の容器。nil = その形ではない。
    /// 内側の容器(横の棚)とは交わるので `isOutsideContainer` も見えている部分の判定も外側を見ない。中心が外側の容器の外で、
    /// 外側の容器の中に見えている部分が床(`minimumVisibleTapExtent` × scale)に届かないときだけ返す(撃つと切り取られた所 =
    /// 画面の上端・ステータスバーを叩いて何も押さない。RN の入れ子のスクロール・10周目の探索 ilocal F2)
    public static func clippedByOuterScroller(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                              scale: Double) -> FTRect? {
        let floor = minimumVisibleTapExtent * scale
        let scrollers = ancestors(of: element, in: elements).filter { $0.scrollable == true }
        // 最も内側の申告容器(棚)と、その外側で画面の大部分を占める一覧(主たる容器と同じ面積の比)。深さの復元で直前の小さな
        // 容器が棚の親に見える形(E2EX-RN のタブ列の上の小さな横の容器)は面積で外れる
        guard let shelf = scrollers.first,
              let outer = scrollers.dropFirst().first(where: {
                  $0.frame.width * $0.frame.height >= screen.width * screen.height * primaryContainerMinimumAreaRatio
              })?.frame,
              // 外側の一覧の枠は送っても動かない = 画面からはみ出た枠は遷移の途中で滑っている前の画面の一覧
              // (SwiftUI の push の途中の木: 前の画面の一覧 x=-121 を外側と読み、丸ごと見えているタブを断った = 12周目 ilocal F16)
              TapTargetGeometry.contains(screen, outer),
              // 内側の容器が外側より大きい = 外側の中身ではない。in-app の木は前の画面の一覧の枠を画面で切って返す(0,0 281x874)ので
              // 上の「画面からはみ出た枠」で外れず、新しい画面の全幅の一覧(402x874)の中のステッパーを断った(M1Max の soak で約 3.5%)
              shelf.frame.width <= outer.width + 1, shelf.frame.height <= outer.height + 1,
              // 棚が外側と交わる(一部見えている = 外側の中身)か、棚ごと外側の外へ送り出された残り(`isOutsideContainer`)のときだけ。
              // 外側と隣り合うだけの別の容器(シートのキュー)を外側の中身と読むと、押せる行を断った(E2EY-CMP の Android の回帰)
              ScrollGeometry.intersection(shelf.frame, outer) != nil
                || ContainerGeometry.isOutsideContainer(shelf, in: elements, screen: screen) else { return nil }
        let cx = element.frame.centerX, cy = element.frame.centerY
        guard !(outer.x <= cx && cx <= outer.x + outer.width && outer.y <= cy && cy <= outer.y + outer.height) else { return nil }
        let visible = ScrollGeometry.intersection(element.frame, outer)
        return visible.map({ min($0.width, $0.height) < floor }) ?? true ? outer : nil
    }

    /// **触れない理由と、送れば出せる向き**(`scroll:` に書く向き。".up" 等)。nil = 触れる。DSL の3か所が同じ判定を使う:
    /// 探索の「見つかった」(触れない間は見つかったにしない)・最初に掴む一致(`[n]` なしなら触れる一致へ替える)・撃つ前の断り。
    /// 別々に判定すると、探索が見つかったと言った対象を撃つ前に断る・断りに従って `scroll:` を書いても同じ断りになる、が起きた
    /// (11周目の探索 iultra F7・F8)。`searchFinger` は探索の指の向き(縁のバーの判定はそれで決まる。探索でないときは nil)
    /// `paintOrderIsReal` = `PaintOrder.isReal`。false の木では手前の推測に頼る2つ(1回の送りで外せない覆い・縁のバー)を見ない
    /// (既定値を置かない = 呼び手に決めさせる)
    public static func touchBlock(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                  safeAreaTop: SafeAreaTop, scale: Double, inferring: Bool,
                                  searchFinger: FTSwipeDirection?, paintOrderIsReal: Bool) -> (cover: String, scroll: String)? {
        if paintOrderIsReal,
           let over = coveredOutsideContainerBeyondOneLift(element, in: elements, screen: screen, inferring: inferring),
           let container = primaryScrollContainer(in: elements, screen: screen)?.frame {
            return (describe(over), element.frame.centerY < container.y ? ".up" : ".down")
        }
        if inferring, let outer = clippedByOuterScroller(element, in: elements, screen: screen, scale: scale) {
            let name = elements.first { $0.scrollable == true && $0.frame == outer }.map(describe) ?? "the list around it"
            let cy = element.frame.centerY, cx = element.frame.centerX
            let scroll = cy < outer.y ? ".up" : cy > outer.y + outer.height ? ".down" : cx < outer.x ? ".left" : ".right"
            // 枠を添えるのは事実の記録(遷移の直後にだけ低率で出る断りで、断った回の木は残らない)
            func rect(_ r: FTRect) -> String {
                func n(_ v: Double) -> String { v.isFinite ? String(Int(saturating: v.rounded())) : "?" }
                return "(\(n(r.x)),\(n(r.y)) \(n(r.width))x\(n(r.height)))"
            }
            return ("the outer scrolling list \(name) at \(rect(outer)), which clips it (the target is at \(rect(element.frame)))", scroll)
        }
        if paintOrderIsReal, let finger = searchFinger,
           let bar = edgeBarCoveringCentre(element, in: elements, screen: screen, safeAreaTop: safeAreaTop, finger: finger) {
            return (bar, finger == .down ? ".up" : ".down")
        }
        return nil
    }

    /// 向きを書いた探索が、**送れば外れる側の縁のバー**の下に中心がある対象を「見つかった」にしないための判定。覆いの名指し
    /// (失敗文用)を返す。nil = その形ではない。指が下向き(上を見に行く探索 = `scroll: .up`)なら上端(ステータスバーの帯・
    /// ナビゲーションバー)、指が上向きなら下端(タブバー・ツールバー)を見る。送り続ければ中身と一緒に対象がバーの下から出る。
    /// 実測(E2EX-iOS の SwiftUI の入力画面・10周目の探索 im4 F1・F2): 一覧が全画面(0,0)で対象は「一覧の中・画面の中」と読まれ、
    /// 探索がバーの下で止まって select は空要素・tap は帯を叩いて焦点が移らなかった。バー自身の子孫(タイトル・戻る)は対象外
    public static func edgeBarCoveringCentre(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                             safeAreaTop: SafeAreaTop, finger: FTSwipeDirection) -> String? {
        let cx = element.frame.centerX, cy = element.frame.centerY
        let lineage = self.lineage(of: element, in: elements)
        func bar(_ types: Set<String>) -> ElementInfo? {
            elements.first { bar in
                types.contains(bar.type) && !lineage.contains(bar.ref) && PaintOrder.drawnAbove(bar, element)
                    && bar.frame.x <= cx && cx <= bar.frame.x + bar.frame.width
                    && bar.frame.y <= cy && cy <= bar.frame.y + bar.frame.height
            }
        }
        switch finger {
        case .down:
            if topSafeAreaAdvisory(for: element, safeAreaTop: safeAreaTop, screen: screen) != nil { return "the top safe-area band" }
            return bar(["navigationBar"]).map(describe)
        case .up:
            return bar(["tabBar", "toolbar"]).map(describe)
        default:
            return nil
        }
    }

    /// 画面の主たる縦のスクロール容器 = `scrollable` を申告する要素のうち画面の
    /// `primaryContainerMinimumAreaRatio` 以上を占める最大のもの(対象を含む容器が無い形の送り先)
    public static func primaryScrollContainer(in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        let screenArea = screen.width * screen.height
        guard screenArea > 0 else { return nil }
        // 縦の容器か: 高さが「幅と画面の高さの小さいほう」の半分以上。幅だけで比べると、横向きの縦の一覧(874x272)が
        // 横長で外れ、隠れたバーの断りが横向きで効かなかった(10周目の探索 iultra F6)。細い横の帯(402x48)は従来どおり外れる
        return elements.filter {
            $0.scrollable == true && $0.frame.height >= min($0.frame.width, screen.height) * 0.5
                && $0.frame.width * $0.frame.height >= screenArea * primaryContainerMinimumAreaRatio
        }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
    /// 主たる容器とみなす面積比(画面比)。実測 E2EY-Flutter 一覧 402x700 / 402x874(0.80)・小さな横レーン(0.05 未満)を外す
    static let primaryContainerMinimumAreaRatio = 0.3

    /// 縁に「揃っている」とみなす差(座標の単位 = pt / Android は px)。貼り付く見出しは容器の縁に
    /// 正確に載る(実測 RN: 見出し y=403・容器 y=403)ので、丸めのぶんだけ許す
    static let pinnedBandEdgeTolerance = 2.0
    /// 帯とみなす幅(容器の幅に対する比)。見出しは容器いっぱい(実測 996/996)。縁に置いた小さなラベルを外す
    static let pinnedBandMinimumWidthRatio = 0.8

    /// **ソフトキーボードに潜った対象を上へ逃がす量**(`uncoverScrollJump` と同じ符号規約)。キーボードは常に下の帯なので、
    /// `uncoverScrollJump` の「覆いが容器の半分以上なら送らない」「覆いが容器の中心線のどちら側か」(モーダル・帯の判定)を当てない ——
    /// 背の低い容器では両方に当たり、送れば外れるのに送らなかった(E2EX-CMP の入力画面・in-app: 容器 306..840・キーボード 541..874・
    /// 対象 550..662 で 24/24 が赤)。外れきらない回は呼び手が撮り直して再判定する
    public static func uncoverKeyboardScrollJump(target: ElementInfo, keyboard: FTRect, container: FTRect,
                                                 minimumJump: Double = 60, margin: Double = 8) -> Double? {
        guard container.height > 0 else { return nil }
        let needed = target.frame.y + target.frame.height - keyboard.y + margin
        guard needed > 0 else { return nil }
        let jump = max(needed, minimumJump)
        return jump < container.height ? jump : nil
    }

    /// キーボードに潜った対象を送るときに指を当てる領域 = 容器のうちキーボードより上(`uncoverDragArea` の中心線の判定を当てない。
    /// 理由は `uncoverKeyboardScrollJump`)
    public static func keyboardUncoverDragArea(container: FTRect, keyboard: FTRect,
                                               minimumHeight: Double = 120) -> FTRect? {
        let bottom = min(container.y + container.height, keyboard.y)
        let area = FTRect(x: container.x, y: container.y, width: container.width, height: bottom - container.y)
        return area.height >= minimumHeight ? area : nil
    }

    public static func uncoverScrollJump(target: ElementInfo, coveredBy over: FTRect,
                                         container: FTRect,
                                         minimumJump: Double = 60, margin: Double = 8) -> Double? {
        guard container.height > 0 else { return nil }
        guard over.height < container.height / 2 else { return nil }
        // **どちら向きに送るかは「覆いが容器の中心線のどちら側にあるか」で決まる**。
        // 「覆いが対象の上か下か」では決まらない —— 中心を覆っている以上、覆いの矩形は
        // 必ず対象の中心を含むので、上下どちらの比較も成り立たない(最初の実装の誤り)。
        // **「容器の縁に接しているか」でも決まらない** —— タブバーの下端は
        // セーフエリアぶん内側にあり、内容を潜らせた容器の下端とは揃わない
        // (E2E-iOS の witness で実測: 帯 778..840 / 容器 200..873)。
        // 中心線を跨ぐ覆い(中央のダイアログ等)は「どちらへ送っても外れない」ので nil
        let containerCentre = container.y + container.height / 2
        let overBottom = over.y + over.height
        if over.y > containerCentre {
            // 下側の帯(タブバー・固定フッタ・ソフトキーボード)= 対象を上へ逃がす
            let needed = target.frame.y + target.frame.height - over.y + margin
            guard needed > 0 else { return nil }
            let jump = max(needed, minimumJump)
            return jump < container.height ? jump : nil
        }
        if overBottom < containerCentre {
            // 上側の帯(ナビゲーションバー)= 対象を下へ逃がす
            let needed = overBottom - target.frame.y + margin
            guard needed > 0 else { return nil }
            let jump = max(needed, minimumJump)
            return jump < container.height ? -jump : nil
        }
        return nil
    }

    public static func describe(_ element: ElementInfo) -> String {
        if let id = element.identifier, !id.isEmpty { return "#\(id)" }
        if let label = element.label.map(FlowMatchMode.normalizeInvisibleCharacters), !label.isEmpty {
            return "\(element.type) \"\(label)\""
        }
        // id もラベルも無い入力欄はプレースホルダで名指しする(木の表記 `ph="…"` と同じ形)。型名だけだと、同じ画面の
        // 別の入力欄(焦点が残っている欄など)と区別できず、注記が別の欄を指しているように読める
        if let placeholder = element.placeholder.map(FlowMatchMode.normalizeInvisibleCharacters), !placeholder.isEmpty {
            return "\(element.type) ph=\"\(placeholder)\""
        }
        return element.type
    }

    /// 要素が画面の縁で**見切れている**か。ビューポートより大きい要素(長文など)は
    /// どう送っても収まらないので false(送り続けて maxSwipes を使い切らせない)。
    /// はみ出しが `clipTolerance` 以下なら縁ぴったり = 見切れていない
    public static func isClippedByViewport(_ element: ElementInfo, screen: FTRect) -> Bool {
        let frame = element.frame
        // **等しいときは「大きい」ではない**: リストの行は容器と同じ幅を持つのが普通で、
        // `<` にすると幅一致の行が丸ごと判定から漏れる(実測: 下端で見切れた行が
        // 可視とみなされ、タップが容器の外のタブバーに当たって別画面へ遷移した)
        guard frame.height > 0, frame.width > 0,
              frame.height <= screen.height, frame.width <= screen.width else { return false }
        let t = clipTolerance
        return frame.y < screen.y - t
            || frame.y + frame.height > screen.y + screen.height + t
            || frame.x < screen.x - t
            || frame.x + frame.width > screen.x + screen.width + t
    }

    /// 見切れと数えないはみ出し[pt / Android は px]。座標の浮動小数の割れを吸う: Flutter は見切れた要素の枠を
    /// 見えている部分へ切り詰めて出し、その縁が容器の縁を 1e-5 だけ割る(E2EX-Flutter のグリッド: 容器の上端 170 に
    /// `#cell_46` が y=169.99998)。割れを見切れと読むと戻しの寄せが極小になって全力の送りへ落ち、対象を飛び越した。
    /// CMP の in-app でも下端 766.67 が割れた。0.5 = 割れ(1e-5)と XCUITest の座標の刻み(1/3pt)を吸い、
    /// 1pt のはみ出しは本物の見切れとして従来どおり扱う(`testClippedByViewportDetectsEachEdge`)
    public static let clipTolerance: Double = 0.5

    /// **またぎ解消に必要な最小スクロール量**(+マージン)。またぎ補正に recoveryJump
    /// (容器の 40% 位置へ寄せる)を使うと寄せ過ぎる —— 実害: SwiftUI の素の
    /// scrollView が木に出るようになった(版58)ことで補正がネイティブ画面でも発火し、
    /// 約330px の寄せが観測対象の echo ラベルまで仮想化の外へ流して、タップは成立したのに
    /// アサーションが要素を見失った(E2E-iOS の3シナリオが決定的に失敗)。
    /// 60 の床上げは dragGesture の実行下限(距離 50 超)を割らないため —— 割ると
    /// overflow の小さいまたぎ(Compose の実測は中心が縁から 2〜12px 外)で寄せ自体が不発になる
    public static func straddleJump(for element: ElementInfo, container: FTRect) -> Double? {
        let margin = edgeLiftMargin
        let bottomOverflow = (element.frame.y + element.frame.height)
            - (container.y + container.height) + margin
        let topOverflow = container.y - element.frame.y + margin
        if bottomOverflow > margin { return max(bottomOverflow, minimumEdgeLiftJump) }
        if topOverflow > margin { return -max(topOverflow, minimumEdgeLiftJump) }
        return nil
    }

    /// 縁から外す送りの余白(pt/px)。縁にぴったり付けると丸めで再び 1 未満はみ出すので少し内側へ
    static let edgeLiftMargin = 12.0
    /// 縁から外す送りの下限(pt/px)。dragGesture の実行下限(距離 50 超)を割らないため(straddleJump の doc)
    static let minimumEdgeLiftJump = 60.0

    /// **容器の下端で見切れた要素を、撃つ前に全体が見えるまで上へ送る量**(DSL の tap / type)。
    /// iOS は ref を撃つとブリッジが frame の中心へ解決するので、見切れた要素の中心は描かれていない所に落ち、
    /// 焦点が立たないまま打った(実測: E2EX-CMP の `#field_bottom` は枠 827..873 と申告されるが絵は上の縁しか
    /// 描かれず、XCUITest の type が 0 文字で 422)。**Android も送る**: 木は枠を容器の見えている所に切るが、容器の枠は
    /// 送られない内側の余白を含みうり、見えている部分の中心がその余白に落ちて何も押さなかった(実測: CMP の DropdownMenu の
    /// 容器 (180,209 770x330)・最初の行は 22px = 8dp 下から・切れた最下行 (180,495 770x44) の本当に見えているのは上の 22px。
    /// DR-231 の追補)。判定は `clippedAtContainerEdge`(警告と同じ)、欠けた高さは
    /// 同じ幅・同じ型・同じ深さの兄弟の行の高さから推す。送り過ぎは害が無い(次の判定で見切れが無ければ撃つ)。
    /// 余白は Android の px の木でも 12 のまま(換算しない): Pixel 4a の DR-231 の追補の形(欠け 88px・送りの外の余白 22px)は送り 100px の後、
    /// 木が行を容器の枠で切るので再判定で見切れが消え、中心が余白より上に入って選べた(3/3。行の下 10px は余白の下のまま = 「全体が見えた」
    /// ではない)。所要は tap 3.43 秒・余白を換算した 121px の版で 3.52 / 3.56 秒 = 差はドラッグが伸びた分の範囲で、2本目の送りは出ていない見込み
    /// (足跡の pass は見ていない)。余白が大きく行が低い組では中心が余白に残りうる(未観測)
    public static func bottomEdgeClipLift(_ element: ElementInfo, in elements: [ElementInfo]) -> Double? {
        bottomEdgeClip(element, in: elements)?.jump
    }

    /// `bottomEdgeClipLift` の送り量と、**見切れの原因の容器**(下端で見切れたと判定した祖先。注記が名指すのもこの容器)。
    /// 送る(ドラッグを置く)容器は呼び手がこれを使う: 最も近い送れる祖先(`ContainerGeometry.clippingContainer`)を使うと、入れ子の
    /// 縦の一覧の中の横の棚(見切れて画面の下端に貼り付いた枠)を選び、覆いの矩形が容器の全部になってドラッグを置く場所が無かった
    public static func bottomEdgeClip(_ element: ElementInfo, in elements: [ElementInfo]) -> (container: FTRect, jump: Double)? {
        guard let container = clippedAtContainerEdge(element, in: elements),
              isClippedAtBottomEdge(element, container: container) else { return nil }
        let rowHeight = elements.filter {
            $0.ref != element.ref && $0.depth == element.depth && $0.type == element.type
                && sameRowWidth($0.frame.width, element.frame.width)
        }.map(\.frame.height).max() ?? element.frame.height
        return (container.frame, max(rowHeight - element.frame.height + edgeLiftMargin, minimumEdgeLiftJump))
    }

    /// **欄の中心が、欄を切り取る容器の上端より上にあるとき、中へ戻す送り量(負 = 内容を下へ・指を下へ)**。
    /// 焦点を立てるタップ(type / clearInput)は欄の中心を叩く。直前の欄をキーボードの下から出す送りが次の欄を容器の上へ押し出すと、
    /// 見えているのは下の一部だけで、中心は容器の外(固定の帯・縁)に落ち、焦点が前の欄に残った(E2EX-RN 入力の種類: 欄が
    /// (16,234 370x56)・容器が (16,266 370x388) = 中心 262 は上端 266 の外)。
    /// 判定は幾何の事実(容器の枠と欄の枠)だけ: 中心が上端より上・欄の一部はまだ容器の中。塗り順は見ない。
    /// 容器の外へ出きった欄(一部も無い)は「通り過ぎた」で、ここでは送らない。量は `straddleJump` と同じ(下限つき)
    public static func topEdgeCentreLift(_ element: ElementInfo, container: FTRect) -> Double? {
        guard element.frame.centerY < container.y,
              element.frame.y + element.frame.height > container.y,
              let jump = straddleJump(for: element, container: container), jump < 0 else { return nil }
        return jump
    }

    /// **容器の縁にまたがった(一部が容器の外へ出ている)タップ対象**と、その容器・寄せ量。
    /// DSL(`StepExecutor` の寄せ)と MCP(`ft_tap` の警告)が共有する唯一の判定。
    /// 容器と全く交差しないもの(`outsideDeclaredScroller` / ghost の側)は含めない
    public static func straddlingContainerEdge(_ element: ElementInfo, in elements: [ElementInfo],
                                               inferring: Bool = true)
        -> (container: FTRect, jump: Double)? {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements,
                                                                  inferring: inferring),
              ScrollGeometry.intersection(element.frame, container) != nil,
              isClippedByViewport(element, screen: container),
              focusMayShiftContent(element) || !centreInside(element.frame, container),
              let jump = straddleJump(for: element, container: container) else { return nil }
        return (container, jump)
    }

    /// 縁またぎを危険と言う相手の型。**またぎの害は焦点で中身が動くこと**(Compose は文字の欄が焦点を受けると bringIntoView で
    /// 中身を寄せ、キーボードで縮んだ窓へ大きく動かすと隣の行が指の下へ来る)なので、焦点を取らない部品(ボタン等)で中心が容器の中なら
    /// 中心のタップはその部品に届く(実測・Apple マップの地図モードのボタンが容器から 2pt はみ出すだけで警告と空振りの寄せが出た。
    /// タップは届いて checked になった)。中心が容器の外の形は型に関わらず従来どおり
    static let focusShiftTypes: Set<String> = ["textField", "secureTextField", "searchField", "textView"]

    static func focusMayShiftContent(_ element: ElementInfo) -> Bool {
        focusShiftTypes.contains(element.type)
    }

    static func centreInside(_ frame: FTRect, _ container: FTRect) -> Bool {
        container.x <= frame.centerX && frame.centerX <= container.x + container.width
            && container.y <= frame.centerY && frame.centerY <= container.y + container.height
    }

    /// **報告された frame の中心が容器の外に落ちるとき、実際に見えている部分の矩形**を返す。
    /// 中心が容器の中なら nil = ref でタップする(ブリッジが frame の中心へ解決)。
    /// DSL(`StepExecutor.visibleTapRect` が転送)と MCP の ft_tap(ref)が共有する唯一の判定。
    ///
    /// フレームワークは縁をまたぐ行を「原点はクリップ前・サイズはクリップ後」の混成で返すため、
    /// **frame の中心が可視域の外に落ちる**。実測(S0110 を8並列で 80 サンプル):
    /// **失敗 40 件の全部**でタップ座標が容器の外だった(完全に外 14 / またぎ 26)。
    /// **整定でも追加スワイプでも直らない**(木は1ピクセルも動かない = frame は安定していて、ただ間違っている)。
    /// 送る方向は 2/10 → 5/10 の自傷を実測済み。残るのは**座標そのものを直す**ことだけで、
    /// 見えている部分は実在するのでそこを撃てば当たる
    public static func visibleTapRect(for element: ElementInfo, in elements: [ElementInfo],
                                      inferring: Bool = ContainerGeometry.containerInferenceEnabled,
                                      scale: Double = 1) -> FTRect? {
        // **床は木の単位へ換算してから比べる**(scale = AppDriver.pointScale。iOS=1・Android=密度)
        let floor = minimumVisibleTapExtent * scale
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring),
              let visible = ScrollGeometry.intersection(element.frame, container),
              // **細すぎる帯は撃たない**(容器の推測が外れていた場合、わずかな重なりを叩くと より悪い場所へ当たる)
              visible.height >= floor,
              visible.width >= floor else { return nil }
        let center = (x: element.frame.centerX, y: element.frame.centerY)
        let inside = center.x >= container.x && center.x <= container.x + container.width
            && center.y >= container.y && center.y <= container.y + container.height
        return inside ? nil : visible
    }

    /// **中心が容器の外に落ち、見えている部分が床(`minimumVisibleTapExtent` × scale)に届かない**要素の、
    /// 見えている厚み(短いほうの辺)と換算後の床。`visibleTapRect` が nil を返す理由のうち
    /// 「細すぎる」だけを取り出す —— nil のまま ref で撃つと frame の中心 = 容器の外の余白を叩き、
    /// 何も押さないまま ok になる(横向き CMP の容器の下端に 2px だけ入った行)。
    /// 容器と重ならない(交わりが無い)・中心が容器の中の要素は対象外(nil)。単位は木の単位(iOS=pt / Android=px)
    public static func thinVisibleSliver(for element: ElementInfo, in elements: [ElementInfo],
                                         inferring: Bool = ContainerGeometry.containerInferenceEnabled,
                                         scale: Double = 1) -> (visible: Double, floor: Double)? {
        let floor = minimumVisibleTapExtent * scale
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring),
              let visible = ScrollGeometry.intersection(element.frame, container),
              visible.height < floor || visible.width < floor else { return nil }
        let inside = element.frame.centerX >= container.x && element.frame.centerX <= container.x + container.width
            && element.frame.centerY >= container.y && element.frame.centerY <= container.y + container.height
        return inside ? nil : (min(visible.height, visible.width), floor)
    }

    /// 縁またぎの警告文(MCP が使う。DSL は寄せるので文言を持たない)。
    /// 見えている部分を撃っても、Compose は focus 時に内容を動かして隣の行が指の下へ来ることがある
    /// `operation` = 文言の操作名("tap" / "long press" / "double tap" / "drag" 等。既定値を置かない = 呼び手に決めさせる)
    public static func straddleAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                        inferring: Bool = true, operation: String) -> String? {
        guard straddlingContainerEdge(element, in: elements, inferring: inferring) != nil else {
            return sideEdgeCentreAdvisory(for: element, in: elements, inferring: inferring, operation: operation)
        }
        return "the target straddles the edge of its scroll container (partly clipped), so the"
            + " \(operation) may land on a neighbouring row — scroll it fully inside the container first"
    }

    /// **横の容器の左右の縁で切れ、frame の中心が容器の外に落ちる**要素の警告(`straddleAdvisory` の横版)。
    /// `straddleJump` は縦の寄せ量しか持たないので `straddlingContainerEdge` には載らず、ref(= frame の中心)を撃つ MCP は
    /// 容器の外の余白を無警告で撃っていた(実機 SE3 の横カルーセル: 中心 x=12・容器の左端 16)。DSL は
    /// `StepExecutor.visibleTapRect` が見えている部分へ寄せるので当たる。**中心が容器の中なら言わない**
    /// (縁で切れていても中心は描かれていて当たる = 横カルーセルの端の項目ごとに警告すると毎回のノイズ)。
    /// 縦に切れた要素は `straddlingContainerEdge` の側が先に拾うので、ここは横の外側だけを見る
    static func sideEdgeCentreAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                       inferring: Bool, operation: String) -> String? {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements,
                                                                  inferring: inferring),
              container.width > 0, element.frame.width > 0,
              element.frame.width <= container.width,
              ScrollGeometry.intersection(element.frame, container) != nil else { return nil }
        let centreX = element.frame.centerX
        guard centreX < container.x || centreX > container.x + container.width else { return nil }
        return "its centre (\(Int(centreX)), \(Int(saturating: element.frame.centerY))) falls outside the side edge of its scroll"
            + " container (partly clipped), so the \(operation) lands on the empty margin beside it, not on the visible part —"
            + " scroll it fully inside the container first"
    }

    /// 「そもそも無効」。**撃つ座標に依らない**ので、どの経路でも同じことが言える
    public static func disabledAdvisory(for element: ElementInfo) -> String? {
        element.enabled ? nil : "the target is disabled, so this almost certainly did nothing"
    }

    /// `waitUntilEnabledOutcome` が期限まで待ち切れずに撃った回の説明。**撃った後に有効になったかは木から分からない**ので断言しない
    /// (待ちの終わりと撃つ間に読み込みが終わって効いた回がある)。`disabledAdvisory` の代わりに呼び手が選ぶ
    public static func disabledAfterWaitAdvisory(waitedMs: Int) -> String {
        "the target was still disabled when last read, after waiting \(waitedMs)ms for it to become enabled, so the action may have done nothing"
            + " — if it enables later (loading), raise waitSeconds:"
    }

    /// 「中心が画面の外」。ウィンドウ外のタッチは hitTest に乗らず**黙って落ちる**ので、
    /// frame の中心を撃つ経路では確実に空振りになる。これも**frame の中心を撃つときにしか
    /// 言えない**(`visibleTapRect` で見えている部分へ寄せたなら撃つ点は画面内)。
    ///
    /// 実測(Compose iOS のカレンダー): ヘッダ裏へスクロールで抜けた
    /// `#slot_07` (0,-46 402x56) — 中心 y=-18 — への ref タップが "done" を返し、
    /// 画面は 1px も変わらなかった。スクロール直後の木は縁の外の要素を frame ごと残すので、
    /// エージェントが古い位置感覚のまま撃つとこの形になる
    /// 画面の縁の丸め誤差を「画面外」と言わないための猶予(pt/px)。
    /// 実測(Apple マップの ios-home): 下端バーの `#SubtitleLabel` は中心が 874.3 と
    /// screen.height=874 を **0.3pt** だけ超える —— 見えているラベルに「ほぼ確実に空振り」は嘘
    public static let offscreenCentreTolerance = 2.0

    public static func offscreenAdvisory(for element: ElementInfo, screen: FTRect) -> String? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        let pad = offscreenCentreTolerance
        let inside = cx >= screen.x - pad && cx <= screen.x + screen.width + pad
            && cy >= screen.y - pad && cy <= screen.y + screen.height + pad
        guard !inside else { return nil }
        // 枠の一部が画面に見えているなら「何も起きない」と断言しない(横向きで下へはみ出した行は押せた・下端の細い帯は押せなかった =
        // 見える部分があっても当たるかは位置次第で、木からは分からない)
        let visibleW = min(element.frame.x + element.frame.width, screen.x + screen.width) - max(element.frame.x, screen.x)
        let visibleH = min(element.frame.y + element.frame.height, screen.y + screen.height) - max(element.frame.y, screen.y)
        if visibleW > 0, visibleH > 0 {
            return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is outside the visible screen, although part of it"
                + " (\(Int(visibleW))x\(Int(visibleH))) is drawn — a touch at the centre does not land on the element, so this may have done nothing"
        }
        return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is outside the visible screen,"
            + " so this almost certainly did nothing"
    }

    /// 「撃つ座標そのものが画面の矩形内か」の**無検証の生判定**(要素の中心ではなく、呼び手が
    /// 直接渡した (x, y))。**MCP(`offscreenCoordinateError`)とライブ操作(`ApiLiveCommand`)が
    /// 共有する唯一の定義元**(`LiveControlExitParityTests` の `sharedJudgements` に載っている名前 =
    /// `isPointOnScreen`。片方だけ判定すると同じ座標が一方でだけ拒否される)。
    /// `offscreenAdvisory` とは別物 —— あちらは要素の中心に丸め誤差の猶予(2pt)を持つ「たぶん
    /// 空振り」の助言、こちらは縁も含めた exact な範囲判定(縁は外: 幅 1080 なら x∈[0,1080))。
    ///
    /// screen が分からない(width/height <= 0)ときは true(「分からない」を「外れている」と
    /// 読まない)。非有限値は false
    public static func isPointOnScreen(x: Double, y: Double, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0 else { return true }
        guard x.isFinite, y.isFinite else { return false }
        return x >= screen.x && x < screen.x + screen.width
            && y >= screen.y && y < screen.y + screen.height
    }

    /// 点が画面の**上の外**(y < screen.y)か。`isPointOnScreen` と同じ screen(分からなければ false・非有限は false)。
    /// 上の外へ撃つとステータスバーのタップ(先頭へ戻る)になり、要素は押されない。下・横の外は探索が動かせるので含めない
    public static func isPointAboveScreen(x: Double, y: Double, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0, x.isFinite, y.isFinite else { return false }
        return y < screen.y
    }

    /// 要素の中心が画面の上の外にあるか。**画面より背の高い要素は除く**(中心の位置が「押せる場所」を言わない =
    /// `offscreenScrollGateAdvisory` の寸法免除と同じ考え方)
    public static func centreIsAboveScreen(_ element: ElementInfo, screen: FTRect) -> Bool {
        guard element.frame.height <= screen.height else { return false }
        return isPointAboveScreen(x: element.frame.centerX, y: element.frame.centerY, screen: screen)
    }

    /// DSL の `swipePointToPoint` の始点・終点が**画面の外**か。`isPointOnScreen` と違い**縁ちょうどは内**(閉区間 =
    /// in-app ブリッジの画面内判定と同じ。幅 402 の終点 x=402 を使うシナリオを赤にしない)。
    /// `screen` が nil(まだ読んでいない)のときは**読まずに言える分だけ**: 非有限と原点より前(負の座標)。
    /// 画面の大きさの外は読んだときだけ言える(払いの毎手に木の読みを足さない)。画面が分からない(幅高さ 0)ときは false
    public static func isDragPointOffScreen(x: Double, y: Double, screen: FTRect?) -> Bool {
        guard x.isFinite, y.isFinite else { return true }
        guard let screen, screen.width > 0, screen.height > 0 else { return x < 0 || y < 0 }
        return x < screen.x || x > screen.x + screen.width || y < screen.y || y > screen.y + screen.height
    }

    /// スクロール探索の「見つかった」ゲート専用の画面外判定。`StepExecutor.isClippedByViewport`
    /// と同じサイズ免除を**軸ごとに**重ねる ——ある軸のサイズが `0 < size <= screen` に収まる
    /// ときだけ、その軸の中心はみ出しを判定に使う。収まらない(oversized/ゼロ)軸は判定から外す。
    /// **isClippedByViewport の全体免除とは意味が違う**: あちらは「寄せ(nudge)を諦める」判定で
    /// 要素全体の可否を1つに畳んでよいが、ここは「found を疑うか」の判定なので、収まる軸で
    /// 中心が画面外なら oversized な相方の軸に免除を借りて found と言ってはいけない
    /// (実例: 画面 402x874 で高さ1000のページャセルが x=800 = 横に完全に画面外。縦が
    /// oversized でも、収まる横軸の画面外は無視できない)。両軸とも oversized/ゼロなら
    /// 判定材料が無いので nil(先述の全体免除と同じ帰結)。MCP 側の scroll_to 再照合
    /// (`MCPServer+Snapshot.swift`)もこれへ揃える(単独の `offscreenAdvisory` ではなくこちら)
    public static func offscreenScrollGateAdvisory(for element: ElementInfo, screen: FTRect) -> String? {
        guard let c = offscreenScrollGateCentre(for: element, screen: screen) else { return nil }
        return "its centre (\(Int(saturating: c.x)), \(Int(saturating: c.y))) is outside the visible screen,"
            + " so this almost certainly did nothing"
    }

    /// `offscreenScrollGateAdvisory` の**判定だけ**(文言を持たない)。ゲートが効くとき要素の中心を返す。
    /// **共有するのは判定であって文言ではない**: 探索の「見つかった」ゲート・MCP の再照合・
    /// `requireVisible` の幾何 Tier-0(`StepExecutor.occlusionFlip`)が同じ述語を使い、
    /// 「撃っても何も起きない」「見えていない」は呼び手が自分の言葉で書く
    public static func offscreenScrollGateCentre(for element: ElementInfo,
                                                 screen: FTRect) -> (x: Double, y: Double)? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        let frame = element.frame
        let widthFits = frame.width > 0 && frame.width <= screen.width
        let heightFits = frame.height > 0 && frame.height <= screen.height
        guard widthFits || heightFits else { return nil }
        let cx = frame.x + frame.width / 2
        let cy = frame.y + frame.height / 2
        let pad = offscreenCentreTolerance
        let xInside = cx >= screen.x - pad && cx <= screen.x + screen.width + pad
        let yInside = cy >= screen.y - pad && cy <= screen.y + screen.height + pad
        guard (widthFits && !xInside) || (heightFits && !yInside) else { return nil }
        return (cx, cy)
    }

    /// 「中心が中身のどこにも乗らない」。**frame の中心を撃つときにしか言えない** ——
    /// 呼び出し側が見えている部分の中心へ寄せる(`StepExecutor.visibleTapRect`)場合、
    /// 撃つ点が変わるので「背後へ抜けた」は嘘になる
    public static func missedContentAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                             screen: FTRect) -> String? {
        guard let inner = missesItsOwnContent(element, in: elements, screen: screen) else {
            return nil
        }
        // **`describe` と同じ「名指し」であってセレクタの保証はしない**
        // (ラベルはエスケープを通していない)。「代わりにこれを狙え」という助言だが、
        // 対象は読み手が見て選ぶための短い名前で、DSL に書ける保証まで負わせていない
        let name = inner.identifier.map { "#\($0)" } ?? inner.label.map { "\"\($0)\"" } ?? inner.type
        // **届いたとは言い切らない**: 型が other でも押せる要素がある(RN の accessible={false} の Pressable は木に押せる印を出さず、
        // 撃てば onPress に届く = 35周目 im4 F1 4/4)。押した後の画面の変化はここでは見ていない
        return "the target does not report itself as interactive and its centre is not over any of its own content,"
            + " so the touch may have gone to whatever is behind it — if nothing happened, aim at \(name) instead"
    }

    /// キーボード chrome とみなす identifier。**申告 keyboardFrame と交差するものだけ**を
    /// 対象にする(無条件に identifier で拾うと、画面の別の場所にある同名要素で矩形が暴発する)
    public static let keyboardChromeIdentifiers: Set<String> = ["inputView", "SystemInputAssistantView"]

    /// 「中心が画面上端の安全領域(ステータスバー・ノッチ・Dynamic Island の帯)の中」の**中心点だけの判定**。
    /// 材料はブリッジが申告する `SnapshotResponse.safeAreaTop` だけ —— 帯の高さは木に載らず機種で違うので、
    /// 定数では決めない。**`.unknown`(XCUITest・API 30 未満の Android・キーウィンドウ無し)は何も言わない**
    /// (「不明」を「帯が無い」とも「帯の中」とも読まない)。申告が 0(横向き等)も帯が無いので言わない。
    /// 中心が画面の上端より上は `offscreenAdvisory` の担当なのでここでは言わない。**警告のみ**。
    /// 文言の中核だけ共有し、前後の名指しと逃げ道は呼び手が足す(`KeyboardOcclusion.advisory` と同じ分担)
    public static func topSafeAreaAdvisory(for element: ElementInfo, safeAreaTop: SafeAreaTop,
                                           screen: FTRect) -> String? {
        guard case .measured(let top) = safeAreaTop, top > 0, top.isFinite else { return nil }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard cy >= screen.y, cy < screen.y + top else { return nil }
        return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is inside the top safe-area band (the top \(Int(saturating: top)) of the screen:"
            + " status bar / notch / Dynamic Island), where the touch can go to the system instead of"
            + " this element. Scroll it clear of the band first if the tap has no effect"
    }

    /// 中心が上端の帯の中の要素を、**帯の下に見えている部分**の中心へ寄せる y(寄せなければ nil)。
    /// 下端のジェスチャ帯(`ScrollGeometry.tapYClearingBottomGestureBand`)と同じ形。帯の判定は `topSafeAreaAdvisory` と同じ材料
    /// (`.unknown`・0 は nil)。見えている部分が 1pt 以下なら寄せない(警告のまま)
    public static func topBandTapY(for frame: FTRect, safeAreaTop: SafeAreaTop, screen: FTRect) -> Double? {
        guard case .measured(let top) = safeAreaTop, top > 0, top.isFinite else { return nil }
        let bandBottom = screen.y + top
        guard frame.centerY >= screen.y, frame.centerY < bandBottom else { return nil }
        let bottom = min(frame.y + frame.height, screen.y + screen.height)
        guard bottom > bandBottom + 1 else { return nil }
        return (bandBottom + bottom) / 2
    }

    /// 「中心がソフトキーボードの下」の**中心点だけの判定**。木からは判定できない
    /// (キーボードはスナップショットの対象外)ので、ブリッジが申告する `keyboardFrame` でだけ
    /// 言える。**警告のみ**(新しい検知は拒否でなく警告から。start-new-detections-as-warnings)。
    ///
    /// 実測(iOS): キーボード下の候補行 ref タップが警告なしで顔文字キーに当たった。
    /// ツリー内の inputView は子孫が全部除外された空葉になり、既存の空葉コンテナ除外
    /// (`OcclusionGeometry.isBlankLeafContainer`。誤検知対策)で遮蔽候補から外れる —— だからツリー由来の
    /// 遮蔽判定では原理的に拾えない。
    ///
    /// **chrome 自身の除外はこの関数の責務ではない** —— それは `KeyboardOcclusion.advisory(for:)`
    /// が呼び出し前に行う。直接呼ぶ側(単体テスト等)は中心点だけで判定される
    public static func keyboardCoveredAdvisory(_ element: ElementInfo,
                                               keyboardFrame: FTRect?, operation: String = "tap") -> String? {
        guard let keyboardFrame else { return nil }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard cx >= keyboardFrame.x, cx <= keyboardFrame.x + keyboardFrame.width,
              cy >= keyboardFrame.y, cy <= keyboardFrame.y + keyboardFrame.height else { return nil }
        return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is under the soft keyboard — the \(operation) will land"
            + " on the keyboard, not this element. Close the keyboard first (hideKeyboard), or scroll"
            + " the element clear of it"
    }

    /// inapp-boost モードで type / clear を XCUITest へ回してよいか: 焦点の無い欄の中心が、主ドライバ(in-app)の申告した
    /// キーボードの下なら回さない(true)。XCUITest の枠は Enter で焦点が次の欄へ移る間に画面の外(y=891)で来るので、ランナーは
    /// 中心を撃ってキーを押し、焦点のある別の欄を書き換えた(OI-163 ①)。in-app は自分の確かな枠で見えている帯を叩くか、撃たずに断る
    /// (`FocusLanding.focusTapPoint`)。焦点のある欄はドライバが叩かないので見ない(`reachPastKeyboard` の同じ例外)
    public static func focusTapCentreUnderKeyboard(_ element: ElementInfo, keyboardWitness: FTRect?, screen: FTRect?) -> Bool {
        guard element.focused != true, let kb = keyboardWitness,
              screen.map({ KeyboardWait.onScreen(kb, screen: $0) }) ?? true else { return false }
        return keyboardCoveredAdvisory(element, keyboardFrame: kb) != nil
    }

    /// 対象の枠と、その中心を覆う最前面の枠が、2つの木で同じか(キーボードを閉じた後の読み直しの終わり =
    /// `StepExecutor.settleCoverAfterKeyboardClose`)
    public static func coverGeometryUnchanged(_ before: ElementInfo, in a: SnapshotResponse,
                                              _ after: ElementInfo, in b: SnapshotResponse) -> Bool {
        guard before.frame == after.frame else { return false }
        let coverA = overlayCoveringForUncover(before, in: a.elements, screen: a.screen)?.frame
        let coverB = overlayCoveringForUncover(after, in: b.elements, screen: b.screen)?.frame
        return coverA == coverB
    }

    /// 容器の縁で細い帯に切れた要素(ラベルは付いているが実際には掴めないほど狭い)。
    /// 実測(Apple マップ): 右端で幅9pxに切れたタブ「サンライズ瀬戸」(9x137)。
    /// アイコン(9x13 等)は縦横比条件(細い辺の対辺が `sliverLongDimension` 未満)で除外される
    public static let sliverThinDimension: Double = 10
    public static let sliverLongDimension: Double = 30

    /// **画面端に接した**細い帯の閾値。sliverThinDimension(10)より緩めるが、
    /// デザイン上ただ細いだけの要素(端に接していない)を巻き込まないよう画面端接触を必須にする
    /// (実測: Google マップのモードタブ「2 時間 26」が (1068,449 12x59)・画面幅1080で
    /// 幅12px、素の閾値10を取りこぼした)
    public static let edgeSliverThinDimension: Double = 14
    /// 画面端とみなす許容誤差(pt/px)。縁の丸め差を「接していない」と誤判定しないための猶予
    public static let edgeSliverTolerance: Double = 1

    /// 枠が細い帯(高さか幅が `sliverThinDimension` 以下・もう一辺が `sliverLongDimension` 以上)に潰れた要素。ラベルは問わない。
    /// キーボードで窓が縮み、下のボタンの枠が高さ 2 まで潰れて残る形(実機 CMP)の判定に使う = 中心を撃っても要素には当たらない
    public static func isCollapsedFrame(_ element: ElementInfo) -> Bool {
        let w = element.frame.width, h = element.frame.height
        return (h <= sliverThinDimension && w >= sliverLongDimension)
            || (w <= sliverThinDimension && h >= sliverLongDimension)
    }

    /// キーボードが出ている間に、下のバー(タブ列等)が縮んだ窓の底へ上がってきて対象の中心を覆っている形(実機 RN: キーボード表示中に
    /// 下のクリアボタンを撃つとタブへ当たる)。覆いの下端がキーボードの上端に接している(`keyboardTouchTolerance` 以内か食い込む)ときだけ。
    /// キーボードを閉じればバーは下へ戻る = 人は閉じてから押す。**覆いが別の理由で居るとき(モーダル等)は言わない**
    public static func coveredByBarRaisedAboveKeyboard(_ element: ElementInfo, in elements: [ElementInfo],
                                                       screen: FTRect, keyboard: FTRect?) -> ElementInfo? {
        guard let keyboard,
              let over = overlayCoveringForUncover(element, in: elements, screen: screen),
              over.frame.y + over.frame.height >= keyboard.y - keyboardTouchTolerance else { return nil }
        return over
    }
    /// 覆いの下端がキーボードの上端に「接している」とみなす隙間(pt / px)。丸め・影の差を許す
    static let keyboardTouchTolerance = 2.0

    public static func isClippedSliver(_ element: ElementInfo, screen: FTRect) -> Bool {
        let label = FlowMatchMode.normalizeInvisibleCharacters(element.label ?? "")
        guard label.count >= 2 else { return false }
        let w = element.frame.width
        let h = element.frame.height
        if (w <= sliverThinDimension && h >= sliverLongDimension)
            || (h <= sliverThinDimension && w >= sliverLongDimension) {
            return true
        }
        guard screen.width > 0 else { return false }
        let tol = edgeSliverTolerance
        let atLeftOrRight = element.frame.x <= screen.x + tol
            || element.frame.x + element.frame.width >= screen.x + screen.width - tol
        guard atLeftOrRight, w <= edgeSliverThinDimension, h >= sliverLongDimension else {
            return false
        }
        return true
    }
}

/// 実効矩形(chrome で広げた申告 keyboardFrame)と、chrome 自身・その部分木の ref を
/// **1つにまとめた値**。常にセットで使われる —— 地球儀キー・変換候補バーのような chrome の
/// 部品は矩形の中に入るが、それらは「覆っている側」であって「覆われている側」ではないため、
/// 矩形だけを持ち回ると chrome 自身を chrome の下に隠れていると誤って言ってしまう。
///
/// ブリッジ申告の `keyboardFrame` は `.keyboard` ノードの frame だけで、**キー面のみ**を指す
/// (サジェストバー `SystemInputAssistantView` と、地球儀/Dictate 行を含む `inputView` の
/// 下端を含まない)。実測(iOS 3フィクスチャ): 申告 y=583..816 に対し、木にある chrome の frame
/// 和は y=538..874(画面高 874 = 下端まで)。
public struct KeyboardOcclusion: Sendable {
    /// 実効矩形。申告(reported)が無ければ nil
    public let frame: FTRect?
    /// chrome 自身と部分木の ref。この集合には「隠れている」と言わない
    private let excluded: Set<Int>
    /// Android の adjustResize で窓がキーボード上端まで縮み、覆われた要素が木から
    /// **消えている**(遮蔽ではなく脱落)形。根拠は非 excluded 要素の最下端(maxBottom)が
    /// 実効矩形の上端に一致し(差 ≤ 1pt/dp。`TapTargetGeometry.contains` と同じ丸め許容)、
    /// かつ実効矩形の上端より下へはみ出す要素が1つも無いこと。iOS は窓が縮まないため
    /// 常に false(はみ出す要素が残る。実測: Pixel 4a 実機 1267=1267 / 固定コーパス
    /// `and-form_keyboard` 1541=1541 が true・iOS 6画面と `and-maps_suggest_ime`・
    /// `and-browser_urlmenu` は要素がはみ出すため false)。
    /// **「隠れているものは数えられない」ので true だからといって「下に何も無い」とは言えない**
    public let windowResizedAboveKeyboard: Bool

    public static let none = KeyboardOcclusion(frame: nil, excluded: [], windowResizedAboveKeyboard: false)

    /// chrome が木に無ければ申告どおり・除外なし(旧ブリッジ・空葉除外で消えた場合の
    /// 後退防止。`ios-browser_startpage` と Android 全機種がこのケース)。
    /// **画面の外の申告はキーボード無し**(`KeyboardWait.onScreen`。隠れた・最小化したキーボードは nil ではなく
    /// 画面の下端より下の矩形で来る。実測: 画面高 874pt で (0,891 402x233) を「覆っている」と言っていた)。
    /// `screen` が nil(分からない)なら申告どおり
    public static func resolve(reported: FTRect?, in elements: [ElementInfo],
                               screen: FTRect?) -> KeyboardOcclusion {
        guard var reported else { return .none }
        if let screen, !KeyboardWait.onScreen(reported, screen: screen) { return .none }
        // 横向きの XCUITest は縦の座標系のままの枠(694x694 等 = 画面より高い)を申告・chrome の枠にも混ぜる(実機 iPhone 13 で再現)。
        // 画面に収まらない申告は木の `inputView` の枠に替え、収まらない chrome は実効矩形を広げる種にしない
        // (広げると画面の上半分を「キーボードの下」と断る)。ブリッジの `plausibleKeyboardFrame` の高さの規則と同じ向き —— 片方だけ変えない
        if let screen, !isPlausibleKeyboard(reported, screen: screen),
           let inputView = elements.first(where: { $0.identifier == "inputView" && isPlausibleKeyboard($0.frame, screen: screen) }) {
            reported = inputView.frame
        }
        // **OS の入力補助バー(WebView の欄の Previous / Next / Done)も覆いに入れる**: XCUITest の申告はバーを含まず、バーは申告に接しない
        // (予測変換の帯・すき間を挟む)ので交わりでは拾えない。外すと、バーの下に描かれた Web の要素を「覆われていない」と読み、撃った点が
        // バーに吸われて ✅ のまま押されていなかった(inapp-boost の XCUITest の木の照会で撃つ経路・E2E-RN の WebView。in-app ブリッジは版 341 から含めて申告する)
        let accessoryBars = KeyboardAccessoryDone.toolbars(in: elements, keyboard: reported)
        let seeds = (chromeElements(intersecting: reported, in: elements) + accessoryBars).filter { chrome in
            guard let screen else { return true }
            return isPlausibleKeyboard(chrome.frame, screen: screen)
        }
        guard !seeds.isEmpty else {
            return KeyboardOcclusion(frame: reported, excluded: [],
                                      windowResizedAboveKeyboard: resizedAboveKeyboard(
                                        frame: reported, excluded: [], in: elements))
        }
        let minX = seeds.reduce(reported.x) { min($0, $1.frame.x) }
        let minY = seeds.reduce(reported.y) { min($0, $1.frame.y) }
        let maxX = seeds.reduce(reported.x + reported.width) { max($0, $1.frame.x + $1.frame.width) }
        let maxY = seeds.reduce(reported.y + reported.height) { max($0, $1.frame.y + $1.frame.height) }
        let expanded = FTRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        // 広げた実効矩形で chrome を拾い直す —— 申告(reported)とは縁がちょうど接するだけの
        // chrome(SystemInputAssistantView が申告の直上に隣接する形)は seeds に入らないが、
        // 実効矩形には完全に収まる。ここで拾い直さないと、その部分木(地球儀キー等)が
        // 除外から漏れる
        let chrome = chromeElements(intersecting: expanded, in: elements) + accessoryBars
        var excluded: Set<Int> = []
        for c in chrome {
            excluded.insert(c.ref)
            excluded.formUnion(LocatorResolver.descendants(of: c, in: elements).map(\.ref))
        }
        return KeyboardOcclusion(frame: expanded, excluded: excluded,
                                  windowResizedAboveKeyboard: resizedAboveKeyboard(
                                    frame: expanded, excluded: excluded, in: elements))
    }

    /// 実効矩形が要素の中心を覆っているか(chrome 自身・その部分木は覆われる側に数えない)。
    /// 枠は同じ木の `elements` と同じ単位(iOS=pt / Android=px)で来るので、呼び手は同じスナップショットの値を渡す
    public func coversCentre(of element: ElementInfo) -> Bool {
        guard let frame, !excluded.contains(element.ref) else { return false }
        let f = element.frame
        let cx = f.x + f.width / 2, cy = f.y + f.height / 2
        return cx >= frame.x && cx <= frame.x + frame.width && cy >= frame.y && cy <= frame.y + frame.height
    }

    /// 画面より低い枠か(縦の座標系のまま横向きに申告された枠は画面より高くなる)。Runner の `isPlausibleKeyboard` の部分集合で、
    /// 幅・左右の位置は見ない(1pt 未満の食い違いで本物の chrome を落とさない)
    static func isPlausibleKeyboard(_ f: FTRect, screen: FTRect) -> Bool {
        f.width > 0 && f.height > 0 && f.height < screen.height
    }

    private static func resizedAboveKeyboard(frame: FTRect, excluded: Set<Int>,
                                             in elements: [ElementInfo]) -> Bool {
        let candidates = elements.filter { !excluded.contains($0.ref) }
        guard !candidates.isEmpty else { return false }
        let maxBottom = candidates.reduce(-Double.greatestFiniteMagnitude) {
            max($0, $1.frame.y + $1.frame.height)
        }
        guard abs(maxBottom - frame.y) <= 1 else { return false }
        return !candidates.contains { $0.frame.y + $0.frame.height > frame.y + 1 }
    }

    private static func chromeElements(intersecting rect: FTRect,
                                       in elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter {
            guard let id = $0.identifier,
                  TapTargetGeometry.keyboardChromeIdentifiers.contains(id) else { return false }
            return ScrollGeometry.intersection(rect, $0.frame) != nil
        }
    }

    /// 「中心がソフトキーボードの下」。**chrome 自身とその部分木には言わない**
    /// (地球儀キー・変換候補バー等は覆っている側であり、覆われているとは言えない)
    public func advisory(for element: ElementInfo, operation: String = "tap") -> String? {
        guard !excluded.contains(element.ref) else { return nil }
        return TapTargetGeometry.keyboardCoveredAdvisory(element, keyboardFrame: frame, operation: operation)
    }

    public func covers(_ element: ElementInfo) -> Bool { advisory(for: element) != nil }

    /// **中心がキーボードの下でも、上端側がキーボードの上に見えている要素の、見えている部分**(人はそこを押せる)。
    /// 床は `visibleTapRect` と同じ `minimumVisibleTapExtent` × scale(新しい定数は置かない)。
    /// キーボードの部品自身・実効矩形が無い・見えている部分が床に届かないときは nil
    public func visibleAboveKeyboard(_ element: ElementInfo, scale: Double = 1) -> FTRect? {
        guard let kb = frame, !excluded.contains(element.ref) else { return nil }
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        let f = element.frame
        let visibleHeight = min(f.y + f.height, kb.y) - f.y
        guard f.y < kb.y, visibleHeight >= floor, f.width >= floor else { return nil }
        return FTRect(x: f.x, y: f.y, width: f.width, height: visibleHeight)
    }

    /// キーボードの部品(chrome 自身とその部分木)か。アプリの要素として数えない呼び手が使う
    public func isKeyboardChrome(_ element: ElementInfo) -> Bool { excluded.contains(element.ref) }
}
