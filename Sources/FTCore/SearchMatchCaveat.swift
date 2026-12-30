// SearchMatchCaveat.swift
// 送りの探索で見つけた要素が、書き手の指した物と違いうる形(番号のずれ・一覧の外の隣)。合否は変えず注記で言う(StepExecutor+ScrollSearch)

import Foundation

enum SearchMatchCaveat {

    /// `start` = 探索の最初の読み。送った後に見つけた回だけ呼ぶ
    static func notes(locator: FlowLocator?, target: ElementInfo, start: SnapshotResponse?, now: SnapshotResponse,
                      finger: FTSwipeDirection, hasScrollFrame: Bool, swiped: Bool) -> Set<StepNote> {
        guard let locator else { return [] }
        var notes: Set<StepNote> = []
        if swiped, let start, ordinalShifted(locator, from: start, to: now) { notes.insert(.ordinalShiftedByScroll) }
        if !hasScrollFrame, leftTheList(locator, target: target, in: now, finger: finger) { notes.insert(.relativeLeftTheList) }
        return notes
    }

    /// 番号を書いた節の1番目が、最初の読みと別の要素(型・id・ラベル)に替わった。名前の無い要素どうしは見分けられないので言わない
    static func ordinalShifted(_ locator: FlowLocator, from start: SnapshotResponse, to now: SnapshotResponse) -> Bool {
        guard locator.index != nil, locator.relative?.isEmpty ?? true else { return false }
        var first = locator
        first.index = 0
        guard let before = LocatorResolver.match(first, in: start), let after = LocatorResolver.match(first, in: now) else { return false }
        func named(_ e: ElementInfo) -> Bool { !(e.identifier ?? "").isEmpty || !(e.label ?? "").isEmpty }
        return named(before) && named(after)
            && (before.type, before.identifier ?? "", before.label ?? "") != (after.type, after.identifier ?? "", after.label ?? "")
    }

    /// 送る軸に沿う相対(縦の探索の `:below` / `:above`)で、基準は「その向きへまだ送れる」と申告した一覧の中・相手はその外。
    /// 申告の無い木(iOS)では言わない(一覧の端に居るのか分からない)。
    /// 貼り付く見出しは一覧の子でなく兄弟で並ぶ木がある(Flutter)ので、基準の一覧は `listBeside` でも引く
    static func leftTheList(_ locator: FlowLocator, target: ElementInfo, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> Bool {
        let along: FlowDirection
        switch finger {
        case .up: along = .below
        case .down: along = .above
        case .left: along = .right
        case .right: along = .left
        }
        guard let steps = locator.relative, steps.last?.direction == along else { return false }
        var base = locator
        base.relative = nil
        guard let anchor = LocatorResolver.match(base, in: snapshot) else { return false }
        let ancestors = LocatorResolver.keptAncestors(of: anchor, in: snapshot.elements) ?? TapTargetGeometry.ancestors(of: anchor, in: snapshot.elements)
        let enclosing = ancestors.first { $0.scrollable == true }
        guard let list = enclosing ?? listBeside(anchor, in: snapshot.elements), let actions = list.scrollActions,
              !ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: finger) else { return false }
        // 見出しどうし(どちらも同じ一覧の兄弟)は一覧の外へ出ていない。基準が一覧の子の回は緩めない(行の下の浮いたボタンは外の物)
        if enclosing == nil, listBeside(target, in: snapshot.elements)?.ref == list.ref { return false }
        return !LocatorResolver.scopeDescendants(of: list, in: snapshot.elements).contains { $0.ref == target.ref }
    }

    /// 木の親が同じで、枠が `element` を丸ごと含むスクロール領域(複数なら最も小さいもの)。木に出した祖先(`keptDepth`)で親を
    /// 確かめられない木では言わない。上に浮いたボタンも同じ形になる(注記の文は「一覧の中か上」と言う)
    static func listBeside(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard element.scrollable != true, let own = LocatorResolver.keptAncestors(of: element, in: elements) else { return nil }
        return elements.filter {
            guard $0.scrollable == true, $0.ref != element.ref, TapTargetGeometry.contains($0.frame, element.frame),
                  let theirs = LocatorResolver.keptAncestors(of: $0, in: elements) else { return false }
            return theirs.first?.ref == own.first?.ref
        }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
}
