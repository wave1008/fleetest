// tap-target occlusion 判定(中心点内包で「撃つと何に当たるか」を名指しする)。
// MCP(`RefGuard`。転送のみ)と DSL(`TapTargetGeometry.occlusionAdvisory`)が共有する。
// `OcclusionSuspicion.covering` とは別軸(面積重なり率0.4・FM を呼ぶかの前段) —— 統合しない
// 理由はそちらの型 doc を参照。塗り順の実体は `PaintOrder`、包含/系譜の実体は `TapTargetGeometry`。

import Foundation

public enum OcclusionGeometry {

    /// 中心を覆う別要素。**除くのは自分の祖先と子孫だけ**(「自分より深いものだけ」に絞ると、
    /// タブより浅い遮蔽物 `#tab_controls` を実測で外してしまう。容器を数えない目的には祖先の除外で足りる)
    public static func occluder(of element: ElementInfo, in elements: [ElementInfo],
                         screen: FTRect, paintOrderIsReal: Bool = false) -> ElementInfo? {
        // `max(by:)` の述語は「$0 が $1 より奥か」= $1 が手前なら $0 < $1。
        // `drawnAbove` は z か ref の全順序なので、これで最前面がひとつ決まる
        occluders(of: element, in: elements, screen: screen, paintOrderIsReal: paintOrderIsReal)
            .max { PaintOrder.drawnAbove($1, $0) }
    }

