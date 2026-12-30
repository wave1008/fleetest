// 押せる入れ物へ子孫の文字を写す規則。押せる部品が2つ以上ある入れ物が1つの部品の文字を名乗ると、その名前の tap が入れ物の中心の
// 別の部品を押す(電話のキーパッドで「1」が「8」)。ブリッジは Java でデバイス上にしか動かないので、形をソース走査で固定する

import XCTest

final class ContainerTextPromotionSourceTests: XCTestCase {
    private func source() throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return try String(contentsOf: url.appendingPathComponent(
            "AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java"), encoding: .utf8)
    }

    func testAContainerOfSeveralPartsDoesNotTakeThePartsText() throws {
        let s = try source()
        XCTAssertTrue(s.contains("int partsHost = hostOfSeveralClickables(nodes, i);"))
        let steps = ["if (d.depth <= partBelow) partBelow = Integer.MAX_VALUE;",
                     "if (partsHost >= 0 && j > partsHost && d.clickable && partBelow == Integer.MAX_VALUE) partBelow = d.depth;",
                     "boolean ownedByAnotherPart = partBelow != Integer.MAX_VALUE;",
                     "if (!d.text.isEmpty() && !ownedByAnotherPart) {"]
        let at = try steps.map { try XCTUnwrap(s.range(of: $0), $0).lowerBound }
        XCTAssertEqual(at, at.sorted(), "部分木を抜けたら戻してから見る")
    }

    /// 押せる枠が重なる形(枠 > キーパッド > キー)は、1つだけの間は中へ降りて数える
    func testTheSolePartIsOpenedUntilSeveralAreFound() throws {
        let s = try source()
        let start = try XCTUnwrap(s.range(of: "static int hostOfSeveralClickables("))
        let end = try XCTUnwrap(s.range(of: "\n    }\n", range: start.upperBound..<s.endIndex))
        let body = String(s[start.lowerBound..<end.upperBound])
        for line in ["for (int host = index, sole; ; host = sole) {", "if (insideDepth != Integer.MAX_VALUE || !d.clickable) continue;",
                     "if (d.offscreen || d.bounds.width() < 2 || d.bounds.height() < 2) continue;", "if (sole >= 0) return host;",
                     "if (sole < 0) return -1;"] {
            XCTAssertTrue(body.contains(line), line)
        }
    }
}
