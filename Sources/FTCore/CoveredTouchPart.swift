// 操作可能な帯(タブ列・上下のバー)に中心を覆われた対象の「覆われていない見えている部分」の判定。
// 指で触る操作(tap・長押し・doubleTap・holdStart・ドラッグの始点)の DSL 全経路が共有する。
// MCP の ref 経路(ft_tap・ft_long_press・ft_double_tap・ft_drag の fromRef = `MCPServer.coveredRefTouch`)も同じ判定を呼ぶ(文言だけ呼び手ごと)。
// ft_batch の行は StepExecutor を通るので DSL と同じ。ライブ操作は座標だけで ref を撃たない。
extension TapTargetGeometry {
    /// 押せる覆いか: 型が押せる型か、ブリッジが押せると申告した(Android の `clickable`。setOnClickListener を付けた TextView の行は
    /// `staticText` に写るので型だけでは言えない = 36周目 amax F1: シートの裏の行への tap が手前のキューの行を押して ✅)
    public static func isOperableCover(_ element: ElementInfo) -> Bool {
        BridgeSnapshotThinning.operableTypes.contains(element.type) || element.clickable == true
    }

    /// 手前と答えられた覆い(DR-262)が、タッチを自分で受けると言えるか: 押せる覆いか、木の祖先に押せる要素(対象の系譜の外)があるか。
    /// 塗り順の答えは描く順だけで当たり判定の材料ではない —— 押せる祖先の無い文字は IgnorePointer で素通しでありうるので覆いに数えない
    /// (実測: 畳んだシートの題名 #txt_mini_title は押せるシートの clickable の子 = 上を押して奥の行が選ばれなかった)。
    /// 祖先は枠の包含で決めない: 対象が丸ごとシートの下に潜ると、シートの枠が対象も包んで対象の祖先に見える(横向きの同じ画面)
    public static func receivesTouchesItself(_ cover: ElementInfo, in elements: [ElementInfo], target: ElementInfo) -> Bool {
        if isOperableCover(cover) { return true }
        let targetLineage = lineage(of: target, in: elements)
        // depth の祖先は出さなかった入れ物も数えるので、直前に並ぶ浅い押せる葉が祖先に化けうる。木に出した祖先の数(`scopeDescendants`)でも
        // 覆いを子孫に持つものだけ残す(素の文字を押せる行の子と取り違えて断らない)
        return ancestors(of: cover, in: elements).contains { candidate in
            !targetLineage.contains(candidate.ref) && isOperableCover(candidate)
                && LocatorResolver.scopeDescendants(of: candidate, in: elements).contains { $0.ref == cover.ref }
        }
    }

    /// 対象の中心を含み、塗り順の答え(DR-235)で対象より手前と言えたスクロール容器(対象の系譜の外)。無ければ nil。
    /// 押せない覆い(シートの一覧の入れ物)の行の無い帯でも、タッチはその中のスクロール容器が受けて奥へ通らない
    /// (実測: 縦向きの E2EY-Flutter の Android で、半分のシートの題名の下の帯に中心を残した裏の行を押すと結果が変わらなかった)。
    /// 手前は答えだけで決める(答えの無い要素・同順位は数えない = 木の順・深さで補わない)
    public static func frontScrollContainerAtCentre(_ target: ElementInfo, in elements: [ElementInfo],
                                                    paintRanks: PaintRankAnswer) -> ElementInfo? {
        scrollContainersOverCentre(target, in: elements).first { paintRanks.inFront($0, of: target) == true }
    }

    /// 対象の中心を含むスクロール容器のうち、対象の系譜(自分の容器・中身)の外のもの。手前かは言わない(候補だけ)
    public static func scrollContainersOverCentre(_ target: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        let targetLineage = lineage(of: target, in: elements)
        return elements.filter {
            $0.scrollable == true && !targetLineage.contains($0.ref)
                && $0.frame.containsClosed(x: target.frame.centerX, y: target.frame.centerY)
        }
    }

