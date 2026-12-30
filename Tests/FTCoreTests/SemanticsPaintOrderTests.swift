import XCTest
@testable import FTCore

/// Flutter の VM サービスの塗り順(DR-235)。固定データは段0で Emulator(E2EY-Flutter / E2EX-Flutter の debug APK)から
/// 同じ画面で撮ったダンプと木(`Tests/Fixtures/FlutterSemanticsOrder/`)。手前の正解は同時に撮った絵で確かめたもの
final class SemanticsPaintOrderTests: XCTestCase {

    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/FlutterSemanticsOrder")

    private func load(_ name: String) throws -> (dump: String, snapshot: SnapshotResponse) {
        let dump = try String(contentsOf: Self.fixtures.appendingPathComponent("\(name)-dump.txt"), encoding: .utf8)
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("\(name)-snap.json"))
        return (dump, try JSONDecoder().decode(SnapshotResponse.self, from: data))
    }

    /// 固定データの木には仮想 id が無い(段0のブリッジは出していない)ので、ブリッジの答えを identifier から組み立てる。
    /// merged up のノードは束ねた側(a11y に出るのはそちら)の id。identifier の無い要素・2つ以上に当たる identifier は載せない
    private func response(_ dump: String, _ snapshot: SnapshotResponse) -> SemanticsOrderResponse {
        struct Node { let id: Int; let depth: Int; var parent: Int?; var mergedUp = false; var identifier: String? }
        var nodes: [Int: Node] = [:]
        var stack: [Node] = []
        var current: Int?
        for line in dump.split(separator: "\n") {
            let prefixLength = line.prefix(while: { " │├└─".contains($0) }).count
            let body = line.dropFirst(prefixLength)
            if body.hasPrefix("SemanticsNode#"), let id = Int(body.dropFirst(14).prefix(while: \.isNumber)) {
                while let top = stack.last, top.depth >= prefixLength { stack.removeLast() }
                let node = Node(id: id, depth: prefixLength, parent: stack.last?.id)
                nodes[id] = node; stack.append(node); current = id
            } else if let c = current {
                let text = body.trimmingCharacters(in: .whitespaces)
                if text.hasPrefix("merged up") { nodes[c]?.mergedUp = true }
                if text.hasPrefix("identifier: \"") { nodes[c]?.identifier = String(text.dropFirst(13).dropLast()) }
            }
        }
        func head(_ id: Int) -> Int {
            var n = nodes[id]!
            while n.mergedUp, let p = n.parent { n = nodes[p]! }
            return n.id
        }
        var heads: [String: Set<Int>] = [:]
        for n in nodes.values { if let i = n.identifier { heads[i, default: []].insert(head(n.id)) } }
        let out = snapshot.elements.compactMap { e -> SemanticsOrderResponse.Node? in
            guard let i = e.identifier, let h = heads[i], h.count == 1 else { return nil }
            return .init(ref: e.ref, semanticsId: h.first!, cx: e.frame.centerX, cy: e.frame.centerY)
        }
        return SemanticsOrderResponse(dump: dump, nodes: out, reason: nil)
    }

    private func element(_ id: String, in snapshot: SnapshotResponse) throws -> ElementInfo {
        let hits = snapshot.elements.filter { $0.identifier == id }
        XCTAssertEqual(hits.count, 1, id)
        return try XCTUnwrap(hits.first)
    }

    /// (手前, 奥) の組。どれも木の z は逆を言う(だから DR-230 は名指しを止めた)
    private static let truth: [String: [(front: String, back: String)]] = [
        "half": [("queue_row_02", "row_main_10"), ("list_queue", "row_main_06")],
        "fab": [("fab_add", "row_f_08"), ("fab_add", "row_f_09"), ("fab_extended", "row_f_10"), ("bar_action_search", "row_f_10")],
        "hide": [("bar_bottom_hiding", "row_h_12"), ("fab_hiding", "row_h_10"), ("btn_bottom_a", "row_h_12")],
    ]

    func testAnswersMatchWhatWasDrawnOnAllThreeScreens() throws {
        var treeZDisagrees = 0
        for (name, pairs) in Self.truth {
            let (dump, snapshot) = try load(name)
            let answer = try XCTUnwrap(PaintRankAnswer.make(response: response(dump, snapshot), elements: snapshot.elements), name)
            for pair in pairs {
                let front = try element(pair.front, in: snapshot), back = try element(pair.back, in: snapshot)
                XCTAssertEqual(answer.inFront(front, of: back), true, "\(name): \(pair.front) は \(pair.back) より手前")
                XCTAssertEqual(answer.inFront(back, of: front), false, "\(name): 逆向き")
                if let fz = front.z, let bz = back.z, fz < bz { treeZDisagrees += 1 }
            }
        }
        XCTAssertGreaterThanOrEqual(treeZDisagrees, 5, "前提: 木の z はこの組の多くで描画と逆")
    }

    func testRanksFollowFirstAppearanceInPreorder() {
        let dump = """
        SemanticsNode#0
         │ Rect.fromLTRB(0.0, 0.0, 10.0, 10.0)
         │
         ├─SemanticsNode#5
         │ └─SemanticsNode#9
         │     identifier: "x"
         └─SemanticsNode#3
        """
        XCTAssertEqual(FlutterSemanticsDump.ranks(dump: dump), [0: 0, 5: 1, 9: 2, 3: 3])
        XCTAssertEqual(FlutterSemanticsDump.ranks(dump: "no nodes here\n"), [:])
    }

    private func el(_ ref: Int, x: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: "b\(ref)", label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: 0, width: 100, height: 100), depth: 0)
    }

    private let tinyDump = "SemanticsNode#0\n ├─SemanticsNode#1\n └─SemanticsNode#2\n"

    func testMakeDropsTheWholeAnswerWhenAnyCentreDisagrees() {
        let a = el(1, x: 0), b = el(2, x: 200)
        let good = SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 1, semanticsId: 1, cx: 50, cy: 50),
                                                                  .init(ref: 2, semanticsId: 2, cx: 250, cy: 50)], reason: nil)
        XCTAssertEqual(PaintRankAnswer.make(response: good, elements: [a, b])?.inFront(b, of: a), true)
        let moved = SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 1, semanticsId: 1, cx: 50, cy: 50),
                                                                   .init(ref: 2, semanticsId: 2, cx: 252, cy: 50)], reason: nil)
        XCTAssertNil(PaintRankAnswer.make(response: moved, elements: [a, b]), "別の木の答えは捨てる")
        let movedDown = SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 1, semanticsId: 1, cx: 50, cy: 50),
                                                                       .init(ref: 2, semanticsId: 2, cx: 250, cy: 51.5)], reason: nil)
        XCTAssertNil(PaintRankAnswer.make(response: movedDown, elements: [a, b]), "縦にずれた答えも捨てる")
        let withinRounding = SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 1, semanticsId: 1, cx: 50.5, cy: 49.5),
                                                                            .init(ref: 2, semanticsId: 2, cx: 250, cy: 50)], reason: nil)
        XCTAssertNotNil(PaintRankAnswer.make(response: withinRounding, elements: [a, b]), "1px 以内は丸めの差")
        let unknownRef = SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 7, semanticsId: 1, cx: 50, cy: 50)], reason: nil)
        XCTAssertNil(PaintRankAnswer.make(response: unknownRef, elements: [a, b]))
        XCTAssertNil(PaintRankAnswer.make(response: SemanticsOrderResponse(dump: nil, nodes: nil, reason: "no-vm-service"),
                                          elements: [a, b]))
        XCTAssertNil(PaintRankAnswer.make(response: nil, elements: [a, b]))
        let notInDump = SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 1, semanticsId: 1, cx: 50, cy: 50),
                                                                       .init(ref: 2, semanticsId: 44, cx: 250, cy: 50)], reason: nil)
        XCTAssertNil(PaintRankAnswer.make(response: notInDump, elements: [a, b])?.inFront(b, of: a), "ダンプに無い id は答えない")
    }

    func testRanksOnlyDecideThePairsTheCurrentRuleRefusesToName() throws {
        let a = el(1, x: 0), b = el(2, x: 200)
        let ranks = try XCTUnwrap(PaintRankAnswer.make(
            response: SemanticsOrderResponse(dump: tinyDump, nodes: [.init(ref: 1, semanticsId: 1, cx: 50, cy: 50),
                                                                     .init(ref: 2, semanticsId: 2, cx: 250, cy: 50)], reason: nil),
            elements: [a, b]))
        let flutter = OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: ranks)
        XCTAssertTrue(flutter.mayName(b, a), "b が手前と答えた = 名指す")
        XCTAssertFalse(flutter.answeredBehind(b, a))
        XCTAssertFalse(flutter.mayName(a, b), "a は奥 = 名指さない")
        XCTAssertTrue(flutter.answeredBehind(a, b))
        XCTAssertFalse(OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: nil).mayName(b, a), "答えが無ければ DR-230 のまま")
        let ios = OccluderNamingContext(isAndroid: false, framework: .flutter, paintRanks: ranks)
        XCTAssertTrue(ios.mayName(a, b), "今の規則が名指す組は答えで変えない")
        XCTAssertFalse(ios.answeredBehind(a, b))
    }

    /// 3画面の全要素で: 答えが無いと名指しを抑える組は、答えがあれば「覆いが手前」なら名指し、「奥」なら疑いごと外す。
    /// 答えで決まらない組(対応の無い要素)は DR-230 のまま抑える
    func testAdvisoryFollowsTheAnswerForEverySuppressedPair() throws {
        var named = 0, cleared = 0, kept = 0, keptForOther = 0
        for name in ["half", "fab", "hide"] {
            let (dump, snapshot) = try load(name)
            let answer = try XCTUnwrap(PaintRankAnswer.make(response: response(dump, snapshot), elements: snapshot.elements))
            let base = OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: nil)
            let withAnswer = OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: answer)
            for target in snapshot.elements {
                let before = TapTargetGeometry.advisoryKindResult(for: target, in: snapshot.elements, screen: snapshot.screen, naming: base)
                guard before.namingSuppressed,
                      let over = OcclusionGeometry.overlayCovering(target, in: snapshot.elements, screen: snapshot.screen,
                                                                   paintOrderIsReal: false) else { continue }
                let after = TapTargetGeometry.advisoryKindResult(for: target, in: snapshot.elements, screen: snapshot.screen,
                                                                 naming: withAnswer)
                switch answer.inFront(over, of: target) {
                case true?:
                    guard case .overlayCovering(let o)? = after.kind else { XCTFail("\(name) ref \(target.ref): 名指していない"); continue }
                    XCTAssertEqual(o.ref, over.ref); XCTAssertFalse(after.namingSuppressed); named += 1
                case false?:
                    if case .overlayCovering(let o)? = after.kind, o.ref == over.ref { XCTFail("\(name) ref \(target.ref): 奥の覆いを名指した") }
                    // 同じ点の他の候補に答えの無いものが残れば注意を残す(`reconsideredCover`)。固定データの答えは identifier から組むので、
                    // identifier の無い容器(scrollView)は答えが無い側に入る(実際のブリッジは仮想の要素すべてに答える)
                    let others = OcclusionGeometry.overlayCoverings(target, in: snapshot.elements, screen: snapshot.screen)
                        .filter { $0.ref != over.ref }
                    if others.contains(where: { answer.inFront($0, of: target) == nil }) {
                        XCTAssertTrue(after.namingSuppressed, "\(name) ref \(target.ref): 答えの無い候補が残るのに注意を外した")
                        keptForOther += 1
                    } else {
                        XCTAssertFalse(after.namingSuppressed, "\(name) ref \(target.ref): 奥の覆いの注意が残った")
                        cleared += 1
                    }
                case nil:
                    XCTAssertTrue(after.namingSuppressed); kept += 1
                }
            }
        }
        // 段0の3画面の実数。named = 半分のシートの行が本文の行を覆う7組 / cleared = FAB・下のバーとそのボタン・シートの見出しが
        // 手前の9組のうち、同じ点の他の候補も全部答えのある4組(DR-230 の名指さない注意が外れる組)/ kept = identifier の無い要素(対応が取れない)。採り直したら1件ずつ絵で確かめてから直す
        // keptForOther = 選んだ覆いは奥だが、同じ点の identifier の無い一覧の容器に答えが無い5組(注意を残す)
        XCTAssertEqual([named, cleared, kept, keptForOther],
                       [Self.expectedNamed, Self.expectedCleared, Self.expectedKept, Self.expectedKeptForOther],
                       "named=\(named) cleared=\(cleared) kept=\(kept) keptForOther=\(keptForOther)")
    }

    /// 文中リンク(E2EY-Flutter の A6・Android の debug。ダンプ・木・ブリッジの答えを同じ瞬間に撮った): 折り返した後ろの片の
    /// 外接矩形がリンクの中心を含み、木の順でも塗り順でも「手前」になる。同じ段落の片と答えて覆いの疑いごと外す
    func testWrappedPiecesOfTheSameParagraphAreNotCovers() throws {
        let dump = try String(contentsOf: Self.fixtures.appendingPathComponent("links-dump.txt"), encoding: .utf8)
        let snapshot = try JSONDecoder().decode(SnapshotResponse.self,
                                                from: Data(contentsOf: Self.fixtures.appendingPathComponent("links-snap.json")))
        struct Nodes: Decodable { let nodes: [SemanticsOrderResponse.Node] }
        let nodes = try JSONDecoder().decode(Nodes.self,
                                             from: Data(contentsOf: Self.fixtures.appendingPathComponent("links-nodes.json"))).nodes
        let answer = try XCTUnwrap(PaintRankAnswer.make(response: .init(dump: dump, nodes: nodes, reason: nil), elements: snapshot.elements))
        let base = OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: nil)
        let withAnswer = OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: answer)
        let tail = try XCTUnwrap(snapshot.elements.first { $0.label == "に同意したものとみなされます。" })
        for label in ["プライバシーポリシー", "利用規約"] {
            let link = try XCTUnwrap(snapshot.elements.first { $0.label == label && $0.type == "button" })
            XCTAssertTrue(answer.coverIsWrappedTextOfSameRun(tail, of: link), label)
            XCTAssertEqual(answer.inFront(tail, of: link), true, "前提: 塗り順だけなら後ろの片が手前と答える(注記の原因)")
            let before = TapTargetGeometry.advisoryKindResult(for: link, in: snapshot.elements, screen: snapshot.screen, naming: base)
            XCTAssertTrue(before.namingSuppressed, "前提: 答えが無ければ名指さない注意: \(label)")
            let after = TapTargetGeometry.advisoryKindResult(for: link, in: snapshot.elements, screen: snapshot.screen, naming: withAnswer)
            if case .overlayCovering(let o)? = after.kind { XCTFail("\(label): 同じ段落の片 \(o.label ?? "") を覆いと言った") }
            XCTAssertFalse(after.namingSuppressed, label)
        }
        // 別の段落の片どうしは同じ段落と言わない・同じ段落でも折り返していない片(高さで決める。リンクかは見ない)は覆いのまま
        let alice = try XCTUnwrap(snapshot.elements.first { $0.label == "@alice" })
        XCTAssertFalse(answer.coverIsWrappedTextOfSameRun(tail, of: alice))
        XCTAssertTrue(answer.answeredDifferentTextRuns(tail, alice))
        let terms = try XCTUnwrap(snapshot.elements.first { $0.label == "利用規約" && $0.type == "button" })
        let privacy = try XCTUnwrap(snapshot.elements.first { $0.label == "プライバシーポリシー" && $0.type == "button" })
        XCTAssertFalse(answer.coverIsWrappedTextOfSameRun(privacy, of: terms), "折り返していない片は外さない")
        XCTAssertFalse(answer.answeredDifferentTextRuns(privacy, terms))
        XCTAssertFalse(answer.coverIsWrappedTextOfSameRun(terms, of: tail), "覆いの方が低い")
        // 高さはダンプの片の枠で見る: ホストの枠を(中心を保って)縮めた・伸ばした木でも答えは変わらない(容器の縁で切られた枠に引かれない)
        let resized = snapshot.elements.map { e -> ElementInfo in
            var e = e
            let h: Double? = e.ref == terms.ref ? 40 : e.ref == tail.ref ? 50 : nil
            if let h { e.frame = FTRect(x: e.frame.x, y: e.frame.centerY - h / 2, width: e.frame.width, height: h) }
            return e
        }
        let hostResized = try XCTUnwrap(PaintRankAnswer.make(response: .init(dump: dump, nodes: nodes, reason: nil), elements: resized))
        XCTAssertTrue(hostResized.coverIsWrappedTextOfSameRun(tail, of: terms), "ホストの枠の高さに引かれない")
        // 対象自身が折り返している(他の片の1行 28 の 1.5 倍以上)と外さない: ダンプの「利用規約」を2行(44)・後ろの片を4行(84)にした答え
        let tallDump = dump.replacingOccurrences(of: "Rect.fromLTRB(62.0, -4.0, 124.0, 24.0)", with: "Rect.fromLTRB(62.0, -4.0, 124.0, 40.0)")
            .replacingOccurrences(of: "Rect.fromLTRB(-4.0, -4.0, 389.0, 43.0)", with: "Rect.fromLTRB(-4.0, -4.0, 389.0, 80.0)")
        XCTAssertNotEqual(tallDump, dump, "前提: 書き換えが当たった")
        let tall = try XCTUnwrap(PaintRankAnswer.make(response: .init(dump: tallDump, nodes: nodes, reason: nil), elements: snapshot.elements))
        XCTAssertFalse(tall.coverIsWrappedTextOfSameRun(tail, of: terms), "対象が折り返している = 中心が別の片の字に落ちうる")
        // 段落の片を1つでもホストの木と対応づけられなければ、片方だけ載る組を別の段落と言わない
        let tailNode = try XCTUnwrap(nodes.first { $0.ref == tail.ref })
        let partial = try XCTUnwrap(PaintRankAnswer.make(response: .init(dump: dump, nodes: nodes.filter { $0.ref != tail.ref }, reason: nil),
                                                         elements: snapshot.elements))
        XCTAssertTrue(answer.answeredDifferentTextRuns(alice, terms), "前提: 全部対応づけた段落なら言う")
        XCTAssertFalse(partial.answeredDifferentTextRuns(terms, tail), "後ろの片(semanticsId \(tailNode.semanticsId))が欠けた段落")
        // 同じ semanticsId が2つの ref で来ても1つと数える(後ろの片の代わりに「利用規約」の id が後ろの片の ref に載った答え)
        let termsNode = try XCTUnwrap(nodes.first { $0.ref == terms.ref })
        let doubled = nodes.map { $0.ref == tail.ref ? .init(ref: tail.ref, semanticsId: termsNode.semanticsId, cx: $0.cx, cy: $0.cy) : $0 }
        let twice = try XCTUnwrap(PaintRankAnswer.make(response: .init(dump: dump, nodes: doubled, reason: nil), elements: snapshot.elements))
        XCTAssertTrue(answer.completeTextRuns.contains(65), "前提: 全部対応づけた段落")
        XCTAssertFalse(twice.completeTextRuns.contains(65))
    }

    /// 見直し(`reconsideredCover`)は、順番の答えが無い候補からも同じ段落の折り返した片を拾い直さない
    func testReconsideredCoverSkipsUnrankedWrappedPieceOfTheSameRun() {
        func el(_ ref: Int, _ type: String) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: "t\(ref)", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 30), depth: 1)
        }
        let target = el(1, "button"), behind = el(2, "staticText"), wrapped = el(3, "staticText")
        let ranks = PaintRankAnswer(ranks: [1: 2, 2: 1], textRunParents: [1: 10, 3: 10, 4: 10], completeTextRuns: [10],
                                    textRunHeights: [1: 28, 3: 47, 4: 28])
        let context = OccluderNamingContext(isAndroid: true, framework: .flutter, paintRanks: ranks)
        XCTAssertTrue(context.answeredBehind(behind, target), "前提: 選んだ覆いは奥")
        XCTAssertNil(context.reconsideredCover(behind, target: target, candidates: [behind, wrapped]))
    }

    func testWrappedTextHeightRatioIsPinned() {
        XCTAssertEqual(TapTargetGeometry.wrappedTextHeightRatio, 1.5)
        XCTAssertEqual(FlutterSemanticsDump.rectHeight("Rect.fromLTRB(-4.0, -4.0, 389.0, 43.0)"), 47)
        XCTAssertNil(FlutterSemanticsDump.rectHeight("Rect.fromLTRB(0.0, 10.0, 1.0)"))
    }

    /// 片を全部ホストの木と対応づけた段落だけ、片方だけ載る組を「別の段落」と言う
    func testDifferentRunsNeedTheWholeParagraphMatched() {
        func el(_ ref: Int, height: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "staticText", identifier: nil, label: "t", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: height), depth: 1)
        }
        let piece = el(1, height: 20), other = el(2, height: 40)
        XCTAssertTrue(PaintRankAnswer(ranks: [:], textRunParents: [1: 10], completeTextRuns: [10]).answeredDifferentTextRuns(piece, other))
        XCTAssertFalse(PaintRankAnswer(ranks: [:], textRunParents: [1: 10]).answeredDifferentTextRuns(piece, other), "対応づけが欠けた段落")
        XCTAssertFalse(PaintRankAnswer(ranks: [:]).answeredDifferentTextRuns(piece, other))
        // 同じ段落: 折り返した(2行の)片が1行の片を覆うのは外す・逆は外さない
        let same = PaintRankAnswer(ranks: [:], textRunParents: [1: 10, 2: 10, 3: 10, 4: 10], completeTextRuns: [10],
                                   textRunHeights: [1: 20, 2: 40, 3: 80, 4: 20])
        XCTAssertTrue(same.coverIsWrappedTextOfSameRun(other, of: piece))
        let pair = PaintRankAnswer(ranks: [:], textRunParents: [1: 10, 2: 10], completeTextRuns: [10], textRunHeights: [1: 20, 2: 40])
        XCTAssertFalse(pair.coverIsWrappedTextOfSameRun(other, of: piece), "他の片が無い = 1行の高さが分からない")
        // 対象(2行 = 47)と同じ片が別の ref(5)で来ても、それを1行の高さに数えない
        let twoLine = el(1, height: 47), cover = el(3, height: 84)
        let dup = PaintRankAnswer(ranks: [:], textRunParents: [1: 10, 3: 10, 5: 10], completeTextRuns: [10],
                                  textRunHeights: [1: 47, 3: 84, 5: 47], textRunIds: [1: 101, 3: 103, 5: 101])
        XCTAssertFalse(dup.coverIsWrappedTextOfSameRun(cover, of: twoLine), "他の片は対象自身の別の ref だけ")
        XCTAssertFalse(same.coverIsWrappedTextOfSameRun(piece, of: other))
        XCTAssertFalse(same.answeredDifferentTextRuns(piece, other))
        // 対象自身が2行(行の境目に中心)なら、4行の片でも外さない
        XCTAssertFalse(same.coverIsWrappedTextOfSameRun(el(3, height: 80), of: other), "対象が折り返している")
    }

    /// 段落の片の形を丸ごと要る(名前の無い鍵だけでは決めない)。手前の正解を絵で確かめた4画面には1つも無い
    func testTextRunParentsNeedTheWholeParagraphShape() throws {
        for name in ["half", "fab", "hide"] {
            XCTAssertTrue(FlutterSemanticsDump.textRunParents(dump: try load(name).dump).isEmpty, name)
        }
        let dialog = try String(contentsOf: Self.fixtures.appendingPathComponent("dialog-dump.txt"), encoding: .utf8)
        XCTAssertTrue(FlutterSemanticsDump.textRunParents(dump: dialog).isEmpty, "幕の Dismiss(名前の無い鍵)は段落ではない")
        func paragraph(_ kids: [String], parent: String = "") -> String {
            "SemanticsNode#1\n └─SemanticsNode#2\n" + parent + kids.enumerated().map { i, k in
                "   ├─SemanticsNode#\(10 + i)\n" + k
            }.joined()
        }
        let text = { (order: Int) in "   │   label: \"t\"\n   │   textDirection: ltr\n   │   sortKey: OrdinalSortKey#a\(order)(order: \(order).0)\n" }
        let link = { (order: Int) in "   │   actions: tap\n   │   flags: isLink\n" + text(order) }
        let runs = { (kids: [String], parent: String) in FlutterSemanticsDump.textRunParents(dump: paragraph(kids, parent: parent)) }
        let run = { (kids: [String]) in runs(kids, "") }
        XCTAssertEqual(run([text(0), link(1), text(2)]), [10: 2, 11: 2, 12: 2])
        let longPress = "   │   actions: longPress\n" + text(1)
        XCTAssertEqual(run([text(0), longPress]), [10: 2, 11: 2], "長押しの span も認識器の片")
        let onTap = "   │   actions: tap\n" + text(1)
        XCTAssertTrue(run([text(0), onTap]).isEmpty, "isLink の無い tap はアプリの onTap(段落の片ではない)")
        let button = "   │   actions: tap\n   │   flags: isButton\n" + text(1)
        XCTAssertTrue(run([text(0), button]).isEmpty, "ボタン(アプリの鍵)は片ではない")
        XCTAssertTrue(run([text(0), text(1)]).isEmpty, "認識器の span が無い(アプリが鍵を付けた文字の並び)")
        let identified = "   │   identifier: \"x\"\n" + text(1)
        XCTAssertTrue(run([link(0), identified]).isEmpty, "片が持たない欄がある")
        XCTAssertTrue(run([link(0), text(2)]).isEmpty, "順番が欠ける")
        XCTAssertTrue(run([link(0)]).isEmpty, "片が1つ")
        let named = "   │   label: \"t\"\n   │   textDirection: ltr\n   │   sortKey: OrdinalSortKey#b(name: \"x\", order: 1.0)\n"
        XCTAssertTrue(run([link(0), named]).isEmpty, "名前付きの鍵")
        XCTAssertTrue(runs([link(0), text(1)], "   │ label: \"p\"\n").isEmpty, "親がラベルを持つ")
        XCTAssertTrue(runs([link(0), text(1)], "   │ flags: scopesRoute\n").isEmpty, "親が旗を持つ(画面の根)")
        XCTAssertTrue(runs([link(0), text(1)], "   │ identifier: \"p\"\n").isEmpty, "親が identifier を持つ")
        // 葉でない子(下に子を持つ)は片ではない
        XCTAssertTrue(run([link(0), text(1) + "   │   └─SemanticsNode#99\n"]).isEmpty, "葉でない")
        // id の読めないノード行は場所取り: その行の操作を前の片へ付けず、その行自身は片にならない
        let garbled = "SemanticsNode#1\n └─SemanticsNode#2\n   ├─SemanticsNode#10\n" + link(0) + "   ├─SemanticsNode#11\n" + text(1)
            + "   └─SemanticsNode#zz\n     actions: scrollUp\n"
        XCTAssertTrue(FlutterSemanticsDump.textRunParents(dump: garbled).isEmpty, "読めない子があれば段落と言わない")
        let garbledSibling = "SemanticsNode#1\n ├─SemanticsNode#2\n │ ├─SemanticsNode#10\n" + link(0) + " │ └─SemanticsNode#11\n" + text(1)
            + " └─SemanticsNode#zz\n   actions: scrollUp\n"
        XCTAssertEqual(FlutterSemanticsDump.textRunParents(dump: garbledSibling), [10: 2, 11: 2], "読めない兄弟の属性を片へ付けない")
        XCTAssertEqual(FlutterSemanticsDump.textRuns(dump: paragraph([text(0), link(1), text(2)])).pieceCount, [2: 3])
        // 2回現れた id は最初のノード(`ranks` と同じ): 最初が片でなければ片と言わない
        let duplicated = "SemanticsNode#1\n ├─SemanticsNode#11\n │   label: \"x\"\n ├─SemanticsNode#2\n │ ├─SemanticsNode#10\n" + link(0)
            + " │ └─SemanticsNode#11\n" + text(1)
        XCTAssertTrue(FlutterSemanticsDump.textRunParents(dump: duplicated).isEmpty, "片の列挙が欠ける段落は載せない")
    }

    static let expectedNamed = 7
    static let expectedCleared = 4
    static let expectedKept = 3
    static let expectedKeptForOther = 5
}

