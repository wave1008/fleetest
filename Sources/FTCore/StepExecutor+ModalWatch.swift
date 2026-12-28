import Foundation

/// 探索1回の関所の控え(`StepExecutor.modalGateOnce`)。`checked` = 評価を済ませた(iOS は最初の読み・Android は固めたか断った)。
/// `dialogClearedTree` = Android で窓の行を引いて何もしないと出たときの木の指紋(前面の窓の枠と要素の id・ラベル・枠): 同じ木のうちは
/// 引き直さない(払いのたびに adb を払わない)・木が変われば引き直す(開く途中だったダイアログ・後から出たダイアログ。窓の枠は開く途中から
/// 同じなので枠だけでは見分けられない)
struct ModalGateState {
    var checked = false
    var dialogClearedTree: Int?

    static func treeSignature(_ snapshot: SnapshotResponse) -> Int {
        var hasher = Hasher()
        // 関所(`ScrollStartCover.ownDialogSearchGate`)が読む欄を全部入れる
        hasher.combine(snapshot.activeWindowFrame.map { [$0.x, $0.y, $0.width, $0.height] })
        hasher.combine([snapshot.screen.x, snapshot.screen.y, snapshot.screen.width, snapshot.screen.height])
        hasher.combine(KeyboardWait.isShown(snapshot))
        for element in snapshot.elements {
            hasher.combine(element.identifier)
            hasher.combine(element.label)
            hasher.combine([element.frame.x, element.frame.y, element.frame.width, element.frame.height])
            hasher.combine(element.inOverlayWindow)
            hasher.combine(element.scrollable)
            hasher.combine(element.scrollAxis)
        }
        return hasher.finalize()
    }
}

extension StepExecutor {
    /// 探索の始めにモーダルが開いていた回(`modalAtSearchStart`)の節目の木のモーダルの申告を `modal-watch` に残す(閉じた事実の材料)。
    /// 足跡は上限(`StepTraceLimits.maxEntries`)で古いものから捨てるので、毎回の読みでは残さない = 閉じたと読んだ回と救済の直前だけ
    func traceModalWatch(_ at: String, _ snapshot: SnapshotResponse) {
        guard modalAtSearchStart != nil else { return }
        var facts = ["at": at, "dropped": snapshot.modalScope.map { String($0.droppedCount) } ?? "none"]
        if let frames = snapshot.modalScope?.frames, !frames.isEmpty {
            facts["frames"] = frames.map { StepTraceFormat.frame($0) }.joined(separator: ";")
        }
        trace(.modalWatch, facts: facts)
    }

    /// 部分の覆い(大きい押せる要素)が消えたのに合わせて、始めの木に無かった一覧が現れた = 読み込み中・再試行のカードが中身に替わった形。
    /// 暗幕の裏の一覧は始めの木にも在る(「無い」と言えるのは `searchStartTreeHasList` が false のときだけ)
    private func cardBecameList(_ cover: AndroidSearchCover, now: SnapshotResponse) -> Bool {
        guard case .partial = cover, !searchStartTreeHasList else { return false }
        return ScrollStartCover.treeHasList(now)
    }

    /// 探索の始めの覆いの中身に、この読みまで行が連なって入れ替わった分を足したもの。覆いが無かった探索は nil
    private func openCover(at snapshot: SnapshotResponse) -> OpenCoverContent? {
        let start: OpenCoverContent?
        if let content = searchOpenCover { start = content }
        else if let modal = modalAtSearchStart {
            start = OpenCoverContent(names: ScrollSearchVerdict.contentNames(modal.elements)).extended(by: modal.elements)
        } else if case .sheetScrim(_, _, _, _, _, let names)? = androidCoverAtSearchStart { start = OpenCoverContent(names: names) }
        else { start = nil }
        return start?.extended(by: snapshot.elements)
    }

