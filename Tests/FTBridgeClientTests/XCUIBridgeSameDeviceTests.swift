// in-app の相方の XCUITest を選ぶ判定。名前だけで同じ台と決めると、同名の Simulator が2台あるとき
// 別の台へ操作が届く

import XCTest
@testable import FTBridgeClient

final class XCUIBridgeSameDeviceTests: XCTestCase {

    func testUDIDDecidesWhenBothSidesKnowIt() {
        XCTAssertFalse(XCUIBridgeResolver.isSameDevice(name: "iPhone", udid: "A", otherName: "iPhone", otherUDID: "B"),
                       "同名でも udid が違えば別の台")
        XCTAssertTrue(XCUIBridgeResolver.isSameDevice(name: "iPhone", udid: "A", otherName: "iPhone", otherUDID: "A"))
    }

    func testNameIsUsedOnlyWhenEitherUDIDIsUnknown() {
        XCTAssertTrue(XCUIBridgeResolver.isSameDevice(name: "iPhone", udid: nil, otherName: "iPhone", otherUDID: "B"))
        XCTAssertTrue(XCUIBridgeResolver.isSameDevice(name: "iPhone", udid: "A", otherName: "iPhone", otherUDID: nil))
        XCTAssertFalse(XCUIBridgeResolver.isSameDevice(name: "iPhone", udid: nil, otherName: "iPad", otherUDID: nil))
    }

    /// 走査と起動の両方が判定を通り、MCP の直接経路の udid が申告を優先すること
    func testResolversGoThroughTheSharedJudgement() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let xcui = try source("Sources/FTBridgeClient/XCUIBridgeResolver.swift")
        XCTAssertFalse(xcui.contains("status.device == device"))
        XCTAssertFalse(xcui.contains("$0.name == device"))
        XCTAssertEqual(xcui.components(separatedBy: "isSameDevice(name: device, udid: udid,").count - 1, 2)
        XCTAssertTrue(try source("Sources/FTBridgeClient/ExploreDriverResolver.swift")
            .contains("let udid = status?.udid ?? "))
    }
}
