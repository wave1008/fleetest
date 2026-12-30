// domInterop(Compose/Flutter ホストの WebView)の入力が**届かなかったときに気付く**ことを守る。
//
// この経路の入力は「座標タップでフォーカス → フォーカス中要素へ typeText」なので、
// タップがフォーカスを立て損なうと**打鍵が丸ごと落ちる**(値は空のまま・200 が返る)。
// 実測 2026-08-04: E2E-CMP の WebView シナリオが 4/78 でこれを踏み、後段の検証だけが落ちていた。
//
// **判定は「値が入力前から1文字も変わっていない」ときだけ**。「期待した文字列を含まない」で
// 判定すると、入力を加工するフィールドで二重入力になる(Android の SET_TEXT で踏んだ型)。

import XCTest
import FTCore
@testable import FTBridgeClient

/// domInterop の snapshot を台本で返す primary(in-app 相当)
private final class DOMPrimaryDriver: AppDriver, @unchecked Sendable {
    var scripted: [[ElementInfo]]
    private(set) var snapshotCount = 0
    let log: Log
    final class Log: @unchecked Sendable { var entries: [String] = [] }

    init(scripted: [[ElementInfo]], log: Log) {
        self.scripted = scripted
        self.log = log
    }

    /// 押す前の問い(点つき)と押した後の問い(点なし)の答え。押した後は順に使い、尽きたら最後を繰り返す
    var markAnswer: PageFocusAnswer? = .marked
    var focusAnswers: [PageFocusAnswer?] = [.moved]
    /// 押した後の問いごとの `cursorToEnd`
    private(set) var cursorToEnd: [Bool?] = []
    func pageFocus(_ request: PageFocusRequest) async -> PageFocusAnswer? {
        guard request.x == nil else { log.entries.append("primary.mark(\(request.x!),\(request.y ?? -1))"); return markAnswer }
        log.entries.append("primary.focusMoved")
        cursorToEnd.append(request.cursorToEnd)
        return focusAnswers.count > 1 ? focusAnswers.removeFirst() : focusAnswers[0]
    }

