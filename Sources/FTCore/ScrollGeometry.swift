// ScrollGeometry.swift
// スクロール対象の矩形から、スワイプの始点・終点を決める純ロジック。
// shirates-core の ScrollingInfo(bounds ∩ viewport をマージン比で削る)の移植。
// **実機を必要としない**ので、境界の扱いは全て単体テストで固定する。

import Foundation

// FTSwipePath は**ワイヤ型なので BridgeOperations.swift 側**にある(あちらはランナーのターゲットにも
// 直接コンパイルされる。このファイルは入っていないので、こちらに置くとランナーが壊れる)

public enum ScrollGeometry {
    /// マージン比の上限。start + end が 1 に達すると始点と終点が重なって**1ミリも動かない**ので、
    /// 片側 0.45(= スパン最小 0.1)で頭打ちにする
    public static let maxMarginRatio: Double = 0.45

    /// この距離(pt/px)未満のスワイプは注入しても意味がない = 呼び出し側が全画面固定経路へ落ちる
    public static let minUsableDistance: Double = 8

    /// スクロール対象の矩形から始点・終点を出す。**戻り値 nil = この矩形では座標を作れない**
    /// (画面と交差しない / 削りすぎて動かせない)。書き手の名指しの枠なら呼び出し側は払わずに止める(`ScrollFrameNoRoom`)。
    ///
    /// - Parameters:
    ///   - container: スクロール対象の矩形(scrollFrame で解決した要素の frame)
    ///   - viewport: 画面矩形(`SnapshotResponse.screen`)。**必ず交差を取る**:
    ///     Compose iOS は画面外要素の frame がクランプされる一方、画面より大きい容器を返す
    ///     フレームワークもあり、はみ出した座標は注入しても届かない
    ///   - direction: **コンテンツ基準**(`.down` = 下に読み進める)。指の向きとは逆
    ///   - startMarginRatio: 指を置く側の余白比。**始点が容器の縁ぎりぎりだと掴めない**ため空ける
    ///   - endMarginRatio: 指を離す側の余白比
    public static func path(container: FTRect,
                            viewport: FTRect,
                            direction: FTScrollDirection,
                            startMarginRatio: Double,
                            endMarginRatio: Double) -> FTSwipePath? {
        guard let area = intersection(container, viewport) else { return nil }
        let start = clampMargin(startMarginRatio)
        let end = clampMargin(endMarginRatio)

        var path: FTSwipePath
        switch direction {
        case .down:   // 指は上へ: 下の縁から上の縁へ
            let x = area.centerX
            path = FTSwipePath(fromX: x, fromY: area.y + area.height * (1 - start),
                               toX: x, toY: area.y + area.height * end)
        case .up:     // 指は下へ
            let x = area.centerX
            path = FTSwipePath(fromX: x, fromY: area.y + area.height * start,
                               toX: x, toY: area.y + area.height * (1 - end))
        case .right:  // 指は左へ
            let y = area.centerY
            path = FTSwipePath(fromX: area.x + area.width * (1 - start), fromY: y,
                               toX: area.x + area.width * end, toY: y)
        case .left:   // 指は右へ
            let y = area.centerY
            path = FTSwipePath(fromX: area.x + area.width * start, fromY: y,
                               toX: area.x + area.width * (1 - end), toY: y)
        }
        // スクロール目的の経路だけに載せる(panPath / flickPath はジェスチャそのものが目的なので載せない)。
        // 交差ではなく**要素の矩形そのもの**を渡す(in-app はスナップショットと同じ枠で突き合わせる)
        path.region = container
        return path.distance >= minUsableDistance ? path : nil
    }

    /// **下部 chrome の上で指を置かないよう始点マージンを底上げする**(純粋)。
    /// Android のタッチの遊び(dp)。`ViewConfiguration` の TOUCH_SLOP(8dp)で、一覧は指がこれを越えてから動き始め、
    /// 越えるまでの分は動かない(Pixel 10 Pro・480dpi の実測: 指 200/100/60px に対し中身は 176/75/36px = 約 24px 欠ける。
    /// Compose・View・Flutter で同じ)。低い一覧(横向きの 104px)では刻みの半分が消え、探索が maxSwipes に届いた
    public static let androidTouchSlopDp: Double = 8

    /// iOS のタッチの遊び(pt)。Simulator の本物の指で、0.7 秒の 14 / 18 / 24pt に中身は 4 / 8 / 14pt 動いた(各3回・Web の一覧)。
    /// 足すのは短い軌跡だけ(`iosSlopShareLimit` 倍未満)。長い軌跡では刻みに対して小さく、in-app の contentOffset の送り(遊びが無い)を動かしすぎる
    public static let iosTouchSlopPt: Double = 10
    /// 遊びを足す軌跡の上限(遊びの何倍か)。この長さで遊びが刻みの 1/3 を占める
    public static let iosSlopShareLimit: Double = 3

    /// Flutter のタッチの遊び(`kTouchSlop`。論理 px = iOS の pt)。これ以下の指の動きはタップになる
    public static let flutterTouchSlopPt: Double = 18

    /// 終点を指の向きに `slop` だけ先へ延ばす(中身が刻みどおりに動くように)。始点は動かさない(縁ぎりぎりは掴めない)。
    /// 終点は viewport の中に留める(容器の外へ出てよい = 指は押した要素に届き続ける)。
    /// 延ばせる余地が無ければそのまま返す
    public static func compensatingTouchSlop(_ path: FTSwipePath, slop: Double, viewport: FTRect) -> FTSwipePath {
        let dx = path.toX - path.fromX, dy = path.toY - path.fromY
        let length = (dx * dx + dy * dy).squareRoot()
        guard slop > 0, length > 0 else { return path }
        var out = path
        out.toX = min(max(path.toX + dx / length * slop, viewport.x), viewport.x + viewport.width - 1)
        out.toY = min(max(path.toY + dy / length * slop, viewport.y), viewport.y + viewport.height - 1)
        return out
    }

