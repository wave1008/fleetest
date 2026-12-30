// スクロール探索の座標ドラッグ(ヒント跳躍の `hintDrag`・慣性を出さない `slowDrag`)と、その始点・終点の幾何(`dragGesture`)。
// **座標ドラッグは `dragWithFallback` だけから撃つ**(in-app の drag は自前描画だけ受け、UIKit/SwiftUI は 501)

import Foundation

extension StepExecutor {
    /// 見切れの寄せのドラッグを当てる領域。対象を覆う前面の要素(塗り順の本物の木で手前と分かるものだけ)が属する面(シート。
    /// `TapTargetGeometry.coverFootprint`)の枠は外す: 枠の中から撃つとシートを伸ばす。外すと撃てる帯が無いときは nil =
    /// 撃たない(探索は見つかったのまま、撃つ前の段が覆いを名指して断る)
    func nudgeDragArea(for element: ElementInfo, in snapshot: SnapshotResponse, viewport: FTRect) async -> FTRect? {
        // 塗り順の無い Android の木(Flutter・Compose)は、アプリの塗り順の答えで手前と言えた覆いだけ(`semanticsConfirmedCover` = DR-262)
        let paintKnown = paintOrderIsReal(snapshot.elements)
        let over: ElementInfo?
        if paintKnown {
            over = TapTargetGeometry.overlayCoveringForUncover(element, in: snapshot.elements, screen: snapshot.screen, paintOrderIsReal: true)
        } else {
            over = await semanticsConfirmedCover(element, in: snapshot)
        }
        guard let over else { return viewport }
        let footprint = TapTargetGeometry.coverFootprint(of: over, in: snapshot.elements, excluding: viewport,
                                                         screen: snapshot.screen, paintOrderIsReal: paintKnown)
        let area = TapTargetGeometry.uncoverDragArea(container: viewport, cover: footprint)
        if area == nil { noteSearchTrace(" leading-edge nudge not sent (the drag would start inside \(TapTargetGeometry.describe(over))'s sheet or panel)") }
        return area
    }

    /// 見切れの寄せを当てる領域。寄せが何も動かさなかった次の1本(中ほどから動いた探索では以後の全部)は、始点を `area` の中ほどへ移す(始点の下に
    /// 払いを受けない面があると同じ始点では動かない。木に面が無いことがある)。半分がドラッグを撃てない小ささなら `area` のまま
    func clipRecoveryDragArea(_ whole: FTRect, in snapshot: SnapshotResponse, jump: Double, vertical: Bool, unmovedRounds: Int) -> FTRect {
        let area = (vertical ? WebPageLane.margin(of: whole, in: snapshot, pointScale: driver.pointScale, right: unmovedRounds > 0) : nil) ?? whole
        guard unmovedRounds > 0,
              let middle = ScrollRecoveryGeometry.middleStartArea(area, jump: jump, vertical: vertical) else { return area }
        noteSearchTrace(" a clip recovery from the edge moved nothing, so this drag starts near the middle (inside \(StepTraceFormat.rect(middle)))")
        return middle
    }

    /// ヒント跳躍で掴む領域: WebView 全体。名指しの枠があれば枠の中だけ(枠の外の始点はページの再読み込みになる)。解決できなければ nil = 跳ばない
    /// `inner` = 枠なしの探索で、対象を運ぶと分かったページの中の一覧(一覧の外から掴むと一覧は動かず、在る行が「端に着いた」になる)
    func hintDragArea(step: FlowStep, in snapshot: SnapshotResponse, inner: FTRect? = nil) -> FTRect? {
        guard let page = ScrollHintJump.webViewContainer(in: snapshot) else { return nil }
        if let inner { return ScrollGeometry.intersection(page, inner) }
        guard step.scrollFrame != nil || step.scrollFrameRect != nil else { return page }
        return scrollContainer(step: step, in: snapshot, vertical: true).flatMap { ScrollGeometry.intersection(page, $0) }
    }

    /// 送れたヒント跳躍。`coasts` = 慣性を残した / `drags` = 撃った本数
    struct HintDragSent: Equatable { var coasts: Bool, drags: Int }

