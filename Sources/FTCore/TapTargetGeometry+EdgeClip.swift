// 容器の縁での見切れの向き・形(探索の寄せと撃つ前の判定が共有する)

extension TapTargetGeometry {
    /// 探索軸の片方の縁だけで見切れているときの戻す向き(指の向き)。両縁・見切れなしは nil
    public static func clippedEdgeRecoveryDirection(for frame: FTRect, container: FTRect, vertical: Bool) -> FTSwipeDirection? {
        let t = clipTolerance
        let start = vertical ? frame.y < container.y - t : frame.x < container.x - t
        let end = vertical ? frame.y + frame.height > container.y + container.height + t
                           : frame.x + frame.width > container.x + container.width + t
        if start == end { return nil }
        if vertical { return start ? .down : .up }
        return start ? .right : .left
    }

    /// 探索軸では容器に収まり、**探索軸と直交する向きだけ**で見切れていて、その向きの中心は容器の中か(縦の一覧の中の横の棚の右端で
    /// はみ出したカード)。探索軸の送りではこの見切れは直らない(寄せの向きが決まらず探索の向きへ落ち、行き過ぎと戻りを往復した =
    /// E2EY-RN の入れ子スクロール `#card_4_02`)。中心が直交する向きの外なら false(撃つと容器の外 = 従来どおり見切れとして扱う)。
    /// **`visibleFloor` を渡すと、中心が外でも直交する向きの見えている幅が床以上なら true**(中心が外の対象は `visibleTapRect` が見えている部分を撃つ =
    /// 素の tap と同じ判定。探索軸の送りで寄せても直交する向きの見切れは直らず、窓に収まった対象を追い出して赤になった)。
    /// 床は呼び手が木の単位へ換算して渡す(`minimumVisibleTapExtent × pointScale`)。nil = 中心が外なら false
    public static func isClippedOnlyAcrossSearchAxis(_ frame: FTRect, container: FTRect, vertical: Bool, visibleFloor: Double? = nil) -> Bool {
        let t = clipTolerance
        // 直交する向きで容器より大きい要素は見切れと数えない(`isClippedByViewport` と同じ)
        guard frame.width > 0, frame.height > 0,
              vertical ? frame.width <= container.width : frame.height <= container.height else { return false }
        let alongInside = vertical
            ? frame.y >= container.y - t && frame.y + frame.height <= container.y + container.height + t
            : frame.x >= container.x - t && frame.x + frame.width <= container.x + container.width + t
        guard alongInside else { return false }
        let centre = vertical ? frame.centerX : frame.centerY
        let lo = vertical ? container.x : container.y
        let hi = lo + (vertical ? container.width : container.height)
        if centre < lo || centre > hi {
            guard let visibleFloor, let visible = ScrollGeometry.intersection(frame, container),
                  (vertical ? visible.width : visible.height) >= visibleFloor else { return false }
        }
        return vertical
            ? frame.x < container.x - t || frame.x + frame.width > container.x + container.width + t
            : frame.y < container.y - t || frame.y + frame.height > container.y + container.height + t
    }

    /// 探索軸で中心が容器の中にあり、片方の縁だけで見切れているか(`clippedEdgeRecoveryDirection` が向きを返す形)
    public static func isClippedAtOneEdgeWithCentreInside(_ frame: FTRect, container: FTRect, vertical: Bool) -> Bool {
        let centre = vertical ? frame.centerY : frame.centerX
        let lo = vertical ? container.y : container.x
        let hi = lo + (vertical ? container.height : container.width)
        guard centre >= lo, centre <= hi else { return false }
        return clippedEdgeRecoveryDirection(for: frame, container: container, vertical: vertical) != nil
    }

    /// 探索軸で `viewport` より大きい(= `isClippedByViewport` が寄せから外す)対象が、押す側の床(`thinVisibleSliver`)に届かない厚みしか
    /// 見えていないか。丸ごとは収まらなくても、送れば押せる厚みは出る(高さ 47pt の一覧の 48pt の行が 6pt だけ見えた所で止まり、押す側が断った)。
    /// 直交する向きで薄いだけなら false(探索軸の送りでは増えない)。**探索軸で `viewport` と全く重ならない対象も true**(2〜3 行外の行で
    /// 止まり、scrollTo が描かれていない行で通った = E2E-CMP の横向き・高さ 48 の一覧の 56 の行)
    static func isThinSliverOfOversizedTarget(_ element: ElementInfo, viewport: FTRect, vertical: Bool, in elements: [ElementInfo],
                                              inferring: Bool, scale: Double) -> Bool {
        let f = element.frame
        guard vertical ? f.height > viewport.height : f.width > viewport.width else { return false }
        let along = vertical ? min(f.y + f.height, viewport.y + viewport.height) - max(f.y, viewport.y)
            : min(f.x + f.width, viewport.x + viewport.width) - max(f.x, viewport.x)
        let across = vertical ? min(f.x + f.width, viewport.x + viewport.width) - max(f.x, viewport.x)
            : min(f.y + f.height, viewport.y + viewport.height) - max(f.y, viewport.y)
        if along <= 0 { return across > 0 }
        guard let thin = thinVisibleSliver(for: element, in: elements, inferring: inferring, scale: scale),
              let visible = ScrollGeometry.intersection(f, viewport) else { return false }
        return (vertical ? visible.height : visible.width) < thin.floor
    }