    /// 返すのは新しい `startMarginRatio` で、`path` に渡すこと(あちらの `clampMargin` が
    /// 上限 `maxMarginRatio` を掛け、動かせる幅が残らなければ `path` が nil を返す)。
    ///
    /// **効くのは下端から始める向き(`.down` = 指は上へ)だけ**。上端側(ナビゲーションバー)にも
    /// 同じ理屈は立つが、実測した witness が無いので広げない。
    /// **基準は容器ではなく viewport の下端**: バーは画面に固定されるので、画面下端から
    /// 遠い容器の中で余白を取っても意味が無い(travel を削るだけ)。
    ///
    /// 始点の式は `path` の `.down` と対。**片方だけ変えない**
    public static func startMarginClearingBottomChrome(start: Double, area: FTRect,
                                                       viewportBottom: Double,
                                                       direction: FTScrollDirection) -> Double {
        guard direction == .down, area.height > 0 else { return start }
        let startY = area.y + area.height * (1 - start)
        let limit = viewportBottom - BridgeAPI.bottomChromeClearance
        guard startY > limit else { return start }
        return max(start, (area.y + area.height - limit) / area.height)
    }

    /// **斜めを含む任意方向のドラッグ**(DSL の swipeBy。マップのパン用)。
    /// 比率は**指の移動量 ÷ 領域の幅・高さ**で、符号は指の向き(dxRatio > 0 = 指を右へ =
    /// コンテンツは左へ動く。`swipe` の向き規約と同じ)。
    ///
    /// 経路は領域の中心を挟んで対称に取る(始点 = 中心 − 移動量/2、終点 = 中心 + 移動量/2)。
    /// **片側 0.9 で頭打ち**にするのは、半分ずつ振り分けても端が領域内に収まるようにするため
    /// (0.9 → 中心 ±0.45 = 縁の内側)。戻り値 nil は `path` と同じ2条件
    /// (交差なし / 移動距離が minUsableDistance 未満)。
    ///
    /// - Parameter backGestureEdgeWidths: Android のジェスチャナビゲーションが back として奪う
    ///   画面物理端からの帯幅(px。`AndroidBackGestureEdges.parse` の戻り値。iOS/3ボタン
    ///   navigation は (0, 0))。**area(container ∩ viewport)の縁ではなく viewport(画面)の縁から
    ///   詰める**(対象領域が画面端まで届いていなければ無関係)。詰め切って幅が残らなければ
    ///   従来と同じ nil。**既定値を置かない**(swipeBy の全経路に確実に渡させる)
    public static func panPath(container: FTRect, viewport: FTRect,
                               dxRatio: Double, dyRatio: Double,
                               backGestureEdgeWidths: (left: Double, right: Double, bottom: Double)) -> FTSwipePath? {
        guard let intersected = intersection(container, viewport),
              let area = excludingBackGestureEdges(intersected, viewport: viewport,
                                                    widths: backGestureEdgeWidths) else { return nil }
        let dx = area.width * clampPanRatio(dxRatio)
        let dy = area.height * clampPanRatio(dyRatio)
        let path = FTSwipePath(fromX: area.centerX - dx / 2, fromY: area.centerY - dy / 2,
                               toX: area.centerX + dx / 2, toY: area.centerY + dy / 2)
        return path.distance >= minUsableDistance ? path : nil
    }

    /// `panPath` の水平除外。viewport(画面)の物理端から詰めるので、対象領域が画面端まで
    /// 届いていない場合は影響しない。両側から詰め切って幅が残らなければ nil
    static func excludingBackGestureEdges(_ area: FTRect, viewport: FTRect,
                                          widths: (left: Double, right: Double, bottom: Double)) -> FTRect? {
        let left = max(widths.left, 0)
        let right = max(widths.right, 0)
        let minX = max(area.x, viewport.x + left)
        let maxX = min(area.x + area.width, viewport.x + viewport.width - right)
        // 下端はホーム・アプリ切替の帯。viewport の下端から詰める(帯の中に始点を置くと OS に取られる)
        let maxY = min(area.y + area.height, viewport.y + viewport.height - max(widths.bottom, 0))
        guard maxX > minX, maxY > area.y else { return nil }
        return FTRect(x: minX, y: area.y, width: maxX - minX, height: maxY - area.y)
    }

    /// 横の探索の scrollFrame が画面にこの割合未満しか見えていないとき、先に外側の縦の容器を送る。
    /// 根拠: 横の払いは見えている帯の中心線を撃つので、帯が低いと指が画面の縁(iOS のホームインジケータの
    /// 34pt・Android のジェスチャ帯)に乗り、払いが取られるか数枚しか進まない(E2EY-iOS の `#shelf_9` は
    /// 高さ 120 のうち 47pt だけ見えて、8 回の払いで 3 枚)。半分を切ると中心線が縁へ寄るのでこの値
    public static let minVisibleRatioForCrossAxisSearch: Double = 0.5