    /// `occluder` の候補の全部(木の順)。`occluder` はこの中の最前面。塗り順の答え(DR-235)で最前面を選び直す呼び手が使う
    public static func occluders(of element: ElementInfo, in elements: [ElementInfo],
                                 screen: FTRect, paintOrderIsReal: Bool = false) -> [ElementInfo] {
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        let excluded = TapTargetGeometry.lineage(of: element, in: elements, paintOrderIsReal: paintOrderIsReal)
        let overlaidScrollContent = scrollContentUnderOverlay(element, cx: cx, cy: cy,
                                                              excluded: excluded, in: elements)
        // **いちばん手前を返す**(DSL の `OcclusionSuspicion.covering` と揃えた)。配列順で最初の候補を
        // 返すと中間層を名指しして実際の最前面(タップを受け取った要素)を素通しする。塗り順が
        // 採れる場では最前面を計算できるので、当てずっぽうを残す理由が無い
        let drawn = drawnWithinOwnScroller(element, in: elements, paintOrderIsReal: paintOrderIsReal)
        let isOccluder: (ElementInfo) -> Bool = { other in
            guard !excluded.contains(other.ref),
                  other.frame.x <= cx, cx <= other.frame.x + other.frame.width,
                  other.frame.y <= cy, cy <= other.frame.y + other.frame.height
            else { return false }
            if isBlankLeafContainer(other, in: elements) { return false }
            if overlaidScrollContent.contains(other.ref) { return false }
            if reportsContentExtent(other) { return false }
            // **描かれていないものは何も覆えない**(外部フィードバックで発覚)。相手がスクロール容器の
            // 外に出ている(= 残像)なら、矩形が重なっていても実際にはそこに無い(実例: 画面外へ出た
            // リスト行の容器が「閉じる」を誤って遮蔽扱いした)。**この判定を先に置く**のが要点 ——
            // 包含判定は 1pt 差で外れるほど際どく、閾値では守り切れない
            if ContainerGeometry.isOutsideContainer(other, in: elements, screen: screen) { return false }
            // **申告スクロール容器の子は、容器の枠の外の点を覆えない**(スクロール容器は中身を自分の枠で切る)。
            // `outsideDeclaredScroller` は交差ゼロしか見ないので、容器に数 pt だけ掛かって残った送り出し済みの行が、
            // 容器の上に載った見出しの「閉じる」を覆うと誤報した(実測・Apple マップの乗車案内: 先頭行 y=59..148 が
            // 容器 y=144.. に 4pt 掛かり、閉じる (336,88) を覆うと言った。タップは閉じるに当たった)。
            // 祖先の復元は間引きで嘘になるので `hasSiblingsInside` を同じ門にする(outsideDeclaredScroller と同じ)
            // **いちばん近い容器だけでなく、祖先のスクロール容器のどれか1つでも点を含まなければ切り取られている**:
            // 入れ子の内側の容器は中身と一緒に動くので点を含みうる(実測・Apple マップの乗車案内: カードの中の横スクロールが
            // 見出しの下へ潜り、外側の一覧 y=144.. が切り取っているのに「乗車位置」のラベルが閉じるを覆うと誤報した)
            // 祖先の復元の裏付けは、覆う要素の深さか、**その容器の直下にある鎖の要素の深さ**のどちらかで取る。前者だけだと一覧の中に
            // 同じ深さの要素が1つしか無い入れ物で取れず(乗車案内のカードの入れ物)、後者だけだと容器の直下が WebView 1つの
            // ページで取れなかった(コーパス ios-browser_startpage の画面下端の link が警告に戻った)
            let chain = [other] + TapTargetGeometry.ancestors(of: other, in: elements)
            if chain.indices.dropFirst().contains(where: { index in
                let scroller = chain[index]
                return !(scroller.frame.x <= cx && cx <= scroller.frame.x + scroller.frame.width
                         && scroller.frame.y <= cy && cy <= scroller.frame.y + scroller.frame.height)
                    && isConfirmedScroller(at: index, inChain: chain, in: elements)
            }) { return false }
            // **容器の内側でも、原点へ潰れているだけなら描かれていない**。`isOutsideContainer` は容器の
            // **外**しか見ないため、容器の**原点にクランプ**された残骸(同じ原点の同 depth 兄弟が3つ以上=
            // `hasClampedCoordinates` と同じ現象)を素通ししていた(実測・ios-news_feed: overlay 警告52件中
            // 30件がこのクランプ幽霊を誤って犯人扱いしていた)。`stackedRefs` の絞り込みは警告の表示側の話で
            // 条件を合わせない。**矩形完全一致(hasClampedCoordinates)と原点一致・大きさ違い(isOriginClamped)の
            // 両方を通す** —— 片方だけだと印は付くのに犯人としては名指しされ続ける食い違いが残る
            if ContainerGeometry.hasClampedCoordinates(other, in: elements) { return false }
            if isOriginClamped(other, in: elements) { return false }
            // **スクロール容器は、その点に自分の中身が無いなら何も隠していない**。iOS は z を出さないので
            // 塗り順は木の順序で代用するしかなく、content inset を持つ表がタブ帯を「覆っている」と誤報していた
            // (実測・ios-news_feed: 中身が無い座標での誤警告7件)。**中身の有無で見る**のが要点 ——
            // 容器そのものを弾くと真陽性を落とす(背後の本文リンクを実際に覆う容器もある)
            if other.scrollable == true,
               !hasDescendantCovering(x: cx, y: cy, of: other, in: elements, screen: screen) { return false }
            // **矩形がぴったり同じ相手は遮蔽と言わない**。同寸同位置は「上に載った物」ではなく
            // ラッパーか、同じ枠を奪い合う入れ替わり(実測・Apple マップ: 出ていない方が出ている方を
            // 覆っていることになっていた)。**本物の積み重なりは `stackedRefs` が別に見ている**
            if sameFrame(other.frame, element.frame) { return false }
            // ここから先は「自分を丸ごと包む相手」の話。包まないなら素直に遮蔽。
            // **画面の端からはみ出した対象は、画面に描かれている部分を包めば下の「画面規模の相手は容器」の門にだけ掛ける**
            // (実測・Apple マップの「時間とオプション」: 行 y=831..883 が画面 874 を越え、#Toolbar (0,62 402x812) を覆いと
            // 名指しした。タップは行に届き checked になった)。**外枠の推定(`enclosesAnInnerWrapper`)には掛けない** —— 描かれた
            // 部分は細い帯になりうるので、行の下へ潜ったタブバーの中の背景が「内側の入れ物」に数えられ、本物の覆いが外枠に化ける(レビューで指摘・実例は未観測)
            // 包むかは**自分のスクロール容器の中に描かれる部分**で見る(`drawnWithinOwnScroller`。大半が描かれているときだけ)
            let wrapsWhole = TapTargetGeometry.contains(other.frame, drawn.frame)
            guard wrapsWhole || TapTargetGeometry.contains(
                other.frame, ScrollGeometry.intersection(drawn.frame, screen) ?? drawn.frame) else { return true }
            // **奥にある相手は覆えない**(drawnAbove。z があればそれ、無ければ木の順序)。これが無いと
            // **視覚的には親だが木では兄弟**のラッパーが遮蔽物になる(実測・Apple マップの1画面目:
            // 検索バーが中のボタンを覆っていると誤報し、タップは正常だった)
            if !PaintOrder.drawnAbove(other, element) { return false }
            // **全画面の操作可能な要素が手前にあれば容器でなく幕**(RN の `Modal` の「Close modal」ボタン等。
            // 背面のボタンを撃つと幕に当たってモーダルが閉じる)。祖先は lineage で除外済みで、
            // 下の「画面規模の相手は容器」へ落とすと幕を素通しする。押せる型に限るのが要点 —— 非対話の全画面は普通の容器
            if TapTargetGeometry.interactiveTypes.contains(other.type),
               screen.width * screen.height > 0,
               other.frame.width * other.frame.height
                   >= screen.width * screen.height * TapTargetGeometry.fullScreenContainerAreaRatio {
                return true
            }
            // **塗り順が実測で採れているなら、ここから下の幾何ヒューリスティクスは使わない**。下の2つは
            // 「木の順序では手前/奥が分からない」ことへの当て推量で、真値がある場に混ぜると打ち消す
            // (実測・Google マップ: z のあるシートが地図側の容器を「内側の入れ物」と誤判定し警告が消えた)。
            // 包含していて、かつ手前に描かれているなら、それは覆っている
            if other.z != nil, element.z != nil { return true }
            // **いちばん内側の入れ物より外側なら外枠**。相手が「自分を包むもっと小さい何か」ごと包んで
            // いるなら、それは上に載った物ではなくレイアウトの外枠。面積でも depth でも切り分けられない ——
            // 違うのは「間にもう1枚あるか」だけ:
            //   app bar: 包むのは header_container だけ              → いちばん内側 = 遮蔽として残す
            //   カード:  HomeView ⊃ MapsSearchBar ⊃ userProfileButton → 外枠として外す
            // **depth からの親復元は使えない**(中間ノードはフィルタで落ちる。実測ではアバターの「親」が
            // 無関係なシートグラバーになっていた)
            if wrapsWhole, enclosesAnInnerWrapper(of: drawn, candidate: other, in: elements) { return false }
            // **画面規模の相手だけが容器**。完全包含でも面積が画面の fullScreenContainerAreaRatio 未満なら
            // 容器ではなく遮蔽 —— 面積を見ずに「包む相手はみな容器」とすると app bar の下に潜った行が
            // 丸ごと無警告になっていた(実測: 閉じるボタンを包む相手が画面そのものの Toolbar だった)
            let otherArea = other.frame.width * other.frame.height
            let screenArea = screen.width * screen.height
            return screenArea > 0 && otherArea < screenArea * TapTargetGeometry.fullScreenContainerAreaRatio
        }
        return elements.filter(isOccluder)
    }