/// 実行機の上の配線(DR-235): 検証の V3 で、覆いが塗り順で手前なら注記を立てる・名指せる組や覆いの無い要素では聞かない
final class SemanticsPaintOrderExecutorTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, y: Double, height: Double = 100) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: height), depth: 1)
    }
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func executor(answerFront front: ElementInfo, back: ElementInfo, framework: AppUIFramework) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: "SemanticsNode#0\n ├─SemanticsNode#\(back.ref + 10)\n └─SemanticsNode#\(front.ref + 10)\n",
            nodes: [front, back].map { .init(ref: $0.ref, semanticsId: $0.ref + 10, cx: $0.frame.centerX, cy: $0.frame.centerY) },
            reason: nil)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: framework)
        return (executor, driver)
    }

    private func evidence(_ target: ElementInfo, _ elements: [ElementInfo]) -> VisibilityEvidence {
        VisibilityEvidence(element: target, expectedText: target.label ?? "", elements: elements, treeSource: .main, screen: screen,
                           keyboardShown: false, looseMatch: false, expectedIsUserText: false, perStepGuard: nil, app: nil)
    }

    func testCoverInFrontOnFlutterIsReported() async {
        let row = el(1, "row", y: 300), sheet = el(2, "sheet_row", y: 320)
        let (executor, driver) = executor(answerFront: sheet, back: row, framework: .flutter)
        let covered = await executor.coveredInPaintRanks(evidence(row, [row, sheet]))
        XCTAssertTrue(covered)
        XCTAssertEqual(driver.semanticsOrderCalls, 1)
        let again = await executor.coveredInPaintRanks(evidence(row, [row, sheet]))
        XCTAssertTrue(again)
        XCTAssertEqual(driver.semanticsOrderCalls, 1, "同じ木で2回聞かない")
        executor.noteAppLaunched(bundleID: "com.example.flutter")
        XCTAssertNil(executor.paintRanksCache, "起こし直したら塗り順の控えも捨てる")
        XCTAssertNil(executor.semanticsOrderCache)
    }

    func testAnswerForAnotherTreeIsDroppedButNotRemembered() async {
        let row = el(1, "row", y: 300), sheet = el(2, "sheet_row", y: 320)
        let (executor, driver) = executor(answerFront: sheet, back: row, framework: .flutter)
        let moved = el(2, "sheet_row", y: 340)
        let stale = await executor.coveredInPaintRanks(evidence(row, [row, moved]))
        XCTAssertFalse(stale, "答えの中心がこの木と合わない = 捨てる")
        _ = await executor.coveredInPaintRanks(evidence(row, [row, moved]))
        XCTAssertEqual(driver.semanticsOrderCalls, 2, "食い違った答えは控えない = 同じ内容の木を次に撮れば聞き直す")
        XCTAssertNil(executor.paintRanksCache, "木の食い違いは塗り順の控えに残さない")
        XCTAssertEqual(StepExecutor.unavailableReason(driver.semanticsOrderAnswer), "unusable-answer")
        XCTAssertEqual(StepExecutor.unavailableReason(nil), "no-response")
    }

    func testCoverBehindOrNameablePairIsNotReportedAndNotAsked() async {
        let row = el(1, "row", y: 300), sheet = el(2, "sheet_row", y: 320)
        let (behind, _) = executor(answerFront: row, back: sheet, framework: .flutter)
        let notCovered = await behind.coveredInPaintRanks(evidence(row, [row, sheet]))
        XCTAssertFalse(notCovered, "覆いが奥なら言わない")
        let (compose, composeDriver) = executor(answerFront: sheet, back: row, framework: .compose)
        let composeCovered = await compose.coveredInPaintRanks(evidence(row, [row, sheet]))
        XCTAssertFalse(composeCovered)
        XCTAssertEqual(composeDriver.semanticsOrderCalls, 0, "名指せる組(塗り順のある木の側)では聞かない")
        let far = el(3, "far", y: 600)
        let (alone, aloneDriver) = executor(answerFront: sheet, back: row, framework: .flutter)
        let aloneCovered = await alone.coveredInPaintRanks(evidence(far, [row, sheet, far]))
        XCTAssertFalse(aloneCovered)
        XCTAssertEqual(aloneDriver.semanticsOrderCalls, 0, "覆いの無い要素では聞かない")
    }

    /// 木の順で選んだ覆いが奥と答えられても、同じ点の別の候補が手前と答えられたらそちらを名指す・答えの無い候補が残れば注意を残す
    /// (選んだ1つの答えで疑いごと外すと、木の順で選ばれなかった本当の覆いを黙って素通しする)
    func testOtherCandidatesAreReconsideredWhenTheChosenCoverIsBehind() {
        let row = el(1, "row", y: 300), bar = el(2, "bottom_bar", y: 320), panel = el(3, "panel", y: 310)
        let dump = "SemanticsNode#0\n ├─SemanticsNode#13\n ├─SemanticsNode#11\n └─SemanticsNode#12\n"
        func naming(_ nodes: [ElementInfo]) -> OccluderNamingContext {
            let response = SemanticsOrderResponse(
                dump: dump, nodes: nodes.map { .init(ref: $0.ref, semanticsId: $0.ref + 10, cx: $0.frame.centerX, cy: $0.frame.centerY) },
                reason: nil)
            return OccluderNamingContext(isAndroid: true, framework: .flutter,
                                         paintRanks: PaintRankAnswer.make(response: response, elements: [row, bar, panel]))
        }
        let elements = [row, bar, panel]
        XCTAssertEqual(OcclusionGeometry.overlayCovering(row, in: elements, screen: screen)?.ref, panel.ref, "木の順では panel を選ぶ")
        // ダンプの順: panel(13) < row(11) < bar(12) = panel は奥・bar は手前
        let answered = naming(elements)
        XCTAssertEqual(answered.reconsideredCover(panel, target: row, candidates: [bar, panel])?.ref, bar.ref)
        guard case .overlayCovering(let named)? = TapTargetGeometry.advisoryKindResult(
            for: row, in: elements, screen: screen, naming: answered).kind else { return XCTFail("覆いを名指していない") }
        XCTAssertEqual(named.ref, bar.ref, "手前と答えられた bar を名指す")
        let barUnanswered = naming([row, panel])
        XCTAssertEqual(barUnanswered.reconsideredCover(panel, target: row, candidates: [bar, panel])?.ref, bar.ref)
        XCTAssertTrue(TapTargetGeometry.advisoryKindResult(for: row, in: elements, screen: screen, naming: barUnanswered)
            .namingSuppressed, "答えの無い候補が残れば注意を残す")
        XCTAssertNil(answered.reconsideredCover(panel, target: row, candidates: [panel]), "全部が奥なら疑いごと外す")
        XCTAssertEqual(answered.reconsideredCover(bar, target: row, candidates: [bar, panel])?.ref, bar.ref, "奥と答えられていなければそのまま")
        // 今の規則で名指せる候補(別の描画の層)は、塗り順の答えより先に覆いと数える(木の手前がそのまま塗り順)
        var native = el(4, "native_overlay", y: 330)
        native.renderer = "view"
        var virtualRow = row
        virtualRow.renderer = "virtual"
        XCTAssertEqual(answered.reconsideredCover(panel, target: virtualRow, candidates: [bar, panel, native])?.ref, native.ref)
    }

    /// 一時的な理由(締め切り等)は同じ木でもう1回だけ聞き、2回続けば控える。聞き直しても変わらない理由は1回目で控える
    func testTransientReasonIsAskedOnceMoreOnTheSameTree() async {
        let row = el(1, "row", y: 300), sheet = el(2, "sheet_row", y: 320)
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: nil, nodes: nil, reason: "timeout")
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
        for _ in 0..<3 { _ = await executor.paintRanks(elements: [row, sheet], app: "com.example.flutter") }
        XCTAssertEqual(driver.semanticsOrderCalls, 2, "1回目の締め切りは控えず聞き直す・2回続けば控える")
        // 木が交互に替わっても、それぞれの木の2回目で控える
        let alternating = FakeAppDriver(name: "p", log: CallLog())
        alternating.semanticsOrderAnswer = SemanticsOrderResponse(dump: nil, nodes: nil, reason: "timeout")
        let alternatingExecutor = StepExecutor(driver: alternating, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
        let other = el(2, "sheet_row", y: 330)
        for _ in 0..<3 {
            _ = await alternatingExecutor.paintRanks(elements: [row, sheet], app: "com.example.flutter")
            _ = await alternatingExecutor.paintRanks(elements: [row, other], app: "com.example.flutter")
        }
        XCTAssertEqual(alternating.semanticsOrderCalls, 4, "交互の木でも1つの木あたり最大2回")

        let lasting = FakeAppDriver(name: "p", log: CallLog())
        lasting.semanticsOrderAnswer = SemanticsOrderResponse(dump: nil, nodes: nil, reason: "multiple-hosts")
        let lastingExecutor = StepExecutor(driver: lasting, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
        for _ in 0..<2 { _ = await lastingExecutor.paintRanks(elements: [row, sheet], app: "com.example.flutter") }
        XCTAssertEqual(lasting.semanticsOrderCalls, 1, "木の形の理由は聞き直しても変わらない")
    }

    /// 検証の段も木のアプリを鍵に「VM サービス無し」を覚える(木が変わるたびに聞き直さない)
    func testVerificationStageRemembersMissingVMServiceByTheTreesApp() async {
        let row = el(1, "row", y: 300), sheet = el(2, "sheet_row", y: 320)
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: nil, nodes: nil, reason: "no-vm-service")
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
        func evidence(_ elements: [ElementInfo]) -> VisibilityEvidence {
            VisibilityEvidence(element: row, expectedText: "row", elements: elements, treeSource: .main, screen: screen, keyboardShown: false,
                               looseMatch: false, expectedIsUserText: false, perStepGuard: nil, app: "com.example.release")
        }
        _ = await executor.coveredInPaintRanks(evidence([row, sheet]))
        let moved = [row, el(2, "sheet_row", y: 330)]
        _ = await executor.coveredInPaintRanks(evidence(moved))
        XCTAssertEqual(driver.semanticsOrderCalls, 1, "木が変わっても同じアプリには聞き直さない")
        XCTAssertEqual(executor.paintRanksCache?.signature, ContentSignature.of(moved),
                       "控えから答えた回も塗り順の控えに残す(同じ木で足跡と注記を重ねない)")
    }
}

