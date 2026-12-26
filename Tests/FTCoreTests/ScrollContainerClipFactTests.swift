import XCTest
@testable import FTCore

/// 可視性検証の赤に添える「スクロール容器に切られている」の事実。木は SUT Store のアカウント画面の
/// 実測(`fleetest snapshot --json` の in-app の木)から要る行だけを写した
final class ScrollContainerClipFactTests: XCTestCase {
    private static let json = """
    {"screen":{"x":0,"y":0,"width":402,"height":874},"truncatedCount":0,"safeAreaTop":{"measured":true,"top":62},"elements":[
     {"ref":1,"type":"other","identifier":"screen_account","enabled":true,"depth":8,"keptDepth":0,"frame":{"x":0,"y":62,"width":402,"height":698}},
     {"ref":3,"type":"other","enabled":true,"depth":8,"keptDepth":0,"scrollable":true,"frame":{"x":0,"y":188,"width":402,"height":538}},
     {"ref":7,"type":"button","identifier":"btn_orders","label":"注文履歴","enabled":true,"depth":10,"keptDepth":1,"frame":{"x":16,"y":300,"width":370,"height":56}},
     {"ref":22,"type":"button","identifier":"btn_logout","label":"ログアウト","enabled":true,"depth":10,"keptDepth":1,"frame":{"x":16,"y":717,"width":370,"height":43}},
     {"ref":23,"type":"staticText","label":"ログアウト","enabled":true,"depth":11,"keptDepth":2,"frame":{"x":166,"y":728.7,"width":70,"height":24.3}},
     {"ref":24,"type":"button","identifier":"tab_home","label":"ホーム","enabled":true,"depth":8,"keptDepth":0,"frame":{"x":0,"y":760,"width":74,"height":80}}
    ]}
    """

    private func elements() throws -> [ElementInfo] {
        try JSONDecoder().decode(SnapshotResponse.self, from: Data(Self.json.utf8)).elements
    }

    private func element(_ ref: Int) throws -> ElementInfo {
        try XCTUnwrap(try elements().first { $0.ref == ref })
    }

    func testButtonCutOffAtTheContainersBottomEdgeNamesTheContainer() throws {
        let scroller = TapTargetGeometry.centreOutsideScrollContainer(try element(22), in: try elements())
        XCTAssertEqual(scroller?.ref, 3)
        let fact = StepExecutor.scrollContainerClipFact(element: try element(22), elements: try elements())
        XCTAssertTrue(fact.contains("scrollTo"), fact)
    }

    func testRowInsideTheContainerSaysNothing() throws {
        XCTAssertNil(TapTargetGeometry.centreOutsideScrollContainer(try element(7), in: try elements()))
        XCTAssertEqual(StepExecutor.scrollContainerClipFact(element: try element(7), elements: try elements()), "")
    }

    /// 容器の外にあっても容器の子孫でない(タブバー)なら言わない
    func testElementOutsideButNotInTheContainerSaysNothing() throws {
        XCTAssertNil(TapTargetGeometry.centreOutsideScrollContainer(try element(24), in: try elements()))
    }

    /// Android の木は容器の外へはみ出す要素の枠を見える範囲へ切って返す = 中心が容器の内に残り、下端に接した枠になる
    private func clippedAtBottomElements() throws -> [ElementInfo] {
        let json = """
        {"screen":{"x":0,"y":0,"width":402,"height":874},"truncatedCount":0,"safeAreaTop":{"measured":true,"top":62},"elements":[
         {"ref":3,"type":"other","enabled":true,"depth":8,"keptDepth":0,"scrollable":true,"frame":{"x":0,"y":188,"width":402,"height":538}},
         {"ref":9,"type":"staticText","identifier":"txt_cut","label":"x","enabled":true,"depth":10,"keptDepth":1,"frame":{"x":16,"y":694,"width":370,"height":32}}
        ]}
        """
        return try JSONDecoder().decode(SnapshotResponse.self, from: Data(json.utf8)).elements
    }

    func testFrameClippedToTheContainersBottomEdgeNamesTheContainerAndPutsTheRemedyOnItsOwnLine() throws {
        let elements = try clippedAtBottomElements()
        let element = try XCTUnwrap(elements.first { $0.ref == 9 })
        XCTAssertNil(TapTargetGeometry.centreOutsideScrollContainer(element, in: elements))
        let fact = StepExecutor.scrollContainerClipFact(element: element, elements: elements)
        XCTAssertTrue(fact.contains("may cut part of it off"), fact)
        XCTAssertTrue(fact.contains("\nBring it into view"), fact)
    }

    private func text(_ frame: FTRect, label: String = "nero") -> ElementInfo {
        ElementInfo(ref: 50, type: "staticText", identifier: "txt", label: label, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: 1)
    }

    private func fact(_ element: ElementInfo, pointScale: Double = 1) -> String {
        StepExecutor.clipFact(element: element, elements: [element],
                              screen: FTRect(x: 0, y: 0, width: 402, height: 874), pointScale: pointScale)
    }

    func testFramePastTheScreenEdgeIsNamed() {
        let got = fact(text(FTRect(x: 16, y: -9, width: 100, height: 30)))
        XCTAssertTrue(got.contains("past the edge of the screen"), got)
        XCTAssertTrue(got.contains("\nBring it into view"), got)
    }

    func testFrameLowerThanALineIsNamedInTheDeviceScale() {
        let low = text(FTRect(x: 16, y: 300, width: 300, height: 14))
        XCTAssertEqual(fact(low), "")  // 注釈の小さな文字の1行は切れていない
        XCTAssertTrue(fact(low, pointScale: 2).contains("too low to hold a line of text"), fact(low, pointScale: 2))
    }

    func testNarrowFrameIsNamedOnlyForMoreThanOneCharacter() {
        let frame = FTRect(x: 16, y: 300, width: 8, height: 30)
        XCTAssertTrue(fact(text(frame)).contains("too narrow"))
        XCTAssertEqual(fact(text(frame, label: "1")), "")
    }

    func testTheScrollContainerFactWinsAndIsNotDoubled() throws {
        let elements = try elements()
        let got = StepExecutor.clipFact(element: try element(22), elements: elements,
                                        screen: FTRect(x: 0, y: 0, width: 402, height: 740), pointScale: 1)
        XCTAssertEqual(got, StepExecutor.scrollContainerClipFact(element: try element(22), elements: elements))
    }

    func testBottomCutFactPutsTheRemedyOnItsOwnLine() throws {
        let fact = StepExecutor.scrollContainerClipFact(element: try element(22), elements: try elements())
        XCTAssertTrue(fact.contains("\nBring it into view"), fact)
    }
}
