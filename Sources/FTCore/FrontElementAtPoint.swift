// FrontElementAtPoint.swift
// その座標のタッチが対象でなく手前の別要素に渡るか(木の順 = pre-order で後ろを手前と読む)。空打ちの安全判定とタップの診断が共有する

import Foundation

enum FrontElementAtPoint {
    /// その座標のタッチが**対象ではなく手前の別要素に渡る**か。スナップショットは pre-order
    /// (後 = 手前寄り)なので、対象より後ろにあって点を含む要素が居れば取られ得る。
    /// 対象の子孫は同じ見た目の一部なので除く。空打ちドラッグの安全判定に使う
    static func pointIsTakenByFrontElement(x: Double, y: Double, of element: ElementInfo,
                                           in elements: [ElementInfo]) -> Bool {
        frontElementTakingPoint(x: x, y: y, of: element, in: elements) != nil
    }

    /// 同上で、**取っている要素そのもの**を返す(失敗診断に名前を出すため)。
    /// 判定規則は pointIsTakenByFrontElement と1つの実装を共有する(片方だけ変わらないように)
    static func frontElementTakingPoint(x: Double, y: Double, of element: ElementInfo,
                                        in elements: [ElementInfo]) -> ElementInfo? {
        elementsTakingPoint(x: x, y: y, of: element, in: elements).first
    }

    /// 同上の候補の全部(木の順)。先頭が `frontElementTakingPoint`。塗り順の答え(DR-235)で選び直す呼び手が使う
    static func elementsTakingPoint(x: Double, y: Double, of element: ElementInfo,
                                    in elements: [ElementInfo]) -> [ElementInfo] {
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return [] }
        let ownRefs = Set(LocatorResolver.descendants(of: element, in: elements).map(\.ref))
        return elements[elements.index(after: index)...].filter { other in
            guard !ownRefs.contains(other.ref) else { return false }
            return other.frame.containsClosed(x: x, y: y)
        }
    }
}