    /// **探索の始めにモーダルが開いていて、自分の送りの後の読みで閉じていたら(`ScrollSearchVerdict.modalGone`)、そこで止めて断る**
    /// (続けると閉じたモーダルの裏だった要素を押して緑になる = CMP のメニューの形: 送りがメニューでなく画面中央を含む背面の一覧へ届き、
    /// 1本目の直後に閉じた。どの容器へ届くかはブリッジが実際の AX の木で決めるので、送る前には言えない)。反例 = シートの中の一覧を送る探索は
    /// 申告が残る(E2EX-CMP: 5本送って `dropped=1` のまま)。木が対象アプリのものでない回は見ない(落ちた・前面を離れた = 呼び手の別の門)。
    /// **送りの帰属は文に書かない**(閉じたのが送りのせいか、自分で閉じたのかを分ける材料が無い)
    func modalClosedBySearchResult(_ snapshot: SnapshotResponse, previous: SnapshotResponse?, step: FlowStep, base: String?, viaXCUITest: Bool, hintJumps: Int,
                                   swipes: Int) -> ScrollSearchResult? {
        if swipes > 0, let cover = androidCoverAtSearchStart,
           base == nil || snapshot.sessionBundleID == nil || snapshot.sessionBundleID == base,
           ScrollSearchVerdict.androidCoverGone(cover, now: snapshot, open: openCover(at: snapshot)), !cardBecameList(cover, now: snapshot) {
            trace(.modalWatch, facts: ["at": "search-read", "androidCover": cover.traceText])
            var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
            result.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — \(cover.describe) was in front when the search"
                + " began, and after \(swipes) scroll(s) it was gone, so the search stopped instead of acting on what is now on the screen"
                + " (the swipe can close it: a touch outside a dialog's content or on a sheet's dimmed background dismisses it)"
                + FailureTextLayout.remedyLine("If the target is behind it, close it first"
                    + (searchStartTreeHasList ? "; if it is inside, \(ScrollFrameRemedy(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up).naming("the scroll area inside it"))" : ""))
            result.modalStopped = true
            return result
        }
        // 申告の無い iOS の木で、始めに控えたシートの暗幕が消えた = 払いがシートを閉じた(CMP のボトムシート。DR-331)。シートの中を払う探索は暗幕が残る。
        // 押せる印の無い暗幕(Flutter のボトムシート)は控えられないので、直前の読みとの差で見る(`SheetScrim.unmarkedScrimClosed`)
        if swipes > 0, !snapshot.elements.isEmpty,
           base == nil || snapshot.sessionBundleID == nil || snapshot.sessionBundleID == base,
           let scrim = scrimAtSearchStart.flatMap({ SheetScrim.persists($0, in: snapshot) ? nil : $0 })
               ?? (isAndroid ? nil : previous.flatMap { SheetScrim.unmarkedScrimClosed(before: $0, after: snapshot) }) {
            trace(.modalWatch, facts: ["at": "search-read", "scrim": StepTraceFormat.frame(scrim.frame), "scrimGone": "true"])
            var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
            result.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — a sheet's dimmed background at"
                + " \(StepTraceFormat.rect(scrim.frame)) was in front during the search, and after \(swipes) scroll(s) it was gone, so the search stopped"
                + " instead of acting on what is now on the screen (a swipe can close the sheet)"
                + FailureTextLayout.remedyLine("If the target is behind the sheet, close it first; if it is inside, \(ScrollFrameRemedy(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up).naming("the scroll area inside it"))")
            result.modalStopped = true
            return result
        }
        let open = openCover(at: snapshot)
        defer { searchOpenCover = open }
        guard swipes > 0, let start = modalAtSearchStart,
              base == nil || snapshot.sessionBundleID == nil || snapshot.sessionBundleID == base,
              ScrollSearchVerdict.modalGone(start: start.scope, startElements: start.elements, now: snapshot,
                                            open: open) else { return nil }
        traceModalWatch("search-read", snapshot)
        let frames = start.scope.frames.map { StepTraceFormat.rect($0) }.joined(separator: ", ")
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        result.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — a modal at \(frames) was open when the search began, and after"
            + " \(swipes) scroll(s) it was no longer reported and the elements behind it were back in the tree, so the search stopped"
            + " instead of acting on what is now on the screen"
            + FailureTextLayout.remedyLine("If the target is behind the modal, close it first; if it is inside, \(ScrollFrameRemedy(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up).naming("the scroll area inside the modal"))")
        result.modalStopped = true
        return result
    }

