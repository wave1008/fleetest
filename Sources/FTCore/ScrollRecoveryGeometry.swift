// ScrollRecoveryGeometry.swift
// 逆走査(開始位置を越えて戻ったか・本数の上限)と、掴んだ要素を可視域へ入れ直す向き・量の幾何

import Foundation

enum ScrollRecoveryGeometry {
    /// 逆走査の刻み(容器に対する割合)と上限本数。**失敗が確定してからしか撃たない**ので
    /// 上限は「近くを通り過ぎた」を拾える程度でよい(遠くまで戻すと失敗が遅くなるだけ)
    static let reverseSweepSpanRatio: Double = 0.5
    /// 逆走査の1本の長さ。低い枠(高さ 111 以下)では半分の長さがドラッグの床を割って1本も撃てないので、床を越える長さにする
    /// (`dragGesture` は頼んだ長さの `dragGestureTravelRatio` 倍を引く。枠が床より低ければ、そこで従来どおり断られる)
    static func reverseSweepJump(extent: Double) -> Double {
        max(extent * reverseSweepSpanRatio, (ScrollGeometry.minimumDragDistance + 1) / ScrollGeometry.dragGestureTravelRatio)
    }

    static let reverseSweepMaxSwipes = 8

    /// 順方向の払いが行を飛び越した(`contentSkipped`)探索の逆走査で、探索で撃った払い1本あたり(寄せ・回収・払い直しも数える = 多めに倒れる)に許すドラッグの本数(DR-263)。
    /// 根拠: 飛び越した払いは1本で容器の1倍以上送り、実測の最大は約 1.85 倍(SE3 の実機・Flutter・枠なし 620pt / 容器 339pt)。
    /// 逆走査の1本は容器の半分(`reverseSweepSpanRatio`)なので、払い1本ぶんを戻すのに 4 本。普段は開始位置を越えた・動かなくなったで
    /// 先に止まる(上限は安全網)。尽きたときは失敗文が「開始位置へ戻る前に上限で止めた」と言う
    static let reverseSweepDragsPerSkippingSwipe = 4

    /// 逆走査のドラッグで、払っている容器そのもの(前の読みで枠が `container` と同じ scrollable 要素)が消えた・畳まれたか(シートが閉じた・半分に畳まれた)。
    /// 上のバーが伸び縮みする一覧(CoordinatorLayout・TopAppBarScrollBehavior)は戻すと容器の枠が動くので、枠の一致だけでは消えたと言わない:
    /// - id のある容器: 同じ id の scrollable が残り、払う軸の長さが元の `sweptContainerCollapsedRatio` 以上なら消えていない(バーの伸縮は長さをバーの高さぶんしか変えない)
    /// - id の無い容器: 元の枠に重なる scrollable が1つでも残れば消えていない(閉じたシートの一覧は丸ごと消える)
    /// 前の読みに同じ枠の要素が無い(推定の容器が画面との交差で縮んだ等)ときは言わない = 従来どおり続ける
    static func sweptContainerGone(container: FTRect, before: [ElementInfo], after: [ElementInfo], vertical: Bool) -> Bool {
        let t = sweptContainerFrameTolerance
        guard let was = before.first(where: { e in
            e.scrollable == true && abs(e.frame.x - container.x) <= t && abs(e.frame.y - container.y) <= t
                && abs(e.frame.width - container.width) <= t && abs(e.frame.height - container.height) <= t
        }) else { return false }
        let scrollables = after.filter { $0.scrollable == true }
        if let id = was.identifier, !id.isEmpty {
            guard let now = scrollables.first(where: { $0.identifier == id }) else { return true }
            let length = vertical ? now.frame.height : now.frame.width
            let original = vertical ? container.height : container.width
            return length < original * sweptContainerCollapsedRatio
        }
        return !scrollables.contains { ScrollGeometry.intersection($0.frame, container) != nil }
    }

    static let sweptContainerFrameTolerance: Double = 1

    /// 同じ id の容器の払う軸の長さが元のこの割合を下回ったら畳まれたと読む。根拠: 半分のシート(E2EY-CMP)は伸びた一覧 1668px が半分以下に畳まれ、
    /// 上のバーの伸縮が変える長さはバーの高さ(一覧の長さの半分に届かない)。尽きたとき(バーが一覧の半分を超える画面)は従来どおり続ける側
    static let sweptContainerCollapsedRatio: Double = 0.5

    /// 前向きの読みの組ごとの重なり(`ScrollTravel.overlapCoversRows` の答え)の控え。`fact` は `scroll-search-end` の `overlap`
    struct ForwardOverlap: Equatable {
        private(set) var thin = false, unmeasured = false, proven = false
        mutating func note(_ covers: Bool?) {
            switch covers { case true?: proven = true; case false?: thin = true; case nil: unmeasured = true }
        }
        var fact: String { thin ? "thin" : unmeasured ? "unmeasured" : proven ? "proven" : "none" }
    }

