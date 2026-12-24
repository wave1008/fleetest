// ft_type の replace で、空と読めた欄を先に消さず、打つドライバに前の中身の確かめを任せること(DR-375)。DSL 側は ReplaceClearJoinTests

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPFtTypeJoinsClearTests: XCTestCase {

    private func run(value: String?, type: String = "textField", args: [String: Any],
                     joins: Bool = true, refuses: Bool = false, tapFirst: Int? = 1) async throws
        -> (cleared: Bool, clearFirst: [Bool], returnFollows: [Bool], enters: Bool) {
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
        return (driver.calls.contains { $0.hasPrefix("clearInput") }, driver.typedClearFirst, driver.typedReturnFollows,
                driver.calls.contains { $0.hasPrefix("pressEnter") })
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

    /// 続けて Enter を送る手は、それをブリッジへ伝える(前の中身が残り焦点が離れた回に、Enter を別の欄へ送らない)
    func testPressEnterIsToldToTheTypeRequest() async throws {
        for args in [["ref": 1, "text": "new"], ["text": "new"]] as [[String: Any]] {
            let enter = try await run(value: nil, args: args.merging(["pressEnter": true]) { $1 })
            XCTAssertEqual(enter.returnFollows, [true], "\(args)")
            XCTAssertTrue(enter.enters, "\(args)")
            let plain = try await run(value: nil, args: args)
            XCTAssertEqual(plain.returnFollows, [false], "\(args)")
        }
    }

    private func batchServer(typeError: Error? = nil) async throws -> (MCPServer, FakeDriver) {
        let driver = FakeDriver()
        driver.clearsEmptyFieldWhileTyping = true
        driver.typedTextVerified = true
        driver.typeError = typeError
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: nil, placeholder: "検索", enabled: true,
                                   frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 0, focused: true)],
            truncatedCount: 0, keyboardFrame: FTRect(x: 0, y: 500, width: 400, height: 300))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        return (server, driver)
    }

    /// ft_batch は次の手が分かるので、type の直後の pressEnter も同じに伝える
    func testABatchTellsTheTypeThatPressEnterFollows() async throws {
        for (steps, expected) in [("type '#f' 'new'; pressEnter", true), ("type 'new'; pressEnter", true), ("type '#f' 'new'", false),
                                  ("type '#f' 'new'; tap '#f'; pressEnter", false)] {
            let (server, driver) = try await batchServer()
            _ = try? await server.call(tool: "ft_batch", args: ["steps": steps])
            XCTAssertEqual(driver.typedClearFirst, [true], steps)
            XCTAssertEqual(driver.typedReturnFollows, [expected], steps)
        }
    }

    /// 入力が失敗で返ったら Enter を送らない
    func testAFailedTypeDoesNotPressEnter() async throws {
        let error = DriverError.badResponse(status: 422, body: "the text was typed, but Return was not pressed")
        for (tool, args) in [("ft_type", ["ref": 1, "text": "new", "pressEnter": true]), ("ft_batch", ["steps": "type '#f' 'new'; pressEnter"])]
            as [(String, [String: Any])] {
            let (server, driver) = try await batchServer(typeError: error)
            do { _ = try await server.call(tool: tool, args: args); XCTFail("\(tool) must fail") } catch {}
            XCTAssertEqual(driver.typedClearFirst, [true], tool)
            XCTAssertFalse(driver.calls.contains { $0.hasPrefix("pressEnter") }, "\(tool) \(driver.calls)")
        }
    }

    /// 前の中身が残った入力の後は、別の呼び出しの Enter も送らない(入力が失敗で返った回も)。欄を押す・置き換える・画面を移す手を挟めば送る
    func testEnterInALaterCallIsNotSentAfterALeftover() async throws {
        typealias Call = (tool: String, args: [String: Any])
        let enter: Call = ("ft_type", ["pressEnter": true])
        let typeRef: Call = ("ft_type", ["ref": 1, "text": "new"])
        func enters(_ first: Call, _ between: [Call] = [], last: Call? = nil, leftover: Bool = true, typeError: Error? = nil) async throws -> Bool {
            let (server, driver) = try await batchServer(typeError: typeError)
            driver.leavesLeftover = leftover
            _ = try? await server.call(tool: first.tool, args: first.args)
            driver.leavesLeftover = false
            driver.typeError = nil
            for call in between { _ = try? await server.call(tool: call.tool, args: call.args) }
            let before = driver.calls.count
            do {
                _ = try await server.call(tool: (last ?? enter).tool, args: (last ?? enter).args)
            } catch {
                XCTAssertTrue(error.localizedDescription.contains(TypeClearFirstScope.enterAfterLeftover), error.localizedDescription)
            }
            return driver.calls.dropFirst(before).contains { $0.hasPrefix("pressEnter") || $0.contains("y\n") }
        }
        let batch: Call = ("ft_batch", ["steps": "type '#f' 'new'"])
        let failed = DriverError.badResponse(status: 422, body: "x")
        for (name, sent) in [
            ("ft_type", try await enters(typeRef)), ("ref なし", try await enters(("ft_type", ["text": "new"]))),
            ("ft_batch", try await enters(batch)), ("ft_batch の Enter", try await enters(typeRef, last: ("ft_batch", ["steps": "pressEnter"]))),
            ("失敗した type", try await enters(("ft_type", ["ref": 1, "text": "new", "pressEnter": true]), typeError: failed)),
            ("snapshot を挟む", try await enters(typeRef, [("ft_snapshot", [:])])),
            ("追記を挟む", try await enters(typeRef, [("ft_type", ["text": "x", "replace": false])])),
            ("追記の改行", try await enters(typeRef, last: ("ft_type", ["text": "y\n", "replace": false]))),
            ("何も実行されなかったシナリオ", try await enters(typeRef, [("ft_run_scenario", ["id": "X.y", "project": "no-such-project"])])),
            ("Enter を2回", try await enters(typeRef, [enter])),
        ] { XCTAssertFalse(sent, name) }
        for (name, sent) in [
            ("残っていない", try await enters(typeRef, leftover: false)), ("ft_batch・残っていない", try await enters(batch, leftover: false)),
            ("欄を渡す", try await enters(typeRef, last: ("ft_type", ["ref": 1, "pressEnter": true]))),
            ("タップ", try await enters(typeRef, [("ft_tap", ["ref": 1])])),
            ("ft_batch のタップ", try await enters(typeRef, [("ft_batch", ["steps": "tap '#f'"])])),
            ("入力し直し", try await enters(typeRef, [typeRef])), ("スワイプ", try await enters(typeRef, [("ft_swipe", ["finger": "up"])])),
            ("戻る", try await enters(typeRef, [("ft_navigate", ["target": "back"])])),
        ] { XCTAssertTrue(sent, name) }
    }

    func testAppendNeverAsksToClear() async throws {
        let result = try await run(value: nil, args: ["ref": 1, "text": "new", "replace": false])
        XCTAssertFalse(result.cleared)
        XCTAssertEqual(result.clearFirst, [false])
    }
}
