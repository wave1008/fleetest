// 折り返した文中リンクを直接押すときの案内(LinkTextLocator.androidParagraphOfMissedLink)と、DSL の注記の配線

import XCTest
@testable import FTCore

final class WrappedLinkAdvisoryTests: XCTestCase {

    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

    private func element(_ ref: Int, _ type: String, _ label: String?, id: String? = nil, depth: Int,
                         _ x: Double, _ y: Double, _ width: Double, _ height: Double, per scale: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x / scale, y: y / scale, width: width / scale, height: height / scale), depth: depth, keptDepth: depth)
    }

    /// E2EY-Flutter「文中リンク」を大きい文字で撮った木(px・密度 3)。`scale` で割った単位にできる
    private func terms(per scale: Double = 1) -> [ElementInfo] {
        [element(1, "other", nil, id: "txt_terms", depth: 0, 48, 537, 1184, 174, per: scale),
         element(2, "staticText", "続行すると", depth: 1, 36, 525, 330, 114, per: scale),
         element(3, "button", "利用規約", depth: 1, 339, 525, 270, 114, per: scale),
         element(4, "staticText", "と", depth: 1, 582, 525, 87, 114, per: scale),
         element(5, "button", "プライバシーポリシー", depth: 1, 36, 525, 1179, 201, per: scale),
         element(6, "staticText", "に同意したものとみなされます。", depth: 1, 96, 612, 933, 114, per: scale)]
    }

    func testTheWrappedLinkNamesItsParagraph() {
        let tree = terms()
        XCTAssertEqual(LinkTextLocator.androidParagraphOfMissedLink(tree[4], in: tree, scale: 3)?.identifier, "txt_terms")
        XCTAssertNil(LinkTextLocator.androidParagraphOfMissedLink(tree[2], in: tree, scale: 3), "1行に収まるリンク")
        XCTAssertNil(LinkTextLocator.androidParagraphOfMissedLink(tree[5], in: tree, scale: 3), "リンクでない文字")
        let clear = [tree[0], tree[1], tree[2], element(4, "staticText", "と", depth: 1, 582, 525, 30, 114, per: 1), tree[4],
                     element(6, "staticText", "に同意", depth: 1, 96, 640, 200, 86, per: 1)]
        XCTAssertNotNil(LinkTextLocator.androidWrappedPoint(of: clear[4], paragraph: clear[0], in: clear, scale: 3), "折り返しているのは同じ")
        XCTAssertNil(LinkTextLocator.androidParagraphOfMissedLink(clear[4], in: clear, scale: 3), "中心が別の文字に覆われていない")
    }

    /// 折り返していないリンク(既定の文字の大きさ)と、実アプリの Android の木の全数では言わない
    func testNoLinkInTheFixedTreesIsNamed() throws {
        let links = Self.fixtures.appendingPathComponent("FlutterSemanticsOrder/links-snap.json")
        let corpus = try FileManager.default.contentsOfDirectory(at: Self.fixtures.appendingPathComponent("RealAppSnapshots"), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("and-") && $0.pathExtension == "json" }
        XCTAssertGreaterThan(corpus.count, 10)
        for file in [links] + corpus {
            let elements = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file)).elements
            let named = elements.filter { LinkTextLocator.androidParagraphOfMissedLink($0, in: elements, scale: 3) != nil }
            XCTAssertEqual(named.map { $0.label ?? "" }, [], file.lastPathComponent)
        }
    }

    private func tapNote(isAndroid: Bool, label: String) async -> String? {
        // FakeAppDriver は画面 400x800・密度 1
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [terms(per: 3.2)])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: isAndroid, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: label)))
        if case .failed(let reason) = outcome.status { XCTFail(reason) }
        return outcome.driverFallback
    }

    func testTheTapSaysHowToPressTheLinkText() async {
        let note = await tapNote(isAndroid: true, label: "プライバシーポリシー")
        XCTAssertTrue(note?.contains("write tap(\"#txt_terms\", linkText: \"プライバシーポリシー\")") == true, note ?? "nil")
        let oneLine = await tapNote(isAndroid: true, label: "利用規約")
        XCTAssertFalse(oneLine?.contains("linkText:") == true, oneLine ?? "nil")
        let ios = await tapNote(isAndroid: false, label: "プライバシーポリシー")
        XCTAssertFalse(ios?.contains("linkText:") == true, ios ?? "nil")
    }
}
