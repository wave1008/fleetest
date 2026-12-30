// Android の Flutter のアプリ(debug / profile)の VM サービスから取った「塗り順」(DR-235)。
// 同期相手: AndroidRunner/src/com/example/ftbridge/FlutterSemanticsOrder.java(POST /semanticsorder)。
// **使うのは名指しの出口(`OccluderNaming`)・合否を変えない注記・撃つ前の断り(DR-262 の `semanticsConfirmedCover`)と、
// 打った文字が欄に入ったかの確かめ(DR-315 の `FlutterUntakenText`。塗り順でなく欄の値を読む)だけ**。
// 共有の幾何(`PaintOrder` ほか DR-230 の列挙)には使わない。覆いを外す判定(同じ段落の片)を変えると DR-262 の断り(= 合否)も変わる
// BridgeDTO.swift に置かない: あちらは iOS のブリッジの入力(`BridgeSourceSet`)で、触ると iOS の版まで上がる

import Foundation

/// POST /semanticsorder の答え(Android ブリッジだけ)。答えられないときは `reason` だけが来る(`dump` / `nodes` は省く)
public struct SemanticsOrderResponse: Codable, Sendable, Equatable {
    public struct Node: Codable, Sendable, Equatable {
        public let ref: Int
        /// 仮想ビューの id = Flutter の `SemanticsNode.id`(flutter.jar の AccessibilityBridge が同じ番号を使う)
        public let semanticsId: Int
        /// ブリッジがその木で控えた要素の中心(px)。ホストの木と同じ木かを確かめる材料
        public let cx: Double
        public let cy: Double
        public init(ref: Int, semanticsId: Int, cx: Double, cy: Double) {
            self.ref = ref; self.semanticsId = semanticsId; self.cx = cx; self.cy = cy
        }
    }
    /// `ext.flutter.debugDumpSemanticsTreeInInverseHitTestOrder` の文字列
    public let dump: String?
    public let nodes: [Node]?
    /// 答えられない理由(語彙はブリッジ側に固定: no-snapshot / no-virtual-nodes / multiple-hosts / no-pid / no-vm-service /
    /// dump-failed / timeout / empty-dump)
    public let reason: String?
    /// `dump-failed` の失敗した段と例外(足跡だけが使う。判定に使わない)
    public let detail: String?
    public init(dump: String?, nodes: [Node]?, reason: String?, detail: String? = nil) {
        self.dump = dump; self.nodes = nodes; self.reason = reason; self.detail = detail
    }
}

public enum FlutterSemanticsDump {
    /// semanticsId → 現れた順の番号。ダンプは前順(親 → 子・兄弟は奥 → 手前 = semantics.dart の `_childrenInHitTestOrder` の逆)
    /// なので、**後に現れたほど手前**(兄弟の部分木は丸ごと前後し、子は親より後)。同じ id が2回現れたら最初の番号
    public static func ranks(dump: String) -> [Int: Int] {
        var out: [Int: Int] = [:]
        var order = 0
        for line in dump.split(separator: "\n", omittingEmptySubsequences: true) {
            // 行頭の罫線(空白・│├└─)の後に `SemanticsNode#<id>` が来る行だけがノード。他の行は属性
            let body = line.drop(while: { $0 == " " || $0 == "│" || $0 == "├" || $0 == "└" || $0 == "─" })
            guard body.hasPrefix("SemanticsNode#") else { continue }
            let digits = body.dropFirst("SemanticsNode#".count).prefix(while: { $0.isASCII && $0.isNumber })
            guard let id = Int(digits) else { continue }
            if out[id] == nil { out[id] = order }
            order += 1
        }
        return out
    }
}

extension FlutterSemanticsDump {
    /// semanticsId → 親の id。**同じ段落の文字の片**と言える葉だけ。Flutter の RenderParagraph が文中の片(テキストとリンク)の
    /// 子ノードに付ける形を丸ごと要る(paragraph.dart。片に分けるのは認識器のある span があるときだけ): 親は枠の行しか持たず
    /// (ラベル・操作・旗・identifier が無い)、子は2つ以上で全部が葉・名前の無い `OrdinalSortKey(order: n)` を 0 から欠けずに持ち・
    /// ラベルと文字の向きを持ち・他の欄は持たず・操作は tap(isLink 付き)/ longPress・旗は isLink だけ、かつ操作を持つ片(認識器の span)が1つ以上。
    /// 同じ親の片の組は、折り返した片の外接矩形がリンクの中心を含んでも覆いではない。
    /// 名前の無い鍵だけでは決めない(アプリの `Semantics(sortKey: OrdinalSortKey(0))` も、ダイアログの幕の "Dismiss" も名前が無い)。
    /// 実測(E2EY-Flutter・E2EX-Flutter の Android の debug): 文中リンクの画面は3段落の片がちょうどこの形、半分のシート・FAB・
    /// 隠れるバー・ダイアログのダンプ(手前の正解を絵で確かめた組)には1つも無い
    public static func textRunParents(dump: String) -> [Int: Int] { textRuns(dump: dump).parents }

