// ft_type が入れ物(id を載せた包み)を指したとき、打つ ref は DSL と同じく中の欄にする(`TapTargetGeometry.typeRefElement`)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPTypeWrapperRefTests: XCTestCase {

    private static let screen = SnapshotResponse(
        sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
        elements: [
            ElementInfo(ref: 1, type: "other", identifier: "box", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 100, width: 320, height: 60), depth: 0),
            ElementInfo(ref: 2, type: "textField", identifier: nil, label: nil, value: "", placeholder: nil,
                        enabled: true, frame: FTRect(x: 10, y: 110, width: 300, height: 40), depth: 1),
        ], truncatedCount: 0)

    private func typeCalls(_ args: [String: Any]) async throws -> [String] {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: args.filter { $0.key == "platform" })
        _ = try await server.call(tool: "ft_type", args: args)
        return driver.calls.filter { $0.hasPrefix("type(") }
    }

    func testTypeFiresAtTheFieldInsideTheWrapper() async throws {
        let appended = try await typeCalls(["ref": 1, "text": "abc", "replace": false])
        XCTAssertEqual(appended, ["type(ref:2,text:abc)"])
    }

    func testReplaceFiresAtTheFieldInsideTheRelocatedWrapper() async throws {
        let replaced = try await typeCalls(["ref": 1, "text": "abc"])
        XCTAssertEqual(replaced, ["type(ref:2,text:abc)"])
    }

    /// Android はブリッジが包みの中心を叩いて欄へ焦点を移すので、包みの ref のまま(DSL と同じ)
    func testAndroidKeepsTheWrapperRef() async throws {
        let calls = try await typeCalls(["ref": 1, "text": "abc", "replace": false, "platform": "android"])
        XCTAssertEqual(calls, ["type(ref:1,text:abc)"])
    }

    /// Flutter は id を載せた other と欄が**同じ深さ・同じ枠で並ぶ**(子孫ではない)。断らず、警告も付けず、欄の ref へ打つ
    func testSiblingWrapperWithTheSameFrameIsNotRefused() async throws {
        let frame = FTRect(x: 16, y: 287, width: 370, height: 56)
        let driver = FakeDriver()
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [
                ElementInfo(ref: 1, type: "other", identifier: "field_number", label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: 3),
                ElementInfo(ref: 2, type: "textField", identifier: nil, label: "数量", value: "", placeholder: nil,
                            enabled: true, frame: frame, depth: 3),
            ], truncatedCount: 0)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let reply = try await server.call(tool: "ft_type", args: ["selector": "#field_number", "text": "12", "replace": false])
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("type(") }, ["type(ref:2,text:12)"])
        XCTAssertFalse("\(reply)".contains("typing into a container"), "\(reply)")
        _ = try await server.call(tool: "ft_clear_input", args: ["selector": "#field_number"])
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("clearInput(") }.count, 1, "\(driver.calls)")
    }

    /// 包みを指した追記でも、欄に入っていた値への連結を言う(値は包みでなく同じ枠の欄が持つ)
    func testAppendThroughASiblingWrapperReportsTheExistingValue() async throws {
        let frame = FTRect(x: 16, y: 287, width: 370, height: 56)
        func tree(_ value: String) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [
                ElementInfo(ref: 1, type: "other", identifier: "field_number", label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: 3),
                ElementInfo(ref: 2, type: "textField", identifier: nil, label: "数量", value: value, placeholder: nil,
                            enabled: true, frame: frame, depth: 3)], truncatedCount: 0)
        }
        let driver = FakeDriver()
        driver.snapshotResponse = tree("99")
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let reply = try await server.call(tool: "ft_type", args: ["selector": "#field_number", "text": "12", "replace": false])
        XCTAssertTrue("\(reply)".contains("99"), "\(reply)")
        XCTAssertFalse("\(reply)".contains("could not be read back"), "\(reply)")
    }
}