    /// 対象の中心を含む、押せる別の要素(祖先・子孫と同じ枠は除く)。塗り順の無い木では木の順が手前を表さない = どれが手前かはアプリに聞く
    public static func pressablesOverCentre(_ target: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        let targetLineage = lineage(of: target, in: elements)
        return elements.filter {
            AmbiguousMatch.isPressable($0) && !targetLineage.contains($0.ref) && $0.frame != target.frame
                && $0.frame.containsClosed(x: target.frame.centerX, y: target.frame.centerY)
        }
    }

    /// 上の候補のうち、塗り順の答えで対象より手前と言えた、タッチを受ける最も手前の要素。同じ段落の片は数えない
    /// (折り返した片の外接矩形は他の片の中心を含むが、当たりは字の位置で決まる)
    public static func pressableAppDrawnOverCentre(_ target: ElementInfo, in elements: [ElementInfo],
                                                   paintRanks: PaintRankAnswer) -> ElementInfo? {
        pressablesOverCentre(target, in: elements)
            .filter { paintRanks.inFront($0, of: target) == true && !paintRanks.sameTextRun($0, target)
                && receivesTouchesItself($0, in: elements, target: target) }
            .max { (paintRanks.ranks[$0.ref] ?? 0) < (paintRanks.ranks[$1.ref] ?? 0) }
    }

    /// `pressableAppDrawnOverCentre` の覆いで撃つ前に断ってよいか(木の順では覆いに見えない組 = 誤れば正しい操作を断る)。
    /// 対象が押せる部品で、覆いが押せて(無効でなく)対象に重ねて1つの部品にしたもの(ほぼ同じ枠)でないときだけ。
    /// false は注記に止める(画像・文字の上の透明な押せる層・入力欄の上の透明な受け手は、層こそが受け手)
    public static func frontPressableRefuses(_ cover: ElementInfo, over target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard AmbiguousMatch.isPressable(target) || SnapshotRenderer.textInputTypes.contains(target.type) else { return false }
        return cover.enabled && !ContainerGeometry.sameFrame(cover.frame, target.frame)
            && !isBareLayer(cover, wrapping: target, in: elements)
    }

    /// 対象を丸ごと含み、自分にも中身にも名前(label・id)が無い層 = 余白つきの部品に重ねた透明な受け手と、別の部品とを木で区別できない
    private static func isBareLayer(_ cover: ElementInfo, wrapping target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        let named = { (e: ElementInfo) in !(e.label ?? "").isEmpty || !(e.identifier ?? "").isEmpty }
        let c = cover.frame, t = target.frame
        guard c.x <= t.x, c.y <= t.y, c.x + c.width >= t.x + t.width, c.y + c.height >= t.y + t.height else { return false }
        return !named(cover) && !LocatorResolver.descendants(of: cover, in: elements).contains(where: named)
    }

    /// `element` と枠がぴったり同じで識別子を持つ最も近い祖先(id の無いスクロール容器を包む一覧の入れ物)。無ければ nil。
    /// 名指しのための差し替え(枠が同じなので送りの量・指の範囲は変わらない。手前かの判定には使わない)
    public static func sameFrameIdentifiedWrapper(of element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        ancestors(of: element, in: elements).first {
            $0.frame == element.frame && !($0.identifier ?? "").isEmpty
        }
    }

    public enum CoveredTouch {
        /// 見えている部分(対象の枠から覆いの枠を引いた残りのうち、床以上で最大のもの)。この中心を押す
        case visiblePart(FTRect, over: ElementInfo)
        /// 残りが床に届かない。`visible` = 残りの最も厚い部分の短辺・`floor` = 換算後の床(木の単位)。撃たない
        case tooThin(visible: Double, floor: Double, over: ElementInfo)
    }

