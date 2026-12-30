// StepExecutor+ScrollSearch.swift
// スクロール探索(runScrollSearch とその注記・ジャンプ計算)。本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {
    /// 主の木が見切れた行の枠を見えている部分へ詰めて出すか(`flushClipEstimate` の門)。**根拠があるのは Flutter の in-app の木だけ**
    /// (InAppSnapshot の `rescaleBelow` = Flutter の縮んだ AX 矩形の補正)。UIKit / SwiftUI / XCUITest の木は枠を詰めず、縁に付いた
    /// 本当に低い行を見切れと読むと寄せのドラッグ(引っ張って更新)を撃つ。Compose は詰めると言える材料が無いので含めない
    var treeTrimsFramesToVisibleSlice: Bool {
        primaryCaptureOmitsSystemUI && uiFramework == .flutter
    }

    /// 探索の本体(`searchBody`)の結果に、最後に読んだ木の覆いの申告を載せる(戻り口が多いので1箇所で包む)
    func runScrollSearch(step: FlowStep, recoverOnMiss: Bool = true, readingBackIn passedArea: ElementInfo? = nil,
                         phase: inout PhaseAccumulator) async throws -> ScrollSearchResult {
        let cover = CoverHintBox()
        scrollTraceLastSend = "none"
        scrollTraceContainer = nil
        beginSearchGestureLog()
        var result: ScrollSearchResult
        do {
            result = try await searchBody(step: step, recoverOnMiss: recoverOnMiss, readingBackIn: passedArea, cover: cover, phase: &phase)
        } catch {
            finishSearchGestureLog()
            throw error
        }
        let recordedEndFacts = finishSearchGestureLog()
        result.coverHint = cover.hint
        result.scopeHint = cover.scope
        if !result.found { result.listsNeverScrolled = cover.skippedLists?.neverScrolled ?? []; result.seenOutsideScrollFrame = scrollSearchOutsideFrame }
        if let held = cover.heldPageAreas { result = WebPageLane.heldByAreas(result, held: held, step: step) }
        // 足跡(判定には使わない)。止まった理由は結果の印から順に読む(複数立つときは先に挙げたもの)。
        // 1本も送らずに見つかった回は残さない(`tap(…, scroll:)` の大半 = 材料にならず量だけ増える)
        if result.found, result.swipes == 0, result.hintJumps == 0, result.reverseSweepDrags == 0 { return result }
        // 言えないときは reason を省く(「その他」に丸めない)。appGone / scrollFrameMissing は途中の回でも立つので
        // 「送る前に断った」と言えるのは1本も送っていない回だけ
        let reason: String?
        if result.found { reason = "found" }
        else if result.appGone != nil { reason = "app-gone" }
        else if result.scrollFrameMissing { reason = "scroll-frame-missing" }
        else if result.immediateRefusal != nil {
            // 引き返しのドラッグは swipes に数えないので、両方 0 のときだけ「送る前」と言える(見出しへの寄せは swipes にも数える)
            let sentNothing = result.swipes == 0 && result.reverseSweepDrags == 0 && !result.keyboardCloseChangedScreen
            reason = sentNothing ? "refused-before-send" : "refused"
        }
        else if result.stoppedAtDeclaredTop { reason = "declared-top" }
        else if result.stoppedUnmoving { reason = "content-unmoving" }
        else if result.exhaustedWhileMoving || result.endedPageInnerAreas != nil { reason = "max-swipes" }
        else if result.screenResized { reason = "screen-resized" }
        else { reason = nil }
        var facts: [String: String] = [
            "swipes": String(result.swipes),
            "lastSend": scrollTraceLastSend, "hintJumps": String(result.hintJumps),
            "reverseSweepDrags": String(result.reverseSweepDrags),
            "contentEverMoved": StepTraceFormat.bool(result.contentEverMoved),
            "settleCapped": StepTraceFormat.bool(result.settleCapped),
            "elementFrame": StepTraceFormat.frame(result.element?.frame),
            "element": result.element.map(TapTargetGeometry.describe) ?? "none",
            "container": StepTraceFormat.frame(scrollTraceContainer),
        ]
        if let reason { facts["reason"] = reason }
        // 探索の向き(`direction` = 探索の指定の向き)と、`contentEverMoved` を初めて立てた読みの根(`contentMovedRoot`。`ScrollSearchEvidence.movedRoot`)
        facts["direction"] = step.direction ?? "up"
        for (key, value) in recordedEndFacts { facts[key] = value }
        if result.contentEverMoved, facts["contentMovedRoot"] == nil { facts["contentMovedRoot"] = "reverse-sweep" }
        trace(.scrollSearchEnd, facts: facts)
        return result
    }

    final class CoverHintBox {
        var hint: String?
        /// 最後に読んだ木でのスコープの理由(`scopeReasonHint`。無ければ "")
        var scope = ""
        /// 最初の払いが外から始まった、まだ送れる一覧(`SwipeSkippedLists`)。払った後の読みごとに更新する
        var skippedLists: SwipeSkippedLists?
        /// 最後にページへ聞いた時に、動く枠を払えなかった理由。払えたら nil へ戻る
        var heldPageAreas: WebPageLane.HeldAreas?
    }

    private func searchBody(step: FlowStep, recoverOnMiss: Bool, readingBackIn passedArea: ElementInfo?, cover: CoverHintBox,
                            phase: inout PhaseAccumulator) async throws -> ScrollSearchResult {
        // 始点の木で scrollFrame を容器へ切り替えることがある(enclosingScrollable)ので var
        var step = step
        let clock = ContinuousClock()
        let searchStart = clock.now
        // 動いた後に端へ着いた最初の時刻(書かれた waitSeconds: の起点。endWaitStart)
        var firstEndClaim: ContinuousClock.Instant?
        let direction = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        // 負値だと 0...(-1) が ClosedRange 生成で trap(クラッシュ)するため 0 で下限クランプ
        let maxSwipes = max(0, step.maxSwipes ?? tunables.defaultMaxSwipes)
        var viaXCUITest = false
        // この探索の動きが慣性を残したか = 見つけた後に空打ちを撃つ根拠(settleAfterFind)。ドラッグは常に残しうる側に数える
        var leftInertia = false
        var hintJumps = 0
        var settleCapped = false
        // 自己補正の材料(直前の周回のツリー)。**較正値は持たず毎周測り直す**
        var previousSnapshot: SnapshotResponse?
        var sentPlainSwipe = false  // 直前の周回の送りが向きどおりの払いか索引つきのドラッグ(端から離れた控えに使う)
        // 送る前の木(逆走査を開始位置で止める基準 = DR-189)
        var startSnapshot: SnapshotResponse?
        // 撃ったスワイプ数と、**振っても木が1文字も変わらなかった**連続回数。
        // 端に着いた後も上限まで振り続けるのは丸損なので、2周続けて変化が無ければ打ち切る
        // (1周で切らないのは、遅れて描画される行を「動かなかった」と誤断しないため)
        var swipes = 0 { didSet { scrollSwipesThisStep = swipes } }  // 投げて終わる経路(ブリッジの切断)でも撃った本数を execute の失敗文へ残す(`driverFailureTextNotingSentSwipes`)
        var targetSeenForward = false  // 前向きの読みに対象が一度でも居たか(逆走査で見つけた注記が「行き過ぎ」と言えるかの材料)
        var unmovedRounds = 0
        /// 既定の払いの始点が別の一覧(半分のシート)に落ちる間は、比べる一覧の見えている帯から払う(`unframedSwipeAvoidingOtherScrollable`)。
        /// 比べる一覧が端に着いたら false = 既定の払いへ戻す(対象が別の一覧の中の先にある画面のため)
        var avoidingOtherList = true
        var swipesAtLastTraceEntry = -1
        var lastTraceRound: Int?  // 直前に記録へ積んだ round(追加の送りの印の判定)
        // 最後に中身が動いた時刻。打ち切りの猶予(edgeClaimGraceAfterMove)の起点
        var lastMoveAt: ContinuousClock.Instant?
        // 打ち切りの理由文を分けるためだけの記録(ScrollSearchResult.contentEverMoved 参照)
        var contentEverMoved = false
        var contentSkipped = false   // ScrollSearchResult.contentSkipped
        var passedTextlessRows = PassedTextlessRows()
        // 飛び越しと数えた読みの回数と最初の1件(`scroll-search-end` の `skips`。足跡の行は件数の上限で切られるので終端の欄へも載せる)
        var skipCount = 0
        // 前向きの読みの組ごとの重なり = 逆走査を撃つかの材料(`ScrollRecoveryGeometry.reverseSweepWarranted`。DR-337)。
        // **中身を動かした送りの後の読みは全部ここへ積む**(積み漏れた送りは「通り過ぎていない」側へ黙って倒れる)
        var forwardOverlap = ScrollRecoveryGeometry.ForwardOverlap()
        var overlapNotedThisRead = false  // この読みの組を積んだか(動いたのに積まなかった組は下の「動いた」で測れない側に積む)
        func noteOverlap(_ covers: Bool?) {
            forwardOverlap.note(covers)
            overlapNotedThisRead = true
            noteEndFact("overlap", forwardOverlap.fact)
        }
        /// 2つの読みの重なり。窓は名指した容器(`area` の scrollFrame)か、無ければ動いた行を含む申告された容器。窓が無ければ nil
        func overlapWindow(_ before: SnapshotResponse, _ after: SnapshotResponse, area: FlowStep) -> FTRect? {
            let vertical = direction == .up || direction == .down
            return scrollContainer(step: area, in: after, vertical: vertical).flatMap({ ScrollGeometry.intersection($0, after.screen) })
                ?? ScrollTravel.movedRowsWindow(before: before, after: after, vertical: vertical)
        }
        func overlapAcross(_ before: SnapshotResponse, _ after: SnapshotResponse, area: FlowStep) -> Bool? {
            let vertical = direction == .up || direction == .down
            guard let window = overlapWindow(before, after, area: area) else { return nil }
            return ScrollTravel.overlapCoversRows(before: before, after: after, window: window, vertical: vertical)
        }
        /// 逆走査を撃たない(通り過ぎた根拠が無い)なら結果と足跡に残して true
        func noteSweepWithheld(_ result: inout ScrollSearchResult) -> Bool {
            guard !ScrollRecoveryGeometry.reverseSweepWarranted(overlap: forwardOverlap, contentSkipped: contentSkipped,
                                                                targetSeenForward: targetSeenForward) else { return false }
            result.reverseSweepWithheldNoOvershoot = true
            noteEndFact("reverseSweep", "withheld-no-overshoot")
            return true
        }
        var firstSkipFacts: String?
        func noteSkip(_ facts: String) {
            skipCount += 1
            firstSkipFacts = firstSkipFacts ?? facts
            noteEndFact("skips", ScrollSearchEvidence.skipsFact(count: skipCount, first: firstSkipFacts ?? facts))
            logSearchNote(facts)
        }
        // `contentEverMoved` を初めて立てる読みの根を足跡へ残す(`scroll-search-end` の `contentMovedRoot`。判定には使わない)
        func noteContentMoved(before: SnapshotResponse?, after: SnapshotResponse, site: String) {
            guard !contentEverMoved, let before else { return }
            noteEndFact("contentMovedRoot", "\(site) "
                + ScrollSearchEvidence.movedRoot(before: before, after: after, vertical: direction == .up || direction == .down))
        }
        // 記録が測った移動量の最大(ScrollSearchResult.measuredShiftWhileUnmoving 参照)
        var measuredShiftMax = 0.0
        // 最後の周回の読みで直前の1本が動かしたか(弾切れの文言だけが見る)
        var lastSwipeMoved = true
        var lastSwipeMovedBeyondJitter = true
        // 明示 scrollFrame の容器が探索の軸と違う軸にしか動かないと最初の木から言えるか(入れ子で払いが外側へ伝わる形)。
        // 動いたのは外側の一覧なので、逆走査(容器の推測は外側になる)を撃たず、失敗文でこの事実を言う
        var frameOtherAxis = false
        var truncatedDuringSearch = 0
        // スクロールした容器(中身が入れ替わった領域)。逆走査の刻みの基準
        var scrolledContainer: FTRect?
        // 跳躍で掴んだ枠(iOS)。跳躍が前後に共通の行を残さないと動いた容器を測れない = 他に逆走査の相手が採れないときだけ使う
        var hintDraggedArea: FTRect?
        // 横の探索の前に外側の縦の容器を送った回数(上限 2。送るたびに枠の位置が変わるので毎周測り直す)
        var bringIntoViewDrags = 0
        var bringIntoViewSentHeight: Double?  // 直前の寄せを撃ったときの枠の高さ(`ScrollGeometry.bringIntoView`)
        // 半開きシートを広げるドラッグを撃ったか(1 探索に 1 回。sheetExpandDrag の doc)
        var sheetExpandTried = false
        // 進む先の縁に付いた要素を見つけて同じ向きへ送り直したか(1 探索に 1 回。下の touchesLeadingEdge の分岐)
        var leadingEdgeNudged = false
        // 容器の進む先の縁で見えている部分に切り詰められた枠を見つけて、もう1本送ったか(1 探索に 1 回。`ContainerEndSliver`)
        var containerEndSliverSent = false
        var containerEndDrag: (frame: FTRect, jump: Double)?  // 直前に送った縁の寄せ(次に見つけた周で、動いた距離を頼んだ距離と比べる)
        // 上端の帯の下の対象を出すドラッグを撃ったときの中心の y(下へ動いた間だけ撃ち直す = 動かなければ見つかったにする)
        var topEdgeSentCentreY: Double?
        var modalGateChecked = ModalGateState()  // `modalGateOnce`
        // 見切れの寄せ(下の isClippedByViewport 分岐)を撃った直後の周回か・寄せを撃っても木が変わらなかった連続回数。
        // 容器の外(キーボードの下・固定バー)にある対象は、寄せを何本撃っても可視域へ入らず maxSwipes まで空振りしていた
        var justSentClipRecovery = false
        var clipRecoveryUnmoved = 0
        var clipRecoveryOnlyForBand = false  // 直前の寄せの理由が当たり判定の帯だけ(窓の縁は越えていない)
        var clipRecoveryKeepsMiddle = false  // 縁の近くからの寄せは動かず、中ほどからの寄せは動いた = 以後も中ほどから(戻すと1本おきに空振りして本数を使い切る)
        // 見切れの寄せ(clip-recovery-drag / clip-recovery-swipe)を撃った本数。寄せの後も縁をはみ出したまま見つかった回の注記の材料
        var clipRecoverySent = 0
        // 直前の寄せで対象の枠が探索の軸に動いたか(中身だけが動き、対象は固定のバー等 = 寄せても入らない)。寄せていなければ nil
        var clipRecoveryMovedTarget: Bool?
        var pastBudgetRecoveries = 0  // maxSwipes を使い切った後に送った寄せ(`PastBudgetRecovery`)
        var dragRefusedBesidePressables = false  // この探索で寄せのドラッグを押せる要素の脇で断った(以後この探索では払いも撃たない)
        // 寄せを撃った時点の対象と画面(次の読みで居なくなったかを見る。読んだら捨てる)
        var clipRecoveryTargetBeforeSend: ElementInfo?
        var clipRecoveryScreenBeforeSend: FTRect?
        // 探索を始めた時点で木が名乗っていたアプリ。Android は木の持ち主が前面と一緒に替わるので、
        // 打ち切るときの「前面は探索の対象のままか」を現在の木ではなくこちらで引く(frontAppIfSessionAppLeft)
        var searchBundleID: String?
        // 2周目以降の木で、持ち主が基準から変わっていた最初の周回(ScrollSearchResult.ownerChangedDuringSearch)
        var ownerChanged: (bundleID: String, round: Int)?
        // 始点の木が起こしたアプリでなく別のアプリのものだったときの持ち主(startOwnerOtherThanLaunched)。基準(searchBundleID)は
        // 起こしたアプリのまま(前面を離れた検知のため)だが、この持ち主のままなのは「途中で替わった」ではない
        var startedOnOther: String?
        // 途中のアプリの消失を照会した直近の木の持ち主(替わったときだけ照会する)
        var lastCheckedOwner: String?
        // 動いたかの比較(端・弾切れの判定)。**容器の中だけ**を比べる(領域は `SearchContentRegion.region`: 名指し → 申告された容器 → 形から採った容器) ——
        // 容器の外の動き続ける表示(時計・カウンタ)を「動いた」と数えると端を検知できず、動かなかった探索で撃たない
        // はずの逆走査まで走って一覧が先頭へ戻された。領域が採れない画面だけ木全体
        // 枠なしの払いが動かず、唯一の scrollable の中で払い直して動いたら、以降の探索はその容器を枠にして続ける
        var searchStep = step
        var containerRedirectTried = false
        var webPageAtTop = false  // ブラウザのページが「上へはもう動かない」と答えた = 引っ張って再読み込みになる払いを足さない
        var redirectedArea: ElementInfo?  // 払い直した容器(送るたびに今の木で枠を引き直す)
        var skippedArea: ElementInfo?  // 飛び越しの後に払っている一覧。前向きの探索では枠を追わない(ページごと動く内側の一覧を追うと払いが細る)
        var readingBack = passedArea  // `rereadPassedRows` の一覧。枠は毎周引き直す。途中で同じ一覧と言えなくなれば nil のまま
        /// 通り過ぎた行を読み直せる一覧(`ScrollSearchResult.passedRowsArea`)
        func passedRowsArea() -> ElementInfo? {
            passedArea != nil ? readingBack : [skippedArea, redirectedArea].compactMap { $0 }.first { $0.frame == searchStep.scrollFrameRect }
        }
        var refusedSend: RefusedSearchSend?  // 直前の枠つきの送りを in-app の容器が断った(`confirmRefusedSendByFinger`。確かめるのは1探索に1回)
        var refusalConfirmed = false, sendsByFinger = false
        defer { if sendsByFinger { pathSwipeFallbackLatched = false } }
        // キーボードが容器の下部を覆ったまま動かなかった探索・下端を押さえたまま本数を使い切りかけた探索で、閉じてやり直すのは1回だけ
        var keyboardRetryTried = false
        // 1回だけの閉じ直しをどの経路が使い、どうなったか(`keyboard-pinched-check` の材料。判定には使わない)
        var keyboardRetryBy: String?
        // 下端を押さえられた一覧の高さと、閉じられなかったときに試したこと(失敗文が「maxSwipes を上げろ」だけで終わらないため)
        var keyboardHeldAreaNotClosed: (extent: Double, tried: String)?
        var searchStepBeforeAreaFrames: FlowStep?  // 払い直し・飛び越しで枠を立てる前の searchStep(キーボードを閉じたら戻す)
        var keyboardRescueNotClosed: String?
        var keyboardClosedAndRecounted = false  // 閉じて本数を数え直した(失敗文が払った本数の多さの理由を取り違えないため)
        // 直前の送りをページの中の枠に置いた回の、その枠。既定の比べる領域(画面中央の下の容器)は別の一覧のことがあり、送った枠の動きが見えない。
        // `alone` = ページは動かないとページが答えた回(枠の中だけを比べる = 枠の外の時計を数えない)。偽 = 枠の端でページが動きうるので既定の領域も比べる
        var sentPageArea: (frame: FTRect, alone: Bool)?
        func sentStep() -> FlowStep {
            guard let sentPageArea else { return searchStep }
            var framed = searchStep
            framed.scrollFrameRect = sentPageArea.frame
            return framed
        }
        let sameSearchContent: (SnapshotResponse, SnapshotResponse) -> Bool = { earlier, now in
            (sentPageArea?.alone == false ? [sentStep(), searchStep] : [sentStep()]).allSatisfy {
                SearchContentRegion.sameContent($0, earlier, now, comparable: ScrollMotionEvidence.comparable)
                    || DeclaredEndStill.onlyTextChanged(earlier, now, step: $0, finger: direction, isAndroid: self.isAndroid)
            }
        }
        // この周の読みまで含めて中身が動いたか。`contentEverMoved` は周回の後ろで立つので、寄せのドラッグと見つけた回はここを通す
        func movedByThisRead(_ current: SnapshotResponse) -> Bool {
            ScrollSearchVerdict.contentMoved(everMoved: contentEverMoved, previous: previousSnapshot, current: current, same: sameSearchContent)
        }
        // while で回すのは、書かれた waitSeconds: の待ちの周回に払いの回数(maxSwipes)を使わせないため
        var attempt = -1; var declaredTopRetries = 0  // 申告の上端の待ち・名指しの枠を隠すキーボードを閉じて、払わずに読み直した回数(払いの周回に数えない = attempt を戻す)
        var readOnce = false  // 最初の読みを済ませたか。本数の数え直しで attempt が 0 へ戻っても、最初の読みの準備はやり直さない
        // 直前の払いが木を動かしたか(動かさなかった払いは数えない = ScrollSearchBudget)。周回ごとに戻す = 比べていない周回の払いは数える
        var previousSwipeMoved = true
        // 容器に満たない払いの端数(ScrollSearchBudget.weight)。払った後の最初の読みで1回だけ量り、その周回のうちに戻す(最後の端数も上限に効く)
        var swipeAwaitingWeight = false
        var scrimStartName: String?
        var budgetCredit = 0.0
        var costPerPoint: Double?  // 窓を超えた払いから容器の大きさの払いへ替えた探索の数え方(`ScrollSearchBudget.weight(moved:costPerPoint:stroke:)`)
        var frameContentSeen = false  // 払う枠の中に一度でも中身が見えたか(`BlankAreaTravel.waitsBeforeTravelling`)
        var swipesFromPageEdge = false  // 内側の一覧に払いを取られ、ページの縁から払っている
        var innerListOfTarget: FTRect?  // 直前の1本が対象ごと送った、ページの中の一覧(`WebPageLane.innerAreaCarryingTarget`)
        var innerListUntried = false  // 縁からの払い直しで分かった一覧の中をまだ引いていない(払い直しの後の読みは「不変」と数えるので、不変の回数では分けられない)
        var swipesTakenByInnerList = 0  // ページの内側の一覧だけを送った払いの数。本数を使い切ったら、その分を縁から払い直す
        let strokeRatio = 1 - FTScrollDefaults.startMarginRatio(intent: .search, vertical: direction == .up || direction == .down)
            - FTScrollDefaults.endMarginRatio(intent: .search, vertical: direction == .up || direction == .down)
        scrollSearchBuriedByOuterList = false; scrollSearchTargetShelf = nil; scrollSearchUnderKeyboard = false; scrollSearchOnlyAreaSwept = nil
        scrollSearchBuriedCover = nil; modalAtSearchStart = nil; androidCoverAtSearchStart = nil; scrimAtSearchStart = nil; searchOpenCover = nil; searchStartTreeHasList = true
        scrollSearchOffscreen = nil; scrollSearchOutsideFrame = nil
        scrollSearchClipRecoveryVanished = false
        scrollSearchRelativeDrift = RelativeTargetDrift()
        scrollSearchTrace = []
        // 払いの出口がキーボードを閉じた回は、閉じる前の軌跡で払わない(閉じて見えた対象を通り越す = notExist が緑になる)。
        // 次の周で対象を照合し、無ければその木から軌跡を作り直す。払いを1本も挟まずに2回は止めない(閉じ直しで回り続けない)
        var keyboardHeldAtSwipes: Int?
        var keyboardFrameReopenTried = false  // キーボードで木から消えた名指しの枠を、閉じて引き直すのは1回だけ
        /// 閉じた後の木から周回をやり直す(払いの周回は使わない・閉じた動きは払いの移動に数えない)。戻り値 = 画面が変わったので止める結果
        func lookAgainAfterKeyboardClose(_ closed: SnapshotResponse, before: SnapshotResponse) -> ScrollSearchResult? {
            if let keyboard = KeyboardOcclusion.swipeBlockedFrame(in: before),
               let stopped = keyboardCloseStoppedSearch(step: step, closedNote: "closed the keyboard", before: before, keyboard: keyboard,
                                                        after: closed, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
            if keyboardHeldAtSwipes != nil {
                scrollSearchTrace.append("the soft keyboard came back after a swipe (the swipe may have started on a text input)")
            }
            step = NamedScrollFrame.reframed(step, before: before, after: closed)
            searchStep = NamedScrollFrame.reframed(searchStep, before: before, after: closed)
            // Android の既定の払いは画面の比で長さが決まる = キーボードの出ていた画面の低い一覧より長く、行を飛び越す。
            // 唯一の一覧があるならその中を払う(複数なら当てない。払うと値が変わるホイールと、Web のページの中の列は除く)
            if isAndroid, direction == .up || direction == .down, searchStep.scrollFrame == nil, searchStep.scrollFrameRect == nil,
               let list = ContainerGeometry.uniqueListContainer(in: closed, vertical: true), !ContainerRedirect.changesValueWhenSwiped(list),
               !closed.elements.contains(where: { $0.type == "webView" && $0.ref != list.ref && TapTargetGeometry.frameContains($0.frame, list.frame) }) {
                if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                searchStep.scrollFrameRect = list.frame; skippedArea = list
            }
            keyboardHeldAtSwipes = swipes
            previousSnapshot = nil; unmovedRounds = 0; declaredTopRetries += 1; attempt -= 1
            if swipes == 0 { startSnapshot = closed }
            return nil
        }
        while attempt < maxSwipes {
            attempt += 1; let firstRead = !readOnce; readOnce = true  // 最初の読みの準備(基準・始点の断り・関所)は1度だけ
            previousSwipeMoved = true
            // **1周目だけは静止を待ってから撮る**。直前の操作がプログラム的なアニメーションスクロール(「先頭へ」等)だと、ブリッジの整定はすり抜けることがあり(アニメが始まる前に
            // 「変化なし」と判定される)、動く前のツリーで解決すると **古い座標をタップして別の要素が選ばれる**(CMP で実測。ステップは成功のまま = 黙って誤った結果)。2周目以降はスワイプ後の
            // settleAfterScroll / settledSignature が既に待っているので素取得でよい
            var snapshot: SnapshotResponse
            if firstRead {
                snapshot = try await settledSignature(phase: &phase).snapshot
                // **直前の type のキーボードを、探索が判断する前に待つ**(ロケータ解決の段より先に探索が走るため)。
                // 待たないと、上がる前のキーボード(画面の外の申告)の木で「見えている」と判断して送らず、その後に上がった
                // キーボードの下へ対象が入る(E2EX-iOS xcuitest 入力の種類 S0040: 日本語キーボードは /type の後 約 1.3 秒で上がり、
                // select(#txt_bottom_echo, scroll: .down) が送らずに止まって可視性検証で赤。この Mac で 5/5)
                snapshot = try await consumePendingTypeKeyboardCheck(snapshot, phase: &phase)
                // hideKeyboard の後も同じ(閉じかけのキーボードの木で判断すると、要らない送りや早すぎる停止になる)
                snapshot = try await consumePendingHideKeyboardWait(snapshot, phase: &phase)
                searchBundleID = Self.searchBaselineBundleID(treeSession: snapshot.sessionBundleID, launched: launchedBundleID)
                lastCheckedOwner = snapshot.sessionBundleID
                reconcileLiftedModal(snapshot, searchStep: &searchStep)
                // 起こしたアプリの記録が消えた後(terminateApp / removeApp / home の後)は対象アプリを基準に比べる
                // (基準が無いと門が働かず、ランチャーを払って通知のシェードを開いた = 33周目 amax F1・F2)
                startedOnOther = Self.startOwnerOtherThanLaunched(treeSession: snapshot.sessionBundleID, launched: startBaselineBundleID)
                // 始点の木が、プロセスの居ないアプリに代わって前面へ出た別アプリのものなら、その画面を払わず断る(AppProcessGone)
                if let gone = await appGoneFailure(owner: snapshot.sessionBundleID) { searchReportedAppGoneThisStep = true
                    return ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                              hintJumps: hintJumps, swipes: swipes, appGone: gone)
                }
            } else {
                let start = clock.now
                // **スワイプ直後は必ずキャッシュを捨てて撮る**(Android のみ実費。iOS は素通し)。
                // ブリッジの整定(a11y の静穏待ち)を通っても、**Compose の a11y ツリーは
                // 数十 ms 遅れて公開される** —— 応答時点の素の snapshot が**スワイプ前の位置**を
                // 返す瞬間があり(実測: 4回中2回。素=row_01 / refresh=1=row_06)、
                // 古いツリーで探索を続けると「動かなかった」と誤認する・見つけた要素が直後の
                // 解決で消える(`cannot resolve the locator` として現れる)。
                // 検証系の期限切れ直前の1回とは別で、ここは**毎周払う**必要がある
                snapshot = try await freshSnapshot(.afterOwnMove)
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                // **探索の途中でアプリが落ちたら、そこで止める**(0回目だけの確かめでは、落ちた後もランチャーの上で払い続けて
                // 上向きの払いでシェードを引き下ろし、失敗文はシェードを名指した = 15周目 amax F1)。**割り込みを閉じる前に**見る
                // (落ちた後の別アプリの画面のボタンを、登録した割り込みの処理が押さないように = 0回目と同じ順)。
                // 聞くのは木の持ち主が前の回から替わったときだけ(別のアプリで正当に探す間、毎回プロセスを照会しない)。
                // 生きていれば(システムの画面が一時的に前に出ただけ)従来どおり続ける
                if let base = searchBundleID, !base.isEmpty, let owner = snapshot.sessionBundleID, !owner.isEmpty,
                   owner != base, owner != lastCheckedOwner {
                    lastCheckedOwner = owner
                    if await appGoneFailure(owner: owner) != nil { searchReportedAppGoneThisStep = true
                        return ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                  hintJumps: hintJumps, swipes: swipes,
                                                  appGone: AppProcessGone.messageAfterSearch(
                                                    launched: launchedBundleID ?? base, owner: owner, sentSwipes: swipes))
                    }
                }
                if let closed = modalClosedBySearchResult(snapshot, previous: previousSnapshot, step: step, base: searchBundleID, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return closed }
            }
            let dismissalsBeforeRead = interruptDismissals.values.reduce(0, +)
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 上限で間引かれた木に対象が居ないなら、送る前に天井で撮り直す(見えている行が木から落ちたまま通り過ぎる。iPad の Web の1画面で実測)。
            // 以後の周は最初から天井(`elementLimitCeilingLatchedThisStep` の doc)
            if snapshot.truncatedCount > 0, !elementLimitCeilingLatchedThisStep, ScrollFrameResolution.searchMatch(step, in: snapshot).match == nil {
                elementLimitCeilingLatchedThisStep = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: false, phase: &phase)
            }
            // 割り込みの処理が閉じた物は払いが閉じたのではない(`swipeClosedCoverResult` を掛けない)
            let interruptionClosedThisRead = interruptDismissals.values.reduce(0, +) != dismissalsBeforeRead
            // **払い直した容器の枠は毎周引き直す**(縮むヘッダが動くと一覧の枠も変わり、古い枠の始点はヘッダに乗って動かないのを端と読む。
            // 端送りと同じ `sameAreaNow`)。枠が戻された回(キーボードを閉じた)と、申告の無い WebView への払い直しは引き直さない
            if let area = redirectedArea, area.scrollable == true, searchStep.scrollFrameRect == area.frame,
               let current = ContainerRedirect.sameAreaNow(as: area, in: snapshot, step: searchStep,
                                                           vertical: direction == .up || direction == .down, finger: direction) {
                redirectedArea = current
                searchStep.scrollFrameRect = current.frame
            }
            // 読み直しでは、古い枠のままだと、開いたヘッダの裏の行を窓の中で見たと数え、始点がヘッダに乗って動かないのを端と読む
            if let area = readingBack {
                readingBack = searchStep.scrollFrameRect != area.frame ? nil
                    : ContainerRedirect.sameAreaNow(as: area, in: snapshot, step: searchStep,
                                                    vertical: direction == .up || direction == .down, finger: direction)
                if let now = readingBack { step.scrollFrameRect = now.frame; searchStep.scrollFrameRect = now.frame }  // 最初の読みの後に searchStep は step へ戻る
            }
            let readRound = attempt + declaredTopRetries  // 失敗文の round もこの値(払いの重みで attempt を戻す前の番号 = `read rN` の札と同じ)
            logSearchRead("read r\(readRound)", snapshot, container: SearchContentRegion.region(searchStep, in: snapshot))
            if ScrollTravel.needsText(step) {
                passedTextlessRows.read(snapshot, after: previousSnapshot, finger: direction,
                                        window: previousSnapshot.flatMap { overlapWindow($0, snapshot, area: searchStep) })
            }
            cover.skippedLists?.read(snapshot)
            // 枠を書かない横の払いが画面を替えた(戻る身振りになった)なら、解決も次の払いもしない。戻る身振りは指が右だけ
            if swipes > 0, !interruptionClosedThisRead, direction == .right,
               step.scrollFrame == nil, step.scrollFrameRect == nil, searchStep.scrollFrameRect == nil, let startSnapshot,
               let stopped = swipeChangedScreenStop(step: step, before: startSnapshot, after: snapshot,
                                                    viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
            // 明示 scrollFrame を XCUITest の木で解く(DR-241)のは、この周の案内(cover.scope)を作る前
            if firstRead {
                try await rereadWhileModalTreeIsEmpty(&snapshot, phase: &phase)  // 以降の判断(関所・案内)は読み直した木で
                step = await scrollFrameFromXCUITestTree(step, inApp: snapshot,
                                                         vertical: direction == .up || direction == .down, phase: &phase)
                searchStep = step
            }
            // 名指しの枠がキーボードのせいで木から消えている回は、閉じて引き直してから判断する(断る前)。XCUITest の木で解ける枠は
            // 上で解いてある(先に閉じると、閉じずに払えた画面でキーボードを閉じる)
            if !keyboardFrameReopenTried, step.scrollFrameRect == nil,
               ScrollFrameResolution.searchMatch(step, in: snapshot).match == nil,
               let reopened = try await snapshotRevealingNamedFrame(step: step, in: snapshot, phase: &phase) {
                keyboardFrameReopenTried = true
                snapshot = reopened
                previousSnapshot = nil; unmovedRounds = 0
                if swipes == 0 { startSnapshot = reopened }
                if firstRead {
                    step = await scrollFrameFromXCUITestTree(step, inApp: snapshot,
                                                             vertical: direction == .up || direction == .down, phase: &phase)
                    searchStep = step
                }
            }
            cover.hint = Self.coverReportHint(snapshot)
            cover.scope = Self.searchScopeHint(step, snapshot.elements, isAndroid: isAndroid, framework: uiFramework)
            if firstRead { startSnapshot = snapshot }
            if firstRead { recordSheetScrimAtSearchStart(snapshot) }  // 暗幕はどの送り(寄せ・跳躍を含む)より前のこの読みで控える
            // 相手が前面のアラートの中なら1本も払わない。`notExist`(`recoverOnMiss: false`)は対象外
            if firstRead, recoverOnMiss, await targetIsOnAlertBeforeSearch(step: step, in: snapshot, phase: &phase) {
                return ScrollSearchResult(found: true, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
            }
            // 枠を書かない探索で、スコープの最内の容器が払う軸に動く scrollable なら、それを scrollFrame にする(毎回の読みで解き直され、消えたら `scrollFrameGone`)
            if firstRead, step.scrollFrame == nil, step.scrollFrameRect == nil,
               let implicit = ScopeScrollFrame.implicitFrame(locator: step.locator, in: snapshot, vertical: direction == .up || direction == .down) {
                step.scrollFrame = implicit
                searchStep = step
                if pendingScrollFrameNote == nil { pendingScrollFrameNote = ScopeScrollFrame.note(frame: implicit) }
            }
            // scrollFrame が行(自身は scrollable でない)なら、それを収める容器の中を払う。行は中身と一緒に動いて払う場所が細くなる
            if firstRead, step.scrollFrameRect == nil, let frameLocator = step.scrollFrame,
               let named = ScrollFrameResolution.resolve(frameLocator, in: snapshot, vertical: direction == .up || direction == .down),
               let container = ScrollFrameResolution.enclosingScrollable(of: named, in: snapshot.elements,
                                                                       vertical: direction == .up || direction == .down) {
                step.scrollFrame = nil
                step.scrollFrameRect = container.frame
                searchStep = step
                if pendingScrollFrameNote == nil {
                    pendingScrollFrameNote = ScrollFrameResolution.enclosingScrollableNote(
                        frame: StepTraceFormat.rect(named.frame), container: container)
                }
            }
            if !firstRead, ownerChanged == nil, let base = searchBundleID, !base.isEmpty,
               let owner = snapshot.sessionBundleID, !owner.isEmpty, owner != base, owner != startedOnOther {
                ownerChanged = (owner, attempt + declaredTopRetries)
            }
            // **割り込みの処理の後も木の持ち主が基準のアプリでなく、前面が探索の対象のアプリでないと確かめられたら、そこで止める**
            // (途中で外から HOME を押された探索が、ランチャーの上で 7〜12 回払ってシェードを引き下ろした)。止めるのは前面の照会が
            // 「対象のアプリが居ない」と答えたときだけ(答えない・前面にいる・一時的なシステムの画面は従来どおり続ける)
            if !firstRead, let base = searchBundleID, !base.isEmpty,
               let owner = snapshot.sessionBundleID, !owner.isEmpty, owner != base,
               let front = await frontAppIfSessionAppLeft(base, tree: snapshot) {
                var left = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                              hintJumps: hintJumps, swipes: swipes,
                                              maxTruncatedDuringSearch: truncatedDuringSearch)
                // 持ち主の替わり(`ownerChangeFact` =「戻ってきたかもしれない」)は載せない: 前面に無いと確かめた後なので食い違う
                left.appLeftForeground = front
                return left
            }
            // **新しい要素が無く枠が違うなら、整定してから比べる**(払いの直後の1枚は端のバウンスの途中かもしれない。全部が収まる一覧を
            // 「まだ動いていた」と読んで maxSwipes まで回り逆走査まで撃っていた。ScrollSearchBounce)。顔ぶれが変わる普通のスクロールには掛からない
            if let earlier = previousSnapshot, !sameSearchContent(earlier, snapshot),
               ScrollSearchBounce.mayBeBouncing(
                   SearchContentRegion.contentElements(SearchContentRegion.region(sentStep(), in: earlier), earlier.elements),
                   SearchContentRegion.contentElements(SearchContentRegion.region(sentStep(), in: snapshot), snapshot.elements)) {
                let unsettled = snapshot
                snapshot = try await settledSignature(phase: &phase).snapshot
                // 読み直した木でも、覆いが閉じていないかを見る(閉じる途中の読みの後に差し替わると、次の周は閉じた後どうしを比べる。
                // 途中の読みで暗幕の形が先に崩れた回は、途中の読みとの差では言えないので、払う前の読みとも比べる)
                if let closed = modalClosedBySearchResult(snapshot, previous: unsettled, step: step, base: searchBundleID, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
                    ?? modalClosedBySearchResult(snapshot, previous: earlier, step: step, base: searchBundleID, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return closed }
            }
            // **キーボードの実効矩形は周回ごとに引き直す**(整定待ち中に閉じることがある)。
            // hintDrag/slowDrag の viewport クリップと、末尾の keyboardFrame 注記の両方で使う
            let effectiveKeyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame,
                                                              in: snapshot.elements, screen: snapshot.screen).frame
            let dragBlocked = KeyboardOcclusion.swipeBlockedFrame(in: snapshot)
            // **周回ごとに記録する**(最終木では消えている情報。ScrollSearchResult の宣言参照)
            truncatedDuringSearch = max(truncatedDuringSearch, snapshot.truncatedCount)
            if firstRead {
                frameOtherAxis = ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: step, in: snapshot, vertical: direction == .up || direction == .down)
            }
            var movedContainerThisRead: FTRect?
            if let previousSnapshot {
                movedContainerThisRead = ScrollTravel.changedContentContainer(before: previousSnapshot,
                                                                 after: snapshot)
                    ?? ScrollTravel.movedContentContainer(before: previousSnapshot, after: snapshot,
                                                  vertical: direction == .up || direction == .down)
                scrolledContainer = movedContainerThisRead ?? scrolledContainer
                scrollTraceContainer = scrolledContainer
                if !interruptionClosedThisRead { declaredEdgeDeparture.scrolledContent.record(before: previousSnapshot, after: snapshot) }
            }
            if sentPlainSwipe, !interruptionClosedThisRead, let previousSnapshot {
                declaredEdgeDeparture.record(step: searchStep, before: previousSnapshot, after: snapshot, finger: direction)
            }
            sentPlainSwipe = false
            if justSentClipRecovery, let previousSnapshot {
                if !interruptionClosedThisRead, let stopped = clipRecoveryChangedScreenStop(step: step, before: previousSnapshot, after: snapshot, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }  // 割り込みを閉じた読みは閉じた押しの変化かもしれない
                let still = ContentSignature.of(previousSnapshot.elements) == ContentSignature.of(snapshot.elements)
                    || (clipRecoveryOnlyForBand && clipRecoveryTargetBeforeSend.map { HitTestedEdgeBand.stayedPut($0, in: snapshot.elements) } == true)
                if !still, clipRecoveryUnmoved > 0 { clipRecoveryKeepsMiddle = true }
                clipRecoveryUnmoved = still ? clipRecoveryUnmoved + 1 : 0
            }
            justSentClipRecovery = false
            // **1回の移動量が容器を超えると要素を飛び越す**(スクロール探索は行き過ぎた要素を
            // 拾い直さない)。実測して超えていたら次の刻みを詰める。
            //
            // **基準は画面ではなく容器**: 画面の高さを基準にすると、容器は定義上それより小さいので
            // **ほぼ発火しない** —— PT-3.18(f) の実測では SwiftUI は 1 スワイプ 681pt に対し
            // 画面基準の閾値 0.8×874=699pt で素通りする一方、リストの可視高は 492pt =
            // **1.38 倍の超過**(いちばん取りこぼす SUT で無効になる)。
            //
            // **効くのは `scrollFrame` を書いた経路だけ**。刻みを縮める唯一の口は `spanScale` →
            // `scrollPath` で、あちらは領域未指定なら nil を返してブリッジ既定に任せるため。
            // 既定経路の飛び越しをホスト側で塞ぐには座標スワイプを常用するしかなく、それは
            // 2度撤回済み(PT-3.19)。**ここを既定経路へ広げないこと**(例外は飛び越しを観測した後だけ容器の大きさへ切り替える DR-263 = 下の skippedThisRead)
            let vertical = direction == .up || direction == .down
            // 記録に添える移動量(前の回と重なっていたか = 飛び越しの有無を後から読むための測る口。端・飛び越しの判定には使わず、払いの回数の重みにだけ使う)
            var travelTrace = ""
            var skippedThisRead = false
            var passedWindow: FTRect?  // 動いた行は木に残っているが、窓の長さを超えて読んでいない行を通り過ぎた読みの、その窓
            var passedCostPerPoint: Double?
            overlapNotedThisRead = false
            if let previousSnapshot {
                // searchStep = 払い直した容器を持つ(scroll-redirected-to-container の後は画面ではなくその容器で量る)
                let namedContainer = scrollContainer(step: searchStep, in: snapshot, vertical: vertical)
                let container = namedContainer.flatMap { ScrollGeometry.intersection($0, snapshot.screen) } ?? snapshot.screen
                let extent = vertical ? container.height : container.width
                // 記録に書く分母だけ。窓(ダイアログ)の中の一覧を枠なしで探すときは一覧の長さで量る(判定は上の `extent`)
                // 端に居て文字だけが変わった読み = 中身の入れ替わり(飛び越し)と数えない
                let endHeld = DeclaredEndStill.onlyTextChanged(previousSnapshot, snapshot, step: sentStep(), finger: direction, isAndroid: isAndroid)
                let shownExtent = ScrollTravelExtent.shown(
                    vertical: vertical, container: namedContainer,
                    window: snapshot.activeWindowFrame, region: SearchContentRegion.region(searchStep, in: snapshot), screen: snapshot.screen)
                // 突き合わせに使う前後の木。動いた共通の要素が貼り付く見出しだけなら、見出しを外す(行は1つも共通でない)
                let rows = (vertical ? ScrollTravel.withoutPinnedHeaders(before: previousSnapshot, after: snapshot) : nil)
                    ?? (before: previousSnapshot, after: snapshot)
                if let travel = ScrollTravel.measuredTravel(before: rows.before, after: rows.after, vertical: vertical) {
                    let moved = ScrollTravel.measuredTravel(before: rows.before, after: rows.after, vertical: vertical,
                                                    ignoringUnmoved: true) ?? travel
                    let heading = Self.measuredContentDirection(before: rows.before, after: rows.after, vertical: vertical)
                        .map { ", content went \($0)" } ?? ""
                    measuredShiftMax = max(measuredShiftMax, moved)
                    if !heading.isEmpty {
                        noteOverlap(overlapAcross(previousSnapshot, snapshot, area: searchStep))
                        if let window = overlapWindow(rows.before, rows.after, area: searchStep),
                           ScrollTravel.passedUnreadRows(before: rows.before, after: rows.after, window: window, vertical: vertical,
                                                         needsText: ScrollTravel.needsText(step)) {
                            passedWindow = window
                            passedCostPerPoint = extent > 0 && moved > 0
                                ? ScrollSearchBudget.weight(travelRatio: moved / extent, strokeRatio: strokeRatio) / moved : nil
                            contentSkipped = true; skippedThisRead = true
                            noteSkip(ScrollSearchEvidence.skipFacts(label: "r\(readRound)", before: previousSnapshot, after: snapshot, by: "past-window"))
                        }
                    }
                    // 共通に残ったのが動かない要素だけで、容器に新しい要素が出た = 中身が入れ替わった(吸着するページャ等)。「moved 0」と書かない
                    let replaced = !endHeld && heading.isEmpty && (ScrollTravel.contentReplaced(before: rows.before, after: rows.after, region: container)  // ラベルが1つも共通しない読みも飛び越し(`labelsShareNone`)
                        || ScrollTravel.labelsShareNone(before: previousSnapshot, after: snapshot, region: container))
                    if replaced {
                        contentSkipped = true; skippedThisRead = true
                        noteSkip(ScrollSearchEvidence.skipFacts(label: "r\(readRound)", before: previousSnapshot, after: snapshot, by: "replaced"))
                        noteOverlap(false)
                    }
                    let unmatched = !endHeld && !replaced && heading.isEmpty && ScrollTravel.labelsChanged(before: previousSnapshot, after: snapshot, region: container)
                    if unmatched { noteOverlap(nil) }
                    travelTrace = replaced
                        ? " (moved ? of \(Int(saturating: shownExtent.rounded())) — the content was replaced: only elements that did not move"
                            + " are in common with the previous read)"
                        : unmatched
                        ? " (moved ? of \(Int(saturating: shownExtent.rounded())) — the labels in the scroll area changed, but no element that moved"
                            + " could be matched with the previous read)"
                        : " (moved \(Int(saturating: moved.rounded())) of \(Int(saturating: shownExtent.rounded()))\(heading))"
                    // 動いた要素が無い(heading が nil)なら量らない: 容器ぶん以上動いて行が入れ替わった払いは、共通に残るのが動かない要素(容器自身・固定ヘッダ)だけになり「0 動いた」と読める = 1本と数える側(nil)へ倒す
                    if swipeAwaitingWeight, extent > 0, heading != "" {
                        attempt = ScrollSearchBudget.attemptAfterMovedSwipe(
                            attempt: attempt,
                            weight: costPerPoint.map {
                                ScrollSearchBudget.weight(moved: moved, costPerPoint: $0, stroke: lastScrollPathScreen?.path.distance ?? 0)
                            } ?? ScrollSearchBudget.weight(travelRatio: moved / extent, strokeRatio: strokeRatio),
                            credit: &budgetCredit)
                    }
                    if travel > extent * Self.travelCeilingRatio {
                        spanScale = max(Self.minSpanScale, spanScale * Self.spanShrinkFactor)
                    }
                } else {
                    // 前後の両方に identifier の付いた要素があったのに共通のものが無い周だけ数える(id の無い画面は量れない ≠ 入れ替わった)
                    if !endHeld, ScrollTravel.hasIdentifiedElement(rows.before), ScrollTravel.hasIdentifiedElement(rows.after) {
                        contentSkipped = true; skippedThisRead = true
                        noteSkip(ScrollSearchEvidence.skipFacts(label: "r\(readRound)", before: previousSnapshot, after: snapshot, by: "no-common"))
                        noteOverlap(false)
                    } else if !endHeld, !ScrollTravel.labelledFramesUnchanged(before: previousSnapshot, after: snapshot, region: container) {
                        noteOverlap(nil)
                    }
                    travelTrace = endHeld || ScrollTravel.labelledFramesUnchanged(before: previousSnapshot, after: snapshot, region: container)  // 鍵の無い木で同じ = 動いていない(r4 imax F4)
                        ? " (moved 0 of \(Int(saturating: shownExtent.rounded())))" : " (moved ? of \(Int(saturating: shownExtent.rounded())) — no element in common with the previous read)"
                }
                swipeAwaitingWeight = false
                // 枠なしの縦の探索で1本が共通の行を残さないほど送った(飛び越した)なら、以後の払いは比べている容器の大きさで撃つ(DR-263)。
                // 既定の払いを常に容器基準にする案は2度撤回(PT-3.19 = 届く距離が縮む)ので、飛び越しを観測した探索だけ。
                // 別の一覧(半分のシート)を避けて払う形(`unframedVisibleBandAboveOtherScrollable`)は枠を立てると避けが外れるので切り替えない
                // 動いた行の窓が分かっている読みはその容器(横向きの低い一覧は画面の中央を含まず、中央の下の容器からは引けない)
                if skippedThisRead, vertical, step.scrollFrame == nil, step.scrollFrameRect == nil, searchStep.scrollFrameRect == nil,
                   unframedVisibleBandAboveOtherScrollable(step: searchStep, intent: .search, in: snapshot) == nil,
                   let declared = DeclaredScrollEdge.containerWithWindow(passedWindow, before: previousSnapshot, in: snapshot)
                       ?? DeclaredScrollEdge.skippedSearchContainer(step: searchStep, before: previousSnapshot, in: snapshot, moved: movedContainerThisRead) {
                    if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                    searchStep.scrollFrameRect = declared.frame; skippedArea = declared
                    costPerPoint = passedCostPerPoint
                    noteEndFact("containerSwitch", ScrollSearchEvidence.containerSwitchFact(declared.frame))
                    logSearchNote("skip r\(readRound) next swipes use container=\(StepTraceFormat.frame(declared.frame)) height=\(StepTraceFormat.number(declared.frame.height.rounded())) spanScale=\(StepTraceFormat.number((spanScale * 100).rounded() / 100))")
                    noteSearchTrace((passedWindow == nil ? " a swipe skipped past rows (no row in common with the previous read)"
                        : " a swipe moved the content farther than the height of the scroll area") + ", so the following swipes"
                        + " use the size of the scroll area \(TapTargetGeometry.describe(declared))")
                }
            }
            // **明示した scrollFrame の部分木の外の一致は、その一覧の行として扱わない**(`matchInsideScrollFrame`)
            let searchMatch = ScrollFrameResolution.searchMatch(step, in: snapshot)
            var traced = searchMatch.match
            scrollSearchOutsideFrame = searchMatch.outside.flatMap {
                snapshot.screen.containsClosed(x: $0.frame.centerX, y: $0.frame.centerY) ? TapTargetGeometry.describe($0) : nil
            }
            // 相対セレクタの相手が画面に固定で浮いた物(基準の行は動いた)なら採らずに送り続ける。`notExist` には掛けない(外すと「無い」の緑になる)
            var floating: ElementInfo?
            if recoverOnMiss, let (element, used) = traced,
               scrollSearchRelativeDrift.rejects(step: step, target: element, usedFallback: used, vertical: vertical,
                                                 previous: previousSnapshot, now: snapshot) {
                floating = element
                traced = nil
            }
            keypadPopoverTreeThisStep = nil  // 下の照会をしない周に、前の周の控えを残さない
            // スコープの容器が in-app の木で空の形(CMP の ScrollableTabRow 等)は、探索の各周の解決を XCUITest の木で補う(DR-199)。
            // 撃つ操作の ref は後段(executeAction の解決)が引き直すので、ここは「見つかったか・どこか」だけに使う
            if traced == nil, !searchMatch.inTree,
               let tree = await scopedPresenceTree(step: step, snapshot: snapshot, phase: &phase),
               let found = LocatorResolver.resolve(step: step, in: tree, strictForAssert: true) {
                traced = found
                noteCodesThisStep.insert(.scopeResolvedViaXCUITestTree)
            }
            // 待ちの読み直し(払わずに同じ回を読み直す)は1つにまとめる(長い waitSeconds: で記録が膨らみ、前の回の理由が押し出されないように)。
            // **間に払いがあった回はまとめない** —— 動かなかった払いは同じ回の番号で払い直す(`ScrollSearchBudget`)= 払った本数と記録の数を揃える
            let entry = "round \(readRound): " + (traced.map { StepTraceFormat.rect($0.0.frame) }
                ?? floating.map { "only \(TapTargetGeometry.describe($0)) \(StepTraceFormat.rect($0.frame)), which does not scroll with the element it is relative to" }
                ?? searchMatch.outside.map { "only outside scrollFrame \(StepTraceFormat.rect($0.frame))" } ?? "not in the tree")
            if !(scrollSearchTrace.last?.hasPrefix(entry) ?? false) || swipes != swipesAtLastTraceEntry {
                // 払いの端数・動かなかった払いで round を進めなかった追加の送りは印を付ける(同じ round の行が並ぶ理由)
                let extraSend = lastTraceRound == readRound && swipes != swipesAtLastTraceEntry
                scrollSearchTrace.append(entry + (extraSend ? " (extra send)" : "") + travelTrace)
                lastTraceRound = readRound
            }
            swipesAtLastTraceEntry = swipes
            if traced == nil { scrollSearchOffscreen = nil; scrollSearchUnderKeyboard = false }
            // 見切れの寄せの直後の読み: 寄せの前の木に居て中心が画面内だった対象が居なくなっていたら事実を控える(失敗文が言う)
            if let sentAt = clipRecoveryTargetBeforeSend, let earlier = clipRecoveryScreenBeforeSend {
                scrollSearchClipRecoveryVanished = ScrollSearchVerdict.clipRecoveryTargetVanished(
                    before: sentAt, screenBefore: earlier, foundAfter: traced != nil)
                clipRecoveryMovedTarget = traced.map { found, _ in
                    vertical ? abs(found.frame.y - sentAt.frame.y) > 1 : abs(found.frame.x - sentAt.frame.x) > 1
                }
                clipRecoveryTargetBeforeSend = nil
            } else if traced != nil {
                scrollSearchClipRecoveryVanished = false   // 後の読みで戻った = 失敗の理由ではない
            }
            if traced != nil { targetSeenForward = true; noteEndFact("targetSeenForward", "true") }
            if let (element, fallback) = traced {
                // **見つけただけでは足りない**: 画面の縁で見切れている要素は、フレームワークに
                // よっては frame がクランプされて**タップが外れる**(Compose iOS の既知の上流制約)。
                // まだ送れるなら、完全に見えるまでもう1回スワイプする。
                // 1回の移動量が小さいほど「見えた瞬間 = 見切れ位置」で止まるので、
                // 領域指定(scrollFrame)や刻みの細かい設定ほどここに掛かる
                // (実測: CMP で #row_40 が y=829/高さ56 = 下端 885 > 画面 874 で見つかり、
                // タップが別の行に取られた。全画面スワイプでは y=720 で見つかっていた)
                // 領域が指定されていないときは**報告された木から clip 元の祖先**を採る。
                // これが無いと viewport が画面全体になり、容器の外に並ぶ ghost 要素を
                // 「見えている」と判定して探索がそこで止まる(実測: #row_30 が
                // label=nil・y=783 = 容器 230..692 の外で見つかり、タップが飲まれた)
                // 枠なしのステップでキーボード表示中に `scrollContainer` が返す容器(キーボードの上の払いの置き場)は見切れの判定に使わない:
                // 容器の外に固定された見出し(容器の上のエコーの文字)を「はみ出した」と読み、動かない寄せを撃ってから注記していた(Pixel 4a で実測)。
                // キーボードの下はすぐ下の `excludingKeyboard` が別に除く
                let explicitFrame = (step.scrollFrame != nil || step.scrollFrameRect != nil)
                    && !ScrollFrameResolution.isPageIndicatorOutsideFrame(element, step: step, in: snapshot)
                let containerViewport = ((explicitFrame ? scrollContainer(step: step, in: snapshot,
                                                                         vertical: direction == .up || direction == .down) : nil)
                                ?? ContainerGeometry.searchClipContainer(of: element, in: snapshot.elements,
                                                            inferring: step.containerInference ?? true))
                    .flatMap { ScrollGeometry.intersection($0, snapshot.screen) } ?? snapshot.screen
                // **キーボードの下は見えていない**: 差し引かないと、打った後にキーボードの下へ残った echo を
                // 「見つけた」で止まり、可視性検証が描かれていないと赤にした(E2EX-iOS 入力画面 S0040・XCUITest)
                // **窓を覆う一覧の外の手前の層(シート等)も見えていない**(塗り順のある木だけ。`DragStartFrontLayer`):
                // 外さないと、行の中心がシートの下のまま「収まった」で止まり、寄せの始点もシートの上に乗ってシートを引いた
                let unclipped = ScrollGeometry.intersection(
                    containerViewport, ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: effectiveKeyboard)) ?? containerViewport
                var viewport = DragStartFrontLayer.visibleViewport(unclipped, target: element, in: snapshot.elements,
                    paintOrderIsReal: paintOrderIsReal(snapshot.elements), systemBottomBand: DragStartFrontLayer.bottomSystemBand(
                        of: unclipped, screen: snapshot.screen, isAndroid: isAndroid, pointScale: driver.pointScale))
                let unbanded = viewport
                viewport = await clearingHitTestedBands(
                    unbanded, target: element, in: snapshot, vertical: vertical,
                    swiped: swipes > 0 || declaredEdgeDeparture.scrolledContent.showsScrolledAway(element, in: snapshot),
                    trimmedAtEdge: clipRecoverySent < Self.unmovedRoundsToStopSearch  // 下の `untrimmed` / `flushEstimate` が寄せる形
                        && (TrimmedWebTarget.searchSubject(element, searching: direction, viewport: unbanded, in: snapshot.elements) != nil
                            || ScrollGeometry.clampedShelfEstimate(element, viewport: unbanded, in: snapshot.elements) != nil))
                clipRecoveryOnlyForBand = viewport != unbanded && !HitTestedEdgeBand.crossesEdge(element.frame, viewport: unbanded)
                // 別の一覧(シート)を避けて払っている間は、その上の帯だけが見えている(塗り順の無い Flutter・CMP でシートの裏の行を見つけたにしない)
                // 対象が別の一覧の中(シートの行)なら帯で切らない(切ると見えているシートの行を見切れと読み、背面を寄せ続けた)
                if avoidingOtherList, let (band, other) = unframedVisibleBandAboveOtherScrollable(step: searchStep, intent: .search, in: snapshot),
                   !other.frame.containsClosed(x: element.frame.centerX, y: element.frame.centerY) {
                    viewport = ScrollGeometry.intersection(viewport, band) ?? viewport
                }
                if let holes = liftedModalFramesThisStep {  // シートの下の行は見切れ = 寄せる
                    viewport = ScrollSearchVerdict.largestUncoveredPiece(of: viewport, holes: holes, spanningAcross: direction == .up || direction == .down)
                        ?? ScrollSearchVerdict.largestUncoveredPiece(of: viewport, holes: holes) ?? viewport }
                // **in-app の自前描画(Compose / Flutter)の送りは path の長さに関係なく a11y の scroll = 1ページ**なので、
                // 見切れを戻す1本が逆側へ飛び越して往復し、予算を使い切った(E2EY-CMP の反転チャット: 容器の外の
                // #msg_40 を8本で拾えず)。この経路では戻しを必ず距離どおりのドラッグで撃つ(下の slowDrag)。
                // 縁にぴったり(浮動小数の差)は見切れと数えない(`TapTargetGeometry.clipTolerance`)。中心が中なら撃つ、にはしない —— 見切れた行の中心を撃つと別の行に当たる(Compose iOS の実測・上の doc)。
                // SwiftUI は含めない(下の +28% は SwiftUI の実測)
                let pagesPerSwipe = typeDriver != nil
                    && AppUIFrameworkQuery.hostsOwnTouches(element, app: uiFramework, renderer: nil) == true
                // **見えている部分へ枠を詰めて出す木(Flutter の in-app)の縁の行**は、枠が丸ごと viewport の中に見えて見切れと読めない。
                // 縁に付き背の高い兄弟が2つ以上ある形(`flushClipEstimate`)は、切られる前の枠の推定で
                // 以降の見切れの判定・向き・量を決める(寄せの部品は既存のまま)
                let flushEstimate = treeTrimsFramesToVisibleSlice
                    ? TapTargetGeometry.flushClipEstimate(of: viewport, element: element, in: snapshot.elements)
                    : vertical && !isAndroid && clipRecoverySent < Self.unmovedRoundsToStopSearch
                    ? ScrollGeometry.clampedShelfEstimate(element, viewport: viewport, in: snapshot.elements) : nil
                // 枠の縁で詰めた Web の要素は元の枠で見る。送っても収まらない枠(吸着等)で赤にしないよう、本数を限り、距離どおりのドラッグでだけ寄せる
                let untrimmed = liftedModalFramesThisStep == nil && clipRecoverySent < Self.unmovedRoundsToStopSearch
                    ? TrimmedWebTarget.searchSubject(element, searching: direction, viewport: viewport, in: snapshot.elements) : nil
                let clipSubject = untrimmed ?? flushEstimate ?? element
                // 探索軸と直交する向きだけの見切れ(縦の一覧の中の横の棚)は探索軸の送りでは直らない = 寄せずに見つかったにする(中心は容器の中 = 撃てる)
                // 中心が直交する向きの外の形(`visibleFloor`)は検証・中心を撃つ操作の探索に効かせない(`searchLeavesAcrossClip`)。中心が容器の中なら全ステップで見つかった
                let clippedOnlyAcross = TapTargetGeometry.isClippedOnlyAcrossSearchAxis(clipSubject.frame, container: viewport, vertical: vertical, visibleFloor: searchLeavesAcrossClip(step) ? TapTargetGeometry.minimumVisibleTapExtent * driver.pointScale : nil)
                    && TapTargetGeometry.tapReachesAcrossClippedTarget(element, in: snapshot.elements, inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                if clippedOnlyAcross { noteSearchTrace(" clipped across the search axis by \(StepTraceFormat.rect(viewport)) (left as found)") }
                let thinOversized = TapTargetGeometry.isThinSliverOfOversizedTarget(element, viewport: viewport, vertical: vertical, in: snapshot.elements,
                                                                                    inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                // 送れる物の無い画面では寄せない(払いが始点の下の行を押す)。縁に詰められた枠の寄せ(下の leadingEdgeNudged)も同じ
                let nothingToScroll = liftedModalFramesThisStep == nil && NothingToScroll.holds(for: element, viewport: viewport, in: snapshot, isAndroid: isAndroid)
                if nothingToScroll, TapTargetGeometry.isClippedByViewport(clipSubject, screen: viewport) { noteSearchTrace(" clipped by \(StepTraceFormat.rect(viewport)), but nothing on this screen scrolls (left as found)") }
                // 使い切った読みで対象が一覧の枠の外なら、近い間だけ寄せを続ける。`notExist` は除く(木に居る対象を外すと「無い」の緑になる)
                let pastBudgetGap = attempt >= maxSwipes && swipes > 0 && recoverOnMiss && liftedModalFramesThisStep == nil
                    ? PastBudgetRecovery.gap(element.frame, outside: containerViewport, vertical: vertical) : nil
                let recoversPastBudget = clipRecoveryMovedTarget != false && pastBudgetGap.map {
                    PastBudgetRecovery.mayReach(gap: $0, extent: vertical ? containerViewport.height : containerViewport.width, sent: pastBudgetRecoveries)
                } ?? false
                /// 使い切った後の寄せを撃った周は本数を戻す(番号は進める)
                func refundPastBudget() {
                    guard recoversPastBudget else { return }
                    pastBudgetRecoveries += 1; declaredTopRetries += 1; attempt -= 1
                }
                if attempt < maxSwipes || recoversPastBudget, !clippedOnlyAcross, !nothingToScroll, DeclaredScrollEdge.namedContainerOnOtherAxis(step: searchStep, in: snapshot, vertical: vertical) == nil,  // 別の軸と申告した容器へ寄せを撃たない(見えている対象は見つかったまま)
                   clipRecoveryUnmoved < Self.unmovedRoundsToStopSearch,
                   thinOversized || TapTargetGeometry.isClippedByViewport(clipSubject, screen: viewport) {
                    if vertical, scrollSearchTargetShelf == nil { scrollSearchTargetShelf = Self.holdingHorizontalShelf(of: element, in: snapshot) }
                    noteSearchTrace(" clipped by \(StepTraceFormat.rect(viewport))"
                        + (untrimmed != nil ? " (its frame is trimmed to the visible part, full frame \(StepTraceFormat.rect(clipSubject.frame)))"
                           : flushEstimate != nil ? " (flush-clipped, estimated full frame \(StepTraceFormat.rect(clipSubject.frame)))" : ""))
                    // 寄せる前にも関所を通す(木に居て見切れた対象は触れられない側の関所を通らず、モーダルの上で寄せを撃っていた。`modalGateOnce`)
                    if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                             vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return refusal }
                    // **寄せる前にも fail-fast を通す**(未検出側と同じ判定)。ここを飛ばすと
                    // 解決できない明示 scrollFrame のまま viewport が画面全体へ落ち、寄せの1本が
                    // 文書化した「1本も振らない」を素通りして全画面スワイプになる
                    if await scrollFrameGone(&step, in: snapshot, swipesSent: swipes, phase: &phase) {
                        var missing = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                         hintJumps: hintJumps, swipes: swipes,
                                                         scrollFrameMissing: true,
                                                         maxTruncatedDuringSearch: truncatedDuringSearch)
                        missing.scrollFrameTypeAdvice = Self.scrollFrameTypeAdvice(step, in: snapshot)
                        if !vertical { missing.scrollFrameOuterList = ScrollGeometry.outerList(in: snapshot.elements, screen: snapshot.screen) }
                        return missing
                    }
                    // **行き過ぎた側なら逆へ送る**(recoveryDirection 参照)。探索方向のまま
                    // 送り続けると、既に通り過ぎた要素は遠ざかるだけで永久に可視域へ戻らない
                    // 関所を外した回はドラッグを撃たず、聞いた容器の中の払い(`searchStep` の軌跡)で寄せる。軌跡が無ければ止める
                    var recovery = liftedModalFramesThisStep != nil ? searchStep : step
                    let back = ScrollRecoveryGeometry.recoveryDirection(for: clipSubject, container: viewport,
                                                      searching: direction)
                    recovery.direction = back.rawValue
                    let path = scrollPath(step: recovery, intent: .search, in: snapshot).map { p in liftedModalFramesThisStep == nil ? p : ScrollGeometry.shortenedNudge(
                        p, distance: ScrollRecoveryGeometry.clipRecoveryJump(for: clipSubject, viewport: viewport, finger: back).map { max(abs($0), Self.clipRecoveryMinimumJump) } ?? .infinity) }
                    if path == nil, let stopped = liftedNoPathRefusal(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                    // **path が無い(= 全幅フリングになる)既定経路だけ**、必要距離の遅いドラッグで
                    // 寄せる(clipRecoveryJump 参照。フリングは逆側へ再飛び越しして往復振動する)。
                    // scrollFrame あり = path は元々容器基準の短い送りなので置き換えない
                    // (置き換えると SwiftUI で +28% の実退行。92s/72s の A/B で確定)。
                    // ジャンプ量 40pt 未満は嘘 frame(クランプ)の兆候なので通常のスワイプへ
                    // 1ページの払いよりは、小さな量を広げて寄せるほうが近い(dragGesture は 50 以下を撃たない)
                    // **中心が中・片方の縁だけで少しはみ出した回も広げる**: 払いへ落とすと約1ページ動いて反対の縁へ
                    // 飛び越し、次の回も少しはみ出して払いへ落ちる往復で maxSwipes を使い切った(E2EY-iOS の高さの揃わない
                    // グリッドの XCUITest: はみ出し 5pt / 3pt → 寄せ 29 / 27 → 払い。8/8 赤)
                    // **この形は path があっても(scrollFrame・推定した容器)ドラッグで寄せる**: path の送りも XCUITest では
                    // 慣性で容器幅以上流れ、横の棚(容器 370pt・カード 140pt)で 268 → -50 → 333 → -48 と往復した(xcuitest の
                    // E2EY-iOS の入れ子スクロール 9 回中 2 回)。下の +28% は寄せ全体を置き換えた版の値
                    let oneEdgeCentreInside = TapTargetGeometry.isClippedAtOneEdgeWithCentreInside(
                        clipSubject.frame, container: viewport, vertical: back == .up || back == .down)
                    let widened = pagesPerSwipe || oneEdgeCentreInside || untrimmed != nil
                    slowDragRefusedBesidePressables = false  // この寄せで slowDrag を呼んだ回の結果だけを読む(前の周・前のステップの true を持ち越さない)
                    if liftedModalFramesThisStep == nil, path == nil || widened,
                       !namedFrameIsBehindKeyboard(viewport, keyboard: effectiveKeyboard, in: snapshot),
                       let raw = ScrollRecoveryGeometry.clipRecoveryJump(for: clipSubject, viewport: viewport, finger: back),
                       case let jump = widened ? (raw < 0 ? -1 : 1) * max(abs(raw), Self.clipRecoveryMinimumJump) : raw,
                       abs(jump) >= 40,
                       // **キーボードを避けて掴む**: slowDrag は渡した container を自分の viewport にも使う(始点・終点の両方)ので事前に帯を切り落とす。
                       // 置き場が無ければ撃たず、払いの出口(閉じる側)へ
                       let visible = keyboardFreeDragArea(insideOpenPanel(viewport, in: snapshot, finger: back), screen: snapshot.screen, keyboard: dragBlocked),
                       await slowDrag(jump: jump,
                                      container: clipRecoveryDragArea(
                                          visible, in: snapshot, jump: jump, vertical: back == .up || back == .down, unmovedRounds: clipRecoveryKeepsMiddle ? max(1, clipRecoveryUnmoved) : clipRecoveryUnmoved),
                                      screen: snapshot.screen,
                                      vertical: back == .up || back == .down,
                                      avoidingPressablesIn: snapshot.elements, refusingStartBesidePressables: !(swipes > 0 && movedByThisRead(snapshot)), phase: &phase) {
                        // 寄せの1本も**撃った数と比較材料に載せる**(載せないと「2周不変で打ち切り」と弾切れ後の逆走査が寄せの周回で効かない)
                        swipes += 1
                        scrollTraceLastSend = "clip-recovery-drag"
                        clipRecoverySent += 1
                        clipRecoveryTargetBeforeSend = element; clipRecoveryScreenBeforeSend = snapshot.screen
                        // **ゆっくりのドラッグの後は空打ちを撃たない**(印を下ろす): 止まってから離す形(`RestingDrag`・一定の遅さ)は慣性を残さず、触れた時点で前の払いの
                        // 慣性も止まる。容器がタッチを吸うのは慣性の間に届いたときで(FD-2.2)、Flutter では空打ち自身が慣性を作る。DR-347。XCUITest の Compose だけ例外(`restingDragMayLoseNextTouch`)
                        leftInertia = restingDragMayLoseNextTouch
                        previousSnapshot = snapshot
                        justSentClipRecovery = true
                        refundPastBudget()
                        continue
                    }
                    // **押せる要素の脇で断った回は払いへ落とさない**(払いの始点は確かめない = 隣のボタンの押下。再生ケース oi631)。見つかったにできなければ下で止める
                    if slowDragRefusedBesidePressables {
                        noteSearchTrace(" clip recovery not sent (the drag start would be beside a pressable element)")
                        dragRefusedBesidePressables = true
                    } else if untrimmed != nil {
                        // 払いは距離を選べず、見えていた対象を通り過ぎうる
                        noteSearchTrace(" left as found (no measured drag could be sent)")
                    } else {
                        let finger = FTSwipeDirection(rawValue: recovery.direction ?? "") ?? direction
                        keyboardClosedBeforeSwipe = nil
                        let holding = keyboardHeldAtSwipes != swipes
                        let swipedViaXCUITest = try await swipeWithFallback(finger, intent: .search,
                                                                            path: path,
                                                                            guardingKeyboardIn: snapshot, step: step,
                                                                            holdingAfterKeyboardClose: holding,
                                                                            phase: &phase)
                        if holding, let closed = keyboardClosedBeforeSwipe {
                            if let stopped = lookAgainAfterKeyboardClose(closed, before: snapshot) { return stopped }  // 本数もここで戻る
                            continue
                        }
                        if swipedViaXCUITest { viaXCUITest = true }
                        if !searchSendLeavesNoInertia(swipedViaXCUITest: swipedViaXCUITest) { leftInertia = true }
                        swipes += 1
                        scrollTraceLastSend = "clip-recovery-swipe"
                        clipRecoverySent += 1
                        clipRecoveryTargetBeforeSend = element; clipRecoveryScreenBeforeSend = snapshot.screen
                        previousSnapshot = keyboardClosedBeforeSwipe ?? snapshot
                        if let closed = keyboardClosedBeforeSwipe {
                            if swipes == 1 { startSnapshot = closed }
                            step = NamedScrollFrame.reframed(step, before: snapshot, after: closed)
                            searchStep = NamedScrollFrame.reframed(searchStep, before: snapshot, after: closed)
                        }
                        justSentClipRecovery = true
                        refundPastBudget()
                        continue
                    }
                }
                // 枠の外のまま寄せ切れなかった。見つかったにしない = 描かれていない行。逆走査も撃たない(対象は進む先に居る)。
                // 寄せで対象が動かなかった形(端に着いた一覧・固定の要素)は従来どおり見つかったで返し、撃つ前の判定に任せる
                if pastBudgetGap != nil, !nothingToScroll,
                   clipRecoveryMovedTarget ?? PastBudgetRecovery.movedWithLastSwipe(element, step: step, previous: previousSnapshot, vertical: vertical) {
                    noteSearchTrace(" still outside \(StepTraceFormat.rect(containerViewport)) when maxSwipes was used up")
                    var outside = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes,
                                                     maxTruncatedDuringSearch: truncatedDuringSearch)
                    outside.exhaustedWhileMoving = true
                    outside.contentEverMoved = true
                    outside.targetLeftOutsideArea = (element.frame, containerViewport)
                    return outside
                }
                // **進む先の縁に付いている = 枠が見えている部分へ切り詰められている**ことがある(Android の Flutter は
                // 画面の外にはみ出した要素の枠を見えている幅へ詰めて出すので、上の見切れの判定で分からない。実測: E2EY-Flutter の
                // #card_0_14 が右端に 18px だけ出た所で見つかったとし、その中心 = 右端の戻るの帯を撃って飲まれた。並列で 5/5)。
                // 同じ向きへ1回だけ、**容器の半分の距離を慣性の出ない遅いドラッグで**送り直す(縁から出始めた要素の先頭は中央までしか
                // 動かない = 飛び越さない)。探索の払いで送ると慣性で反対側の縁の外まで流れ、以後は遠ざかる向きに送り続けて見つからなかった
                // (E2EY-RN の XCUITest と Android の横向きで実測)。ドラッグが撃てなければ送らずに従来どおり見つかったとする。
                // in-app の 1 ページ送り(pagesPerSwipe)は除く(1本で1ページ動くので、半分の距離の寄せにならない)
                // **見えている厚みが指で押せる大きさ未満のときだけ**(`leadingEdgeNudgeMinVisiblePt`)。Android はどのフレームワークでも
                // 見切れた行の枠を見えている部分へ詰めるので、縁に付いただけで送ると探索のたびに遅いドラッグ(最大 3 秒)を払う。
                // 押せる大きさが見えていれば人もそのまま押す(RN の XCUITest の 140pt のカードは縁に付いていても押せる)
                let alongVertical = direction == .up || direction == .down
                // iOS の右向きの指は、先頭まで来ている帯で余地が無いと OS の「戻る」になる。1度も払っていない読みでは余地を言えないので寄せない
                let nudgeMayGoBack = !isAndroid && direction == .right && swipes == 0
                if attempt < maxSwipes, !nothingToScroll, !leadingEdgeNudged, !pagesPerSwipe, !nudgeMayGoBack, DeclaredScrollEdge.namedContainerOnOtherAxis(step: searchStep, in: snapshot, vertical: vertical) == nil,
                   ScrollGeometry.touchesLeadingEdge(element.frame, viewport: viewport, finger: direction),
                   (alongVertical ? element.frame.height : element.frame.width)
                       < Self.leadingEdgeNudgeMinVisiblePt * driver.pointScale {
                    // 寄せる前にも関所を通す(木に居て見切れた対象は触れられない側の関所を通らず、モーダルの上で寄せを撃っていた。`modalGateOnce`)
                    if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                             vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return refusal }
                    // 送らない回は使い切りにしない(キーボードを閉じた後の周で寄せる)
                    let behindKeyboard = namedFrameIsBehindKeyboard(viewport, keyboard: effectiveKeyboard, in: snapshot)
                    let nudgeViewport = insideOpenPanel(viewport, in: snapshot, finger: direction)
                    let extent = alongVertical ? nudgeViewport.height : nudgeViewport.width
                    let jump = (direction == .up || direction == .left ? 1.0 : -1.0) * extent * Self.leadingEdgeNudgeRatio
                    // 関所を外した回はドラッグの代わりに聞いた容器の中の払いを同じ向きへ1本(軌跡が無ければ止める)
                    let liftedPath = liftedModalFramesThisStep != nil ? scrollPath(step: searchStep, intent: .search, in: snapshot).map { ScrollGeometry.shortenedNudge($0, distance: abs(jump)) } : nil
                    if liftedPath == nil, let stopped = liftedNoPathRefusal(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                    let visibleForNudge = keyboardFreeDragArea(nudgeViewport, screen: snapshot.screen, keyboard: dragBlocked)
                    leadingEdgeNudged = !behindKeyboard && (liftedPath != nil || visibleForNudge != nil)
                    var nudged = false
                    slowDragRefusedBesidePressables = false  // 寄せの領域が取れず slowDrag を呼ばない回に、前の true を読まない
                    if let liftedPath {
                        keyboardClosedBeforeSwipe = nil
                        let holding = keyboardHeldAtSwipes != swipes
                        let viaX = try await swipeWithFallback(direction, intent: .search, path: liftedPath, guardingKeyboardIn: snapshot, step: searchStep, holdingAfterKeyboardClose: holding, phase: &phase)
                        if holding, let closed = keyboardClosedBeforeSwipe {
                            leadingEdgeNudged = false
                            if let stopped = lookAgainAfterKeyboardClose(closed, before: snapshot) { return stopped }
                            continue
                        }
                        if viaX { viaXCUITest = true }
                        if !searchSendLeavesNoInertia(swipedViaXCUITest: viaX) { leftInertia = true }
                        nudged = true
                    } else if !behindKeyboard, let visibleForNudge,
                              let nudgeArea = await nudgeDragArea(for: element, in: snapshot, viewport: visibleForNudge),
                              await slowDrag(jump: jump, container: nudgeArea,
                                             screen: snapshot.screen, vertical: alongVertical,
                                             avoidingPressablesIn: snapshot.elements, refusingStartBesidePressables: !(swipes > 0 && movedByThisRead(snapshot)), phase: &phase) {
                        leftInertia = false; nudged = true  // ゆっくりのドラッグ = 慣性を残さない(見切れの寄せと同じ。DR-347)
                    } else if slowDragRefusedBesidePressables {
                        // 押せる要素の脇で断った回は撃たない(再生ケース oi631)。見つかったにできなければ下で止める
                        noteSearchTrace(" leading-edge nudge not sent (the drag start would be beside a pressable element)")
                        dragRefusedBesidePressables = true
                    }
                    if nudged { swipes += 1; scrollTraceLastSend = "leading-edge-nudge"; previousSnapshot = snapshot; continue }
                }
                // **木に居ること ≠ 画面に居ること**: 中心が**画面**の外なら「見つかった」に
                // しない(下の未検出経路へ合流)。**効くのは弾切れの周回だけ** —— それ以外は上の
                // isClippedByViewport が先に寄せに行く。
                // **isClippedByViewport と同じサイズ免除が要る**(offscreenScrollGateAdvisory 参照):
                // ビューポートより大きい/ゼロサイズの要素は isClippedByViewport が false を返し
                // 続けるので、免除しないとゲートだけが弾切れ前から found を拒否し、探索方向へ
                // 進むたび遠ざかる(縦3000pt の要素で確認)。
                // **基準は viewport(容器)ではなく screen**: 容器の外だが画面には映っている
                // ghost は、掴み直し → 救済の払い → それでも窓の外なら断るという後段で扱う
                // (ここで failed にすると救済の払いを1本も送らずに断り、掴み直せば押せた回まで落とす。
                // `testTapAfterSearchRefusesWhenTheGhostStaysOutsideTheWindow`)。
                // 見切れ(中心は画面内)も同じ理由で found のまま —— タップは通る。
                // 判定は MCP の ⚠️offscreen と共有(TapTargetGeometry.offscreenScrollGateAdvisory)
                // **触る操作は、容器の外で縁に接しない覆い(ナビゲーションバー)の下に潜った対象を「見つかった」にしない**
                // (利用者が向きを書いている。そのまま撃つと覆いに当たり、何も起きないまま ok になる。
                // 送って外れなければ弾切れの失敗で断る = 撃たない。coveredOutsideContainerBeyondOneLift の doc)
                // 覆い・外側の一覧・送れば外れる側の縁のバーの下に中心がある対象は見つかったにしない(`searchTouchBlock`)
                var buriedCover = searchTouchBlock(element, step: step, in: snapshot)
                // 当たり判定は指で触る手だけ。検証・探すだけの手に掛けると、送り続けて対象が消え、notExist が緑・exist が赤になる
                if buriedCover == nil, swipes > 0, recoverOnMiss, step.assert == nil, StepActionTraits.coveredTouchAcceptsScroll(step.action) {
                    buriedCover = await unhittableUnderAnotherPressable(element, previous: previousSnapshot, start: startSnapshot, in: snapshot)
                }
                let buriedUnderBar = buriedCover != nil
                if let buriedCover {
                    scrollSearchBuriedCover = buriedCover; noteSearchTrace(" under \(buriedCover)")
                    // 覆いの正体が外側の一覧による見切れなら、対処は覆いを閉じることではなく棚を横へ送ること(`touchBlock` の分岐の順と同じ)
                    scrollSearchBuriedByOuterList = (step.containerInference ?? true)
                        && TapTargetGeometry.clippedByOuterScroller(element, in: snapshot.elements, screen: snapshot.screen, scale: driver.pointScale) != nil
                        && !(paintOrderIsReal(snapshot.elements) && TapTargetGeometry.coveredOutsideContainerBeyondOneLift(
                            element, in: snapshot.elements, screen: snapshot.screen, inferring: true) != nil)
                    if scrollSearchBuriedByOuterList { scrollSearchTargetShelf = Self.holdingHorizontalShelf(of: element, in: snapshot) }
                }
                // **同じ点へ潰れた送り残し(`OcclusionGeometry.stackedRefs`)は見つかったにしない**: 描かれていない行の座標で、
                // 撃つ前の断り(`StepExecutor+Actions` の stacked)は撃たずに断る。ここで見つかったにすると1度も払わずに止まり、
                // ft_scroll_to は「NOT hittable」、tap(scroll:) は「scrollTo せよ」と言う袋小路になった(iOS の連絡先の編集フォーム・
                // 3件)。送れば実際の枠を持つ(素の swipe で届いた)
                let stackedClamp = OcclusionGeometry.stackedRefs(snapshot.elements).contains(element.ref)
                if stackedClamp { noteSearchTrace(" stacked onto the same spot as other rows (not drawn there)") }
                // **中心がソフトキーボードの下の対象は見つかったにしない**(撃つ前の「キーボードの下」の断りと同じ
                // `keyboardCoveredAdvisory`)。容器の外に固定された要素(タブ・フッター)は寄せても動かず、見切れの注記つきで ✅ になっていた。
                // 失敗へ落ちた回は下のキーボードを閉じて探し直す段が拾う
                let underKeyboard = TapTargetGeometry.keyboardCoveredAdvisory(element, keyboardFrame: effectiveKeyboard) != nil
                scrollSearchUnderKeyboard = underKeyboard; if underKeyboard { noteSearchTrace(" under the soft keyboard") }
                let offscreen = TapTargetGeometry.isOffscreenForSearch(element, in: snapshot.elements, screen: snapshot.screen, vertical: direction == .up || direction == .down, leavesAcrossClip: searchLeavesAcrossClip(step), inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                scrollSearchOffscreen = offscreen ? (element.frame, snapshot.screen) : nil
                if attempt > 0, swipes > 0, !interruptionClosedThisRead, let previousSnapshot,
                   let closed = swipeClosedCoverResult(step: step, element: element, before: previousSnapshot, after: snapshot,
                                                       viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return closed }
                // **描かれていないと申告された対象は見つかったにしない**(送り続ける)。`notExist`(`recoverOnMiss: false`)は
                // 木に居る対象を外すと「無い」の緑になるので掛けない。触らない手にも掛けない(`drawnOrUntouched`)
                var notDrawn = false
                if recoverOnMiss, !buriedUnderBar, !stackedClamp, !underKeyboard, !offscreen {
                    notDrawn = await !drawnOrUntouched(element, step: step)
                    if notDrawn { noteSearchTrace(" not drawn there (its visible area is reported as empty and it cannot be hit)") }
                }
                if !buriedUnderBar, !stackedClamp, !underKeyboard, !offscreen, !notDrawn {
                    // **指を下へ払う探索は、上端の帯の下の対象をもう1本で出す**(`topEdgeHoldBottom`。z の無い iOS の木では
                    // `touchBlock` が縁のバーを見ず、ステータスバーを押して緑になった)。撃てない・動かない形は下で従来どおり見つかったにする。
                    // 指を上へ払う探索も、自分の払いが中身を動かした読みだけ同じ1本で戻す(行き過ぎてバーの裏に入った行。バーを押して緑になった)
                    if direction == .down || (direction == .up && swipes > 0 && movedByThisRead(snapshot)), attempt < maxSwipes, startedOnOther == nil, liftedModalFramesThisStep == nil,
                       topEdgeSentCentreY.map({ element.frame.centerY > $0 + 1 }) ?? true,
                       let shown = keyboardFreeDragArea(viewport, screen: snapshot.screen, keyboard: dragBlocked),
                       let bandBottom = TapTargetGeometry.topEdgeHoldBottom(element, in: snapshot, previous: swipes > 0 ? previousSnapshot : nil),
                       // まだ送っていない探索でも、前の送りで動いたまま戻っていないと行の位置から言えれば上端ではない
                       TapTargetGeometry.topEdgeDragAllowed(element, in: snapshot, swiped: swipes > 0
                           || declaredEdgeDeparture.scrolledContent.showsScrolledAway(element, in: snapshot)) {
                        if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                                 vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return refusal }
                        // 指は帯の下に置く(ステータスバーから引くと通知のシェードが開く)
                        let top = max(shown.y, bandBottom)
                        let area = FTRect(x: shown.x, y: top, width: shown.width, height: shown.y + shown.height - top)
                        if liftedModalFramesThisStep == nil,
                           await slowDrag(jump: -area.height * Self.leadingEdgeNudgeRatio, container: area, screen: snapshot.screen,
                                          avoidingPressablesIn: snapshot.elements,
                                          refusingStartBesidePressables: !(swipes > 0 && movedByThisRead(snapshot)), phase: &phase) {
                            topEdgeSentCentreY = element.frame.centerY
                            noteSearchTrace(" under the top bar or safe-area band: dragged once more")
                            leftInertia = restingDragMayLoseNextTouch; swipes += 1; scrollTraceLastSend = "top-edge-drag"; previousSnapshot = snapshot
                            continue
                        }
                    }
                    // **スワイプしたなら静止を待つ**(空打ち→静止待ちの順。settleAfterFind 参照)。
                    // スワイプしていない周回(attempt == 0)は静止しているので追加コストを払わない
                    if attempt > 0 {
                        // 送りが探索の領域(一覧の枠)まで動かした = 入れ子の親(シート等)が途中で止まった。空打ちで確定させる(DR-349)
                        // **Compose だけ** —— Flutter は空打ち自身が慣性を作り操作を塞ぐ(FD-2.2。折りたたみヘッダは枠が伸び縮みする)
                        if !leftInertia, uiFramework == .compose, let startSnapshot,
                           let before = SearchContentRegion.region(searchStep, in: startSnapshot),
                           let after = SearchContentRegion.region(searchStep, in: snapshot), before != after {
                            noteSearchTrace(" search region moved \(StepTraceFormat.frame(before)) -> \(StepTraceFormat.frame(after))")
                            leftInertia = true
                        }
                        settleCapped = try await settleAfterFind(step: step, element: element,
                                                                 snapshot: snapshot, afterInertialMove: leftInertia, returnsDrift: true,
                                                                 phase: &phase)
                    }
                    // **整定の待ちが上限で切れた回は、撮り直した木でまだ見えていて触れるときだけ見つかったにする**(見つけた時点の木で ok にすると
                    // 対象が固定領域の裏へ流れたまま返った = CMP の隠れるバーの scrollTo)。見えなければ探索を続ける。整定した回には読みを足さない
                    var confirmed: ElementInfo? = element
                    if settleCapped {
                        let after = try await freshSnapshot(.afterOwnMove)
                        // 解決は各周と同じ(scrollFrame: の枠の中・XCUITest の木の補い。画面全体から引くと枠の外の同じセレクタへ移る)
                        let reread = ScrollFrameResolution.searchMatch(step, in: after)
                        var rematch = reread.match
                        if rematch == nil, !reread.inTree,
                           let tree = await scopedPresenceTree(step: step, snapshot: after, phase: &phase) {
                            rematch = LocatorResolver.resolve(step: step, in: tree, strictForAssert: true)
                        }
                        confirmed = rematch.flatMap { again, used in
                            !(recoverOnMiss && scrollSearchRelativeDrift.rejects(step: step, target: again, usedFallback: used, vertical: vertical,
                                                                                 previous: snapshot, now: after))
                                && !TapTargetGeometry.isOffscreenForSearch(again, in: after.elements, screen: after.screen, vertical: direction == .up || direction == .down, leavesAcrossClip: searchLeavesAcrossClip(step), inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                                && searchTouchBlock(again, step: step, in: after) == nil ? again : nil
                        }
                        if confirmed != nil { snapshot = after } else { noteSearchTrace(" the settle wait was cut off and the re-read did not show it touchable") }
                    }
                    // **キーボードに押さえられて切れ端だけ見えている入力欄は見つかったにしない**(押しても焦点が移らず 422)。
                    // 1回だけ副作用の無い手段で閉じ、本数を数え直して探し直す。閉じられなければ従来どおり見つかったで返す
                    if let confirmed, !keyboardRetryTried, startedOnOther == nil, liftedModalFramesThisStep == nil,
                       KeyboardPinchedField.isPinched(confirmed, containerViewport: containerViewport, screen: snapshot.screen, keyboard: effectiveKeyboard,
                                                      keyboardShown: KeyboardWait.isShown(snapshot),
                                                      action: step.action, pointScale: driver.pointScale) {
                        keyboardRetryTried = true; keyboardRetryBy = "pinched"
                        scrollSearchTrace.append("target field \(StepTraceFormat.rect(confirmed.frame)) is a sliver above the soft keyboard in \(StepTraceFormat.rect(containerViewport))")
                        let closing = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
                        if case .notClosed(let tried) = closing { keyboardRetryBy = "pinched:not-closed(\(tried))" }
                        if case .closed(let closedNote, let after, _) = closing {
                            if let keyboard = effectiveKeyboard,
                               let stopped = keyboardCloseStoppedSearch(step: step, closedNote: closedNote, before: snapshot, keyboard: keyboard,
                                                                        after: after, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                            if pendingScrollFrameNote == nil {
                                pendingScrollFrameNote = "the soft keyboard left the target field only a \(Int(saturating: confirmed.frame.height.rounded()))-high sliver above it,"
                                    + " so the search \(closedNote) and started over"
                            }
                            if let base = searchStepBeforeAreaFrames { searchStep = base; searchStepBeforeAreaFrames = nil }
                            step = NamedScrollFrame.reframed(step, before: snapshot, after: after)
                            searchStep = NamedScrollFrame.reframed(searchStep, before: snapshot, after: after)
                            if namedScrollFrameThisStep != nil { startSnapshot = after }
                            previousSnapshot = after; unmovedRounds = 0; attempt = 0; budgetCredit = 0; keyboardClosedAndRecounted = true
                            continue
                        }
                    }
                    // **容器の進む先の縁で見えている部分に詰められた枠は見つかったにしない**(容器がまだ送れると申告し、直前の1本が動かしたとき)。
                    // 送った後も動かなければ次の読みは(1回だけなので)そのまま見つかったにする
                    var sliverAtContainerEnd = false
                    if let confirmed, !containerEndSliverSent, vertical, attempt < maxSwipes, swipes > 0, startedOnOther == nil,
                       liftedModalFramesThisStep == nil, let earlier = previousSnapshot, !sameSearchContent(earlier, snapshot) {
                        sliverAtContainerEnd = ContainerEndSliver.shouldKeepSending(element: confirmed, viewport: viewport, in: snapshot.elements, finger: direction)
                    }
                    // 払いは対象を通り越しうるので、対象が領域に残る距離のドラッグで寄せる。撃てなければ送らずに見つかったにする
                    if sliverAtContainerEnd, let confirmed {
                        containerEndSliverSent = true
                        slowDragRefusedBesidePressables = false
                        let jump = ContainerEndSliver.boundedJump(element: confirmed, viewport: viewport, finger: direction,
                                                                  ratio: Self.leadingEdgeNudgeRatio)
                        if let visible = keyboardFreeDragArea(viewport, screen: snapshot.screen, keyboard: dragBlocked),
                           let area = await nudgeDragArea(for: confirmed, in: snapshot, viewport: visible),
                           await slowDrag(jump: jump, container: area, screen: snapshot.screen, vertical: true,
                                          avoidingPressablesIn: snapshot.elements,
                                          refusingStartBesidePressables: !movedByThisRead(snapshot), phase: &phase) {
                            noteSearchTrace(" at the end of the scroll area \(StepTraceFormat.rect(viewport)) with the scroll area still able to move"
                                + " (visible part only): dragged by \(Int(saturating: jump.rounded()))")
                            leftInertia = false; swipes += 1
                            scrollTraceLastSend = "container-end-nudge"; previousSnapshot = snapshot
                            containerEndDrag = (confirmed.frame, jump)
                            continue
                        }
                    } else if let confirmed, let drag = containerEndDrag {
                        containerEndDrag = nil
                        // **寄せが頼んだ距離の一部しか動かさなかった**(伸びる見出しが残りを取った)なら、残りを1回だけ送る。始点は見出しの外 = 中ほど
                        if attempt < maxSwipes,
                           let left = ContainerEndSliver.remainingJump(element: confirmed, before: drag.frame, jump: drag.jump, viewport: viewport,
                                                                       in: snapshot.elements, finger: direction, ratio: Self.leadingEdgeNudgeRatio),
                           let visible = keyboardFreeDragArea(viewport, screen: snapshot.screen, keyboard: dragBlocked),
                           let area = await nudgeDragArea(for: confirmed, in: snapshot, viewport: visible),
                           await slowDrag(jump: left, container: clipRecoveryDragArea(area, in: snapshot, jump: left, vertical: true, unmovedRounds: 1),
                                          screen: snapshot.screen, vertical: true, avoidingPressablesIn: snapshot.elements,
                                          refusingStartBesidePressables: !movedByThisRead(snapshot), phase: &phase) {
                            noteSearchTrace(" the drag at the end of the scroll area moved the target only part of the way: dragged by \(Int(saturating: left.rounded())) more")
                            leftInertia = false; swipes += 1
                            scrollTraceLastSend = "container-end-nudge-rest"; previousSnapshot = snapshot
                            continue
                        }
                    }
                    // 成功時も swipes を載せる(MCP の ft_scroll_to が所要時間の内訳へ「何本振って辿り着いたか」を出す)
                    if let confirmed {
                        if let facts = KeyboardPinchedField.traceFacts(confirmed, containerViewport: containerViewport, screen: snapshot.screen,
                                                                       keyboard: effectiveKeyboard, keyboardShown: KeyboardWait.isShown(snapshot),
                                                                       action: step.action, pointScale: driver.pointScale,
                                                                       retryTried: keyboardRetryTried, startedOnOther: startedOnOther != nil,
                                                                       liftedModal: liftedModalFramesThisStep != nil) {
                            var facts = facts
                            if let keyboardRetryBy { facts["retryBy"] = keyboardRetryBy }
                            trace(.keyboardPinchedCheck, facts: facts)
                        }
                        var found = ScrollSearchResult(found: true, fallback: fallback, viaXCUITest: viaXCUITest,
                                                       hintJumps: hintJumps, settleCapped: settleCapped,
                                                       swipes: swipes,
                                                       maxTruncatedDuringSearch: truncatedDuringSearch,
                                                       element: confirmed)
                        noteCodesThisStep.formUnion(SearchMatchCaveat.notes(locator: fallback ?? step.locator, target: confirmed, start: startSnapshot, now: snapshot, finger: direction,
                                                                            hasScrollFrame: step.scrollFrame != nil || step.scrollFrameRect != nil, swiped: swipes > 0))
                        found.contentEverMoved = movedByThisRead(snapshot)  // 撃つ前の断りの文が読む
                        if found.contentEverMoved, !contentEverMoved { noteContentMoved(before: previousSnapshot, after: snapshot, site: "found") }
                        // 寄せを撃ったのに、見つけた時点でもまだ容器の縁をはみ出している(合否は変えない = 警告)。直交する向きだけの見切れは寄せなしでも言う
                        let acrossOnly = TapTargetGeometry.isClippedOnlyAcrossSearchAxis(confirmed.frame, container: viewport, vertical: vertical, visibleFloor: TapTargetGeometry.minimumVisibleTapExtent * driver.pointScale)
                            && TapTargetGeometry.tapReachesAcrossClippedTarget(confirmed, in: snapshot.elements, inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                        if clipRecoverySent > 0 || acrossOnly, TapTargetGeometry.isClippedByViewport(confirmed, screen: viewport) || ScrollGeometry.intersection(confirmed.frame, viewport) == nil {
                            found.clipRecoveryUnresolved = Self.clipRecoveryUnresolvedNote(
                                element: confirmed, viewport: viewport, sent: clipRecoverySent, acrossSearchAxisOnly: acrossOnly, vertical: vertical)
                        }
                        return found
                    }
                }
                if dragRefusedBesidePressables { return refusedDragStop(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) }  // 探索の払いも始点を確かめない = 撃たずに止める
            }
                // **始点の木が起こしたアプリでなく別のアプリのものなら、1本も払わずに断る**(見えている対象は上で返した後。撃つとランチャーの上の送りが通知のシェードを開いた)。
            // 断り文は appGone に載せる = 「対象の有無を確かめていない」扱い(searchStoppedWithoutLooking)に乗る
            if firstRead, attempt < maxSwipes, let owner = startedOnOther, let launched = startBaselineBundleID {
                return ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                          hintJumps: hintJumps, swipes: swipes,
                                          startedOnOtherApp: (owner, launched),
                                          appGone: Self.startedOnOtherAppRefusal((owner, launched)))
            }
            // **素のラベルが無く同じ文字の id が画面に在るなら、払わずに断る**(始点の木で分かる事実。払うと 18 秒かけて同じことを言う)
            if firstRead, let locator = step.locator,
               let refusal = LocatorResolver.idWrittenAsLabelRefusal(for: locator, fallbacks: step.fallbacks, in: snapshot.elements) {
                var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
                result.immediateRefusal = refusal
                return result
            }
            // **モーダルの関所**(対象に触れられずモーダルが開いていて、送る先がモーダルの外なら払わずに断る。`modalGateRefusal`)
            if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                     vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes,
                                                     searchSwipe: true) { return refusal }
            if firstRead, let stopped = declaredOtherAxisStop(step: searchStep, in: snapshot, vertical: vertical, viaXCUITest: viaXCUITest) { return stopped }  // 名指しの容器が申告で別の軸 = 何も撃たずに断る(寄せのドラッグより前)
            // **横の探索で枠がほとんど窓の外なら、先に外側の縦の容器を送って枠を窓へ入れる**
            // (見えている帯が低いと横の払いが画面の縁に乗る。`ScrollGeometry.bringIntoView`)。
            // 探索の払いを1本も撃っていない間だけ・上限 2 回。外側が無ければ従来どおり探索する
            if !vertical, bringIntoViewDrags < 2, swipes == bringIntoViewDrags,
               step.scrollFrame != nil || step.scrollFrameRect != nil,
               let frame = scrollContainer(step: step, in: snapshot, vertical: false),
               let visibleScreen = keyboardFreeDragArea(snapshot.screen, screen: snapshot.screen, keyboard: dragBlocked),
               let reach = ScrollGeometry.bringIntoView(
                   frame: frame,
                   screen: visibleScreen,
                   elements: snapshot.elements, sentHeight: bringIntoViewSentHeight),
               await slowDrag(jump: reach.jump, container: reach.outer, screen: snapshot.screen, vertical: true,
                              avoidingPickerWheelsIn: snapshot.elements, phase: &phase) {
                bringIntoViewDrags += 1; bringIntoViewSentHeight = frame.height
                leftInertia = false  // ゆっくりのドラッグ = 慣性を残さない(見切れの寄せと同じ。DR-347)
                swipes += 1
                scrollTraceLastSend = "bring-into-view-drag"
                previousSnapshot = snapshot
                if pendingScrollFrameNote == nil {
                    pendingScrollFrameNote = "the scrollFrame was mostly off-screen, so the enclosing"
                        + " scroll area was moved first to bring it into view"
                }
                continue
            }
            // **最後の周回は送らないが、直前の1本が動かしたかは比べる**(読みはもう撮ってある = 費用ゼロ)。
            // 比べないと maxSwipes: 1 で1本が動いて対象を通り過ぎた探索を「1度も動かなかった」と読み、弾切れの逆走査を撃たない
            // 下で previousSnapshot を今の読みに替える前に比べる
            if attempt == maxSwipes, !swipesFromPageEdge, let earlier = previousSnapshot,
               WebPageLane.tookByInnerArea(before: earlier, after: snapshot) { swipesTakenByInnerList += 1 }
            if attempt == maxSwipes, let earlier = previousSnapshot {
                lastSwipeMoved = !sameSearchContent(earlier, snapshot)
                // 「まだ動いていた(maxSwipes を上げよ)」の文言だけは止まる間際の揺れを数えない(`ScrollMotionEvidence`)。逆走査の門(contentEverMoved)は署名のまま
                lastSwipeMovedBeyondJitter = lastSwipeMoved
                    && ScrollMotionEvidence.moved(before: earlier, after: snapshot, pointScale: driver.pointScale)
                if lastSwipeMoved {
                    noteContentMoved(before: earlier, after: snapshot, site: "last-round")
                    if !overlapNotedThisRead { noteOverlap(nil) }
                    contentEverMoved = true
                    previousSnapshot = snapshot
                }
                // キーボードが縦の一覧の下端を押さえたまま最後の払いでもまだ動いていたら、1回だけ閉じて本数を数え直す(`closeKeyboardHoldingMovingList`)
                if lastSwipeMovedBeyondJitter, vertical, !keyboardRetryTried, startedOnOther == nil {
                    switch try await closeKeyboardHoldingMovingList(step: step, snapshot: snapshot, keyboard: effectiveKeyboard,
                                                                    swept: scrolledContainer, viaXCUITest: viaXCUITest, hintJumps: hintJumps,
                                                                    swipes: swipes, phase: &phase) {
                    case .notApplicable: break
                    case .stopped(let stopped): return stopped
                    case .notClosed(let extent, let tried): keyboardRetryTried = true; keyboardRetryBy = "moving-list:not-closed(\(tried))"; keyboardHeldAreaNotClosed = (extent, tried)
                    case .startedOver(let after):
                        // 途中で立てた枠(払い直しの容器・DR-263 の飛び越し)は縮んだ一覧の矩形 = 閉じた後は立てる前へ戻す
                        // (`step` へ戻さない: Android の自分のダイアログの関所が固定した枠 = `ownDialogSearchGate` は1度しか決めない)
                        keyboardRetryTried = true; keyboardRetryBy = "moving-list:closed"; keyboardClosedAndRecounted = true
                        if let base = searchStepBeforeAreaFrames { searchStep = base; searchStepBeforeAreaFrames = nil }
                        previousSnapshot = after; unmovedRounds = 0; attempt = 0; budgetCredit = 0
                        continue
                    }
                }
            }
            // 本数を使い切っても、ページの内側の一覧だけを送った払いがあれば、その分をページの縁から払い直す(`WebPageLane.tookByInnerArea`)。
            // 直前の1本だけで決めない: 一覧が最後の1本の手前で端に着くと、その1本はページを動かす
            if attempt == maxSwipes, !swipesFromPageEdge, swipesTakenByInnerList > 0,
               !webPagePaths(step: searchStepBeforeAreaFrames ?? searchStep, finger: direction, in: snapshot, needsAnswer: false).isEmpty {
                if let base = searchStepBeforeAreaFrames { searchStep = base; searchStepBeforeAreaFrames = nil }
                swipesFromPageEdge = true; attempt = max(0, maxSwipes - swipesTakenByInnerList); budgetCredit = 0; unmovedRounds = 0; previousSwipeMoved = true; pendingScrollFrameNote = pendingScrollFrameNote ?? WebPageLane.innerNote
                noteSearchTrace(" the swipes only scrolled a list inside the page — swiping from the page edge instead")
            }
            if attempt < maxSwipes {
                // **明示 scrollFrame が解決できないなら、ここで打ち切る(1本も振らない)**。
                // 空振りしたまま全画面スワイプへ黙って退化すると、カード上のボタン等
                // 無関係な要素を発火させ得る(Apple マップの実害: 申告した
                // #MUScrollableStackView が次の瞬間ツリーから落ち、退化したスワイプが
                // カードの「計画」ボタンを叩いて画面遷移した)。**探索中に容器が消えた場合も同型**
                // なので、初回だけでなく毎周チェックする。
                // **scrollContainer ではなく ScrollFrameResolution.scrollFrameUnresolved で判定する**
                // (scrollContainer は殺しスイッチ時に常に nil を返すため、それをそのまま使うと
                // legacy 指定時に「セレクタが実在するのに matched nothing」と誤検知する)
                if await scrollFrameGone(&step, in: snapshot, swipesSent: swipes, phase: &phase) {
                    var missing = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                     hintJumps: hintJumps, swipes: swipes,
                                                     scrollFrameMissing: true,
                                                     maxTruncatedDuringSearch: truncatedDuringSearch)
                    // 容器が消えた理由が「前面を奪われた(消灯・シェード・別のアプリ)」なら、それを言う(払いを送った後だけ)
                    missing.scrollFrameTypeAdvice = Self.scrollFrameTypeAdvice(step, in: snapshot)
                    if !vertical { missing.scrollFrameOuterList = ScrollGeometry.outerList(in: snapshot.elements, screen: snapshot.screen) }
                    if swipes > 0 { missing.appLeftForeground = await frontAppIfSessionAppLeft(searchBundleID, tree: snapshot) }
                    return missing
                }
                // XCUITest の木で引き直した枠(DR-241)は、比べる範囲の側にも写す
                if scrollFrameViaXCUITestTreeThisStep != nil { searchStep.scrollFrameRect = step.scrollFrameRect }
                // **探索の途中で画面の大きさが変わった(端末が回った)なら、端とは言わず止める**:
                // 木の座標系が替わると容器・始点の前提が崩れ、動かないのは端ではなく払いが届かないため
                if let earlier = previousSnapshot, earlier.screen != snapshot.screen {
                    var turned = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                    hintJumps: hintJumps, swipes: swipes,
                                                    maxTruncatedDuringSearch: truncatedDuringSearch)
                    turned.screenResized = true
                    return turned
                }
                // 端は木の署名(2回の不変と猶予)で確かめる。払う前の申告で止めるのは行の順で反転チャットと分かれる上端だけ(`searchStartsAtDeclaredTop`)
                let sameAsBefore = previousSnapshot.map { sameSearchContent($0, snapshot) } ?? false
                if !frameContentSeen { frameContentSeen = BlankAreaTravel.showsContent(step: searchStep, in: snapshot, finger: direction) }
                /// 余白のまま待つ番か = 端と同じ待ちの予算が残っていて、待つべき枠
                func blankWaits(_ framed: FlowStep, _ tree: SnapshotResponse) -> Bool {
                    guard BlankAreaTravel.waitsBeforeTravelling(contentSeen: frameContentSeen, waitWritten: step.timeout != nil, step: framed, in: tree, finger: direction),
                          let budget = ScrollSearchVerdict.endWaitBudget(stepTimeout: step.timeout, action: step.action, contentEverMoved: contentEverMoved, defaultTimeout: tunables.defaultTimeout)
                    else { return false }
                    return clock.now - ScrollSearchVerdict.endWaitStart(contentEverMoved: contentEverMoved, searchStart: searchStart,
                                                                        firstEndClaim: &firstEndClaim, now: clock.now) < .seconds(budget)
                }
                let blankTravel = sameAsBefore && previousSnapshot.map {
                    BlankAreaTravel.cannotTellMovement(from: $0, to: snapshot, step: searchStep, finger: direction)
                } ?? false
                let blankWaiting = blankTravel && blankWaits(searchStep, snapshot)
                if blankTravel, !blankWaiting {
                    // 動いたとも動かなかったとも数えない。払いの本数は使う(previousSwipeMoved = 周回を戻さない)
                    previousSwipeMoved = true; unmovedRounds = 0
                    noteOverlap(nil)
                } else if sameAsBefore {
                    unmovedRounds += 1
                    previousSwipeMoved = false
                    // **最後に動いてから `edgeClaimGraceAfterMove` 経つまでは打ち切らず、残りを待って
                    // もう1本送る**(scrollToEdge と同じ猶予)。末尾に着いてから続きを読み込む一覧は、
                    // 読み込むまで「動かない」に見える(実測: SwiftUI の無限スクロールが loaded=40 で
                    // 打ち切られた。読み込みは末尾到達の 0.8 秒後)。待った後の周回がまた動かなければ打ち切る
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch, let lastMoveAt,
                       clock.now - lastMoveAt < Self.edgeClaimGraceAfterMove {
                        let waitStart = clock.now
                        try await Task.sleep(for: Self.edgeClaimGraceAfterMove - (clock.now - lastMoveAt))
                        phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                        unmovedRounds = Self.unmovedRoundsToStopSearch - 1
                    }
                    // **利用者が `waitSeconds:` を書いたのに何も動かないままなら、その予算の間は端と確定しない**
                    // (読み込み中の骨組みの一覧は数秒後に伸びる。1.5 秒で「何も動かない」と断ると予算を使い切らずに赤になった)。
                    // 書かれていなければ従来どおり(既定の待ちで毎回の失敗探索を遅くしない)。
                    // **動いた後に端へ着いた探索も、書かれた予算の間は端と確定しない**(末尾で遅れて出る要素 = 読み込みの後の「再試行」を
                    // 待つ。人は末尾で読み込みを待つ)。起点は端に着いた最初の時刻(探索に費やした時間を予算から引かない)。
                    // 動かなかった探索は従来どおり探索の開始から数える
                    // **唯一の容器の中での払い直しがまだ撃てるなら、書かれた予算を待つ前に撃つ**(下の打ち切りの段の払い直し)。
                    // 先に待つと、既定の払いが届かない形(SwiftUI の半分のシートの中の行)で select / exist だけが予算(既定 5 秒)を
                    // 待ってから容器の中へ送り直していた(tap は予算が無いので待たない)。払い直しが動かなければ予算の待ちへ戻る
                    // **別の一覧(半分に開いたシート)を避けて比べる一覧の帯を払っていて、その一覧が端に着いた**なら、端とは言わず既定の払い
                    // (始点がシートの中 = シートの一覧を送る)へ戻す。対象がシートの中の先にある画面のため。戻すのは1回だけ。
                    // 逆の順(シートを先に送る)は不可: Flutter のシートは中の一覧を送ると全面まで伸び、背面の一覧を覆い切った(Pixel 4a で実測)
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch, avoidingOtherList,
                       unframedSwipeAvoidingOtherScrollable(step: searchStep, intent: .search, in: snapshot) != nil {
                        avoidingOtherList = false
                        unmovedRounds = 0
                        noteSearchTrace(" the searched list stopped moving while swiped above another scroll area — swiping from the default start (inside that area) instead")
                    }
                    let redirectPending = ContainerRedirect.target(in: snapshot, step: step, vertical: vertical, alreadyTried: containerRedirectTried,
                                                                   contentEverMoved: contentEverMoved, finger: direction, liftedModal: false, isAndroid: isAndroid) != nil
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch, !redirectPending, let budget = ScrollSearchVerdict.endWaitBudget(stepTimeout: step.timeout, action: step.action, contentEverMoved: contentEverMoved, defaultTimeout: tunables.defaultTimeout),
                       // 余白で待つ番の周は、ここまでの間に予算が切れても打ち切らずもう1回読む(次の周が払い続ける側へ移る)
                       blankWaiting || clock.now - ScrollSearchVerdict.endWaitStart(contentEverMoved: contentEverMoved, searchStart: searchStart,
                                                     firstEndClaim: &firstEndClaim, now: clock.now) < .seconds(budget) {
                        let waitStart = clock.now
                        try await Task.sleep(for: Self.unmovedBudgetPollInterval)
                        phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                        unmovedRounds = Self.unmovedRoundsToStopSearch - 1
                        // **待ちの周回は払わず、払いの回数(maxSwipes)にも数えない**(数えると 0.5 秒ごとに1本ずつ食い、書かれた待ちより
                        // 先に尽きる)。払わないのは: 上端で払うと引っ張って更新が走る・待つ前に読んだ古い木で払うと待つ間に出た行を飛ばす。
                        // 引っ張って読む一覧は、待ちに入る前の端の払い(unmovedRoundsToStopSearch 本)で読み込みが始まっている。
                        // 木はこの周回の頭で撮ったもの = 次の周回の比較の基準(変われば上の else が動いたと読む)
                        previousSnapshot = snapshot
                        attempt -= 1
                        continue
                    }
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch {
                        // **打ち切る前に整定まで待って確かめる**(Flutter/Android で
                        // 誤発火): a11y ツリーは遅れて公開されるので、**動いている最中でも
                        // 2周続けて同じ木**が返ることがある。`settledSignature` は
                        // キャッシュを捨てて連続2回一致まで待つので、遅れと停止を区別できる。
                        // 費用は打ち切る局面の1回だけ(正常系には掛からない)
                        let confirmed = try await settledSignature(phase: &phase)
                        if !sameSearchContent(snapshot, confirmed.snapshot) {
                            noteContentMoved(before: snapshot, after: confirmed.snapshot, site: "confirm")
                            noteOverlap(overlapAcross(snapshot, confirmed.snapshot, area: searchStep))
                            snapshot = confirmed.snapshot
                            previousSnapshot = snapshot
                            unmovedRounds = 0
                            contentEverMoved = true
                            continue
                        }
                        // **前面を奪われていたなら、端とは言わず、展開も逆走査も撃たない**(別のアプリの上へ払い続けない)。
                        // 木が変わらない = 端、は自アプリが前面に居る間だけ成り立つ。確かめるのは打ち切る局面の1回だけ
                        if let front = await frontAppIfSessionAppLeft(searchBundleID ?? snapshot.sessionBundleID, tree: snapshot) {
                            var left = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                          hintJumps: hintJumps, swipes: swipes,
                                                          maxTruncatedDuringSearch: truncatedDuringSearch)
                            left.appLeftForeground = front
                            return left
                        }
                        // シート展開ヒントは対象の容器がボトムシートの幾何に合い、かつシートの材料が木にあるときだけ(`SheetGeometry.isPlausibleSheet`)。
                        // scrollFrame 未指定でも判定する: 半開きシートの中で止まる形は指定の有無に関係なく起きる(Apple マップの経路手順)
                        let containerIsPartialHeight = scrollContainer(
                            step: step, in: snapshot, vertical: vertical)
                            .map { SheetGeometry.isPlausibleSheet(frame: $0, in: snapshot) }
                            ?? SheetGeometry.declaredSheetExists(in: snapshot)
                        // **半開きシートの中で1度も動かなかったら、1回だけシートを広げて探し直す**(sheetExpandDrag の doc)
                        // 容器は scrollFrame で指した物だけ(scrollContainer は未指定なら nil・キーボードが出ていれば画面全体 =
                        // シートの幾何に合わない)= 利用者が指していない画面は動かさない
                        let bottomGestureBand = isAndroid ? (await driver.backGestureEdgeWidths())?.bottom ?? 0 : 0
                        if !sheetExpandTried, !contentEverMoved, direction == .up, !defersPartialSheetRecovery, liftedModalFramesThisStep == nil,
                           let frame = scrollContainer(step: step, in: confirmed.snapshot, vertical: true)
                               .flatMap({ ScrollGeometry.intersection($0, confirmed.snapshot.screen) }),
                           SheetGeometry.mayExpandNamedFrame(frame, in: confirmed.snapshot),
                           let touchable = keyboardFreeDragArea(frame, screen: confirmed.snapshot.screen,
                                                                keyboard: KeyboardOcclusion.swipeBlockedFrame(in: confirmed.snapshot)),
                           let drag = SheetGeometry.sheetExpandDrag(container: touchable, screen: confirmed.snapshot.screen,
                                                              bottomGestureBand: bottomGestureBand) {
                            sheetExpandTried = true
                            try await dragWithFallback(fromX: drag.x, fromY: drag.fromY, toX: drag.x, toY: drag.toY,
                                                       pressSeconds: FlowStep.defaultDragPressSeconds,
                                                       durationSeconds: Self.sheetExpandDragSeconds)
                            swipes += 1
                            scrollTraceLastSend = "sheet-expand-drag"
                            let expanded = try await settledSignature(phase: &phase).snapshot
                            if SheetGeometry.sheetExpandGrew(before: frame, after: scrollContainer(step: step, in: expanded, vertical: true),
                                                    screen: expanded.screen) {
                                if pendingScrollFrameNote == nil {
                                    pendingScrollFrameNote = "the list sat in a partially open sheet and did not move,"
                                        + " so the sheet was expanded by a drag inside the scrollFrame first"
                                }
                                unmovedRounds = 0
                                noteOverlap(overlapAcross(confirmed.snapshot, expanded, area: step))  // 広げるドラッグは容器の中を掴む = 中身も送りうる
                                previousSnapshot = expanded
                                continue
                            }
                            scrollSearchTrace.append("drag to expand the sheet \(StepTraceFormat.rect(frame)): it did not grow")
                        }
                        // **キーボードが容器の下部を覆ったまま1度も動かなかったら、副作用の無い手段で閉じて探索を1回だけやり直す**。
                        // キーボードが出ても容器の枠が縮まない構成(RN の Android)では、キーボードの下の欄は送りで出せない。人はキーボードを
                        // 閉じてから探す(tap / type と同じ `closeKeyboardWithoutSideEffects`。Enter は撃たない)。閉じられなければ従来の失敗文
                        if !keyboardRetryTried, !contentEverMoved, startedOnOther == nil, KeyboardWait.isShown(confirmed.snapshot),
                           let keyboard = KeyboardOcclusion.resolve(reported: confirmed.snapshot.keyboardFrame,
                                                                    in: confirmed.snapshot.elements, screen: confirmed.snapshot.screen).frame,
                           let rescueForm = KeyboardGeometry.rescueForm(
                               keyboard, container: ContainerGeometry.unlessInputField(scrollContainer(step: step, in: confirmed.snapshot, vertical: vertical), step: step, in: confirmed.snapshot)
                                   ?? ContainerGeometry.uniqueListContainer(in: confirmed.snapshot, vertical: vertical)?.frame
                                   ?? confirmed.snapshot.screen, screen: confirmed.snapshot.screen) {
                            keyboardRetryTried = true; keyboardRetryBy = "unmoved-rescue:closed"
                            let closing = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
                            if case .notClosed(let tried) = closing { keyboardRescueNotClosed = tried; keyboardRetryBy = "unmoved-rescue:not-closed(\(tried))" }
                            if case .closed(let closedNote, let after, _) = closing {
                                // 閉じた後にキーボードの上の要素が消えていたら画面が変わった = 探索を止めて押さない(`keyboardCloseStoppedSearch`)
                                if let stopped = keyboardCloseStoppedSearch(step: step, closedNote: closedNote, before: confirmed.snapshot, keyboard: keyboard,
                                                                            after: after, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                                if pendingScrollFrameNote == nil {
                                    switch rescueForm {
                                    case .covered:
                                        pendingScrollFrameNote = "nothing moved while the soft keyboard covered the scroll area, so the search \(closedNote)"
                                            + " and started over"
                                    case .squeezed(let visibleHeight):
                                        pendingScrollFrameNote = "nothing moved while the soft keyboard held the scroll area to a height of \(Int(saturating: visibleHeight.rounded())),"
                                            + " so the search \(closedNote) and started over"
                                    }
                                }
                                // 本数も数え直す(途中で閉じた経路 `.startedOver` と同じ)。数え直さないと閉じる前の払いが予算を食い、閉じた後は1本で尽きる
                                step = NamedScrollFrame.reframed(step, before: confirmed.snapshot, after: after)
                                searchStep = NamedScrollFrame.reframed(searchStep, before: confirmed.snapshot, after: after)
                                if namedScrollFrameThisStep != nil { startSnapshot = after }
                                previousSnapshot = after; unmovedRounds = 0; attempt = 0; budgetCredit = 0; keyboardClosedAndRecounted = true
                                continue
                            }
                        }
                        sentPageArea = nil  // ここから下の払い直しは枠の外に置く
                        if !webPageAtTop, let moved = try await swipeFromPageEdge(step: searchStepBeforeAreaFrames ?? searchStep, finger: direction, in: confirmed.snapshot,
                                                                   sent: &swipes, viaXCUITest: &viaXCUITest, leftInertia: &leftInertia, phase: &phase,
                                                                   same: sameSearchContent) {
                            noteContentMoved(before: confirmed.snapshot, after: moved, site: "page-edge")
                            noteOverlap(overlapAcross(confirmed.snapshot, moved, area: searchStep))
                            innerListOfTarget = step.scrollFrame == nil && step.scrollFrameRect == nil
                                ? WebPageLane.innerAreaCarryingTarget(step: step, before: confirmed.snapshot, after: moved) : nil
                            innerListUntried = innerListOfTarget != nil
                            contentEverMoved = true; lastMoveAt = clock.now; unmovedRounds = 0; previousSnapshot = moved
                            continue
                        }
                        // **枠なしの払いが1度も動かなかったら(動いた後に止まった回は `ContainerRedirect.target` の条件つきで)、木に唯一の scrollable の中で1回だけ払い直す**(横向きの低い一覧で
                        // 既定の始点が一覧の外に落ちる)。ブリッジ既定の始点は変えない = この失敗経路でだけ撃つ。
                        // 動かなかったと観測した後の別の始点での払いで、探索の一部(届いたか分からない操作の撃ち直しではない)。
                        // 容器が複数なら当てずに払わない(失敗文が scrollFrame を勧める)。動いたときだけ探索を続ける
                        if let only = ContainerRedirect.target(in: confirmed.snapshot, step: step, vertical: vertical, alreadyTried: containerRedirectTried,
                                                               contentEverMoved: contentEverMoved, finger: direction, liftedModal: liftedModalFramesThisStep != nil, isAndroid: isAndroid) {
                            containerRedirectTried = true
                            var redirected = step
                            redirected.scrollFrameRect = only.frame
                            if let path = scrollPath(step: redirected, intent: .search, in: confirmed.snapshot)
                                .map({ isAndroid ? $0 : ContainerRedirect.startingOnVisibleRow($0, container: only, in: confirmed.snapshot) ?? $0 })
                                .map({ ContainerRedirect.clearingFloatingPressable($0, container: only, in: confirmed.snapshot, vertical: vertical,
                                                                                   reach: TapTargetGeometry.dragStartPressableReachPt * driver.pointScale) }),
                               !flutterReadsAsTap(path) {
                                // 木だけ渡す = ホイールの始点だけ確かめる(キーボードの寄せは step を渡したときだけ)
                                let viaX = try await swipeWithFallback(direction, intent: .search, path: path,
                                                                       guardingKeyboardIn: confirmed.snapshot, phase: &phase)
                                if viaX { viaXCUITest = true }
                                if !searchSendLeavesNoInertia(swipedViaXCUITest: viaX) { leftInertia = true }
                                swipes += 1
                                scrollTraceLastSend = "container-redirect-swipe"; scrollSearchOnlyAreaSwept = only.frame
                                let after = try await settledSignature(phase: &phase).snapshot
                                let regionSignature: (SnapshotResponse) -> String = {
                                    ContentSignature.of(SearchContentRegion.contentElements(SearchContentRegion.region(redirected, in: $0), $0.elements))
                                }
                                if regionSignature(after) != regionSignature(confirmed.snapshot) {
                                    if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                                    searchStep = redirected
                                    redirectedArea = only
                                    noteCodesThisStep.insert(.scrollRedirectedToContainer)
                                    if pendingScrollFrameNote == nil {
                                        pendingScrollFrameNote = ContainerRedirect.note(vertical: vertical)
                                    }
                                    noteContentMoved(before: confirmed.snapshot, after: after, site: "container-redirect")
                                    noteOverlap(overlapAcross(confirmed.snapshot, after, area: redirected))
                                    contentEverMoved = true
                                    lastMoveAt = clock.now
                                    unmovedRounds = 0
                                    previousSnapshot = after
                                    continue
                                }
                                // 余白から余白へ動いた送りは同じに見える。まだ送れると申告している間は、この容器の中を払い続ける
                                if BlankAreaTravel.cannotTellMovement(from: confirmed.snapshot, to: after, step: redirected, finger: direction) {
                                    if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                                    searchStep = redirected; redirectedArea = only
                                    noteCodesThisStep.insert(.scrollRedirectedToContainer)
                                    if pendingScrollFrameNote == nil { pendingScrollFrameNote = ContainerRedirect.note(vertical: vertical) }
                                    noteSearchTrace(" swiped inside the only scroll area, which shows nothing yet and still reports room to scroll")
                                    noteOverlap(nil)
                                    // 待つ番なら、次の周は払わずに読み直しから入る(本線の余白の扱いと同じ)
                                    unmovedRounds = blankWaits(redirected, after) ? Self.unmovedRoundsToStopSearch - 1 : 0
                                    previousSnapshot = after
                                    continue
                                }
                                refusedSend = refusedSearchSend(path, finger: direction, viaXCUITest: viaX, step: redirected, redirectedTo: only)
                                // 払った1本は swipes に数えたので記録にも残す(残さないと失敗文の本数と記録が食い違う)
                                scrollSearchTrace.append("swipe inside the only scroll area \(StepTraceFormat.rect(only.frame)) starting at"
                                    + " \(StepTraceFormat.number(path.fromX.rounded())),\(StepTraceFormat.number(path.fromY.rounded())): nothing moved")
                            }
                        }
                        // in-app の容器が送りを断って動かなかっただけなら、端と言う前に本物の指で確かめる
                        if let refused = refusedSend, !refusalConfirmed, liftedModalFramesThisStep == nil, !KeyboardWait.isShown(confirmed.snapshot) {
                            refusalConfirmed = true; refusedSend = nil
                            let (moved, after) = try await confirmRefusedSendByFinger(refused, finger: direction, in: confirmed.snapshot, phase: &phase)
                            viaXCUITest = true; leftInertia = true
                            swipes += 1
                            scrollTraceLastSend = "refused-send-by-finger"
                            if moved {
                                sendsByFinger = true
                                if let area = refused.redirectedTo {
                                    if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                                    searchStep = refused.step; redirectedArea = area
                                    noteCodesThisStep.insert(.scrollRedirectedToContainer)
                                    if pendingScrollFrameNote == nil { pendingScrollFrameNote = ContainerRedirect.note(vertical: vertical) }
                                }
                                noteContentMoved(before: confirmed.snapshot, after: after, site: "refused-send-by-finger")
                                noteOverlap(overlapAcross(confirmed.snapshot, after, area: refused.step))
                                contentEverMoved = true; lastMoveAt = clock.now; unmovedRounds = 0; previousSnapshot = after
                                continue
                            }
                            scrollSearchTrace.append("swipe by finger after the scroll area refused the in-app scroll: nothing moved")
                        }
                        // 予算の待ちを払い直しのために飛ばした回(上の redirectPending)は、払い直しが動かなかった・撃てなかった
                        // (整定した木で門が閉じた)なら、予算が残っていれば待ちへ戻る(払わずに読み直す)。待たずに打ち切ると書かれた予算を縮める
                        if redirectPending, let budget = ScrollSearchVerdict.endWaitBudget(stepTimeout: step.timeout, action: step.action, contentEverMoved: contentEverMoved, defaultTimeout: tunables.defaultTimeout),
                           clock.now - ScrollSearchVerdict.endWaitStart(contentEverMoved: contentEverMoved, searchStart: searchStart,
                                                         firstEndClaim: &firstEndClaim, now: clock.now) < .seconds(budget) {
                            containerRedirectTried = true
                            unmovedRounds = Self.unmovedRoundsToStopSearch - 1
                            previousSnapshot = confirmed.snapshot
                            attempt -= 1
                            continue
                        }
                        // 打ち切り確定時点(confirmed)で引き直す(ループ先頭の effectiveKeyboard は settledSignature より前の木)
                        let stoppedKeyboard = KeyboardOcclusion.resolve(reported: confirmed.snapshot.keyboardFrame,
                            in: confirmed.snapshot.elements, screen: confirmed.snapshot.screen).frame
                        var result = ScrollSearchResult(found: false, fallback: nil,
                                                        viaXCUITest: viaXCUITest,
                                                        hintJumps: hintJumps,
                                                        swipes: swipes, stoppedUnmoving: true,
                                                        contentEverMoved: contentEverMoved,
                                                        containerIsPartialHeight: containerIsPartialHeight,
                                                        maxTruncatedDuringSearch: truncatedDuringSearch,
                                                        keyboardFrame: stoppedKeyboard)
                        result.scrollFrameOtherAxis = ExplicitScrollFrame.scrollFrameRunsOtherAxis(
                            step: step, in: confirmed.snapshot, vertical: vertical)
                        result.contentSkipped = contentSkipped
                        result.passedTextlessRows = contentSkipped ? passedTextlessRows.unread : []; result.passedRowsArea = passedRowsArea()
                        result.readRowIDs = passedTextlessRows.seenInWindow
                        recordSameAxisAreas(&result, step: step, snapshot: confirmed.snapshot, vertical: vertical, swept: scrolledContainer)
                        result.searchedVertically = vertical
                        result.startedOnScrim = scrimStartName
                        result.keyboardRescueNotClosed = keyboardRescueNotClosed
                        result.scrimStartTreeHasList = searchStartTreeHasList
                        result.measuredShiftWhileUnmoving = measuredShiftMax
                        result.ownerChangedDuringSearch = ownerChanged
                        result.startedOnOtherApp = startedOnOther.flatMap { owner in launchedBundleID.map { (owner, $0) } }
                        // 未指定の全画面探索が的外れな案内(シート展開・端到達)を出す前に、
                        // 探索方向に合う宣言済みの容器を名指しできないか確かめる
                        if step.scrollFrame == nil, step.scrollFrameRect == nil {
                            result.directionMatchedScrollFrameCandidate =
                                Self.directionMatchedScrollFrameCandidate(in: confirmed.snapshot,
                                                                          vertical: vertical, excludingSwept: scrollSearchOnlyAreaSwept)
                        }
                        // 逆走査がページを動かす前に聞く
                        if contentEverMoved, startedOnOther == nil {
                            result.endedPageInnerAreas = await innerAreasOfEndedPage(
                                step: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: confirmed.snapshot),
                                finger: direction, in: confirmed.snapshot, start: startSnapshot)
                        }
                        // **順方向で1度も動かなかったら逆走査しない**: 逆走査は飛び越しの救済で、動いていなければ
                        // 何も通り過ぎていない。撃つと指定と逆の向きを探す別の機能になり、`scrollTo(direction: .up)` が
                        // 先頭から下の要素を見つけて成功する(「上にある」の確認にならない)
                        // 始点が起こしたアプリでない探索は撃たない(別のアプリの画面を逆向きの遅いドラッグで動かす)
                        // **通り過ぎた根拠が無ければ撃たない**(DR-337。`noteSweepWithheld` が失敗文の材料を残す)
                        guard startedOnOther == nil, contentEverMoved, !frameOtherAxis, recoverOnMiss, step.containerInference ?? true,
                              // 半開きシートで呼び手が展開・再試行するなら、逆走査はそちらの
                              // 再試行(全画面高)に譲る(defersPartialSheetRecovery の宣言参照)
                              !(defersPartialSheetRecovery && containerIsPartialHeight),
                              let container = (ContainerGeometry.reverseSweepArea(scrolled: scrolledContainer,
                                  explicit: SearchContentRegion.explicitScrollFrameRegion(searchStep, in: snapshot, vertical: vertical), in: snapshot, isAndroid: isAndroid) ?? hintDraggedArea)
                                  .flatMap({ ScrollGeometry.intersection(sweepAreaKeepingWebPage($0, searching: direction, step: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: snapshot), in: snapshot), snapshot.screen) }),
                              !noteSweepWithheld(&result)
                        else { return result }
                        // **端に着いたのに見つからない = 途中で飛び越した可能性**。
                        // 既定経路(scrollFrame 未指定)は刻みがブリッジ任せで縮められないので、
                        // ここでだけ推測した容器で細刻みの逆走査を掛ける
                        // (通常の送りには触らない = 2度撤回した「暗黙の座標化」にならない)
                        let recoveredBySweep = try await reverseSweep(step: step, container: container,
                                                                      searching: direction, start: startSnapshot,
                                                          maxDrags: ScrollRecoveryGeometry.reverseSweepBudget(forwardSwipes: swipes, contentSkipped: contentSkipped),
                                                          phase: &phase)
                        // 撃てた本数で決める(最初の1本が撃てずに諦めた回に「逆走査した」と言わない)
                        result.reverseSweepRan = reverseSweepDragsSent > 0
                        result.reverseSweepDrags = reverseSweepDragsSent
                        result.reverseSweepMovedNothing = reverseSweepDragsSent > 0 && !reverseSweepMovedContent
                        result.reverseSweepReachedStart = reverseSweepReachedStart
                        adoptReverseSweepStop(into: &result)
                        if let recovered = recoveredBySweep {
                            result.found = true
                            result.fallback = recovered.fallback
                            result.element = recovered.element
                            result.reverseSweeps += 1
                            result.searchFinger = direction
                            result.targetNeverSeenForward = !targetSeenForward && !contentSkipped  // 順方向が行を飛び越した探索は行き過ぎの証拠が立っている
                            // 推測した容器に**申告済みの容器**が重なっていればその名前を出す。
                            // 重ならなければ nil のまま = 注記は総称に留める(推測した矩形を
                            // 座標で名乗っても `scrollFrame:` には書けない)
                            result.suggestedScrollFrame = ScrollFrameCandidates.selector(
                                matching: container, in: snapshot)
                        }
                        return result
                    }
                } else {
                    previousSwipeMoved = true
                    // **比較が成立した回だけ**「動いた」と数える(1周目は previousSnapshot が
                    // 無いので、ここへ来ても何とも比べていない)
                    if let earlier = previousSnapshot {
                        noteContentMoved(before: earlier, after: snapshot, site: "swipe")
                        if WebPageLane.tookByInnerArea(before: earlier, after: snapshot) { swipesTakenByInnerList += 1 }
                        innerListOfTarget = step.scrollFrame == nil && step.scrollFrameRect == nil
                            ? WebPageLane.innerAreaCarryingTarget(step: step, before: earlier, after: snapshot) : nil
                        if !overlapNotedThisRead { noteOverlap(nil) }  // 動いたのに重なりを量れなかった組(id の無い行だけが動いた 等)
                        contentEverMoved = true
                        lastMoveAt = clock.now
                    }
                    unmovedRounds = 0
                }
                // 名指しの Web の枠が端に着いたら、払わずに読み直して端を確かめる(払いの周回は1つ使う = 動き続ける頁でも maxSwipes で終わる)
                // `step` で聞く: `searchStep` の枠はツールが推定して立てることがあり(飛び越し・払い直し)、それは端に着いたら外側を送ってよい
                // ブラウザのページは、先頭で上へ払うと引っ張って再読み込みになり、一覧の端の申告も古いことがある。払うたびに先に聞く
                let namedAtEnd = DeclaredScrollEdge.namedWebAreaAtEnd(step: step, in: snapshot, finger: direction)
                let webPage = await searchPageCheck(named: step, unframed: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: snapshot),
                                                    finger: direction, in: snapshot, declared: namedAtEnd)
                if namedAtEnd, !webPage.moves,
                   !declaredEdgeDeparture.contradicts(step: step, in: snapshot, finger: direction) {
                    noteEndFact("namedWebArea", "at-its-end")
                    previousSnapshot = snapshot
                    continue
                }
                cover.heldPageAreas = webPage.held
                webPageAtTop = webPage.atTop || webPage.held != nil
                if webPageAtTop {
                    noteEndFact("webPage", webPage.atTop ? "at-top" : "areas-undecided")
                    if swipes == 0, previousSnapshot == nil, ownerChanged == nil, traced == nil, startedOnOther == nil {
                        if let stopped = try await declaredTopWaitOrStop(step: searchStep, first: snapshot, since: searchStart, viaXCUITest: viaXCUITest, phase: &phase) { return stopped }
                        declaredTopRetries += 1; attempt -= 1; continue
                    }
                    // 動いた後に着いた先頭・覆われた対象がある回: 名指しの Web の枠と同じに、払わずに読み直して端を確かめる
                    containerRedirectTried = true
                    previousSnapshot = snapshot
                    continue
                }
                // ヒント跳躍: 距離が分かるときは固定幅スワイプでなく長距離ドラッグで寄せる。
                // ドラッグ後は静止を待たず次周回のスナップショット(25ms)で測り直す(自己補正)
                let hintArea = webPage.aside ?? (unmovedRounds == 0 || innerListUntried ? innerListOfTarget : nil)
                if let jump = ScrollHintJump.offscreenJump(step: step, snapshot: snapshot, finger: direction),
                   let container = hintDragArea(step: searchStep, in: snapshot, inner: hintArea),
                   // **キーボードを避けて掴む**(置き場が無ければ撃たない。キーボードが無ければ screen のまま)
                   let visibleScreen = keyboardFreeDragArea(snapshot.screen, screen: snapshot.screen, keyboard: dragBlocked),
                   let jumped = await hintDrag(jump: jump, container: container,
                                               viewport: visibleScreen,
                                               screen: snapshot.screen,
                                               stopsAtTarget: true, phase: &phase) {
                    hintJumps += jumped.drags
                    innerListUntried = false
                    sentPageArea = hintArea.map { ($0, webPage.aside != nil) }
                    leftInertia = jumped.coasts || restingDragMayLoseNextTouch
                    if !isAndroid { hintDraggedArea = container }
                    swipes += jumped.drags
                    scrollTraceLastSend = "hint-drag"
                    previousSnapshot = snapshot
                    sentPlainSwipe = true
                    continue
                }
                // **この探索がまだ1度も動かせておらず、直前の1本も何も動かさなかったときだけ**離す瞬間に
                // 速度を残す(FTSwipeIntent.searchFling)。一度でも動いた後は掛けない —— 木の公開の遅れで
                // 「動かなかった」に見える周回があり、そこで慣性を足すと対象を飛び越す
                let intent: FTSwipeIntent = !contentEverMoved && unmovedRounds > 0 ? .searchFling : .search
                // 枠なしの払いの始点(ブリッジ既定の点)が全面を覆う押せる要素の上なら、撃ったうえで注記する(`ScrollStartCover`)
                if swipes == 0, !webPage.moves, previousSnapshot == nil, ownerChanged == nil, traced == nil, startedOnOther == nil, !(avoidingOtherList && unframedVisibleBandAboveOtherScrollable(step: searchStep, intent: .search, in: snapshot) != nil),  // 申告の上端で払わずに止める(対象が木に無い回だけ = 覆われた対象は払って出す。暗幕の注記より前。シートの上の帯を払う形は容器が違う)
                   DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: isAndroid, step: searchStep, in: snapshot, finger: direction) {
                    // 申告が古いと分かる回は本当は上端でない = 探す手は払う。無いことで緑や空になる手だけは払わずに断る
                    // (対象が無ければ払いは本当の端の外まで行き、頁が再読み込みされうる)
                    if !declaredEdgeDeparture.contradicts(step: searchStep, in: snapshot, finger: direction) {
                        if let fact = declaredEdgeDeparture.mismatch(step: searchStep, in: snapshot, finger: direction) { noteEndFact("edgeRecordMismatch", fact) }
                        if let stopped = try await declaredTopWaitOrStop(step: searchStep, first: snapshot, since: searchStart, viaXCUITest: viaXCUITest, phase: &phase) { return stopped }
                        declaredTopRetries += 1; attempt -= 1; continue  // 木が変わった = 次の周回(前面・持ち主の確かめ・解決)で読み直す。待ちは払いの周回を使わない。払っていないので前の読みは残さない(残すと木の変化を払いの移動・飛び越しと数える)
                    }
                    if step.assert == "notExists" || step.action == "select" { return staleDeclaredTopStop(step: searchStep, viaXCUITest: viaXCUITest) }
                }
                let asidePath = swipeInsideAsideArea(webPage.aside, step: searchStep, intent: intent, in: snapshot)
                if let aside = webPage.aside, asidePath == nil {  // 動く枠が小さすぎて払えない。中央を払うとページを引っ張る
                    cover.heldPageAreas = WebPageLane.HeldAreas(names: ScrollFrameCandidates.selector(matching: aside, in: snapshot).map { [$0] } ?? [], noRoom: true)
                    webPageAtTop = true
                    containerRedirectTried = true
                    previousSnapshot = snapshot
                    continue
                }
                if swipes == 0 {
                    let startPath = asidePath ?? scrollPath(step: searchStep, intent: intent, in: snapshot)
                        ?? (avoidingOtherList ? unframedSwipeAvoidingOtherScrollable(step: searchStep, intent: intent, in: snapshot) : nil)
                        ?? unframedSwipeStartingInsidePage(step: searchStep, intent: intent, in: snapshot)
                    noteScrimStart(path: startPath, step: step, in: snapshot, finger: direction, intent: intent)
                    if isAndroid, startPath == nil, searchStep.scrollFrame == nil, searchStep.scrollFrameRect == nil {
                        cover.skippedLists = SwipeSkippedLists.atFirstSwipe(in: snapshot,
                            start: ScrollStartCover.androidDefaultSwipeStart(finger: direction, intent: intent, screen: snapshot.screen),
                            finger: direction)
                    }
                    scrimStartName = await recordAndroidSearchStartCover(path: startPath, step: step, in: snapshot, finger: direction, intent: intent)
                }
                let edgePath = swipesFromPageEdge
                    ? webPagePaths(step: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: snapshot), finger: direction, in: snapshot, needsAnswer: false).first
                    : searchStep.scrollFrameRect == nil ? nil  // ツールがページの大きさの枠を立てた後も、先頭のページでは内側の枠を払う(枠なしの払いは下)
                    : redirectedArea.map({ $0.type != "webView" && $0.frame == searchStep.scrollFrameRect }) == true ? nil  // 一覧へ払い直した後は下の軌跡のまま(浮いたボタンを避けたずらしがここには無い)
                    : unframedSwipeInsideWebArea(step: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: snapshot), intent: intent, in: snapshot)
                let searchPath = asidePath ?? edgePath ?? scrollPath(step: searchStep, intent: intent, in: snapshot).map { path in
                    // 払い直した後の払いも同じ始点を使う = 見えている行から始め、同じ浮いた要素を避ける
                    guard let area = redirectedArea, searchStep.scrollFrameRect == area.frame else { return path }
                    let onRow = isAndroid ? path : ContainerRedirect.startingOnVisibleRow(path, container: area, in: snapshot) ?? path
                    return ContainerRedirect.clearingFloatingPressable(onRow, container: area, in: snapshot, vertical: direction == .up || direction == .down,
                                                                       reach: TapTargetGeometry.dragStartPressableReachPt * driver.pointScale)
                }
                    ?? (avoidingOtherList ? unframedSwipeAvoidingOtherScrollable(step: searchStep, intent: intent, in: snapshot) : nil)
                    ?? unframedSwipeInsideOpenPanel(step: searchStep, intent: intent, in: snapshot)
                    ?? unframedSwipeInsideWebArea(step: searchStep, intent: intent, in: snapshot)
                    ?? unframedSwipeStartingInsidePage(step: searchStep, intent: intent, in: snapshot)
                if searchPath == nil, let stopped = liftedNoPathRefusal(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                // 名指しの枠をキーボードが隠していて払えない回は、閉じて次の周で対象を探し直してから払う(閉じた直後に払うと、閉じて見えた対象を
                // 通り過ぎて notExist が緑になる)。閉じても払えなければ次の周の払いの出口(`swipeWithFallback`)が止める
                if searchPath == nil, let noRoom = scrollFrameNoRoomThisStep, !keyboardRetryTried, KeyboardWait.isShown(snapshot) {
                    keyboardRetryTried = true; keyboardRetryBy = "frame-without-room:closed"
                    let after = try await closeKeyboardHidingNamedFrame(noRoom, in: snapshot, step: step, phase: &phase)
                    step = NamedScrollFrame.reframed(step, before: snapshot, after: after)
                    searchStep = NamedScrollFrame.reframed(searchStep, before: snapshot, after: after)
                    // 払っていない = 払いの周回を使わない・前の読みを残さない(申告の上端の待ちと同じ。閉じた動きを払いの移動と数えない)
                    previousSnapshot = nil; unmovedRounds = 0; declaredTopRetries += 1; attempt -= 1
                    if swipes == 0 { startSnapshot = after }
                    continue
                }
                keyboardClosedBeforeSwipe = nil
                let holding = keyboardHeldAtSwipes != swipes
                let swipedViaXCUITest = try await swipeWithFallback(direction, intent: intent,
                                                                    path: searchPath,
                                                                    guardingKeyboardIn: snapshot, step: searchStep,
                                                                    holdingAfterKeyboardClose: holding,
                                                                    phase: &phase)
                if holding, let closed = keyboardClosedBeforeSwipe {
                    if let stopped = lookAgainAfterKeyboardClose(closed, before: snapshot) { return stopped }
                    continue
                }
                if swipedViaXCUITest { viaXCUITest = true }
                if !searchSendLeavesNoInertia(swipedViaXCUITest: swipedViaXCUITest) { leftInertia = true }
                sentPageArea = asidePath == nil ? nil : webPage.aside.map { ($0, true) }
                refusedSend = refusedSearchSend(searchPath, finger: direction, viaXCUITest: swipedViaXCUITest, step: searchStep)
                swipes += 1
                scrollTraceLastSend = "swipe"
                previousSnapshot = keyboardClosedBeforeSwipe ?? snapshot
                sentPlainSwipe = true
                if let closed = keyboardClosedBeforeSwipe {
                    if swipes == 1 { startSnapshot = closed }
                    step = NamedScrollFrame.reframed(step, before: snapshot, after: closed)
                    searchStep = NamedScrollFrame.reframed(searchStep, before: snapshot, after: closed)
                }
                attempt = ScrollSearchBudget.attemptAfterSending(attempt: attempt, previousSwipeMoved: previousSwipeMoved)
                swipeAwaitingWeight = true
            }
        }
        // **弾切れでも逆走査を1回だけ試す**(実測: 端のバウンスで内容署名が毎周
        // 揺れ、「2周連続不変」の端判定に到達しないまま maxSwipes を使い切る形が RN の
        // 横カルーセルで 2/10 残った。既に通り過ぎている公算が高い局面で、失敗経路限定なので
        // 正常系のコストはゼロ。ゲートは stoppedUnmoving 側の逆走査と同じ = 通り過ぎた根拠が無ければ撃たない(DR-337。RN の横カルーセルは
        // 払いごとに残る項目が1つ = thin で撃つ。陽性対照 E2E-RN 89。横の払いが前の読みの項目を2つ以上容器に残す形なら撃たなくなる)
        var reverseSweepRan = false
        var reverseSweepDrags = 0
        var reverseSweepMovedNothing = false
        var reverseSweepStartReached = false
        // **「動いた」の根拠が木全体の署名だけのときは撃たない**: 領域が採れない画面(`SearchContentRegion.region` が nil)で、位置の動いた/
        // 入れ替わった容器(scrolledContainer)を1度も観測していないなら、動いたのは容器の外の動き続ける表示(時計・ティッカー)かもしれず、
        // 動いていない一覧を先頭側へ引き戻す(順方向で動かなかった探索は逆走査しない、という決定の裏口になる)。
        // 例外は跳躍で掴んだ枠(`hintDraggedArea`): 動かした枠が分かっている。相手はその枠だけ(形から推定した別の容器を払わない)
        let movedByEvidence = contentEverMoved
            && (scrolledContainer != nil || previousSnapshot.flatMap { SearchContentRegion.region(searchStep, in: $0) } != nil)
        // 順方向で1度も動かなかったら撃たない(端で打ち切った側の guard と同じ理由)
        // 逆走査がこの探索で走ったときだけ打ち切りの控えを写す(控えは次の逆走査の始めまで前のステップの分が残る)
        var sweepRanHere = false
        // 逆走査がページを動かす前に聞く
        var endedPageAreas: [String]?
        if movedByEvidence, lastSwipeMovedBeyondJitter, let last = previousSnapshot {
            endedPageAreas = await innerAreasOfEndedPage(step: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: last),
                                                         finger: direction, in: last, start: startSnapshot)
        }
        var exhausted = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                           hintJumps: hintJumps, swipes: swipes,
                                           maxTruncatedDuringSearch: truncatedDuringSearch)
        if startedOnOther == nil, movedByEvidence || (contentEverMoved && hintDraggedArea != nil), !frameOtherAxis, recoverOnMiss, step.containerInference ?? true,
           let latest = previousSnapshot,
           let container = ((movedByEvidence ? ContainerGeometry.reverseSweepArea(scrolled: scrolledContainer,
               explicit: SearchContentRegion.explicitScrollFrameRegion(searchStep, in: latest, vertical: direction == .up || direction == .down), in: latest, isAndroid: isAndroid) : nil) ?? hintDraggedArea)
               .flatMap({ ScrollGeometry.intersection(sweepAreaKeepingWebPage($0, searching: direction, step: WebPageLane.unframed(searchStep, base: searchStepBeforeAreaFrames, in: latest), in: latest), latest.screen) }),
           !noteSweepWithheld(&exhausted) {
            let recoveredBySweep = try await reverseSweep(step: step, container: container,
                                                          searching: direction, start: startSnapshot,
                                                          maxDrags: ScrollRecoveryGeometry.reverseSweepBudget(forwardSwipes: swipes, contentSkipped: contentSkipped),
                                                          phase: &phase)
            reverseSweepRan = reverseSweepDragsSent > 0
            reverseSweepDrags = reverseSweepDragsSent
            reverseSweepMovedNothing = reverseSweepRan && !reverseSweepMovedContent
            reverseSweepStartReached = reverseSweepReachedStart
            sweepRanHere = true
            if let recovered = recoveredBySweep {
                var result = ScrollSearchResult(found: true, fallback: recovered.fallback,
                                                viaXCUITest: viaXCUITest,
                                                hintJumps: hintJumps, swipes: swipes,
                                                maxTruncatedDuringSearch: truncatedDuringSearch)
                result.element = recovered.element; result.reverseSweeps = 1
                result.searchFinger = direction
                result.targetNeverSeenForward = !targetSeenForward && !contentSkipped  // 順方向が行を飛び越した探索は行き過ぎの証拠が立っている
                result.contentEverMoved = true  // 逆走査は中身が動いた探索でだけ走る(上の guard)
                result.suggestedScrollFrame = ScrollFrameCandidates.selector(matching: container,
                                                                             in: latest)
                return result
            }
        }
        exhausted.reverseSweepRan = reverseSweepRan
        exhausted.reverseSweepDrags = reverseSweepDrags
        exhausted.reverseSweepMovedNothing = reverseSweepMovedNothing
        exhausted.reverseSweepReachedStart = reverseSweepStartReached
        if sweepRanHere { adoptReverseSweepStop(into: &exhausted) }
        exhausted.scrollFrameOtherAxis = frameOtherAxis
        exhausted.contentSkipped = contentSkipped
        exhausted.passedTextlessRows = contentSkipped ? passedTextlessRows.unread : []; exhausted.passedRowsArea = passedRowsArea()
        if let latest = previousSnapshot {
            recordSameAxisAreas(&exhausted, step: step, snapshot: latest, vertical: direction == .up || direction == .down, swept: scrolledContainer)
        }
        exhausted.ownerChangedDuringSearch = ownerChanged
        exhausted.startedOnOtherApp = startedOnOther.flatMap { owner in launchedBundleID.map { (owner, $0) } }
        // 最後の払いで動いたときだけ(途中で動いて末尾で止まった探索に「端に着いていない」と言わない)
        exhausted.exhaustedWhileMoving = movedByEvidence && lastSwipeMovedBeyondJitter && endedPageAreas == nil
        exhausted.endedPageInnerAreas = endedPageAreas
        exhausted.contentEverMoved = contentEverMoved  // 記録(`scrollSearchEnd` の contentEverMoved)が「moved N」と食い違わないように
        exhausted.keyboardHeldAreaNotClosed = keyboardHeldAreaNotClosed
        exhausted.keyboardClosedAndRecounted = keyboardClosedAndRecounted
        if avoidingOtherList { exhausted.unsentFrontList = previousSnapshot.flatMap { unsentFrontList(step: searchStep, in: $0) } }
        if step.scrollFrame == nil, step.scrollFrameRect == nil, let latest = previousSnapshot {
            exhausted.directionMatchedScrollFrameCandidate =
                Self.directionMatchedScrollFrameCandidate(in: latest,
                                                          vertical: direction == .up || direction == .down, excludingSwept: scrollSearchOnlyAreaSwept)
        }
        return exhausted
    }
}
