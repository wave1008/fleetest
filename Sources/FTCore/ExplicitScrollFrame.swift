// ExplicitScrollFrame.swift
// 書かれた scrollFrame(セレクタ)が一覧でない・探索の軸と違う軸にしか動かない、の判定

import Foundation

public enum ExplicitScrollFrame {
    /// 書いた scrollFrame(セレクタ)が一覧でない要素か(自身も子孫も scrollable を申告しない = 行・入力欄)。矩形だけの指定・引けないときは false
    static func writtenFrameIsNotScroller(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard let locator = step.scrollFrame, let element = ScrollFrameResolution.resolve(locator, in: snapshot) else { return false }
        return element.scrollable != true
            && !LocatorResolver.descendants(of: element, in: snapshot.elements).contains { $0.scrollable == true }
    }

    /// 送りの前後で、書いた scrollFrame(セレクタ)の見えている長さがこの比を下回ったら「縮んだ」と言う。
    /// 半分 = 一覧の大半が画面から退いた形(ヘッダの伸縮のような小さな変化では言わない)
    static let shrunkFrameRatio = 0.5

    /// 縮んでいれば前後の長さ(軸に沿う・画面と交差)。引けないときは nil。**注記専用**(合否は変えない)
    static func writtenFrameShrank(_ locator: FlowLocator?, before: SnapshotResponse, after: SnapshotResponse,
                                   vertical: Bool) -> (before: Double, after: Double)? {
        func extent(_ tree: SnapshotResponse) -> Double? {
            guard let locator, let element = ScrollFrameResolution.resolve(locator, in: tree, vertical: vertical),
                  let visible = ScrollGeometry.intersection(element.frame, tree.screen) else { return nil }
            return vertical ? visible.height : visible.width
        }
        guard let was = extent(before), let now = extent(after), now < was * shrunkFrameRatio else { return nil }
        return (was, now)
    }

    /// 明示 scrollFrame の容器が、探索の軸(`vertical`)と**違う軸にしか動かない**か。申告した向きがあればそれが全て、
    /// 無ければ中の子の並び(同じ段に横へ並ぶ = 横)で言う。**縦横比は使わない**(横向きの低い縦の一覧が横に見える)。
    /// 言い切れなければ false(従来の文言)
    public static func scrollFrameRunsOtherAxis(step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool) -> Bool {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil,
              let named = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot) else { return false }
        // id を持つ入れ物が同じ枠の scrollable を子に持つ形(Flutter の iOS の xcuitest の木 = `other #shelf_0` > `scrollView`)は、
        // 入れ物の直下の子がその scrollable 1つで並びを言えない。同じ枠の scrollable の子孫で読む
        // 同じ枠の scrollable が2つ以上(横のページャと縦の一覧)なら読み替えない(どちらの軸か言えない)
        let sameFrame = named.scrollable == true ? [] : LocatorResolver.scopeDescendants(of: named, in: snapshot.elements).filter {
            $0.scrollable == true && ContainerGeometry.sameFrame($0.frame, named.frame)
        }
        let container = sameFrame.count == 1 ? sameFrame[0] : named
        return ContainerGeometry.runsOtherAxis(container, in: snapshot.elements, vertical: vertical)
    }
}
