// 枠なしの既定の払いが何も動かさなかったとき、画面で唯一のその軸の scroll 容器の中で払い直す口の判定。
// 探索(`StepExecutor.search`)と端送り(`sendToEdge`)が共有する(別々に判定を持たない)

import Foundation

enum ContainerRedirect {
    /// 払い直す先の容器(無ければ nil)。条件: まだ払い直していない・中身が1度も動いていない(動いた後なら、下の `target` の末尾の2条件)・枠の指定が無い・関所を外した探索でない・
    /// キーボードが出ていない・払う軸に動かせる容器(入力欄と、払うと値が変わる部品を除く)がちょうど1つ、または1本の入れ子の鎖(最も内側)。
    /// 並んだ別の一覧は当てずっぽうに選ばない(別の一覧を動かす)
    static func target(in snapshot: SnapshotResponse, step: FlowStep, vertical: Bool, alreadyTried: Bool, contentEverMoved: Bool,
                       finger: FTSwipeDirection, liftedModal: Bool, isAndroid: Bool = false) -> ElementInfo? {
        // 動いた後の払い直しは、容器がちょうど1つのときだけ(入れ子の外側が末尾まで動いた後に、中の別の一覧を続けて送らない)
        guard let found = candidate(in: snapshot, step: step, vertical: vertical, alreadyTried: alreadyTried,
                                    liftedModal: liftedModal, onlySole: contentEverMoved, isAndroid: isAndroid) else { return nil }
        if startsOutsideOpenSurface(found.frame, in: snapshot, finger: finger, vertical: vertical, isAndroid: isAndroid) { return nil }
        // 動いた後に止まった探索は、既定の払いの始点が容器の外にあり、容器がその向きへまだ送れると申告しているときだけ
        // (キーボードを閉じる前後の1本目だけ一覧の中を払い、以後は既定の始点が低い一覧の外へ戻る横向きの画面。払い直さないと上端と読んで
        // 在る要素の notExist を通す)
        guard contentEverMoved else { return found }
        // 送れる向きの申告が無い iOS は、探索の既定の始点が外れたことで決める(始点が中にある一覧も端で同じ本数を払っている)。
        // 軸の証拠は、払う軸に子が2段以上あり、別の軸に動くと言えないこと(グリッドは行も列もあり `showsAxis` では縦と言えない)
        if !isAndroid, found.scrollActions == nil {
            return searchStartMissed(found.frame, screen: snapshot.screen, finger: finger)
                && ContainerGeometry.spreadsDirectChildren(of: found, in: snapshot.elements, vertical: vertical)
                && !ContainerGeometry.runsOtherAxis(found, in: snapshot.elements, vertical: vertical) ? found : nil
        }
        // 軸の証拠も求める(申告が汎用の forward だけのページャの中を縦に払うと、項目を押しうる)
        return edgeStartMissed(found.frame, screen: snapshot.screen) && declaresItCanMove(found, finger: finger)
            && ContainerGeometry.showsAxis(found, in: snapshot.elements, vertical: vertical) ? found : nil
    }

    /// 開いた面(引き出し・メニュー・島の形のダイアログ)があり、`area` の中の払いの始点が面の外の幕に乗りうるか(乗ると面を閉じる)。
    /// 容器の中の払い直しと、Web ページの縁からの払い直し(`WebPageLane`)が共有する
    static func startsOutsideOpenSurface(_ area: FTRect, in snapshot: SnapshotResponse, finger: FTSwipeDirection, vertical: Bool,
                                         isAndroid: Bool) -> Bool {
        guard !isAndroid else { return false }
        if let panel = SheetScrim.openPanelRegion(in: snapshot, finger: finger), !TapTargetGeometry.contains(panel, area) { return true }
        // 開いた OS のメニューも同じ(容器の枠はメニューの見た目より下まで続く)
        if PopupMenuSwipe.rows(in: snapshot) != nil { return true }
        // 島の形(CMP のダイアログ)も同じ。画面いっぱいの入れ物の中で払い直すと始点が島の外に出る
        if vertical, snapshot.screen.height > snapshot.screen.width, let island = SheetScrim.contentIsland(in: snapshot),
           island.containsClosed(x: snapshot.screen.x + snapshot.screen.width / 2, y: snapshot.screen.y + snapshot.screen.height / 2),
           !TapTargetGeometry.contains(island, area) { return true }
        return vertical && SheetScrim.edgeMenuItems(in: snapshot) != nil
    }