    /// ヒント跳躍のドラッグ実行。ゆっくり終える(pressSeconds でフリングを抑えつつ、
    /// 距離に応じた duration)。1本も送れなければ nil(呼び手は通常のスワイプへ落ちる)
    /// `stopsAtTarget` = 対象の手前で止めたい跳躍(探索)。通り過ぎうる距離(`ScrollHintJump.mayOvershoot`)なら止めて離す形で撃つ。
    /// 端への跳躍は false(行き過ぎても端で止まる)。**止める形は着地目標まで続けて撃つ**: 1本ごとに読むと、対象が画面の下端に
    /// 掛かった所で「見つかった」になり、ネイティブのタブバーの下に隠れたまま終わる(E2E-CMP の WebView・xcuitest)
    /// `screen` = 木の画面の枠(Android の下端のジェスチャ帯の基準。`clearingBottomGestureBand`)
    func hintDrag(jump: Double, container rawContainer: FTRect, viewport rawViewport: FTRect, screen: FTRect,
                  stopsAtTarget: Bool, phase: inout PhaseAccumulator) async -> HintDragSent? {
        guard let raw = ScrollGeometry.dragGesture(jump: jump, container: rawContainer, viewport: rawViewport),
              let clipped = await areasAboveBottomGestureBand([rawContainer, rawViewport], startY: raw.fromY, screen: screen),
              var g = ScrollGeometry.dragGesture(jump: jump, container: clipped[0], viewport: clipped[1]) else { return nil }
        // 掴む枠が画面の下のほうにあると、画面の 40% は枠の上に出る = 着地目標を枠の中へ下げる(指を上へ動かす側だけ)
        let area = ScrollGeometry.intersection(clipped[0], clipped[1]) ?? clipped[0]
        var remaining = jump > 0 ? jump - ScrollHintJump.landingShift(area: area, screen: screen) : jump
        let rests = stopsAtTarget && ScrollHintJump.mayOvershoot(jump: remaining, dragDistance: abs(g.toY - g.fromY), isAndroid: isAndroid)
        if rests { g = ScrollGeometry.dragGesture(jump: remaining, container: clipped[0], viewport: clipped[1]) ?? g }
        var sent = HintDragSent(coasts: !rests, drags: 0)
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.actionMs += DurationConversion.milliseconds(clock.now - start) }
        repeat {
            do {
                let p = try await clearingBottomGestureBand(FTSwipePath(fromX: g.fromX, fromY: g.fromY, toX: g.toX, toY: g.toY),
                                                            frame: clipped[0], screen: screen)
                let distance = abs(p.toY - p.fromY)
                // 止める形に短くできない短いドラッグは、この所要の一定の遅さで動く(`slowDrag` と同じ)
                let duration = rests ? min(max(distance / Self.reverseSweepDragSpeed, 0.6), 3.0) : min(max(distance / 2500, 0.3), 0.7)
                // **driver.drag を直に呼ばない**(in-app は 501。StepExecutor+Settle の dragWithFallback)
                try await RestingDrag.$requested.withValue(rests) {
                    try await dragWithFallback(fromX: p.fromX, fromY: p.fromY, toX: p.toX, toY: p.toY,
                                               pressSeconds: rests ? 0.15 : 0.08, durationSeconds: duration)
                }
                sent.drags += 1
                tagLastSearchGesture("hint-drag")   // 続けて撃つ分も1本ずつ種類を付ける(呼び手が付けるのは最後の1本だけ)
                remaining += p.toY - p.fromY   // 指を上へ(負)動かした分だけ、正の残りが減る
            } catch {
                break   // drag 未対応ドライバ等。1本も送れていなければ通常スワイプ、2本目以降なら送れた分で読み直す
            }
            // 指を下へ動かす跳躍(jump < 0)は続けない: 読まずに撃つ2本目は、先頭に着いたページを引っ張って再読み込みさせうる
            guard rests, jump > 0, sent.drags < ScrollHintJump.maxRestingDrags, remaining > area.height * ScrollHintJump.landingTolerance,
                  let next = ScrollGeometry.dragGesture(jump: remaining, container: clipped[0], viewport: clipped[1]) else { break }
            g = next
        } while true
        return sent.drags > 0 ? sent : nil
    }

    /// **フリングを出さないドラッグ**。逆走査専用。hintDrag(0.3〜0.7s)は Android では
    /// まだ速く、189px のドラッグが慣性で 700px 走って**逆向きの飛び越し**になった
    /// (Emulator で観測)。指を離す直前の速度が閾値を下回るよう、
    /// **距離ぶんの時間を必ず取る**(reverseSweepDragSpeed px/s)。Android と iOS は同じ止まり方(離す瞬間の速さ 0)を減速の形で短く撃つ(`RestingDrag`)。呼び手の全部(探索の逆走査・端の寄せ・切れの回復・キーボードの覆い・アイコンの探し 等)に効く
    /// `avoidingInputsIn` = 渡したら、始点が入力欄に乗るときにずらす(`dragStartAvoidingTextInputs`。縦だけ)
    /// `screen` = 木の画面の枠。**始点は下端の帯(Android のジェスチャ帯・iOS のホームインジケータの帯)を切り落とした枠の中で選び(`areasAboveBottomGestureBand`)、枠が帯より上に無ければ撃たずに false**
    /// (`clearingBottomGestureBand`。帯の中のドラッグはアプリを背面へ回す: 横向きの Flutter で縁の寄せが y=1205/1280 から
    /// 始まりランチャーが前面に出た)。必須にしてある = 新しい呼び手が帯を素通りしない
    func slowDrag(jump: Double, container rawContainer: FTRect, screen: FTRect, vertical: Bool = true,
                  avoidingInputsIn elements: [ElementInfo]? = nil,
                  avoidingPressablesIn pressableTree: [ElementInfo]? = nil,
                  refusingStartBesidePressables: Bool = false,
                  avoidingPickerWheelsIn wheelTree: [ElementInfo]? = nil,
                  phase: inout PhaseAccumulator) async -> Bool {
        slowDragRefusedBesidePressables = false
        // 帯を先に切り落としてから始点を選ぶ(下の clearingBottomGestureBand は残る見落としの最後の砦)
        guard let raw = ScrollGeometry.dragGesture(jump: jump, container: rawContainer, viewport: rawContainer, vertical: vertical),
              var container = await areasAboveBottomGestureBand([rawContainer], startY: raw.fromY, screen: screen)?.first,
              var chosen = slowDragStart(jump: jump, container: container, vertical: vertical,
                                         inputs: elements, pressables: pressableTree,
                                         wheels: wheelTree ?? pressableTree ?? elements, aim: rawContainer, screen: screen) else { return false }
        // **避けた後の始点で篩い直す**(Android): 押せる要素・入力欄を避ける処理は始点を枠の下端の近くまで下げうるが、上の切り落としは
        // 避ける前の始点で篩っている。下げた先が帯の中だと最後の砦が帯の上端へ戻し、戻した先が押せる要素の上になりうる(押下に化ける)。
        // 篩い直すのは避ける処理が始点を動かしたときだけ・既に切った枠(`container != rawContainer`)は問い合わせ直さない
        // (問い合わせるのはさらに始点が帯の高さの上限より下のときだけ = `areasAboveBottomGestureBand` の篩い)
        if isAndroid, container == rawContainer, chosen.startY != raw.fromY {
            guard let clipped = await areasAboveBottomGestureBand([container], startY: chosen.startY, screen: screen)?.first else { return false }
            if clipped != container {
                container = clipped
                guard let again = slowDragStart(jump: jump, container: container, vertical: vertical,
                                                inputs: elements, pressables: pressableTree,
                                                wheels: wheelTree ?? pressableTree ?? elements, aim: rawContainer, screen: screen) else { return false }
                chosen = again
            }
        }
        // 避けた後も押せる要素のすぐ脇(隙間)なら撃たない(押下になり、届いたか分からない操作を重ねる。再生ケース oi631)。呼び手は `slowDragRefusedBesidePressables` で断りと見分け、始点を確かめない払いへ落とさない。断るのは払いで中身が動いていない探索だけ(呼び手が `movedByThisRead` で決める): 動いている探索(高さの揃わないグリッド)で脇を理由に止めると赤になった
        if refusingStartBesidePressables, chosen.besidePressable {
            slowDragRefusedBesidePressables = true
            return false
        }
        guard let g = chosen.afterInputs else { return false }
        let wheels = wheelTree ?? pressableTree ?? elements
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.actionMs += DurationConversion.milliseconds(clock.now - start) }
        do {
            let banded = try await clearingBottomGestureBand(FTSwipePath(fromX: g.fromX, fromY: g.fromY, toX: g.toX, toY: g.toY),
                                                             frame: container, screen: screen)
            // **撃つ直前の始点でもう一度ホイールを確かめる**(縦の調整・帯の砦は y だけを動かし、ホイールの上へ戻しうる。
            // 押せる要素の避けはホイールを避けない)。注記はこの1本のぶんを送れた後に残す = 撃たずに終わった回に残さない
            let recheck = avoidingPickerWheelStart(banded, vertical: vertical, aim: rawContainer, in: wheels, screen: screen)
            let p = recheck.path
            // ずらし直した先は押せる要素を確かめていない(押下に化ける)= 押せる要素の上・脇なら撃たない(呼び手は払いへ進む)
            if p != banded, let pressableTree,
               TapTargetGeometry.dragStartTouchesPressable(y: p.fromY, x: p.fromX, area: container, elements: pressableTree,
                                                           reach: TapTargetGeometry.dragStartPressableReachPt * driver.pointScale) {
                return false
            }
            let pickerNote = recheck.note ?? (chosen.shiftedOffWheel ? .swipeStartMovedOffPicker : nil)
            let distance = vertical ? abs(p.toY - p.fromY) : abs(p.toX - p.fromX)
            let duration = min(max(distance / Self.reverseSweepDragSpeed, 0.6), 3.0)
            // **driver.drag を直に呼ばない**(in-app は 501。StepExecutor+Settle の dragWithFallback)
            // **登録の無いシステムアラートが前面と分かっている間は XCUITest へ回さない**: 遮られた XCUITest のドラッグは
            // 約 7 秒待って投げる(実測 7383ms・in-app の払いは 107ms で通った)。false = 呼び手は払いへ進む
            // **慣性を残さずに終える形を頼む**(`RestingDrag`。Android のドライバと iOS の BridgeClient が読む = 一定の遅さの 3 秒が約 1 秒になる)
            let avoidingXCUITest = noteCodesThisStep.contains(.systemAlertPresent)
            try await RestingDrag.$requested.withValue(true) {
                try await RestingDrag.$shape.withValue(fastSwipeThisStep ? RestingDrag.Shape.fast(for: uiFramework, android: isAndroid) : .standard) {
                    try await dragWithFallback(fromX: p.fromX, fromY: p.fromY, toX: p.toX, toY: p.toY,
                                               pressSeconds: 0.15, durationSeconds: duration,
                                               avoidingXCUITest: avoidingXCUITest)
                }
            }
            notePickerStart(pickerNote)
            slowDragsThisStep = (slowDragsThisStep ?? 0) + 1
            return true
        } catch {
            return false
        }
    }

    /// `slowDrag` の始点を `container` の中で選ぶ: 押せる要素を避け(`dragStartOffPressables`)、続けて入力欄を避ける(`dragStartAvoidingTextInputs`)。
    /// 避けるのは縦だけ。`startY` = 最終の始点(入力欄を避けられなければ押せる要素を避けた始点。帯の篩い直しの材料)。
    /// `besidePressable` = 押せる要素を避けた後も隙間の脇(断りの材料)。`afterInputs` = 撃つ軌跡(入力欄を避けられなければ nil)。
    /// 枠からドラッグを作れなければ nil
    /// **最初にピッカーのホイールの上から横へずらす**(ホイールが指を取り、中身でなく値が回る。`PickerSwipeStart`。Android だけ)——
    /// 押せる要素・入力欄を避ける縦の調整と帯の篩い直しは、ずらした後の x で行う(後でずらすと、ずらした先の押せる要素を確かめない)。
    /// `wheels` = 呼び手が渡した木のどれか・`aim` = 呼び手の枠(ホイールの内側ならずらさない)
    private func slowDragStart(jump: Double, container: FTRect, vertical: Bool, inputs elements: [ElementInfo]?,
                               pressables pressableTree: [ElementInfo]?, wheels: [ElementInfo]?, aim: FTRect, screen: FTRect)
        -> (startY: Double, besidePressable: Bool, shiftedOffWheel: Bool,
            afterInputs: (fromX: Double, fromY: Double, toX: Double, toY: Double)?)? {
        guard var g = ScrollGeometry.dragGesture(jump: jump, container: container, viewport: container, vertical: vertical) else { return nil }
        var shifted = false
        if vertical, isAndroid, let wheels,
           case .moved(let m, _) = PickerSwipeStart.decide(path: FTSwipePath(fromX: g.fromX, fromY: g.fromY, toX: g.toX, toY: g.toY),
                                                          vertical: true, aim: aim, elements: wheels, screen: screen,
                                                          minimumSpan: PickerSwipeStart.minimumFreeSpanDp * driver.pointScale) {
            g = (m.fromX, g.fromY, m.toX, g.toY)
            shifted = true
        }
        var beside = false
        if vertical, let pressableTree {
            let reach = TapTargetGeometry.dragStartPressableReachPt * driver.pointScale
            let slop = TapTargetGeometry.dragStartPressableSlopPt * driver.pointScale
            let distance = abs(g.toY - g.fromY)
            let fromY = TapTargetGeometry.dragStartOffPressables(
                fromY: g.fromY, x: g.fromX, distance: distance, fingerUp: g.toY < g.fromY,
                area: container, elements: pressableTree, reach: reach, slop: slop)
            g = (g.fromX, fromY, g.toX, g.toY < g.fromY ? fromY - distance : fromY + distance)
            beside = TapTargetGeometry.dragStartIsBesidePressable(y: fromY, x: g.fromX, area: container, elements: pressableTree, reach: reach)
        }
        var final: (fromX: Double, fromY: Double, toX: Double, toY: Double)? = g
        if vertical, let elements {
            let distance = abs(g.toY - g.fromY)
            final = TapTargetGeometry.dragStartAvoidingTextInputs(
                fromY: g.fromY, x: g.fromX, distance: distance, fingerUp: g.toY < g.fromY,
                area: container, elements: elements).map { y in (g.fromX, y, g.toX, g.toY < g.fromY ? y - distance : y + distance) }
        }
        return ((final ?? g).fromY, beside, shifted, final)
    }
}