    /// `textRunParents` と、段落(親の id)ごとの片の数(片を全部ホストの木と対応づけたかを数える側が使う)と、片の枠の高さ
    /// (ダンプの `Rect.fromLTRB` = 親の座標の論理px。ホストの枠と違い容器や画面の縁で切られない)。
    /// 同じ id が2回現れたら最初のノードの意味(`ranks` と同じ)なので、2回目以降の出現を片に持つ段落は丸ごと載せない(片の列挙が欠ける)
    static func textRuns(dump: String) -> (parents: [Int: Int], pieceCount: [Int: Int], heights: [Int: Double]) {
        // id が読めないノード行も -1 の場所取りとして積む(属性と子を前のノードへ付け替えない)
        struct Node { let id: Int; let depth: Int; var attrs: [String] = []; var children: [Int] = [] }
        var nodes: [Node] = []
        var stack: [Int] = []  // 祖先の添字(前順なので、自分より浅い最後のノードが親)
        for line in dump.split(separator: "\n", omittingEmptySubsequences: true) {
            let depth = line.prefix(while: { $0 == " " || $0 == "│" || $0 == "├" || $0 == "└" || $0 == "─" }).count
            let body = line.dropFirst(depth)
            if body.hasPrefix("SemanticsNode#") {
                let id = Int(body.dropFirst("SemanticsNode#".count).prefix(while: { $0.isASCII && $0.isNumber })) ?? -1
                while let last = stack.last, nodes[last].depth >= depth { stack.removeLast() }
                nodes.append(Node(id: id, depth: depth))
                if let parent = stack.last { nodes[parent].children.append(nodes.count - 1) }
                stack.append(nodes.count - 1)
            } else if !nodes.isEmpty {
                let text = body.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { nodes[nodes.count - 1].attrs.append(text) }
            }
        }
        func values(_ i: Int, _ prefix: String) -> Set<Substring>? {
            nodes[i].attrs.first { $0.hasPrefix(prefix) }.map {
                Set($0.dropFirst(prefix.count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces)[...] })
            }
        }
        let pieceFields = ["Rect.", "actions: ", "flags: ", "label: ", "textDirection: ", "sortKey: "]
        func isTextPiece(_ i: Int) -> Bool {
            let node = nodes[i]
            guard node.id >= 0, node.children.isEmpty,
                  node.attrs.contains(where: { $0.hasPrefix("label: ") }),
                  node.attrs.contains(where: { $0.hasPrefix("textDirection: ") }),
                  node.attrs.allSatisfy({ attr in pieceFields.contains { attr.hasPrefix($0) } }) else { return false }
            let actions = values(i, "actions: ") ?? [], flags = values(i, "flags: ") ?? []
            // RenderParagraph は tap の認識器の片に必ず isLink を立てる = isLink の無い tap はアプリの onTap(段落の片ではない)
            return actions.isSubset(of: ["tap", "longPress"]) && flags.isSubset(of: ["isLink"])
                && (!actions.contains("tap") || flags.contains("isLink"))
        }
        var out: [Int: Int] = [:]
        var pieceCount: [Int: Int] = [:]
        var heights: [Int: Double] = [:]
        var first: [Int: Int] = [:]  // id → 最初に現れた添字
        for i in nodes.indices where first[nodes[i].id] == nil { first[nodes[i].id] = i }
        for parent in nodes.indices {
            let kids = nodes[parent].children
            guard kids.count >= 2, nodes[parent].id >= 0, nodes[parent].attrs.allSatisfy({ $0.hasPrefix("Rect.") }),
                  kids.allSatisfy(isTextPiece), kids.contains(where: { values($0, "actions: ") != nil }) else { continue }
            let orders = kids.compactMap { kid in nodes[kid].attrs.lazy.compactMap(unnamedOrdinalOrder).first }
            guard orders.count == kids.count, orders.sorted() == (0..<kids.count).map(Double.init),
                  first[nodes[parent].id] == parent, kids.allSatisfy({ first[nodes[$0].id] == $0 }) else { continue }
            for kid in kids {
                out[nodes[kid].id] = nodes[parent].id
                if let h = nodes[kid].attrs.lazy.compactMap(rectHeight).first { heights[nodes[kid].id] = h }
            }
            pieceCount[nodes[parent].id] = kids.count
        }
        return (out, pieceCount, heights)
    }

    /// `Rect.fromLTRB(l, t, r, b)` の高さ(b − t)。他の形は nil
    static func rectHeight(_ line: String) -> Double? {
        let prefix = "Rect.fromLTRB("
        guard line.hasPrefix(prefix), let close = line.firstIndex(of: ")") else { return nil }
        let values = line[line.index(line.startIndex, offsetBy: prefix.count)..<close].split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard values.count == 4, values[3] > values[1] else { return nil }
        return values[3] - values[1]
    }

    /// `sortKey: OrdinalSortKey#<hash>(order: <数>)`(名前が無い形)の順番。他の形は nil
    static func unnamedOrdinalOrder(_ line: String) -> Double? {
        let prefix = "sortKey: OrdinalSortKey#"
        guard line.hasPrefix(prefix) else { return nil }
        let rest = line.dropFirst(prefix.count).drop(while: { $0.isHexDigit })
        guard rest.hasPrefix("(order: "), rest.hasSuffix(")") else { return nil }
        return Double(rest.dropFirst("(order: ".count).dropLast())
    }

    /// ダンプのどこかのノードが、ダイアログの役割(`role: dialog` / `role: alertDialog` = Flutter の `SemanticsRole`)を申告しているか。
    /// フレームワーク自身の申告だけを見る(ラベル「Dismiss」・全面の押せる幕・型の形からは決めない)。
    /// 実測(E2EY-Flutter の Android・戻るの横取りの破棄の確認): ダイアログの間のダンプは幕・`role: alertDialog`・ダイアログの中身だけで、
    /// 裏の画面のノードは1つも無い
    public static func presentsDialog(dump: String) -> Bool {
        dump.split(separator: "\n").contains { line in
            let body = line.drop(while: { $0 == " " || $0 == "│" || $0 == "├" || $0 == "└" || $0 == "─" })
            return body == "role: dialog" || body == "role: alertDialog"
        }
    }
}

