// 塗り順の無い木(SwiftUI の in-app)で、一覧の窓の縁を覆う帯(隠れるバー)を、**アプリの当たり判定の答えだけ**で窓から外す。
// 塗り順のある木の `DragStartFrontLayer.visibleViewport` と同じ役。木の順・型からは手前を推測しない(fm-occlusion.md)。
// 外さないと、寄せのドラッグの始点がバーに乗って一覧が動かず、バーの真裏の行を「収まった」と読む(E2EY-iOS の横向きで実測)

import Foundation

enum HitTestedEdgeBand {
    /// 窓の上端か下端から覆っていて幅の大半(`DragStartFrontLayer.bandMinimumWidthRatio`)に渡る、一覧の外の要素。手前かどうかは言わない = 聞く相手
    struct Candidate: Equatable {
        let ref: Int
        let atTop: Bool
        /// 窓に掛かる高さ
        let depth: Double
    }

    static func candidates(viewport: FTRect, target: ElementInfo, in elements: [ElementInfo]) -> [Candidate] {
        let content = DragStartFrontLayer.listContent(of: target, in: elements)
        let t = TapTargetGeometry.clipTolerance
        let top = viewport.y, bottom = viewport.y + viewport.height
        let least = DragStartFrontLayer.bandMinimumWidthRatio
        return elements.compactMap { e -> Candidate? in
            guard !content.contains(e.ref), e.frame.width >= viewport.width * least,
                  e.frame.x <= viewport.x + viewport.width * (1 - least) else { return nil }
            let from = e.frame.y, to = e.frame.y + e.frame.height
            if from <= top + t, to > top + t, to < bottom - t { return Candidate(ref: e.ref, atTop: true, depth: to - top) }
            if to >= bottom - t, from < bottom - t, from > top + t { return Candidate(ref: e.ref, atTop: false, depth: bottom - from) }
            return nil
        }.sorted { $0.depth > $1.depth }
    }

    /// 対象が窓の上下の縁を越えているか(帯が無くても寄せる形)
    static func crossesEdge(_ frame: FTRect, viewport: FTRect) -> Bool {
        let t = TapTargetGeometry.clipTolerance
        return frame.y < viewport.y - t || frame.y + frame.height > viewport.y + viewport.height + t
    }

    /// 帯が手前だとすると対象を押せないか = 中心が帯の中か、帯の外に残る厚みが `floor` 未満。
    /// 中心も押せる厚みも外に見えている対象は隠れていない(ここで寄せると、検証だけの手が画面を動かす)
    static func hides(_ band: Candidate, target: FTRect, viewport: FTRect, floor: Double) -> Bool {
        let top = viewport.y + (band.atTop ? band.depth : 0)
        let bottom = viewport.y + viewport.height - (band.atTop ? 0 : band.depth)
        if target.centerY < top || target.centerY > bottom { return true }
        return min(target.y + target.height, bottom) - max(target.y, top) < min(target.height, floor) - TapTargetGeometry.clipTolerance
    }

    /// 帯から出すために寄せた対象が、寄せの前と同じ位置に居るか。画面のどこかの文字(時計・残り時間)が変わっても、寄せが効いたとは数えない
    static func stayedPut(_ sent: ElementInfo, in elements: [ElementInfo]) -> Bool {
        let named = sent.identifier.map { !$0.isEmpty } ?? false
        return elements.contains {
            $0.type == sent.type && $0.identifier == sent.identifier && (named || $0.label == sent.label)
                && abs($0.frame.y - sent.frame.y) <= 1 && abs($0.frame.height - sent.frame.height) <= 1
        }
    }

    /// 帯の点のタッチが帯に届き、一覧には届かないと言い切れたか。一覧の view を引けない答えは「分からない」= false。
    /// 一覧の外の要素は根の view で「届く」と答えるので、一覧に届かないことが要る(透ける帯は一覧に届く)
    static func covers(_ answer: TouchLandsResponse?, band: Int, scroller: Int) -> Bool {
        guard let answer, !answer.unresolved.contains(scroller) else { return false }
        return answer.lands.contains(band) && !answer.lands.contains(scroller)
    }
}

