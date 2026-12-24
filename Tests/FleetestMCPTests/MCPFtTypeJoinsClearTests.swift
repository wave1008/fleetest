// ft_type の replace で、空と読めた欄を先に消さず、打つドライバに前の中身の確かめを任せること(DR-375)。DSL 側は ReplaceClearJoinTests

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPFtTypeJoinsClearTests: XCTestCase {

    private func run(value: String?, type: String = "textField", args: [String: Any],
                     joins: Bool = true, refuses: Bool = false, tapFirst: Int? = 1) async throws -> (cleared: Bool, clearFirst: [Bool]) {
        let driver = FakeDriver()
        driver.clearsEmptyFieldWhileTyping = joins
        driver.refusesClearFirst = refuses
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [ElementInfo(ref: 1, type: type, identifier: "f", label: nil, value: value, placeholder: "検索", enabled: true,
                                   frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 0, focused: true),
                       ElementInfo(ref: 2, type: "button", identifier: "new", label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 300, width: 300, height: 40), depth: 0)],
            truncatedCount: 0, keyboardFrame: FTRect(x: 0, y: 500, width: 400, height: 300))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        if args["ref"] == nil, let tapFirst { _ = try await server.call(tool: "ft_tap", args: ["ref": tapFirst]) }
        _ = try await server.call(tool: "ft_type", args: args)
        return (driver.calls.contains { $0.hasPrefix("clearInput") }, driver.typedClearFirst)
    }

    func testFieldThatReadsEmptyIsClearedByTheTypeRequest() async throws {
        for args in [["ref": 1, "text": "new"], ["text": "new"], ["ref": 1, "text": "new\n"]] as [[String: Any]] {
            let result = try await run(value: nil, args: args)
            XCTAssertFalse(result.cleared, "\(args)")
            XCTAssertEqual(result.clearFirst, [true], "\(args)")
        }
    }

    /// 対象なしの手は、ボタンを押して焦点が自動で入った欄・直前のタップが無い欄(Enter で次の行へ移った後)でも先に消さない
    func testTheFocusedFieldIsNotClearedFirstWithoutATapOnIt() async throws {
        for tapFirst in [2, nil] {
            let result = try await run(value: nil, args: ["text": "new"], tapFirst: tapFirst)
            XCTAssertFalse(result.cleared, "\(String(describing: tapFirst))")
            XCTAssertEqual(result.clearFirst, [true], "\(String(describing: tapFirst))")
            let held = try await run(value: "old", args: ["text": "new"], tapFirst: tapFirst)
            XCTAssertTrue(held.cleared, "\(String(describing: tapFirst))")
        }
    }

    func testOtherFormsStillClearSeparately() async throws {
        let forms: [(String?, String, [String: Any], Bool)] = [
            ("old", "textField", ["ref": 1, "text": "new"], true),
            (nil, "secureTextField", ["ref": 1, "text": "new"], true),
            (nil, "textField", ["ref": 1, "text": "a\nb"], true),
            (nil, "textField", ["ref": 1, "text": "new", "fastReplace": false], true),
            (nil, "textField", ["ref": 1, "text": "new"], false),
        ]
        for (value, type, args, joins) in forms {
            let result = try await run(value: value, type: type, args: args, joins: joins)
            XCTAssertTrue(result.cleared, "\(value ?? "nil") \(type) \(args) \(joins)")
            XCTAssertEqual(result.clearFirst, [false], "\(args)")
        }
    }

    /// 断りは何も送っていない = 読み直しから1回だけやり直し、2回目は先に消す
    func testARefusalIsRetriedWithASeparateClear() async throws {
        for args in [["ref": 1, "text": "new"], ["text": "new"]] as [[String: Any]] {
            let result = try await run(value: nil, args: args, refuses: true)
            XCTAssertTrue(result.cleared, "\(args)")
            XCTAssertEqual(result.clearFirst, [true, false], "\(args)")
        }
    }

    func testAppendNeverAsksToClear() async throws {
        let result = try await run(value: nil, args: ["ref": 1, "text": "new", "replace": false])
        XCTAssertFalse(result.cleared)
        XCTAssertEqual(result.clearFirst, [false])
    }
}
