// replace で、空と読めた欄を先に消さず、打つドライバに前の中身の確かめを任せること(DR-375)。MCP 側は MCPFtTypeJoinsClearTests

import XCTest
@testable import FTCore

final class ReplaceClearJoinTests: XCTestCase {

    private func run(value: String?, located: Bool, joins: Bool = true, typeDriver: Bool = false,
                     fastReplace: Bool? = nil, replace: Bool = true, text: String = "new", focused: Bool? = true,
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
        var step = located ? FlowStep(action: "type", locator: FlowLocator(id: "f"), text: text, replace: replace)
            : FlowStep(action: "type", text: text, replace: replace)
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

    /// 画面にほかの入力欄があっても任せる(リマインダーの題名とメモ)。末尾の改行は読み返しの後に送るので任せてよく、
    /// XCUITest が引き受けた手は、改行があっても typeDriver へ回さない(回すと前の中身を見ずに追記する)
    func testOtherInputsATrailingNewlineAndATypeDriverDoNotForceAClear() async {
        for located in [true, false] {
            for result in [await run(value: nil, located: located, others: [other("g")]), await run(value: nil, located: located, typeDriver: true),
                           await run(value: nil, located: located, text: "new\n"),
                           await run(value: nil, located: located, typeDriver: true, text: "new\n")] {
                XCTAssertTrue(result.passed, "\(result.log)")
                XCTAssertFalse(result.log.contains { $0.contains("clearInput") || $0.hasPrefix("td.") }, "located=\(located) \(result.log)")
                XCTAssertEqual(result.clearFirst, [true], "located=\(located)")
            }
        }
    }

    private func other(_ id: String) -> ElementInfo {
        ElementInfo(ref: 2, type: "textField", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 1, y: 60, width: 100, height: 20), depth: 0)
    }

    /// 欄に焦点が無い(叩いて画面が替わりうる)・読み返しで1つに決まらない・打った後に前の中身を確かめられない本文は、先に消す
    func testUnfocusedOrUncheckableFormsClearSeparately() async {
        for result in [await run(value: nil, located: true, focused: nil), await run(value: nil, located: false, others: [other("f")]),
                       await run(value: nil, located: true, text: "a\nb"), await run(value: nil, located: true, text: "  "),
                       await run(value: nil, located: true, text: String(repeating: "k", count: 257))] {
            XCTAssertTrue(result.log.contains { $0.contains("clearInput") }, "\(result.log)")
            XCTAssertFalse(result.clearFirst.contains(true), "\(result.log)")
        }
    }

