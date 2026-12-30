// ページの縁からの払い直し(`WebPageLane`)を撃つ段。探索が使う

import Foundation

extension StepExecutor {
    /// ページの左の縁 → 右の縁の順に1本ずつ払い、動いた時点の木を返す(どれも動かない・払い直す場面でなければ nil)
    /// `step` は枠を立てる前の探索の段(関所が立てた枠があれば払い直さない = `webPagePaths`)
    func swipeFromPageEdge(step: FlowStep, finger: FTSwipeDirection, in before: SnapshotResponse, sent: inout Int, viaXCUITest: inout Bool,
                           leftInertia: inout Bool, phase: inout PhaseAccumulator,
                           same: (SnapshotResponse, SnapshotResponse) -> Bool) async throws -> SnapshotResponse? {
        for path in webPagePaths(step: step, finger: finger, in: before) {
            let viaX = try await swipeWithFallback(finger, intent: .search, path: path, guardingKeyboardIn: before, phase: &phase)
            if viaX { viaXCUITest = true }
            if !searchSendLeavesNoInertia(swipedViaXCUITest: viaX) { leftInertia = true }
            sent += 1
            scrollTraceLastSend = "page-edge-swipe"
            let after = try await settledSignature(phase: &phase).snapshot
            guard same(before, after) else {
                if pendingScrollFrameNote == nil {
                    // 枠なしの払いは、始点がページの外でも中へ移せた回は中から払っている
                    let startedInside = unframedSwipeStartingInsidePage(step: step, intent: .search, in: before) != nil
                        || WebPageLane.defaultStartIsInsidePage(in: before, finger: finger, intent: .search, isAndroid: isAndroid)
                    pendingScrollFrameNote = startedInside ? WebPageLane.note : WebPageLane.noteStartOutside
                }
                return after
            }
            scrollSearchTrace.append("swipe from the page edge at x=\(Int(path.fromX)): nothing moved")
        }
        return nil
    }

    /// 枠なしの縦の払いの既定の始点がページの外(横向きのアプリの上のバー)に落ちる回の、ページの中の軌跡(枠を指定したときと同じ)。
    /// 始点がページの中なら nil = 既定の払いのまま
    func unframedSwipeStartingInsidePage(step: FlowStep, intent: FTSwipeIntent, in snapshot: SnapshotResponse) -> FTSwipePath? {
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        guard isAndroid, liftedModalFramesThisStep == nil, !KeyboardWait.isShown(snapshot),
              let page = WebPageLane.pageMissedByDefaultStart(step: step, finger: finger, intent: intent, in: snapshot, pageReportIsStale: {
                  declaredEdgeDeparture.contradicts(step: step, in: snapshot, finger: finger)
              }) else { return nil }
        var redirected = step
        redirected.scrollFrameRect = page
        let note = pendingScrollFrameNote  // 借りた枠の注記を残さない(`unframedSwipeAvoidingOtherScrollable` と同じ)
        defer { pendingScrollFrameNote = note }
        return scrollPath(step: redirected, intent: intent, in: snapshot)
    }

    /// 払う前にブラウザのページへ聞く。端と答えた回は、端から離れた控え(`declaredEdgeDeparture`)も外す。nil = 聞く場面でない・答えられない
    func webPageEdge(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse) async -> WebPageEdgeAnswer? {
        await webPageReply(step: step, finger: finger, in: snapshot)?.answer
    }

    private func webPageReply(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse) async -> (answer: WebPageEdgeAnswer, areas: [FTRect])? {
        guard isAndroid, liftedModalFramesThisStep == nil, WebPageLane.swipesThePage(step: step, finger: finger, in: snapshot),
              let reply = await askWebPage(finger), let answer = reply.answer else { return nil }
        logSearchNote("page-asked finger=\(finger.rawValue) answer=\(answer.rawValue)")
        if answer == .atEdge { declaredEdgeDeparture.confirm(finger) }
        switch answer {
        case .canMoveInside, .canMoveOutside: return (.canMove, [])
        case .pageAtEnd: return nil
        case .canMove, .canMoveAside, .atEdge: return (answer, reply.areas)
        }
    }

    /// 上へ探す払い(指は下)の前にページへ聞いた結果。`atTop` = 払うと引っ張って再読み込みになる(払わない)・
    /// `moves` = 木の「先頭に居る」の申告を信じずに払ってよい・`aside` = 動くのは中央の外のこの枠(中を払う)・
    /// `held` = 動く枠はあるのに払えない。`atTop` と違い、上に何があるかは分からないまま(不在の根拠にしない)
    struct SearchPageCheck {
        var atTop = false, moves = false
        var aside: FTRect?
        var held: WebPageLane.HeldAreas?
    }

    /// `named` = 利用者が枠を指した探索の段(指していなければ枠なし)・`unframed` = ツールが立てた枠を外した段(`WebPageLane.unframed`)。
    /// 名指しの枠は末尾へ探す回も聞く(申告が端 = `declared` のときだけ)
    func searchPageCheck(named: FlowStep, unframed: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse, declared: Bool) async -> SearchPageCheck {
        guard named.scrollFrame == nil, named.scrollFrameRect == nil else {
            let answer = await webPageEdgeBeforeClaim(step: named, finger: finger, in: snapshot, declared: declared, stuck: false)
            return SearchPageCheck(atTop: finger == .down && answer == .atEdge, moves: answer == .canMoveInside)
        }
        guard finger == .down, let reply = await webPageReply(step: unframed, finger: finger, in: snapshot) else { return SearchPageCheck() }
        guard reply.answer == .canMoveAside else { return SearchPageCheck(atTop: reply.answer == .atEdge, moves: reply.answer == .canMove) }
        switch WebPageLane.areaAside(reply.areas, in: snapshot) {
        case .swipe(let area): return SearchPageCheck(moves: true, aside: area)
        case .undecided(let names): return SearchPageCheck(held: WebPageLane.HeldAreas(names: names))
        }
    }

