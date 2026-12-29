// 自分の動き(寄せ・空打ち・覆いを外す送り・キーボードを閉じる・整定の読み直し)の後に、**撃つと決めた要素**を新しい木で引き直す。
// セレクタで引き直すと、序数(`.clickable[1]`)・ワイルドカード(`項目 *`)・型だけのセレクタは「今の木の先頭」を返すので、
// 動いた一覧では別の行になる(E2EX-iOS の無限スクロール: 寄せで上の行が入り、`.clickable[1]` が 19 のセル → 18 のセルに替わって
// 18 を押して ok)。ステップが撃つ相手は最初に引いた時点で決まっていて、ツール自身の動きで替えない。
//
// 呼び手は「既に撃つと決めた要素を持っている」経路だけ(まだ見つけていない対象を探す経路 = キーボードを閉じてから探し直す・
// 逆走査は従来どおりセレクタで引く)。

import Foundation

public enum SameTargetResolution {

    /// `original`(`originalElements` の中の要素)と同じ要素を `fresh` から引く。
    /// - 同じ要素の鍵(`key`)が無い(識別できる物が何も無い)ときは従来どおりセレクタで引く
    /// - 同じ鍵の要素が複数あり行の入れ物(`rowAnchors`)が言えるときは、同じ行の目印を持つ候補。
    ///   無ければ、目印を言えない候補から下の順で引く。元の木に同じ鍵が複数あった(= 目印が行の中から取れた)ときは、
    ///   行に元の目印を含まない候補を外す(1つだった木の目印は行の外からも来るので、行の中と比べない)
    /// - セレクタの答えが同じ鍵ならそれ(usedFallback も含めて従来と同じ)
    /// - 違えば、同じ鍵の要素を新しい木から引く(複数なら元の中心に最も近いもの)
    /// - 同じ鍵の要素が新しい木に無ければ nil = 呼び手は撃たない(セレクタの答えは別の要素 = 撃つと別の物を押す)
    public static func resolve(step: FlowStep, original: ElementInfo, originalElements: [ElementInfo],
                               in fresh: SnapshotResponse, strictForAssert: Bool = false) -> (ElementInfo, FlowLocator?)? {
        let plain = LocatorResolver.resolve(step: step, in: fresh, strictForAssert: strictForAssert)
        guard let wanted = key(of: original, in: originalElements) else { return plain }
        let same = fresh.elements.filter { key(of: $0, in: fresh.elements) == wanted }
        // 行ごとに同じラベルのボタンが並ぶ一覧は鍵が一致しても別の行でありうる(送りで上の行が入ると序数の答えがずれる)
        let hadSiblings = originalElements.filter { key(of: $0, in: originalElements) == wanted }.count > 1
        let duplicated = same.count > 1 || hadSiblings
        var pool = same
        if duplicated, let anchors = rowAnchors(of: original, wanted: wanted, in: originalElements) {
            let rows = same.map { ($0, rowAnchors(of: $0, wanted: wanted, in: fresh.elements)) }
            if let row = rows.first(where: { $0.1?.isDisjoint(with: anchors) == false }) { return (row.0, plain?.1) }
            pool = rows.filter { $0.1 == nil }.map(\.0).filter {
                !hadSiblings || rowKeys(of: $0, wanted: wanted, in: fresh.elements)?.isDisjoint(with: anchors) != true
            }
        }
        if let plain, pool.contains(where: { $0.ref == plain.0.ref }) { return plain }
        guard let nearest = pool.min(by: { distance($0, original) < distance($1, original) }) else { return nil }
        return (nearest, plain?.1)
    }

    /// 同じ要素の鍵。identifier → 型 + ラベル → (どちらも無い行のセル)型 + 最初の識別できる子孫の鍵。
    /// ref は木ごとに振り直され、枠は動くので使わない。何も無ければ nil
    static func key(of element: ElementInfo, in elements: [ElementInfo]) -> String? {
        if let own = ownKey(element) { return own }
        guard let inner = LocatorResolver.descendants(of: element, in: elements).lazy.compactMap(ownKey).first else { return nil }
        return "d|\(element.type)|\(inner)"
    }

