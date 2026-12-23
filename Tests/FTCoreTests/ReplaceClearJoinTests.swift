// replace で、空と読めた欄の消去を打鍵と1回の要求にまとめること(DR-375)。MCP 側は MCPFtTypeJoinsClearTests

import XCTest
@testable import FTCore

final class ReplaceClearJoinTests: XCTestCase {

    private func run(value: String?, located: Bool, joins: Bool = true, typeDriver: Bool = false,
                     fastReplace: Bool? = nil, replace: Bool = true, focused: Bool? = true,
                     others: [ElementInfo] = [], keyboard: Bool = true, refuses: Bool = false,
                     timeout: Double? = nil) async -> (passed: Bool, log: [String], clearFirst: [Bool], notes: [StepNote]) {
        let log = CallLog()
        let field = ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: value, placeholder: "検索",
                                enabled: true, frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: focused)
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field] + others])
        driver.clearsEmptyFieldWhileTyping = joins
        driver.refusesClearFirst = refuses
        driver.keyboardFrame = keyboard ? FTRect(x: 0, y: 500, width: 400, height: 300) : nil
        let other = typeDriver ? FakeAppDriver(name: "td", log: log, snapshotElements: [[field]]) : nil
        var step = located ? FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "new", replace: replace)
            : FlowStep(action: "type", text: "new", replace: replace)
        step.fastReplace = fastReplace
        step.timeout = timeout
        let executor = StepExecutor(driver: driver, typeDriver: other, isAndroid: false, tunables: RunTunables())
        let result = await executor.execute(step)
        var passed = false
        if case .passed = result.status { passed = true }
        return (passed, log.entries, driver.typedClearFirst, Array(executor.noteCodesThisStep))
    }

    func testFieldThatReadsEmptyIsClearedByTheTypeRequest() async {
        for located in [true, false] {
            let result = await run(value: nil, located: located)
            XCTAssertTrue(result.passed, "\(result.log)")
            XCTAssertFalse(result.log.contains { $0.contains("clearInput") }, "located=\(located) \(result.log)")
            XCTAssertEqual(result.clearFirst, [true], "located=\(located)")
        }
    }

    /// 欄に焦点が無い(押してから打つ)・ほかに入力欄がある(別の欄を消して打ちうる)ときは、先に消す
    func testUnfocusedFieldOrSeveralInputsClearSeparately() async {
        let other = ElementInfo(ref: 2, type: "secureTextField", identifier: "g", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 1, y: 60, width: 100, height: 20), depth: 0)
        for result in [await run(value: nil, located: true, focused: nil), await run(value: nil, located: true, others: [other]),
                       await run(value: nil, located: false, others: [other])] {
            XCTAssertTrue(result.log.contains { $0.contains("clearInput") }, "\(result.log)")
            XCTAssertFalse(result.clearFirst.contains(true), "\(result.log)")
        }
    }

    /// 中身がある・引き受けないドライバ・別の打つドライバがある・無効にした手は、従来どおり先に消す
    func testOtherFormsStillClearSeparately() async {
        for located in [true, false] {
            for result in [await run(value: "old", located: located), await run(value: nil, located: located, joins: false),
                           await run(value: nil, located: located, typeDriver: true),
                           await run(value: nil, located: located, fastReplace: false)] {
                XCTAssertTrue(result.log.contains { $0.contains("clearInput") }, "located=\(located) \(result.log)")
                XCTAssertFalse(result.clearFirst.contains(true), "located=\(located)")
            }
        }
    }

    /// 名指しの欄は、キーボードが出ていなければランナーが必ず断るので頼まない
    func testNamedFieldWithoutAKeyboardClearsSeparately() async {
        let result = await run(value: nil, located: true, keyboard: false)
        XCTAssertTrue(result.log.contains { $0.contains("clearInput") }, "\(result.log)")
        XCTAssertEqual(result.clearFirst, [false])
    }

    /// 断りは何も送っていない = 読み直しからやり直し、2回目は先に消す
    func testARefusalIsRetriedWithASeparateClear() async {
        for (located, timeout) in [(true, nil), (false, nil), (true, 0)] as [(Bool, Double?)] {
            let result = await run(value: nil, located: located, refuses: true, timeout: timeout)
            XCTAssertFalse(result.notes.contains(.staleRefRetried), "欄は動いていない")
            XCTAssertTrue(result.passed, "\(result.log)")
            XCTAssertEqual(result.clearFirst, [true, false], "located=\(located) \(result.log)")
            XCTAssertEqual(result.log.filter { $0.contains("clearInput") }.count, 1, "\(result.log)")
        }
    }

    /// 直前に消した欄 #f へ続けて打つ手が断られ、その間に別の欄 #g が焦点を取った形。やり直しも #f を名指しする(#g を消して打たない)
    func testTheRetryStillTargetsTheFieldTouchedBefore() async {
        func field(_ ref: Int, _ id: String, focused: Bool) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: id, label: nil, value: nil, placeholder: "検索", enabled: true,
                        frame: FTRect(x: 1, y: Double(ref) * 60, width: 100, height: 20), depth: 0, focused: focused ? true : nil)
        }
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(1, "f", focused: true)]])
        driver.clearsEmptyFieldWhileTyping = true
        driver.refusesClearFirst = true
        driver.elementsAfterRefusal = [field(1, "f", focused: false), field(2, "g", focused: true)]
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "f")))
        let before = log.entries.count
        _ = await executor.execute(FlowStep(action: "type", text: "new", replace: true))
        let sent = log.entries.dropFirst(before).filter { $0.contains("clearInput") || $0.contains("type(") }
        XCTAssertEqual(driver.typedClearFirst.first, true, "まとめて送った手が断られる形になっていること")
        XCTAssertFalse(sent.contains { $0.contains("clearInput(ref:nil") || $0.contains("ref:2") }, "\(sent)")
        XCTAssertTrue(sent.contains { $0.contains("clearInput(ref:1") }, "\(sent)")
    }

    /// 空の読みは placeholder と同じ文字列が入った欄も含む。その文字数を覆わないと前の中身が残る
    func testDeletesCoverAPlaceholderLongerThanTheBurst() {
        func field(_ placeholder: String?) -> ElementInfo {
            ElementInfo(ref: 1, type: "textField", identifier: nil, label: nil, value: nil, placeholder: placeholder, enabled: true,
                        frame: FTRect(x: 0, y: 0, width: 1, height: 1), depth: 0)
        }
        XCTAssertEqual(TypeReadback.deletesForEmptyReading(field("example@example.com"), invisibleContent: 8), 19)
        XCTAssertEqual(TypeReadback.deletesForEmptyReading(field("検索"), invisibleContent: 8), 8)
        XCTAssertEqual(TypeReadback.deletesForEmptyReading(field(nil), invisibleContent: 8), 8)
    }

    func testAppendNeverAsksToClear() async {
        for located in [true, false] {
            let result = await run(value: nil, located: located, replace: false)
            XCTAssertEqual(result.clearFirst, [false], "located=\(located) \(result.log)")
        }
    }
}