    /// **容器の中に居るのに、後から描かれた別要素に中心を覆われている**要素の遮蔽物。
    /// `isUntappableGhost` は「容器の外」を入口条件にするため、この形を1つも捕まえない
    /// (実測・E2E-iOS ホーム: リスト内の要素が下部タブに中心を重ねられ、ref タップがタブへ
    /// 遷移して "tap done" を返していた)。
    ///
    /// **木の順序(= 描画順)で後ろにあるものだけ**を遮蔽とみなすのが要点。これを外すと、
    /// 先に並ぶ大きな背景パネルが端の要素を「覆っている」ことになる誤検知に逆戻りする。
    /// 祖先・子孫の除外、残像の除外、丸ごと包む相手の除外は `occluder` と共有する
    /// `overlayCovering` が選びうる相手の全部(木の順。対象より手前に描かれるものだけ)。最前面が `overlayCovering`
    public static func overlayCoverings(_ element: ElementInfo, in elements: [ElementInfo],
                                        screen: FTRect, paintOrderIsReal: Bool = false) -> [ElementInfo] {
        guard !isUntappableGhost(element, in: elements, screen: screen) else { return [] }
        return occluders(of: element, in: elements, screen: screen, paintOrderIsReal: paintOrderIsReal)
            .filter { PaintOrder.drawnAbove($0, element) }
    }

    public static func overlayCovering(_ element: ElementInfo, in elements: [ElementInfo],
                                screen: FTRect, paintOrderIsReal: Bool = false) -> ElementInfo? {
        guard !isUntappableGhost(element, in: elements, screen: screen) else { return nil }
        guard let hit = occluder(of: element, in: elements, screen: screen, paintOrderIsReal: paintOrderIsReal),
              PaintOrder.drawnAbove(hit, element) else { return nil }
        return hit
    }

