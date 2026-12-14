import Foundation

// 見つからない操作の失敗文に足す「送れば出るかも」の案内(`scrollOffHint`)と、その前提の判定
extension StepExecutor {
    /// **中身が容器に収まっている一覧には案内しない**: 送っても新しい物は出ない(メモの空のフォルダで従っても直らない案内だった)。
    /// 送れる中身があるかは、容器の枠をはみ出す要素が木に居るか(隠れるバーの画面の一覧は上下の行が容器の縁を越える・
    /// 収まったホームの一覧は越えない)。端の行がちょうど縁で揃って次の行が木に無い形は見逃す(案内が出ないだけ)
    static func scrollOffHint(_ step: FlowStep, in snapshot: SnapshotResponse) -> String {
        guard step.direction == nil else { return "" }
        return verticalScrollOffHint(step, in: snapshot) + horizontalShelfHint(step, in: snapshot)
    }

    private static func verticalScrollOffHint(_ step: FlowStep, in snapshot: SnapshotResponse) -> String {
        guard let container = hintScrollContainer(in: snapshot),
              Self.contentOverflows(container, in: snapshot.elements) else { return "" }
        let why = "If it is off the screen or was hidden by scrolling (for example a bar that hides while the list scrolls),"
        if coveredTouchAcceptsScroll(step.action) {
            return FailureTextLayout.remedyLine(why + " add scroll: to this step (for example scroll: .down, or .up if it is above) so the list is scrolled until it appears")
        }
        // setSliderValue / setPickerValue は scroll: を持たない(待ちの範囲 = `TouchAction.interactsByTouch` = DR-44 は広げない。案内だけ足す)
        if let action = step.action, action == "setSliderValue" || action == "setPickerValue" {
            return FailureTextLayout.remedyLine(why + " this command has no scroll: argument — bring it on screen first with scrollTo() (or wrap it in withScrollDown { })")
        }
        guard let action = step.action, TouchAction.interactsByTouch(action) else { return "" }
        return FailureTextLayout.remedyLine(why + " scroll the list before this step (scrollUp() or scrollDown()) until it appears — this command has no scroll: argument")
    }

