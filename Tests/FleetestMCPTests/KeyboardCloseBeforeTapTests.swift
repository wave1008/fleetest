// キーボードの下の対象への ref の tap は、副作用なしで閉じてから撃つ(DR-195。DSL の tap と同じ)。閉じられなければ従来どおり断る(DR-41)

import XCTest
import FTCore
@testable import fleetest_mcp

final class KeyboardCloseBeforeTapTests: XCTestCase {

    private let button = ElementInfo(ref: 1, type: "button", identifier: "btn_bottom", label: "下のボタン", value: nil,
                                      placeholder: nil, enabled: true, frame: FTRect(x: 16, y: 700, width: 370, height: 48), depth: 1)

    private func screen(keyboard: Bool) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: [button], truncatedCount: 0,
                         keyboardFrame: keyboard ? FTRect(x: 0, y: 538, width: 402, height: 336) : nil)
    }

    /// 閉じる手段はプラットフォームの hideKeyboard と同じ(ここではドライバが閉じる Android の形で経路を見る)
    func testClosesTheKeyboardThenTaps() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = screen(keyboard: true)
        let closed = screen(keyboard: false)
        driver.onHideKeyboard = { [driver] in driver.snapshotResponse = closed }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: ["platform": "android"])
        let content = try await server.call(tool: "ft_tap", args: ["ref": 1, "platform": "android"])
        let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
        XCTAssertTrue(driver.calls.contains("hideKeyboard"), "\(driver.calls)")
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("tap(ref:") }, "\(driver.calls)")
        XCTAssertTrue(text.contains("closed first without sending Enter"), text)
        XCTAssertFalse(driver.calls.contains("pressEnter"), "Enter を送らない: \(driver.calls)")
    }

    /// 閉じたら対象ごと消えた(候補の一覧)ときも、閉じたことを言って断り、今の画面を添える
    func testSaysTheKeyboardWasClosedWhenTheTargetDisappearsWithIt() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = screen(keyboard: true)
        var gone = screen(keyboard: false)
        gone.elements[0].identifier = "btn_other"; gone.elements[0].label = "別のボタン"
        driver.onHideKeyboard = { [driver, gone] in driver.snapshotResponse = gone }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: ["platform": "android"])
        var message = ""
        do { _ = try await server.call(tool: "ft_tap", args: ["ref": 1, "platform": "android", "snapshotAfter": true]) }
        catch { message = error.localizedDescription }
        XCTAssertTrue(message.contains("the keyboard was closed first") && message.contains("no longer in the tree"), message)
        XCTAssertTrue(message.contains("id=btn_other"), message)
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(ref:") }, "\(driver.calls)")
    }

    func testStillRefusesWhenTheKeyboardStaysUp() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = screen(keyboard: true)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
            XCTFail("閉じられないのに撃った: \(driver.calls)")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("refusing to act on"), error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(ref:") }, "\(driver.calls)")
    }

    private func screenWithField(focused: Bool) -> SnapshotResponse {
        var response = screen(keyboard: true)
        var field = ElementInfo(ref: 2, type: "searchField", identifier: "search", label: nil, value: "駅", placeholder: nil,
                                enabled: true, frame: FTRect(x: 16, y: 300, width: 370, height: 44), depth: 1)
        field.focused = focused
        response.elements = [button, field]
        return response
    }

    private func tapUnderKeyboard(focused: Bool) async throws -> (message: String, calls: [String]) {
        let driver = FakeDriver()
        driver.snapshotResponse = screenWithField(focused: focused)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
            XCTFail("閉じられないのに撃った: \(driver.calls)")
            return ("", driver.calls)
        } catch { return (error.localizedDescription, driver.calls) }
    }

    /// 閉じるのを試して閉じなかった後は、同じ手を勧めない。焦点の欄があれば ft_hide_keyboard も同じ所で止まる
    func testDoesNotAdviseTheCloseItJustTried() async throws {
        let (message, calls) = try await tapUnderKeyboard(focused: true)
        XCTAssertTrue(message.contains("was tried and did not work"), message)
        XCTAssertFalse(message.contains("ft_hide_keyboard"), message)
        XCTAssertTrue(message.contains("ft_scroll_to"), message)
        XCTAssertFalse(calls.contains("home"), "\(calls)")
    }

    /// 焦点の欄が無ければ、Enter は勧めず、ft_hide_keyboard が使う別の手(ホームへ出て戻る)を言う。tap の途中ではアプリを離れない
    func testNamesTheWayOutOfAStrandedKeyboardWithoutLeavingTheApp() async throws {
        let (message, calls) = try await tapUnderKeyboard(focused: false)
        XCTAssertTrue(message.contains("No field in the tree reports keyboard focus"), message)
        XCTAssertTrue(message.contains("ft_hide_keyboard has one more way"), message)
        XCTAssertFalse(message.contains("pressEnter"), message)
        XCTAssertFalse(calls.contains("home"), "\(calls)")
    }

    func testHideKeyboardToolClosesAStrandedKeyboardByGoingHomeAndBack() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = screenWithField(focused: false)
        let closed = screen(keyboard: false)
        driver.onLifecycle = { [driver] in driver.snapshotResponse = closed }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let content = try await server.call(tool: "ft_hide_keyboard", args: [:])
        let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
        XCTAssertTrue(driver.calls.contains("home") && driver.calls.contains("activate(com.example)"), "\(driver.calls)")
        XCTAssertTrue(text.contains("did not terminate it"), text)
    }

    /// 閉じなかったとき、焦点の欄が無ければ Enter を勧めない(行き先が無くランナーが断る)
    func testHideKeyboardToolDoesNotAdviseEnterWhenNothingHasFocus() async throws {
        for focused in [true, false] {
            let driver = FakeDriver()
            driver.snapshotResponse = screenWithField(focused: focused)
            let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
            do {
                _ = try await server.call(tool: "ft_hide_keyboard", args: [:])
                XCTFail("閉じていないのに成功した")
            } catch {
                XCTAssertEqual(error.localizedDescription.contains("ft_type pressEnter: true"), focused, error.localizedDescription)
            }
        }
    }

    /// キーボードが出ていて焦点の欄が無い木では、閉じ方を言う。焦点の欄があれば(入力の途中)言わない
    func testKeyboardNoteNamesAMissingFocus() {
        XCTAssertTrue(MCPServer.keyboardCoverageNote(screenWithField(focused: false)).contains("no field in this tree reports keyboard focus"))
        XCTAssertFalse(MCPServer.keyboardCoverageNote(screenWithField(focused: true)).contains("keyboard focus"))
        XCTAssertEqual(MCPServer.keyboardCoverageNote(screen(keyboard: false)), "")
    }
}