    /// 同じセレクタに一致した候補のうち、`chosen`(木の順で先頭)が手前の別要素に覆われ、覆われていない候補が別にあれば
    /// その候補(木の順で最初のもの)。人が押すのは見えている方(RN の Swipeable は全行の「アーカイブ」を行の裏に常に置き、
    /// 開いた行のものだけが露出する。先頭 = 1行目の裏のボタンを撃って1行目を開いた)。覆われていない候補は、容器の外の残像・
    /// 中心が画面の外のものを除く。nil = 替えない(先頭が覆われていない・全部覆われている)
    public static func uncoveredAlternative(to chosen: ElementInfo, among candidates: [ElementInfo],
                                            in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        guard overlayCovering(chosen, in: elements, screen: screen) != nil else { return nil }
        return candidates.first { candidate in
            candidate.ref != chosen.ref
                && candidate.frame.centerX >= screen.x && candidate.frame.centerX <= screen.x + screen.width
                && candidate.frame.centerY >= screen.y && candidate.frame.centerY <= screen.y + screen.height
                && !ContainerGeometry.isOutsideContainer(candidate, in: elements, screen: screen)
                && overlayCovering(candidate, in: elements, screen: screen) == nil
        }
    }

    /// 同じセレクタに**実体のある一致が2件以上**あり、そのどれもが手前の別要素に中心を覆われている(覆われていない候補への
    /// 付け替え = `uncoveredAlternative` の対象が1件も無い)ときの、`chosen` を覆う要素。nil = それ以外。
    /// 人はどれも押せない(RN の Swipeable: どの行も開いていないとき「アーカイブ」は全部行の裏)ので撃たない。
    /// **実体のある一致 = 画面内に中心があり容器の外の残像でなく、`chosen` の祖先・子孫でないもの**
    /// (1件だけが覆われている形は従来どおり警告のまま撃つ = 覆いの判定の誤検知を失敗にしない)
    public static func coveringWhenEveryMatchIsCovered(chosen: ElementInfo, among candidates: [ElementInfo],
                                                       in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        guard let over = overlayCovering(chosen, in: elements, screen: screen),
              uncoveredAlternative(to: chosen, among: candidates, in: elements, screen: screen) == nil else { return nil }
        let chain = TapTargetGeometry.lineage(of: chosen, in: elements)
        let others = candidates.filter { candidate in
            candidate.ref != chosen.ref && !chain.contains(candidate.ref)
                && candidate.frame.centerX >= screen.x && candidate.frame.centerX <= screen.x + screen.width
                && candidate.frame.centerY >= screen.y && candidate.frame.centerY <= screen.y + screen.height
                && !ContainerGeometry.isOutsideContainer(candidate, in: elements, screen: screen)
        }
        return others.isEmpty ? nil : over
    }

    /// **撃つと別の要素に当たる**ことが具体的に言えるときだけ ghost 扱いする。
    ///
    /// `isOutsideContainer` だけでは dock のアイコンを誤って弾く —— 容器の推測から外れる位置に
    /// 出るが、その座標には**それ自身しか無い**ので普通にタップできる。`isOutsideContainer` は
    /// DSL では「掴み直して送り直す」= やり直しの合図に使われ、外れても次の周回で回復するが、
    /// MCP はそれを**警告**として使う(`ghostWarning`。拒否ではない —— 誤検知が5形続いたため)。
    /// 以下の除外規則は「何に当たるかもしれないか」を言うために残している。
    ///
    /// そこで危険の定義そのものを条件にする —— **中心に別の要素が重なっている**こと。
    /// 実測: E2E の残像行の中心には下部タブが重なる(拒否)。springboard のアイコンの中心には
    /// 何も重ならない(通す)。
    public static func isUntappableGhost(_ element: ElementInfo, in elements: [ElementInfo],
                                  screen: FTRect) -> Bool {
        guard ContainerGeometry.isOutsideContainer(element, in: elements, screen: screen) else { return false }
        return occluder(of: element, in: elements, screen: screen) != nil
    }