    func snapshot() async throws -> SnapshotResponse {
        snapshotCount += 1
        log.entries.append("primary.snapshot")
        let elements = scripted[min(snapshotCount - 1, scripted.count - 1)]
        return SnapshotResponse(sessionBundleID: "app",
                                screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                elements: elements, truncatedCount: 0,
                                webViewPath: "dom-interop")
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "d", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// XCUITest 側(委譲先)。タップと入力を記録するだけ
private final class DelegatedDriver: AppDriver, @unchecked Sendable {
    let log: DOMPrimaryDriver.Log
    /// type が応答に載せた注記(BridgeClient の type と同じく、撃った type の事実)
    var typeNote: String?
    var lastActionNote: String? { typeNote }
    init(log: DOMPrimaryDriver.Log) { self.log = log }

    func tap(x: Double, y: Double) async throws { log.entries.append("delegated.tap(\(x),\(y))") }
    func type(ref: Int?, text: String) async throws {
        log.entries.append("delegated.type(\(text))")
    }
    func clearInput(ref: Int?) async throws { log.entries.append("delegated.clear") }
    func snapshot() async throws -> SnapshotResponse {
        log.entries.append("delegated.snapshot")
        return SnapshotResponse(sessionBundleID: "app",
                                screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                elements: [], truncatedCount: 0)
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "d", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func tap(ref: Int) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class WebViewTypeReadbackTests: XCTestCase {

    private func field(value: String) -> ElementInfo {
        ElementInfo(ref: 1, type: "textField", identifier: nil, label: nil, value: value,
                    placeholder: "WebView 入力", enabled: true,
                    frame: FTRect(x: 20, y: 200, width: 300, height: 40), depth: 2, web: true)
    }

    /// **値が入力前から変わっていない = 打鍵が落ちた**ので、1回だけ張り直す
    func testRetypesWhenTheValueDidNotChange() async throws {
        let log = DOMPrimaryDriver.Log()
        let primary = DOMPrimaryDriver(scripted: [[field(value: "")], [field(value: "")]], log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: DelegatedDriver(log: log))
        _ = try await driver.snapshot()   // domInterop へ入る

        try await driver.type(ref: 1, text: "hello123")

        XCTAssertEqual(log.entries.filter { $0.hasPrefix("delegated.type") }.count, 2,
                       "値が変わらなければ張り直すこと: \\(log.entries)")
    }

    /// 反映されていれば**張り直さない**(二重入力を作らない)
    func testDoesNotRetypeWhenTheValueChanged() async throws {
        let log = DOMPrimaryDriver.Log()
        let primary = DOMPrimaryDriver(scripted: [[field(value: "")], [field(value: "hello123")]],
                                       log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: DelegatedDriver(log: log))
        _ = try await driver.snapshot()

        try await driver.type(ref: 1, text: "hello123")

        XCTAssertEqual(log.entries.filter { $0.hasPrefix("delegated.type") }.count, 1,
                       "反映されていれば1回だけ: \\(log.entries)")
    }

    /// 値が変わった普通の経路でも、読み返しの snapshot は注記の読み先を動かさない(delegated の type の注記が残る)
    func testDelegatedTypeNoteSurvivesTheReadBackWhenTheValueChanged() async throws {
        let log = DOMPrimaryDriver.Log()
        let primary = DOMPrimaryDriver(scripted: [[field(value: "")], [field(value: "hello123")]], log: log)
        let delegated = DelegatedDriver(log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: delegated)
        _ = try await driver.snapshot()
        delegated.typeNote = "the XCUITest type fact"
        try await driver.type(ref: 1, text: "hello123")
        XCTAssertEqual(driver.lastActionNote, "the XCUITest type fact")
    }

    /// 張り直した経路は、張り直した事実と delegated の注記の両方を載せる
    func testRetypeNoteIsJoinedWithTheDelegatedTypeNote() async throws {
        let log = DOMPrimaryDriver.Log()
        let primary = DOMPrimaryDriver(scripted: [[field(value: "")], [field(value: "")]], log: log)
        let delegated = DelegatedDriver(log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: delegated)
        _ = try await driver.snapshot()
        delegated.typeNote = "the XCUITest type fact"
        try await driver.type(ref: 1, text: "hello123")
        XCTAssertEqual(driver.lastActionNote,
                       "the typed text did not reach the WebView field; tapped and typed again / the XCUITest type fact")
    }

    /// **加工されて期待どおりでない値でも、変わっていれば張り直さない**
    /// (大文字化・書式化するフィールドで二重入力にしない)
    func testDoesNotRetypeWhenTheFieldTransformsTheInput() async throws {
        let log = DOMPrimaryDriver.Log()
        let primary = DOMPrimaryDriver(scripted: [[field(value: "")], [field(value: "HELLO123")]],
                                       log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: DelegatedDriver(log: log))
        _ = try await driver.snapshot()

        try await driver.type(ref: 1, text: "hello123")

        XCTAssertEqual(log.entries.filter { $0.hasPrefix("delegated.type") }.count, 1,
                       "加工された値でも張り直さないこと: \\(log.entries)")
    }

    /// **撮り直しで ref が別の欄へ振り直されたら、値の比較はしない**(届いていた入力を二重に打たない)
    func testDoesNotRetypeWhenTheRefNowPointsAtAnotherField() async throws {
        let log = DOMPrimaryDriver.Log()
        let other = ElementInfo(ref: 1, type: "textField", identifier: nil, label: nil, value: "",
                                placeholder: "別の欄", enabled: true,
                                frame: FTRect(x: 20, y: 100, width: 300, height: 40), depth: 2, web: true)
        var moved = field(value: "hello123")
        moved.ref = 2
        let primary = DOMPrimaryDriver(scripted: [[field(value: "")], [other, moved]], log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: DelegatedDriver(log: log))
        _ = try await driver.snapshot()

        try await driver.type(ref: 1, text: "hello123")

        XCTAssertEqual(log.entries.filter { $0.hasPrefix("delegated.type") }.count, 1,
                       "別の欄を指す ref の値で判定しないこと: \\(log.entries)")
    }

    // MARK: - 押した欄へページの焦点が移ったかを聞いてから打つ

    private func make(_ value: String?, after: String? = nil, type: String = "textField")
        async throws -> (WebViewDelegatingDriver, DOMPrimaryDriver, DOMPrimaryDriver.Log) {
        func target(_ value: String?) -> ElementInfo {
            ElementInfo(ref: 1, type: type, identifier: nil, label: nil, value: value, placeholder: nil, enabled: true,
                        frame: FTRect(x: 20, y: 200, width: 300, height: 40), depth: 2, web: true)
        }
        let log = DOMPrimaryDriver.Log()
        let primary = DOMPrimaryDriver(scripted: [[target(value)], [target(after ?? value)]], log: log)
        let driver = WebViewDelegatingDriver(primary: primary, delegated: DelegatedDriver(log: log), preActionPing: false)
        _ = try await driver.snapshot()
        log.entries = []
        return (driver, primary, log)
    }

    private func refusal(_ act: () async throws -> Void) async -> (status: Int, body: String)? {
        do { try await act() } catch {
            if case DriverError.badResponse(let status, let body) = error { return (status, body) }
            XCTFail("\(error)")
        }
        return nil
    }

    func testTypesAndClearsOnlyAfterTheFocusMoved() async throws {
        let (driver, _, log) = try await make("", after: "ab")
        try await driver.type(ref: 1, text: "ab")
        XCTAssertEqual(log.entries, ["primary.mark(170.0,220.0)", "delegated.tap(170.0,220.0)", "primary.focusMoved", "delegated.type(ab)", "primary.snapshot"])
        XCTAssertNil(driver.lastActionNote)
        log.entries = []
        try await driver.clearInput(ref: 1)
        XCTAssertEqual(log.entries, ["primary.mark(170.0,220.0)", "delegated.tap(170.0,220.0)", "primary.focusMoved", "delegated.clear"])
    }

    /// 移らなければ打たない・消さない。409 = 主ドライバの断りと同じ形(ホストは XCUITest で行う)
    func testNeverTypesOrClearsWhileTheFocusIsElsewhere() async throws {
        // 値を報告しない欄: 押し直さずに断る
        var (driver, primary, log) = try await make(nil)
        primary.focusAnswers = [.notMoved]
        var refused = await refusal { try await driver.type(ref: 1, text: "ab") }
        XCTAssertEqual(refused?.status, 409)
        XCTAssertEqual(refused?.body, "the web page's focus did not move to the tapped field, so typing would act on another field")
        XCTAssertEqual(log.entries, ["primary.mark(170.0,220.0)", "delegated.tap(170.0,220.0)", "primary.focusMoved"])
        log.entries = []
        refused = await refusal { try await driver.clearInput(ref: 1) }
        XCTAssertEqual(refused?.status, 409)
        XCTAssertFalse(log.entries.contains("delegated.clear"))

        // 値の変わらない欄: 既にある1回の押し直しだけを使い、それでも移らなければ断る
        (driver, primary, log) = try await make("")
        primary.focusAnswers = [.notMoved]
        refused = await refusal { try await driver.type(ref: 1, text: "ab") }
        XCTAssertEqual(refused?.status, 409)
        XCTAssertEqual(log.entries.filter { $0.hasPrefix("delegated.tap") }.count, 2)
        XCTAssertFalse(log.entries.contains("delegated.type(ab)"))
    }

    /// 押した点は値の途中になりうる。打つ前にページのカーソルを末尾へ寄せさせる(押し直した回も)。消すときは頼まない
    func testAsksForTheCursorAtTheEndBeforeTyping() async throws {
        let (driver, primary, log) = try await make("abc", after: "abcde")
        try await driver.type(ref: 1, text: "de")
        XCTAssertEqual(primary.cursorToEnd, [true])
        let asked = try XCTUnwrap(log.entries.firstIndex(of: "primary.focusMoved"))
        let typed = try XCTUnwrap(log.entries.firstIndex(of: "delegated.type(de)"))
        XCTAssertLessThan(asked, typed)
        try await driver.clearInput(ref: 1)
        XCTAssertEqual(primary.cursorToEnd, [true, nil])

        let (again, retapped, _) = try await make("abc")
        try await again.type(ref: 1, text: "de")
        XCTAssertEqual(retapped.cursorToEnd, [true, true])
    }

    func testTheLostFirstTapIsStillRescued() async throws {
        let (driver, primary, log) = try await make("")
        primary.focusAnswers = [.notMoved, .moved]
        try await driver.type(ref: 1, text: "ab")
        XCTAssertEqual(log.entries.filter { $0 == "delegated.type(ab)" }.count, 1, "打つのは移った後の1回だけ: \(log.entries)")
        XCTAssertEqual(driver.lastActionNote, "the first tap did not move the page's focus to the WebView field; tapped again before typing")
    }

    /// 1回目を打った後に焦点を戻せなければ「届いたか不明」= 409 を返して XCUITest にもう一度打たせない
    func testDoesNotClaimNothingWasTypedAfterTheFirstTyping() async throws {
        let (driver, primary, log) = try await make("")
        primary.focusAnswers = [.moved, .notMoved]
        do {
            try await driver.type(ref: 1, text: "ab")
            XCTFail("成功にした")
        } catch let error as DriverError {
            guard case .deliveryUnknown = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(log.entries.filter { $0 == "delegated.type(ab)" }.count, 1)
    }

    /// ページが答えなければ押す前に断る
    func testRefusesBeforeTappingWhenThePageDoesNotAnswer() async throws {
        let (driver, primary, log) = try await make("")
        primary.markAnswer = .noAnswer
        let refused = await refusal { try await driver.type(ref: 1, text: "ab") }
        XCTAssertEqual(refused?.status, 409)
        XCTAssertEqual(log.entries, ["primary.mark(170.0,220.0)"])
    }

    /// 聞けなかった回は従来どおり打ち、聞けなかったことを注記に残す
    func testTypesWithANoteWhenTheFocusCannotBeAsked() async throws {
        for (mark, moved) in [(nil, .moved), (.noPage, .moved), (.marked, nil)] as [(PageFocusAnswer?, PageFocusAnswer?)] {
            let (driver, primary, log) = try await make("", after: "ab")
            primary.markAnswer = mark
            primary.focusAnswers = [moved]
            try await driver.type(ref: 1, text: "ab")
            XCTAssertTrue(log.entries.contains("delegated.type(ab)"))
            XCTAssertEqual(driver.lastActionNote, "could not ask the web page whether its focus moved to the tapped field")
        }
    }

    /// 確かめる相手の無い形(押す点に要素が無い・入力欄でない)は聞かない・注記しない
    func testDoesNotWaitWhenThereIsNothingToConfirm() async throws {
        let (driver, primary, log) = try await make("", after: "ab")
        primary.markAnswer = .noTarget
        try await driver.type(ref: 1, text: "ab")
        XCTAssertFalse(log.entries.contains("primary.focusMoved"))
        XCTAssertNil(driver.lastActionNote)
        let (other, _, otherLog) = try await make("", after: "ab", type: "button")
        try await other.type(ref: 1, text: "ab")
        XCTAssertEqual(otherLog.entries, ["delegated.tap(170.0,220.0)", "delegated.type(ab)", "primary.snapshot"])
    }
}
