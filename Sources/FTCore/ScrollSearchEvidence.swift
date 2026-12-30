// 払いの記録(`scroll-search-gestures` / `scroll-gestures` / `scroll-search-end`)の欄を組む純粋関数。測る口で、判定には使わない。

import Foundation

enum ScrollSearchEvidence {
    /// 払いの1行の末尾に付ける欄: 指の移動量(軸方向の長さ)・払った容器の枠(`FTSwipePath.region`)。
    /// 経路が無い払い(ブリッジ既定)は容器をホストが知らないので `in=` を付けない
    static func pathFacts(_ path: FTSwipePath) -> String {
        let length = max(abs(path.toX - path.fromX), abs(path.toY - path.fromY))
        var out = " len=\(StepTraceFormat.number(length.rounded()))"
        if let region = path.region { out += " in=\(StepTraceFormat.frame(region))" }
        return out
    }

    /// Android のブリッジが `/swipe` を `path` 無しで受けたときの既定の距離(画面比)。
    /// ホストは `distance` を送らない(`SwipeRequest.distance`)ので、縦 0.4・横 0.6(AndroidRunner の handleSwipe と同じ値)
    static func androidDefaultSpan(direction: FTSwipeDirection) -> Double {
        direction == .up || direction == .down ? 0.4 : 0.6
    }

    /// Android のブリッジが既定の払いで撃つ座標(AndroidRunner の handleSwipe の式をホストで写したもの。ブリッジの式を変えたら合わせる)。
    /// 始点・終点は画面の中心から `span` の半分ずつ(`span` は 0.05〜0.9 に丸める)
    static func androidDefaultPath(direction: FTSwipeDirection, screen: FTRect, span: Double) -> FTSwipePath {
        let half = min(max(span, 0.05), 0.9) / 2
        let cx = screen.x + screen.width / 2, cy = screen.y + screen.height / 2
        switch direction {
        case .up:
            return FTSwipePath(fromX: cx, fromY: screen.y + screen.height * (0.5 + half), toX: cx, toY: screen.y + screen.height * (0.5 - half))
        case .down:
            return FTSwipePath(fromX: cx, fromY: screen.y + screen.height * (0.5 - half), toX: cx, toY: screen.y + screen.height * (0.5 + half))
        case .left:
            return FTSwipePath(fromX: screen.x + screen.width * (0.5 + half), fromY: cy, toX: screen.x + screen.width * (0.5 - half), toY: cy)
        case .right:
            return FTSwipePath(fromX: screen.x + screen.width * (0.5 - half), fromY: cy, toX: screen.x + screen.width * (0.5 + half), toY: cy)
        }
    }

    /// Android の端送り(`intent == .edge`)で経路が無いとき、ドライバが撃つストローク(`AndroidDriver.edgeStroke` と同じ式)。
    /// a11y のスクロール操作の宛先の点はこの始点
    static func androidEdgeStroke(direction: FTSwipeDirection, screen: FTRect) -> FTSwipePath? {
        let kind = FlickKind.edge(for: direction)
        return ScrollGeometry.flickPath(
            container: screen, viewport: screen, kind: kind,
            startMarginRatio: FTScrollDefaults.startMarginRatio(intent: .gesture, vertical: kind.isVertical))
    }

    /// 経路の無い払いの行の末尾: 画面の大きさと、Android なら撃つ座標(`~<始点>><終点>`)。
    /// 端送りは `edge-stroke`(ドライバのストローク。a11y の操作の宛先は始点)・それ以外は `span=<ブリッジの既定の距離>` とブリッジの既定の座標。
    /// 画面が分からなければ欄ごと無い。iOS のブリッジの既定の払いは座標を撃つ式がホストに無いので画面の大きさだけ
    static func defaultSwipeFacts(direction: FTSwipeDirection, screen: FTRect?, isAndroid: Bool, edge: Bool) -> String {
        guard let screen else { return "" }
        var out = " screen=\(StepTraceFormat.frame(screen))"
        guard isAndroid else { return out }
        let path: FTSwipePath?
        if edge {
            out += " edge-stroke"
            path = androidEdgeStroke(direction: direction, screen: screen)
        } else {
            let span = androidDefaultSpan(direction: direction)
            out += " span=\(StepTraceFormat.number(span))"
            path = androidDefaultPath(direction: direction, screen: screen, span: span)
        }
        guard let path else { return out }
        out += " ~\(StepTraceFormat.number(path.fromX.rounded())),\(StepTraceFormat.number(path.fromY.rounded()))"
            + ">\(StepTraceFormat.number(path.toX.rounded())),\(StepTraceFormat.number(path.toY.rounded()))"
        return out
    }

    /// `contentEverMoved` を立てた読みの根(`scroll-search-end` の `contentMovedRoot`)。
    /// 両方の読みに共通の id の要素(`ScrollTravel.uniquelyIdentified`)のうち 1 を超えて動いたものの数で分ける:
    /// `axis` = 探索の軸に沿って動いた / `other-axis` = 別の軸にだけ動いた / `display-change` = 共通の要素はどちらにも動かず署名だけが変わった
    /// (押した表示・文言の変化・要素の出入り)。`<種類> moved=<軸に沿って動いた数> other=<別の軸に動いた数> common=<共通の数>`
    static func movedRoot(before: SnapshotResponse, after: SnapshotResponse, vertical: Bool) -> String {
        let previous = ScrollTravel.uniquelyIdentified(before.elements)
        var alongAxis = 0, otherAxis = 0, common = 0
        for (key, element) in ScrollTravel.uniquelyIdentified(after.elements) {
            guard let earlier = previous[key] else { continue }
            common += 1
            let along = vertical ? abs(earlier.frame.y - element.frame.y) : abs(earlier.frame.x - element.frame.x)
            let across = vertical ? abs(earlier.frame.x - element.frame.x) : abs(earlier.frame.y - element.frame.y)
            if along > 1 { alongAxis += 1 } else if across > 1 { otherAxis += 1 }
        }
        let kind = alongAxis > 0 ? "axis" : otherAxis > 0 ? "other-axis" : "display-change"
        return "\(kind) moved=\(alongAxis) other=\(otherAxis) common=\(common)"
    }

    /// 飛び越し(`contentSkipped`)と数えた読みの材料(前後の読みの識別子の数と共通の数)。
    /// `skip <読みの札> ids before=<前> after=<後> common=<共通> by=<replaced / no-common / past-window>`
    static func skipFacts(label: String, before: SnapshotResponse, after: SnapshotResponse, by: String) -> String {
        let previous = Set(before.elements.compactMap(\.identifier).filter { !$0.isEmpty })
        let current = Set(after.elements.compactMap(\.identifier).filter { !$0.isEmpty })
        return "skip \(label) ids before=\(previous.count) after=\(current.count) common=\(previous.intersection(current).count) by=\(by)"
    }

    /// `scroll-search-end` の `skips`: 飛び越しと数えた読みの回数と、最初の1件の中身(`skipFacts` の行)。
    /// 払いの行は trace の件数の上限(`SearchGestureLogLimits.maxEntries`)で `… N more` に切られ、飛び越しの行も落ちるので、終端の欄へも載せる
    static func skipsFact(count: Int, first: String) -> String { "\(count) first=\(first)" }

    /// `scroll-search-end` の `containerSwitch`: 飛び越しの後に払いを切り替えた容器の枠(切り替えなかった探索には無い)
    static func containerSwitchFact(_ frame: FTRect) -> String { StepTraceFormat.frame(frame) }
}