    /// iOS の探索の既定の払い(枠なし)が容器の外から始まるか。始点は横向きなら払う軸の `BridgeAPI.defaultSwipeMarginRatio`、
    /// 縦向きなら画面の中心(ブリッジの `landscapeDefaultSwipe` / `swipeUp()` と同じ)
    static func searchStartMissed(_ container: FTRect, screen: FTRect, finger: FTSwipeDirection) -> Bool {
        guard screen.width > screen.height else { return edgeStartMissed(container, screen: screen) }
        let near = BridgeAPI.defaultSwipeMarginRatio
        let x: Double, y: Double
        switch finger {
        case .up: (x, y) = (0.5, min(1 - near, max(near, 1 - BridgeAPI.bottomChromeClearance / screen.height)))
        case .down: (x, y) = (0.5, near)
        case .left: (x, y) = (1 - near, 0.5)
        case .right: (x, y) = (near, 0.5)
        }
        let px = screen.x + screen.width * x, py = screen.y + screen.height * y
        return !(px >= container.x && px < container.x + container.width && py >= container.y && py < container.y + container.height)
    }

    /// 払い直しの始点が浮いている押せる要素の上なら、払いを横へ平行にずらす(ボタンが指を取り、一覧が動かない)。浮いている =
    /// 容器の外に属する、または同じ点に系譜の違う要素(下を通る行)が重なる(CMP の iOS はボタンも行も同じ容器の子に平らに並ぶ)。
    /// ずらす先はその要素の両脇の広い方の真ん中。どちらにも余地が無い・別の浮いた要素に当たるなら元のまま
    static func clearingFloatingPressable(_ path: FTSwipePath, container: ElementInfo, in snapshot: SnapshotResponse,
                                          vertical: Bool, reach: Double) -> FTSwipePath {
        guard let area = ScrollGeometry.intersection(container.frame, snapshot.screen) else { return path }
        let own = TapTargetGeometry.lineage(of: container, in: snapshot.elements)
            .union(LocatorResolver.descendants(of: container, in: snapshot.elements).map(\.ref))
        let ancestors = TapTargetGeometry.lineage(of: container, in: snapshot.elements)
            .subtracting(LocatorResolver.descendants(of: container, in: snapshot.elements).map(\.ref))
        func over(_ cross: Double) -> ElementInfo? {
            let here = snapshot.elements.filter {
                !ancestors.contains($0.ref) && $0.frame.containsClosed(x: vertical ? cross : path.fromX, y: vertical ? path.fromY : cross)
            }
            // 下を通る行も同じ条件に当たる(ボタンと互いに重なる)= 小さい方が浮いている物
            return here.filter { candidate in
                guard AmbiguousMatch.isPressable(candidate) else { return false }
                if !own.contains(candidate.ref) { return true }
                let lineage = TapTargetGeometry.lineage(of: candidate, in: snapshot.elements)
                return here.contains { !lineage.contains($0.ref) }
            }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        }
        guard let cover = over(vertical ? path.fromX : path.fromY) else { return path }
        let (low, high) = vertical ? (area.x, area.x + area.width) : (area.y, area.y + area.height)
        let (from, to) = vertical ? (cover.frame.x, cover.frame.x + cover.frame.width)
            : (cover.frame.y, cover.frame.y + cover.frame.height)
        let sides = [(low, from), (to, high)].filter { $0.1 - $0.0 > reach * 2 }.sorted { $0.1 - $0.0 > $1.1 - $1.0 }
        guard let cross = sides.map({ ($0.0 + $0.1) / 2 }).first(where: { over($0) == nil }) else { return path }
        var moved = path
        if vertical { moved.fromX = cross; moved.toX = cross } else { moved.fromY = cross; moved.toY = cross }
        return moved
    }

