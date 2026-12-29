// 自分の動きの後の引き直しが「撃つと決めた要素」を返すことの固定。木は E2EX-iOS の無限スクロール(in-app)で、
// 寄せの前(19 のセルが最上段)と後(18 のセルが上から入った)を実際に撮ったもの
import XCTest
@testable import FTCore

final class SameTargetResolutionTests: XCTestCase {

    private func tree(_ name: String) throws -> SnapshotResponse {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/OwnMoveTrees/\(name).json")
        return try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: url))
    }

    private func firstClickable() -> FlowStep {
        FlowStep(action: "tap", locator: FlowLocator(type: "clickable", index: 0))
    }

    /// 寄せの後にセレクタで引き直すと 18 のセルになる(前提)が、撃つと決めた 19 のセルを返す
    func testOrdinalSelectorKeepsTheCellDecidedBeforeTheNudge() throws {
        let before = try tree("ios-inapp-infinite-before-nudge")
        let after = try tree("ios-inapp-infinite-after-nudge")
        let step = firstClickable()
        let (original, _) = try XCTUnwrap(LocatorResolver.resolve(step: step, in: before))
        let (plain, _) = try XCTUnwrap(LocatorResolver.resolve(step: step, in: after))
        XCTAssertEqual(LocatorResolver.descendants(of: plain, in: after.elements).first?.identifier, "row_i_18", "前提")
        let (same, _) = try XCTUnwrap(SameTargetResolution.resolve(step: step, original: original,
                                                                   originalElements: before.elements, in: after))
        XCTAssertEqual(LocatorResolver.descendants(of: same, in: after.elements).first?.identifier, "row_i_19")
        XCTAssertEqual(same.type, "clickable")
    }

    /// 撃つと決めた要素が新しい木から消えたら、セレクタが別の要素を返しても引かない(撃つと別の物を押す)
    func testGoneTargetIsNotReplacedByAnotherMatch() throws {
        let before = try tree("ios-inapp-infinite-before-nudge")
        var after = try tree("ios-inapp-infinite-after-nudge")
        after.elements.removeAll { $0.identifier == "row_i_19" }
        let step = firstClickable()
        let (original, _) = try XCTUnwrap(LocatorResolver.resolve(step: step, in: before))
        XCTAssertNotNil(LocatorResolver.resolve(step: step, in: after), "前提: セレクタは何かを返す")
        XCTAssertNil(SameTargetResolution.resolve(step: step, original: original, originalElements: before.elements, in: after))
    }

    /// 各行に同じラベルのボタンがある一覧で上の行が入っても、決めた行のボタンを返す(行が消えたら引かない)
    func testSameLabelButtonsAreToldApartByTheirRow() throws {
        func element(_ ref: Int, _ type: String, _ label: String?, y: Double, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 300, height: 40), depth: depth)
        }
        func list(_ rows: [Int]) -> [ElementInfo] {
            var out = [element(1, "other", nil, y: 0, depth: 0)]
            for (i, n) in rows.enumerated() {
                let y = Double(i) * 50, ref = 2 + i * 3
                out += [element(ref, "cell", nil, y: y, depth: 1),
                        element(ref + 1, "staticText", "item \(n)", y: y, depth: 2),
                        element(ref + 2, "button", "削除", y: y, depth: 2)]
            }
            return out
        }
        let before = list([19, 20])
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "削除"))
        let original = before[3]  // item 19 の行
        let after = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 300, height: 800),
                                     elements: list([18, 19, 20]), truncatedCount: 0)
        let same = try XCTUnwrap(SameTargetResolution.resolve(step: step, original: original,
                                                              originalElements: before, in: after))
        XCTAssertEqual(same.0.ref, after.elements[6].ref)
        var gone = after
        gone.elements = list([18, 20])
        XCTAssertNil(SameTargetResolution.resolve(step: step, original: original, originalElements: before, in: gone))
    }

    /// 識別できる物が何も無い要素は従来どおりセレクタで引く
    func testUnidentifiableElementFallsBackToTheSelector() throws {
        let el = ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                             enabled: true, frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)
        XCTAssertNil(SameTargetResolution.key(of: el, in: [el]))
        let after = try tree("ios-inapp-infinite-after-nudge")
        let step = firstClickable()
        XCTAssertEqual(SameTargetResolution.resolve(step: step, original: el, originalElements: [el], in: after)?.0.ref,
                       LocatorResolver.resolve(step: step, in: after)?.0.ref)
    }

    /// `[n]` を書いていないセレクタの先頭の一致が容器の外の残りなら、容器の中の最初の一致を掴む(救済の送りに入らない)。
    /// 序数を書いたセレクタは替えない(利用者が1つを選んでいる)
    func testWildcardPrefersTheFirstMatchInsideTheContainerOverALeftover() async {
        func row(_ ref: Int, _ n: Int, y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: "row_\(n)", label: "行 \(n)", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: 48), depth: 2)
        }
        var list = ElementInfo(ref: 1, type: "other", identifier: "list_rows", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 168, width: 400, height: 600), depth: 1)
        list.scrollable = true
        let tree = [list, row(2, 12, y: 100), row(3, 13, y: 172), row(4, 14, y: 224)]
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [tree])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "行 ", labelMatch: .startsWith)))
        XCTAssertTrue(log.entries.contains("primary.tap(ref:3)"), "容器の中の最初の一致を押す: \(log.entries)")
        XCTAssertFalse(log.entries.contains { $0.contains("swipe") || $0.contains("drag") }, "救済の送りに入らない: \(log.entries)")
    }

    /// 決めた要素だけが行の目印を言えなくなった木(同じ名前の行が増えた)でも、別の行の目印を理由に「無い」にしない
    func testTargetThatLostItsRowAnchorIsStillResolved() throws {
        func element(_ ref: Int, _ type: String, _ label: String?, y: Double, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 300, height: 40), depth: depth)
        }
        func list(_ rows: [(String, Double)]) -> [ElementInfo] {
            [element(1, "other", nil, y: 0, depth: 0)] + rows.enumerated().flatMap { i, row in
                [element(2 + i * 3, "cell", nil, y: row.1, depth: 1), element(3 + i * 3, "staticText", row.0, y: row.1, depth: 2),
                 element(4 + i * 3, "button", "削除", y: row.1, depth: 2)]
            }
        }
        let before = list([("A", 0), ("B", 50)])
        let after = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 300, height: 800),
                                     elements: list([("A", 0), ("B", 50), ("A", 400)]), truncatedCount: 0)
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "削除"))
        let same = SameTargetResolution.resolve(step: step, original: before[3], originalElements: before, in: after)?.0
        XCTAssertEqual(same?.ref, 4)
        // 決めた行が消え、残りが中身の同じ行ばかりなら引かない(隣の行を押す)
        var gone = after
        gone.elements = list([("B", 0), ("X", 50), ("X", 100)])
        XCTAssertNil(SameTargetResolution.resolve(step: step, original: before[3], originalElements: before, in: gone))
    }

    /// 元は1つだったボタンが送りの後に増え、行の名前がボタンの入れ物の外にある一覧でも引ける
    func testTargetWhoseRowNameIsOutsideItsContainerIsStillResolved() {
        func element(_ ref: Int, _ type: String, _ label: String?, y: Double, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 300, height: 40), depth: depth)
        }
        func list(_ names: [String]) -> [ElementInfo] {
            [element(1, "other", nil, y: 0, depth: 0)] + names.enumerated().flatMap { i, name in
                [element(2 + i * 3, "staticText", name, y: Double(i) * 100, depth: 1),
                 element(3 + i * 3, "other", nil, y: Double(i) * 100 + 40, depth: 1),
                 element(4 + i * 3, "button", "削除", y: Double(i) * 100 + 40, depth: 2)]
            }
        }
        let before = list(["A"])
        let after = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 300, height: 800),
                                     elements: list(["A", "B"]), truncatedCount: 0)
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "削除"))
        XCTAssertEqual(SameTargetResolution.resolve(step: step, original: before[3], originalElements: before, in: after)?.0.ref, 4)
    }

    /// 画面全体を覆う新しい要素は「同じ場所で文字が変わった」と扱わない
    func testRelabeledElementKeepsItsLineAndHeight() {
        func button(_ label: String, x: Double, y: Double, width: Double, height: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "button", identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: x, y: y, width: width, height: height), depth: 1)
        }
        let original = button("読み込み中", x: 100, y: 300, width: 100, height: 44)
        let step = FlowStep(action: "tap", locator: FlowLocator(type: "button"))
        func again(_ element: ElementInfo) -> ElementInfo? {
            SameTargetResolution.relabeledInPlace(
                step: step, original: original, originalElements: [original],
                in: SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 300, height: 800),
                                     elements: [element], truncatedCount: 0))
        }
        XCTAssertNotNil(again(button("次へ", x: 120, y: 300, width: 60, height: 44)))
        XCTAssertNil(again(button("閉じる", x: 0, y: 0, width: 300, height: 800)))
    }

    /// 自分の動きの後の引き直しは共有の関数を通る(セレクタで直に引き直すと、序数・ワイルドカードが動いた一覧の別の行を返す)
    func testOwnMoveSitesUseTheSharedResolution() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Sources/FTCore/\(name)"), encoding: .utf8)
        }
        let counts: [(String, Int)] = [("StepExecutor+Actions.swift", 6), ("StepExecutor+Actions+Tap.swift", 1),
                                       ("StepExecutor+KeyboardCover.swift", 1),
                                       ("StepExecutor+PreTouch.swift", 4),
                                       ("StepExecutor+TypeClear.swift", 3), ("StepExecutor+Settle.swift", 4)]
        for (file, expected) in counts {
            XCTAssertEqual(try source(file).components(separatedBy: "SameTargetResolution.resolve(").count - 1, expected, file)
        }
    }
}