/// OI-200 ①(DR-235): Android の Flutter のダイアログの間の否定の検証に注記。材料はダンプのダイアログの役割だけ
final class FlutterDialogAbsenceTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/FlutterSemanticsOrder")

    func testOnlyTheDialogDumpPresentsADialog() throws {
        func dump(_ name: String) throws -> String {
            try String(contentsOf: Self.fixtures.appendingPathComponent("\(name)-dump.txt"), encoding: .utf8)
        }
        XCTAssertTrue(FlutterSemanticsDump.presentsDialog(dump: try dump("dialog")), "破棄の確認ダイアログ(role: alertDialog)")
        for name in ["half", "fab", "hide"] {
            XCTAssertFalse(FlutterSemanticsDump.presentsDialog(dump: try dump(name)), "\(name): シート・FAB・バーはダイアログではない")
        }
    }

    /// 下の `snapshot` の要素(枠 0,0 100x50)に、ダンプの「編集を続ける」のボタン(SemanticsNode#95)を対応させた答えの節
    private static let keepButtonNode: [SemanticsOrderResponse.Node] = [.init(ref: 1, semanticsId: 95, cx: 50, cy: 25)]

    private func snapshot(renderer: String?, app: String = "com.example.flutter", label: String = "編集を続ける") -> SnapshotResponse {
        var e = ElementInfo(ref: 1, type: "button", identifier: "btn_keep", label: label, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 50), depth: 1)
        e.renderer = renderer
        return SnapshotResponse(sessionBundleID: app, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [e], truncatedCount: 0)
    }

    func testNoteFollowsTheDumpAndIsNotAskedOutsideVirtualTrees() async throws {
        let dialog = try String(contentsOf: Self.fixtures.appendingPathComponent("dialog-dump.txt"), encoding: .utf8)
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: dialog, nodes: Self.keepButtonNode, reason: nil)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        await executor.noteAbsenceBehindModal(snapshot(renderer: "virtual"))
        XCTAssertTrue(executor.noteCodesThisStep.contains(.absenceBehindFlutterDialog))

        let otherTree = FakeAppDriver(name: "p", log: CallLog())
        otherTree.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: dialog, nodes: [.init(ref: 1, semanticsId: 95, cx: 50, cy: 400)], reason: nil)
        let otherExecutor = StepExecutor(driver: otherTree, isAndroid: true, tunables: RunTunables())
        await otherExecutor.noteAbsenceBehindModal(snapshot(renderer: "virtual"))
        XCTAssertFalse(otherExecutor.noteCodesThisStep.contains(.absenceBehindFlutterDialog),
                       "答えがこの木のものでなければダンプを信じない(後から開いたダイアログ)")

        let viewDriver = FakeAppDriver(name: "p", log: CallLog())
        viewDriver.semanticsOrderAnswer = SemanticsOrderResponse(dump: dialog, nodes: Self.keepButtonNode, reason: nil)
        let viewExecutor = StepExecutor(driver: viewDriver, isAndroid: true, tunables: RunTunables())
        await viewExecutor.noteAbsenceBehindModal(snapshot(renderer: "view"))
        XCTAssertFalse(viewExecutor.noteCodesThisStep.contains(.absenceBehindFlutterDialog))
        XCTAssertEqual(viewDriver.semanticsOrderCalls, 0, "仮想の要素の無い木では聞かない")
    }

    func testMissingVMServiceIsRememberedForTheScenario() async {
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: nil, nodes: nil, reason: "no-vm-service")
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        await executor.noteAbsenceBehindModal(snapshot(renderer: "virtual"))
        await executor.noteAbsenceBehindModal(snapshot(renderer: "virtual", label: "別の木"))
        XCTAssertEqual(driver.semanticsOrderCalls, 1, "VM サービスが無いと答えたアプリへ聞き直さない(木が変わっても)")
        XCTAssertFalse(executor.noteCodesThisStep.contains(.absenceBehindFlutterDialog))
        executor.noteAppLaunched(bundleID: "com.example.flutter")
        await executor.noteAbsenceBehindModal(snapshot(renderer: "virtual"))
        XCTAssertEqual(driver.semanticsOrderCalls, 2, "起こし直したアプリ(新しい pid)には聞き直す")
        await executor.noteAbsenceBehindModal(snapshot(renderer: "virtual", app: "com.example.other", label: "4つ目"))
        XCTAssertEqual(driver.semanticsOrderCalls, 3, "別のアプリには聞く")
    }

    func testScopedAbsenceInsideTheDialogIsNotNoted() async throws {
        let dialog = try String(contentsOf: Self.fixtures.appendingPathComponent("dialog-dump.txt"), encoding: .utf8)
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: dialog, nodes: Self.keepButtonNode, reason: nil)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "no_such", scope: [FlowLocator(id: "btn_keep")]))
        await executor.noteAbsenceBehindModal(snapshot(renderer: "virtual"), step: step)
        XCTAssertFalse(executor.noteCodesThisStep.contains(.absenceBehindFlutterDialog), "容器が木に在る = ダイアログの中の本物の不在")
    }

    /// OI-445: 失敗文の添え書き。ダイアログのダンプ → 言う / シートのダンプ・仮想の木でない・modalScope あり・ダンプ無しは言わない
    func testFailureHintNamesTheDialogOnlyWhenTheDumpReportsOne() async throws {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_keep"))
        func hint(dumpName: String?, renderer: String? = "virtual", reason: String? = nil) async throws -> String? {
            let driver = FakeAppDriver(name: "p", log: CallLog())
            let dump = try dumpName.map { try String(contentsOf: Self.fixtures.appendingPathComponent("\($0)-dump.txt"), encoding: .utf8) }
            driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: dump, nodes: dump == nil ? nil : Self.keepButtonNode, reason: reason)
            let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            return await executor.flutterDialogHint(snapshot(renderer: renderer), step: step)
        }
        let said = try await hint(dumpName: "dialog")
        XCTAssertTrue(try XCTUnwrap(said).contains("is showing a dialog"), said ?? "")
        let sheet = try await hint(dumpName: "half")
        XCTAssertNil(sheet, "シートはダイアログではない")
        let viewTree = try await hint(dumpName: "dialog", renderer: "view")
        XCTAssertNil(viewTree)
        let noDump = try await hint(dumpName: nil, reason: "no-vm-service")
        XCTAssertNil(noDump, "ダンプが取れなければ何も足さない")
        var modal = snapshot(renderer: "virtual")
        modal.modalScope = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 10, height: 10)])
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: try String(contentsOf: Self.fixtures.appendingPathComponent("dialog-dump.txt"), encoding: .utf8),
            nodes: Self.keepButtonNode, reason: nil)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let withScope = await executor.flutterDialogHint(modal, step: step)
        XCTAssertNil(withScope, "modalScope の申告が先に言う")
        XCTAssertEqual(driver.semanticsOrderCalls, 0, "申告があれば聞かない")
    }

    /// 呼び手が他の理由(前面を離れた・自分のダイアログの窓)を言っていれば聞かない(失敗の文に載る案内は1つ)
    func testNotFoundHintDoesNotAskWhenAnotherReasonIsAlreadyGiven() async throws {
        let step = FlowStep(action: "exist", locator: FlowLocator(id: "btn_keep"))
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: try String(contentsOf: Self.fixtures.appendingPathComponent("dialog-dump.txt"), encoding: .utf8),
            nodes: Self.keepButtonNode, reason: nil)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let silent = await executor.notFoundCoverOrScopeHint(step, snapshot(renderer: "virtual"), askFlutterDialog: false)
        XCTAssertEqual(silent, "")
        XCTAssertEqual(driver.semanticsOrderCalls, 0)
        let asked = await executor.notFoundCoverOrScopeHint(step, snapshot(renderer: "virtual"), askFlutterDialog: true)
        XCTAssertTrue(asked.contains("is showing a dialog"), asked)
    }
}


