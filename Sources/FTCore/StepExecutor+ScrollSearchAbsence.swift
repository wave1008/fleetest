// StepExecutor+ScrollSearchAbsence.swift
// 探索の失敗文の「同じ軸に容器が複数」の案内・notExist(scroll:) の「確かめていない」文・軸に合う候補の列挙
// (StepExecutor+ScrollSearch.swift から分けた = 行数の上限)。`scrollSearchFailureMessage` もここ

import Foundation

extension StepExecutor {
    /// 探索方向に合う、書けるセレクタを持つスクロール容器を木から1つ選ぶ
    /// (`scrollFrame` 未指定の失敗文で名指しするため。`ScrollSearchResult.
    /// directionMatchedScrollFrameCandidate` の doc)。**向きは容器自身の縦横比から推定する**——
    /// scrollable 申告に方向情報は無いため。横スワイプで探しているのに縦長の全画面リストを
    /// 勧めても意味が無い(逆も同じ)。名指しできない(id もラベルも無い)候補は除く
    /// `swept` = 探索がすでに払い直した枠(唯一の容器の中の払い)。その容器は勧めない(従っても同じ中を払うだけ)
    static func directionMatchedScrollFrameCandidate(in snapshot: SnapshotResponse,
                                                     vertical: Bool, excludingSwept swept: FTRect? = nil) -> String? {
        directionMatchedScrollFrameCandidates(in: snapshot, vertical: vertical, excludingSwept: swept).first
    }

    /// 探索の経過の注記を末尾の1行へ足す。同じ回の中で同じ注記を何度も足す経路(払わずに読み直す周)があるので、すでに載っていれば足さない
    static func appendingTraceNote(_ text: String, to last: String) -> String {
        last.contains(text) ? last : last + text
    }

    /// 失敗文が `note` を括弧書きで載せているとき、同じ注記を `joined`(" / " で繋いだ注記の並び)から外す。
    /// 失敗文と driverFallback を並べて出す呼び手(MCP・実行ログ)で同じ注記が2回出る
    static func droppingNote(_ note: String?, carriedBy failureText: String?, from joined: String?) -> String? {
        guard let note, !note.isEmpty, let failureText, failureText.contains(note), let joined else { return joined }
        if joined == note { return nil }
        if joined.hasSuffix(" / " + note) { return String(joined.dropLast(note.count + 3)) }
        if joined.hasPrefix(note + " / ") { return String(joined.dropFirst(note.count + 3)) }
        return joined
    }

    /// 覆い・キーボードの下に居たまま探索が終わった(失敗文の見出しは「見つからない」でなく「覆われたまま」)
    var scrollSearchTargetStayedCovered: Bool { scrollSearchBuriedCover != nil || scrollSearchUnderKeyboard }

    /// `directionMatchedScrollFrameCandidate` が採る条件に合う**全部**(木の順)。同じ軸の容器が複数ある画面の案内が、先頭を決め打ちせず並べるために使う
    static func directionMatchedScrollFrameCandidates(in snapshot: SnapshotResponse,
                                                      vertical: Bool, excludingSwept swept: FTRect? = nil) -> [String] {
        let sweptKey = swept.flatMap { ScrollGeometry.intersection($0, snapshot.screen) }.map(ScrollFrameCandidates.frameKey)
        let candidates = ScrollFrameCandidates.candidates(in: snapshot).filter { sweptKey == nil || ScrollFrameCandidates.frameKey($0.visible) != sweptKey }
        let matched = candidates.filter { candidate in
            guard candidate.selector != nil else { return false }
            // 入力欄(UITextView は UIScrollView)は別の要素の入れ物ではない = 勧めない(複数行の欄を withScroll*(scrollFrame:) に勧めても探す対象が中に無い)。
            // 探している対象が入力欄そのものの回も同じ(対象自身を勧めない)
            if let type = snapshot.elements.first(where: { $0.ref == candidate.ref })?.type,
               SnapshotRenderer.textInputTypes.contains(type) { return false }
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
        // 入力欄は数える前に外す(一覧 + 複数行の欄の画面で「唯一」が欄に数え負けない)
        let containers = ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical)
            .filter { !SnapshotRenderer.textInputTypes.contains($0.type) }
        guard containers.count == 1, let only = containers.first else { return [] }
        let onlyKey = ScrollGeometry.intersection(only.frame, snapshot.screen).map(ScrollFrameCandidates.frameKey)
        return candidates.first { $0.ref == only.ref || ScrollFrameCandidates.frameKey($0.visible) == onlyKey }?.selector.map { [$0] } ?? []
    }

