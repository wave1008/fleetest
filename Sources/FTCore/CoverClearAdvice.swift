// CoverClearAdvice.swift
// 覆いに中心を覆われた対象を、`scroll:` の向きに送って覆いの外へ出せる側かの幾何判定(失敗文の向きの案内の材料)

import Foundation

public enum CoverClearAdvice: Equatable {
    case sameDirection
    case oppositeDirection
    /// 言えない(どちらにも余地がある・どちらにも無い)= 呼び手は向きを言わない
    case unknown

    /// 案内に使う覆いの枠。覆いが、対象を含まない送れる容器の中の1つなら、覆っているのは容器全体(行は送れば入れ替わり、
    /// 行の枠で余地を量ると「どちらにも余地がある」になる)。容器が対象の中心を覆っていなければ覆いの枠のまま
    public static func coveringFrame(of cover: ElementInfo, target: ElementInfo, in elements: [ElementInfo]) -> FTRect {
        let own = Set(TapTargetGeometry.ancestors(of: target, in: elements).map(\.ref))
        let container = TapTargetGeometry.ancestors(of: cover, in: elements).last {
            $0.scrollable == true && $0.ref != target.ref && !own.contains($0.ref)
                && TapTargetGeometry.centreInside(target.frame, $0.frame)
        }
        return container?.frame ?? cover.frame
    }

    /// 指の向き `finger` へ送ると対象は同じ向きへ動き、覆いの**その向きの縁**を越えたとき外へ出る。出た先に対象が収まる余地
    /// (縁から画面の端まで ≥ 対象の軸方向の大きさ)があるときだけ、その向きが効く。余地が片側だけならその側を言い、
    /// 両側にある・両側に無いときは言えない(`unknown`)。覆いが画面の端に付く(上端のバー・下端のシート)形が主な使い道
    public static func advice(target: FTRect, cover: FTRect, screen: FTRect, finger: FTSwipeDirection) -> CoverClearAdvice {
        // 軸の向きに揃えた (対象の大きさ, 覆いの手前の縁までの余地, 覆いの奥の縁の先の余地)。手前 = 動く向きの先
        let ahead: Double, behind: Double, size: Double
        switch finger {
        case .up:
            size = target.height; ahead = cover.y - screen.y; behind = screen.y + screen.height - (cover.y + cover.height)
        case .down:
            size = target.height; ahead = screen.y + screen.height - (cover.y + cover.height); behind = cover.y - screen.y
        case .left:
            size = target.width; ahead = cover.x - screen.x; behind = screen.x + screen.width - (cover.x + cover.width)
        case .right:
            size = target.width; ahead = screen.x + screen.width - (cover.x + cover.width); behind = cover.x - screen.x
        }
        let sameWorks = ahead >= size, otherWorks = behind >= size
        switch (sameWorks, otherWorks) {
        case (true, false): return .sameDirection
        case (false, true): return .oppositeDirection
        default: return .unknown
        }
    }
}
