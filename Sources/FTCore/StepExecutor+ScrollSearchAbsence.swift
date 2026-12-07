// StepExecutor+ScrollSearchAbsence.swift
// 探索の失敗文の「同じ軸に容器が複数」の案内・notExist(scroll:) の「確かめていない」文・軸に合う候補の列挙
// (StepExecutor+ScrollSearch.swift から分けた = 行数の上限)

import Foundation

extension StepExecutor {
    /// 探索方向に合う、書けるセレクタを持つスクロール容器を木から1つ選ぶ
    /// (`scrollFrame` 未指定の失敗文で名指しするため。`ScrollSearchResult.
    /// directionMatchedScrollFrameCandidate` の doc)。**向きは容器自身の縦横比から推定する**——
    /// scrollable 申告に方向情報は無いため。横スワイプで探しているのに縦長の全画面リストを
    /// 勧めても意味が無い(逆も同じ)。名指しできない(id もラベルも無い)候補は除く
    static func directionMatchedScrollFrameCandidate(in snapshot: SnapshotResponse,
                                                     vertical: Bool) -> String? {
        directionMatchedScrollFrameCandidates(in: snapshot, vertical: vertical).first
    }

    /// `directionMatchedScrollFrameCandidate` が採る条件に合う**全部**(木の順)。同じ軸の容器が複数ある画面の案内が、先頭を決め打ちせず並べるために使う
    static func directionMatchedScrollFrameCandidates(in snapshot: SnapshotResponse,
                                                      vertical: Bool) -> [String] {
        let candidates = ScrollFrameCandidates.candidates(in: snapshot)
        let matched = candidates.filter { candidate in
            guard candidate.selector != nil else { return false }
            // **申告した軸が縦横比に勝つ**: 横向きの低い縦の一覧(2282x411)は縦横比では横の容器に見え、勧められずに終わっていた
            let actions = snapshot.elements.first { $0.ref == candidate.ref }?.scrollActions
            if ScrollActionsAxis.declares(actions, vertical: vertical) { return true }
            if ScrollActionsAxis.declaresOnlyOtherAxis(actions, vertical: vertical) { return false }
            // 向きを申告しない容器は中の子の並びが縦横比に勝つ(横向きの低い縦の一覧が横長に見える)
            if let element = snapshot.elements.first(where: { $0.ref == candidate.ref }),
               let flow = ContainerGeometry.directChildrenFlow(of: element, in: snapshot.elements) {
                return vertical ? flow == .alongY : flow == .alongX
            }
            return vertical ? candidate.visible.height >= candidate.visible.width
                            : candidate.visible.width > candidate.visible.height
        }.compactMap(\.selector)
        if !matched.isEmpty { return matched }
        // 縦横比でも並びでも決まらない容器しか残らないとき(横向きの低い縦の一覧が1つだけ)は、探索の軸で動かせる唯一の容器を勧める
        guard let only = ContainerGeometry.uniqueScrollContainer(in: snapshot, vertical: vertical) else { return [] }
        let onlyKey = ScrollGeometry.intersection(only.frame, snapshot.screen).map(ScrollFrameCandidates.frameKey)
        return candidates.first { $0.ref == only.ref || ScrollFrameCandidates.frameKey($0.visible) == onlyKey }?.selector.map { [$0] } ?? []
    }

    /// notExist(scroll:) が「無い」を結論できなかった文(`ScrollSearchVerdict.absenceUnverified`)。文頭は「不在を確かめていない」。
    /// 探索の失敗文(`scrollSearchFailureMessage`)に、終わり方ごとの事実を足す(上限・動かなかった・端に着いた等は失敗文の本体が言う)
    func absenceUnverifiedMessage(_ step: FlowStep, _ result: ScrollSearchResult,
                                  _ kind: ScrollSearchVerdict.AbsenceUnverified) -> String {
        var message = scrollSearchFailureMessage(step, result, headlineOverride: ScrollSearchVerdict.absenceUnverifiedHeadline)
        let lead = " — the search did not cover the content, so the element may still be there; nothing here shows it is absent"
        switch kind {
        case .screenResized, .otherScrollAreas:
            message += lead
        }
        return message
    }

    static let declaredTopAbsenceFact = "absence was taken from the scroll declaration alone: no swipe was sent because the scroll area reports it is already at its top"

    /// notExist(scroll:) が緑で終わるが「払った範囲だけで確かめた」と言う注記(`ScrollSearchVerdict.absenceCaveats`)。事実だけを言う
    static func absenceCaveatNote(_ caveats: [ScrollSearchVerdict.AbsenceCaveat]) -> String? {
        guard !caveats.isEmpty else { return nil }
        // 申告の上端で止めた回は払っていない = 「払った範囲」「maxSwipes を上げろ」と言わない(上げても払わない)。他の印と並ばない(`absenceCaveats`)
        if caveats.contains(.declaredTop) { return Self.declaredTopAbsenceFact }
        let facts = caveats.map { caveat -> String in
            switch caveat {
            case .swipeLimit: return "the search used up its swipe limit without reaching the end of the scroll area"
            case .contentSkipped:
                return "the content was replaced between some reads with no element in common, so part of it may have been scrolled past without being read"
            case .neverMoved:
                return "no swipe moved anything although the tree reports a scroll area on this axis (the content may fit,"
                    + " or the swipes may have missed a pager or carousel)"
            case .declaredTop: return Self.declaredTopAbsenceFact  // 上で先に返す(他の印と並ばない)
            }
        }
        return "absence was verified only over the part that was swiped: " + facts.joined(separator: "; ")
            + " — to verify up to the end, raise maxSwipes or name the scroll area with scrollFrame:"
    }