    /// notExist(scroll:) が「無い」を結論できなかった文(`ScrollSearchVerdict.absenceUnverified`)。文頭は「不在を確かめていない」。
    /// 探索の失敗文(`scrollSearchFailureMessage`)に、終わり方ごとの事実を足す(上限・動かなかった・端に着いた等は失敗文の本体が言う)
    func absenceUnverifiedMessage(_ step: FlowStep, _ result: ScrollSearchResult,
                                  _ kind: ScrollSearchVerdict.AbsenceUnverified) async -> String {
        var message = await scrollSearchFailureMessage(step, result, headlineOverride: ScrollSearchVerdict.absenceUnverifiedHeadline)
        let lead = " — the search did not cover the content, so the element may still be there; nothing here shows it is absent"
        switch kind {
        case .screenResized, .otherScrollAreas, .listNeverScrolled:
            message = FailureTextLayout.addingToFact(lead, to: message)
        case .textlessRowsPassed(let ids):
            let names = ids.prefix(3).map { "#\($0)" }.joined(separator: ", ") + (ids.count > 3 ? ", …" : "")
            message = FailureTextLayout.addingToFact(lead + " (a swipe passed \(ids.count) row(s) that were in the tree only without"
                + " their text: \(names))", to: message)
                + FailureTextLayout.remedyLine("Check by #id instead of the text, or"
                    + " \(ScrollFrameRemedy(searching: step).naming("the list")) so that each swipe stays within it.")
        }
        return message
    }

    /// 文字を読めないまま通り過ぎた行(`textlessRowsPassed`)を、一覧の枠の中の払いで逆向きに読み直す。
    /// nil = 結論できない(枠が決まらない・この読みも飛び越した・端に着かない・通り過ぎた行を全部は読めない・通り過ぎた行でない物が当たった)= 呼び手は「確かめていない」の赤のまま。
    /// 通り過ぎた行以外の当たりを「在る」にしない: 逆向きは探索を始めた位置より手前まで読むので、`scroll:` の範囲の外の物に当たりうる
    func rereadPassedRows(step: FlowStep, result forward: ScrollSearchResult, rows: [String],
                          phase: inout PhaseAccumulator) async throws -> (found: Bool, note: String?)? {
        guard step.scrollFrame == nil, step.scrollFrameRect == nil, let area = forward.passedRowsArea else { return nil }
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        var back = step
        back.direction = finger.inContentSpace(flipX: true, flipY: true).rawValue
        back.scrollFrameRect = area.frame
        // 枠の中の1本は画面全体の1本より短い = 飛び越しのあった逆走査と同じ本数を使う
        back.maxSwipes = ScrollRecoveryGeometry.reverseSweepBudget(forwardSwipes: forward.swipes, contentSkipped: true)
        // 失敗文の経過と結果の本数は前向きの探索のもの(探索は始めに両方を捨てる)
        let forwardTrace = scrollSearchTrace, forwardSent = scrollSwipesThisStep ?? 0
        scrollSwipesThisStep = 0
        defer { scrollSearchTrace = forwardTrace; scrollSwipesThisStep = forwardSent + (scrollSwipesThisStep ?? 0) }
        let result = try await runScrollSearch(step: back, recoverOnMiss: false, readingBackIn: area, phase: &phase)
        if result.found {
            guard let id = result.element?.identifier, rows.contains(id) else { return nil }
            return (true, nil)
        }
        // 動かなくなっただけでは端と言えない(戻る途中で開いたヘッダに始点が乗っても動かない)= 通り過ぎた行を全部読めた回だけ結論する
        guard rows.allSatisfy(result.readRowIDs.contains), result.passedRowsArea != nil,
              !ScrollSearchVerdict.searchStoppedWithoutLooking(result), result.immediateRefusal == nil, !result.scrollFrameMissing,
              result.maxTruncatedDuringSearch == 0, result.stoppedUnmoving, result.contentEverMoved, !result.contentSkipped,
              ScrollSearchVerdict.absenceUnverified(result, hasScrollFrame: true) == nil else { return nil }
        return (false, "a swipe passed \(rows.count) row(s) before their text was in the tree, so the list was read again in the other direction"
            + " with swipes that stay within it (\(result.swipes) more scroll(s)); the list is no longer where the search ended")
    }