    /// 対象の中心を `overlayCoveringForUncover` が名指す覆いが覆っているときの判断(覆っていなければ nil)。
    /// 残りは対象の枠を画面と容器(あれば)で切り、手前の押せる覆いを全部引いた片のうち、幅・高さとも床以上で最大のもの。
    /// 床は `minimumVisibleTapExtent` × scale(新しい定数は置かない)。scale・inferring に既定値を置かない = 渡し忘れをコンパイルで止める
    /// `zIsPaintOrder`: 木の z が本物の塗り順か(iOS の in-app = UIKit・RN のときだけ送る = true。Android は z を必ず送るが、
    /// Flutter・Compose のように1枚の描画面で描くアプリでは木の順と同じで塗り順ではない = false)。既定値を置かない
    /// `legacyWrapperExclusion`: true = 対象を包む相手を常に入れ物として引かない旧条件(コーパスの新旧比較テスト専用。production は渡さない)
    public static func coveredTouch(for element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                    inferring: Bool, scale: Double, zIsPaintOrder: Bool,
                                    legacyWrapperExclusion: Bool = false) -> CoveredTouch? {
        var nearest = overlayCoveringForUncover(element, in: elements, screen: screen, paintOrderIsReal: zIsPaintOrder)
        // 最前面の決め方(`OcclusionGeometry.occluder`)は枠がぴったり同じ相手を覆いと言わない(ラッパー・入れ替わりの誤報を避ける規則で、
        // 警告と MCP に広く効くので変えない)。塗り順が本物の木では、同じ枠で手前に描かれた押せる別の要素は撃てば当たる覆い
        // (OI-195 ①: 全開になったシートのキューの行が裏の本文の行と同じ枠に並び、最前面が容器 #list_queue = 押せないとされて中心を撃ち、
        // キューの行を押して ✅・12/12)。入力欄は外す(同じ枠の手前の受け手がタッチを欄へ渡す作り = Compose の包んだ欄)
        if zIsPaintOrder, nearest.map({ !isOperableCover($0) }) ?? true,
           !SnapshotRenderer.textInputTypes.contains(element.type),
           let same = sameFrameOperableCover(of: element, in: elements, screen: screen) {
            nearest = same
        }
        guard var over = nearest else { return nil }
        // 次の3形は nil = 呼び手の従来の扱い(警告して中心を撃つ)。断ると押せる対象を押さなくなる(回帰で実際に赤):
        // ⓪覆い(中心の最前面)が押せる型でない: 防ぐ害は「別の押せる部品(タブ)に当たる」こと。背景・装飾・行の文字なら中心を
        //   撃っても別の部品は押さず、塗り順の推測違い(見出しの容器が中の文字を覆うと読む)で断ると誤った赤になる。
        //   例外は `liftedToOperableParent` だけ: 木に出した祖先の数(keptDepth)で一意に引いた本当の親が押せる要素のとき(タブの中の
        //   文字が最前面の形)はその親を覆いとして続ける。**depth の復元(`ancestors`)で持ち上げない** —— 行の中の文字が行(cell)へ上がって
        //   浮いたボタンを断る・対象を包む祖先が対象を丸ごと引く・平たい木で無関係のボタンを祖先と読む
        if !isOperableCover(over) {
            guard let parent = liftedToOperableParent(over, target: element, in: elements) else { return nil }
            over = parent
        }
        let targetLineage = TapTargetGeometry.lineage(of: element, in: elements)
        // ①対象が押せる型でなく、覆いが入力欄: 手前の入力欄こそが受け手(OTP の箱の上に重ねた透明な入力欄)。型だけで外すと、
        //   クリックを付けた Android の TextView の行(木では staticText)を外して下のバーのボタンを押した
        if !BridgeSnapshotThinning.operableTypes.contains(element.type),
           SnapshotRenderer.textInputTypes.contains(over.type) { return nil }
        // ②覆いが、対象の祖先でないスクロール容器の中身: 塗り順は木の順の推測でしかなく、一覧の上に浮いたボタン(FAB・
        //   「一番下へ」)を行が覆っていると読み違える(Flutter の Android は描画順を申告しない = z が木の順)。
        //   **z が本物の塗り順で両方にあればこの例外を使わない**(RN の iOS の in-app: 半分のシートのキューの行が裏の本文の行を
        //   覆うのに中心を撃ち、キューの行を押して ok だった)。Android の z は本物とは限らない(Flutter の FAB を行が覆うと読んで断った)
        let targetAncestors = Set(ancestors(of: element, in: elements).map(\.ref))
        if !(zIsPaintOrder && over.z != nil && element.z != nil),
           ancestors(of: over, in: elements).contains(where: { $0.scrollable == true && !targetAncestors.contains($0.ref) }) {
            return nil
        }
        let floor = minimumVisibleTapExtent * scale
        var area = ScrollGeometry.intersection(element.frame, screen)
        if let a = area, let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring) {
            area = ScrollGeometry.intersection(a, container)
        }
        guard let t = area else { return .tooThin(visible: 0, floor: floor, over: over) }
        // 中心を覆う1つだけでなく、手前に描かれて対象に掛かる要素を全部引く。1つだけ引くと、残りの片が隣のタブの下に
        // 落ちて隣のタブを押した(実測・Flutter の横向き: 欄の左の片が #tab_home の下 = ホームへ遷移)。
        // 対象を丸ごと包む相手はラッパーなので引かない(引くと何でも「薄い」になる)。スクロール容器・容器の外の残像も覆わない。
        // 引くのは押せる型だけ(⓪と同じ理由 = 押せない覆いの上を押しても別の部品には当たらない)
        // 塗り順が本物の木で両方に z があれば、対象を包む相手でも手前に描かれ、対象の祖先でない(z の逆転した「祖先」は祖先と数えない)なら
        // 入れ物ではなく覆い(全面の暗幕)。引かないと残りの片の中心が暗幕の上に落ちる。z が無い・塗り順でない木は従来どおり包む相手を引かない
        let realLineage = zIsPaintOrder && !legacyWrapperExclusion ? TapTargetGeometry.lineage(of: element, in: elements, paintOrderIsReal: true) : targetLineage
        let covers = [over] + elements.filter { other in
            other.ref != over.ref && other.ref != element.ref && !realLineage.contains(other.ref)
                && isOperableCover(other)
                && other.scrollable != true
                && PaintOrder.drawnAbove(other, element)
                && (!TapTargetGeometry.contains(other.frame, element.frame)
                    || (zIsPaintOrder && !legacyWrapperExclusion && other.z != nil && element.z != nil))
                && ScrollGeometry.intersection(other.frame, t) != nil
                && !ContainerGeometry.isOutsideContainer(other, in: elements, screen: screen)
        }
        var pieces = [t]
        for cover in covers {
            pieces = pieces.flatMap { subtract(cover.frame, from: $0) }
        }
        let best = pieces.map { (rect: $0, thickness: min($0.width, $0.height)) }
        if let pick = best.filter({ $0.thickness >= floor })
            .max(by: { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }) {
            return .visiblePart(pick.rect, over: over)
        }
        return .tooThin(visible: best.map(\.thickness).max() ?? 0, floor: floor, over: over)
    }

    /// 押せない最前面の覆い(タブの中の文字)の、押せる本当の親。次を全部満たすときだけ返す(返さなければ呼び手の従来の扱い):
    /// keptDepth で親が引ける(`LocatorResolver.keptAncestors` が非 nil = 全要素に keptDepth があり整合が崩れていない)・
    /// 親が押せる型(`isOperableCover`)でスクロール容器でない・親の枠が覆いの中心を含む(はみ出した子は持ち上げない保守側の条件。押す点が親の外に出ないことの裏付け)・
    /// 親が対象の系列(自分・祖先・子孫。祖先は keptDepth でも depth でも)でない・親の枠が対象の中心を覆う
    static func liftedToOperableParent(_ cover: ElementInfo, target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard let parent = LocatorResolver.keptAncestors(of: cover, in: elements)?.first,
              isOperableCover(parent), parent.scrollable != true,
              parent.frame.contains(cover.frame),   // 中心点判定
              !lineage(of: target, in: elements).contains(parent.ref),
              !(LocatorResolver.keptAncestors(of: target, in: elements) ?? []).contains(where: { $0.ref == parent.ref }),
              parent.frame.contains(target.frame)   // 中心点判定
        else { return nil }
        return parent
    }

    /// 対象と同じ枠で手前に描かれた押せる別の要素(祖先・子孫・スクロール容器・容器の外の残像は除く。複数なら最前面)。
    /// 呼ぶのは塗り順が本物の木だけ(`coveredTouch` の `zIsPaintOrder`)
    static func sameFrameOperableCover(of element: ElementInfo, in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        guard element.z != nil else { return nil }
        let lineage = TapTargetGeometry.lineage(of: element, in: elements)
        return elements.filter { other in
            other.ref != element.ref && !lineage.contains(other.ref) && other.z != nil
                && ContainerGeometry.sameFrame(other.frame, element.frame)
                && isOperableCover(other) && other.scrollable != true
                && PaintOrder.drawnAbove(other, element)
                && !ContainerGeometry.isOutsideContainer(other, in: elements, screen: screen)
        }.max { PaintOrder.drawnAbove($1, $0) }
    }

    /// 撃つ前の確かめ(`coverDrawnOver` = OCR)が対象の枠に `cover` の文字を読んだときの、覆いの外に残る見えている部分。
    /// 対象の枠を画面と容器(あれば)で切り、`cover` の枠と、対象の系譜(自分・祖先・子孫 = `lineage`)の外で対象に掛かる**全ての**要素
    /// (文字の有無・型・scrollable を問わない)の枠を引いた片のうち、幅・高さとも床以上で最大のもの。無ければ nil(= 呼び手は従来どおり断る)。
    /// 手前の判定はしない: 系譜の外の物はどれも手前でありうるとして避ける(OCR は覆いの文字しか言えない = ラベルの無いダイアログの台・
    /// 対象を収める暗幕・シートの台を残すと、残りの片を押してそちらに当たる)。床は `minimumVisibleTapExtent` × scale
    public static func drawnCoverClearPart(of element: ElementInfo, cover: ElementInfo, in elements: [ElementInfo],
                                           screen: FTRect, inferring: Bool, scale: Double) -> FTRect? {
        let floor = minimumVisibleTapExtent * scale
        var area = ScrollGeometry.intersection(element.frame, screen)
        if let a = area, let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring) {
            area = ScrollGeometry.intersection(a, container)
        }
        guard let t = area else { return nil }
        // 祖先は木に出した祖先の数(keptDepth)で引く。素の depth は出さなかった入れ物も数え、直前の別の枝(貼り付く見出し)を祖先に読んで
        // 引き算から漏らす。keptDepth の無い木(ホストで組んだ木・コーパス)だけ depth の復元
        let ancestors = LocatorResolver.keptAncestors(of: element, in: elements) ?? TapTargetGeometry.ancestors(of: element, in: elements)
        let lineage = Set([element.ref] + ancestors.map(\.ref) + LocatorResolver.scopeDescendants(of: element, in: elements).map(\.ref))
        let others = elements.filter { other in
            other.ref != cover.ref && !lineage.contains(other.ref)
                && other.frame.width > 0 && other.frame.height > 0
                && ScrollGeometry.intersection(other.frame, t) != nil
        }
        var pieces = [t]
        for hole in [cover] + others {
            pieces = pieces.flatMap { subtract(hole.frame, from: $0) }
        }
        return pieces.filter { min($0.width, $0.height) >= floor }
            .max { $0.width * $0.height < $1.width * $1.height }
    }

    /// `rect` から `hole` を引いた残り(上・下・左・右の最大4片。重ならなければ `rect` そのもの)
    static func subtract(_ hole: FTRect, from rect: FTRect) -> [FTRect] {
        guard let o = ScrollGeometry.intersection(rect, hole), o.width > 0, o.height > 0 else { return [rect] }
        let rr = rect.x + rect.width, rb = rect.y + rect.height
        let or = o.x + o.width, ob = o.y + o.height
        return [
            FTRect(x: rect.x, y: rect.y, width: rect.width, height: o.y - rect.y),
            FTRect(x: rect.x, y: ob, width: rect.width, height: rb - ob),
            FTRect(x: rect.x, y: o.y, width: o.x - rect.x, height: o.height),
            FTRect(x: or, y: o.y, width: rr - or, height: o.height),
        ].filter { $0.width > 0 && $0.height > 0 }
    }
}