    /// 逆走査(飛び越しの救済)を撃つか(DR-337)。撃たないのは「通り過ぎていない」と木から言えるときだけ = 前向きの読みの組を1つ以上測り、
    /// 全部の組で前の読みの行が2つ以上、窓(容器)の中に丸ごと残り(`ScrollTravel.overlapCoversRows`)、飛び越しを観測せず、対象を前向きの読みで1度も見ていない。測れない組が1つでも・1つも測れて
    /// いなくても撃つ(材料の無い所を「通り過ぎていない」で埋めない)。撃たないと、戻したときだけ現れる物(隠れるバーの中)は拾わない = 割り切り
    static func reverseSweepWarranted(overlap: ForwardOverlap, contentSkipped: Bool, targetSeenForward: Bool) -> Bool {
        contentSkipped || targetSeenForward || overlap.thin || overlap.unmeasured || !overlap.proven
    }

    /// 逆走査の上限本数。飛び越しを観測しなかった探索は `reverseSweepMaxSwipes` のまま
    static func reverseSweepBudget(forwardSwipes: Int, contentSkipped: Bool) -> Int {
        guard contentSkipped else { return reverseSweepMaxSwipes }
        return max(reverseSweepMaxSwipes, forwardSwipes * reverseSweepDragsPerSkippingSwipe)
    }

    /// 逆走査が開始位置を越えて戻った量(越えていなければ 0)。送る前の木と今の木に1つずつある `#id` の要素の、指の向き
    /// (= 中身が戻る向き)への変位の最大。整定の揺れ(`SettleMotion.restThresholdPt`)以下は越えていないと読む。共通の要素が
    /// 無ければ測れないので 0(従来どおり反対の端まで戻る)
    static func reverseSweepCrossing(start: [ElementInfo], now: [ElementInfo], region: FTRect,
                                     finger: FTSwipeDirection) -> Double {
        func unique(_ elements: [ElementInfo]) -> [String: FTRect] {
            var seen: [String: FTRect] = [:], dup: Set<String> = []
            for e in elements {
                guard let id = e.identifier, !id.isEmpty, ScrollGeometry.intersection(e.frame, region) != nil else { continue }
                if seen[id] != nil { dup.insert(id) } else { seen[id] = e.frame }
            }
            return seen.filter { !dup.contains($0.key) }
        }
        let a = unique(start), b = unique(now)
        let shift = Set(a.keys).intersection(b.keys).map { id -> Double in
            let s = a[id]!, n = b[id]!
            switch finger {
            case .down: return n.y - s.y
            case .up: return s.y - n.y
            case .right: return n.x - s.x
            case .left: return s.x - n.x
            }
        }.max() ?? 0
        return shift > SettleMotion.restThresholdPt ? shift : 0
    }

    /// 逆走査が出発前の位置へ戻り切ったか(越えは起きない = 出発点が一覧の端)。**出発点の木で容器に重なっていた要素(容器自身を除く)が
    /// 全部、今の木に同じ型・id・ラベルで出発点と `restThresholdPt` 以内の枠に居て**、そのうち少なくとも1つの行の形(払う軸と交わる向きに
    /// 容器の半分以上)の要素が前向きの払いで動いていた(`beforeSweep` に同じ枠で居ない)なら true。id の無い行も照合に入れる = 隠れるバー・
    /// FAB・ヘッダーだけが元へ戻った回で止まらない。容器自身は比べない(ラベルが毎回変わりうる = RN の測る口)。戻り切っていない読みで
    /// 止まると飛び越した行を見落とすので、照合できない要素が1つでもあれば続ける(遅くなるだけ)。見つかる・見つからないの判定は変えない
    static func reverseSweepBackAtStart(start: [ElementInfo], beforeSweep: [ElementInfo], now: [ElementInfo], region: FTRect,
                                        vertical: Bool) -> Bool {
        func inside(_ elements: [ElementInfo]) -> [ElementInfo] {
            // 除くのは枠そのもの(scrollable の申告)だけ。一覧に1行しか収まらない横向きでは行も枠と同じフレームになる
            // (E2E-RN Android 横向き: row_01 = list_rows = 204,609 2604x121。フレームで除くと出発点が空になり止まらない)
            elements.filter { ScrollGeometry.intersection($0.frame, region) != nil && !($0.scrollable == true && Self.sameFrame($0.frame, region)) }
        }
        func differs(_ a: FTRect, _ b: FTRect) -> Bool {
            max(abs(a.x - b.x), abs(a.y - b.y), abs(a.width - b.width), abs(a.height - b.height)) > SettleMotion.restThresholdPt
        }
        func sameFace(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
            a.type == b.type && a.identifier == b.identifier && a.label == b.label
        }
        func rowShaped(_ frame: FTRect) -> Bool {
            vertical ? frame.width >= region.width * 0.5 : frame.height >= region.height * 0.5
        }
        let a = inside(start), m = inside(beforeSweep)
        var n = inside(now)
        guard !a.isEmpty else { return false }
        for e in a {
            guard let k = n.firstIndex(where: { sameFace($0, e) && !differs($0.frame, e.frame) }) else { return false }
            n.remove(at: k)
        }
        return a.contains { e in rowShaped(e.frame) && !m.contains { sameFace($0, e) && !differs($0.frame, e.frame) } }
    }