    static let declaredTopAbsenceFact = "absence was taken from the scroll declaration alone: no swipe was sent because the scroll area reports it is at its top"
        + " (a header that collapses as the list scrolls is not part of that report — if the element is in one, scrollUp() first to reopen it)"

    /// notExist(scroll:) が緑で終わるが「払った範囲だけで確かめた」と言う注記(`ScrollSearchVerdict.absenceCaveats`)。事実だけを言う
    static func absenceCaveatNote(_ caveats: [ScrollSearchVerdict.AbsenceCaveat], remedy: ScrollFrameRemedy) -> String? {
        guard !caveats.isEmpty else { return nil }
        // 申告の上端で止めた回は払っていない = 「払った範囲」「maxSwipes を上げろ」と言わない(上げても払わない)。他の印と並ばない(`absenceCaveats`)
        if caveats.contains(.declaredTop) { return Self.declaredTopAbsenceFact }
        let facts = caveats.map { caveat -> String in
            switch caveat {
            case .swipeLimit: return "the search used up its swipe limit without reaching the end of the scroll area"
            case .contentSkipped:
                return "a swipe moved the content past everything that was read before it (between some reads), so part of it may have been scrolled past without being read"
            case .neverMoved:
                return "no swipe moved anything although the tree reports a scroll area on this axis (the content may fit,"
                    + " or the swipes may have missed a pager or carousel)"
            case .declaredTop: return Self.declaredTopAbsenceFact  // 上で先に返す(他の印と並ばない)
            }
        }
        return "absence was verified only over the part that was swiped: " + facts.joined(separator: "; ")
            + " — to verify up to the end, raise maxSwipes or \(remedy.naming("the scroll area"))"
    }

