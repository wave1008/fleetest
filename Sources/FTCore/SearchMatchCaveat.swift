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
    /// 申告の無い木(iOS)では言わない(一覧の端に居るのか分からない)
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
        guard let list = ancestors.first(where: { $0.scrollable == true }), let actions = list.scrollActions,
              !ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: finger) else { return false }
        return !LocatorResolver.scopeDescendants(of: list, in: snapshot.elements).contains { $0.ref == target.ref }
    }
}
