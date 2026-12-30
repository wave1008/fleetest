// ページの真ん中からの払いが何も動かさなかったのに、ページ自身が「まだその向きへ送れる」と答えているときの、払い直しの置き場。
// 指で運ぶ札・手書きの欄・地図のように、払いを自分で受け取る部品(`touch-action: none`・`preventDefault`)が真ん中にあるとこうなる。
// 人が余白から送り直すのと同じに、ページの左右の縁から払う。根拠はページの答えだけ = 答えの無い経路(iOS の xcuitest モード)では払い直さない

import Foundation

/// 払う前にブラウザのページへ聞いた答え(`AppDriver.webPageEdge`)。`atEdge` = 払っても動く物が無い(上端では引っ張って再読み込みになる)。
/// `canMoveAside` = 動くのは画面の中央に無い枠だけ(端送りは動かせるが、中央の払いはページを引っ張る = 探索はその枠の中だけを払う)
/// `canMoveInside` = 画面の中央を含むページの中の枠がただ1つで、その枠自身が動く(枠を名指しした端送りだけが見分ける。ほかは `canMove` と同じ)
/// `canMoveOutside` = その1つの枠はもう動かず、動くのは外側のページだけ(枠を名指しした端送りでは端。ほかは `canMove` と同じ)
/// `pageAtEnd` = 末尾へ送る回で、送れるページがもう末尾に居る(探索の失敗文だけが使う)
public enum WebPageEdgeAnswer: String, Sendable, Equatable {
    case canMove = "can-move", canMoveInside = "can-move-inside", canMoveAside = "can-move-aside", canMoveOutside = "can-move-outside"
    case atEdge = "at-edge", pageAtEnd = "page-at-end"
}

/// ページの答えと、答えの相手を木と突き合わせる材料
public struct WebPageEdgeReply: Sendable, Equatable {
    /// nil = 言い切れない
    public let answer: WebPageEdgeAnswer?
    /// `canMoveInside` / `canMoveOutside` が言う枠(1つ)・`canMoveAside` の動く枠の全部。見えている部分(px。原点はページの表示域の左上)
    public let areas: [FTRect]
    /// 動いているページが止まるのを待った秒
    public let motionSeconds: Double
    public init(answer: WebPageEdgeAnswer?, areas: [FTRect] = [], motionSeconds: Double = 0) {
        self.answer = answer; self.areas = areas; self.motionSeconds = motionSeconds
    }
}

enum WebPageLane {
    /// 動いているページが止まるのを待つ秒の、1ステップの合計。払いの惰性が収まる長さ。尽きたら待たずに最後の答えを使う(自分で動き続けるページ)
    static let motionLimitSeconds: Double = 2

    /// ページが答えた枠が、木の `named` と同じ物か。木は `webView` の枠の中心、ページは表示域の中心で枠を選ぶので、ずれると別の枠になる。
    /// ツールバーの開閉でページと画面の原点がずれるので、位置は「同じ大きさで並ぶ隣の枠と間違えない」半分未満のずれまで許し、大きさで見る
    static func isSameArea(_ reported: FTRect, as named: ElementInfo?, in snapshot: SnapshotResponse) -> Bool {
        guard let named, let page = snapshot.elements.first(where: { $0.type.lowercased() == "webview" }) else { return false }
        let onScreen = FTRect(x: page.frame.x + reported.x, y: page.frame.y + reported.y, width: reported.width, height: reported.height)
        func alike(_ a: (at: Double, size: Double), _ b: (at: Double, size: Double)) -> Bool {
            let small = min(a.size, b.size)
            return small > 0 && small / max(a.size, b.size) >= ScrollRegionMatch.minimumOverlap
                && abs((a.at + a.size / 2) - (b.at + b.size / 2)) < small / 2
        }
        return alike((onScreen.x, onScreen.width), (named.frame.x, named.frame.width))
            && alike((onScreen.y, onScreen.height), (named.frame.y, named.frame.height))
    }

    enum AsideArea: Equatable {
        /// この枠(画面で切ったもの)の中を払う
        case swipe(FTRect)
        /// どの枠を払うか決められない = どこを払ってもページを引っ張りうる。中身 = 候補の指し方(書ける物だけ)
        case undecided([String])
    }