    /// 横の探索の枠を窓の中へ入れるための、外側の縦の容器と送る量(純粋)。
    /// 返す `outer` は**画面と交差させた**外側の容器、`jump` は `ScrollGeometry.dragGesture` と同じ規約
    /// (正 = 指を上へ)で、枠の中心を画面の 40% の高さへ寄せる量(`offscreenJump` の着地と同じ)。
    /// 外側の容器が無い・十分に見えている・動かせる幅が無いときは nil(呼び手は従来どおり探索する)。
    /// 外側 = 枠の中心の x を含み・枠と縦に重なり、枠より高く、枠そのものでない最小の scrollable
    /// (**中心の y は求めない** —— 半分を切って見えている枠は、中心が外側の容器の縁の外に出ている。
    /// E2EY-iOS の `#shelf_9`: 中心 y=887・外側の一覧の下端 873 で外側が見つからず、送らずに探索した)
    /// `sentHeight` = 直前にこの送りを撃ったときの枠の高さ(詰めた枠の判定だけが使う。伸びていなければ元から薄い枠 = もう送らない)
    public static func bringIntoView(frame: FTRect, screen: FTRect,
                                     elements: [ElementInfo], sentHeight: Double? = nil) -> (outer: FTRect, jump: Double)? {
        guard frame.height > 0, screen.height > 0 else { return nil }
        // 木の上の最も近い送れる祖先が枠を切っているなら、その祖先を外の容器として動かす。幾何の重なりで外の容器を
        // 選ぶと固定ヘッダの中の棚まで巻き込むので、祖先の連鎖だけで決める
        if let clipper = clippingAncestor(of: frame, in: elements),
           let reach = intersection(clipper.frame, screen) {
            let visible = intersection(frame, reach)?.height ?? 0
            let jump = frame.centerY - (screen.y + screen.height * 0.4)
            if visible / frame.height < minVisibleRatioForCrossAxisSearch, abs(jump) > 1 { return (reach, jump) }
            if sentHeight.map({ frame.height > $0 + 1 }) ?? true,
               let jump = clampedFrameJump(frame, clipper: clipper, reach: reach, in: elements) { return (reach, jump) }
        }
        let visibleHeight = intersection(frame, screen)?.height ?? 0
        // **画面の上端・下端に付いた枠も送る**: Android の Flutter は画面の外にはみ出した枠を見えている部分へ切り詰めて
        // 報告するので、見えている割合が 1 に見える(E2EY-Flutter の `#shelf_7` は 315 のうち下端の 44 だけ = 下端のジェスチャ帯の中。
        // 横の払いが 1 本も効かなかった)。本当に縁ぴったりの枠でも、40% の高さへ寄せるだけで害は無い
        let flushWithScreenEdge = abs(frame.y + frame.height - (screen.y + screen.height)) < 1 || abs(frame.y - screen.y) < 1
        guard visibleHeight / frame.height < minVisibleRatioForCrossAxisSearch || flushWithScreenEdge else { return nil }
        let outer = elements
            .filter {
                $0.scrollable == true && $0.frame.height > frame.height
                    && frame.centerX >= $0.frame.x && frame.centerX <= $0.frame.x + $0.frame.width
                    && frame.y < $0.frame.y + $0.frame.height && frame.y + frame.height > $0.frame.y
                    && ScrollRegionMatch.overlap($0.frame, frame) < ScrollRegionMatch.minimumOverlap
            }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        guard let outer, let reach = intersection(outer.frame, screen) else { return nil }
        let jump = frame.centerY - (screen.y + screen.height * 0.4)
        guard abs(jump) > 1 else { return nil }
        return (reach, jump)
    }

    /// 外側の一覧の縁で**見えている分だけに詰めて報告された**枠を窓へ入れる送り(Compose の iOS の木は高さ 120 の棚を、4 だけ見えていれば高さ 4 と言う =
    /// 見えている割合は 1)。詰めたと言うのは、同じ一覧の同じ型・同じ左端と幅の棚に、この枠の倍を超える高さの物があるときだけ(薄さの絶対値では決めない)。
    /// 下端は指を上へ動かすので、元から薄い枠でも害は無い(末尾では動かない)。上端は指を下へ動かし、一覧の先頭では引っ張って更新が走るので、
    /// 一覧がまだ戻せると申告しているときだけ
    static func clampedFrameJump(_ frame: FTRect, clipper: ElementInfo, reach: FTRect, in elements: [ElementInfo]) -> Double? {
        guard let (atBottom, _) = clampedShelf(frame, clipper: clipper, reach: reach, in: elements) else { return nil }
        let jump = frame.centerY - (reach.y + reach.height * 0.4)
        return abs(jump) > 1 && (jump > 0) == atBottom ? jump : nil
    }

    /// 詰めて報告された棚(`clampedFrameJump` と同じ判定)の、詰められる前の枠の推定。棚を探す探索が見切れの寄せに使う
    /// (使わないと 4 だけ見えた棚で「見つかった」にし、続く横の探索が 4 の帯を払う)。詰めたと言えなければ nil
    static func clampedShelfEstimate(_ element: ElementInfo, viewport: FTRect, in elements: [ElementInfo]) -> ElementInfo? {
        guard element.scrollable == true, let clipper = clippingAncestor(of: element.frame, in: elements),
              let reach = intersection(clipper.frame, viewport),
              let (atBottom, height) = clampedShelf(element.frame, clipper: clipper, reach: reach, in: elements) else { return nil }
        var estimate = element
        if !atBottom { estimate.frame.y -= height - element.frame.height }
        estimate.frame.height = height
        estimate.visibleFrame = nil  // 申告の可視域は元の枠に対するもの
        return estimate
    }

