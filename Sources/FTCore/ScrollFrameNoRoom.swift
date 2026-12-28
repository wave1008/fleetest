// 書き手が名指した scrollFrame に、払いを置ける幅が残っていない(DR-386)。画面全体を払うとシートが閉じる・別の一覧が動くので、
// 払わずに失敗で止める。ツールが内部で借りた枠・スコープから推定した枠は対象外(従来どおりブリッジ既定の払い)。

import Foundation

/// 書き手が名指した scrollFrame の、失敗文に出す名前(`#id` 等)。矩形(MCP の ref)なら nil
struct NamedScrollFrame: Equatable {
    let name: String?

    /// 枠を書いていないステップは nil
    init?(_ step: FlowStep) {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil else { return nil }
        name = step.scrollFrame.map { FTSelector.serialize(primary: $0, fallbacks: []) }
    }

    /// 矩形で持つ枠(MCP の ref・行を囲む容器・XCUITest の木で解いた枠)を、キーボードを閉じて組み直された木の同じ要素の枠へ替える。
    /// 同じ要素を1つに決められなければそのまま(セレクタの枠は毎回解き直すので触らない)
    static func reframed(_ step: FlowStep, before: SnapshotResponse, after: SnapshotResponse) -> FlowStep {
        guard let rect = step.scrollFrameRect else { return step }
        guard let old = framed(rect, in: before) else { return step }
        // 閉じる前にも1つだけだったこと(2つあったうちの片方が消えた木で、残った別の一覧へ替えない)。
        // 広がって全行が収まった一覧は scrollable の申告を失うので、申告まで同じ一致が無い回は型と id だけで見る
        var matches = alike(old, in: after, sameScrollable: true), was = alike(old, in: before, sameScrollable: true)
        if matches.isEmpty { (matches, was) = (alike(old, in: after, sameScrollable: false), alike(old, in: before, sameScrollable: false)) }
        guard matches.count == 1, was.count == 1 else { return step }
        var reframed = step
        reframed.scrollFrameRect = matches[0].frame
        return reframed
    }

    /// 名指しの枠の要素が、閉じた後の木から消えたか(消えた枠の座標を払うと裏の別の画面が動く)。閉じる前の木で要素を特定できない矩形は false
    static func vanished(_ step: FlowStep, before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        if let rect = step.scrollFrameRect {
            return framed(rect, in: before).map { alike($0, in: after, sameScrollable: false).isEmpty } ?? false
        }
        return step.scrollFrame.map { ScrollFrameResolution.resolve($0, in: after) == nil } ?? false
    }

    private static func framed(_ rect: FTRect, in tree: SnapshotResponse) -> ElementInfo? {
        let same = tree.elements.filter { ContainerGeometry.sameFrame($0.frame, rect) }
        return same.first { $0.scrollable == true } ?? same.first
    }

    private static func alike(_ old: ElementInfo, in tree: SnapshotResponse, sameScrollable: Bool) -> [ElementInfo] {
        tree.elements.filter {
            $0.type == old.type && $0.identifier == old.identifier
                && (!sameScrollable || ($0.scrollable == true) == (old.scrollable == true))
        }
    }
}

/// 失敗の素性(`StepFailureKindProviding`)は名乗らない —— 合う種類が無い(引数の検査でもブリッジの断りでもない)ので欄ごと省く
struct ScrollFrameNoRoom: Error, LocalizedError, Equatable {
    let name: String?
    let frame: FTRect
    /// 枠のうち指を置ける部分(画面・キーボード・手前の層で切った後)。残っていなければ nil
    let reachable: FTRect?
    /// 書き手が余白の比を指定したか(対処に余白を挙げるのはこのときだけ)
    let marginsGiven: Bool
    /// キーボードを閉じようとした結果の事実(閉じなかった・閉じても余地が無い・閉じたら画面が変わった)
    var keyboardFact: String?

    static func reachable(_ frame: FTRect, in viewport: FTRect) -> FTRect? {
        ScrollGeometry.intersection(frame, viewport).flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
    }

    /// 失敗の本文(`what` = 送らなかった操作の名前)
    func message(what: String) -> String {
        let named = name.map { "scrollFrame \"\($0)\"" } ?? "the scrollFrame"
        let room = reachable.map { "only \(Int(saturating: $0.width))x\(Int(saturating: $0.height)) of it can be touched" }
            ?? "none of it can be touched"
        return "\(named) \(StepTraceFormat.rect(frame)) has no room to swipe in: \(room)"
            + (keyboardFact.map { ", and \($0)" } ?? "")
            + ". This \(what) was not sent — over the whole screen it could close a sheet or move another list."
            + FailureTextLayout.remedyLine("Bring more of the scrollFrame into view first (expand the sheet it sits in, or scroll the area around it)"
                + (marginsGiven ? ", or lower startMarginRatio / endMarginRatio" : "")
                + ". Leave scrollFrame out only if a swipe over the whole screen is what you want.")
    }