    private static func sameFrame(_ a: FTRect, _ b: FTRect) -> Bool {
        max(abs(a.x - b.x), abs(a.y - b.y), abs(a.width - b.width), abs(a.height - b.height)) <= SettleMotion.restThresholdPt
    }

    /// 開始位置を越えて戻った帯(指の向きの側の縁から `crossed`)に中心がある = 送る前の画面より向こうにあった要素
    static func liesBeyondStart(_ frame: FTRect, crossed: Double, container: FTRect, finger: FTSwipeDirection) -> Bool {
        guard crossed > 0 else { return false }
        switch finger {
        case .down: return frame.centerY < container.y + crossed
        case .up: return frame.centerY > container.y + container.height - crossed
        case .right: return frame.centerX < container.x + crossed
        case .left: return frame.centerX > container.x + container.width - crossed
        }
    }

    /// 掴んだ要素を可視域へ入れ直すために**次に送る向き**。
    ///
    /// **探索方向へ送り続けてはいけない** —— 行き過ぎた側の要素は**さらに遠ざかる**。
    /// 実測: `withScrollDown` の探索(指は上)で `#row_30` が容器(230..692)の**上**
    /// y=76 に報告され、ghost 検出後の追加スワイプ2回でも外のままだった
    /// (注記が `3 re-resolve(s), 2 extra swipe(s)` で残っていた = 検出はできていて救済が収束しない)。
    ///
    /// **`direction` は指の向き**(ブリッジへ渡る語彙)なので、内容を下へ戻すには指を下へ動かす。
    /// 中心が容器の内側にある間は探索方向のまま = 「まだ届いていない」ときの挙動は変わらない
    /// 見切れ回収に必要な移動量(符号は ScrollGeometry.dragGesture の規約: + = 指を上/左)。
    /// 見切れていなければ nil。**全幅フリングで戻すと既定経路(scrollFrame 無し)では
    /// 逆側へ飛び越して往復振動になり maxSwipes を使い切る**(実測:
    /// RN 横カルーセルで "after 10 scroll(s)")。量が分かっている局面なので距離で寄せる
    static func clipRecoveryJump(for element: ElementInfo, viewport: FTRect,
                                 finger back: FTSwipeDirection) -> Double? {
        let f = element.frame
        let pad = 24.0   // 縁ぴったりで止めない(クランプ座標の既知の罠を避ける)
        let magnitude: Double
        switch back {
        case .up:    magnitude = (f.y + f.height) - (viewport.y + viewport.height)
        case .down:  magnitude = viewport.y - f.y
        case .left:  magnitude = (f.x + f.width) - (viewport.x + viewport.width)
        case .right: magnitude = viewport.x - f.x
        }
        guard magnitude > 0 else { return nil }
        let signed = (back == .up || back == .left) ? 1.0 : -1.0
        return signed * (magnitude + pad)
    }

    /// 始点が `area` の中ほどに来る側の半分(`dragGesture` は指の来る側の縁の近くから始めるので、指が上/左(jump > 0)なら
    /// 手前の半分、下/右なら奥の半分)。運べる量は半分の中に収まる分まで。半分でドラッグを撃てないなら nil
    static func middleStartArea(_ area: FTRect, jump: Double, vertical: Bool) -> FTRect? {
        let half = (vertical ? area.height : area.width) / 2
        guard ScrollGeometry.canDrag(extent: half) else { return nil }
        let offset = jump > 0 ? 0 : half
        return vertical
            ? FTRect(x: area.x, y: area.y + offset, width: area.width, height: half)
            : FTRect(x: area.x + offset, y: area.y, width: half, height: area.height)
    }

    /// 要素が容器の外へ、**探索の軸と直交する向きにだけ**外れているか(横の棚の窓の外のカードを縦の払いで戻そうとする形)。
    /// 容器の軸の送りでしか動かせないので、直交する払い(縦の一覧を上へ送る)は救済にならず外側の一覧を動かすだけ。
    /// 中心が軸の向きでは容器の内、直交する向きで外のときだけ true(軸の向きにも外なら従来どおり戻す)
    static func isOutsideAcrossSwipeAxis(_ element: ElementInfo, container: FTRect, searching finger: FTSwipeDirection) -> Bool {
        let f = element.frame
        let outsideX = f.centerX < container.x || f.centerX > container.x + container.width
        let outsideY = f.centerY < container.y || f.centerY > container.y + container.height
        switch finger {
        case .up, .down: return outsideX && !outsideY
        case .left, .right: return outsideY && !outsideX
        }
    }