extension StepExecutor {
    /// `viewport` から、当たり判定で一覧の手前と言えた帯を外した残り。in-app の答えが取れる木だけ・候補の無い画面では何も聞かない。
    /// 残りに対象が入らない・ドラッグを撃てない大きさになるなら `viewport` のまま。ref は直前に撮った木の番号 = 間に木を撮らないこと。
    /// **聞くのは寄せが要る回だけ**: 対象が窓の縁を越えている・縁で詰められている(`trimmedAtEdge`)か、候補の帯が対象を隠すとき。
    /// 上端の帯だけが理由の寄せは指を下へ引く = 一覧の先頭では引っ張って更新が走るので、まだ戻せると言えるとき(`topEdgeDragAllowed`)だけ外す
    func clearingHitTestedBands(_ viewport: FTRect, target: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool,
                                swiped: Bool, trimmedAtEdge: Bool = false) async -> FTRect {
        guard vertical, !isAndroid, primaryCaptureOmitsSystemUI, !actsOnFallbackTreeThisStep, uiFramework?.isSelfRendered != true,
              snapshot.elements.allSatisfy({ $0.z == nil }), target.frame.height <= viewport.height,
              let scroller = TapTargetGeometry.ancestors(of: target, in: snapshot.elements).first(where: { $0.scrollable == true }) else { return viewport }
        let candidates = HitTestedEdgeBand.candidates(viewport: viewport, target: target, in: snapshot.elements)
        let nudgesAnyway = trimmedAtEdge || HitTestedEdgeBand.crossesEdge(target.frame, viewport: viewport)
        let floor = TapTargetGeometry.minimumVisibleTapExtent * driver.pointScale
        let hiding = nudgesAnyway ? [] : candidates.filter {
            HitTestedEdgeBand.hides($0, target: target.frame, viewport: viewport, floor: floor)
                && (!$0.atTop || TapTargetGeometry.topEdgeDragAllowed(target, in: snapshot, swiped: swiped, countsStatusStrip: false))
        }
        guard nudgesAnyway || !hiding.isEmpty else { return viewport }
        var hidden = nudgesAnyway
        var cut = (top: 0.0, bottom: 0.0)
        for atTop in [true, false] {
            for band in candidates where band.atTop == atTop {
                let y = atTop ? viewport.y + band.depth / 2 : viewport.y + viewport.height - band.depth / 2
                let answer = await driver.touchLands(x: viewport.centerX, y: y, refs: [scroller.ref, band.ref])
                guard HitTestedEdgeBand.covers(answer, band: band.ref, scroller: scroller.ref) else { continue }
                if atTop { cut.top = band.depth } else { cut.bottom = band.depth }
                if hiding.contains(band) { hidden = true }
                break
            }
        }
        let left = viewport.height - cut.top - cut.bottom
        guard hidden, cut.top + cut.bottom > 0, left >= target.frame.height, ScrollGeometry.canDrag(extent: left) else { return viewport }
        return FTRect(x: viewport.x, y: viewport.y + cut.top, width: viewport.width, height: left)
    }

    enum NudgedOutOfBand {
        case moved(ElementInfo, SnapshotResponse)
        case lost(SnapshotResponse)
    }

    /// 縁またぎの寄せの後の木で、当たり判定で手前と言えた帯(寄せの指が出したバー)に対象が掛かるなら、帯の外までもう1本だけ送る。
    /// nil = 掛かっていない・聞けない・ドラッグを撃てない(呼び手は寄せの後のまま続ける = 覆われていれば撃つ前の段が断る)
    func clearingBandRevealedByNudge(_ element: ElementInfo, container: FTRect, in snapshot: SnapshotResponse, step: FlowStep,
                                     phase: inout PhaseAccumulator) async throws -> NudgedOutOfBand? {
        let clear = await clearingHitTestedBands(container, target: element, in: snapshot, vertical: true, swiped: true)
        guard clear != container, TapTargetGeometry.isClippedByViewport(element, screen: clear),
              let jump = TapTargetGeometry.straddleJump(for: element, container: clear),
              let dragArea = KeyboardGeometry.visibleDragArea(clear, in: snapshot),
              await slowDrag(jump: jump, container: dragArea, screen: snapshot.screen, avoidingPressablesIn: snapshot.elements,
                             phase: &phase) else { return nil }
        recordContainerNudge(step: step, container: clear, finger: jump > 0 ? .up : .down, jump: jump, treeBefore: snapshot.elements)
        _ = try await settledSignature(phase: &phase)
        let after = try await freshSnapshot(.afterOwnMove)
        guard let (moved, _) = SameTargetResolution.resolve(step: step, original: element, originalElements: snapshot.elements,
                                                            in: after) else { return .lost(after) }
        return .moved(moved, after)
    }
}
