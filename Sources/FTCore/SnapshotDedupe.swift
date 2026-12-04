// スナップショットに同じ物が2度並ぶのを落とす規則。
//
// iOS の AX ツリーはラッパと実体を両方出すことがある(Simulator 上で実測):
//   - UIKit の Switch が `id=sw_notify 61x28` と `(id 無し) 63x28` の2ノード
//   - UIAlertController の `#btn_dialog_ok` / `#btn_dialog_cancel` が同一 frame で各2つ
//   - キーボードの `#dictation` が2つ
// **Android のブリッジは同じ画面を1つで返す**ので、これは iOS 側だけの見え方の差だった。
//
// 実害は2つ: `.button[n]` の序数が実際の見え方とずれる / 同じ id が複数候補になる。
//
// 判定を FTCore に置くのは**単体テストで固めるため**(Runner は SPM のターゲットではなく、
// BridgeContractTests の指紋しか掛からない)。呼び出し側は
// Runner/FleetestRunnerUITests/BridgeRouter.swift の collect。

public enum SnapshotDedupe {

    /// 同じ位置とみなす許容(pt)。**2**: UIKit の Switch はラッパと実体で幅が 2pt ずれる(実測)。
    /// これ以上広げると、隣接する小さなアイコンどうしが同一視され始める
    public static let frameTolerance: Double = 2.0

    /// `candidate` は、既に採った要素のどれかと**同じ物**か。
    ///
    /// 落としてよい条件は3つとも成り立つときだけ:
    ///   1. 型が同じ(容器と中身 = Other と Button は両方残す)
    ///   2. 位置がほぼ同じ
    ///   3. **情報を足していない**(id・ラベル・value を新しく持たない)
    ///
    /// 3 が要る: 外側が無名で内側が名前を持つ形があり、そこで内側を落とすと**指せなくなる**。
    /// 逆に「外側が名前を持ち内側が無名」は内側を落としてよい(同じ物の別表現)。
    ///
    /// ラベルが違えば別物として残す —— スクロールで同じ矩形へクランプされた行
    /// (`行 09`〜`行 40` が全部 `行 01` の位置に畳まれる形)を**畳んで消さない**ため。
    /// あれは「重複」ではなく「描かれていない残骸」で、扱いは MCP の stackedRefs 側の警告。
    public static func isRedundant(_ candidate: ElementInfo,
                                   alreadyEmitted: [ElementInfo]) -> Bool {
        alreadyEmitted.contains { earlier in
            guard earlier.type == candidate.type,
                  candidate.identifier == nil || candidate.identifier == earlier.identifier,
                  candidate.label == nil || candidate.label == earlier.label,
                  candidate.value == nil || candidate.value == earlier.value,
                  // scrollable を足す candidate は、earlier が id 持ち(= wrapperScrollMerge が
                  // 後で統合する RN のラッパー形)のときだけ残す。匿名どうしの同枠 scroll 双子は
                  // 畳む(広く残すと既存 SUT の序数と間引き枠がずれる)
                  !(candidate.scrollable == true && earlier.scrollable != true
                        && earlier.identifier != nil)
            else { return false }
            return nearlyEqual(earlier.frame, candidate.frame)
        }
    }

    static func nearlyEqual(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= frameTolerance && abs(a.y - b.y) <= frameTolerance
            && abs(a.width - b.width) <= frameTolerance
            && abs(a.height - b.height) <= frameTolerance
    }

    /// RN の ScrollView/FlatList は testID がラッパー(RCTScrollView)に付き、実際にスクロールする
    /// 内側ノードは別要素として出る(実測、iOS xcuitest/in-app 双方)。
    /// id 付き非スクロール要素(A)と、**直後に続く**同じ frame の匿名スクロール要素(B)を1つに畳む。
    /// 隣接(pre-order で B が A の次)を条件にするのは、離れた位置の同枠一致
    /// (全画面 ScrollView に同寸の id 付きオーバーレイが重なる等)を誤結合しないため。
    /// RN のラッパー分離は常にこの隣接形で出る(実測)。
    public static func wrapperScrollMerge(_ elements: [ElementInfo]) -> [ElementInfo] {
        var result = elements
        var indicesToRemove = Set<Int>()
        for aIndex in result.indices.dropLast() {
            let a = result[aIndex]
            guard a.identifier != nil, a.scrollable != true else { continue }
            let bIndex = result.index(after: aIndex)
            guard !indicesToRemove.contains(bIndex) else { continue }
            let b = result[bIndex]
            guard b.identifier == nil, b.label == nil, b.value == nil,
                  b.scrollable == true, nearlyEqual(a.frame, b.frame) else { continue }
            result[aIndex].scrollable = true
            // スクロールの申告は中身(b)のもの。写さないと包みの広さ・向きが消え、軸の判定(ScrollFrameResolution)と
            // 見切れの案内(ScrollOffHint)が RN の in-app の木で材料なしになる(OI-448: CLI の生の木には広さがあった)
            if result[aIndex].scrollExtent == nil { result[aIndex].scrollExtent = b.scrollExtent }
            if result[aIndex].scrollActions == nil { result[aIndex].scrollActions = b.scrollActions }
            if result[aIndex].type == "other" && b.type != "other" {
                result[aIndex].type = b.type
            }
            indicesToRemove.insert(bIndex)
        }
        // b の中身は a の子へ付け替える: b が a の子なら1段・兄弟(a は葉)なら0段下げる。a の方が深い(b が a の子でも兄弟でもない)
        // ときは b の親へ(1段)。a は id を持つので外されない = 添字は b - 1
        return removing(Dictionary(uniqueKeysWithValues: indicesToRemove.map { bIndex in
            let aKept = result[result.index(before: bIndex)].keptDepth, bKept = result[bIndex].keptDepth
            guard let aKept, let bKept, bKept >= aKept else { return (bIndex, 1) }
            return (bIndex, bKept - aKept)
        }), from: result)
    }

