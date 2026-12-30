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
    /// - 同じ鍵の要素が元か新しい木に複数あれば、中身(`sameContent`)が別の行のものは外す(行が全部同じ id の一覧で、消えた行に詰まって来た隣の行)
    /// - セレクタの答えが同じ鍵ならそれ(usedFallback も含めて従来と同じ)
    /// - 違えば、同じ鍵の要素を新しい木から引く(複数なら元の中心に最も近いもの)
    /// - 同じ鍵の要素が新しい木に無ければ、書いたラベルに一致したまま同じ場所で名前だけ変わった1つ(`recountedLabel`)
    /// - それも無ければ nil = 呼び手は撃たない(セレクタの答えは別の要素 = 撃つと別の物を押す)
    public static func resolve(step: FlowStep, original: ElementInfo, originalElements: [ElementInfo],
                               in fresh: SnapshotResponse, strictForAssert: Bool = false) -> (ElementInfo, FlowLocator?)? {
        let plain = LocatorResolver.resolve(step: step, in: fresh, strictForAssert: strictForAssert)
        guard let wanted = key(of: original, in: originalElements) else { return plain }
        let same = fresh.elements.filter { key(of: $0, in: fresh.elements) == wanted }
        // 行ごとに同じラベルのボタンが並ぶ一覧は鍵が一致しても別の行でありうる(送りで上の行が入ると序数の答えがずれる)
        let hadSiblings = originalElements.filter { key(of: $0, in: originalElements) == wanted }.count > 1
        let duplicated = same.count > 1 || hadSiblings
        if same.isEmpty {
            guard !strictForAssert, let renamed = recountedLabel(step: step, original: original,
                                                                 originalElements: originalElements, in: fresh) else { return nil }
            return (renamed, plain?.1)
        }
        var pool = same
        if duplicated, let anchors = rowAnchors(of: original, wanted: wanted, in: originalElements) {
            let rows = same.map { ($0, rowAnchors(of: $0, wanted: wanted, in: fresh.elements)) }
            if let row = rows.first(where: { $0.1?.isDisjoint(with: anchors) == false }) { return (row.0, plain?.1) }
            pool = rows.filter { $0.1 == nil }.map(\.0).filter {
                !hadSiblings || rowKeys(of: $0, wanted: wanted, in: fresh.elements)?.isDisjoint(with: anchors) != true
            }
        }
        if duplicated {
            pool = sameContent(pool, original: original, wanted: wanted, originalElements: originalElements, in: fresh.elements,
                               selected: plain?.0)
            // 文字が1つの塊の行(「山田 5秒前」)は、変わると中身では見分けられない。書いたラベルが前後とも1つだけに決まるならその行
            if pool.isEmpty, let named = uniquelyNamed(step: step, original: original, originalElements: originalElements, in: fresh),
               named.type == original.type, same.contains(where: { $0.ref == named.ref }) { return (named, plain?.1) }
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

    /// 名前に残り時間などが入る要素(「再送 (29秒)」→「再送 (28秒)」。id が無いので鍵が変わる)。**書いたラベルの条件**(`再送*`)に
    /// 一致する物が元の木でも新しい木でも1つだけで、同じ場所(`relabeledInPlace`)のときだけ。型だけのセレクタは入れ替わった別のボタンと
    /// 見分けられず、序数・相対は動いた一覧で指す先が替わるので認めない
    private static func recountedLabel(step: FlowStep, original: ElementInfo, originalElements: [ElementInfo],
                                       in fresh: SnapshotResponse) -> ElementInfo? {
        guard let named = uniquelyNamed(step: step, original: original, originalElements: originalElements, in: fresh),
              let renamed = relabeledInPlace(step: step, original: original, originalElements: originalElements, in: fresh),
              renamed.ref == named.ref else { return nil }
        return renamed
    }

    /// 書いたラベルの条件(序数・相対の無い物だけ)に一致する物が、元の木では `original` だけ・新しい木でも1つだけのときの、その1つ
    private static func uniquelyNamed(step: FlowStep, original: ElementInfo, originalElements: [ElementInfo],
                                      in fresh: SnapshotResponse) -> ElementInfo? {
        guard let locator = step.locator, locator.label != nil, locator.index == nil, locator.relative?.isEmpty ?? true,
              let before = LocatorResolver.candidates(locator, elements: originalElements, screen: fresh.screen),
              before.count == 1, before[0].ref == original.ref,
              let after = LocatorResolver.candidates(locator, elements: fresh.elements, screen: fresh.screen),
              after.count == 1 else { return nil }
        return after[0]
    }

    /// 同じ鍵の候補から、中身(`content`)が `original` のものだけを残す。
    /// - 元の木の同じ鍵・同じ型の仲間と見分ける文字(`marks`)が無い(同じラベルのボタン・アイコンだけ)・入力欄(中身は変わる)なら絞らない
    /// - 残すのは、見分ける文字を全部持つ候補か、中身が元の一部だけの候補(縁で切れて子が木から落ちた行)
    /// - 無ければ、見分ける文字の一部だけが変わった行(`keepsIdentity`。「5秒前」「未読 3」が変わった行)
    /// - 無ければ、一覧が動いておらず、同じ場所でセレクタの答え(`selected`)の中身だけが変わった形
    private static func sameContent(_ pool: [ElementInfo], original: ElementInfo, wanted: String, originalElements: [ElementInfo],
                                    in fresh: [ElementInfo], selected: ElementInfo?) -> [ElementInfo] {
        guard !TypeReadback.isTextInput(original) else { return pool }
        let own = content(of: original, wanted: wanted, in: originalElements)
        let ownTexts = Set(own.map(\.text))
        // 型を揃える: SwiftUI は識別子を子へ伝えるので、行の中の文字も同じ鍵になる
        let siblings = originalElements.filter {
            $0.ref != original.ref && $0.type == original.type && key(of: $0, in: originalElements) == wanted
        }
        if siblings.isEmpty, pool.filter({ $0.type == original.type }).count <= 1 { return pool }
        let others = siblings.map { ($0, content(of: $0, wanted: wanted, in: originalElements)) }
        let otherTexts = Set(others.flatMap { $0.1.map(\.text) })
        let marks = own.filter { !otherTexts.contains($0.text) }
        guard !marks.isEmpty else { return pool }
        let markTexts = Set(marks.map(\.text))
        let contents = pool.map { ($0, content(of: $0, wanted: wanted, in: fresh)) }
        let kept = contents.filter { _, now in
            let texts = Set(now.map(\.text))
            return markTexts.isSubset(of: texts) || (texts.isSubset(of: ownTexts) && !texts.isDisjoint(with: markTexts))
        }
        if !kept.isEmpty { return kept.map(\.0) }
        let rows = contents.filter { $0.0.type == original.type }
        let partly = rows.filter { row in
            keepsIdentity(row.1, marks: marks, siblings: others.map(\.1), rows: rows.map(\.1))
        }
        if !partly.isEmpty { return partly.map(\.0) }
        guard listStayed(others, original: original, rows: rows) else { return [] }
        return rows.filter { element, now in
            element.ref == selected?.ref
                && sharesLine(original.frame, element.frame) && holdsCentre(original.frame, of: element.frame)
                && !others.contains { $0.1 == now }
        }.map(\.0)
    }

    /// 見分ける文字の一部が残った行を同じ行と言えるか。「題が残り時刻が変わった同じ行」と「時刻だけ同じ別の行」は、その行だけ見ても
    /// 区別できないので、**どちらの位置(`slot`)の文字が前後で残る物か**を仲間の行で比べる: 残った文字の位置の方が、変わった文字の位置より
    /// 仲間の文字を多く残していれば同じ行。同数なら先に書かれた方を行の名前とみなす(`key` の「最初の識別できる子孫」と同じ)。
    /// 残った文字が新しい木の他の行にもあれば行を言えない
    private static func keepsIdentity(_ now: [RowText], marks: [RowText], siblings: [[RowText]], rows: [[RowText]]) -> Bool {
        func rowsHolding(_ entry: RowText, in list: [[RowText]]) -> Int { list.filter { $0.contains(entry) }.count }
        // 仲間の中で1行だけにあった文字だけ数える(どの行にもある「完了」は、行が入れ替わっても残って見える)
        func persistence(_ slot: String) -> Int {
            siblings.joined().filter {
                $0.slot == slot && rowsHolding($0, in: siblings) == 1 && rowsHolding($0, in: rows) == 1
            }.count
        }
        let ranked = marks.enumerated().map { (order: $0.offset, stays: now.contains($0.element), entry: $0.element) }
        let staying = ranked.filter { mark in mark.stays && rows.filter { $0.contains { $0.text == mark.entry.text } }.count == 1 }
        let changed = ranked.filter { !$0.stays }
        guard let firstStaying = staying.first, let firstChanged = changed.first else { return false }
        let stayingScore = staying.map { persistence($0.entry.slot) }.max() ?? 0
        let changedScore = changed.map { persistence($0.entry.slot) }.max() ?? 0
        return stayingScore == changedScore ? firstStaying.order < firstChanged.order : stayingScore > changedScore
    }

    /// 一覧が動いていないか。中身で追える仲間が居ればその全部が元の場所にあること、
    /// 1つも追えなければ(どの行も残り時間だけの一覧)行の枠が前後で全部同じこと
    private static func listStayed(_ others: [(ElementInfo, [RowText])], original: ElementInfo,
                                   rows: [(ElementInfo, [RowText])]) -> Bool {
        let stayed = others.compactMap { sibling, text -> Bool? in
            guard !text.isEmpty, others.filter({ $0.1 == text }).count == 1,
                  let now = rows.first(where: { $0.1 == text }) else { return nil }
            return sharesLine(sibling.frame, now.0.frame)
        }
        if !stayed.isEmpty { return stayed.allSatisfy { $0 } }
        let before = (others.map(\.0.frame) + [original.frame]).sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        let after = rows.map(\.0.frame).sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        return !others.isEmpty && before.count == after.count && zip(before, after).allSatisfy { sharesLine($0, $1) }
    }

    /// 行の中の文字(ラベル・id)1つと、行の中の位置(型ごとの順番)
    private struct RowText: Equatable {
        let slot: String
        let text: String
    }

    /// 要素の中身 = 自分のラベル(子の文字を1つにまとめた行は区切り = Flutter の改行・iOS の ", " で分ける)。
    /// 無ければ子孫のラベルと id(`wanted` は仲間も持つので除く)
    private static func content(of element: ElementInfo, wanted: String, in elements: [ElementInfo]) -> [RowText] {
        if let label = element.label, !label.isEmpty {
            return label.components(separatedBy: "\n").flatMap { $0.components(separatedBy: ", ") }
                .filter { !$0.isEmpty }.enumerated().map { RowText(slot: "part|\($0.offset)", text: "l|\($0.element)") }
        }
        var counts: [String: Int] = [:]
        return LocatorResolver.descendants(of: element, in: elements).flatMap { inner -> [RowText] in
            let order = counts[inner.type, default: 0]
            counts[inner.type] = order + 1
            var texts: [RowText] = []
            if let label = inner.label, !label.isEmpty { texts.append(RowText(slot: "l|\(inner.type)|\(order)", text: "l|\(label)")) }
            if let id = inner.identifier, !id.isEmpty, "id|\(id)" != wanted {
                texts.append(RowText(slot: "id|\(inner.type)|\(order)", text: "id|\(id)"))
            }
            return texts
        }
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