    /// **探索の始めの木が0要素なのにモーダルの申告だけがあるときは、関所を掛けず読み直す**。閉じる途中のメニュー・遷移の窓の形
    /// (SwiftUI の Menu で項目を選んだ直後の約 1.2 秒。3/3・`select(scroll:)` が 0.17 秒で赤)。0要素は判定の材料が無く、
    /// 申告された容器が無いので関所は常に「外」と断っていた。上限は操作の既定の探し直しと同じ `rereadWhileTreeIsEmpty`(`defaultTimeout`)。
    /// 上限まで空なら関所へ進む(従来の断り。0要素の文は `modalScopeHint`)。**全画面のキーボードが木を隠している間は読み直さない**
    /// (閉じるまで要素は戻らない = `KeyboardWait.fullScreenKeyboardHidingTree`)。申告が無い木・Android は読み直さない(読む理由が無い)
    func rereadWhileModalTreeIsEmpty(_ snapshot: inout SnapshotResponse, phase: inout PhaseAccumulator) async throws {
        guard !isAndroid, snapshot.modalScope != nil, EmptyTreeAbsence.isAwaitingRead(snapshot) else { return }
        var composeSeen = false
        _ = try await rereadWhileTreeIsEmpty(&snapshot, searchSwiped: false, composeSeen: &composeSeen, phase: &phase, resolve: { _ in nil })
    }

    /// 申告の無い iOS の木(XCUITest)のシートの暗幕を控える(DR-331)。申告のある木は `modalAtSearchStart` が同じ役をする。
    /// 探索の最初の読みで呼ぶ(最初の送りは本線の払いとは限らない = 見切れの寄せ・縁の寄せ・ヒント跳躍が先に `swipes` を進める)
    func recordSheetScrimAtSearchStart(_ snapshot: SnapshotResponse) {
        guard !isAndroid, snapshot.modalScope == nil, let scrim = SheetScrim.find(in: snapshot) else { return }
        scrimAtSearchStart = scrim
        trace(.modalWatch, facts: ["at": "search-start", "scrim": StepTraceFormat.frame(scrim.frame)])
    }

    /// 探索の最初の払いの前に、Android の前面の覆い(`ScrollSearchVerdict.androidCoverAtSearchStart`)を控え、始点の幕の名指しを返す
    /// (`ScrollSearchVerdict.scrimStartName`。失敗文の材料)。始点が木の空白で `dismiss` を申告する要素があるときだけ窓の行を引き、
    /// アプリ自身のダイアログの窓が前面ならその要素を控える(`ScrollStartCover.dismissibleBehindVoidStart`。窓の行を引けない構成は控えない)。
    /// どれも立たなければ、始点の外の `dismiss` を申告するシートの暗幕を控える(`AndroidSearchCover.init(sheetScrimIn:)`)。
    /// 枠なしの払いでは始点と控えを `modal-watch`(at=search-start)に残す(控えが立たなかった回の材料)
    func recordAndroidSearchStartCover(path: FTSwipePath?, step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection,
                                       intent: FTSwipeIntent) async -> String? {
        let named = step.scrollFrame != nil || step.scrollFrameRect != nil
        var cover = ScrollSearchVerdict.androidCoverAtSearchStart(isAndroid: isAndroid, path: path, hasScrollFrame: named,
                                                                  in: snapshot, finger: finger, intent: intent)
        if isAndroid, path == nil, !named {
            let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
            if cover == nil, let dismissible = ScrollStartCover.dismissibleBehindVoidStart(in: snapshot, at: start),
               let lines = await ownWindowLinesOffPool(app: lastLaunchedAppBundleID ?? snapshot.sessionBundleID),
               OwnDialogWindows.linesLandedOn(lines, point: start).contains(where: { $0.hasSuffix(OwnDialogWindows.marker) }) {
                cover = AndroidSearchCover(dismissible: dismissible)
            }
            if cover == nil { cover = AndroidSearchCover(sheetScrimIn: snapshot) }
            trace(.modalWatch, facts: ["at": "search-start", "start": "\(StepTraceFormat.number(start.x)),\(StepTraceFormat.number(start.y))",
                                       "androidCover": cover?.traceText ?? "none"])
        }
        androidCoverAtSearchStart = cover
        searchStartTreeHasList = !isAndroid || ScrollStartCover.treeHasList(snapshot)  // 「無い」と言えるのは Android だけ(`treeHasList`)
        return ScrollSearchVerdict.scrimStartName(isAndroid: isAndroid, path: path, hasScrollFrame: named, in: snapshot, finger: finger, intent: intent)
    }

