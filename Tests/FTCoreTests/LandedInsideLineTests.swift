// 1行の欄への打ち足し(replace: false)が前の値の途中へ入った形。長い値の中心を叩くとそこにカーソルが立ち、
// 読み返しは欄の加工と読んで成功にしていた

import XCTest
@testable import FTCore

final class LandedInsideLineTests: XCTestCase {

    private func landed(_ prior: String, _ typed: String, _ actual: String) -> Bool {
        TypeReadback.landedInsideLine(prior: prior, typed: typed, actual: actual)
    }

    func testTextInTheMiddleIsReported() {
        XCTAssertTrue(landed("東京都千代田区丸の内一丁目九番一号", "三階", "東京都千代田区丸の内三階一丁目九番一号"))
        XCTAssertTrue(landed("hanako.yamada+onsen", "@example.com", "hanako.yamada+@example.comonsen"))
        XCTAssertTrue(landed("over the lazy dog", " end", "over the lazy end dog"))
        XCTAssertTrue(landed("090123456", "78", "09017823456"))
        XCTAssertTrue(landed("abcdef", "a", "abacdef"), "前の値にもある文字")
    }

    func testTheEndAndFormattingAreNotReported() {
        XCTAssertFalse(landed("abc", "d", "abcd"))
        XCTAssertFalse(landed("abc", "c", "abcc"), "末尾と見分けられない")
        XCTAssertFalse(landed("abc", "x", "xabc"), "先頭は plan の打ち直しが持つ")
        XCTAssertFalse(landed("100円", "5", "1005円"))
        XCTAssertFalse(landed("12.00", "5", "125.00"))
        XCTAssertFalse(landed("(090)", "1", "(0901)"), "後ろに残ったのは記号だけ")
        XCTAssertFalse(landed("1,234", "5", "12,345"), "前の値も変わっている")
        XCTAssertFalse(landed("abcd", "xy", "abxcd"), "本文が欠けている")
        XCTAssertFalse(landed("a\nb", "x", "ax\nb"), "複数行は landedBeforeEnd")
        XCTAssertFalse(landed("", "x", "x"))
        XCTAssertFalse(landed("abcd", "", "abcd"))
    }

    private func replaced(_ prior: String, _ typed: String, _ actual: String) -> Bool {
        TypeReadback.replacedInsideLine(prior: prior, typed: typed, actual: actual)
    }

    func testReplacingAPartOfTheValueIsReported() {
        let words = "abcd efgh ijkl mnop qrst uvwx abcd efgh ijkl mnop qrst uvwx"
        XCTAssertTrue(replaced(words, "de", "abcd efgh ijkl mnop qrst de abcd efgh ijkl mnop qrst uvwx"))
        XCTAssertTrue(replaced("東京都千代田区丸の内一丁目", "三階", "東京都三階丸の内一丁目"))
        XCTAssertTrue(replaced("one two three", "four five", "one four five three"), "打った文字のほうが長い")
        XCTAssertTrue(replaced("1234 5678 9012", "99", "1234 99 9012"))
        XCTAssertTrue(replaced("one two three", "ten", "one ten three"), "長さが変わらない")
    }

    func testFormattingLimitsAndWholeReplacementsAreNotReported() {
        for (prior, typed, actual) in [
            ("1,234", "5", "12,345"), ("1,234円", "5", "12,345円"), ("$1,234.00", "5", "$12,345.00"), ("$10.00", "5", "$5.00"),
            ("€10,00", "5", "€5,00"), ("約10円", "5", "約5円"),
            ("123456", "7", "123456"), ("abcabc", "c", "abcabc"), ("123456", "7", "234567"), ("112112", "2", "121122"),
            ("abcdef", "ghi", "abcdefg"), ("hello world", "X", "X"), ("hello world", "X", "X world"), ("hello world", "X", "hello X"),
            ("2026/MM/DD", "12", "2026/12/DD"), ("2026/月/日", "12", "2026/12/日"), ("1234 0000 0000", "5", "1234 5 0000"),
            ("090-____-____", "1", "090-1___-____"), ("teh end", "s", "the ends"), ("abc", "d", "abcd"),
            ("ab\ncd ef gh", "x", "ab\nx gh"), ("abcd", "", "ad"), ("", "x", "x"),
        ] {
            XCTAssertFalse(replaced(prior, typed, actual), "\(prior) + \(typed) → \(actual)")
        }
    }

    private final class Driver: AppDriver, @unchecked Sendable {
        var value = "東京都千代田区丸の内一丁目"
        var insertsAt: Int?
        var type = "textField"
        private(set) var typed: [String] = []
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [
                ElementInfo(ref: 1, type: type, identifier: "name", label: nil, value: value, placeholder: nil, enabled: true,
                            frame: FTRect(x: 20, y: 200, width: 300, height: 40), depth: 1)], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {
            typed.append(text)
            let text = type == "textField" && text.hasSuffix("\n") ? String(text.dropLast()) : text   // Return は値に残らない
            value.insert(contentsOf: text, at: value.index(value.startIndex, offsetBy: insertsAt ?? value.count))
        }
        func clearInput(ref: Int?) async throws { value = "" }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func append(_ driver: Driver, _ text: String = "三階") async -> StepOutcome {
        await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "type", locator: FlowLocator(id: "name"), text: text, timeout: 1))
    }

    func testATrailingReturnKeyDoesNotHideTheMisplacedText() async {
        let driver = Driver()
        driver.insertsAt = 5
        let outcome = await append(driver, "三階\n")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(message, TypeReadback.landedInsideLineMessage)
        XCTAssertEqual(driver.typed, ["三階\n"])
        let passed = await append(Driver(), "三階\n")
        XCTAssertTrue(passed.status.isSuccess, "\(passed.status)")
    }

    func testOnlyTheReturnKeyOfASingleLineFieldIsDropped() {
        func body(_ typed: String, _ type: String) -> String {
            TypeReadback.withoutReturnKey(typed, in: ElementInfo(ref: 1, type: type, identifier: nil, label: nil, value: nil, placeholder: nil,
                                                                 enabled: true, frame: FTRect(x: 0, y: 0, width: 1, height: 1), depth: 1))
        }
        XCTAssertEqual(body("a\n", "textField"), "a")
        XCTAssertEqual(body("a", "textField"), "a")
        XCTAssertEqual(body("a\n\n", "textField"), "a\n\n")
        XCTAssertEqual(body("a\nb\n", "textField"), "a\nb\n")
        XCTAssertEqual(body("a\n", "textView"), "a\n")
    }

    func testTheStepFailsWithoutTypingAgain() async {
        let driver = Driver()
        driver.insertsAt = 5
        let outcome = await append(driver)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(message, TypeReadback.landedInsideLineMessage)
        XCTAssertEqual(driver.typed, ["三階"])
        let end = Driver()
        let passed = await append(end)
        XCTAssertTrue(passed.status.isSuccess, "\(passed.status)")
    }

    /// ランナーは自分で欄を叩いた回だけ言う(書き手が途中を押してから打つ操作を落とさない)
    func testTheRunnerAsksOnlyAfterItsOwnTap() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runner = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertTrue(runner.contains("if tapped, retypes == 0, valueAtLastResend == nil,\n               TypeReadback.landedInsideLine("))
        XCTAssertTrue(runner.contains("if tapped, retypes == 0, valueAtLastResend == nil,\n               TypeReadback.replacedInsideLine("))
        XCTAssertEqual(runner.components(separatedBy: "cursorSentToEnd: cursorSentToEnd, tapped: tapped != nil)").count - 1, 2)
    }
}
