// 1文字入るたびにアプリが焦点を次の欄へ進める画面(桁ごとに欄が分かれた暗証番号・確認コード)。
// 欄を指定しない type が、進んだ先でなく叩いた欄へ戻って打ち終えた文字を消していた(緑のまま)

import XCTest
@testable import FTCore

final class AutoAdvancingFieldsTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        var values = ["", "", "", ""]
        var focus: Int?
        /// 叩いても焦点が動かない(Android の容器)
        var tapMovesFocus = true
        /// 打っても焦点の申告が変わらない
        var focusReportIsFrozen = false
        var reportsFocus = true
        var refusesNextType = false
        var ignoresClear = false
        var keyboardShown = false
        private(set) var snapshots = 0
        private(set) var typeRefs: [Int?] = []

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            snapshots += 1
            let elements = values.indices.map { i in
                ElementInfo(ref: i + 1, type: "textField", identifier: "d\(i + 1)", label: nil,
                            value: values[i].isEmpty ? nil : values[i], placeholder: nil, enabled: true,
                            frame: FTRect(x: 20 + 90 * Double(i), y: 200, width: 80, height: 40), depth: 1,
                            focused: reportsFocus && focus == i ? true : nil, inputEmpty: values[i].isEmpty ? true : nil)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0,
                                    keyboardFrame: keyboardShown ? FTRect(x: 0, y: 540, width: 402, height: 334) : nil)
        }
        func tap(ref: Int) async throws { if tapMovesFocus { focus = ref - 1 } }
        func tap(x: Double, y: Double) async throws { if tapMovesFocus { focus = Int((x - 20) / 90) } }
        func type(ref: Int?, text: String) async throws {
            if refusesNextType { refusesNextType = false; throw DriverError.badResponse(status: 500, body: "refused") }
            typeRefs.append(ref)
            guard let index = ref.map({ $0 - 1 }) ?? focus else { throw DriverError.badResponse(status: 409, body: "no focus") }
            values[index] += text
            if !focusReportIsFrozen { focus = min(index + 1, 3) }
        }
        func clearInput(ref: Int?) async throws {
            guard let index = ref.map({ $0 - 1 }) ?? focus else { throw DriverError.badResponse(status: 409, body: "no focus") }
            if !ignoresClear { values[index] = "" }
        }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: Driver, _ steps: [FlowStep], file: StaticString = #filePath, line: UInt = #line) async {
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        for step in steps {
            let outcome = await executor.execute(step)
            if case .passed = outcome.status { continue }
            XCTFail("\(step.action ?? "?") \(step.text ?? ""): \(outcome.status)", file: file, line: line)
        }
    }

    private func tap(_ id: String) -> FlowStep { FlowStep(action: "tap", locator: FlowLocator(id: id), timeout: 1) }
    private func type(_ text: String, into id: String? = nil, replace: Bool? = nil) -> FlowStep {
        FlowStep(action: "type", locator: id.map { FlowLocator(id: $0) }, text: text, timeout: 1, replace: replace)
    }

    func testEachCharacterGoesToTheFieldTheAppAdvancedTo() async {
        for replace in [nil, true, false] as [Bool?] {
            let driver = Driver()
            await run(driver, [tap("d1"), type("1", replace: replace), type("2", replace: replace),
                               type("3", replace: replace), type("4", replace: replace)])
            XCTAssertEqual(driver.values, ["1", "2", "3", "4"], "replace: \(String(describing: replace))")
        }
    }

    /// 欄を指定した type の続き。打つ前に別の欄に焦点があった回(打ち直し)も同じ
    func testAfterTypingIntoANamedField() async {
        for focusedBefore in [nil, 1] as [Int?] {
            let driver = Driver()
            driver.focus = focusedBefore
            await run(driver, [type("1", into: "d1"), type("2"), type("3")])
            XCTAssertEqual(driver.values, ["1", "2", "3", ""], "\(String(describing: focusedBefore))")
        }
    }

    func testStartingWithFocusOnTheNextField() async {
        let driver = Driver()
        await run(driver, [tap("d2"), tap("d1"), type("1"), type("2")])
        XCTAssertEqual(driver.values, ["1", "2", "", ""])
    }

    func testClearInputEmptiesTheFieldTheAppAdvancedTo() async {
        let driver = Driver()
        driver.values[1] = "9"
        await run(driver, [tap("d1"), type("1"), FlowStep(action: "clearInput")])
        XCTAssertEqual(driver.values, ["1", "", "", ""])
    }

    /// 進んだ先に従った後は叩いた欄を忘れる: 焦点が消えたら打ち終えた欄へ戻らず失敗する
    func testTheTappedFieldIsForgottenOnceTheAppMovedOn() async {
        let driver = Driver()
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        for step in [tap("d1"), type("1"), type("2")] { _ = await executor.execute(step) }
        driver.focus = nil
        let outcome = await executor.execute(type("3"))
        XCTAssertEqual(driver.values, ["1", "2", "", ""])
        if case .passed = outcome.status { XCTFail("入れ先が無いのに成功にした") }
    }

    /// 叩いても焦点が次の欄に残ったまま、先頭から打ち直す(Android で id が容器側に付く欄)。1回目は叩いた欄へ、2回目は進んだ先へ
    func testRetypingFromTheFirstFieldWhileFocusStaysOnTheNext() async {
        for replace in [nil, false] as [Bool?] {
            let driver = Driver()
            driver.focus = 1
            driver.tapMovesFocus = false
            await run(driver, [tap("d1"), type("1", replace: replace), type("2", replace: replace)])
            XCTAssertEqual(driver.values, ["1", "2", "", ""], "\(driver.typeRefs)")
        }
    }

    /// 送れなかった type は「打った」に数えない: 焦点が別の欄に残っていれば、次の type はなお叩いた欄へ。
    /// ドライバが投げた失敗と、欄を空にできず打たずに返した失敗の両方
    func testATypeThatFailedDoesNotCountAsTyped() async {
        for clearFails in [false, true] {
            let driver = Driver()
            driver.focus = 2
            driver.tapMovesFocus = false
            if clearFails { driver.values[0] = "9" }
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            _ = await executor.execute(tap("d1"))
            driver.refusesNextType = !clearFails
            driver.ignoresClear = clearFails
            if case .passed = await executor.execute(type("1", replace: clearFails)).status { XCTFail("前提: 失敗する") }
            XCTAssertEqual(driver.typeRefs, [], "前提: 打っていない")
            driver.ignoresClear = false
            _ = await executor.execute(type("1", replace: clearFails))
            XCTAssertEqual(driver.values, ["1", "", "", ""], "clearFails: \(clearFails)")
        }
    }

    /// 対照: まだ打っていない回は、別の欄の焦点に従わない
    func testBeforeTypingTheTappedFieldWins() async {
        let driver = Driver()
        driver.focus = 2
        driver.tapMovesFocus = false
        await run(driver, [tap("d1"), type("1")])
        XCTAssertEqual(driver.values, ["1", "", "", ""])
    }

    /// 対照: 焦点がどこにも出ない回は、打った欄へ戻る(キーボードを閉じた後の追記)
    func testNoFocusStillGoesBackToTheTappedField() async {
        let driver = Driver()
        driver.reportsFocus = false
        driver.focusReportIsFrozen = true
        await run(driver, [tap("d4"), type("1", replace: false), type("2", replace: false)])
        XCTAssertEqual(driver.values, ["", "", "", "12"])
        XCTAssertEqual(driver.typeRefs, [4, 4], "欄を名指さずに打った")
    }

    /// 焦点を木に出さない構成(Compose・Flutter の iOS in-app)でも、キーボードが出ていれば進んだ先へ打つ
    func testFieldsThatDoNotReportFocusFollowTheKeyboard() async {
        for first in [[tap("d1"), type("1")], [type("1", into: "d1")]] {
            let driver = Driver()
            driver.reportsFocus = false
            driver.keyboardShown = true
            await run(driver, first + [type("2"), type("3", replace: false)])
            XCTAssertEqual(driver.values, ["1", "2", "3", ""], "\(driver.typeRefs)")
        }
    }

    /// 上の構成で、キーボードを閉じた後は叩いた欄へ戻る(焦点に任せた回があっても忘れない)
    func testAfterTheKeyboardClosesTheTappedFieldIsStillKnown() async {
        let driver = Driver()
        driver.reportsFocus = false
        driver.keyboardShown = true
        driver.focusReportIsFrozen = true
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        for step in [tap("d4"), type("1", replace: false), type("2", replace: false)] { _ = await executor.execute(step) }
        driver.keyboardShown = false
        driver.focus = nil
        _ = await executor.execute(type("3", replace: false))
        XCTAssertEqual(driver.values, ["", "", "", "123"], "\(driver.typeRefs)")
    }

    /// 対照: 叩き直したら記録は最初から(前の欄の焦点を「アプリが進めた先」と読まない)
    func testANewTapStartsOver() async {
        let driver = Driver()
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        for step in [tap("d1"), type("1")] { _ = await executor.execute(step) }
        XCTAssertEqual(driver.focus, 1)
        driver.tapMovesFocus = false
        for step in [tap("d3"), type("7")] { _ = await executor.execute(step) }
        XCTAssertEqual(driver.values, ["1", "", "7", ""])
    }
}
