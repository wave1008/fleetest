// RelativeTargetDrift.swift
// スクロール探索で、相対セレクタ(`行の名前:right`)の相手が基準の行と一緒に動く物か、画面に固定で浮いた物(FAB 等)かの判定。
// 前向きの探索・逆走査・整定後の引き直しが同じ値を共有する(StepExecutor.scrollSearchRelativeDrift。探索の入口で捨てる)

import Foundation

struct RelativeTargetDrift {

    /// 浮いた物と観測した相手(失敗文が名指す)。**探索の間覚える**: 端に着くと次の読みで基準も動かず、覚えないと最後の行で同じ物を採る
    private(set) var floating: ElementInfo?

    /// 固定の部品の枠は読みの間で変わらない。1 = 小数の枠の丸めの差
    private static let sameFrameTolerance = 1.0

    /// true = この一致を「見つかった」にせず送り続ける。見る材料は払いの前後の2枚だけ(前の読みが無ければ常に false)。
    /// - 送りの軸と直交する向き(縦の探索の `:right` / `:left`)だけ。軸に沿う `:below` は、本文の下の固定のボタンを指す正しい書き方と区別できない
    /// - 基準も同じ枠で前の読みに居れば固定の帯どうし = 採る
    /// - 前後の木で動いた共通の要素が無い(1画面ずつ替わるページャ)なら言わない
    /// - 相手が前後の木で1つに決まらない・名前が無い・基準の居た場所に別の行が居る(行の間隔ちょうどの払い・ページャ)は、
    ///   同じ枠でも別の行の物かもしれない = 言わない
    mutating func rejects(step: FlowStep, target: ElementInfo, usedFallback: FlowLocator?, vertical: Bool,
                          previous: SnapshotResponse?, now: SnapshotResponse) -> Bool {
        guard let locator = usedFallback ?? step.locator, let relative = locator.relative, !relative.isEmpty,
              relative.allSatisfy({ ($0.direction == .right || $0.direction == .left) == vertical }) else { return false }
        let known = floating.map { Self.sameThing($0, target) && Self.sameFrame($0, target) } ?? false
        guard let previous else { return known }
        var base = locator
        base.relative = nil
        guard let (anchor, _) = LocatorResolver.matchDetailed(base, in: now,
                                                              inferring: step.containerInference ?? ContainerGeometry.containerInferenceEnabled)
        else { return known }
        let anchorStayed = previous.elements.contains { Self.sameThing($0, anchor) && Self.sameFrame($0, anchor) }
        if known {
            // 中身が動いたのに基準も動かない = 固定の帯に収まった(大きい見出しがバーへ縮んだ形)
            guard anchorStayed, Self.somethingMoved(from: previous, to: now) else { return true }
            floating = nil
            return false
        }
        guard !anchorStayed, !(target.identifier ?? "").isEmpty || !(target.label ?? "").isEmpty,
              now.elements.filter({ Self.sameThing($0, target) }).count == 1 else { return false }
        let before = previous.elements.filter { Self.sameThing($0, target) }
        guard before.count == 1, Self.sameFrame(before[0], target),
              !previous.elements.contains(where: { Self.anotherRow($0, inPlaceOf: anchor) }),
              Self.somethingMoved(from: previous, to: now) else { return false }
        floating = target
        return true
    }

    private static func sameThing(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        a.type == b.type && a.identifier == b.identifier && a.label == b.label
    }

    private static func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= sameFrameTolerance }

    private static func sameFrame(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        near(a.frame.x, b.frame.x) && near(a.frame.y, b.frame.y)
            && near(a.frame.width, b.frame.width) && near(a.frame.height, b.frame.height)
    }

    /// 文字の長さで幅が変わる(中央寄せ・右寄せもある)ので、中心の高さと、左端・中心・右端のどれかで見る
    private static func anotherRow(_ element: ElementInfo, inPlaceOf anchor: ElementInfo) -> Bool {
        element.type == anchor.type && !sameThing(element, anchor) && near(element.frame.centerY, anchor.frame.centerY)
            && (near(element.frame.x, anchor.frame.x) || near(element.frame.centerX, anchor.frame.centerX)
                || near(element.frame.x + element.frame.width, anchor.frame.x + anchor.frame.width))
    }

    private static func somethingMoved(from previous: SnapshotResponse, to now: SnapshotResponse) -> Bool {
        func named(_ elements: [ElementInfo]) -> [String: [FTRect]] {
            Dictionary(grouping: elements.filter { !($0.identifier ?? "").isEmpty || !($0.label ?? "").isEmpty },
                       by: { "\($0.type)\u{1}\($0.identifier ?? "")\u{1}\($0.label ?? "")" }).mapValues { $0.map(\.frame) }
        }
        let before = named(previous.elements)
        return named(now.elements).contains { key, frames in
            guard frames.count == 1, let old = before[key], old.count == 1 else { return false }
            return !near(old[0].x, frames[0].x) || !near(old[0].y, frames[0].y)
        }
    }
}
