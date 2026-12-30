import Foundation
import XCTest
@testable import FTCore

/// セレクタ無しの type でブリッジが応答に載せた注記(末尾が欄に残らなかった等)は、その type のステップの説明に載る。
/// 読まないと Android のドライバは読むまで持ち越すので、次の操作の説明に付き、次が検証なら消えた(40周目 phys F1・F2・alocal F1・amax F3)
final class RefLessTypeBridgeNoteTests: XCTestCase {
    private let note = "the field did not keep the last 1 character(s) written: read back \"765432\" after writing \"7654321\""

    func testRefLessTypeCarriesTheBridgeNoteOnItsOwnStep() async {
        let driver = NoteOnTypeDriver(note: note)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let typed = await executor.execute(FlowStep(action: "type", text: "7654321", timeout: 0.1))
        XCTAssertTrue(typed.status.isSuccess, "\(typed.status)")
        XCTAssertTrue(typed.driverFallback?.contains("did not keep the last 1 character") == true,
                      "type の説明に注記が無い: \(typed.driverFallback ?? "nil")")
        let tapped = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "key_1"), timeout: 0.1))
        XCTAssertFalse(tapped.driverFallback?.contains("did not keep") == true,
                       "type の注記が次の tap に持ち越された: \(tapped.driverFallback ?? "nil")")
    }

    /// 注入器が欄を読み返せた(注記がある)なら、木に焦点が無くても「どこにも行っていないかも」を並べない(41周目 phys F1)。
    /// 注記が無ければ従来どおり type-focus-not-reported を付ける
    func testReadBackNoteSuppressesTheNowhereWarning() async {
        let withNote = StepExecutor(driver: NoteOnTypeDriver(note: note, focused: false), isAndroid: true, tunables: RunTunables())
        let typed = await withNote.execute(FlowStep(action: "type", text: "7654321", timeout: 0.1))
        XCTAssertTrue(typed.status.isSuccess, "\(typed.status)")
        XCTAssertFalse(typed.notes.contains(.typeFocusNotReported), "読み返した注記と矛盾する: \(typed.notes)")
        let withoutNote = StepExecutor(driver: NoteOnTypeDriver(note: nil, focused: false), isAndroid: true, tunables: RunTunables())
        let plain = await withoutNote.execute(FlowStep(action: "type", text: "7654321", timeout: 0.1))
        XCTAssertTrue(plain.notes.contains(.typeFocusNotReported), "\(plain.notes)")
    }

    /// Android の pressEnter でドライバが控えた事実(木に無い欄へキーイベントで Enter を送った)は、その pressEnter のステップの説明に載る
    func testPressEnterCarriesTheDriverNoteOnAndroid() async {
        let enterNote = "Enter was sent as a key event: the focused field is not in the accessibility tree"
        let executor = StepExecutor(driver: NoteOnTypeDriver(note: enterNote), isAndroid: true, tunables: RunTunables())
        let pressed = await executor.execute(FlowStep(action: "pressEnter", timeout: 0.1))
        XCTAssertTrue(pressed.status.isSuccess, "\(pressed.status)")
        XCTAssertTrue(pressed.driverFallback?.contains("not in the accessibility tree") == true,
                      "pressEnter の説明に注記が無い: \(pressed.driverFallback ?? "nil")")
    }

    /// Android の消去でブリッジが載せた注記(キーボードを閉じて空かを読んだ等)は、その clearInput のステップの説明に載る(欄の指定の有無によらない)
    func testClearInputCarriesTheBridgeNoteOnItsOwnStep() async {
        let clearNote = "closed the keyboard (back key) to read the value back"
        for locator in [nil, FlowLocator(id: "field_otp")] {
            let driver = NoteOnTypeDriver(note: clearNote)
            driver.value = nil
            let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            let cleared = await executor.execute(FlowStep(action: "clearInput", locator: locator, timeout: 0.1))
            XCTAssertTrue(cleared.status.isSuccess, "\(cleared.status)")
            XCTAssertTrue(cleared.driverFallback?.contains(clearNote) == true,
                          "clearInput の説明に注記が無い: \(cleared.driverFallback ?? "nil")")
        }
    }

    /// iOS の pressEnter が 409 で typeDriver へ回った回も、typeDriver が控えた事実を回した事実に続けて載せる(type の経路と同じ形)
    func testPressEnterFallbackCarriesTheTypeDriverNote() async {
        let enterNote = "the settle wait after Enter hit its ceiling"
        let executor = StepExecutor(driver: EnterRefusingDriver(), typeDriver: NoteOnTypeDriver(note: enterNote),
                                    isAndroid: false, tunables: RunTunables())
        let pressed = await executor.execute(FlowStep(action: "pressEnter", timeout: 0.1))
        XCTAssertTrue(pressed.status.isSuccess, "\(pressed.status)")
        let fallback = pressed.driverFallback ?? ""
        XCTAssertTrue(fallback.contains("fell back to XCUITest") && fallback.contains(enterNote), fallback)
    }
}