    /// **同じ矩形に積まれた要素**の ref。これだけの数が同じ場所に描かれることは有り得ないので、
    /// 少なくとも一部は「本来の位置を出せずクランプされた残骸」。
    ///
    /// isUntappableGhost では捕まらない —— クランプ先は**容器の内側**なので `isOutsideContainer`
    /// が false になる(実測・E2E-iOS スクロール画面: 29個の staticText が全部同じ矩形に畳まれ
    /// 無印のまま出ていた。その ref を叩くと別行が selected になり成功が返る)。
    ///
    /// **入れ子の一本鎖は数えない**: 容器とその唯一の子が同じ矩形になるのは普通で
    /// (Android のダイアログは `action_bar_root`→`content`→`parentPanel`→`customPanel`→`custom`
    /// が全部同じ矩形)、これを弾くと正常な木が丸ごと警告になる
    public static func stackedRefs(_ elements: [ElementInfo]) -> Set<Int> {
        var byFrame: [String: [ElementInfo]] = [:]
        for element in elements {
            byFrame[frameKey(element.frame), default: []].append(element)
        }
        var flagged: Set<Int> = []
        for (_, group) in byFrame where group.count >= stackedFrameMinimum {
            let chain = TapTargetGeometry.lineage(of: group[0], in: elements)
            if group.allSatisfy({ chain.contains($0.ref) }) { continue }
            // **無地のラッパーは数えない**: 同一矩形の入れ子ラッパー連鎖(Android ではありふれた形。
            // 実測4件はいずれも普通のボトムシート)を件数だけで積み重なりと誤認していた。
            // label/value のどちらかを持つものだけを数え、それが下限に届くときだけ印を付ける
            // (印を付ける対象は群の全要素のまま)
            let withContent = group.filter { !($0.label ?? "").isEmpty || !($0.value ?? "").isEmpty }
            guard withContent.count >= stackedFrameMinimum else { continue }
            flagged.formUnion(group.map(\.ref))
        }
        flagged.formUnion(originClampedRefs(elements))
        return flagged.union(textsOnTheSameClamp(flagged, in: elements))
    }

    /// 残骸と言えた物と**原点が完全に一致し、同じ送れる容器の中に居る文字**。大きさ・深さの違う少数は上の2つの数の条件に届かず、
    /// 「画面に居る」と読まれて、その点に描かれた別の部品を押して ✅ になった(iOS の長いフォーム)。
    /// **文字(staticText / textView)に限る**: 容器の左上に本当に描かれている先頭の行(押せる要素)が同じ原点に居る
    private static func textsOnTheSameClamp(_ flagged: Set<Int>, in elements: [ElementInfo]) -> Set<Int> {
        guard !flagged.isEmpty else { return [] }
        func scroller(_ index: Int) -> Int? {
            ContainerGeometry.nearestScrollableAncestor(of: elements[index], at: index, in: elements)?.ref
        }
        let anchors = elements.indices.filter { flagged.contains(elements[$0].ref) }
            .map { (frame: elements[$0].frame, container: scroller($0)) }
        var added: Set<Int> = []
        for (index, element) in elements.enumerated()
        where !flagged.contains(element.ref) && (element.type == "staticText" || element.type == "textView") {
            let sameOrigin = anchors.filter { abs($0.frame.x - element.frame.x) <= 0.5 && abs($0.frame.y - element.frame.y) <= 0.5 }
            guard !sameOrigin.isEmpty, let container = scroller(index), sameOrigin.contains(where: { $0.container == container }) else { continue }
            added.insert(element.ref)
        }
        return added
    }

    /// **原点だけが同じで大きさが違うクランプ**の ref。上の `stackedRefs` は矩形の*完全一致*しか
    /// 見ないので、行の高さがまちまちなリスト(実アプリのフィードはたいていそう)では
    /// 群が3件に届かず**無印のまま出る**。
    ///
    /// 実測(iOS 実機の SmartNews。フィクスチャ `ios-news_feed`): 画面外の行 65 件が
    /// 全部 `(0,103)` へ潰れているのに、完全一致で印が付くのは 42 件だけだった。残りを撃つと
    /// 実際に上部カルーセルの販促カードへ飛ぶ(実機で確認)。
    ///
    /// **条件は「機構そのもの」**(`hasClampedCoordinates` と同じ考え方): 同じ原点に**同 depth の
    /// 兄弟が3つ以上**居て、かつ**その原点を貸している自分より大きい祖先候補**が居ること。
    /// 原点の一致だけなら容器と子で普通に起きるので、3件の同 depth 兄弟という条件が効く。
    ///
    /// **コーパス全数で誤検知0**(測ってから入れた): 他の39枚は1件も増えず、
    /// witness の `ios-news_feed` だけが +18(全部 (0,103) のクランプ広告コピー)。
    ///
    /// **これは警告であって拒否ではない**(新しい検知は警告から)。DSL の候補除外
    /// (`ContainerGeometry.hasClampedCoordinates`)は**広げていない** —— あちらは解決そのものを
    /// 拒む強い経路なので、同じ根拠で格上げする前に別途 witness が要る
    static func originClampedRefs(_ elements: [ElementInfo]) -> Set<Int> {
        Set(elements.filter { isOriginClamped($0, in: elements) }.map(\.ref))
    }