    /// 縦の払い直しの始点を、一覧の中ほどの見えている行へ移した軌跡(終点はそのまま)。移す材料が無ければ nil。
    /// XCUITest の Compose の木は一覧の枠を画面全体(0,0 874x402)と申告し、上の固定領域を枠で除けないので、縁の近くの始点が見出しに落ちる。
    /// 移すのは **枠が画面の端から端まで・始点に文字のある行が無い・中ほどには文字のある行がある** ときだけ
    /// (文字の無い行は、窓の外へ出て id と枠だけ残った行のことがある)。手前に何が居るかは言わない
    static func startingOnVisibleRow(_ path: FTSwipePath, container: ElementInfo, in snapshot: SnapshotResponse) -> FTSwipePath? {
        let screen = snapshot.screen, f = container.frame, t = SnapshotDedupe.frameTolerance
        guard path.fromX == path.toX, f.y <= screen.y + t, f.y + f.height >= screen.y + screen.height - t else { return nil }
        let inside = LocatorResolver.descendants(of: container, in: snapshot.elements)
        func rowShown(_ y: Double) -> Bool {
            inside.contains {
                AmbiguousMatch.isPressable($0) && !($0.label ?? "").isEmpty && $0.frame.containsClosed(x: path.fromX, y: y)
            }
        }
        let middle = screen.y + screen.height / 2
        guard (path.toY - path.fromY) * (path.toY - middle) > 0, abs(path.toY - middle) >= ScrollGeometry.minimumDragDistance,
              !rowShown(path.fromY), rowShown(middle) else { return nil }
        var moved = path
        moved.fromY = middle
        return moved
    }