    /// 探索の始めのモーダルの関所。**対象に触れられずモーダルが開いていて、送る先(名指した容器 → 申告された容器)がモーダルの枠の外・申告された容器が無いなら
    /// 払わずに断る**(背面を送るとポップアップの層が閉じ、背面を押す。`searchesOutsideModalScope`)。Android は `modalScope` を申告しない。
    /// 名指していない容器は見ない(枠なしの scrollContainer はキーボード表示中に画面全体を返す)。
    /// 容器は画面で切ってから見る(メニューの一覧の枠が画面の下へはみ出して申告される。`ScrollSearchVerdict.clippedToScreen`)。
    /// 断る前に背面の容器へ本物のタッチが届くかを in-app に聞き、届くと言い切れたら断らない(背面を操作できる畳んだシート。`behindModalProbe`)
    func modalGateRefusal(_ snapshot: SnapshotResponse, step: FlowStep, searchStep: inout FlowStep, vertical: Bool,
                          viaXCUITest: Bool, hintJumps: Int, swipes: Int) async throws -> ScrollSearchResult? {
        guard !isAndroid else { return nil }
        guard let scope = snapshot.modalScope else {
            // 申告の無い木(XCUITest)は、木に居る前面の sheet で同じ断りを出す(`FrontSheetGate`)
            let namedFrame = searchStep.scrollFrame != nil || searchStep.scrollFrameRect != nil
                ? scrollContainer(step: searchStep, in: snapshot, vertical: vertical) : nil
            guard case .refuse(let sheet, let target) = FrontSheetGate.verdict(snapshot, target: LocatorResolver.resolve(step: step, in: snapshot)?.0,
                                                                              namedContainer: namedFrame) else { return nil }
            trace(.modalGate, facts: FrontSheetGate.facts(sheet: sheet, target: target))
            var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
            result.immediateRefusal = FrontSheetGate.refusal(headline: ScrollSearchVerdict.refusalHeadline(for: step), locator: step.locatorSummary, sheet: sheet)
            result.modalStopped = true
            return result
        }
        let named = searchStep.scrollFrame != nil || searchStep.scrollFrameRect != nil
            ? scrollContainer(step: searchStep, in: snapshot, vertical: vertical) : nil
        let container = named.map { ScrollSearchVerdict.clippedToScreen([$0], screen: snapshot.screen).first ?? $0 }
        let scrollables = ScrollSearchVerdict.clippedToScreen(snapshot.elements.filter { $0.scrollable == true }.map(\.frame), screen: snapshot.screen)
        var outside = ScrollSearchVerdict.searchesOutsideModalScope(scope, container: container, scrollables: scrollables, screen: snapshot.screen)
        modalAtSearchStart = scope.droppedCount > 0 ? (scope, snapshot.elements) : nil
        // 断る前に、背面の容器の、モーダルの外の点で本物のタッチの届く先を聞く。背面の容器に届くと言い切れたら外す。
        // 聞くのは主が in-app で主の木で解決した回だけ(XCUITest の木の ref を in-app の答えで引かない。xcuitest モードは答えない)・
        // view を持つ UI フレームワークと分かっている回だけ(自前描画は全要素が同じ view に写り、どの点でも「届く」と答える。不明も聞かない)。
        // キーボード表示中は聞かない(払いの余白をキーボード側で詰め、帯の確かめと割れる)
        var behindFacts: [String: String] = [:]
        if outside, primaryCaptureOmitsSystemUI, !actsOnFallbackTreeThisStep, uiFramework.map({ !$0.isSelfRendered }) == true,
           !KeyboardWait.isShown(snapshot),
           let probe = ScrollSearchVerdict.behindModalProbe(scope, named: container, elements: snapshot.elements, screen: snapshot.screen,
                                                            vertical: vertical,
                                                            margin: ScrollSearchVerdict.behindModalSwipeMargin(searchStep, vertical: vertical)) {
            let lands = await driver.touchLands(x: probe.x, y: probe.y, refs: [probe.container.ref] + probe.modalRefs)
            let reaches = ScrollSearchVerdict.touchReachesBehindModal(lands, container: probe.container.ref, modalRefs: probe.modalRefs)
            behindFacts = ["behindProbe": "\(StepTraceFormat.number(probe.x)),\(StepTraceFormat.number(probe.y))",
                           "behindLands": lands.map { $0.unresolved.isEmpty ? "[\($0.lands.map(String.init).joined(separator: ","))]" : "unresolved" } ?? "none",
                           "behindReached": StepTraceFormat.bool(reaches)]
            // 外したら探索を聞いた容器へ固定する(枠なしの in-app の払いは窓の中央の UIScrollView を選び、聞いていない容器を送りうる)
            if reaches {
                outside = false
                liftedModalFramesThisStep = scope.frames; liftedContainerFrameThisStep = probe.container.frame
                if searchStep.scrollFrame == nil, searchStep.scrollFrameRect == nil { searchStep.scrollFrameRect = probe.container.frame }
            }
        }
        trace(.modalGate, facts: ScrollSearchVerdict.modalGateFacts(scope, container: container, scrollables: scrollables, refused: outside)
            .merging(behindFacts) { a, _ in a })
        guard outside else { return nil }
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        result.immediateRefusal = ScrollSearchVerdict.modalStartRefusal(
            headline: ScrollSearchVerdict.refusalHeadline(for: step), locator: step.locatorSummary, container: container,
            scrollables: scrollables, modalHint: Self.modalScopeHint(snapshot) ?? "",
            remedy: ScrollFrameRemedy(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up))
        result.modalStopped = true
        return result
    }