    var errorDescription: String? { message(what: "swipe") }
}

extension StepExecutor {
    /// 名指しの枠で軌跡を作れなかった払いの出口。キーボードが枠を隠しているなら(人と同じく)閉じて静止した木で作り直し、
    /// それでも作れなければ投げて止める(1本も送っていない)。返す木は閉じた後のもの = 以後のキーボードの判定はこれで行う
    func framedPathOrStop(_ noRoom: ScrollFrameNoRoom, direction: FTSwipeDirection, intent: FTSwipeIntent,
                          in snapshot: SnapshotResponse?, step: FlowStep?,
                          phase: inout PhaseAccumulator) async throws -> (path: FTSwipePath, snapshot: SnapshotResponse) {
        guard let snapshot, let step else { throw noRoom }
        let after = try await closeKeyboardHidingNamedFrame(noRoom, in: snapshot, step: step, phase: &phase)
        keyboardClosedBeforeSwipe = after
        var framed = NamedScrollFrame.reframed(step, before: snapshot, after: after)
        framed.direction = direction.rawValue
        let path = scrollPath(step: framed, intent: intent, in: after)
        var still = scrollFrameNoRoomThisStep ?? noRoom
        scrollFrameNoRoomThisStep = nil
        guard let path else {
            still.keyboardFact = "closing the soft keyboard did not make room"
            throw still
        }
        return (path, after)
    }

    /// 行が逆順の容器の端送り(Android)の軌跡。名指しの枠に余地が無い回を、容器の生の枠のフリックで埋めない(キーボード・手前の層の上を払う)
    func reversedListStroke(_ path: FTSwipePath?, element: ElementInfo, direction: FTSwipeDirection, in snapshot: SnapshotResponse,
                            step: FlowStep, phase: inout PhaseAccumulator) async throws -> FTSwipePath? {
        if let path { return path }
        if let noRoom = scrollFrameNoRoomThisStep {
            scrollFrameNoRoomThisStep = nil
            return try await framedPathOrStop(noRoom, direction: direction, intent: .edge, in: snapshot, step: step, phase: &phase).path
        }
        return ScrollGeometry.flickPath(
            container: element.frame, viewport: snapshot.screen, kind: FlickKind.edge(for: direction),
            startMarginRatio: FTScrollDefaults.startMarginRatio(intent: .gesture, vertical: direction == .up || direction == .down))
    }

    /// フリックの軌跡。枠を書かないフリック(画面基準の Shirates の式)は変えない。名指しの枠では nil = 払わない:
    /// - 始点がキーボードの面に乗る回だけ、キーボードの外に出ている部分で作り直す(面から始めると何も動かないまま ✅ になる)。
    ///   始点が外にあれば終点は切らない(指は下ろした面のもの。切ると中心がキーボードのすぐ上にある枠で数 px のドラッグ = 行のタップになる)
    /// - Android のタッチの遊びを越えない軌跡は動かない。作り直しは越えた後に動く距離(`keyboardBandMinSlops`)も要る(足りなければ閉じる側へ)
    func namedOrFullFlickPath(_ kind: FlickKind, container: FTRect, step: FlowStep, in snapshot: SnapshotResponse) -> FTSwipePath? {
        func make(_ viewport: FTRect) -> FTSwipePath? {
            ScrollGeometry.flickPath(
                container: container, viewport: viewport, kind: kind,
                startMarginRatio: step.startMarginRatio ?? FTScrollDefaults.startMarginRatio(intent: .gesture, vertical: kind.isVertical))
        }
        let path = make(snapshot.screen)
        guard namedScrollFrameThisStep != nil, let path else { return path }
        let slop = isAndroid ? ScrollGeometry.androidTouchSlopDp * driver.pointScale : 0
        guard let keyboard = KeyboardOcclusion.swipeBlockedFrame(in: snapshot),
              keyboard.containsClosed(x: path.fromX, y: path.fromY) else { return path.distance > slop ? path : nil }
        guard let made = namedFrameViewport(in: snapshot).flatMap(make), !keyboard.containsClosed(x: made.fromX, y: made.fromY),
              made.distance >= Self.keyboardBandMinSlops * slop else { return nil }
        return made
    }

    /// 名指しの枠に指を置ける範囲(画面からキーボードを除いた帯)。キーボードがあって帯が残らなければ nil
    func namedFrameViewport(in snapshot: SnapshotResponse) -> FTRect? {
        guard let keyboard = KeyboardOcclusion.swipeBlockedFrame(in: snapshot)
        else { return snapshot.screen }
        return keyboardFreeSwipeBand(keyboard, in: snapshot)
    }

    /// 名指しの枠が丸ごとキーボードの裏にある回(1 = 枠の端数の丸めの許し)。寄せのドラッグを送らず(キーボードの面をなぞる)、閉じる側の払いへ回す
    func namedFrameIsBehindKeyboard(_ area: FTRect, keyboard: FTRect?, in snapshot: SnapshotResponse) -> Bool {
        guard namedScrollFrameThisStep != nil, let keyboard, KeyboardWait.isShown(snapshot),
              let hidden = ScrollGeometry.intersection(area, keyboard) else { return false }
        return hidden.height >= area.height - 1 && hidden.width >= area.width - 1
    }