    /// 1要素ぶんの判定(`originClampedRefs` と**同じ規則**。遮蔽候補の除外はこちらを使う ——
    /// 集合を作り直すと `occluder` の呼び出しごとに全数を走査することになる)
    public static func isOriginClamped(_ element: ElementInfo,
                                       in elements: [ElementInfo]) -> Bool {
        guard lendsItsOrigin(to: element, in: elements) else { return false }
        // **無地のラッパーは数えない**(and-camera_canvas を足して判明。矩形一致の側には最初からあった
        // 条件を、原点側に付け忘れていた —— Google カメラのプレビューは重ね合わせ層14枚が全部同じ矩形に
        // 並ぶ普通の形で、ラベルを持つのは1つだけだった)。数えるのは**中身を持つ兄弟だけ**
        // (無地の兄弟を別に数えても、常に `withContent <= siblings` なので条件が二重になるだけ
        // = 変異で殺せない分岐が残る)
        var withContent = 0
        for other in elements
        where other.depth == element.depth
            && abs(other.frame.x - element.frame.x) <= 0.5
            && abs(other.frame.y - element.frame.y) <= 0.5
            && (!(other.label ?? "").isEmpty || !(other.value ?? "").isEmpty) {
            withContent += 1
            if withContent >= stackedFrameMinimum { return true }
        }
        return false
    }

    /// 容器の**子孫**がその点を覆っているか(= その位置に実際に中身が描かれているか)。
    /// スナップショットは preorder + depth なので、容器の直後から depth が戻るまでが子孫。
    /// **ラベルも値も無い画面規模の子孫は中身に数えない**(`fullScreenContainerAreaRatio` = 受け止め手の
    /// 判定と同じ「画面規模は面」)。実測(Google マップ Android の経路・運転モード): 全画面の
    /// `#expandingscrollview_container` の子に無名の全画面 clickable があり、交通機関タブを「覆っている」と
    /// 警告したが、タブは正しく切り替わった
    private static func hasDescendantCovering(x: Double, y: Double, of container: ElementInfo,
                                              in elements: [ElementInfo], screen: FTRect) -> Bool {
        guard let start = elements.firstIndex(where: { $0.ref == container.ref })
        else { return false }
        let screenScale = screen.width * screen.height * TapTargetGeometry.fullScreenContainerAreaRatio
        var index = elements.index(after: start)
        while index < elements.endIndex, elements[index].depth > container.depth {
            let element = elements[index]
            let frame = element.frame
            index = elements.index(after: index)
            if (element.label ?? "").isEmpty, (element.value ?? "").isEmpty, screenScale > 0,
               frame.width * frame.height >= screenScale { continue }
            if frame.x <= x, x <= frame.x + frame.width,
               frame.y <= y, y <= frame.y + frame.height { return true }
        }
        return false
    }

    /// 自分より浅く、原点が一致し、自分より大きい要素(= クランプ先の容器)が居るか
    private static func lendsItsOrigin(to element: ElementInfo,
                                       in elements: [ElementInfo]) -> Bool {
        let frame = element.frame
        return elements.contains { container in
            container.depth < element.depth
                && abs(container.frame.x - frame.x) <= 0.5
                && abs(container.frame.y - frame.y) <= 0.5
                && container.frame.width >= frame.width && container.frame.height >= frame.height
                && (container.frame.width > frame.width + 0.5
                    || container.frame.height > frame.height + 0.5)
        }
    }

    /// 積み重なりとみなす下限。**3**にしてある: 2個は「容器＋その子」で普通に起きる形で、
    /// 一本鎖の除外を抜けた 2個(兄弟が偶然同寸同位置)まで拾うと誤検知側へ倒れる
    public static let stackedFrameMinimum = 3