    /// スクロール探索の「見つかった」ゲートの画面外判定(`offscreenScrollGateCentre`)に、**縦の探索で横にだけ画面からはみ出し、
    /// tap が見えている部分を押せる対象を外と言わない**例外を重ねる。押せるかは tap と同じ物差し(`visibleTapRect` = 包む容器との重なりが床以上)
    /// と、画面との重なりが床以上の両方で見る(画面だけで測ると、容器の外で画面に入っただけの対象を見つかったにし、tap は中心 = 画面の外を撃つ)。
    /// 探索軸の送りではこのはみ出しは直らない(縦の一覧の中の横の棚の端のカードを縦に追い出して赤になった)。横の探索は従来どおり
    /// (上下のはみ出しはタブバー・ホームインジケータの帯に重なる)。探索本体・整定後の撮り直し・逆走査・MCP の ft_scroll_to が共有する。
    /// `leavesAcrossClip` = 例外を効かせる探索か。**検証(exist 等 = `FlowStep.assert` あり)の探索には効かせない** —— 検証の後の可視性の確認
    /// (`stageOffscreen` = 素の `offscreenScrollGateCentre`)は中心が画面の外なら見えないと言うので、探索だけ見つかったにすると割れる
    public static func isOffscreenForSearch(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect, vertical: Bool,
                                            leavesAcrossClip: Bool, inferring: Bool, scale: Double) -> Bool {
        guard offscreenScrollGateCentre(for: element, screen: screen) != nil else { return false }
        guard leavesAcrossClip, vertical, isClippedOnlyAcrossSearchAxis(element.frame, container: screen, vertical: true, visibleFloor: minimumVisibleTapExtent * scale),
              visibleTapRect(for: element, in: elements, inferring: inferring, scale: scale) != nil else { return true }
        return false
    }

    /// 直交する向きだけで見切れた対象を、探索軸の寄せなしで「見つかった」にしてよいか = tap がその対象に当たるか。
    /// 包む容器の中に中心がある(ref = frame の中心が描かれている)か、見えている部分が床以上(`visibleTapRect`)。
    /// 包む容器が無い・容器と重ならない・内側の容器の中で細い帯しか見えない対象は寄せる側(中心を撃つと容器の外の余白に当たる)
    public static func tapReachesAcrossClippedTarget(_ element: ElementInfo, in elements: [ElementInfo], inferring: Bool, scale: Double) -> Bool {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring) else { return false }
        return centreInside(element.frame, container) || visibleTapRect(for: element, in: elements, inferring: inferring, scale: scale) != nil
    }

    /// 中心は容器の内だが、枠が容器の上端か下端に接して(1 以内)内に収まる要素の容器。Android の木は容器の外へはみ出す要素の枠を
    /// 見える範囲へ切って返す(`VerticalListOverflow.contentOverflows` の doc)ので、切られた要素は中心が内に残り `centreOutsideScrollContainer` は nil になる。
    /// 縁に接しているだけで全体が見えている要素にも当たる = 検証がすでに赤のときの事実の添えにだけ使う(判定には使わない)
    public static func scrollContainerCuttingAtEdge(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard element.frame.width > 0, element.frame.height > 0,
              let scroller = ancestors(of: element, in: elements).first(where: { $0.scrollable == true }),
              scroller.frame.width > 0, scroller.frame.height > 0,
              isKeptDescendant(element, of: scroller, in: elements) else { return nil }
        let f = element.frame, c = scroller.frame
        guard f.x >= c.x - 1, f.x + f.width <= c.x + c.width + 1 else { return nil }
        let flushBottom = abs((f.y + f.height) - (c.y + c.height)) <= 1 && f.y >= c.y - 1
        let flushTop = abs(f.y - c.y) <= 1 && f.y + f.height <= c.y + c.height + 1
        return flushBottom || flushTop ? scroller : nil
    }
}

extension TapTargetGeometry {
    /// 要素が容器の可視域と重ならない、または見えている部分が床に届かず中心が外に落ちる(= 画面に描かれていない)
    static func isClippedAwayByItsContainer(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: true) else {
            return false
        }
        if ScrollGeometry.intersection(element.frame, container) == nil { return true }
        return TapTargetGeometry.thinVisibleSliver(for: element, in: elements, inferring: true) != nil
    }
}