    /// 枠なしの探索の終わりに、同じ軸に動かせる容器の数・送った容器・候補を結果へ載せる(`ScrollSearchVerdict.sameAxisAreaCount`)。
    /// 名指しの探索は載せない
    func recordSameAxisAreas(_ result: inout ScrollSearchResult, step: FlowStep, snapshot: SnapshotResponse,
                             vertical: Bool, swept: FTRect?) {
        // 探索の始めに控えた幕と同じ照合(`androidCoverGone` と割れない)。控えが無ければ id なしの照合 = 全面の押せる要素の有無
        let scrimID: String? = if case .scrim(_, let identifier, _)? = androidCoverAtSearchStart { identifier } else { nil }
        result.scrimStillOnScreen = ScrollSearchVerdict.scrimPresent(identifier: scrimID, in: snapshot)
        if vertical { result.horizontalShelves = Self.horizontalOverflowingShelves(in: snapshot) }
        if vertical { result.targetShelf = scrollSearchTargetShelf }
        else if let list = VerticalListOverflow.overflowingVerticalList(in: snapshot) {
            result.verticalListOverflows = true
            result.verticalListSelector = list.selector
        }
        guard step.scrollFrame == nil, step.scrollFrameRect == nil else { return }
        // 候補(`ScrollFrameCandidates`)に居る容器だけ数える = キーボードの部品を数えない除外を二重に持たない
        let keys = Set(ScrollFrameCandidates.candidates(in: snapshot).map { ScrollFrameCandidates.frameKey($0.visible) })
        // 入力欄(UITextView は UIScrollView)は送る対象の一覧ではない = 数えない(複数行の欄がある画面を「容器が複数」と読まない)
        // 別の軸にしか動かない容器も数えない(`runsOtherAxis` = 申告・中身の広さ・直下の子の並び)。`scrollContainers` は並びが決まらない容器を
        // 数えるので、子が枠からはみ出す横のカルーセル(SwiftUI・RN の in-app。content 2552x56 / visible 370x56)が縦の2つ目に数えられ、
        // 端まで送り切った無い物への notExist(scroll:) が「容器が2つ」で赤になった
        let areas = ContainerGeometry.scrollContainersIncludingExtent(in: snapshot, vertical: vertical)
            .filter { !SnapshotRenderer.textInputTypes.contains($0.type) }
            .filter { !ContainerGeometry.runsOtherAxis($0, in: snapshot.elements, vertical: vertical) }
            .map(\.frame).filter { frame in
            ScrollGeometry.intersection(frame, snapshot.screen).map { keys.contains(ScrollFrameCandidates.frameKey($0)) } ?? false
        }
        result.sameAxisAreas = ScrollSearchVerdict.sameAxisAreaCount(containers: areas, swept: swept)
            + ScrollSearchVerdict.areasInFrontModal(containers: areas, swept: swept, modal: snapshot.modalScope?.frames ?? [])
        result.sweptArea = swept
        var seen = Set<String>()
        result.sameAxisCandidates = Self.directionMatchedScrollFrameCandidates(in: snapshot, vertical: vertical)
            .filter { seen.insert($0).inserted }
    }

    /// 同じ軸に動かせる容器が複数あるときの案内。先頭の候補を決め打ちせず、送った容器と候補を並べる。
    /// 「端まで送った容器自身」の前提は容器が複数の画面では外れる = 送ったのは対象の居ない容器かもしれない。1つ以下なら nil(従来の案内)
    static func multiAreaHint(_ result: ScrollSearchResult?, takesScrollFrame: Bool, withScrollBlock: String) -> String? {
        ScrollSearchVerdict.multiAreaHintParts(result, takesScrollFrame: takesScrollFrame, withScrollBlock: withScrollBlock).map { $0.fact + $0.remedy }
    }

    /// 縦の探索が「見つからない」で終わったとき、対象は縦の一覧に居ず横の棚の画面外かもしれないことを添える(探索しない失敗文の
    /// `horizontalShelfHint` と同じ文)。覆い・前面を離れた・別の軸の容器を渡した回・対象が木に居た回(headline が別)は言わない
    static func shelfSearchHint(_ result: ScrollSearchResult?, headline: String, targetStayedCovered: Bool) -> String {
        // 画面の外の見出しは、対象の居る棚が分かっているときだけ(棚の窓の外へ丸ごと出た対象。縦の一覧の案内では届かない)
        guard headline == ScrollSearchVerdict.notFoundHeadline
                || (headline == ScrollSearchVerdict.offscreenHeadline && result?.targetShelf != nil),
              !targetStayedCovered, let result, !result.horizontalShelves.isEmpty,
              result.searchedVertically, result.coverHint == nil, result.startedOnScrim == nil,
              result.appLeftForeground == nil, !result.scrollFrameOtherAxis else { return "" }
        if let shelf = result.targetShelf { return FailureTextLayout.remedyLine(holdingShelfSentence(shelf) + ".") }
        return FailureTextLayout.remedyLine(shelfHintSentence(result.horizontalShelves) + ".")
    }

