// 追記(replace: false)が置き換えになった回の判定(`AppendOverwrite`)と DSL の配線・キーボードの下の欄を OCR で判定しないこと

import XCTest
@testable import FTCore

final class AppendOverwriteTests: XCTestCase {

    private func field(_ value: String?, placeholder: String? = "単一行", type: String = "textField") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "f", label: nil, value: value, placeholder: placeholder,
                    enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 1, focused: true)
    }

    private func replaced(_ before: ElementInfo, _ typed: String, _ after: String) -> Bool {
        AppendOverwrite.replaced(before: before, typed: typed, after: field(after, placeholder: before.placeholder))
    }

    func testOnlyTheTypedTextRemainingIsAnOverwrite() {
        XCTAssertTrue(replaced(field("tate"), "X", "X"))
    }

    func testAppendedOrReformattedValuesAreNotAnOverwrite() {
        XCTAssertFalse(replaced(field("tate"), "X", "tateX"))
        XCTAssertFalse(replaced(field("tate"), "x", "X"))
        XCTAssertFalse(replaced(field("1"), "234", "1,234"))
        XCTAssertFalse(replaced(field("ab"), "cd", "ab"))
    }

    func testPriorValueThatCannotBeToldApartIsNotAnOverwrite() {
        // placeholder の申告なし(ヒントを value で返す欄)・placeholder と同値(空欄)
        XCTAssertFalse(replaced(field("宛先を入力", placeholder: nil), "X", "X"))
        XCTAssertFalse(replaced(field("単一行"), "X", "X"))
        XCTAssertFalse(replaced(field(nil), "X", "X"))
        // 前の値が本文と同じ・含まれる
        XCTAssertFalse(replaced(field("X"), "X", "X"))
        XCTAssertFalse(replaced(field("ab"), "abc", "abc"))
        // 1文字の欄(OTP 等)は古い字を捨てるのが正当。どちらかが2文字以上なら言う
        XCTAssertFalse(replaced(field("1"), "2", "2"))
        XCTAssertTrue(replaced(field("12"), "3", "3"))
        XCTAssertTrue(replaced(field("1"), "23", "23"))
        // 0 だけの数値は先頭の 0 を落とす整形
        XCTAssertFalse(replaced(field("0"), "5", "5"))
        XCTAssertFalse(replaced(field("••••", type: "secureTextField"), "X", "X"))
        XCTAssertFalse(replaced(field("tate"), "X\n", "X\n"))
    }

    private final class Driver: AppDriver, @unchecked Sendable {
        var typed = false
        var after = "X"
        var placeholder: String? = "単一行"
        var verifiesTypedText: Bool { true }
        /// 迂回の読みで同じ id の欄が2つに増え、枠も移る(前の ref が別の欄を指しうる)
        var losesFieldOnReread = false
        var supportsCacheBypass: Bool { losesFieldOnReread }
        func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
            guard bypassingCache, losesFieldOnReread else { return try await snapshot() }
            let fields = (0..<2).map { i in
                ElementInfo(ref: i + 1, type: "textField", identifier: "f", label: nil, value: "v\(i)", placeholder: placeholder, enabled: true,
                            frame: FTRect(x: 0, y: 300 + Double(i) * 200, width: 300, height: 40), depth: 1)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: fields, truncatedCount: 0)
        }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            let field = ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: typed ? after : "tate",
                                    placeholder: placeholder, enabled: true,
                                    frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 1, focused: true)
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [field], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { typed = true }
        func clearInput(ref: Int?) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: Driver, locator: FlowLocator?) async -> StepOutcome {
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(action: "type", locator: locator, text: "X", timeout: 1, replace: false))
    }

    func testBothTypeRoutesFailWhenTheAppendReplacedTheContent() async {
        for locator in [FlowLocator(id: "f"), nil] {
            let outcome = await run(Driver(), locator: locator)
            guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(message.contains("earlier content is gone"), message)
        }
    }

    func testBothTypeRoutesPassWhenTheContentWasKept() async {
        for locator in [FlowLocator(id: "f"), nil] {
            let driver = Driver()
            driver.after = "tateX"
            let outcome = await run(driver, locator: locator)
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); continue }
        }
    }

    /// 打つ直前の撮り直しで欄を決められなければ、番号のずれた前の ref で打たない
    func testAppendDoesNotTypeWithAStaleRefWhenTheFieldIsLostOnReread() async {
        let driver = Driver()
        driver.losesFieldOnReread = true
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "X", timeout: 1, replace: false))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(driver.typed, message.description)
        XCTAssertTrue(message.contains("nothing was typed"), message.description)
    }

    private func keyboardSnapshot(keyboardY: Double?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [], truncatedCount: 0,
                         keyboardFrame: keyboardY.map { FTRect(x: 0, y: $0, width: 400, height: 300) })
    }

    func testFieldUnderTheKeyboardIsNotJudged() {
        let frame = FTRect(x: 0, y: 500, width: 300, height: 40)
        XCTAssertTrue(KeyboardWait.overlaps(frame, in: keyboardSnapshot(keyboardY: 450)))
        XCTAssertTrue(KeyboardWait.overlaps(frame, in: keyboardSnapshot(keyboardY: 530)))
        XCTAssertFalse(KeyboardWait.overlaps(frame, in: keyboardSnapshot(keyboardY: 540)))
        XCTAssertFalse(KeyboardWait.overlaps(frame, in: keyboardSnapshot(keyboardY: nil)))
        // 画面の外に申告された隠れたキーボード
        XCTAssertFalse(KeyboardWait.overlaps(FTRect(x: 0, y: 820, width: 300, height: 40),
                                                          in: keyboardSnapshot(keyboardY: 800)))
    }

    func testTheOCRCheckConsultsTheKeyboard() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+TypedEchoOCR.swift"), encoding: .utf8)
        let guardRange = try XCTUnwrap(source.range(of: "if KeyboardWait.overlaps(frame, in: after)"))
        let shot = try XCTUnwrap(source.range(of: "judgmentScreenshot("))
        XCTAssertLessThan(guardRange.lowerBound, shot.lowerBound)
    }
}