    /// 案内の前提の縦の容器: 主たる容器、無ければ縦の向きを申告した(Android の `scrollActions`)大きな容器。横向きの低い一覧
    /// (E2E-CMP の非同期表示 2604x572・画面 2856x1280)は高さの比で主たる容器から外れるが、申告で縦と分かる
    static func hintScrollContainer(in snapshot: SnapshotResponse) -> ElementInfo? {
        if let primary = TapTargetGeometry.primaryScrollContainer(in: snapshot.elements, screen: snapshot.screen) { return primary }
        let screenArea = snapshot.screen.width * snapshot.screen.height
        return snapshot.elements.filter {
            $0.scrollable == true && ScrollActionsAxis.declares($0.scrollActions, vertical: true)
                && $0.frame.width * $0.frame.height >= screenArea * TapTargetGeometry.primaryContainerMinimumAreaRatio
        }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// 待つだけの存在確認(waitForDisplay・scroll: の無い exist)が見つけられなかった木に送れる一覧があるときの案内。
    /// 待ちは送らないので、一覧の窓の外(折り返しの下)に出た対象は締め切りまで見つからない(E2E-CMP の非同期表示画面の横向きで実測)
    static func existenceScrollOffHint(_ step: FlowStep, in snapshot: SnapshotResponse?) -> String {
        guard step.direction == nil, step.locator != nil, let snapshot,
              let container = hintScrollContainer(in: snapshot),
              Self.contentOverflows(container, in: snapshot.elements) else { return "" }
        return FailureTextLayout.remedyLine("If it is in the list outside the part on screen (for example it appeared below it), waiting does not scroll"
            + " — search for it with exist(…, scroll: .down) (or .up), or bring it on screen with scrollTo() first")
    }

    /// 中身が左右の縁をまたぐ横の容器(縦の一覧の中の横の棚)があるときの案内。**対象がどの棚にあるかは言わない**
    /// (木に対象が無いので材料が無い)。候補を挙げて横へ送る形を示すだけ。判定は変えない
    private static func horizontalShelfHint(_ step: FlowStep, in snapshot: SnapshotResponse) -> String {
        guard coveredTouchAcceptsScroll(step.action) || (step.action.map(TouchAction.interactsByTouch) ?? false) else { return "" }
        let shelves = Self.horizontalOverflowingShelves(in: snapshot)
        guard !shelves.isEmpty else { return "" }
        return FailureTextLayout.remedyLine(shelfHintSentence(shelves))
    }

    /// 横の棚の案内の文(先頭の区切りなし)。縦の探索の失敗文(`scrollNotFoundMessage`)も同じ文を添える
    static func shelfHintSentence(_ shelves: [String]) -> String {
        let named = shelves.prefix(horizontalShelfHintLimit).map { ScenarioCodeGen.literal($0) }.joined(separator: ", ")
        return "It may also be in a shelf that scrolls sideways (its content runs past the left or right edge: \(named)) —"
            + " wrap the step in withScrollRight(scrollFrame: <that shelf>) { } (or withScrollLeft) to search it sideways"
    }

    /// 要素を子孫に持つ最も内側の申告スクロール容器が横の棚(`horizontalOverflowingShelves` に居る)なら、そのセレクタ。
    /// 縦の探索が対象の居る棚を名指すために使う(棚の一覧から当てずっぽうに挙げない)
    static func holdingHorizontalShelf(of element: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        guard let shelf = TapTargetGeometry.ancestors(of: element, in: snapshot.elements).first(where: { $0.scrollable == true }),
              let selector = ScrollFrameCandidates.candidates(in: snapshot).first(where: { $0.ref == shelf.ref })?.selector,
              horizontalOverflowingShelves(in: snapshot).contains(selector) else { return nil }
        return selector
    }

    /// 対象の居る棚が分かっているときの案内(挙げる棚は1つだけ)
    static func holdingShelfSentence(_ shelf: String) -> String {
        "The target sits in the shelf \(ScenarioCodeGen.literal(shelf)) beyond its visible window — wrap the step in"
            + " withScrollRight(scrollFrame: \(ScenarioCodeGen.literal(shelf))) { } (or withScrollLeft) to bring it in sideways"
    }

    /// 中身が縁をはみ出す縦の一覧(`hintScrollContainer` + `contentOverflows` = 既存の判定)と、書けるセレクタ(無ければ nil)
    static func overflowingVerticalList(in snapshot: SnapshotResponse) -> (selector: String?, ref: Int)? {
        // 左右だけを申告する容器(横のページャ)は縦の一覧と呼ばない(向きを見ずに選ぶ `hintScrollContainer` の補い)
        guard let container = hintScrollContainer(in: snapshot),
              !ScrollActionsAxis.declaresOnlyOtherAxis(container.scrollActions, vertical: true),
              contentOverflows(container, in: snapshot.elements) else { return nil }
        let selector = ScrollFrameCandidates.candidates(in: snapshot).first { $0.ref == container.ref }?.selector
        return (selector, container.ref)
    }

    /// 案内に挙げる棚の上限(画面に横の棚が並ぶ画面でも文が長くならない件数。尽きたら先頭から挙げる)
    static let horizontalShelfHintLimit = 3

    /// 書けるセレクタを持つ横の scrollable 容器のうち、子孫が左右どちらかの縁を 1 単位越えてまたぐもの(セレクタの文字列)。
    /// 向きは `directionMatchedScrollFrameCandidate` と同じ順(申告した軸 → 子の並び → 縦横比)
    static func horizontalOverflowingShelves(in snapshot: SnapshotResponse) -> [String] {
        var seen = Set<String>()
        var found: [(ref: Int, selector: String, container: ElementInfo)] = []
        for candidate in ScrollFrameCandidates.candidates(in: snapshot) {
            guard let selector = candidate.selector,
                  let container = snapshot.elements.first(where: { $0.ref == candidate.ref }) else { continue }
            let actions = container.scrollActions
            let horizontal: Bool
            if ScrollActionsAxis.declares(actions, vertical: false) { horizontal = true }
            else if ScrollActionsAxis.declaresOnlyOtherAxis(actions, vertical: false) { horizontal = false }
            else if let flow = ContainerGeometry.childrenFlow(of: container, in: snapshot.elements) { horizontal = flow == .alongX }
            else { horizontal = container.frame.width > container.frame.height }
            guard horizontal, container.frame.width > 0 else { continue }
            let left = container.frame.x, right = container.frame.x + container.frame.width
            let crosses = LocatorResolver.descendants(of: container, in: snapshot.elements).contains { e in
                guard e.frame.width > 0, e.frame.height > 0 else { return false }
                let eLeft = e.frame.x, eRight = e.frame.x + e.frame.width
                return (eLeft < left - 1 && eRight > left + 1) || (eLeft < right - 1 && eRight > right + 1)
            }
            // in-app の木は棚の子を画面の縁で切る(縁をまたぐ子が載らない)ので、容器自身が申告する内容の広さでも見る
            // (CMP 435>402・Flutter 2132>402 の実測。未申告 = nil は従来どおり子の枠だけ)
            let extentRoom = container.scrollExtent.map {
                $0.offsetX > 1 || $0.offsetX + $0.visibleWidth < $0.contentWidth - 1
            } ?? false
            if (crosses || extentRoom) && seen.insert(selector).inserted { found.append((container.ref, selector, container)) }
        }
        // 中に別の横の棚が居る容器は外す: 縁をまたぐのは内側の棚のカードで、外側は縦の一覧(横向きで幅 > 高さになり縦横比の
        // 推定で横と読まれる)かもしれない = 棚として挙げるのは内側だけ
        let refs = Set(found.map(\.ref))
        return found.filter { entry in
            !LocatorResolver.descendants(of: entry.container, in: snapshot.elements).contains { refs.contains($0.ref) }
        }.map(\.selector)
    }

    /// 容器(`container`)の上下どちらかの縁を 1pt 越えてまたぐ要素があるか(縦の一覧の送れる中身の印。容器の外に並ぶ見出しのバー等は
    /// またがないので数えない)。**縁までで切られた行も印**: Android は容器の外へはみ出す行の frame を可視の範囲へ切って返すので
    /// またぐ要素が木に出ない(実測 E2EX-Flutter Android: 容器 324..2856 の最後の行が 2844..2856 の高さ 12・他の行は 168)。
    /// 縁に接し、同じ幅の兄弟の高さの中央値の半分に満たない行を、切られた行とみなす(収まった一覧の端の行は全高なので当たらない)
    /// **容器が今動かせる向きを申告していればそれも印**(Android だけ。`scrollActions`): RN の端の行は切られても兄弟の半分以上残り、
    /// 上の形では当たらなかった(E2EY-RN の隠れるバーで実測: 送れる一覧は `[backward, forward, up, down]`・収まったホームは `[]`)。
    /// 縦の軸名(up / down)を申告したときだけ(軸の無い forward / backward だけの申告は横のページャでもありうる)。空配列・nil(iOS は送らない)は従来の枠の判定だけ
    static func contentOverflows(_ container: ElementInfo, in elements: [ElementInfo]) -> Bool {
        if ScrollActionsAxis.declares(container.scrollActions, vertical: true) { return true }
        let top = container.frame.y, bottom = container.frame.y + container.frame.height
        let overlapping = elements.filter { e in
            e.ref != container.ref && e.frame.width > 0 && e.frame.height > 0
                && e.frame.x < container.frame.x + container.frame.width && e.frame.x + e.frame.width > container.frame.x
        }
        if overlapping.contains(where: { e in
            let eTop = e.frame.y, eBottom = e.frame.y + e.frame.height
            return (eTop < top - 1 && eBottom > top + 1) || (eTop < bottom - 1 && eBottom > bottom + 1)
        }) { return true }
        // **容器の子孫なのに縁より丸ごと外に並ぶ行**(iOS の SE3 縦のホーム: 行が下端より下に置かれて木に残る。またがない・切られていない
        // ので上の形では「収まっている」と読まれ、scroll: の案内が落ちた)。子孫に限る = 容器の外に並ぶバー・フッタは数えない。
        // 収まっている容器の子孫は全部縁の内側なので当たらない(反例は ScrollOffHintOverflowTests)
        if LocatorResolver.descendants(of: container, in: elements).contains(where: { e in
            guard e.frame.width > 0, e.frame.height > 0,
                  e.frame.x < container.frame.x + container.frame.width, e.frame.x + e.frame.width > container.frame.x
            else { return false }
            return e.frame.y >= bottom - 1 || e.frame.y + e.frame.height <= top + 1
        }) { return true }
        return overlapping.contains { e in
            let eTop = e.frame.y, eBottom = e.frame.y + e.frame.height
            guard abs(eBottom - bottom) <= 1 || abs(eTop - top) <= 1,
                  eTop >= top - 1, eBottom <= bottom + 1 else { return false }
            let siblings = overlapping.filter { $0.ref != e.ref && abs($0.frame.width - e.frame.width) <= 1 && $0.frame.y >= top - 1
                && $0.frame.y + $0.frame.height <= bottom + 1 }.map { $0.frame.height }.sorted()
            guard siblings.count >= 2 else { return false }
            return e.frame.height < siblings[siblings.count / 2] * 0.5
        }
    }
}