    /// 要素の枠と容器の窓の交わりの、探索の軸と直交する向きの幅が 0 以下か(縦の探索なら横方向。窓の外で何も描かれない = 見えている幅 0)。
    /// 中心が窓の外でも枠の一部が窓に掛かっていれば見えている = 断らない(`acrossAxisLeftoverRefusal` の引き金は
    /// `isOutsideAcrossSwipeAxis` かつこれ。送らない判断の `isOutsideAcrossSwipeAxis` 単独とは別)
    static func hasNoVisibleWidthAcrossSwipeAxis(_ element: ElementInfo, container: FTRect, searching finger: FTSwipeDirection) -> Bool {
        let f = element.frame
        switch finger {
        case .up, .down: return min(f.x + f.width, container.x + container.width) - max(f.x, container.x) <= 0
        case .left, .right: return min(f.y + f.height, container.y + container.height) - max(f.y, container.y) <= 0
        }
    }

    /// 要素の中心が容器の窓の外へ**探索の軸の向きに**外れ、枠が軸の向きで窓と交わらない(見えている長さ 0)か。
    /// 救済の送りの後もこれなら、窓の外は描かれない = 人には押せない(例: 送っても動かない横の棚の左の外のカード)。
    /// 中心だけ外で枠が窓に掛かっている対象は見えている = false
    static func hasNoVisibleLengthAlongSwipeAxis(_ element: ElementInfo, container: FTRect, searching finger: FTSwipeDirection) -> Bool {
        let f = element.frame
        switch finger {
        case .up, .down:
            guard f.centerY < container.y || f.centerY > container.y + container.height else { return false }
            return min(f.y + f.height, container.y + container.height) - max(f.y, container.y) <= 0
        case .left, .right:
            guard f.centerX < container.x || f.centerX > container.x + container.width else { return false }
            return min(f.x + f.width, container.x + container.width) - max(f.x, container.x) <= 0
        }
    }

    static func recoveryDirection(for element: ElementInfo, container: FTRect,
                                  searching finger: FTSwipeDirection) -> FTSwipeDirection {
        let frame = element.frame
        switch finger {
        case .up, .down:
            if frame.centerY < container.y { return .down }
            if frame.centerY > container.y + container.height { return .up }
        case .left, .right:
            if frame.centerX < container.x { return .right }
            if frame.centerX > container.x + container.width { return .left }
        }
        // 中心は中でも縁で見切れている: 見切れた縁の側へ戻す(OI-161 ②。探索方向のままだと、探索の進む側の縁で
        // 見切れた行は寄せの1本で行き過ぎて反対の縁で見切れ、探索方向の払いでさらに遠ざかって飛び越した)
        return TapTargetGeometry.clippedEdgeRecoveryDirection(for: frame, container: container,
                                                              vertical: finger == .up || finger == .down) ?? finger
    }
}

extension ScrollRecoveryGeometry {
    /// 容器の外に居る要素を可視域へ戻すのに必要な移動量(`hintDrag` の jump 規約 = 正なら指を上へ)。
    /// 収まっている/測れないときは nil。
    ///
    /// **全画面スワイプで戻してはいけない**(実測): ずれは 100pt 程度なのに1回が
    /// 約1ページ動くので**行き過ぎて反対側へ出る** → 次の周で逆向き → 往復して収束しない。
    /// 8並列で採った失敗 13 件は**全部**が救済を撃ち切ったうえで(tap 4.0s → 約8.0s)、
    /// `#row_30` は容器 230..692 の**上** y=116〜174 に戻っていた。
    /// WebView のヒント跳躍と同じく**距離を測ってその分だけ**動かす
    static func recoveryJump(for element: ElementInfo, container: FTRect) -> Double? {
        if let near = TapTargetGeometry.nearEdgeJump(for: element, container: container) { return near }  // 縁のすぐ外は最小量
        // 着地目標は容器の 40% 位置(offscreenJump と同じ規約 = 端に寄せず中央寄りへ置く)
        let delta = element.frame.centerY - (container.y + container.height * 0.4)
        return abs(delta) > 1 ? delta : nil
    }
}

extension ScrollGeometry {
    /// 軸の長さ `extent` の領域で `dragGesture` がドラッグを作れるか(両端の余白を除いた可動域が撃つ距離の下限を超える)
    static func canDrag(extent: Double) -> Bool {
        extent - extent * dragGestureMarginRatio * 2 > minimumDragDistance
    }
}
