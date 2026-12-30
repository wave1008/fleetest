import Foundation

/// 空打ち(スクロール探索終端の極小ドラッグ)の始点・終点の幾何判定。
public enum EmptyDragGeometry {
    /// 始点と終点が**同じ押せる要素(操作可能型)の中**に収まるか。Compose はそれをクリックとして受け、
    /// 全幅の行の中で始まって終わる空打ちが行を押す(隠れるバーの画面で、失敗文が「何も押していない」と言う裏で行が押された)。
    /// 押せるかは木の型(`BridgeSnapshotThinning.operableTypes`)だけで言う = 木に現れない押せる要素は見分けられない
    /// (その場合は false = 従来どおり撃つ)。スクロール容器(`scrollable == true`)はスクロールとして受けるので数えない。
    /// **探索の軸に沿ってタッチの遊び以上(`alongAxisMinTravel`)動く空打ちは数えない** —— 容器がスクロールとして取りクリックにならない
    /// (E2EX-CMP のホームで実測: 10〜60pt は行の中で離してもスクロール)。撃たないと容器が次の1タッチを吸い、直後のタップが黙って空振りした
    /// (E2EX-CMP の xcuitest: `tap("#nav_dialogs", scroll: .down)` の縦 22pt の空打ちを止めて遷移しなかった)
    /// **対象(`target`)自身が押せて、終点がその外なら、対象より手前の要素だけを数える** —— 押し始めは対象が受けるので、裏の要素の
    /// クリックにはならない。数えると、画面より狭いシートの行(iPad)は裏の全幅の行・暗幕が両端を含むので空打ちが毎回止まり、
    /// 直後のタップが慣性に吸われて ✅ のまま押せていなかった(E2EY-CMP の xcuitest・iPad Pro 13 で 5/6)
    public static func endsInSamePressable(from: (x: Double, y: Double), to: (x: Double, y: Double), of target: ElementInfo?,
                                           vertical: Bool, alongAxisMinTravel: Double, in elements: [ElementInfo], screen: FTRect) -> Bool {
        guard abs(vertical ? to.y - from.y : to.x - from.x) < alongAxisMinTravel else { return false }
        func isPressable(_ element: ElementInfo) -> Bool {
            BridgeSnapshotThinning.operableTypes.contains(element.type) && element.scrollable != true
        }
        let receiver = target.flatMap { target in
            isPressable(target) && target.frame.containsClosed(x: from.x, y: from.y)
                && !target.frame.containsClosed(x: to.x, y: to.y) ? target : nil
        }
        // 対象が押し始めを受けない形(receiver なし)では、暗幕がクリックを受けうるので残す
        let candidates = receiver == nil ? elements : withoutSheetScrim(elements, screen: screen, keeping: target)
        return candidates.contains { element in
            isPressable(element)
                && (receiver.map { PaintOrder.drawnAbove(element, $0) } ?? true)
                && element.frame.containsClosed(x: from.x, y: from.y)
                && element.frame.containsClosed(x: to.x, y: to.y)
        }
    }
}

extension EmptyDragGeometry {
    /// シートの暗幕(形B = 画面全体・木の順で最後)はシートの中の要素の後ろにある。手前と数えると空打ちが省かれ、慣性の残る一覧がタップを吸う
    private static func withoutSheetScrim(_ elements: [ElementInfo], screen: FTRect, keeping target: ElementInfo?) -> [ElementInfo] {
        guard let scrim = SheetScrim.find(in: elements, screen: screen), scrim.ref != target?.ref else { return elements }
        return elements.filter { $0.ref != scrim.ref }
    }