    /// 詰められた棚なら、付いている縁(下端 = true)と、比べた棚のうち最も高い物の高さ
    private static func clampedShelf(_ frame: FTRect, clipper: ElementInfo, reach: FTRect,
                                     in elements: [ElementInfo]) -> (atBottom: Bool, height: Double)? {
        let atBottom = abs(frame.y + frame.height - (reach.y + reach.height)) < 1
        let atTop = abs(frame.y - reach.y) < 1
        guard atBottom != atTop, atBottom || ContainerRedirect.declaresItCanMove(clipper, finger: .down),
              let own = elements.first(where: { $0.scrollable == true && $0.frame == frame }) else { return nil }
        let tallest = elements.filter {
            $0.scrollable == true && $0.ref != own.ref && $0.type == own.type
                && abs($0.frame.x - frame.x) < 1 && abs($0.frame.width - frame.width) < 1
                && clippingAncestor(of: $0.frame, in: elements)?.ref == clipper.ref
        }.map(\.frame.height).max()
        guard let tallest, frame.height / tallest < minVisibleRatioForCrossAxisSearch else { return nil }
        return (atBottom, tallest)
    }

    /// `frame` と同じ枠の要素の、木の上で最も近い送れる祖先(`ContainerGeometry.nearestScrollableAncestor`)。枠より高く、
    /// 枠そのものでないものだけ。要素の index は枠の一致で引く(呼び手は枠しか持たない)。枠が木に無い・祖先が無ければ nil
    static func clippingAncestor(of frame: FTRect, in elements: [ElementInfo]) -> ElementInfo? {
        let index = elements.firstIndex { $0.scrollable == true && $0.frame == frame }
            ?? elements.firstIndex { $0.frame == frame }
        guard let index, let ancestor = ContainerGeometry.nearestScrollableAncestor(of: elements[index], at: index, in: elements),
              ancestor.frame.height > frame.height,
              !ContainerGeometry.runsOtherAxis(ancestor, in: elements, vertical: true),
              ScrollRegionMatch.overlap(ancestor.frame, frame) < ScrollRegionMatch.minimumOverlap else { return nil }
        return ancestor
    }

    /// 解決できない scrollFrame の失敗文に添える、画面で縦に送れる外の容器。`selector` は id で言えるときだけ
    public struct OuterList: Equatable { public var selector: String? }

    /// 画面で縦に送れる最大の容器。無ければ nil。
    static func outerList(in elements: [ElementInfo], screen: FTRect) -> OuterList? {
        let best = elements
            .filter {
                $0.scrollable == true && $0.frame.height >= $0.frame.width * 0.5
                    && !ContainerGeometry.runsOtherAxis($0, in: elements, vertical: true)
                    && intersection($0.frame, screen) != nil
            }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        guard let best else { return nil }
        return OuterList(selector: best.identifier.flatMap { $0.isEmpty ? nil : "#" + $0 })
    }

    /// `areas` を下端の帯の上端 `limit`(y。帯は [limit, 下端))で切る。帯に掛からない枠はそのまま。帯より上に出ていない枠が
    /// 1つでもあれば nil(帯の中しか払えない = 撃たない)。座標ドラッグの始点を選ぶ枠の切り落とし(`StepExecutor.areasAboveBottomGestureBand`)
    public static func areas(_ areas: [FTRect], above limit: Double) -> [FTRect]? {
        var out: [FTRect] = []
        for area in areas {
            guard area.y + area.height > limit else { out.append(area); continue }
            guard limit - area.y >= 1 else { return nil }
            out.append(FTRect(x: area.x, y: area.y, width: area.width, height: limit - area.y))
        }
        return out
    }

    /// 座標ドラッグの始点が下端のジェスチャ帯(ホーム・アプリ切替)の中なら、帯の上端の 1px 上へ寄せる。
    /// 帯の外ならそのまま。**帯の幅が 0(iOS・3ボタン)なら何もしない**。
    /// 返す `moved` は注記用。終点は帯の中でも OS に取られない(認識は押下位置で決まる)ので寄せない
    public static func clearingBottomGestureBand(y: Double, viewport: FTRect,
                                                 bottom: Double) -> (y: Double, moved: Bool) {
        guard bottom > 0 else { return (y, false) }
        let limit = viewport.y + viewport.height - bottom
        // 帯は [limit, 下端) の半開区間 = limit ちょうども帯の中(実測: 帯 84px・y=2340 の押下がランチャーに取られた)
        guard y >= limit else { return (y, false) }
        return (limit - 1, true)
    }

    /// スクロールの払い(`path`)の始点が下端のジェスチャ帯の中なら、帯の外へ寄せた払いを返す。帯の外・帯の幅 0 ならそのまま。
    /// 横の払いは y を「払う枠(`frame`)のうち帯より上に見えている部分」の中央へ動かす(画面の縁にかかった横の棚の
    /// 中心が帯の中 = Pixel 3a の帯 2132〜・E2EY-CMP の `#shelf_6` の中心 2173 を払ってアプリが切り替わった)。
    /// 縦の払いは始点だけを帯の上端の 1px 上へ寄せる(`clearingBottomGestureBand(y:)` と同じ規約)。
    /// 枠が帯より上に出ていない・寄せると `minUsableDistance` に足りないときは `path` が nil(帯の中を払うしかない = 撃たない)
    /// `frame` は払う枠そのもの(`path.region` に頼らない = flickPath は region を載せない)
    public static func clearingBottomGestureBand(path: FTSwipePath, frame: FTRect, screen: FTRect,
                                                 bottom: Double) -> (path: FTSwipePath?, moved: Bool) {
        guard bottom > 0 else { return (path, false) }
        let limit = screen.y + screen.height - bottom
        guard path.fromY >= limit else { return (path, false) }
        var out = path
        if abs(path.toY - path.fromY) < 1 {
            guard let area = intersection(frame, screen), limit - area.y >= 1 else { return (nil, true) }
            let top = area.y
            out.fromY = (top + limit) / 2
            out.toY = out.fromY
            return (out, true)
        }
        out.fromY = limit - 1
        return (out.distance >= minUsableDistance ? out : nil, true)
    }