    /// `canMoveAside` と答えたページで、上へ探す払い(指は下)を置く枠。ページの言う枠と同じ物を木から採り、既定の始点が乗る枠(いちばん内側)、
    /// 無ければただ1つの枠、それも無ければ「まだ送れる」と申告するただ1つの枠。申告は古いことがあるので、ページが動くと言った枠では要らない。
    /// 1つも合わない回は、既定の始点が乗り「まだ送れる」と申告する枠だけ(合わない枠を申告なしで払うと、先頭の枠からページを引っ張る)
    static func areaAside(_ reported: [FTRect], in snapshot: SnapshotResponse) -> AsideArea {
        guard let page = snapshot.elements.first(where: { $0.type.lowercased() == "webview" }) else { return .undecided([]) }
        let areas: [(element: ElementInfo, shown: FTRect)] = LocatorResolver.descendants(of: page, in: snapshot.elements)
            .filter { $0.scrollable == true && !TypeReadback.isTextInput($0) }
            .compactMap { area in ScrollGeometry.intersection(area.frame, snapshot.screen).map { (area, $0) } }
        var moving: [(element: ElementInfo, shown: FTRect)] = []
        for area in areas where reported.contains(where: { isSameArea($0, as: area.element, in: snapshot) })
            && !moving.contains(where: { ContainerGeometry.sameFrame($0.shown, area.shown) }) { moving.append(area) }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .down, intent: .search, screen: snapshot.screen)
        func atStart(_ area: (element: ElementInfo, shown: FTRect)) -> Bool { area.shown.containsClosed(x: start.x, y: start.y) }
        func declares(_ area: (element: ElementInfo, shown: FTRect)) -> Bool { ContainerRedirect.declaresItCanMove(area.element, finger: .down) }
        let declared = moving.filter(declares)
        let chosen = moving.isEmpty ? areas.last { atStart($0) && declares($0) }
            : moving.last(where: atStart) ?? (moving.count == 1 ? moving[0] : declared.count == 1 ? declared[0] : nil)
        if let chosen { return .swipe(chosen.shown) }
        var names: [String] = []
        for area in moving.isEmpty ? areas : moving {
            guard let name = ScrollFrameCandidates.selector(matching: area.shown, in: snapshot), !names.contains(name) else { continue }
            names.append(name)
        }
        return .undecided(names)
    }

    /// 動く枠があるのに払わなかった理由。`noRoom` = 枠は1つに決まったが、小さすぎて中を払えない。偽 = どの枠か決められない
    struct HeldAreas: Equatable {
        var names: [String]
        var noRoom = false
    }

    /// 動く枠を払えないまま終わった探索の結果。対象を探し切っていない = `searchStoppedWithoutLooking`(notExist・select の空要素を緑にしない)
    static func heldByAreas(_ result: ScrollSearchResult, held: HeldAreas, step: FlowStep) -> ScrollSearchResult {
        guard !result.found, result.appGone == nil, result.appLeftForeground == nil, result.immediateRefusal == nil,
              !result.scrollFrameMissing, !result.screenResized else { return result }
        var stopped = result
        stopped.pageAreasHeld = true
        stopped.stoppedAtDeclaredTop = false
        let listed = held.names.isEmpty ? "" : " (\(held.names.prefix(4).joined(separator: ", "))\(held.names.count > 4 ? ", …" : ""))"
        let why = held.noRoom ? "the scroll area inside it that still can\(listed) leaves no room for a swipe"
            : "nothing tells which scroll area inside it to swipe\(listed)"
        let remedy = ScrollFrameRemedy(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .down)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — "
            + (result.swipes == 0 ? "no swipe was sent" : "the search stopped after scroll \(result.swipes)")
            + ": the web page itself cannot scroll further this way, so swiping it would reload it, and \(why); what is above was not searched"
            + FailureTextLayout.remedyLine(held.noRoom
                ? "Bring more of that area into view (close the keyboard, or whatever covers it), then search again."
                : "To search inside one of them, \(remedy.naming(held.names.first ?? "the area")).")
        return stopped
    }

    /// 直前の1本がページの中の一覧だけを送り、画面の外の対象も一緒に動いた = 対象はその一覧の中に居る。その一覧の枠(画面で切ったもの)。
    /// 対象が動いていなければ一覧の外に居る = ページ自身を送るのが正しいので nil。
    /// 一覧の上下の縁がページの内側で動いていないこと = ページは動いていない(縁が2つともページの端に掛かる一覧では言えない)。
    /// Chrome の木は a11y のままで `web` が立たないので、`tookByInnerArea` は使えない
    static func innerAreaCarryingTarget(step: FlowStep, before: SnapshotResponse, after: SnapshotResponse) -> FTRect? {
        guard let old = ScrollHintJump.offscreenTarget(step: step, in: before), let new = ScrollHintJump.offscreenTarget(step: step, in: after),
              abs(old.frame.y - new.frame.y) > 1 else { return nil }
        func areas(_ snapshot: SnapshotResponse) -> [(frame: FTRect, rows: Set<String>)] {
            let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
            guard pages.count == 1, let page = pages.first?.frame else { return [] }
            return LocatorResolver.descendants(of: pages[0], in: snapshot.elements).filter {
                $0.scrollable == true && ($0.frame.y > page.y + 1 || $0.frame.y + $0.frame.height < page.y + page.height - 1)
            }.map { area in
                (area.frame, Set(LocatorResolver.descendants(of: area, in: snapshot.elements).map {
                    "\($0.type)|\($0.identifier ?? "")|\($0.label ?? "")|\(Int(saturating: $0.frame.y))"
                }))
            }
        }
        let was = areas(before)
        let moved = areas(after).filter { now in was.contains { ContainerGeometry.sameFrame($0.frame, now.frame) && $0.rows != now.rows } }.map(\.frame)
            // 本文に合わせて自分で送られる目次(貼り付いた列)は、対象を運んだ一覧ではない = 対象が横に並ぶ枠だけ
            .filter { new.frame.centerX >= $0.x && new.frame.centerX <= $0.x + $0.width }
        guard let inner = moved.min(by: { $0.width * $0.height < $1.width * $1.height }),
              moved.allSatisfy({ TapTargetGeometry.frameContains($0, inner) }) else { return nil }
        return ScrollGeometry.intersection(inner, after.screen)
    }

    /// 枠なしの縦の払いの相手が画面のただ1つのページか = ページへ聞いてよい場面。画面の中心がページの中にあり、
    /// 木が中心の容器と言うものがページ自身かその中身のとき(ページの前に出たブラウザの一覧を送る回は聞かない)
    static func swipesThePage(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse) -> Bool {
        guard finger == .up || finger == .down, step.scrollFrame == nil, step.scrollFrameRect == nil else { return false }
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = pages.first,
              page.frame.containsClosed(x: snapshot.screen.centerX, y: snapshot.screen.centerY) else { return false }
        guard let container = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true) else { return true }
        return container.ref == page.ref || LocatorResolver.descendants(of: page, in: snapshot.elements).contains { $0.ref == container.ref }
    }

    /// 名指しの枠が、ページへの問い合わせ(`canMoveInside`)が見る枠と同じ物と言えるか: 画面のただ1つのページの中の枠で、ページの中心を含み、
    /// 中心を含む枠がほかに無い。答えの相手を取り違えると、端に居る枠の中を払って外側のページを動かす
    static func namesTheOnlyInnerArea(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse) -> Bool {
        guard finger == .up || finger == .down, step.scrollFrame != nil || step.scrollFrameRect != nil,
              let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true) else { return false }
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = pages.first, area.ref != page.ref else { return false }
        let atCentre = LocatorResolver.descendants(of: page, in: snapshot.elements).filter {
            $0.scrollable == true && $0.frame.containsClosed(x: page.frame.centerX, y: page.frame.centerY)
        }
        return atCentre.count == 1 && atCentre[0].ref == area.ref
    }

    /// 名指しの枠が、画面のただ1つのページの中の、ページの中心に掛からない枠か(`canMoveAside` の答えと突き合わせてよい)
    static func namesAnAreaAsideTheCentre(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse) -> Bool {
        guard finger == .up || finger == .down, step.scrollFrame != nil || step.scrollFrameRect != nil,
              let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true) else { return false }
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = pages.first else { return false }
        return !area.frame.containsClosed(x: page.frame.centerX, y: page.frame.centerY)
            && LocatorResolver.descendants(of: page, in: snapshot.elements).contains { $0.ref == area.ref }
    }

    /// ページの中の、`finger` へまだ送れると申告する枠の指し方(木の順・重複なし)。送った後に画面の外へ出た枠も数えるので、始めの木も渡す
    static func innerAreas(movingToward finger: FTSwipeDirection, in snapshots: [SnapshotResponse]) -> [String] {
        var names: [String] = []
        for snapshot in snapshots {
            guard let page = snapshot.elements.first(where: { $0.type.lowercased() == "webview" }) else { continue }
            for area in LocatorResolver.descendants(of: page, in: snapshot.elements)
            where area.scrollable == true && ContainerRedirect.declaresItCanMove(area, finger: finger) {
                guard let name = ScrollFrameCandidates.selector(matching: area.frame, in: snapshot), !names.contains(name) else { continue }
                names.append(name)
            }
        }
        return names
    }

    /// 探索の途中でツールが立てた枠(飛び越し・払い直し)がページの中なら、立てる前の `base`(枠なし)を返す = ページを相手にした規則が、
    /// 枠を立てた後も効く。利用者が指した枠は `base` が無いので素通し。ページの外の一覧へ立てた枠ではページのことを聞かない
    static func unframed(_ step: FlowStep, base: FlowStep?, in snapshot: SnapshotResponse) -> FlowStep {
        guard let base, let area = step.scrollFrameRect else { return step }
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        return pages.count == 1 && TapTargetGeometry.frameContains(pages[0].frame, area) ? base : step
    }

    /// 枠なしの既定の縦の払いが、相手のページの外から始まるときのページの枠(画面で切ったもの)。Android だけ(呼び手が見る)。
    /// 終点は見ない: 指は始点で掴んだページに届き続け、終点が外でも送れる(ページの中へ縮めると1本の距離が減り、本数が足りなくなる)。
    /// ページを包む送れる容器がある画面は、外側が動きうるので替えない。**指を下へ払う回は、ページが上へまだ送れると分かるときだけ**
    /// (先頭のページの中を払うと引っ張って再読み込みになる。バーに落ちる既定の払いは何も起こさない)
    static func pageMissedByDefaultStart(step: FlowStep, finger: FTSwipeDirection, intent: FTSwipeIntent, in snapshot: SnapshotResponse,
                                         pageReportIsStale: () -> Bool) -> FTRect? {
        guard intent != .edge, swipesThePage(step: step, finger: finger, in: snapshot),
              let page = snapshot.elements.first(where: { $0.type.lowercased() == "webview" }),
              !defaultStartIsInsidePage(in: snapshot, finger: finger, intent: intent, isAndroid: true),
              DeclaredScrollEdge.enclosingScrollables(of: page, step: step, in: snapshot).isEmpty,
              finger == .up || ContainerRedirect.declaresItCanMove(page, finger: finger) || pageReportIsStale() else { return nil }
        return ScrollGeometry.intersection(page.frame, snapshot.screen)
    }

    /// 枠なしの既定の払いの始点が、画面のただ1つのページの中か
    static func defaultStartIsInsidePage(in snapshot: SnapshotResponse, finger: FTSwipeDirection, intent: FTSwipeIntent, isAndroid: Bool) -> Bool {
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1 else { return false }
        guard isAndroid else { return !ContainerRedirect.searchStartMissed(pages[0].frame, screen: snapshot.screen, finger: finger) }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        return pages[0].frame.containsClosed(x: start.x, y: start.y)
    }

    /// 縁からの距離(pt)。ページの左右の余白(多くは 16 CSS px)の中に収まる値。
    /// Android の戻るの帯(24dp 〜)に掛かるが、帯が取るのは横の払いだけ
    static let insetPt = 8.0

    /// 払い直しの経路(左の縁・右の縁の順)。無ければ空。縦の払いだけ・枠の指定が無い・キーボードが出ていない・
    /// 画面の中心を覆う WebView が1つで、それが `finger` の向きへまだ送れると答えているとき。
    /// 前面の面を外して背面を送っている探索(`liftedModal`)と、開いた面の外から始まる払いは払い直さない(`ContainerRedirect` と同じ)。
    /// `needsAnswer: false` = 答えの無い経路(iOS は `webView` に申告を写さない)でも下へ探す回は払う(「もう送れない」と答えたら払わない。上へは、先頭で引っ張って再読み込みになる)
    static func paths(in snapshot: SnapshotResponse, step: FlowStep, finger: FTSwipeDirection, pointScale: Double,
                      isAndroid: Bool, liftedModal: Bool, needsAnswer: Bool = true) -> [FTSwipePath] {
        guard finger == .up || finger == .down, !liftedModal, step.scrollFrame == nil, step.scrollFrameRect == nil,
              !KeyboardWait.isShown(snapshot) else { return [] }
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = pages.first,
              ContainerRedirect.declaresItCanMove(page, finger: finger) || (!needsAnswer && finger == .up && page.scrollActions == nil),
              !ContainerRedirect.edgeStartMissed(page.frame, screen: snapshot.screen),
              !ContainerRedirect.startsOutsideOpenSurface(page.frame, in: snapshot, finger: finger, vertical: true, isAndroid: isAndroid),
              let area = ScrollGeometry.intersection(page.frame, snapshot.screen) else { return [] }
        let inset = insetPt * pointScale
        guard area.width > inset * 4 else { return [] }
        let low = area.y + area.height * 0.25, high = area.y + area.height * 0.75
        let (from, to) = finger == .up ? (high, low) : (low, high)
        return [area.x + inset, area.x + area.width - inset].map { FTSwipePath(fromX: $0, fromY: from, toX: $0, toY: to) }
    }

    /// ページを短く寄せるドラッグを置く余白(左の縁。`right` = 右の縁)。`area` がページの幅いっぱいで、縦もページの中に収まるときだけ
    /// (内側の枠や、同じ幅のバナーの WebView を中に持つネイティブの一覧を送る手には使わない)。
    /// 真ん中から引くと、写真の比較・地図のような部品が指を取り、ページは動かず部品の値が変わる
    static func margin(of area: FTRect, in snapshot: SnapshotResponse, pointScale: Double, right: Bool) -> FTRect? {
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = ScrollGeometry.intersection(pages[0].frame, snapshot.screen),
              abs(area.x - page.x) < 1, abs(area.width - page.width) < 1,
              area.y > page.y - 1, area.y + area.height < page.y + page.height + 1 else { return nil }
        let width = insetPt * 2 * pointScale
        guard area.width > width * 2 else { return nil }
        return FTRect(x: right ? area.x + area.width - width : area.x, y: area.y, width: width, height: area.height)
    }

    /// 払いが、ページの内側の送れる枠(長い一覧など)の中身だけを動かしたか。枠の外の、両方の読みに居る物が1つも動いていないこと
    /// (文字だけ変わる物はある: 一覧の読み足しで件数の表示が増える)。
    /// 人は枠の外を払ってページを送り直す。探索は本数を使い切ってからこれを見る = 枠の中の対象を先に探し切る
    static func tookByInnerArea(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        func place(_ e: ElementInfo) -> String { "\(Int(saturating: e.frame.x)),\(Int(saturating: e.frame.y))" }
        func name(_ e: ElementInfo) -> String { "\(e.type)|" + (e.identifier.flatMap { $0.isEmpty ? nil : "#" + $0 } ?? e.label ?? "") }
        func parts(_ snapshot: SnapshotResponse) -> (areas: Set<String>, inside: Set<String>, outside: [String: [String]])? {
            let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
            guard pages.count == 1, let page = pages.first else { return nil }
            let web = LocatorResolver.descendants(of: page, in: snapshot.elements).filter { $0.web == true }
            let areas = web.filter { $0.scrollable == true }
            let inside = Set(areas.flatMap { LocatorResolver.descendants(of: $0, in: snapshot.elements).map(\.ref) })
            return (Set(areas.map { name($0) + place($0) }), Set(web.filter { inside.contains($0.ref) }.map { name($0) + place($0) }),
                    Dictionary(grouping: web.filter { !inside.contains($0.ref) && $0.scrollable != true }, by: name).mapValues { $0.map(place) })
        }
        guard let old = parts(before), let new = parts(after) else { return false }
        let shared = old.outside.keys.filter { new.outside[$0] != nil }
        return !old.areas.isEmpty && old.areas == new.areas && !shared.isEmpty && old.inside != new.inside
            && shared.allSatisfy { old.outside[$0] == new.outside[$0] }
    }

    static let innerNote = "the swipes only scrolled a list inside the page, so the page was then swiped from its edge"
        + " — to scroll the page past that list from the start, move to something after it first, or name the area with scrollFrame:"

    static let note = "a swipe from the middle of the page moved nothing although the page can still scroll"
        + " (a part there takes the finger itself), so the page was swiped from its edge instead"

    /// 既定の払いがページの外から始まった回。部品が指を取ったとは言えない
    static let noteStartOutside = "the default swipe starts outside the page and moved nothing although the page can still scroll,"
        + " so the page was swiped from its edge instead"
}