/// 時刻ピッカーで「時」から「分」へ焦点が進まず、続くセレクタなしの type が前の文字を置き換えた回の注記
final class TypedOverPreviousTypeTests: XCTestCase {
    private func run(_ driver: TwoFieldDriver, _ steps: [FlowStep]) async -> [StepOutcome] {
        let executor = StepExecutor(driver: driver, isAndroid: driver.reportsFocus, tunables: RunTunables())
        var outcomes: [StepOutcome] = []
        for step in steps { outcomes.append(await executor.execute(step)) }
        for outcome in outcomes { XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)") }
        return outcomes
    }
    private func type(_ text: String, id: String? = nil, replace: Bool = true) -> FlowStep {
        var step = FlowStep(action: "type", locator: id.map { FlowLocator(id: $0) }, text: text, timeout: 0.1)
        step.replace = replace
        return step
    }

    func testReplacingTheTextThePreviousTypeEnteredIsNoted() async {
        let driver = TwoFieldDriver(advancesAfter: nil)
        let outcomes = await run(driver, [type("14"), type("05")])
        XCTAssertEqual(driver.values, ["05", ""], "偽のドライバが置き換えになっていない")
        XCTAssertFalse(outcomes[0].notes.contains(.typedOverPreviousType), "\(outcomes[0].notes)")
        XCTAssertTrue(outcomes[1].notes.contains(.typedOverPreviousType), "\(outcomes[1].notes)")
        // 前の手が欄を名指しした type でも同じ
        let named = await run(TwoFieldDriver(advancesAfter: nil), [type("14", id: "hour"), type("05")])
        XCTAssertTrue(named[1].notes.contains(.typedOverPreviousType), "\(named[1].notes)")
    }

    /// 木が焦点を出さない構成(iOS の Compose)では、消去の応答の申告(`OKResponse.clearedField`)で同じ注記を付ける
    func testTheBridgeReportOfTheClearedFieldStandsInForTheFocusOnTheTree() async {
        let driver = TwoFieldDriver(advancesAfter: nil, values: ["10", "30"], reportsFocus: false)
        let outcomes = await run(driver, [type("14"), type("05")])
        XCTAssertEqual(driver.values, ["05", "30"], "偽のドライバが置き換えになっていない")
        XCTAssertFalse(outcomes[0].notes.contains(.typedOverPreviousType), "\(outcomes[0].notes)")
        XCTAssertTrue(outcomes[1].notes.contains(.typedOverPreviousType), "\(outcomes[1].notes)")
        // 焦点が進んだ・進んだ先に元から同じ文字があった・申告が無いブリッジ
        for quiet in [TwoFieldDriver(advancesAfter: 2, values: ["10", "30"], reportsFocus: false),
                      TwoFieldDriver(advancesAfter: 2, values: ["10", "14"], reportsFocus: false),
                      TwoFieldDriver(advancesAfter: nil, values: ["10", "30"], reportsFocus: false, reportsClear: false)] {
            let last = await run(quiet, [type("14"), type("05")]).last!
            XCTAssertFalse(last.notes.contains(.typedOverPreviousType), "\(last.notes)")
        }
    }