    /// 座標ドラッグの始点が左右の戻るジェスチャの帯(画面の物理端から `left` / `right` px)の中なら、帯の内側の 1px へ寄せる。
    /// 帯の幅が 0 なら何もしない。終点は寄せない(`clearingBottomGestureBand` と同じ規約)。DSL の swipePointToPoint と
    /// MCP の ft_drag が共有する(帯の中から始めた払いは OS の「戻る」に取られる。E2EX-CMP のドロワーを x=3 から引く払いで再現)
    public static func clearingSideGestureBand(x: Double, viewport: FTRect, left: Double,
                                               right: Double) -> (x: Double, moved: Bool) {
        if left > 0, x < viewport.x + left { return (viewport.x + left + 1, true) }
        let rightLimit = viewport.x + viewport.width - right
        if right > 0, x >= rightLimit { return (rightLimit - 1, true) }
        return (x, false)
    }

    /// 要素の枠が、指の向きで中身が**出てくる側の縁**(指が左なら右端)に付いているか(1pt/px 未満の差は付いている)。
    /// 枠を見えている部分へ切り詰めて報告するフレームワーク(Android の Flutter)では、縁から少しだけ出た要素がこの形になり、
    /// 見切れ(`TapTargetGeometry.isClippedByViewport`)と分からない。容器以上の大きさの要素は縁に付くのが当然なので false
    public static func touchesLeadingEdge(_ frame: FTRect, viewport: FTRect, finger: FTSwipeDirection) -> Bool {
        let tolerance = 1.0
        switch finger {
        case .left:
            return frame.width < viewport.width
                && abs((frame.x + frame.width) - (viewport.x + viewport.width)) < tolerance
        case .right:
            return frame.width < viewport.width && abs(frame.x - viewport.x) < tolerance
        case .up:
            return frame.height < viewport.height
                && abs((frame.y + frame.height) - (viewport.y + viewport.height)) < tolerance
        case .down:
            return frame.height < viewport.height && abs(frame.y - viewport.y) < tolerance
        }
    }

    /// タップ点(要素の中心)が下端のジェスチャ帯の中なら、**要素の帯より上に出ている部分の中心**の y を返す。
    /// 帯の中の押下はランチャーの入力に取られ、負荷下ではアプリが背面へ回る(E2EY-Flutter のミニプレーヤー
    /// `#txt_mini_title` 2312〜2368・帯 2340〜: 中心 2340 を押してホームへ抜けた)。
    /// 中心が帯の外・要素が帯より上へ出ていない(帯の中を押すしかない = 人の指も同じ)・帯の幅 0 なら nil
    public static func tapYClearingBottomGestureBand(frame: FTRect, viewport: FTRect,
                                                     bottom: Double) -> Double? {
        guard bottom > 0 else { return nil }
        let limit = viewport.y + viewport.height - bottom
        guard frame.centerY >= limit else { return nil }
        let top = max(frame.y, viewport.y)
        guard top < limit - 1 else { return nil }
        return (top + limit) / 2
    }

    /// 比率の上限(片側)。非有限は 0(= 動かさない)に倒す
    public static let maxPanRatio: Double = 0.9

    static func clampPanRatio(_ ratio: Double) -> Double {
        guard ratio.isFinite else { return 0 }
        return min(max(ratio, -maxPanRatio), maxPanRatio)
    }

    /// `viewport(_:excludingKeyboard:)` の縮退しきい値(画面高に対する比率)。
    /// 通常の帯(画面の中心線の片側に収まるキーボード)を削っても残りは必ず画面の半分以上残るので、
    /// この値そのものが発火するのは中心線をまたぐ全画面 IME だけ ——
    /// それでも数字として立てておくのは `minUsableDistance`(8pt)と margin クランプ
    /// (片側 `maxMarginRatio`=0.45)を踏まえると、四分の一未満まで削った viewport では
    /// 実用的なスワイプ幅が取れないため(根拠の無い定数にしない)
    public static let minUsableViewportRatio: Double = 0.25

    /// ソフトキーボードなど画面下(まれに上)を覆う帯を除いた viewport。
    /// **中心線ルールは `TapTargetGeometry.uncoverScrollJump` と同じ**(帯が画面の中心線の
    /// どちら側にあるかで削る側を決める。中心線をまたぐ帯は削っても意味がないので screen を
    /// そのまま返す = フルスクリーン IME で縮退した viewport を作らない)。
    /// - Parameters:
    ///   - screen: `SnapshotResponse.screen`
    ///   - keyboard: `KeyboardOcclusion.resolve(...).frame`(chrome で広げた実効矩形)。
    ///     nil なら screen をそのまま返す
    public static func viewport(_ screen: FTRect, excludingKeyboard keyboard: FTRect?) -> FTRect {
        guard let keyboard, screen.height > 0 else { return screen }
        let centre = screen.y + screen.height / 2
        let clipped: FTRect
        if keyboard.y > centre {
            // 下側の帯(ソフトキーボード等)= 下端を帯の上端まで詰める
            clipped = FTRect(x: screen.x, y: screen.y, width: screen.width,
                             height: keyboard.y - screen.y)
        } else if keyboard.y + keyboard.height < centre {
            // 上側の帯 = 上端を帯の下端まで上げる
            let bottom = screen.y + screen.height
            let top = keyboard.y + keyboard.height
            clipped = FTRect(x: screen.x, y: top, width: screen.width, height: bottom - top)
        } else {
            // 中心線をまたぐ帯(フルスクリーン IME 等)= どちらを削っても意味がない
            return screen
        }
        guard clipped.height >= screen.height * minUsableViewportRatio else { return screen }
        return clipped
    }

