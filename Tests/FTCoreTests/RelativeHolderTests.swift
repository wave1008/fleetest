// 相対セレクタの基準の入れ物(RelativeUnits.isHolder)・Flutter の塗り順での相手・貼り付く見出しを基準にした注記

import XCTest
@testable import FTCore

final class RelativeHolderTests: XCTestCase {

    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

    private func element(_ ref: Int, _ type: String, _ label: String?, id: String? = nil, depth: Int, scroll: [String]? = nil,
                         _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> ElementInfo {
        var made = ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: x, y: y, width: width, height: height), depth: depth, scrollable: scroll == nil ? nil : true)
        made.keptDepth = depth
        made.scrollActions = scroll
        return made
    }
    private func match(_ selector: String, _ elements: [ElementInfo]) -> Int? {
        LocatorResolver.matchDetailed(FTSelector.parse(selector).primary, elements: elements)?.0.ref
    }

    // MARK: - 基準の入れ物

    /// E2EX-CMP の Android の木: 選択中の区分だけ枠が広く、入れ物の中心が文字の左へずれる
    func testTheSelectedSegmentHoldingTheAnchorIsNotItsNeighbour() {
        let segments = [element(1, "switch", nil, id: "seg_day", depth: 1, 48, 924, 189, 144), element(2, "staticText", "日", depth: 2, 123, 966, 43, 61),
                        element(3, "switch", nil, id: "seg_week", depth: 1, 237, 924, 189, 144), element(4, "staticText", "週", depth: 2, 312, 966, 43, 61),
                        element(5, "switch", nil, id: "seg_month", depth: 1, 426, 924, 192, 144), element(6, "staticText", "月", depth: 2, 540, 966, 43, 61)]
        XCTAssertEqual(match("月:left", segments), 4)
        XCTAssertEqual(match("月:leftSwitch", segments), 3)
    }

    /// ほかに候補が無ければ入れ物を選ぶ(行ごと切り替わる部品を中の文字から指す書き方)
    func testTheHolderIsStillChosenWhenNothingElseMatches() {
        let row = [element(1, "switch", nil, depth: 1, 0, 100, 400, 60), element(2, "staticText", "通知", depth: 2, 16, 120, 80, 20)]
        XCTAssertEqual(match("通知:rightSwitch", row), 1)
        XCTAssertEqual(match("通知:right", row), 1)
    }

    /// 枠の中に見出しだけを持つ入力欄は、その見出しの欄
    func testAnInputHoldingOnlyItsCaptionStaysFirst() {
        let form = [element(1, "textField", nil, depth: 1, 0, 100, 400, 60), element(2, "staticText", "メール", depth: 2, 100, 104, 200, 16),
                    element(3, "textField", nil, depth: 1, 0, 180, 400, 60)]
        XCTAssertEqual(match("メール:belowInput", form), 1)
        let sideBySide = [element(1, "textField", nil, depth: 1, 0, 100, 400, 60), element(2, "staticText", "メール", depth: 2, 16, 104, 80, 40),
                          element(3, "textField", nil, depth: 1, 420, 100, 400, 60)]
        XCTAssertEqual(match("メール:rightInput", sideBySide), 1)
    }

    /// 文字が1つだけの行: 上下の相対は、文字の中心が行の中心からずれていても自分の行を指す(隣の行へ飛ばさない)
    func testAboveAndBelowStillPointAtTheRowHoldingTheAnchor() {
        for type in ["clickable", "button"] {
            func rows(textOffset: Double) -> [ElementInfo] {
                ["名前", "住所", "電話"].enumerated().flatMap { index, label in
                    let top = 100 + Double(index) * 168
                    return [element(index * 2 + 1, type, nil, depth: 1, 0, top, 1280, 168),
                            element(index * 2 + 2, "staticText", label, depth: 2, 48, top + textOffset, 1184, 50)]
                }
            }
            XCTAssertEqual(match("住所:above(.\(type))", rows(textOffset: 102)), 3, type)
            XCTAssertEqual(match("住所:below(.\(type))", rows(textOffset: 16)), 3, type)
        }
    }

    /// 実アプリの木の全数で、左右の相対が入れ物を後ろへ回して1番目の相手が変わる数。素のラベルで書いた基準(木の最初の一致)では 0。
    /// 増えたら1件ずつ見て、変わった先が書き手の指す隣かを確かめてから数字を直す
    func testRealAppCorpusChangesAreKnown() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.fixtures.appendingPathComponent("RealAppSnapshots"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 40)
        var changed = 0
        var changedForPlainLabels: [String] = []
        for file in files {
            let elements = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file)).elements
            let widgets = elements.filter { FlowTypeAlias.matches("widget", $0, in: elements) }
            var seen: Set<String> = []
            for anchor in elements {
                guard let label = anchor.label, !label.isEmpty, anchor.type != "image" else { continue }
                let isFirst = seen.insert(label).inserted
                for direction in [FlowDirection.right, .left] {
                    let ordered = LocatorResolver.directionalCandidates(widgets, anchor: anchor, direction: direction, inWebPage: WebContent.contains(anchor, in: elements))
                    guard let first = ordered.first(where: { !RelativeUnits.isOwnText($0, of: anchor, in: elements) }),
                          RelativeUnits.isHolder(first, of: anchor, in: elements),
                          ordered.contains(where: {
                              !RelativeUnits.isOwnText($0, of: anchor, in: elements) && !RelativeUnits.isHolder($0, of: anchor, in: elements)
                          }) else { continue }
                    changed += 1
                    if isFirst { changedForPlainLabels.append("\(file.lastPathComponent) \(label):\(direction)") }
                }
            }
        }
        XCTAssertEqual(changedForPlainLabels, [])
        XCTAssertEqual(changed, 12)
    }

    // MARK: - Flutter の塗り順

    /// 手前のバー・シートの部品を基準にすると、裏の一覧の行ではなく同じバー・シートの部品を選ぶ。
    /// 固定データの z は深さの順(行がバーより手前に見える)なので、ブリッジが送る順(木の順)に振り直して読む
    func testPartsOfTheFrontPanelAreChosenOverRowsBehindIt() throws {
        func tree(_ name: String, inTreeOrder: Bool) throws -> [ElementInfo] {
            let url = Self.fixtures.appendingPathComponent("FlutterSemanticsOrder/\(name)-snap.json")
            var elements = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: url)).elements
            if inTreeOrder { for index in elements.indices { elements[index].z = index } }
            return elements
        }
        let bar = try tree("hide", inTreeOrder: true), sheet = try tree("half", inTreeOrder: true)
        // 27 = フォルダの押せる面(ラベル無し)・28 = 中の「フォルダ」。中心が同じなのでどちらでも同じ所を押す
        for selector in ["受信:right", "#btn_bottom_a:right"] { XCTAssertTrue([27, 28].contains(match(selector, bar)), selector) }
        XCTAssertEqual(match("フォルダ:left", bar), 26)
        XCTAssertEqual(match("トラック 1:below", sheet), 23, "キュー 00")
        XCTAssertEqual(match("#txt_player_title:rightButton", sheet), 30, "畳む")
        // 対照: 深さの順の z では裏の行を選ぶ(= 上の結果は塗り順で決まっている)
        XCTAssertEqual(match("受信:right", try tree("hide", inTreeOrder: false)), 22, "行 H12")
    }

    // MARK: - 貼り付く見出しを基準にした探索の注記

    /// E2EX-Flutter の Android の木: 貼り付いた見出しは一覧の子でなく、一覧の兄弟
    private func sticky(actions: [String] = ["forward", "backward"], keptDepth: Bool = true) -> SnapshotResponse {
        var elements = [element(1, "button", "戻る", id: "btn_back", depth: 0, 0, 156, 168, 168),
                        element(2, "staticText", "セクション B", id: "hdr_B", depth: 0, 48, 509, 252, 63),
                        element(3, "staticText", "セクション C", id: "hdr_C", depth: 0, 48, 1400, 252, 63),
                        element(4, "scrollView", nil, depth: 0, scroll: actions, 0, 480, 1280, 2376),
                        element(5, "button", "行 B9", depth: 1, 0, 620, 1280, 168),
                        element(6, "button", "追加", id: "fab", depth: 0, 1064, 2472, 168, 168)]
        if !keptDepth { for index in elements.indices { elements[index].keptDepth = nil } }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856), elements: elements, truncatedCount: 0)
    }
    private func left(_ selector: String, target ref: Int, _ snapshot: SnapshotResponse, _ finger: FTSwipeDirection) throws -> Bool {
        let locator = FTSelector.parse(selector).primary
        return SearchMatchCaveat.leftTheList(locator, target: try XCTUnwrap(snapshot.elements.first { $0.ref == ref }), in: snapshot, finger: finger)
    }

    func testAStickyHeaderAnchorIsInTheListItSticksTo() throws {
        XCTAssertEqual(match("セクション B:above", sticky().elements), 1, "一覧の外の戻るボタン")
        XCTAssertTrue(try left("セクション B:above", target: 1, sticky(), .down))
        XCTAssertFalse(try left("セクション B:above", target: 1, sticky(actions: ["forward"]), .down), "一覧は先頭に着いている")
        XCTAssertFalse(try left("セクション B:above", target: 1, sticky(keptDepth: false), .down), "木の親を確かめられない")
        XCTAssertFalse(try left("セクション B:below", target: 5, sticky(), .up), "同じ一覧の行")
        XCTAssertFalse(try left("セクション B:below", target: 3, sticky(), .up), "見出しどうし")
        XCTAssertTrue(try left("行 B9:below", target: 6, sticky(), .up), "行の下に浮いたボタンは一覧の外")
        XCTAssertFalse(try left("戻る:below", target: 5, sticky(), .up), "一覧の外の基準")
    }
}