    func testNothingIsNotedWhenTheTextIsNotLost() async {
        // 焦点が次の欄へ進んだ
        let driver = TwoFieldDriver(advancesAfter: 2)
        let advanced = await run(driver, [type("14"), type("05")])
        XCTAssertEqual(driver.values, ["14", "05"])
        // 焦点が進んだ先の欄に、元から同じ文字があった(14:14)
        let same = await run(TwoFieldDriver(advancesAfter: 2, values: ["", "14"]), [type("14"), type("05")])
        // 前から入っていた文字を置き換えただけ
        let filled = await run(TwoFieldDriver(advancesAfter: nil, values: ["99", ""]), [type("05")])
        // 間に tap を挟んで打ち直した
        let tapped = await run(TwoFieldDriver(advancesAfter: nil),
                               [type("14"), FlowStep(action: "tap", locator: FlowLocator(id: "hour"), timeout: 0.1), type("05")])
        // 欄を名指しした・追記した
        let named = await run(TwoFieldDriver(advancesAfter: nil), [type("14"), type("05", id: "hour")])
        let appended = await run(TwoFieldDriver(advancesAfter: nil), [type("14"), type("05", replace: false)])
        for outcomes in [advanced, same, filled, tapped, named, appended] {
            XCTAssertFalse(outcomes.last!.notes.contains(.typedOverPreviousType), "\(outcomes.last!.notes)")
        }
    }
}

/// 「時」「分」の2つの欄。`advancesAfter` 文字入ったら焦点が「分」へ進む(nil = 進まない)
private final class TwoFieldDriver: AppDriver {
    private let advancesAfter: Int?
    private(set) var values: [String]
    private var focus = 0
    /// false = 木に焦点を出さず、消した欄を消去の応答で申告する(`reportsClear` = false なら申告もしない)
    let reportsFocus: Bool
    private let reportsClear: Bool
    init(advancesAfter: Int?, values: [String] = ["", ""], reportsFocus: Bool = true, reportsClear: Bool = true) {
        self.advancesAfter = advancesAfter
        self.values = values
        self.reportsFocus = reportsFocus
        self.reportsClear = reportsClear
    }
    private func frame(_ i: Int) -> FTRect { FTRect(x: 10 + Double(i) * 150, y: 100, width: 100, height: 60) }

    func snapshot() async throws -> SnapshotResponse {
        let fields = ["hour", "minute"].enumerated().map { i, id in
            ElementInfo(ref: i + 1, type: "textField", identifier: id, label: nil, value: values[i], placeholder: nil,
                        enabled: true, frame: frame(i), depth: 1, focused: reportsFocus ? focus == i : nil)
        }
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 360, height: 800),
                                elements: fields, truncatedCount: 0)
    }
    func type(ref: Int?, text: String) async throws {
        if let ref { focus = ref - 1 }
        values[focus] += text
        if let advancesAfter, focus == 0, values[0].count >= advancesAfter { focus = 1 }
    }
    func clearInput(ref: Int?) async throws {
        let field = ref.map { $0 - 1 } ?? focus
        if !reportsFocus, reportsClear { ClearedFieldScope.report(ClearedFieldReport(text: values[field], frame: frame(field))) }
        values[field] = ""
    }
    func tap(ref: Int) async throws { focus = ref - 1 }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(x: Double, y: Double) async throws { focus = x < 135 ? 0 : 1 }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// pressEnter を 409(焦点の欄が in-app の扱えない種類)で断る primary
private final class EnterRefusingDriver: AppDriver {
    func snapshot() async throws -> SnapshotResponse {
        let field = ElementInfo(ref: 1, type: "textField", identifier: "field", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 10, y: 100, width: 300, height: 60), depth: 1, focused: true)
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: [field], truncatedCount: 0)
    }
    func pressEnter() async throws { throw DriverError.badResponse(status: 409, body: "not compose") }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// type の応答に注記を載せ、読んだら消える(AndroidDriver.lastActionNote と同じ規約)
private final class NoteOnTypeDriver: AppDriver {
    let note: String?
    let focused: Bool
    var value: String? = "765432"
    private var pending: String?
    init(note: String?, focused: Bool = true) { self.note = note; self.focused = focused }
    var lastActionNote: String? {
        defer { pending = nil }
        return pending
    }
    func snapshot() async throws -> SnapshotResponse {
        let field = ElementInfo(ref: 1, type: "textField", identifier: "field_otp", label: nil, value: value, placeholder: nil,
                                enabled: true, frame: FTRect(x: 10, y: 100, width: 300, height: 60), depth: 1, focused: focused)
        let key = ElementInfo(ref: 2, type: "button", identifier: "key_1", label: "1", value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 10, y: 400, width: 100, height: 60), depth: 1)
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: [field, key], truncatedCount: 0)
    }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}   // AndroidDriver の tap は type の注記を消さない(読むまで残る)
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws { pending = note }
    func pressEnter() async throws { pending = note }
    func clearInput(ref: Int?) async throws { pending = note }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}