    /// 中身がある・引き受けないドライバ・無効にした手は、従来どおり先に消す
    func testOtherFormsStillClearSeparately() async {
        for located in [true, false] {
            for result in [await run(value: "old", located: located), await run(value: nil, located: located, joins: false),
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

    /// ボタンを押して焦点が自動で入った欄(叩いた要素の外の欄)でも、ロケータ無しの手は先に消さない(リマインダーの「新規」)
    func testAFieldFocusedByAButtonIsNotClearedFirst() async {
        let log = CallLog()
        let field = ElementInfo(ref: 1, type: "textField", identifier: nil, label: "タイトル", value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 1, y: 60, width: 100, height: 20), depth: 0, focused: true)
        let button = ElementInfo(ref: 2, type: "button", identifier: "new", label: nil, value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 1, y: 300, width: 100, height: 20), depth: 0)
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field, button]])
        driver.clearsEmptyFieldWhileTyping = true
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "new")))
        _ = await executor.execute(FlowStep(action: "type", text: "new", replace: true))
        XCTAssertFalse(log.entries.contains { $0.contains("clearInput") }, "\(log.entries)")
        XCTAssertEqual(driver.typedClearFirst, [true])
    }

    /// 打つ前からの中身が見えたか。空白だけの中身は打つと一緒に読める(4つのフレームワークで実測した形)
    func testLeftoverIsSeenInTheValueReadBack() {
        for (typed, actual) in [("abc", "   abc"), ("abc", "abc  "), ("abc", "\u{3000}abc"), ("abc", "検索abc"), ("abc", "   ab"), ("abc", "   "),
                                (" abc", "   abc"), ("abc", "ab   "), ("abc", "検索ab"), ("abc", "検索ABC"), ("abc", "   ABC"),
                                (" abc", "    ABC"), (" abc", "    ab"), ("abc ", "ABC   ")] {
            XCTAssertTrue(TypeReadback.holdsLeftover(typed: typed, actual: actual, placeholder: "検索", whitespaceWasReadable: false), "\(typed) \(actual)")
        }
        for (typed, actual) in [("abc", "abc"), ("abc", ""), ("abc", "ab"), ("1000", "1,000"), (" abc", " abc"), (" abc", " ab"), ("100", "$100.00"),
                                ("abc", "ABC"), ("ab c", "ab "), ("abc", "abcabc"), ("検索x", "検索X")] {
            XCTAssertFalse(TypeReadback.holdsLeftover(typed: typed, actual: actual, placeholder: "検索", whitespaceWasReadable: false), "\(typed) \(actual)")
        }
    }

    /// 空白だけの値が打つ前に読める欄では、本文の前後に増えただけの空白はアプリが足したもの。欠け・大文字化が重なった値と placeholder と同じ文字列は、どの欄でも前の中身
    func testWhitespaceIsNotLeftoverWhereItWasReadable() {
        for actual in ["   abc", "abc ", "\u{3000}abc", " abc ", "abc\u{3000}"] {
            XCTAssertFalse(TypeReadback.holdsLeftover(typed: "abc", actual: actual, placeholder: "検索", whitespaceWasReadable: true), actual)
        }
        for actual in ["検索abc", "abc検索", "検索ab", "検索ABC", "   ab", "ab  ", "   ABC", "ABC "] {
            XCTAssertTrue(TypeReadback.holdsLeftover(typed: "abc", actual: actual, placeholder: "検索", whitespaceWasReadable: true), actual)
        }
    }

    /// placeholder が空白だけの欄は、同じ空白が入っていても空と読めるので、空白も前の中身とみなす
    func testWhitespaceIsLeftoverWhenThePlaceholderIsWhitespace() {
        XCTAssertTrue(TypeReadback.holdsLeftover(typed: "abc", actual: " abc", placeholder: " ", whitespaceWasReadable: true))
        for placeholder in [nil, "", "検索"] {
            XCTAssertFalse(TypeReadback.holdsLeftover(typed: "abc", actual: " abc", placeholder: placeholder, whitespaceWasReadable: true))
        }
    }

    /// 出どころの照会は、本物の UIKit の欄と分からないときだけ。CMP・自前描画・不明は読めない側
    func testWhereWhitespaceOnlyValuesAreReadable() {
        for axClass in ["UITextField", "UITextView", "UISearchTextField", "UISearchBarTextField"] {
            XCTAssertTrue(TypeReadback.whitespaceOnlyValueIsReadable(axClass: axClass, renderer: { XCTFail("asked for \(axClass)"); return nil }()))
        }
        for (renderer, readable) in [("flutter", true), ("web", true), ("compose", false), ("uikitCustom", false), ("uikit", false), (nil, false)] {
            for axClass in ["UIAccessibilityElement", "NSObject", nil] {
                XCTAssertEqual(TypeReadback.whitespaceOnlyValueIsReadable(axClass: axClass, renderer: renderer), readable, "\(renderer ?? "nil")")
            }
        }
    }

    /// ランナーは単体で動かせないので配線をソースで見る: 前の中身を消せずに残した回は、2か所(ref あり・焦点の欄)とも末尾の改行を送らず、
    /// 応答の印で知らせる。印は /type ごとに戻す
    func testTheRunnerWithholdsTheReturnAndReportsTheLeftover() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "try performTypeReadback(").count - 1, 2)
        XCTAssertEqual(source.components(separatedBy: "if hasTrailingNewline, !typeLeftLeftover {").count - 1, 2)
        XCTAssertEqual(source.components(separatedBy: "if hasTrailingNewline").count - 1, 2)
        XCTAssertTrue(source.contains("nodeLink: req.ref.flatMap { refNodeLinks[$0] },"))
        XCTAssertTrue(source.contains("nodeLink: captured.nodeLinks[target.ref],"))
        XCTAssertTrue(source.contains("if leftoverNotCleared {\n            typeLeftLeftover = true"))
        XCTAssertTrue(source.contains("typeLeftLeftover = false\n        let note = try inputQuiescence"))
        XCTAssertTrue(source.contains("leftoverNotCleared: typeLeftLeftover ? true : nil"))
    }

    /// 直前の type が前の中身を消せずに残したら、続く pressEnter は送らずに失敗にする(検証・追記を挟んでも同じ)。
    /// 触る操作・置き換える type・画面を移すコマンドを挟んだら、これまでどおり送る
    func testPressEnterIsNotSentRightAfterALeftover() async {
        func enterPassed(leftover: Bool = true, located: Bool = true, between: FlowStep? = nil, forget: Bool = false) async -> (passed: Bool, sent: Bool) {
            let log = CallLog()
            let field = ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: true)
            let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
            driver.clearsEmptyFieldWhileTyping = true
            driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
            driver.leavesLeftover = leftover
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            let typed = await executor.execute(located ? FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "new", replace: true)
                : FlowStep(action: "type", text: "new", replace: true))
            XCTAssertTrue(typed.status.isSuccess)
            XCTAssertEqual(driver.typedClearFirst, [true])
            driver.leavesLeftover = false
            if let between { _ = await executor.execute(between) }
            if forget { executor.forgetLastInteraction() }
            let enter = await executor.execute(FlowStep(action: "pressEnter"))
            return (enter.status.isSuccess, log.entries.contains("primary.pressEnter"))
        }
        for blocked in [await enterPassed(), await enterPassed(located: false),
                        await enterPassed(between: FlowStep(assert: "exists", locator: FlowLocator(id: "f"))),
                        await enterPassed(between: FlowStep(action: "type", text: "x", replace: false))] {
            XCTAssertFalse(blocked.passed)
            XCTAssertFalse(blocked.sent)
        }
        for sent in [await enterPassed(leftover: false), await enterPassed(forget: true),
                     await enterPassed(between: FlowStep(action: "tap", locator: FlowLocator(id: "f"))),
                     await enterPassed(between: FlowStep(action: "type", text: "x", replace: true))] {
            XCTAssertTrue(sent.passed)
            XCTAssertTrue(sent.sent)
        }
    }

    /// hideKeyboard が最後の手段で送る Enter と、追記の改行も、前の中身が残った後は送らない。残っていなければ送る
    func testOtherEntersAreNotSentAfterALeftoverEither() async {
        for (step, sentCall) in [(FlowStep(action: "hideKeyboard"), "primary.pressEnter"),
                                 (FlowStep(action: "type", text: "y\n", replace: false), "primary.type(ref:nil)")] {
            for leftover in [true, false] {
                let log = CallLog()
                let field = ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: nil, placeholder: nil, enabled: true,
                                        frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: true)
                let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
                driver.clearsEmptyFieldWhileTyping = true
                driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
                driver.afterPressEnter = { driver.keyboardFrame = nil }
                driver.leavesLeftover = leftover
                let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                _ = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "new", replace: true))
                let before = log.entries.count
                let outcome = await executor.execute(step)
                let sent = log.entries.dropFirst(before).contains(sentCall)
                XCTAssertEqual(sent, !leftover, "\(step.action ?? "") \(log.entries)")
                XCTAssertEqual(outcome.status.isSuccess, !leftover, "\(outcome.status)")
                if leftover { XCTAssertTrue(outcome.status.failureMessage?.contains(TypeClearFirstScope.enterAfterLeftover) == true) }
            }
        }
    }

    /// 結合文字は delete 1本で1つずつ、絵文字は合成でも1本で消える(iOS で実測)
    func testDeletesToEmptyMatchesWhatOneDeleteRemoves() {
        XCTAssertEqual(TypeReadback.deletesToEmpty("abc"), 3)
        XCTAssertEqual(TypeReadback.deletesToEmpty("  กี่"), 5)
        for emoji in ["👨‍👩‍👧", "🇯🇵", "👍🏽", "❤️", "1️⃣", "🙂"] { XCTAssertEqual(TypeReadback.deletesToEmpty("a1" + emoji), 3, emoji) }
    }

    /// 任せた手が 409 で typeDriver へ移っても、前の中身の確かめを付ける(付けないと黙って追記になる)
    func testTheFallbackAfterA409StillAsksToClear() async {
        let log = CallLog()
        let field = ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: true)
        func fake(_ name: String) -> FakeAppDriver {
            let driver = FakeAppDriver(name: name, log: log, snapshotElements: [[field]])
            driver.clearsEmptyFieldWhileTyping = true
            driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
            return driver
        }
        let primary = fake("primary"), other = fake("td")
        primary.typeError = DriverError.badResponse(status: 409, body: "no focus")
        let executor = StepExecutor(driver: primary, typeDriver: other, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "new", replace: true))
        XCTAssertEqual(other.typedClearFirst, [true], "\(log.entries)")
    }

    /// 断られたやり直しが失敗しても、次の手はまた任せる
    func testAFailedRetryDoesNotStopTheNextTypeFromJoining() async {
        let log = CallLog()
        let field = ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: true)
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
        driver.clearsEmptyFieldWhileTyping = true
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.refusesClearFirst = true
        driver.clearInputError = DriverError.badResponse(status: 422, body: "the field went away while it was being cleared")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        for located in [true, false] {
            let step = located ? FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "new", replace: true)
                : FlowStep(action: "type", text: "new", replace: true)
            driver.refusesClearFirst = true
            _ = await executor.execute(step)
            driver.refusesClearFirst = false
            let before = driver.typedClearFirst.count
            _ = await executor.execute(step)
            XCTAssertEqual(Array(driver.typedClearFirst.dropFirst(before)), [true], "located=\(located) \(log.entries)")
        }
    }

    /// 判定の後に打つ先が `clearFirst` を読まないドライバへ替わったら、打たずに断る
    func testTheScopeRefusesADriverThatDoesNotReadIt() async throws {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
        do {
            try await TypeClearFirstScope.typing(clearFirst: true, replacing: true, with: driver) { XCTFail("must not type") }
            XCTFail("must refuse")
        } catch is ClearFirstRefused {}
        try await TypeClearFirstScope.typing(clearFirst: false, replacing: false, with: driver) {}
    }

    func testOnlyTextWhoseLeftoverCanBeReadBackIsTypedFirst() {
        for text in ["abc", "abc\n", " abc", String(repeating: "k", count: 256)] {
            XCTAssertTrue(TypeReadback.canCheckLeftoverAfterTyping(text), text)
        }
        XCTAssertFalse(TypeReadback.holdsLeftover(typed: "abc", actual: "xabc", placeholder: nil, whitespaceWasReadable: false))
        for text in ["", "\n", "  ", "  \n", "a\nb", "a\n\n", "a\r\n", String(repeating: "k", count: 257)] {
            XCTAssertFalse(TypeReadback.canCheckLeftoverAfterTyping(text), text)
        }
    }

    func testReadsEmptyNeedsOneMatchingInputField() {
        func field(_ type: String = "textField", id: String? = nil, y: Double = 0, value: String? = nil) -> ElementInfo {
            ElementInfo(ref: 1, type: type, identifier: id, label: nil, value: value, placeholder: "検索", enabled: true,
                        frame: FTRect(x: 0, y: y, width: 10, height: 10), depth: 0)
        }
        XCTAssertTrue(TypeReadback.readsEmpty(field(), in: [field(), field(y: 20, value: "x")]))
        XCTAssertTrue(TypeReadback.readsEmpty(field(), in: [field(value: "検索")]), "placeholder と同じ値は未入力と読む")
        XCTAssertFalse(TypeReadback.readsEmpty(field(), in: [field(value: "x")]))
        XCTAssertFalse(TypeReadback.readsEmpty(field(), in: [field(y: 20)]), "居ない")
        XCTAssertFalse(TypeReadback.readsEmpty(field(id: "f"), in: [field(id: "f"), field(id: "f", y: 20)]), "曖昧")
        XCTAssertFalse(TypeReadback.readsEmpty(field("secureTextField"), in: [field("secureTextField")]))
        XCTAssertFalse(TypeReadback.readsEmpty(field("other"), in: [field("other")]))
    }

    func testAppendNeverAsksToClear() async {
        for located in [true, false] {
            let result = await run(value: nil, located: located, replace: false)
            XCTAssertEqual(result.clearFirst, [false], "located=\(located) \(result.log)")
        }
    }
}