    /// スクロール探索終端の空打ちドラッグを (x,y) に打ってよいか。打たない条件は2つ
    /// (どちらも「空打ちが別の UI に渡って画面が変わる」実害の再発防止):
    /// 1. 対象より手前の要素が点を取る(タブバー等。FrontElementAtPoint.pointIsTakenByFrontElement)
    /// 2. 点が**画面下端の帯**にある。タブバーの実ヒット域は a11y frame の下(ホームインジケータ域
    ///    =画面下端)まで伸びるのに、その帯は a11y 上は空白で 1 が効かない
    ///    (実測: タブ frame 下端 840・画面高 874 で、帯内 y=841.8 への空打ちで
    ///    #tab_home が反応しホームへ遷移。E2E-iOS 07/16 の間欠フレークの根因)
    static func emptyDragIsSafe(x: Double, y: Double, of element: ElementInfo,
                                in elements: [ElementInfo], screen: FTRect) -> Bool {
        let candidates = withoutSheetScrim(elements, screen: screen, keeping: element)
        if FrontElementAtPoint.pointIsTakenByFrontElement(x: x, y: y, of: element, in: candidates) { return false }
        if y >= screen.y + screen.height - ScrollGeometry.bottomUncoveredBand { return false }
        return true
    }

    /// 空打ちの後の対象の移動が、空打ち自身では起こせない「探索の向きへの流れ続け」か。境目は**空打ちの探索軸上の移動距離**
    /// (中身は指に最大 1:1 でしか付いてこない。実測の自身の送りは 32pt の空打ちで 22pt = タッチの遊びで目減りする)。
    /// 逆向きの移動(引っ張りが解けて戻った)は数えない。`finger` は探索の払いの指の向き(中身は指と同じ向きへ動く)。
    /// **探索軸と直交して抜いた空打ちでは常に false** —— 移動距離が 0 になり、触れるまでの慣性の残りまで拾う(その形の赤は
    /// 観測していない。観測したのは横へ抜けない全幅の行だけ)。
    /// **整定の2周以上で動き続けていたことも要る**(`movingPolls`)—— 慣性の流れ続けは減速しながら何周も動く
    /// (442→427→420→415→414)が、バーが隠れる・ヘッダが縮む段差は最初の1周で跳んで止まる(525→358→358)
    static func keptFlowingAfterEmptyDrag(before: FTRect, after: FTRect, movingPolls: Int,
                                          dragFrom: (x: Double, y: Double), dragTo: (x: Double, y: Double),
                                          finger: FTSwipeDirection) -> Bool {
        let flowed: Double
        let travel: Double
        switch finger {
        case .up: flowed = before.y - after.y; travel = abs(dragTo.y - dragFrom.y)
        case .down: flowed = after.y - before.y; travel = abs(dragTo.y - dragFrom.y)
        case .left: flowed = before.x - after.x; travel = abs(dragTo.x - dragFrom.x)
        case .right: flowed = after.x - before.x; travel = abs(dragTo.x - dragFrom.x)
        }
        return movingPolls >= 2 && travel > 0 && flowed > travel
    }