    /// 有効になるのを待つ間に、その場で文字だけ変わった要素(「読み込み中」→「次へ」)。id の無い要素は鍵がラベルなので `resolve` では引けない。
    /// セレクタの答えが同じ型・縦の位置と高さが同じ・片方の中心がもう片方の枠の中(幅だけは文字に合わせて変わる)で、鍵が元の木に無かったものだけ(元の木に居た = 詰まって来た隣の行)
    static func relabeledInPlace(step: FlowStep, original: ElementInfo, originalElements: [ElementInfo],
                                 in fresh: SnapshotResponse) -> ElementInfo? {
        guard (original.identifier ?? "").isEmpty,
              let wanted = key(of: original, in: originalElements),
              !fresh.elements.contains(where: { key(of: $0, in: fresh.elements) == wanted }),
              let (found, _) = LocatorResolver.resolve(step: step, in: fresh),
              found.type == original.type, sharesLine(original.frame, found.frame),
              holdsCentre(original.frame, of: found.frame) || holdsCentre(found.frame, of: original.frame),
              let now = key(of: found, in: fresh.elements),
              !originalElements.contains(where: { key(of: $0, in: originalElements) == now }) else { return nil }
        return found
    }

    /// 行の目印 = `element` を囲み、同じ鍵の要素を他に含まない一番近い入れ物の中の、木全体で1つしか無い id・ラベル。
    /// そういう入れ物が無い(行が入れ子になっていない木・中身まで同じ行)なら nil = 行は言えない
    private static func rowAnchors(of element: ElementInfo, wanted: String, in elements: [ElementInfo]) -> Set<String>? {
        guard var index = elements.firstIndex(where: { $0.ref == element.ref }) else { return nil }
        var counts: [String: Int] = [:]
        for key in elements.compactMap(ownKey) { counts[key, default: 0] += 1 }
        var depth = element.depth
        while index > elements.startIndex {
            index -= 1
            let ancestor = elements[index]
            guard ancestor.depth < depth else { continue }
            depth = ancestor.depth
            let subtree = [ancestor] + LocatorResolver.descendants(of: ancestor, in: elements)
            guard subtree.filter({ key(of: $0, in: elements) == wanted }).count == 1 else { return nil }
            let anchors = Set(subtree.compactMap(ownKey).filter { $0 != wanted && counts[$0] == 1 })
            if !anchors.isEmpty { return anchors }
        }
        return nil
    }

    /// `element` を囲み、同じ鍵の要素を他に含まない一番広い入れ物の中の id・ラベル(個数を問わない)。そういう入れ物が無ければ nil
    private static func rowKeys(of element: ElementInfo, wanted: String, in elements: [ElementInfo]) -> Set<String>? {
        guard var index = elements.firstIndex(where: { $0.ref == element.ref }) else { return nil }
        var depth = element.depth
        var keys: Set<String>?
        while index > elements.startIndex {
            index -= 1
            let ancestor = elements[index]
            guard ancestor.depth < depth else { continue }
            depth = ancestor.depth
            let subtree = [ancestor] + LocatorResolver.descendants(of: ancestor, in: elements)
            guard subtree.filter({ key(of: $0, in: elements) == wanted }).count == 1 else { break }
            keys = Set(subtree.compactMap(ownKey).filter { $0 != wanted })
        }
        return keys
    }

    private static func ownKey(_ element: ElementInfo) -> String? {
        if let id = element.identifier, !id.isEmpty { return "id|\(id)" }
        if let label = element.label, !label.isEmpty { return "tl|\(element.type)|\(label)" }
        return nil
    }

    /// 縦の位置と高さが同じ(1 = 端数のずれ)
    private static func sharesLine(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.y - b.y) <= 1 && abs(a.height - b.height) <= 1
    }

    private static func holdsCentre(_ outer: FTRect, of inner: FTRect) -> Bool {
        inner.centerX >= outer.x && inner.centerX <= outer.x + outer.width
            && inner.centerY >= outer.y && inner.centerY <= outer.y + outer.height
    }

    private static func distance(_ a: ElementInfo, _ b: ElementInfo) -> Double {
        hypot(a.frame.centerX - b.frame.centerX, a.frame.centerY - b.frame.centerY)
    }
}