    /// 丸めた矩形のキー(1pt 未満の差は同じ位置とみなす)
    private static func frameKey(_ frame: FTRect) -> String {
        "\(frame.x.rounded()),\(frame.y.rounded()),"
            + "\(frame.width.rounded()),\(frame.height.rounded())"
    }

    /// **対象の中心を含む申告スクロール容器のうち、対象がその中身でないもの**(容器自身+子孫)。
    /// 容器の枠の上に載った中身でない要素(カードの見出し・閉じるボタン)は容器より手前に描かれる
    /// (奥なら中身に隠れて押せない)が、iOS は z を出さず木では容器より前に並ぶため、塗り順の代用(木の順序)が
    /// 見出しの下へ送られた行を「手前」と読む(実測・Apple マップの経路詳細: 下へ送った後の
    /// `#CardButtonTypeClose` (342,88) に `"さらに表示"` (306,101) が被ると警告し、タップは閉じるに当たった)。
    /// **z があれば塗り順が真値なのでこの除外を使わない**。
    /// **中身が容器の上端より上へ送られていて、対象が容器の上半分に居るときだけ**(= 中身がその帯の下を
    /// くぐっている証拠がある)。条件を外すと、手前に重ねた容器が背後の本文リンクを本当に覆う形
    /// (Safari のスタートページ = `testScrollContainerWithContentAtThePointStillOccludes`)を黙らせる。
    /// 下端は見ない(長い一覧は常に下端の外へ中身があり、証拠にならない)
    static func scrollContentUnderOverlay(_ element: ElementInfo, cx: Double, cy: Double,
                                          excluded: Set<Int>, in elements: [ElementInfo]) -> Set<Int> {
        guard element.z == nil else { return [] }
        var result: Set<Int> = []
        for scroller in elements where scroller.scrollable == true && !excluded.contains(scroller.ref)
            && scroller.frame.x <= cx && cx <= scroller.frame.x + scroller.frame.width
            && scroller.frame.y <= cy && cy <= scroller.frame.y + scroller.frame.height / 2 {
            let content = LocatorResolver.descendants(of: scroller, in: elements)
            guard content.contains(where: { $0.frame.y < scroller.frame.y }) else { continue }
            result.insert(scroller.ref)
            result.formUnion(content.map(\.ref))
        }
        return result
    }