    /// 空打ちが外へ抜けるべき部品。押せない対象(ボタンの中の文字)は、それを載せた最も近い押せる部品 —— 文字の枠の外で離しても
    /// ボタンの中ならクリックが成立する(E2EY-CMP の行を払って出した「削除」の文字: 終点がボタンの中で、行が消えた)
    static func pressableToLeave(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo {
        guard !BridgeSnapshotThinning.operableTypes.contains(element.type), element.clickable != true else { return element }
        return TapTargetGeometry.ancestors(of: element, in: elements).first {
            BridgeSnapshotThinning.operableTypes.contains($0.type) && $0.scrollable != true
                && $0.frame.containsClosed(x: element.frame.centerX, y: element.frame.centerY)
        } ?? element
    }

    /// 横に引くと値が変わる部品の型。ここから横の空打ちを始めると、探しただけで値が切り替わる
    static let horizontalDragValueTypes: Set<String> = ["switch", "toggle", "slider"]

    /// 横の抜きがこの距離(pt)以上なら、始点を抜ける側の縁へ寄せて `sidewaysShortTravelPt` にする。始点が行の中心のままだと行の幅の半分を
    /// 横へ引くことになり、縦の一覧を載せた横のページャがページを替える(E2EY-CMP の画面・iOS の横向き・幅 750pt の行 = 379pt)。
    /// 木に横のページャは出ないので、有無では分けられない。同じ画面で離す位置を変えて測った値: 8pt は行が押された・12 / 26pt はページも
    /// 行も動かない・46pt はページが動き始めた
    static let sidewaysTravelThatTurnsPagesPt: Double = 46
    static let sidewaysShortTravelPt: Double = 26

    /// 横に抜く空打ちの始点(`sidewaysTravelThatTurnsPagesPt` の doc)。寄せた先が値の部品・手前の要素の上、または両端が別の押せる要素に
    /// 収まるなら元の始点のまま
    private static func nearExitStart(of element: ElementInfo, x: Double, y: Double, end: (x: Double, y: Double),
                                      in elements: [ElementInfo], screen: FTRect) -> (x: Double, y: Double) {
        guard abs(end.x - x) >= sidewaysTravelThatTurnsPagesPt else { return (x, y) }
        let start = (x: end.x + (end.x > x ? -1 : 1) * sidewaysShortTravelPt, y: y)
        let onValueControl = elements.contains {
            horizontalDragValueTypes.contains($0.type) && $0.frame.containsClosed(x: start.x, y: y)
        }
        guard !onValueControl, element.frame.containsClosed(x: start.x, y: y),
              emptyDragIsSafe(x: start.x, y: y, of: element, in: elements, screen: screen),
              !endsInSamePressable(from: start, to: end, of: element, vertical: true,
                                   alongAxisMinTravel: emptyDragMinAlongAxisTravelPt, in: elements, screen: screen)
        else { return (x, y) }
        return start
    }

    /// 空打ちの始点と終点。普段は (x,y) から `emptyDragEnd` へ(長い横の抜きは始点を縁へ寄せる = `nearExitStart`)。
    /// **横の空打ちの始点が値の部品の上なら、部品の外へ始点を移す**
    /// (右 → 左の順。抜く距離は同じ。始点の安全は `emptyDragIsSafe`。両端が同じ押せる要素の中に入る形 = 部品を囲む押せる行は除く)。
    /// 移せなければ探索の指の向きの縦に抜く
    /// (縦は横向きの部品の値を変えず、遊びを超えるのでクリックにもならない)。撃てる形が無ければ nil
    static func emptyDragStroke(of element: ElementInfo, x: Double, y: Double, searching direction: String?,
                                in elements: [ElementInfo], screen: FTRect)
        -> (from: (x: Double, y: Double), to: (x: Double, y: Double))? {
        guard let end = emptyDragEnd(of: element, x: x, y: y, searching: direction, screen: screen) else { return nil }
        func controls(at px: Double, _ py: Double) -> [ElementInfo] {
            elements.filter { horizontalDragValueTypes.contains($0.type) && $0.frame.containsClosed(x: px, y: py) }
        }
        let under = controls(at: x, y)
        if end.y == y, under.isEmpty { return (nearExitStart(of: element, x: x, y: y, end: end, in: elements, screen: screen), end) }
        guard end.y == y else { return ((x, y), end) }
        let travel = abs(end.x - x)
        let right = (under.map { $0.frame.x + $0.frame.width }.max() ?? x) + 4
        let left = (under.map(\.frame.x).min() ?? x) - 4
        for (start, stop) in [(right, right + travel), (left, left - travel)]
        where min(start, stop) >= screen.x + 1 && max(start, stop) <= screen.x + screen.width - 1
            && controls(at: start, y).isEmpty
            && emptyDragIsSafe(x: start, y: y, of: element, in: elements, screen: screen)
            && !endsInSamePressable(from: (start, y), to: (stop, y), of: element, vertical: true,
                                    alongAxisMinTravel: emptyDragMinAlongAxisTravelPt, in: elements, screen: screen) {
            return ((start, y), (stop, y))
        }
        guard let endY = emptyDragEndY(of: element, screen: screen, finger: direction),
              let toY = alongAxisEmptyDragEndY(from: y, preferred: endY, screen: screen) else { return nil }
        return ((x, y), (x, toY))
    }

    /// 空打ちドラッグの終点。**対象の矩形の外へ横に抜ける**のが要件。
    /// Compose iOS は「離した点が要素の中」ならクリックとして成立させるので、**スクロールに取られない向き(横)では**
    /// 中に留まる限り**距離では消せない**(実測: 2pt / 24pt / 120pt、0.05s / 0.30s のどれでも
    /// `scrollTo("#row_40")` だけで `selected=row_40` が入った = 読み取り専用のはずの
    /// コマンドがアプリの状態を書き換える)。矩形の外で離せばクリックは取り消される。
    /// **縦に抜いてはいけない**: 容器がスクロールとして消費して内容が動き、直後に
    /// 「今ここにある」を確かめる assertion が壊れる(実測: E2E-CMP/ios-inapp-boost の S0020 が 0/3)。
    /// **止めるという選択肢も無い**: 完全に外すと肩代わりが効かず S0080 が CMP/ios で落ちる。
    /// **横に抜けられないときは nil**(呼び手 `emptyDragEnd` が縦の抜きへ落とす)。矩形が画面幅いっぱいだと
    /// 左右どちらへも出られない —— そこで**開始点をそのまま返すと**、始点と終点が同じ 0.30 秒のプレスは
    /// タップそのもので、この doc が禁じている「矩形の中で離す」をそのまま実装してしまう。
    /// 実機(iPhone 実機・SmartNews)の全幅セルで `ft_scroll_to` が**記事を開く**形で 2/2 再現。
    /// 撃つのは Compose / Flutter と判定できたときだけ(`shouldEmptyDrag`。不明なら撃たない)。
    /// 撃った場合の代償は**アプリの状態が変わって戻せない**(読み取り専用のはずの scrollTo が書き込む)
    /// 空打ちの抜き先。**探索の軸と直交する向きへ抜く** —— 横の探索(ページャ・カルーセル)で横へ抜くと、
    /// 横の容器にとってはページ送りのジェスチャそのもので、送り終わる前のページを掴んで前のページへ戻す
    /// (E2EX-Flutter のページャ: 探索が見つけた直後に前のページへ戻り、次の解決で消えた。
    /// FT_EMPTY_DRAG=off で 2/2 緑)。縦の探索(と向きの無い呼び手)は従来どおり横へ抜く
    static func emptyDragEnd(of element: ElementInfo, x: Double, y: Double, searching direction: String?,
                             screen: FTRect) -> (x: Double, y: Double)? {
        if direction == FTSwipeDirection.left.rawValue || direction == FTSwipeDirection.right.rawValue {
            return emptyDragEndY(of: element, screen: screen).map { (x, $0) }
        }
        if let toX = emptyDragEndX(of: element, from: x, screen: screen) { return (toX, y) }
        // **横に抜けられない全幅の行は縦に抜く**(探索の指の向きを先に・向きが無ければ画面の中心へ寄る向き)。撃たないと容器が
        // 次の1タッチを吸ったままで、直後のタップが黙って空振りする(E2EX-CMP のホーム = 全幅の ListItem: tap が緑のまま遷移せず次で赤)。
        // 縦の抜きは容器がスクロールとして消費して中身が半行ぶん動くが、呼び手は撃った後に整定を待って解決し直す
        // ので座標は追いつく。**探索と逆の向きへ抜かない** —— 指の向きで変わる画面(隠れるバー)が元へ戻る
        // (E2EY-Flutter: 流れ続けて中心より上で止まった行への2回目の空打ちが指を下へ動かし、バーが現れた。144 周で 2 回)
        guard let endY = emptyDragEndY(of: element, screen: screen, finger: direction) else { return nil }
        return alongAxisEmptyDragEndY(from: y, preferred: endY, screen: screen).map { (x, $0) }
    }

    /// 探索の軸に沿って抜く空打ちの最短の移動(pt)。**軸に沿う抜きでクリックを取り消しているのは「矩形の外で離すこと」ではなく
    /// 「タッチの遊びを超えてスクロールに取られること」**(E2EX-CMP のホーム・XCUITest で実測: 行の中心から上へ 5pt はクリック・
    /// 10〜60pt は行の中で離しても外で離してもスクロール)。押す点が下端の帯で頭打ちになると矩形の 4pt 外でも 5〜7pt しか動かず、
    /// 上の行を押して遷移した。値は既知のタッチの遊びの大きい方(Flutter `kTouchSlop` 18 / Compose iOS `CUPERTINO_TOUCH_SLOP` 10。
    /// どちらも iOS では pt)+ 他の抜き先と同じ余白 4pt
    static let emptyDragMinAlongAxisTravelPt: Double = 22

    /// 空打ちの探索の軸(`emptyDragEnd` と同じ読み: 指が左右なら横・それ以外は縦)
    static func emptyDragSearchVertical(_ step: FlowStep) -> Bool {
        step.direction != FTSwipeDirection.left.rawValue && step.direction != FTSwipeDirection.right.rawValue
    }

    /// 軸に沿う抜き先を、押す点から `emptyDragMinAlongAxisTravelPt` 以上離す(普段の抜き = 行の中心から矩形の外までは約 32pt で
    /// そのまま)。延ばした先が画面の外か下端の帯なら逆向きに同じだけ動かし、それも無理なら nil(撃たない)
    static func alongAxisEmptyDragEndY(from y: Double, preferred: Double, screen: FTRect) -> Double? {
        let minTravel = emptyDragMinAlongAxisTravelPt
        if abs(preferred - y) >= minTravel { return preferred }
        let top = screen.y + 1
        let bottom = screen.y + screen.height - ScrollGeometry.bottomUncoveredBand - 1
        let direction: Double = preferred < y ? -1 : 1
        for candidate in [y + direction * minTravel, y - direction * minTravel] where candidate >= top && candidate <= bottom {
            return candidate
        }
        return nil
    }

    /// 横の探索で使う縦の抜き先(`emptyDragEndX` の縦版。矩形のすぐ外で離す = クリックとして成立させない)。
    /// 下端の a11y 空白帯には降ろさない
    /// `finger` = 探索の指の向き(縦のとき)。その側に余地があれば先に採る
    static func emptyDragEndY(of element: ElementInfo, screen: FTRect, finger: String? = nil) -> Double? {
        let below = element.frame.y + element.frame.height + 4
        let above = element.frame.y - 4
        let belowOK = below <= screen.y + screen.height - ScrollGeometry.bottomUncoveredBand - 1
        let aboveOK = above >= screen.y + 1
        if finger == FTSwipeDirection.up.rawValue, aboveOK { return above }
        if finger == FTSwipeDirection.down.rawValue, belowOK { return below }
        // 向きが無ければ画面の中心へ寄る向きを先に採る(中身が動くなら対象が画面から出ない側へ)
        let lowerHalf = element.frame.centerY > screen.y + screen.height / 2
        if lowerHalf { return aboveOK ? above : (belowOK ? below : nil) }
        return belowOK ? below : (aboveOK ? above : nil)
    }

    static func emptyDragEndX(of element: ElementInfo, from x: Double, screen: FTRect) -> Double? {
        let right = element.frame.x + element.frame.width + 4
        if right <= screen.x + screen.width - 1 { return right }
        let left = element.frame.x - 4
        return left >= screen.x + 1 ? left : nil
    }
}