/// ref → 塗り順の番号(大きいほど手前)。作るのは `make` だけ
public struct PaintRankAnswer: Sendable, Equatable {
    public let ranks: [Int: Int]
    /// ref → 同じ段落の文字の片の親(`FlutterSemanticsDump.textRunParents`)。載るのはその形の葉だけ
    let textRunParents: [Int: Int]
    /// 片を全部ホストの木の ref と対応づけた段落(親の id)。ここに載る段落は、載っていない要素が別の段落だと言える
    let completeTextRuns: Set<Int>
    /// ref → 段落の片の枠の高さ(ダンプの Rect = 切られない)。1行の高さは比べる2つ以外の片の最小で決める(`coverIsWrappedTextOfSameRun`)
    let textRunHeights: [Int: Double]
    /// ref → 段落の片の semanticsId。同じ片が2つの ref で来たとき、比べる2つの「他の片」から同じ片を除くため
    let textRunIds: [Int: Int]

    /// 中心の照合の許し(px)。ブリッジは `Rect.exactCenterX/Y`、ホストの枠は同じ Rect の x/y/width/height なので一致するはず。
    /// 1px は丸めの差だけを吸う幅(超えたら別の木 = 答えを捨てる)
    static let centreTolerance = 1.0

    /// 答えが無い・答えの木がホストの木と違う(どれか1つでも中心が合わない・ref が木に無い)ときは nil。ダンプに無い id の ref は載せない
    public static func make(response: SemanticsOrderResponse?, elements: [ElementInfo]) -> PaintRankAnswer? {
        guard let response, let dump = response.dump, let nodes = response.nodes, !nodes.isEmpty else { return nil }
        let byRef = Dictionary(elements.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        let order = FlutterSemanticsDump.ranks(dump: dump)
        guard !order.isEmpty else { return nil }
        let runs = FlutterSemanticsDump.textRuns(dump: dump)
        var ranks: [Int: Int] = [:]
        var runParents: [Int: Int] = [:]
        for node in nodes {
            guard let element = byRef[node.ref],
                  abs(element.frame.centerX - node.cx) <= centreTolerance,
                  abs(element.frame.centerY - node.cy) <= centreTolerance else { return nil }
            if let rank = order[node.semanticsId] { ranks[node.ref] = rank }
            if let parent = runs.parents[node.semanticsId] { runParents[node.ref] = parent }
        }
        // 対応づけた片は semanticsId の集合で数える(同じ id が2つの ref で来ても1つ)
        var matched: [Int: Set<Int>] = [:]
        var heights: [Int: Double] = [:]
        var ids: [Int: Int] = [:]
        for node in nodes {
            guard let parent = runs.parents[node.semanticsId], byRef[node.ref] != nil else { continue }
            matched[parent, default: []].insert(node.semanticsId)
            ids[node.ref] = node.semanticsId
            if let h = runs.heights[node.semanticsId] { heights[node.ref] = h }
        }
        let complete = Set(matched.filter { runs.pieceCount[$0.key] == $0.value.count }.keys)
        return ranks.isEmpty ? nil : PaintRankAnswer(ranks: ranks, textRunParents: runParents, completeTextRuns: complete,
                                                     textRunHeights: heights, textRunIds: ids)
    }

    init(ranks: [Int: Int], textRunParents: [Int: Int] = [:], completeTextRuns: Set<Int> = [], textRunHeights: [Int: Double] = [:],
         textRunIds: [Int: Int] = [:]) {
        self.ranks = ranks; self.textRunParents = textRunParents; self.completeTextRuns = completeTextRuns
        self.textRunHeights = textRunHeights; self.textRunIds = textRunIds
    }

    /// cover が target と同じ段落の片で、折り返した片(枠の高さが target の `TapTargetGeometry.wrappedTextHeightRatio` 倍以上 = 2行の外接矩形)か。
    /// 高さはダンプの片の枠(ホストの枠は容器の縁で切られ、切られた2行の片が1行に見える)。
    /// 段落は字の位置で当たりを決める(RenderParagraph の hitTest)ので、1行の target の中心は target 自身の字の上 =
    /// 外接矩形が中心を含んでも覆いではない(リンクでも同じ)。target が1行かは、同じ段落の**他の**片(target と cover を除く)の
    /// 高さの最小 = 1行の高さと比べる(target 自身を入れると必ず1行に見える)。他の片が無い・target も折り返している
    /// (中心は行の境目 = 別の片の字に落ちうる)・どちらかの形が答えに無いときは false。
    /// **限界**: 他の片が全部折り返す段落では最小が2行の高さになり、2行の target を1行と読む(4行以上の覆いのときだけ外れる)。
    /// 1行の高さの材料は木にもダンプにも無い(片の枠は字の外接矩形だけ)ので埋めない。2つの片だけの段落は外さない(名指し+折り返しの添え書き)
    public func coverIsWrappedTextOfSameRun(_ cover: ElementInfo, of target: ElementInfo) -> Bool {
        guard cover.ref != target.ref, let pc = textRunParents[cover.ref], let pt = textRunParents[target.ref], pc == pt,
              let targetHeight = textRunHeights[target.ref], let coverHeight = textRunHeights[cover.ref] else { return false }
        // 他の片は ref でなく片(semanticsId)で除く: 対象と同じ片が別の ref で来ても対象自身の高さを1行に数えない
        let excluded: Set<Int> = [textRunIds[cover.ref] ?? -1, textRunIds[target.ref] ?? -1]
        let others = textRunParents.filter {
            $0.value == pt && $0.key != cover.ref && $0.key != target.ref && !excluded.contains(textRunIds[$0.key] ?? -2)
        }.keys
        guard let line = others.compactMap({ textRunHeights[$0] }).min() else { return false }
        let ratio = TapTargetGeometry.wrappedTextHeightRatio
        return targetHeight < line * ratio && coverHeight >= targetHeight * ratio
    }

    /// a と b が別々の段落だと答えで決まっているか。両方が段落の片なら親で比べ、片方だけなら、その段落の片を全部ホストの木と
    /// 対応づけたとき(`completeTextRuns`)だけ「もう片方は別の段落」と言う
    public func answeredDifferentTextRuns(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        switch (textRunParents[a.ref], textRunParents[b.ref]) {
        case let (pa?, pb?): return pa != pb
        case let (p?, nil), let (nil, p?): return completeTextRuns.contains(p)
        case (nil, nil): return false
        }
    }

    /// 同じ段落の文字の片どうしか
    func sameTextRun(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        guard let pa = textRunParents[a.ref], let pb = textRunParents[b.ref] else { return false }
        return pa == pb
    }

    /// a が b より手前か。どちらかの番号が無ければ nil
    public func inFront(_ a: ElementInfo, of b: ElementInfo) -> Bool? {
        guard let ra = ranks[a.ref], let rb = ranks[b.ref], ra != rb else { return nil }
        return ra > rb
    }
}
