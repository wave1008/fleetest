// `ft_type` / `ft_clear_input` の ref が入力欄でなく(`TypeReadback.isTextInput`)、かつ内側に
// ちょうど1つの入力欄を持つ容器でもない(`TapTargetGeometry.nonInputTypeTargetNote` が nil =
// 0個か2個以上)なら**撃つ前に拒否する**。撃つと、送信ボタンの ref なら押された**後**で読み返しが
// 失敗し(空のまま送信される)、in-app ブリッジなら焦点のある別の欄へ入って成功扱いになる。
// 容器(内側に入力欄が1つ)は警告のうえで撃つ。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPNonInputTargetRefusalTests: XCTestCase {

    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake },
                           recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.example.app",
            screen: FTRect(x: 0, y: 0, width: 390, height: 844),
            elements: [
                // ref 1: ボタン。内側に入力欄なし → 拒否されるべき
                ElementInfo(ref: 1, type: "button", identifier: "btn_submit", label: "Submit",
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 1, y: 1, width: 100, height: 40), depth: 1),
                // ref 2: 容器。内側に入力欄が2つ(どちらを指すか言えない)→ 拒否されるべき
                ElementInfo(ref: 2, type: "other", identifier: "wrap_two", label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: 50, width: 200, height: 80), depth: 1),
                ElementInfo(ref: 3, type: "textField", identifier: nil, label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: 50, width: 200, height: 40), depth: 2),
                ElementInfo(ref: 4, type: "textField", identifier: nil, label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: 90, width: 200, height: 40), depth: 2),
                // ref 5: 容器。内側に入力欄がちょうど1つ → 警告のうえで撃つ(従来どおり)
                ElementInfo(ref: 5, type: "other", identifier: "wrap_one", label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: 140, width: 200, height: 40), depth: 1),
                ElementInfo(ref: 6, type: "textField", identifier: "inner_field", label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: 140, width: 200, height: 40), depth: 2),
                // ref 7: 本物の入力欄 → 通常どおり
                ElementInfo(ref: 7, type: "textField", identifier: "search_box", label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: 190, width: 200, height: 40), depth: 1),
                // ref 8: 欄に重なる見出しの文字(RN の Paper)/ ref 9: どの欄にも重ならない文字
                ElementInfo(ref: 8, type: "staticText", identifier: "search_box-label", label: "数量",
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 10, y: 200, width: 60, height: 20), depth: 1),
                ElementInfo(ref: 9, type: "staticText", identifier: nil, label: "説明",
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 10, y: 300, width: 60, height: 20), depth: 1),
            ],
            truncatedCount: 0)
    }

    private func body(_ content: [[String: Any]]) -> String {
        content.compactMap { $0["text"] as? String }.joined()
    }

    // MARK: - ft_type

    func testTypeIntoAButtonWithNoInnerFieldIsRefusedBeforeFiring() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "hello"])
            XCTFail("入力欄でも容器でもない ref への type は拒否されるべき")
        } catch let error as MCPError {
            XCTAssertTrue(error.localizedDescription.contains("not a text field"),
                          error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("type(ref:1") },
                       "拒否したはずのボタンへ実際に type してしまった: \(driver.calls)")
    }

    func testTypeIntoAContainerWithTwoInnerFieldsIsRefused() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 2, "text": "hello"])
            XCTFail("入力欄を2つ持つ容器はどちらを指すか言えないので拒否されるべき")
        } catch let error as MCPError {
            XCTAssertTrue(error.localizedDescription.contains("not a text field"),
                          error.localizedDescription)
        }
    }

    /// **陰性対照**: 内側に入力欄がちょうど1つの容器は、従来どおり警告のうえで撃つ(拒否しない)
    func testTypeIntoAContainerWithExactlyOneInnerFieldStillFiresWithAWarning() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let result = try await server.call(tool: "ft_type", args: ["ref": 5, "text": "hello"])
        let text = body(result)
        XCTAssertTrue(text.contains("warning:"), text)
        XCTAssertTrue(text.contains("not a text field"), text)
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("type(ref:") }, "\(driver.calls)")
    }

    /// **陰性対照**: 本物の入力欄は警告も拒否も無く通常どおり
    func testTypeIntoARealTextFieldIsUnaffected() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let result = try await server.call(tool: "ft_type", args: ["ref": 7, "text": "hello"])
        let text = body(result)
        XCTAssertFalse(text.contains("not a text field"), text)
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("type(ref:") }, "\(driver.calls)")
    }

    /// 欄に重なる見出しの文字を指した type は、その欄へ打つ(同じ行が ft_batch・シナリオでは打てる)
    func testTypeIntoATextDrawnOverOneFieldGoesToThatField() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let text = body(try await server.call(tool: "ft_type", args: ["ref": 8, "text": "5"]))
        XCTAssertTrue(text.contains("is a text drawn over the input field [7]"), text)
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("type(ref:7") }, "\(driver.calls)")
        XCTAssertFalse(driver.calls.contains { $0.contains("(ref:8") }, "打つ前の消去も見出しの文字へ送らない: \(driver.calls)")
    }

    func testClearInputOnATextDrawnOverOneFieldGoesToThatField() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_clear_input", args: ["ref": 8])
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("clearInput(ref:7") }, "\(driver.calls)")
    }

    /// 欄の上に出たダイアログの文字は、裏の欄へ打たず・消さずに断る
    func testATextInsideADialogOverAFieldIsRefused() async throws {
        driver.snapshotResponse.elements += [
            ElementInfo(ref: 20, type: "other", identifier: "dialog", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 100, width: 300, height: 300), depth: 1),
            ElementInfo(ref: 21, type: "staticText", identifier: nil, label: "削除しますか", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 20, y: 200, width: 120, height: 20), depth: 2),
        ]
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        for (tool, args) in [("ft_type", ["ref": 21, "text": "5"] as [String: Any]), ("ft_clear_input", ["ref": 21])] {
            do {
                _ = try await server.call(tool: tool, args: args)
                XCTFail("\(tool): 裏の欄へ送った")
            } catch let error as MCPError {
                XCTAssertTrue(error.localizedDescription.contains("not a text field"), error.localizedDescription)
            }
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("type(") || $0.hasPrefix("clearInput(") }, "\(driver.calls)")
    }

    /// 対照: 欄に重ならない文字は従来どおり断る
    func testTypeIntoATextOverNoFieldIsRefused() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 9, "text": "5"])
            XCTFail("欄に重ならない文字への type は断るべき")
        } catch let error as MCPError {
            XCTAssertTrue(error.localizedDescription.contains("not a text field"), error.localizedDescription)
        }
    }

    // MARK: - ft_clear_input(同じ門)

    func testClearInputOnAButtonWithNoInnerFieldIsRefused() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        do {
            _ = try await server.call(tool: "ft_clear_input", args: ["ref": 1])
            XCTFail("入力欄でも容器でもない ref への clear は拒否されるべき")
        } catch let error as MCPError {
            XCTAssertTrue(error.localizedDescription.contains("not a text field"),
                          error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("clearInput(") }, "\(driver.calls)")
    }

    func testClearInputOnARealTextFieldIsUnaffected() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_clear_input", args: ["ref": 7])
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("clearInput(") }, "\(driver.calls)")
    }
}