    /// 枠なしの探索の終わりに、同じ軸に動かせる容器の数・送った容器・候補を結果へ載せる(`ScrollSearchVerdict.sameAxisAreaCount`)。
    /// 名指しの探索は載せない
    func recordSameAxisAreas(_ result: inout ScrollSearchResult, step: FlowStep, snapshot: SnapshotResponse,
                             vertical: Bool, swept: FTRect?) {
        // 探索の始めに控えた幕と同じ照合(`androidCoverGone` と割れない)。控えが無ければ id なしの照合 = 全面の押せる要素の有無
        let scrimID: String? = if case .scrim(_, let identifier, _)? = androidCoverAtSearchStart { identifier } else { nil }
        result.scrimStillOnScreen = ScrollSearchVerdict.scrimPresent(identifier: scrimID, in: snapshot)
        if vertical { result.horizontalShelves = Self.horizontalOverflowingShelves(in: snapshot) }
        guard step.scrollFrame == nil, step.scrollFrameRect == nil else { return }
        // 候補(`ScrollFrameCandidates`)に居る容器だけ数える = キーボードの部品を数えない除外を二重に持たない
        let keys = Set(ScrollFrameCandidates.candidates(in: snapshot).map { ScrollFrameCandidates.frameKey($0.visible) })
        // 入力欄(UITextView は UIScrollView)は送る対象の一覧ではない = 数えない(複数行の欄がある画面を「容器が複数」と読まない)
        // 別の軸にしか動かない容器も数えない(`runsOtherAxis` = 申告・中身の広さ・直下の子の並び)。`scrollContainers` は並びが決まらない容器を
        // 数えるので、子が枠からはみ出す横のカルーセル(SwiftUI・RN の in-app。content 2552x56 / visible 370x56)が縦の2つ目に数えられ、
        // 端まで送り切った無い物への notExist(scroll:) が「容器が2つ」で赤になった
        let areas = ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical)
            .filter { !SnapshotRenderer.textInputTypes.contains($0.type) }
            .filter { !ContainerGeometry.runsOtherAxis($0, in: snapshot.elements, vertical: vertical) }
            .map(\.frame).filter { frame in
            ScrollGeometry.intersection(frame, snapshot.screen).map { keys.contains(ScrollFrameCandidates.frameKey($0)) } ?? false
        }
        result.sameAxisAreas = ScrollSearchVerdict.sameAxisAreaCount(containers: areas, swept: swept)
        result.sweptArea = swept
        var seen = Set<String>()
        result.sameAxisCandidates = Self.directionMatchedScrollFrameCandidates(in: snapshot, vertical: vertical)
            .filter { seen.insert($0).inserted }
    }

    /// 同じ軸に動かせる容器が複数あるときの案内。先頭の候補を決め打ちせず、送った容器と候補を並べる。
    /// 「端まで送った容器自身」の前提は容器が複数の画面では外れる = 送ったのは対象の居ない容器かもしれない。1つ以下なら nil(従来の案内)
    static func multiAreaHint(_ result: ScrollSearchResult?, takesScrollFrame: Bool, withScrollBlock: String) -> String? {
        let areas = result?.sameAxisAreas ?? 0
        // 前面のモーダルが申告された木では言わない: 数えた容器はモーダルの中の枠で、対象は裏に居る(名指して送っても届かない。閉じる案内が呼び手の文にある)
        guard areas > 1, result?.coverHint == nil else { return nil }
        let swept = result?.sweptArea.map { " The search swiped the one at \(traceRectText($0))." } ?? ""
        let candidates = result?.sameAxisCandidates ?? []
        let names = candidates.prefix(4).map { ScenarioCodeGen.literal($0) }.joined(separator: ", ")
        let named = names.isEmpty ? " (none of them has an id or label to name)" : " (declared: \(names)\(candidates.count > 4 ? ", …" : ""))"
        // 1度も動かなかった探索は「1つだけ動いた」と言わない(同じ文の「nothing moved at all」と矛盾する)
        let moved = result?.contentEverMoved == true ? "the swipes moved only one of them" : "no swipe moved any of them"
        return " \(areas) scroll areas on screen move this way and \(moved).\(swept)"
            + " The element may be in another one — name the area that holds it with "
            + (takesScrollFrame ? "scrollFrame:" : "\(withScrollBlock)(scrollFrame: …) { }") + named + "."
    }

    /// 縦の探索が「見つからない」で終わったとき、対象は縦の一覧に居ず横の棚の画面外かもしれないことを添える(探索しない失敗文の
    /// `horizontalShelfHint` と同じ文)。覆い・前面を離れた・別の軸の容器を渡した回・対象が木に居た回(headline が別)は言わない
    static func shelfSearchHint(_ result: ScrollSearchResult?, headline: String, targetStayedCovered: Bool) -> String {
        guard headline == ScrollSearchVerdict.notFoundHeadline, !targetStayedCovered, let result, !result.horizontalShelves.isEmpty,
              result.searchedVertically, result.coverHint == nil, result.startedOnScrim == nil,
              result.appLeftForeground == nil, !result.scrollFrameOtherAxis else { return "" }
        return " " + shelfHintSentence(result.horizontalShelves) + "."
    }
}
