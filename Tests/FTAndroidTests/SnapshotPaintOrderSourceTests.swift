import XCTest

/// Java はホストで実行できないので、z の並びの鍵の形をソースで固定する
final class SnapshotPaintOrderSourceTests: XCTestCase {

    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(
            "AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java"), encoding: .utf8)
    }

    /// 段ごとに描画順だけを積むと、描画順が同じ兄弟では z が「浅い順」になる
    func testEachLevelCarriesTheSiblingIndexAfterTheDrawingOrder() throws {
        let code = try source()
        XCTAssertTrue(code.contains("new int[parentZPath.length + 2]"))
        XCTAssertTrue(code.contains("zPath[parentZPath.length] = node.getDrawingOrder();"))
        XCTAssertTrue(code.contains("zPath[parentZPath.length + 1] = siblingIndex;"))
        XCTAssertTrue(code.contains("zPath, i, childRealAncestor);"))
    }
}