    /// キーボードで削られた viewport で使う、キーボード側だけの詰めたマージン比。
    /// **0.25/0.2 が守るのは画面の自然な縁**(タブバー・ホームインジケータ・ノッチ)で、
    /// キーボード側の縁は `viewport(_:excludingKeyboard:)` が既に削り切ったハードな境界 ——
    /// 同じ余裕は要らない。iPhone 13 実測(509pt に縮んだ viewport)でこの比率を使うと
    /// 76pt の余白が残り、コーパス最大の上部 chrome(ナビバー44+ステータス47=91pt。これは
    /// 上回っていない)より広い —— そのため**反対側の縁は詰めない**(この定数は
    /// キーボード側だけに使う。両側に使うと画面の自然な縁が chrome に食われる)
    public static let keyboardClippedMarginRatio: Double = 0.15

    /// `viewport` がキーボードで実際に削られたとき、キーボード側の縁のマージンだけ詰める。
    /// 反対側(画面の自然な縁)は intent 既定のまま。**指定されたマージンより広げない**
    /// (呼び手が既に 0.15 未満の値を渡していれば、それを優先する)。
    /// - Parameters:
    ///   - direction: **コンテンツ基準**(`ScrollGeometry.path` と同じ)。水平方向は無関係(そのまま返す)
    ///   - keyboardBelow: キーボード(削った帯)が画面の下側にあるか。上側なら false
    public static func marginsForKeyboardClippedViewport(
        start: Double, end: Double, direction: FTScrollDirection, keyboardBelow: Bool
    ) -> (start: Double, end: Double) {
        guard direction == .up || direction == .down else { return (start, end) }
        // `path` の式: .down は start が下端(area.height*(1-start))・.up は end が下端
        let bottomIsStart = direction == .down
        guard keyboardBelow == bottomIsStart else {
            return (start, min(end, keyboardClippedMarginRatio))
        }
        return (min(start, keyboardClippedMarginRatio), end)
    }

    /// 交差矩形。幅・高さが 0 以下なら nil(接しているだけ = 操作できない)
    static func intersection(_ a: FTRect, _ b: FTRect) -> FTRect? {
        let left = max(a.x, b.x)
        let top = max(a.y, b.y)
        let right = min(a.x + a.width, b.x + b.width)
        let bottom = min(a.y + a.height, b.y + b.height)
        guard right > left, bottom > top else { return nil }
        return FTRect(x: left, y: top, width: right - left, height: bottom - top)
    }


    static func clampMargin(_ ratio: Double) -> Double {
        guard ratio.isFinite else { return 0 }
        return min(max(ratio, 0), maxMarginRatio)
    }