    /// 横の探索が何も動かさず「見つからない」で終わったとき、対象は画面の縦の一覧の行かもしれないことを添える(`shelfSearchHint` の逆の軸)。
    /// 条件は `shelfSearchHint` と同じ(覆い・前面を離れた・別の軸の容器を渡した回・対象が木に居た回は言わない)に、横の中身が1度も動かなかった回に限る
    static func verticalListSearchHint(_ step: FlowStep, _ result: ScrollSearchResult?, headline: String, targetStayedCovered: Bool) -> String {
        guard headline == ScrollSearchVerdict.notFoundHeadline, !targetStayedCovered, let result, result.verticalListOverflows,
              !result.searchedVertically, result.stoppedUnmoving, !result.contentEverMoved, result.coverHint == nil,
              result.startedOnScrim == nil, result.appLeftForeground == nil, !result.scrollFrameOtherAxis else { return "" }
        let list = result.verticalListSelector.map { "the vertical list (\(ScenarioCodeGen.literal($0)))" } ?? "a vertical list on screen that scrolls past its edge"
        let argument = step.action == "scrollTo" ? "direction" : "scroll"
        return FailureTextLayout.remedyLine("If it is a row of \(list), search with \(argument): .down (or .up).")
    }

    /// 探索の失敗文。覆いの下に潜ったまま見つかった対象があれば、その事実を足す(画面に無いとは読ませない)。
    /// 末尾に回ごとの事実(`scrollSearchTrace`)を添える(探索が見つけられなかった理由を測る口。多いときは `boundedTrace` で round 0 と後ろだけ)
    /// `headlineOverride` = 呼び手が文頭を決めるとき(notExist の「確かめていない」)。覆い・画面外の形の文頭より優先する
    func scrollSearchFailureMessage(_ step: FlowStep, _ result: ScrollSearchResult, headlineOverride: String? = nil) async -> String {
        // **最後の周で木に居て中心が画面の外だった対象は「見つからない」と言わない**(E2EY-RN の横向き・大きい文字の A13: `#row_q_04` は
        // 0,389 874x56 で画面 402 の下端に 13pt だけかかり、送れない画面なのに「element not found」と言った)。覆いの下の形は下の文が言う
        let offscreen = scrollSearchBuriedCover == nil ? scrollSearchOffscreen : nil
        // **覆いの下のままだった対象も「見つからない」と言わない**(木に居て覆いの下 = 見つかっている)
        let underKeyboard = scrollSearchBuriedCover == nil && scrollSearchUnderKeyboard
        let headline = headlineOverride ?? (scrollSearchTargetStayedCovered ? "element stayed covered"
            : offscreen == nil && result.targetLeftOutsideArea == nil ? ScrollSearchVerdict.notFoundHeadline : ScrollSearchVerdict.offscreenHeadline)
        // 自分のダイアログは文が使う分岐でだけ引く(`scrollNotFoundMessage` の autoclosure)。同期の版(DSL)が空で、その分岐を通ったときだけ
        // 協調プールの外の版(MCP の構成。DSL では何も撃たずに nil)を引いて組み直す = 分岐の条件をここに写さない
        var wantsOwnDialog = false
        let frontAlert = !isAndroid && lastTreeThisStep.flatMap { AlertTreeScope.frontInAppAlert(in: $0) } != nil
        let treeHasScrollArea = lastTreeThisStep.map(SnapshotContent.hasScrollContainer) ?? true
        var base = Self.scrollNotFoundMessage(step, result, defaultMaxSwipes: tunables.defaultMaxSwipes,
                                              headline: headline, targetStayedCovered: scrollSearchTargetStayedCovered,
                                              ownDialog: {
                                                  // iOS はアプリ自身のアラート(Android の窓の問い合わせの代わり。木だけで決まる)
                                                  if !isAndroid { return namesInAppAlertInSearchFailure ? lastTreeThisStep.flatMap { Self.inAppAlertHint($0) } : nil }
                                                  if let hint = ownDialogHint() { return hint }; wantsOwnDialog = true; return nil }(),
                                              frontAlert: frontAlert, treeHasScrollArea: treeHasScrollArea)
        if wantsOwnDialog, let hint = await ownDialogHintOffPool(treeOwner: lastTreeOwnerThisStep) {
            base = Self.scrollNotFoundMessage(step, result, defaultMaxSwipes: tunables.defaultMaxSwipes,
                                              headline: headline, targetStayedCovered: scrollSearchTargetStayedCovered, ownDialog: hint,
                                              frontAlert: frontAlert, treeHasScrollArea: treeHasScrollArea)
        }
        // 事実の節は1行目へ、対処の行は後ろへ(DR-283)
        if scrollSearchClipRecoveryVanished { base = FailureTextLayout.addingToFact(Self.clipRecoveryVanishedClause, to: base) }
        var coverRemedy = ""
        // 覆いの顛末を言う即時の断り(モーダルの関所・払いで閉じた覆い・シートの後ろ)が本文の回は、「覆いが晴れなかった」と
        // 矛盾する括弧書きと対処を重ねない。覆いを言わない断り(ドラッグの断り・キーボード等)には括弧書きの事実を残す
        if let cover = scrollSearchBuriedCover, !(result.modalStopped || result.swipeClosedCover || result.stoppedBehindSheet) {
            base = FailureTextLayout.addingToFact(" (the target was in the tree but under \(cover), which scrolling in this direction did not clear —"
                + " nothing was touched)", to: base)
            if scrollSearchBuriedByOuterList {
                // 外側の一覧による見切れ = 閉じる覆いは無い。横の棚の窓の外なので横へ送る(棚が分かればそれを名指す)
                coverRemedy = FailureTextLayout.remedyLine(scrollSearchTargetShelf.map(Self.holdingShelfSentence)
                    ?? "Scroll the container that clips it (for example a shelf that scrolls sideways: withScrollRight(scrollFrame: <that shelf>) { }) until the target is drawn")
            } else {
                coverRemedy = FailureTextLayout.remedyLine("Close or collapse the cover, or scroll so that the target comes out from under it")
            }
        } else if underKeyboard {
            base = FailureTextLayout.addingToFact(" (the target was in the tree but under the soft keyboard, which scrolling in this direction did not clear"
                + " — nothing was touched)", to: base)
            coverRemedy = FailureTextLayout.remedyLine("Close the keyboard with hideKeyboard(), then search again")
        } else if let offscreen {
            base = FailureTextLayout.addingToFact(" (the target was in the tree at \(StepTraceFormat.rect(offscreen.frame)) with its centre outside the screen"
                + " \(StepTraceFormat.rect(offscreen.screen)) — nothing was touched)", to: base)
        }
        if let floating = scrollSearchRelativeDrift.floating {
            base = FailureTextLayout.addingToFact(" (the selector matched \(TapTargetGeometry.describe(floating)) at \(StepTraceFormat.rect(floating.frame)), which stayed"
                + " in place while the element it is relative to scrolled, so it was not taken as the target — nothing was touched)", to: base)
        }
        if !scrollSearchTrace.isEmpty {
            base = FailureTextLayout.addingToFact(" [search: " + Self.boundedTrace(scrollSearchTrace).joined(separator: "; ") + "]", to: base)
        }
        if keypadPopoverTreeThisStep != nil || lastTreeThisStep.map(KeypadPopover.hidesApp) == true {
            base = FailureTextLayout.addingToFact(" (\(KeypadPopover.fact))", to: base)
            coverRemedy += FailureTextLayout.remedyLine(KeypadPopover.remedy)
        }
        // 否定の検証(`headlineOverride`)では、対象が消えたことは失敗の理由にならない。探さずに止めた・後の木に対象が居た回は、そちらが理由
        if headlineOverride == nil, !ScrollSearchVerdict.searchStoppedWithoutLooking(result), scrollSearchBuriedCover == nil, !underKeyboard, offscreen == nil,
           let closed = closedWithInterruptionHint() { return FailureTextLayout.appending(closed, to: base + coverRemedy) }
        return base + coverRemedy
    }

