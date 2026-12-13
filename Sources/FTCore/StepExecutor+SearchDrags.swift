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

    /// 撃つドラッグの距離の下限(pt/px)。これ以下はタッチの遊びに吸われて動かない(`TapTargetGeometry.uncoverScrollJump` の
    /// `minimumJump` 60 はこの値と 0.9 掛けから逆算)
    static let minimumDragDistance = 50.0

    /// `dragGesture` の始点・終点の余白(容器の軸の長さに対する比)。元の実測は残っていない。変えるなら E2EY で
    /// 縁の押せる物・バーの上に始点が落ちないかを測る(`SheetEvidenceAndScrollGateTests.testDragGestureMarginRatioIsPinned` が値を固定)
    static let dragGestureMarginRatio = 0.15

    /// 長距離ドラッグの1ジェスチャ分の始点・終点(純粋関数・単体テスト対象)。
    /// container(webView の可視矩形)内で、軸の両端 `dragGestureMarginRatio` の余白を避けて動かす。
    /// 1ジェスチャで賄えない距離は呼び手のループ(スナップショット→再計算)が刻む。
    ///
    /// **容器は画面と交差させる**(`ScrollGeometry.intersection` と同じ規則)。
    /// 交差を取らないと、画面からはみ出した容器で**画面外の座標を撃つ**ことになる
    /// (WebView が画面より高いときに起き得た。scrollFrame 側と規則を揃えた)
    static func dragGesture(jump: Double, container rawContainer: FTRect,
                            viewport: FTRect? = nil, vertical: Bool = true)
        -> (fromX: Double, fromY: Double, toX: Double, toY: Double)? {
        let container = viewport.flatMap { ScrollGeometry.intersection(rawContainer, $0) }
            ?? rawContainer
        let extent = vertical ? container.height : container.width
        let margin = extent * dragGestureMarginRatio
        let usable = extent - margin * 2
        // 可動域の床は撃つ距離の床と同じ値(`minimumDragDistance`)。別の床(旧: usable > 100)を持つと、
        // 高さ 104px の一覧(usable 72.8)で距離が足りるのに黙って撃たれなかった
        guard usable > minimumDragDistance else { return nil }
        // 0.9 掛け: フリング分の過走を抑える(過走しても次周回の再計算で戻るが、往復は遅い)
        let distance = min(abs(jump) * 0.9, usable)
        guard distance > minimumDragDistance else { return nil }
        if vertical {
            let x = container.x + container.width / 2
            if jump > 0 {   // 指を上へ
                let fromY = container.y + container.height - margin
                return (x, fromY, x, fromY - distance)
            }
            let fromY = container.y + margin
            return (x, fromY, x, fromY + distance)
        }
        // 横: y は容器の中心線。jump > 0 = 指を左へ(縦の「+ = 上」と同じ「進む向き」規約)
        let y = container.y + container.height / 2
        if jump > 0 {
            let fromX = container.x + container.width - margin
            return (fromX, y, fromX - distance, y)
        }
        let fromX = container.x + margin
        return (fromX, y, fromX + distance, y)
    }

    /// ヒント跳躍のドラッグ実行。ゆっくり終える(pressSeconds でフリングを抑えつつ、
    /// 距離に応じた duration)。失敗したら false(呼び手は通常のスワイプへ落ちる)
    /// `screen` = 木の画面の枠(Android の下端のジェスチャ帯の基準。`clearingBottomGestureBand`)
    func hintDrag(jump: Double, container rawContainer: FTRect, viewport rawViewport: FTRect, screen: FTRect,
                          phase: inout PhaseAccumulator) async -> Bool {
        guard let raw = Self.dragGesture(jump: jump, container: rawContainer, viewport: rawViewport),
              let clipped = await areasAboveBottomGestureBand([rawContainer, rawViewport], startY: raw.fromY, screen: screen),
              let g = Self.dragGesture(jump: jump, container: clipped[0], viewport: clipped[1]) else { return false }
        let container = clipped[0]
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let p = try await clearingBottomGestureBand(FTSwipePath(fromX: g.fromX, fromY: g.fromY, toX: g.toX, toY: g.toY),
                                                        frame: container, screen: screen)
            let duration = min(max(abs(p.toY - p.fromY) / 2500, 0.3), 0.7)
            // **driver.drag を直に呼ばない**(in-app は 501。StepExecutor+Settle の dragWithFallback)
            try await dragWithFallback(fromX: p.fromX, fromY: p.fromY, toX: p.toX, toY: p.toY,
                                       pressSeconds: 0.08, durationSeconds: duration)
            phase.actionMs += Self.ms(clock.now - start)
            return true
        } catch {
            phase.actionMs += Self.ms(clock.now - start)
            return false   // drag 未対応ドライバ等 → このヒントは諦めて通常スワイプ
        }
    }

    /// **フリングを出さないドラッグ**。逆走査専用。hintDrag(0.3〜0.7s)は Android では
    /// まだ速く、189px のドラッグが慣性で 700px 走って**逆向きの飛び越し**になった
    /// (Emulator で観測)。指を離す直前の速度が閾値を下回るよう、
    /// **距離ぶんの時間を必ず取る**(reverseSweepDragSpeed px/s)
    /// `avoidingInputsIn` = 渡したら、始点が入力欄に乗るときにずらす(`dragStartAvoidingTextInputs`。縦だけ)
    /// `screen` = 木の画面の枠。**始点は下端の帯(Android のジェスチャ帯・iOS のホームインジケータの帯)を切り落とした枠の中で選び(`areasAboveBottomGestureBand`)、枠が帯より上に無ければ撃たずに false**
    /// (`clearingBottomGestureBand`。帯の中のドラッグはアプリを背面へ回す: 横向きの Flutter で縁の寄せが y=1205/1280 から
    /// 始まりランチャーが前面に出た)。必須にしてある = 新しい呼び手が帯を素通りしない
    func slowDrag(jump: Double, container rawContainer: FTRect, screen: FTRect, vertical: Bool = true,
                  avoidingInputsIn elements: [ElementInfo]? = nil,
                  avoidingPressablesIn pressableTree: [ElementInfo]? = nil,
                  refusingStartBesidePressables: Bool = false,
                  phase: inout PhaseAccumulator) async -> Bool {
        slowDragRefusedBesidePressables = false
        // 帯を先に切り落としてから始点を選ぶ(下の clearingBottomGestureBand は残る見落としの最後の砦)
        guard let raw = Self.dragGesture(jump: jump, container: rawContainer, viewport: rawContainer, vertical: vertical),
              var container = await areasAboveBottomGestureBand([rawContainer], startY: raw.fromY, screen: screen)?.first,
              var chosen = slowDragStart(jump: jump, container: container, vertical: vertical,
                                         inputs: elements, pressables: pressableTree) else { return false }
        // **避けた後の始点で篩い直す**(Android): 押せる要素・入力欄を避ける処理は始点を枠の下端の近くまで下げうるが、上の切り落としは
        // 避ける前の始点で篩っている。下げた先が帯の中だと最後の砦が帯の上端へ戻し、戻した先が押せる要素の上になりうる(押下に化ける)。
        // 篩い直すのは避ける処理が始点を動かしたときだけ・既に切った枠(`container != rawContainer`)は問い合わせ直さない
        // (問い合わせるのはさらに始点が帯の高さの上限より下のときだけ = `areasAboveBottomGestureBand` の篩い)
        if isAndroid, container == rawContainer, chosen.startY != raw.fromY {
            guard let clipped = await areasAboveBottomGestureBand([container], startY: chosen.startY, screen: screen)?.first else { return false }
            if clipped != container {
                container = clipped
                guard let again = slowDragStart(jump: jump, container: container, vertical: vertical,
                                                inputs: elements, pressables: pressableTree) else { return false }
                chosen = again
            }
        }
        // 避けた後も押せる要素のすぐ脇(隙間)なら撃たない(押下になり、届いたか分からない操作を重ねる。再生ケース oi631)。呼び手は `slowDragRefusedBesidePressables` で断りと見分け、始点を確かめない払いへ落とさない。断るのは中身が動いていない探索だけ(呼び手が `!contentEverMoved` を渡す): 動いている探索(高さの揃わないグリッド)で脇を理由に止めると赤になった
        if refusingStartBesidePressables, chosen.besidePressable {
            slowDragRefusedBesidePressables = true
            return false
        }
        guard let g = chosen.afterInputs else { return false }
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.actionMs += Self.ms(clock.now - start) }
        do {
            let p = try await clearingBottomGestureBand(FTSwipePath(fromX: g.fromX, fromY: g.fromY, toX: g.toX, toY: g.toY),
                                                        frame: container, screen: screen)
            let distance = vertical ? abs(p.toY - p.fromY) : abs(p.toX - p.fromX)
            let duration = min(max(distance / Self.reverseSweepDragSpeed, 0.6), 3.0)
            // **driver.drag を直に呼ばない**(in-app は 501。StepExecutor+Settle の dragWithFallback)
            // **登録の無いシステムアラートが前面と分かっている間は XCUITest へ回さない**: 遮られた XCUITest のドラッグは
            // 約 7 秒待って投げる(実測 7383ms・in-app の払いは 107ms で通った)。false = 呼び手は払いへ進む
            try await dragWithFallback(fromX: p.fromX, fromY: p.fromY, toX: p.toX, toY: p.toY,
                                       pressSeconds: 0.15, durationSeconds: duration,
                                       avoidingXCUITest: noteCodesThisStep.contains(.systemAlertPresent))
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
    private func slowDragStart(jump: Double, container: FTRect, vertical: Bool, inputs elements: [ElementInfo]?,
                               pressables pressableTree: [ElementInfo]?)
        -> (startY: Double, besidePressable: Bool,
            afterInputs: (fromX: Double, fromY: Double, toX: Double, toY: Double)?)? {
        guard var g = Self.dragGesture(jump: jump, container: container, viewport: container, vertical: vertical) else { return nil }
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
        return ((final ?? g).fromY, beside, final)
    }
}