    /// `aside` の中の払い。借りた枠の注記は残さない(`unframedSwipeAvoidingOtherScrollable` と同じ)
    func swipeInsideAsideArea(_ area: FTRect?, step: FlowStep, intent: FTSwipeIntent, in snapshot: SnapshotResponse) -> FTSwipePath? {
        guard let area else { return nil }
        var framed = step
        framed.scrollFrameRect = area
        let note = pendingScrollFrameNote
        defer { pendingScrollFrameNote = note }
        return scrollPath(step: framed, intent: intent, in: snapshot)
    }

    /// 逆走査のドラッグ(指は下)を `container` の中に置くと、先頭に着いたページを引っ張って再読み込みさせるか
    func reverseDragPullsPage(step: FlowStep, container: FTRect, in snapshot: SnapshotResponse) async -> Bool {
        guard isAndroid, liftedModalFramesThisStep == nil,
              let page = ScrollHintJump.webViewContainer(in: snapshot), TapTargetGeometry.frameContains(page, container) else { return false }
        var asked = step
        asked.scrollFrame = nil
        asked.scrollFrameRect = nil
        guard WebPageLane.swipesThePage(step: asked, finger: .down, in: snapshot), let answer = await askWebPage(.down)?.answer else { return false }
        logSearchNote("page-asked before a reverse drag answer=\(answer.rawValue)")
        return answer == .atEdge || (answer == .canMoveAside && container.containsClosed(x: page.centerX, y: page.centerY))
    }

    /// 端送りが払う前にページへ聞く。枠なしは、木が端と申告した回だけ `webPageEdge`。ページの中の一覧を名指しした回は、指を下へ払うなら毎回
    /// (逆向きに積む一覧では、先頭に着いても申告が端にならず、払い続けてページを再読み込みさせる)、上へ払うなら申告が端か、前の1本で
    /// 動かなかった(`stuck`)回だけ。
    /// 答えは、その一覧が動く(`canMoveInside`)か、もう動かない(`atEdge`)だけ。それ以外と、ページの言う枠が名指しと合わない回は nil = 申告のまま。
    /// 名指しが画面の中央に掛からない一覧なら、「動くのは中央の外の枠だけ」(`canMoveAside`)の枠のどれかと合えば「その一覧が動く」と読む
    func webPageEdgeBeforeClaim(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse,
                                declared: Bool, stuck: Bool) async -> WebPageEdgeAnswer? {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil else {
            return declared ? await webPageEdge(step: step, finger: finger, in: snapshot) : nil
        }
        let atCentre = WebPageLane.namesTheOnlyInnerArea(step: step, finger: finger, in: snapshot)
        guard isAndroid, finger == .down || declared || stuck, liftedModalFramesThisStep == nil,
              atCentre || WebPageLane.namesAnAreaAsideTheCentre(step: step, finger: finger, in: snapshot),
              let reply = await askWebPage(finger), let answer = reply.answer else { return nil }
        let named = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true)
        let same = reply.areas.contains { WebPageLane.isSameArea($0, as: named, in: snapshot) }
        logSearchNote("page-asked for the named area finger=\(finger.rawValue) answer=\(answer.rawValue) same-area=\(same)")
        switch answer {
        case .atEdge:
            declaredEdgeDeparture.confirm(finger)
            return .atEdge
        case .canMoveInside: return same ? .canMoveInside : nil
        case .canMoveOutside: return same ? .atEdge : nil  // 外側のページは端に居ない = 離れた控えは残す
        case .canMoveAside: return !atCentre && same ? .canMoveInside : nil
        case .canMove, .pageAtEnd: return nil
        }
    }

    /// ページへ聞く唯一の口。止まるのを待つ秒を1ステップの合計で抑える
    private func askWebPage(_ finger: FTSwipeDirection) async -> WebPageEdgeReply? {
        let reply = await driver.webPageEdge(toward: finger, motionSeconds: max(0, WebPageLane.motionLimitSeconds - webPageMotionSecondsThisStep))
        webPageMotionSecondsThisStep += reply?.motionSeconds ?? 0
        return reply
    }

    /// 終わった探索(本数を使い切った・動かなくなった)の相手がページ自身で、そのページがもう `finger` の向きへ送れないと答えたか。
    /// 答え = まだその向きへ送れるページの中の枠の指し方(無ければ空)。nil = 端とは言えない
    func innerAreasOfEndedPage(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse, start: SnapshotResponse?) async -> [String]? {
        guard isAndroid, liftedModalFramesThisStep == nil else { return nil }
        var asked = step
        if DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true)?.type.lowercased() == "webview" {
            asked.scrollFrame = nil
            asked.scrollFrameRect = nil
        }
        guard WebPageLane.swipesThePage(step: asked, finger: finger, in: snapshot),
              let answer = await askWebPage(finger)?.answer else { return nil }
        logSearchNote("page-asked after the last swipe finger=\(finger.rawValue) answer=\(answer.rawValue)")
        guard [.atEdge, .pageAtEnd, .canMoveAside].contains(answer) else { return nil }
        return WebPageLane.innerAreas(movingToward: finger, in: [start, snapshot].compactMap { $0 })
    }

    func webPagePaths(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse, needsAnswer: Bool = true) -> [FTSwipePath] {
        WebPageLane.paths(in: snapshot, step: step, finger: finger, pointScale: driver.pointScale, isAndroid: isAndroid,
                          liftedModal: liftedModalFramesThisStep != nil, needsAnswer: needsAnswer)
    }
}