    static let clipRecoveryVanishedClause = " (the target was in the tree with its centre on screen right before the drag that brings a"
        + " clipped target fully onto the screen, and was missing from the tree read right after it)"

    /// `ScrollSearchResult.ownerChangedDuringSearch` を失敗文・注記へ添える事実の文
    static func ownerChangeFact(_ changed: (bundleID: String, round: Int)) -> String {
        "during the search the screen's owner changed to \(changed.bundleID) (round \(changed.round)); the app may have lost the foreground"
            + " and come back, so a stop in an unchanged screen is not proof of the end of the list"
    }

    /// `ScrollSearchResult.startedOnOtherApp` を失敗文・注記へ添える事実の文
    static func startedOnOtherAppFact(_ started: (owner: String, launched: String)) -> String {
        "the search started with the screen owned by \(started.owner), not the app launched (\(started.launched))"
            + "; no reverse sweep was sent"
    }

    /// 始点の木が別のアプリのもので、送りを撃たずに断った探索の文(DSL の失敗文と MCP の応答が共有する。`appGone` に載る)
    static func startedOnOtherAppRefusal(_ started: (owner: String, launched: String)) -> String {
        "the screen before the search belongs to \(started.owner), not the app launched (\(started.launched)), which is not in the foreground"
            + " — no scroll was sent (a swipe there can pull down a shade or move another app's screen). Bring \(started.launched) back with launch, then search again"
    }