    /// 関所を最初の読みで1回だけ評価する。呼ぶのは見切れの寄せ・進む先の縁の寄せの前と、触れられない対象の始点のうち最初に来た所
    /// (木に居て見切れた対象は触れられない側に来る前に寄せのドラッグを撃つ = E2EY-iOS のはみ出すシートでシートの上を2本撃ち、
    /// 最後は in-app がシートの裏の行を直接押して誤った緑)。外した(背面に届く)ときは寄せの側が `liftedModalFramesThisStep` を見て
    /// 聞いた容器の中の払いへ替える
    /// `searchSwipe` = この後に撃つのが探索の既定の払い(見つからない経路)か。Android の関所(`ownDialogSearchGate`)はその払いの始点を
    /// 見るので、容器の中で撃つ見切れ・縁の寄せの経路では評価しない(印も立てない = 後の見つからない経路で評価する)
    func modalGateOnce(_ state: inout ModalGateState, firstRead: Bool, _ snapshot: SnapshotResponse, step: FlowStep, searchStep: inout FlowStep,
                       vertical: Bool, viaXCUITest: Bool, hintJumps: Int, swipes: Int, searchSwipe: Bool = false) async throws -> ScrollSearchResult? {
        // Android は最初の読みに限らない(見切れ・縁の寄せの経路を先に通った探索も、後の払いの前に見る)
        if isAndroid {
            guard searchSwipe, !state.checked else { return nil }
            if let cleared = state.dialogClearedTree, cleared == ModalGateState.treeSignature(snapshot) { return nil }
            var queried = false
            let before = searchStep.scrollFrameRect
            let refusal = await ownDialogSearchGate(snapshot, step: step, searchStep: &searchStep, vertical: vertical, viaXCUITest: viaXCUITest,
                                                    hintJumps: hintJumps, swipes: swipes, queried: &queried)
            if refusal != nil || searchStep.scrollFrameRect != before { state.checked = true }
            else if queried { state.dialogClearedTree = ModalGateState.treeSignature(snapshot) }
            return refusal
        }
        guard firstRead, !state.checked else { return nil }
        state.checked = true
        return try await modalGateRefusal(snapshot, step: step, searchStep: &searchStep, vertical: vertical,
                                          viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
    }

    /// Android の探索の入口の関所: 枠なしの払いの始点が前面のアプリ自身のダイアログの送れる一覧の外(窓の外・窓の中の部品の上)なら、払わない
    /// (窓の外の払いは窓を閉じて裏の要素を押す・窓の中の部品の上の払いは部品の値を変える)。
    /// 判定は `ScrollStartCover.ownDialogSearchGate`(`scroll:` 無しの断り `ownDialogHint` と同じ窓の行)。名指しの容器(利用者の `scrollFrame:`)
    /// がある探索・窓の行を引けない構成(`foregroundWindowLines` が無い)は何もしない。adb を払うのは木の幾何で一覧の外と言えた回だけ
    /// `queried` = 窓の行を引いた(adb を払った)か
    func ownDialogSearchGate(_ snapshot: SnapshotResponse, step: FlowStep, searchStep: inout FlowStep, vertical: Bool,
                             viaXCUITest: Bool, hintJumps: Int, swipes: Int, queried: inout Bool) async -> ScrollSearchResult? {
        // 向きの無い探索も既定の上向きで払う(StepExecutor+ScrollSearch の `?? .up`)= 同じ払いを見る
        guard searchStep.scrollFrame == nil, searchStep.scrollFrameRect == nil,
              dialogSearchGateWindowLines != nil || foregroundWindowLines != nil else { return nil }
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .search, screen: snapshot.screen)
        guard ScrollStartCover.searchStartLeavesFloatingWindowLists(in: snapshot, at: start, vertical: vertical),
              let lines = await ownWindowLinesOffPool(app: lastLaunchedAppBundleID ?? snapshot.sessionBundleID) else { return nil }
        queried = true
        // 枠の外の触れも受けるアプリ自身のダイアログの行だけ(`scroll:` 無しの断り `ownDialogHint` が名指す窓)
        let own = OwnDialogWindows.namedWithoutPoint(lines)
        let gate = ScrollStartCover.ownDialogSearchGate(in: snapshot, ownWindows: own, at: start, vertical: vertical)
        let window = StepTraceFormat.frame(snapshot.activeWindowFrame)
        let startText = "\(StepTraceFormat.number(start.x)),\(StepTraceFormat.number(start.y))"
        switch gate {
        case .clear:
            return nil
        case .confineTo(let list):
            trace(.floatingWindowStart, facts: ["gate": "confined", "window": window, "start": startText, "list": StepTraceFormat.frame(list)])
            searchStep.scrollFrameRect = list
            return nil
        case .refuse(let windows):
            trace(.floatingWindowStart, facts: ["gate": "refused", "window": window, "start": startText])
            var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
            result.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary)"
                + (OwnDialogWindows.hint(windows: windows) ?? "")
                + (ScrollStartCover.startsOutsideFloatingWindow(in: snapshot, at: start, ignoringKeyboard: true)
                    ? " (no scroll was sent: a swipe starting outside the dialog window can close it and touch what is behind it)"
                    : " (no scroll was sent: the swipe would start inside the dialog window but not on a list in it, so it would move the dialog's"
                        + " own controls, such as a clock face or a picker, instead of scrolling)")
                // 窓に送れる一覧が無い断り(0個)で scrollFrame: を勧めると、名指す相手の無い手を配る(r2 探索で観測)。1つ以上あるときだけ勧める(重複・入れ子を除いて1つなら関所は絞って通す = ここに来るのは2つ以上)
                + (snapshot.activeWindowFrame.map { !ScrollStartCover.listsInWindow($0, in: snapshot, vertical: vertical).isEmpty } == true
                    ? FailureTextLayout.remedyLine("To scroll one of the lists inside the dialog, \(ScrollFrameRemedy(action: step.action, finger: finger).naming("it"))") : "")
            result.modalStopped = true
            return result
        }
    }

    /// 窓の行を引く注入(adb を払う同期の呼び出し)を協調スレッドプールの外で呼ぶ(MN-27)。関所専用の口を先に見る(MCP はこちらだけを
    /// 注入する = `foregroundWindowLines` を注入すると、それを協調プールの上で同期に呼ぶ既存の注記・失敗文まで adb を払い始める)。引けない構成は nil
    func ownWindowLinesOffPool(app: String?) async -> [String]? {
        guard let lines = dialogSearchGateWindowLines ?? foregroundWindowLines else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: lines(app)) }
        }
    }

    /// 関所を外したステップで、聞いた容器の中の払いの軌跡を作れなかったときの断り(枠なしの払いはブリッジ既定の点 = シートの上を撃ちうる。
    /// 見切れ・縁の薄い片の寄せもドラッグでなくこの払いで撃つ)。外していなければ nil
    func liftedNoPathRefusal(step: FlowStep, viaXCUITest: Bool, hintJumps: Int, swipes: Int) -> ScrollSearchResult? {
        guard liftedModalFramesThisStep != nil else { return nil }
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — no swipe could be made inside the list"
            + " behind the open sheet, and a search behind a sheet swipes only inside that list, so it stopped after \(swipes) scroll(s)"
        stopped.stoppedBehindSheet = true
        return stopped
    }

    /// 関所を外したステップで、対象に指を置く操作(掴むだけの select・待つだけの waitForSettle 以外 = type・clearInput も焦点のタップを撃つ)の対象が
    /// 容器の外の残り(ghost)・容器の縁にまたがる・中心がシートの枠の中なら押さない文(救済・寄せはドラッグか聞いていない払いを撃つ。押すとシートか隣の行に当たる)。
    /// 外していない・どれでもないなら nil
    /// 容器の外の残り・縁のまたぎは聞いた容器の子孫だけで見る(子孫か分からなければ見る側)。中心がシートの下は、子孫でなく枠が丸ごとシートの枠の中に
    /// ある要素(シート自身の部品とみなす = 塗り順の材料は無い)だけ除き、背面の他の部品(縁が出たバー等)は押さない
    func liftedEdgeRefusal(_ element: ElementInfo?, ghost: Bool, action: String, step: FlowStep, in snapshot: SnapshotResponse) -> String? {
        guard liftedModalFramesThisStep != nil, action != "select", action != "waitForSettle", let element else { return nil }
        let inList = liftedContainerFrameThisStep.flatMap { ScrollSearchVerdict.isDescendant(element, ofContainerFramed: $0, in: snapshot.elements) } != false
        guard liftedUnderSheet(element, inList: inList)
                || (inList && (ghost || TapTargetGeometry.straddlingContainerEdge(element, in: snapshot.elements, inferring: step.containerInference ?? true) != nil))
        else { return nil }
        return "did not touch \(step.locatorSummary): it was found behind the open sheet outside or across the edge of its list, or under the sheet,"
            + " and a step that searched behind a sheet does not drag it into view"
    }

    /// 持ち越した関所の外し(同じステップの前の探索)を探索の最初の読みで突き合わせる: モーダルの申告が消えたら捨てる(関所が決め直す)。
    /// 枠が変わった(段の変わったシート・数 pt のずれ)なら撃たない側(ドラッグを撃たない・押さない)は新旧の枠の和で残し、容器へは固定し直さない
    /// (帯を確かめていない = 枠なしの払いは `liftedNoPathRefusal` で止まり、触れない対象は関所が聞き直す)。同じなら探索を聞いた容器へ固定し直す
    func reconcileLiftedModal(_ snapshot: SnapshotResponse, searchStep: inout FlowStep) {
        guard let frames = liftedModalFramesThisStep else { return }
        guard let now = snapshot.modalScope?.frames else { liftedModalFramesThisStep = nil; liftedContainerFrameThisStep = nil; return }
        guard now == frames else { liftedModalFramesThisStep = frames + now.filter { !frames.contains($0) }; return }
        if searchStep.scrollFrame == nil, searchStep.scrollFrameRect == nil { searchStep.scrollFrameRect = liftedContainerFrameThisStep }
    }

    /// 中心がシートの枠の中にあり、シート自身の部品(聞いた容器の子孫でなく、枠が丸ごとシートの枠の中)ではないか。関所を外していなければ false
    func liftedUnderSheet(_ element: ElementInfo, inList: Bool) -> Bool {
        guard let holes = liftedModalFramesThisStep,
              holes.contains(where: { $0.containsClosed(x: element.frame.centerX, y: element.frame.centerY) }) else { return false }
        return inList || !holes.contains { TapTargetGeometry.contains($0, element.frame) }
    }

    /// 関所を外した探索の後の `exist` で、見つけた対象の中心がシートの枠の下なら緑にしない文(人には見えていない。`tap` 等は `liftedEdgeRefusal`)。それ以外は nil
    func liftedUnderSheetRefusal(_ element: ElementInfo, step: FlowStep, in snapshot: SnapshotResponse) -> String? {
        let inList = liftedContainerFrameThisStep.flatMap { ScrollSearchVerdict.isDescendant(element, ofContainerFramed: $0, in: snapshot.elements) } != false
        guard liftedUnderSheet(element, inList: inList) else { return nil }
        return "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — it was found under the open sheet (its centre is inside the sheet's frame),"
            + " so it is not visible; the search behind the sheet could not swipe it out"
    }

    /// 払いの後の読みで見つけた対象が、手前の物(ダイアログ等)が閉じて現れただけなら、押さずに止める結果(`ScrollSearchVerdict.coverClosedBySwipe`)。
    /// 申告の無いモーダル(RN の Dialog)は `modalClosedBySearchResult` に掛からない
    /// 触らない検証(exist・select の scroll:)にも掛ける = `modalClosedBySearchResult` と同じ(探索が画面を変えた後の読みで緑にしない)
    func swipeClosedCoverResult(step: FlowStep, element: ElementInfo, before: SnapshotResponse, after: SnapshotResponse,
                                viaXCUITest: Bool, hintJumps: Int, swipes: Int) -> ScrollSearchResult? {
        guard let gone = ScrollSearchVerdict.coverClosedBySwipe(previous: before.elements, now: after.elements, target: element) else { return nil }
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — after scroll \(swipes) nothing on the screen had moved,"
            + " but \(gone.count) element(s) that covered the target (\(gone.prefix(3).map { "#\($0)" }.joined(separator: ", "))) were gone —"
            + " the swipe most likely closed a dialog or sheet instead of scrolling (or it went away on its own), so the target was not touched"
            + FailureTextLayout.remedyLine("Close it from the app first, or wait for it to go away"
                + (!isAndroid || ScrollStartCover.treeHasList(before) ? "; if the target is inside it, \(ScrollFrameRemedy(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up).naming("the scroll area inside it"))" : ""))
        stopped.swipeClosedCover = true
        return stopped
    }
}