    /// **何も描いていない葉コンテナ**は遮蔽候補から除外する: label・value が空で子孫を持たない
    /// 非対話的容器は実際には画面に何も描いていない(実測: 全幅の非 clickable な葉コンテナが
    /// 「スキップ」ボタンとサジェスト候補の両方を誤って遮蔽扱いしたが、タップは正常に成功していた)。
    /// **`image` や対話型(`clickable` 等)は対象外**(ラベルの無い装飾アイコンでも実際に描かれている)
    private static func isBlankLeafContainer(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard element.type == "other",
              (element.label ?? "").isEmpty, (element.value ?? "").isEmpty
        else { return false }
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return true }
        let next = elements.index(after: index)
        return next >= elements.endIndex || elements[next].depth <= element.depth
    }

    /// **描かれる範囲ではなく「中身の全長」を frame に申告する型**。遮蔽候補から外す。
    ///
    /// `pickerWheel`(XCUITest)は回転ドラムの content 全長を出すので、**自分の入れ物を上下に
    /// はみ出す**(実測・Apple マップの経路オプション画面: pickerWheel が上に並ぶセグメンテッド
    /// コントロールを覆っていると誤判定していたが、タップは正常に通っていた。純粋な誤検知)。
    ///
    /// **入れ物ごと外すのではない**のが要点 —— `datePicker` やシート自体は候補に残るので、
    /// 「ピッカーが下の入力欄を覆っている」本物の形は取りこぼさない。
    ///
    /// 「親をはみ出したら中身の全長」という一般則にはしていない: この木は中間ノードが
    /// フィルタで落ちており、depth からの親復元が当てにならない(`enclosesAnInnerWrapper` の
    /// doc と同じ理由)。当てにならない親で clip すると、本物の遮蔽を黙って消す側へ倒れる
    private static func reportsContentExtent(_ element: ElementInfo) -> Bool {
        element.type == "pickerWheel"
    }

    /// `candidate` と `element` の**間に**もう1枚、element を包む小さい入れ物があるか。
    /// あるなら candidate はいちばん内側ではない = 外枠。
    ///
    /// **見落としの側に倒れる形**は自覚している: モーダルが「行の中のボタン」を覆う場合、
    /// 行が内側の入れ物になってモーダルが外枠と判定される。それでもこちらを採るのは、
    /// ①よくある遮蔽(スクロールで潜る・浮遊ボタン)は**部分的な重なり**なのでこの分岐に来ない
    /// ②実アプリで出た誤検知は全部この形だった(Apple マップの1画面目で3件)
    /// ③これは警告であって拒否ではない、の3点による
    public static func enclosesAnInnerWrapper(of element: ElementInfo, candidate: ElementInfo,
                                       in elements: [ElementInfo]) -> Bool {
        // **祖先は数える**(むしろ本命): `#MapsSearchTextField` を包む `#MapsSearchBar` は
        // その祖先で、それごと包む `#HomeView` が外枠だと分かる。
        // 除くのは自分と子孫だけ —— 同一矩形の子を「内側の入れ物」と数えると何でも外枠になる
        let descendants = Set(LocatorResolver.descendants(of: element, in: elements).map(\.ref))
        let candidateArea = candidate.frame.width * candidate.frame.height
        return elements.contains { inner in
            guard inner.ref != candidate.ref, inner.ref != element.ref,
                  !descendants.contains(inner.ref),
                  TapTargetGeometry.contains(inner.frame, element.frame),
                  TapTargetGeometry.contains(candidate.frame, inner.frame) else { return false }
            return inner.frame.width * inner.frame.height < candidateArea
        }
    }

    /// `chain`(先頭 = 対象、以降は近い順の祖先)の `index` 番目が、**本当に鎖の下の要素を収める申告スクロール容器か**。
    /// 祖先は depth から復元した推測で間引きに嘘をつかれるので、①容器の中にその深さの兄弟が2つ以上いること(対象の深さか直下の鎖の要素の深さ)
    /// ②横一列の容器から上下にだけ外れた偽の親でないこと、で裏を取る(遮蔽物の鎖の判定と対象の枠の切り取りが共有する)
    static func isConfirmedScroller(at index: Int, inChain chain: [ElementInfo], in elements: [ElementInfo]) -> Bool {
        let scroller = chain[index]
        return scroller.scrollable == true
            && (TapTargetGeometry.hasSiblingsInside(at: chain[0].depth, inside: scroller, in: elements)
                || TapTargetGeometry.hasSiblingsInside(at: chain[index - 1].depth, inside: scroller, in: elements))
            && !TapTargetGeometry.isOffTheRowAxis(chain[index - 1], of: scroller, in: elements)
    }

    /// 包むか・内側の入れ物かを見るときの描かれる部分の下限(要素の面積に対する割合)。**過半が描かれているときだけ**容器で切った枠を使う ——
    /// 細い帯まで切ると、行の下へ潜ったバーの中の背景が「内側の入れ物」に数えられ、本物の覆いが外枠に化ける(9177abc78 のレビュー)
    static let drawnShareForClipping = 0.5

    /// 対象を**いちばん近い申告スクロール容器の枠で切った**要素(容器は自分の枠の外に中身を描かない = 幾何で決まる事実)。
    /// 過半(`drawnShareForClipping` 超)が描かれていないとき・容器が無いときは元の要素。
    /// 実測・Apple マップの地図モード: ボタン (278,708 118x106) が容器 #MapStylePicker (8,709 386x153) から右へ 2pt・上へ 1pt はみ出すだけで、
    /// 台を丸ごと囲む #Toolbar (8,641 386x224) を覆いと名指しした(タップは届いて checked になった)
    static func drawnWithinOwnScroller(_ element: ElementInfo, in elements: [ElementInfo], paintOrderIsReal: Bool) -> ElementInfo {
        let chain = [element] + TapTargetGeometry.ancestors(of: element, in: elements, paintOrderIsReal: paintOrderIsReal)
        guard let scroller = chain.indices.dropFirst().first(where: { isConfirmedScroller(at: $0, inChain: chain, in: elements) })
                .map({ chain[$0] }),
              let visible = ScrollGeometry.intersection(element.frame, scroller.frame) else { return element }
        let area = element.frame.width * element.frame.height
        guard area > 0, visible.width * visible.height > area * drawnShareForClipping else { return element }
        var clipped = element
        clipped.frame = visible; clipped.visibleFrame = nil  // 申告の可視域は元の枠に対するもの
        return clipped
    }

    private static func sameFrame(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) < 0.5 && abs(a.y - b.y) < 0.5
            && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }
}
