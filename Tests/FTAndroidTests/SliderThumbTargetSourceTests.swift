// Android のスライダー: 名指したノードそのものを動かす・決められなければ何も送らない。ブリッジは Java でデバイス上にしか
// 動かないので、形をソース走査で固定する

import XCTest
import FTCore
@testable import FTAndroid

final class SliderThumbTargetSourceTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return try String(contentsOf: url.appendingPathComponent(path), encoding: .utf8)
    }

    func testBridgeUsesTheNamedNodeBeforeSearchingByPosition() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java")
        let start = try XCTUnwrap(java.range(of: "private AccessibilityNodeInfo sliderAt("))
        let end = try XCTUnwrap(java.range(of: "\n    }\n", range: start.upperBound..<java.endIndex))
        let body = String(java[start.lowerBound..<end.lowerBound])
        let named = try XCTUnwrap(body.range(of: "return named.node;"))
        let search = try XCTUnwrap(body.range(of: "getRootInActiveWindow()"))
        XCTAssertTrue(named.lowerBound < search.lowerBound)
        XCTAssertTrue(body.contains("if (!bounds.equals(named.bounds)) found.remove(i);"), "近くの別のつまみを代わりにしない")
        let refuse = try XCTUnwrap(body.range(of: "if (found.size() > 1) {"))
        let pick = try XCTUnwrap(body.range(of: "return found.get(0);"))
        XCTAssertTrue(refuse.lowerBound < pick.lowerBound)
    }

    func testUnnamedSliderWithARangeStaysInTheTree() throws {
        XCTAssertTrue(try source("AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java")
            .contains("return hasText || !node.resourceID.isEmpty() || node.hasRange;"))
    }

    /// 何も送っていない断りだけを言い換える(通信の失敗はそのまま出す)
    func testOnlyBridgeRefusalsAreReworded() {
        XCTAssertEqual(AndroidDriver.sliderStepRefusal(.staleRef(detail: "gone")), "gone")
        XCTAssertEqual(AndroidDriver.sliderStepRefusal(.badResponse(status: 422, body: "two")), "two")
        XCTAssertNil(AndroidDriver.sliderStepRefusal(.badResponse(status: 500, body: "x")))
    }

    func testDriverPassesThePreviousSlidersAndRewordsLateRefusals() throws {
        let driver = try source("Sources/FTAndroid/AndroidDriver.swift")
        let before = try XCTUnwrap(driver.range(of: "let before = lastSliders"))
        let set = try XCTUnwrap(driver.range(of: "$0.sliderSet(ref: ref"))
        XCTAssertTrue(before.lowerBound < set.lowerBound, "読み直しで上書きされる前に控える")
        XCTAssertTrue(driver.contains("identifier: identifier, wanted: wanted, before: before)"))
        XCTAssertTrue(driver.contains("catch let refusal as DriverError where sent"))
        XCTAssertTrue(try source("Sources/FTAndroid/AndroidDriver+TextInput.swift").contains("lastSliders = snapshot.elements"))
    }
}