    /// 名指しの枠で軌跡を作れなかったフリック: キーボードを閉じて枠を引き直し、それでも作れなければ投げる(`framedPathOrStop` のフリック版)
    func flickPathAfterClosingKeyboard(_ kind: FlickKind, named: NamedScrollFrame, container: FTRect, step: FlowStep, in snapshot: SnapshotResponse,
                                       phase: inout PhaseAccumulator) async throws -> (FTSwipePath, FTRect, SnapshotResponse) {
        func noRoom(_ frame: FTRect, in tree: SnapshotResponse) -> ScrollFrameNoRoom {
            ScrollFrameNoRoom(name: named.name, frame: frame, reachable: namedFrameViewport(in: tree).flatMap { ScrollFrameNoRoom.reachable(frame, in: $0) },
                              marginsGiven: step.startMarginRatio != nil)
        }
        let after = try await closeKeyboardHidingNamedFrame(noRoom(container, in: snapshot), in: snapshot, step: step, phase: &phase)
        let frame = NamedScrollFrame.reframed(step, before: snapshot, after: after).scrollFrameRect
            ?? step.scrollFrame.flatMap { ScrollFrameResolution.resolve($0, in: after, vertical: kind.isVertical)?.frame } ?? container
        guard let path = namedOrFullFlickPath(kind, container: frame, step: step, in: after) else {
            var still = noRoom(frame, in: after)
            still.keyboardFact = "closing the soft keyboard did not make room"
            throw still
        }
        return (path, frame, after)
    }

    /// 名指しの枠(セレクタ)がキーボードの出ている木に無い回は、閉じて静止した木を返す(隠れた一覧はツリーから落ちる = セレクタは正しい)。
    /// nil = 当てはまらない・閉じられない・閉じたら画面が変わった(呼び手は従来どおり断る)。返す木で解けないこともある
    func snapshotRevealingNamedFrame(step: FlowStep, in snapshot: SnapshotResponse,
                                     phase: inout PhaseAccumulator) async throws -> SnapshotResponse? {
        guard step.scrollFrame != nil, KeyboardWait.isShown(snapshot),
              ScrollFrameResolution.scrollFrameUnresolved(step, in: snapshot) else { return nil }
        guard case .closed(let closedNote, _, _) = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) else { return nil }
        let after = try await settledSignature(phase: &phase).snapshot
        if !isAndroid, let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen).frame,
           !Self.allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: snapshot, after: after).isEmpty { return nil }
        if pendingScrollFrameNote == nil {
            pendingScrollFrameNote = "the scrollFrame was not in the tree while the soft keyboard was up, so the step \(closedNote) and looked for it again"
        }
        return after
    }

    /// 枠を隠しているキーボードを副作用の無い手段で閉じ、静止した木を返す。閉じる物が無い・閉じない・閉じたら画面が変わった回は投げる。
    /// 探索は閉じた後の木で対象を探し直してから払う(閉じて見えた対象を、確かめずに払って通り過ぎない)
    func closeKeyboardHidingNamedFrame(_ noRoom: ScrollFrameNoRoom, in snapshot: SnapshotResponse, step: FlowStep,
                                       phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        // 画面の外の枠はキーボードを閉じても見えない = 触らない
        guard KeyboardWait.isShown(snapshot), ScrollFrameNoRoom.reachable(noRoom.frame, in: snapshot.screen) != nil else { throw noRoom }
        var stopped = noRoom
        let closing = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
        if case .notClosed(let tried) = closing {
            stopped.keyboardFact = "the soft keyboard on screen could not be closed (\(tried))"
            throw stopped
        }
        let after = try await settledSignature(phase: &phase).snapshot
        guard case .closed(let closedNote, _, _) = closing else { return after }
        // iOS の閉じるタップがダイアログの幕等を叩いて画面を変えた回は払わない(`keyboardCloseStoppedSearch` と同じ判定。Android は窓の縮みで見ない)
        if !isAndroid, let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen).frame {
            let gone = Self.allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: snapshot, after: after)
            if !gone.isEmpty {
                stopped.keyboardFact = "after the step \(closedNote), \(gone.count) element(s) that were above the keyboard"
                    + " (\(gone.prefix(3).joined(separator: ", "))) are gone, so the screen may have changed"
                throw stopped
            }
        }
        if NamedScrollFrame.vanished(step, before: snapshot, after: after) {
            stopped.keyboardFact = "after the step \(closedNote), the scrollFrame is no longer on the screen"
            throw stopped
        }
        if pendingScrollFrameNote == nil {
            pendingScrollFrameNote = "the soft keyboard left no room to swipe inside the scrollFrame, so the step \(closedNote) before swiping"
        }
        return after
    }
}