    /// フリック8種の始点・終点(shirates-core TestDriveSwipeExtension.kt の flickXxx 系を移植)。
    /// **swipe の1本道の式(向き基準)と違い、種別ごとに個別の固定幾何を持つ**(Shirates 準拠)。
    /// 計算は生の `container` 座標で行い(Shirates の `bounds` と同じ。leftToRight/rightToLeft は
    /// **右端を基準に startMarginRatio を掛ける式**で、容器の左オフセットは考慮しない —— Shirates の
    /// 実際の式をそのまま移植している)、そのあと Shirates の safeMode 相当として
    /// `container ∩ viewport` へクランプする(画面外へは注入しない)。戻り値 nil は
    /// ScrollGeometry.path と同じ2条件(交差なし / クランプ後の距離が minUsableDistance 未満)
    public static func flickPath(container: FTRect, viewport: FTRect,
                                 kind: FlickKind, startMarginRatio: Double) -> FTSwipePath? {
        guard let area = intersection(container, viewport) else { return nil }
        let ratio = startMarginRatio.isFinite ? min(max(startMarginRatio, 0), 0.99) : 0
        let right = container.x + container.width
        let bottom = container.y + container.height

        let raw: FTSwipePath
        switch kind {
        case .centerToTop:
            raw = FTSwipePath(fromX: container.centerX, fromY: container.centerY,
                              toX: container.centerX, toY: container.y)
        case .centerToBottom:
            raw = FTSwipePath(fromX: container.centerX, fromY: container.centerY,
                              toX: container.centerX, toY: bottom)
        case .centerToLeft:
            raw = FTSwipePath(fromX: container.centerX, fromY: container.centerY,
                              toX: container.x, toY: container.centerY)
        case .centerToRight:
            raw = FTSwipePath(fromX: container.centerX, fromY: container.centerY,
                              toX: right, toY: container.centerY)
        case .leftToRight:
            raw = FTSwipePath(fromX: right * ratio, fromY: container.centerY,
                              toX: right, toY: container.centerY)
        case .rightToLeft:
            raw = FTSwipePath(fromX: right * (1 - ratio), fromY: container.centerY,
                              toX: container.x, toY: container.centerY)
        case .bottomToTop:
            raw = FTSwipePath(fromX: container.centerX, fromY: bottom * (1 - ratio),
                              toX: container.centerX, toY: container.y)
        case .topToBottom:
            raw = FTSwipePath(fromX: container.centerX, fromY: bottom * ratio,
                              toX: container.centerX, toY: bottom)
        }

        func clampX(_ x: Double) -> Double { min(max(x, area.x), area.x + area.width) }
        func clampY(_ y: Double) -> Double { min(max(y, area.y), area.y + area.height) }
        // **始点が交差の外に出たら、縁ちょうどへ寄せず、同じ比率を交差に当てた点に置く**。縁の1点は一覧に当たらず
        // 1px も動かない(Android の View の一覧で、上端 y=621 からのドラッグは 0/2・y=622 からは 3/3 で動いた)。
        // 生の式が容器の中を指すとき(容器が画面の原点側にある)は Shirates の式のまま
        // (下→上・右→左は、画面の下・右に寄った短い容器で反対側の外へ出る = 縁へ寄せると動かす幅が無くなり全画面の払いへ落ちる)
        var fromX = clampX(raw.fromX), fromY = clampY(raw.fromY)
        let outsideY = raw.fromY < area.y || raw.fromY > area.y + area.height
        let outsideX = raw.fromX < area.x || raw.fromX > area.x + area.width
        // 中心からの払いは、中心が見える部分の縁の近く(`minUsableDistance` 未満)にあるだけでも見える部分の中心へ移す
        // (縁の1点は一覧に当たらず、縁へ向かう払いは余地が十分あるのに距離不足で作れない)。枠の中心が見える部分の中心と同じなら何も変わらない
        func nearEdge(_ v: Double, _ low: Double, _ length: Double) -> Bool { v - low < minUsableDistance || low + length - v < minUsableDistance }
        switch kind {
        case .topToBottom where outsideY: fromY = area.y + area.height * ratio
        case .bottomToTop where outsideY: fromY = area.y + area.height * (1 - ratio)
        case .leftToRight where outsideX: fromX = area.x + area.width * ratio
        case .rightToLeft where outsideX: fromX = area.x + area.width * (1 - ratio)
        case .centerToTop where nearEdge(raw.fromY, area.y, area.height), .centerToBottom where nearEdge(raw.fromY, area.y, area.height): fromY = area.centerY
        case .centerToLeft where nearEdge(raw.fromX, area.x, area.width), .centerToRight where nearEdge(raw.fromX, area.x, area.width): fromX = area.centerX
        default: break
        }
        // 払う軸と直交する側も、縁の近くなら見える部分の中心を通す(縁の1点は一覧に当たらない)
        var toX = clampX(raw.toX), toY = clampY(raw.toY)
        if kind.isVertical, nearEdge(raw.fromX, area.x, area.width) { fromX = area.centerX; toX = fromX }
        if !kind.isVertical, nearEdge(raw.fromY, area.y, area.height) { fromY = area.centerY; toY = fromY }
        let path = FTSwipePath(fromX: fromX, fromY: fromY, toX: toX, toY: toY)
        return path.distance >= minUsableDistance ? path : nil
    }
}

/// flickXxx の画面基点8種(Shirates 準拠のコマンド名がそのまま raw value)。
public enum FlickKind: String, Codable, Sendable, CaseIterable {
    case centerToTop, centerToBottom, centerToLeft, centerToRight
    case leftToRight, rightToLeft, bottomToTop, topToBottom

    /// 指の向き → 端送りのストローク(Android の端送り `AndroidDriver.edgeStroke` とホストの反転一覧の端送りが共有する)
    public static func edge(for direction: FTSwipeDirection) -> FlickKind {
        switch direction {
        case .up: return .centerToTop
        case .down: return .centerToBottom
        case .left: return .centerToLeft
        case .right: return .centerToRight
        }
    }

    /// startMarginRatio の既定値選びに使う軸(centerTo系は無関係だが一貫させておく)
    public var isVertical: Bool {
        switch self {
        case .centerToTop, .centerToBottom, .bottomToTop, .topToBottom: return true
        case .centerToLeft, .centerToRight, .leftToRight, .rightToLeft: return false
        }
    }

    /// 座標化できないとき(殺しスイッチ / 領域を削りすぎた)に落ちる汎用の向き基準スワイプ
    public var fingerDirection: FTSwipeDirection {
        switch self {
        case .centerToTop, .bottomToTop: return .up
        case .centerToBottom, .topToBottom: return .down
        case .centerToLeft, .rightToLeft: return .left
        case .centerToRight, .leftToRight: return .right
        }
    }
}

/// スクロールの既定マージン。**用途で危険の中身が違う**ので用途ごとに持つ:
/// 探索は行き過ぎると戻らず `maxSwipes` を使い切って**シナリオ全体が中断**するため保守側、
/// 端送りは行き過ぎても無害なので速度優先。
///
/// **これらは `scrollFrame` を明示したときの値**。未指定のとき(ブリッジ側の軸別既定)には
/// 影響しない —— 全画面固定のままスパンを広げると始点がスクロール領域の外に出て
/// 1ミリも動かない(PT-3.16 の実害)。
public enum FTScrollDefaults {
    public static func startMarginRatio(intent: FTSwipeIntent, vertical: Bool) -> Double {
        margin(intent: intent, vertical: vertical)
    }

    public static func endMarginRatio(intent: FTSwipeIntent, vertical: Bool) -> Double {
        margin(intent: intent, vertical: vertical)
    }