/// ブリッジとホストで同期する語彙と、上限の既定値(DR-4)。Java の側はソースを読んで比べる
final class SemanticsOrderWireSyncTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    func testReasonSpellingMatchesTheBridge() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/FlutterSemanticsOrder.java")
        XCTAssertTrue(java.contains("REASON_NO_VM_SERVICE = \"\(SemanticsOrderReason.noVMService)\""),
                      "控えの鍵の語(no-vm-service)がブリッジと割れた = 控えが黙って効かなくなる")
        let bridgeReasons = Set(java.matches(of: /static final String REASON_\w+ = "([a-z-]+)";/).map { String($0.output.1) })
        XCTAssertTrue(SemanticsOrderReason.lasting.isSubset(of: bridgeReasons),
                      "聞き直さない理由の語がブリッジと割れた = 控えるはずの答えを毎回聞き直す: \(SemanticsOrderReason.lasting.subtracting(bridgeReasons))")
    }

    /// 端末の中の VM サービスは平文の HTTP。targetSdk 28 以上は、宣言が無いと OS が断り、塗り順が1度も取れない(実機の Android 12・13)
    func testTheBridgeMayReadPlainHTTP() throws {
        let manifest = try source("AndroidRunner/AndroidManifest.xml")
        XCTAssertTrue(manifest.contains("android:usesCleartextTraffic=\"true\""))
    }

    /// 取れなかった段と例外が応答に載る。古い形(detail なし)も読める
    func testAFailedDumpSaysWhichStageFailed() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/FlutterSemanticsOrder.java")
        XCTAssertFalse(java.contains("new Failure(REASON_DUMP_FAILED)"), "段を言わない dump-failed がある")
        XCTAssertTrue(java.contains(".put(\"detail\", f.detail)"))
        let said = try JSONDecoder().decode(SemanticsOrderResponse.self, from: Data(#"{"reason":"dump-failed","detail":"getVM: HTTP 403"}"#.utf8))
        XCTAssertEqual(said.detail, "getVM: HTTP 403")
        XCTAssertNil(try JSONDecoder().decode(SemanticsOrderResponse.self, from: Data(#"{"reason":"no-pid"}"#.utf8)).detail)
    }

    func testBudgetsArePinned() throws {
        XCTAssertEqual(PaintRankAnswer.centreTolerance, 1.0)
        let java = try source("AndroidRunner/src/com/example/ftbridge/FlutterSemanticsOrder.java")
        XCTAssertTrue(java.contains("HTTP_TIMEOUT_MS = 500;"))
        XCTAssertTrue(java.contains("ANSWER_BUDGET_MS = 1500;"))
        let client = try source("Sources/FTBridgeClient/BridgeClient.swift")
        XCTAssertTrue(client.contains("static let semanticsOrderTimeout: TimeInterval = 5"),
                      "ホストの上限はブリッジの答え全体の上限(1.5 秒)より長いこと")
    }
}