    /// 要素を外し、外した要素の部分木(直後から keptDepth が外した要素以下になるまで)の keptDepth を `lowering[i]` 段下げる
    /// (外した要素の子は外した要素の親へ付く = 1)。下げないと keptDepth で親を引く `LocatorResolver.keptAncestors` が
    /// 整合の崩れで諦め、覆いの持ち上げ・帯の祖先が材料なしになる。**ホストがブリッジの木から要素を外すときは必ずここを通す**
    /// (`SnapshotKeptDepthRemovalTests` はドライバの1行の間引き `.elements = ….filter` だけを走査で落とす = 網羅ではない)。段数の差は外した要素の値で測る = 添字の昇順に処理し、
    /// 先に外した要素の部分木で下がった値のまま比べる(入れ子で外しても整合する)
    public static func removing(_ lowering: [Int: Int], from elements: [ElementInfo]) -> [ElementInfo] {
        guard !lowering.isEmpty else { return elements }
        var result = elements
        for (index, delta) in lowering.sorted(by: { $0.key < $1.key }) where delta > 0 {
            guard let removedKept = result[index].keptDepth else { continue }
            var j = result.index(after: index)
            while j < result.endIndex, let d = result[j].keptDepth, d > removedKept {
                result[j].keptDepth = d - delta
                j = result.index(after: j)
            }
        }
        return result.enumerated().compactMap { lowering[$0.offset] == nil ? $0.element : nil }
    }

    /// `isRedundant` の重複を畳む(先に出した要素と同じ物を外す)。外した重複の子は、直前に残した同じ深さの片割れ(兄弟の形)が
    /// あればその子へ(0段)、無ければ重複の親へ(1段)付ける(`wrapperScrollMerge` の兄弟の形と同じ = 片割れを容器として残す)
    public static func droppingRedundantTwins(_ elements: [ElementInfo]) -> [ElementInfo] {
        var emitted: [ElementInfo] = []
        var lowering: [Int: Int] = [:]
        for (index, element) in elements.enumerated() {
            guard isRedundant(element, alreadyEmitted: emitted) else { emitted.append(element); continue }
            let prev = index - 1
            let siblingTwin = prev >= 0 && lowering[prev] == nil && element.keptDepth != nil
                && elements[prev].keptDepth == element.keptDepth && isRedundant(element, alreadyEmitted: [elements[prev]])
            lowering[index] = siblingTwin ? 0 : 1
        }
        return removing(lowering, from: elements)
    }

    /// RN(Android)の Pressable は accessible でも子の Text が別ノードで出て、button と同ラベルの
    /// staticText が並ぶ(実測。ブリッジは a11y 非重要ビューも採るためアプリ側では隠せない)。
    /// 素のラベルセレクタが曖昧になり `.staticText[n]` の序数も水増しされるので、
    /// **直前の button に frame ごと内包される同ラベル・無 id の staticText** を落とす。
    /// View/XML の Button はテキスト内蔵(子ノード無し)・Compose は単一ノードなので既存 SUT では発火しない。
    public static func dropLabelTwinsInsideButtons(_ elements: [ElementInfo]) -> [ElementInfo] {
        var buttons: [ElementInfo] = []
        var lowering: [Int: Int] = [:]
        for (index, element) in elements.enumerated() {
            if element.type == "button" || element.type == "Button" {
                buttons.append(element)
                continue
            }
            guard element.type == "staticText" || element.type == "StaticText",
                  element.identifier == nil, let label = element.label
            else { continue }
            if buttons.contains(where: { b in b.label == label && contains(b.frame, element.frame) }) { lowering[index] = 1 }
        }
        return removing(lowering, from: elements)
    }

    private static func contains(_ outer: FTRect, _ inner: FTRect) -> Bool {
        inner.x >= outer.x - frameTolerance && inner.y >= outer.y - frameTolerance
            && inner.x + inner.width <= outer.x + outer.width + frameTolerance
            && inner.y + inner.height <= outer.y + outer.height + frameTolerance
    }
}