    private static func candidate(in snapshot: SnapshotResponse, step: FlowStep, vertical: Bool, alreadyTried: Bool,
                                  liftedModal: Bool, onlySole: Bool, isAndroid: Bool) -> ElementInfo? {
        guard !alreadyTried, !liftedModal, step.scrollFrame == nil, step.scrollFrameRect == nil,
              !KeyboardWait.isShown(snapshot) else { return nil }
        let containers = ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical)
            .filter { !TypeReadback.isTextInput($0) && !changesValueWhenSwiped($0) }
        if containers.count == 1 { return containers[0] }
        if onlySole { return nil }
        if containers.isEmpty { return isAndroid ? onlyWebView(in: snapshot) : nil }
        return innermostOfChain(containers, in: snapshot, vertical: vertical)
    }

    /// ホイール・スライダーは scrollable を申告するが、払うと一覧が送られずに値が変わる
    static func changesValueWhenSwiped(_ element: ElementInfo) -> Bool {
        ["pickerwheel", "slider"].contains(element.type.lowercased())
    }

    /// 送れる申告の無い WebView が画面にちょうど1つならそれ(Android の WebView はページが送れても申告しないことがある)
    private static func onlyWebView(in snapshot: SnapshotResponse) -> ElementInfo? {
        let found = snapshot.elements.filter {
            $0.type.lowercased() == "webview" && $0.scrollable != true && $0.frame.width > 0 && $0.frame.height > 0
                && ScrollGeometry.intersection($0.frame, snapshot.screen) != nil
        }
        return found.count == 1 ? found[0] : nil
    }

    /// 別の軸の容器を除いた残りが、木の上で1本の入れ子(どの2つも祖先と子孫)なら最も内側
    private static func innermostOfChain(_ containers: [ElementInfo], in snapshot: SnapshotResponse,
                                         vertical: Bool) -> ElementInfo? {
        let sameAxis = containers.filter {
            $0.scrollAxis != (vertical ? "horizontal" : "vertical")
                && !ContainerGeometry.runsOtherAxis($0, in: snapshot.elements, vertical: vertical)
        }
        let ordered = sameAxis.compactMap { container in
            snapshot.elements.firstIndex { $0.ref == container.ref }
        }.sorted()
        for (outer, inner) in zip(ordered, ordered.dropFirst()) {
            let depth = snapshot.elements[outer].depth
            guard snapshot.elements[(outer + 1)...inner].allSatisfy({ $0.depth > depth }) else { return nil }
        }
        return ordered.last.map { snapshot.elements[$0] }
    }

    /// 端送りの既定の払い(ブリッジのストロークは画面の中心から)が、唯一の容器の外から始まるか。中なら払い直しは同じ所を払うだけ
    static func edgeStartMissed(_ container: FTRect, screen: FTRect) -> Bool {
        let x = screen.x + screen.width / 2, y = screen.y + screen.height / 2
        return !(x >= container.x && x < container.x + container.width && y >= container.y && y < container.y + container.height)
    }

    /// 端送りの払い直しは、容器が**その向きへまだ送れると申告している**ときだけ(Android の scrollActions)。申告の無い構成(iOS)・端と申告した容器は
    /// 払い直さない = 本当に端に居る一覧の中を全力で払うと、上端では引っ張って更新が走り、値の部品(NumberPicker)なら値を回す
    static func declaresItCanMove(_ container: ElementInfo, finger: FTSwipeDirection) -> Bool {
        container.scrollActions != nil && !ScrollActionAvailability.atEdge(scrollActions: container.scrollActions, forSwipe: finger)
    }

    /// 端送りの払い直しを掛けてよいか。`viaAccessibilityScroll` = 枠つきの払いが in-app のアクセシビリティの scroll で送られる(inapp-boost の
    /// 自前描画)。枠なしの払いは画面の中心を含む外側の要素が受理だけして動かさないことがあり(iPad の CMP・ページャの中の一覧。枠つきは動いた)、
    /// 始点が容器の中でも払い直す意味がある。この送りは端でも引っ張って更新にならないので、まだ送れるという申告も要らない。
    /// ただし動ける縦(横)の容器が別の枠で入れ子なら掛けない(既に端に居る外側への端送りが、中の別の一覧を動かす)
    static func edgeRedirectAllowed(_ container: ElementInfo, screen: FTRect, finger: FTSwipeDirection,
                                    viaAccessibilityScroll: Bool, in snapshot: SnapshotResponse, vertical: Bool) -> Bool {
        (viaAccessibilityScroll && isOnlyArea(container, in: snapshot, vertical: vertical)) || (edgeStartMissed(container.frame, screen: screen) && declaresItCanMove(container, finger: finger))
    }

    /// 払い直しの途中の、今の木での払い直し先(`previous` と同じ容器と言えなければ nil = 呼び手は前の枠のまま・端は未確認と言う)。
    /// 唯一の領域があればそれ(両方に #id があればその一致で決め、片方でも無ければ型と横切る側の位置・幅が同じときだけ)。無ければ(別の領域が見える・WebView・キーボード)、
    /// 同じ #id の容器がちょうど1つのときだけ。#id の無い容器は、横切る側の位置と幅が同じで払う軸の縁の片方が動いていない
    /// (縮むヘッダ・下のバーは片側の縁だけを動かす)#id の無い同じ型の容器がちょうど1つのときだけ
    static func sameAreaNow(as previous: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, vertical: Bool,
                            finger: FTSwipeDirection) -> ElementInfo? {
        var unaimed = step
        unaimed.scrollFrameRect = nil
        let id = previous.identifier.flatMap { $0.isEmpty ? nil : $0 }
        let t = SnapshotDedupe.frameTolerance, old = previous.frame
        func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= t }
        func sameLane(_ e: ElementInfo) -> Bool {
            e.type == previous.type && (vertical
                ? same(e.frame.x, old.x) && same(e.frame.width, old.width)
                : same(e.frame.y, old.y) && same(e.frame.height, old.height))
        }
        if let only = target(in: snapshot, step: unaimed, vertical: vertical, alreadyTried: false, contentEverMoved: false,
                             finger: finger, liftedModal: false),
           isOnlyArea(only, in: snapshot, vertical: vertical),
           id == nil || (only.identifier ?? "").isEmpty ? sameLane(only) : only.identifier == id {
            return only
        }
        let matches = ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical).filter {
            if let id { return $0.identifier == id }
            let f = $0.frame
            guard ($0.identifier ?? "").isEmpty, sameLane($0) else { return false }
            return vertical
                ? same(f.y, old.y) || same(f.y + f.height, old.y + old.height)
                : same(f.x, old.x) || same(f.x + f.width, old.x + old.width)
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// その軸の容器が全部この容器と同じ枠か(同じ枠の重なりは1つの領域)。WebView の画面は送りの担い手が替わりうるので false
    static func isOnlyArea(_ container: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool) -> Bool {
        guard !snapshot.elements.contains(where: { $0.type.lowercased() == "webview" }) else { return false }
        let t = SnapshotDedupe.frameTolerance, f = container.frame
        return ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical).allSatisfy {
            abs($0.frame.x - f.x) <= t && abs($0.frame.y - f.y) <= t
                && abs($0.frame.width - f.width) <= t && abs($0.frame.height - f.height) <= t
        }
    }

    /// 払い直しで動いたときに残す注記(探索と端送りで同じ言い方)
    static func note(vertical: Bool) -> String {
        "the default swipe was not moving the list, so the swipes were sent inside the only (or, when nested, the innermost)"
            + " \(vertical ? "vertically" : "horizontally") scrollable area on screen instead (pass scrollFrame: to do this from the first swipe)"
    }
}