    private static func margin(intent: FTSwipeIntent, vertical: Bool) -> Double {
        guard vertical else { return 0.2 }   // 横は現行(0.2↔0.8 = スパン 0.6)と同じ
        switch intent {
        // 探索は保守側(重なり 50%)。**慣性を消せないので刻み = 実移動量にはならない** ——
        // 速度を落として慣性を消す案は iOS では効くが Android に同じノブが無く、
        // 実測で収束しなかった。行き過ぎは探索の失敗に直結するので控えめに取る
        case .search, .searchFling: return 0.25   // スパン 0.5・重なり 50%
        case .gesture, .edge: return 0.2     // スパン 0.6
        }
    }
}

extension ScrollGeometry {
    /// 撃つドラッグの距離の下限(pt/px)。これ以下はタッチの遊びに吸われて動かない(`TapTargetGeometry.uncoverScrollJump` の
    /// `minimumJump` 60 はこの値と 0.9 掛けから逆算)
    static let minimumDragDistance = 50.0

    /// `dragGesture` の始点・終点の余白(容器の軸の長さに対する比)。元の実測は残っていない。変えるなら E2EY で
    /// 縁の押せる物・バーの上に始点が落ちないかを測る(`SheetEvidenceAndScrollGateTests.testDragGestureMarginRatioIsPinned` が値を固定)
    static let dragGestureMarginRatio = 0.15

    /// 長距離ドラッグの1ジェスチャ分の始点・終点(純粋関数・単体テスト対象)。
    /// container(webView の可視矩形)内で、軸の両端 `dragGestureMarginRatio` の余白を避けて動かす。
    /// 1ジェスチャで賄えない距離は呼び手のループ(スナップショット→再計算)が刻む。
    ///
    /// **容器は画面と交差させる**(`ScrollGeometry.intersection` と同じ規則)。
    /// 交差を取らないと、画面からはみ出した容器で**画面外の座標を撃つ**ことになる
    /// (WebView が画面より高いときに起き得た。scrollFrame 側と規則を揃えた)
    static func dragGesture(jump: Double, container rawContainer: FTRect,
                            viewport: FTRect? = nil, vertical: Bool = true)
        -> (fromX: Double, fromY: Double, toX: Double, toY: Double)? {
        let container = viewport.flatMap { ScrollGeometry.intersection(rawContainer, $0) }
            ?? rawContainer
        let extent = vertical ? container.height : container.width
        let margin = extent * dragGestureMarginRatio
        let usable = extent - margin * 2
        // 可動域の床は撃つ距離の床と同じ値(`minimumDragDistance`)。別の床(旧: usable > 100)を持つと、
        // 高さ 104px の一覧(usable 72.8)で距離が足りるのに黙って撃たれなかった
        guard usable > minimumDragDistance else { return nil }
        let distance = min(abs(jump) * dragGestureTravelRatio, usable)
        guard distance > minimumDragDistance else { return nil }
        if vertical {
            let x = container.x + container.width / 2
            if jump > 0 {   // 指を上へ
                let fromY = container.y + container.height - margin
                return (x, fromY, x, fromY - distance)
            }
            let fromY = container.y + margin
            return (x, fromY, x, fromY + distance)
        }
        // 横: y は容器の中心線。jump > 0 = 指を左へ(縦の「+ = 上」と同じ「進む向き」規約)
        let y = container.y + container.height / 2
        if jump > 0 {
            let fromX = container.x + container.width - margin
            return (fromX, y, fromX - distance, y)
        }
        let fromX = container.x + margin
        return (fromX, y, fromX + distance, y)
    }

    /// 頼まれた距離のうち実際に引く割合。フリング分の過走を抑える(過走しても次周回の再計算で戻るが、往復は遅い)
    static let dragGestureTravelRatio = 0.9

    /// 画面下端の a11y 空白帯の高さ(pt)。実測の空白(874-840=34)+整定位置のブレの余裕
    static let bottomUncoveredBand: Double = 48
}

extension ScrollGeometry {
    /// 関所を外した寄せの払いを、軌跡の向きのまま `distance` まで縮める(始点は据え置き。全長の払いは見切れの寄せで反対の縁へ行き過ぎて往復し、
    /// 縁の薄い片を慣性で飛び越す。in-app の払いは軌跡の長さだけ送る)。長さは `minimumDragDistance` 以上・元の長さ以下に挟む
    static func shortenedNudge(_ p: FTSwipePath, distance: Double) -> FTSwipePath {
        let dx = p.toX - p.fromX, dy = p.toY - p.fromY, length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return p }
        let k = min(max(distance, ScrollGeometry.minimumDragDistance), length) / length
        var q = p
        q.toX = p.fromX + dx * k
        q.toY = p.fromY + dy * k
        return q
    }

    /// 自己補正の倍率をマージンへ写す。span = 1 - start - end を scale 倍し、両端へ等分に戻す
    static func scaledMargins(start: Double, end: Double, scale: Double)
        -> (start: Double, end: Double) {
        guard scale < 0.999 else { return (start, end) }
        let span = max(0.05, (1 - start - end) * scale)
        let margin = max(0, (1 - span) / 2)
        return (margin, margin)
    }

    /// 座標スクロールの殺しスイッチ。`FT_SCROLL_TARGET=legacy` でブリッジ側の
    /// 固定比率(従来経路)へ丸ごと戻す
    static let coordinateScrollEnabled =
        ProcessInfo.processInfo.environment["FT_SCROLL_TARGET"] != "legacy"
}
