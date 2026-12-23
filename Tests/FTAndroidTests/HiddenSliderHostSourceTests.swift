// Material Components 1.13 のスライダーは本体が「見えない」と申告し、つまみは本体の下の仮想ノード。本体ごと捨てるとつまみも消える。
// ブリッジは Java でデバイス上にしか動かないので、足切りの形をソース走査で固定する

import XCTest

final class HiddenSliderHostSourceTests: XCTestCase {
    private func source() throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return try String(contentsOf: url.appendingPathComponent(
            "AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java"), encoding: .utf8)
    }

    func testCollectKeepsOnlyASliderHostWithAVisibleChild() throws {
        let s = try source()
        XCTAssertTrue(s.contains("if (!node.isVisibleToUser() && !isHiddenSliderHost(node)) return;"))
        let start = try XCTUnwrap(s.range(of: "private static boolean isHiddenSliderHost("))
        let end = try XCTUnwrap(s.range(of: "\n    }\n", range: start.upperBound..<s.endIndex))
        let body = String(s[start.lowerBound..<end.upperBound])
        XCTAssertTrue(body.contains("if (!\"android.widget.SeekBar\".contentEquals("), "役割を限る")
        XCTAssertTrue(body.contains("child != null && child.isVisibleToUser()"), "見えるつまみがある時だけ")
        XCTAssertTrue(body.contains("return false;\n    }"), "既定は捨てる")
    }
}