    /// 寄せのドラッグを押せる要素の脇で断った探索の止め(再生ケース oi631。払いも始点を確かめないので撃たない)。1行目が事実・次の行が対処(DR-283)
    func refusedDragStop(step: FlowStep, viaXCUITest: Bool, hintJumps: Int, swipes: Int) -> ScrollSearchResult {
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — it is only partly inside its scrolling container,"
            + " and a drag to bring it in would start beside a pressable element, so no drag or swipe was sent (stopped after \(swipes) scroll(s))"
            + FailureTextLayout.remedyLine("Bring it fully on screen another way first (for example close the soft keyboard with hideKeyboard(), or rotate to portrait), then retry.")
        return stopped
    }

    /// 枠なしの横の払いで画面ごと入れ替わっていたら探索の止め(続けて払うと別の画面の行を押す。判定は `horizontalSwipeReplacedScreen`)。違えば nil
    func swipeChangedScreenStop(step: FlowStep, before: SnapshotResponse, after: SnapshotResponse,
                                viaXCUITest: Bool, hintJumps: Int, swipes: Int) -> ScrollSearchResult? {
        guard ScrollSearchVerdict.horizontalSwipeReplacedScreen(before: before, after: after) else { return nil }
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — the swipe changed the screen"
            + " (it may have gone back to the previous screen), so the search stopped without sending more (\(swipes) scroll(s) sent)"
            + FailureTextLayout.remedyLine("Return to the screen under test. If an area on it scrolls sideways, name it with scrollFrame:; otherwise do not search sideways there.")
        stopped.swipeChangedScreen = true
        return stopped
    }

    /// 寄せの払いの直後の読みで中身が動かず文字だけ変わっていたら探索の止め(再生ケース oi631。払いが押しとして届いたかもしれない = 寄せを重ねず、対象も押さない)。変わっていなければ nil
    func clipRecoveryChangedScreenStop(step: FlowStep, before: SnapshotResponse, after: SnapshotResponse,
                                       viaXCUITest: Bool, hintJumps: Int, swipes: Int) -> ScrollSearchResult? {
        let changed = ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(previous: before.elements, now: after.elements)
        guard !changed.isEmpty else { return nil }
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — it was only partly inside its scrolling container;"
            + " the drag sent to bring it in moved nothing, but the text of \(changed.prefix(3).joined(separator: ", "))"
            + (changed.count > 3 ? " and \(changed.count - 3) more" : "")
            + " changed right after it, so the drag may have pressed something. Stopped without sending more and without touching the target"
            + " (\(swipes) scroll(s) sent)"
            + FailureTextLayout.remedyLine("Check the screen, then bring the target fully on screen another way (for example close the soft keyboard with hideKeyboard(), or rotate to portrait) before retrying.")
        stopped.clipRecoveryChangedScreen = true
        return stopped
    }
}
