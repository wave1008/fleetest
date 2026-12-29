//: 中身を比べずに成功していた形(secure の否定・ラベルの無い要素の否定・桁の合わない日付・空の画像名・撮り直しの黙った退化)

import XCTest
@testable import FTCore

final class FalsePassRefusalTests: XCTestCase {
    private func field(type: String = "textField", label: String? = nil, value: String? = "hello") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "field", label: label, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
    }

    private func execute(_ assert: String, expected: String?, element: ElementInfo) async -> StepOutcome {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[element]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(assert: assert, locator: FlowLocator(id: "field"),
                                               expected: expected, timeout: 0))
    }

    // MARK: - 掴んだ値の初回判定

    func testHeldValueDoesNotPassANegativeAssertOnASecureField() {
        let secure = field(type: "secureTextField", value: "•••")
        XCTAssertNil(HeldElementAssert.satisfied(assert: "valueNotEquals", expected: "pw1", element: secure))
        XCTAssertNil(HeldElementAssert.satisfied(assert: "valueContainsNot", expected: "pw", element: secure))
        XCTAssertEqual(HeldElementAssert.satisfied(assert: "valueNotEquals", expected: "", element: secure), true,
                       "空でないことの確かめは伏せ字でも比べられる")
    }

    func testHeldValueLeavesAnEmptyLabelTextNegativeToTheDevicePath() {
        XCTAssertNil(HeldElementAssert.satisfied(assert: "textIsEmpty", expected: nil, element: field(label: "")))
        XCTAssertEqual(HeldElementAssert.satisfied(assert: "textNotEquals", expected: "x", element: field(label: "a")), true)
    }

    // MARK: - 端末の経路

    func testNegativeAssertReturnsTheResolvedElement() async {
        let outcome = await execute("textNotEquals", expected: "x", element: field(label: "Name"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.resolvedElement?.identifier, "field")
    }

    func testTextNegativeOnALabellessElementWithAValueIsNoted() async {
        for (assert, expected): (String, String?) in [("textNotEquals", "hello"), ("textContainsNot", "hello"),
                                                      ("textIsEmpty", nil)] {
            for type in ["textField", "secureTextField"] {
                let outcome = await execute(assert, expected: expected, element: field(type: type))
                guard case .passed = outcome.status else { return XCTFail("\(assert): \(outcome.status)") }
                XCTAssertTrue(outcome.notes.contains(.textAssertIgnoredValue), "\(assert) \(type)")
                XCTAssertTrue(outcome.driverFallback?.contains("has no label") == true, "レポートにも出す")
                XCTAssertFalse(outcome.driverFallback?.contains("hello") == true, "値は言わない")
            }
        }
    }

    /// id を外側の入れ物が持つ形(Flutter): 値は中の欄から読むので、伏せ字かどうかも中の欄で見る
    private func wrapped(_ assert: String, expected: String?, inner type: String, value: String) async -> StepOutcome {
        let box = ElementInfo(ref: 1, type: "other", identifier: "field", label: nil, value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
        let input = ElementInfo(ref: 2, type: type, identifier: nil, label: nil, value: value, placeholder: nil,
                                enabled: true, frame: FTRect(x: 5, y: 5, width: 90, height: 30), depth: 2)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[box, input]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(assert: assert, locator: FlowLocator(id: "field"), expected: expected, timeout: 0))
    }

    func testNegativeOnAWrapperOfASecureFieldIsRefused() async {
        for assert in ["valueNotEquals", "valueContainsNot"] {
            let outcome = await wrapped(assert, expected: "pw1", inner: "secureTextField", value: "•••")
            guard case .failed(let reason) = outcome.status else { XCTFail("\(assert): \(outcome.status)"); continue }
            XCTAssertTrue(reason.contains("secure field"), reason)
        }
        let plain = await wrapped("valueNotEquals", expected: "pw1", inner: "textField", value: "abc")
        guard case .passed = plain.status else { return XCTFail("\(plain.status)") }
        let positive = await wrapped("valueEquals", expected: "pw1", inner: "secureTextField", value: "•••")
        guard case .failed(let reason) = positive.status else { return XCTFail("\(positive.status)") }
        XCTAssertTrue(reason.contains("secure field"), reason)
    }

    func testTextNegativeOnALabellessWrapperIsNoted() async {
        let outcome = await wrapped("textNotEquals", expected: "abc", inner: "textField", value: "abc")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.textAssertIgnoredValue))
    }

    func testNoNoteWhenTheLabelOrTheValueDecides() async {
        for (assert, element) in [("textNotEquals", field(label: "Name")), ("textNotEquals", field(value: nil)),
                                  ("valueNotEquals", field())] {
            let outcome = await execute(assert, expected: "x", element: element)
            guard case .passed = outcome.status else { return XCTFail("\(assert): \(outcome.status)") }
            XCTAssertFalse(outcome.notes.contains(.textAssertIgnoredValue), assert)
        }
    }

    // MARK: - 日付書式

    private func matches(_ actual: String, _ format: String) -> Bool {
        LocatorResolver.matchedText(actual, expected: format, assert: "textMatchesDateFormat") != nil
    }

    func testDateFormatRequiresTheSameSpelling() {
        XCTAssertTrue(matches("2026/07/05", "yyyy/MM/dd"))
        for bad in ["2026/7/5", "26/7/5", " 2026/07/05", "2026/07/05 "] {
            XCTAssertFalse(matches(bad, "yyyy/MM/dd"), bad)
        }
        XCTAssertNil(LocatorResolver.matchedText("2026/7/5", expected: "yyyy/MM/dd", assert: "valueMatchesDateFormat"))
    }

    func testDateFormatWithATimeZoneSymbolOnlyNeedsToParse() {
        XCTAssertTrue(matches("2026-07-05T10:00:00+0000", "yyyy-MM-dd'T'HH:mm:ssZ"))
        XCTAssertTrue(matches("2026-07-05T10:00:00Z", "yyyy-MM-dd'T'HH:mm:ssX"))
        // 引用符の中の Z はただの文字 = 書き戻して比べる
        XCTAssertFalse(matches("2026-7-5Z", "yyyy-MM-dd'Z'"))
    }

    /// DateFormatter はミリ秒までしか持たない = 4桁以上の小数は書き戻しで 0 になる
    func testDateFormatWithMicrosecondsOnlyNeedsToParse() {
        XCTAssertTrue(matches("2026-07-05T10:00:00.123456", "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"))
        XCTAssertTrue(matches("10:00:00.123", "HH:mm:ss.SSS"))
        XCTAssertFalse(matches("9:00:00.123", "HH:mm:ss.SSS"), "3桁までは書き戻して比べる")
        XCTAssertFalse(matches("2026-7-5 SSSS", "yyyy-MM-dd 'SSSS'"), "引用符の中は数えない")
        XCTAssertFalse(matches("9:00:00.12x12", "HH:mm:ss.SS'x'SS"), "引用符を挟んだ S はつなげない")
    }

    func testDateFormatMismatchSaysTheWrittenBackText() async {
        let week = await execute("textMatchesDateFormat", expected: "YYYY/MM/dd", element: field(label: "2026/12/30"))
        guard case .failed(let reason) = week.status else { return XCTFail("\(week.status)") }
        XCTAssertTrue(reason.contains("2027/12/30") && reason.contains("use yyyy"), reason)
        let digits = await execute("textMatchesDateFormat", expected: "yyyy/MM/dd", element: field(label: "2026/7/5"))
        guard case .failed(let plain) = digits.status else { return XCTFail("\(digits.status)") }
        XCTAssertTrue(plain.contains("2026/07/05") && !plain.contains("use yyyy"), plain)
        let other = await execute("textMatchesDateFormat", expected: "yyyy/MM/dd", element: field(label: "abc"))
        guard case .failed(let unread) = other.status else { return XCTFail("\(other.status)") }
        XCTAssertFalse(unread.contains("read as a date"), unread)
    }

    /// 曜日が日付と合わない文字列の扱いは変えない(解釈できれば成功)
    func testDateFormatDoesNotCheckTheWeekday() {
        XCTAssertTrue(matches("2026/07/05 (Mon)", "yyyy/MM/dd (EEE)"))
        XCTAssertTrue(matches("Monday, July 05, 2026", "EEEE, MMMM dd, yyyy"))
        XCTAssertFalse(matches("2026/7/5 (Sun)", "yyyy/MM/dd (EEE)"))
    }

    /// iOS の時刻は AM の前が U+202F(NBSP の表記もある)
    func testDateFormatIgnoresTheKindOfSpace() {
        for space in ["\u{202F}", "\u{00A0}", " "] { XCTAssertTrue(matches("9:41\(space)AM", "h:mm a"), space.debugDescription) }
        XCTAssertFalse(matches("9:41  AM", "h:mm a"), "空白の個数は見る")
    }

    // MARK: - 画像の名前

    func testBlankImageNameFailsAsAnArgumentError() async {
        for name in ["", "  ", "[", "]", "[ ]"] {
            for step in [FlowStep(action: "findImage", expected: name, timeout: 0),
                         FlowStep(action: "findImages", expected: name, timeout: 0),
                         FlowStep(action: "existImage", expected: name, timeout: 0),
                         FlowStep(assert: "imageIs", locator: FlowLocator(id: "field"), expected: name, timeout: 0)] {
                let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[field()]])
                let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                let outcome = await executor.execute(step)
                guard case .failed(let reason) = outcome.status else { return XCTFail("\(name): \(outcome.status)") }
                XCTAssertTrue(reason.contains("image name"), reason)
                XCTAssertEqual(outcome.failureKind, .argumentRejected, reason)
            }
        }
    }

    func testBlankImageNameListsNoTemplateButAllTemplatesStillDoes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let label = root.appendingPathComponent("@i/[ON]", isDirectory: true)
        try FileManager.default.createDirectory(at: label, withIntermediateDirectories: true)
        try Data([1]).write(to: label.appendingPathComponent("a.png"))
        for name in ["", " ", "]"] {
            XCTAssertTrue(FindImage.templateFiles(label: name, classifierDirectory: root, isAndroid: false).isEmpty, name)
        }
        XCTAssertEqual(FindImage.templateFiles(label: "[ON]", classifierDirectory: root, isAndroid: false).count, 1)
        XCTAssertEqual(FindImage.allTemplateFiles(classifierDirectory: root, isAndroid: false).count, 1)
    }

    // MARK: - 判定の絵の撮り直し

    func testFailedWholeScreenCaptureIsNoted() async throws {
        let log = CallLog()
        let primary = FakeAppDriver(name: "inapp", log: log, screenshots: [Data([1])])
        let whole = FailingScreenshotDriver(name: "xcuitest")
        let executor = StepExecutor(driver: primary, fallbackDriver: whole, primaryCaptureOmitsSystemUI: true,
                                    isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let shot = try await executor.judgmentScreenshot(keyboardShown: true, phase: &phase)
        XCTAssertEqual(shot, Data([1]))
        XCTAssertTrue(executor.noteCodesThisStep.contains(.judgmentCaptureFellBack))
    }

    /// タイムゾーンの無い書式は、夏時間で飛ぶ時刻・日付も書式どおりと判定する
    func testDateFormatDoesNotDependOnTheHostTimeZone() {
        let saved = NSTimeZone.default
        defer { NSTimeZone.default = saved }
        for (zone, text, format) in [("America/New_York", "2026-03-08 02:30", "yyyy-MM-dd HH:mm"),
                                     ("America/Santiago", "2026/09/06", "yyyy/MM/dd")] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            XCTAssertTrue(LocatorResolver.matchesDateFormat(text, format: format), "\(zone) \(text)")
        }
    }
}

private final class FailingScreenshotDriver: AppDriver {
    let name: String
    init(name: String) { self.name = name }
    struct Failure: Error {}
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: name, osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func snapshot() async throws -> SnapshotResponse { throw Failure() }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { throw Failure() }
    func terminate() async throws {}
}
