// ft_batch の `iosAlertHandler` の宣言(DR-371)。アプリの木とは別の SpringBoard の木(`systemUIDriverForTesting`)に出たアラートを、
// 書いた題名に一致したときだけ・その呼び出しの中だけで閉じること。

import XCTest
@testable import FTCore
@testable import fleetest_mcp

final class MCPBatchSystemAlertHandlerTests: XCTestCase {
    private var driver: FakeDriver!
    private var board: FakeDriver!
    private var server: MCPServer!
    private let declaration = "iosAlertHandler alert: '*位置情報*' button: '許可しない'"

    override func setUp() {
        super.setUp()
        startOver()
    }

    private func startOver() {
        driver = FakeDriver()
        driver.foregroundBundleID = "com.example.app"
        board = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.systemUIDriverForTesting = board
    }

    private func raiseAlert(title: String = "“マップ”に位置情報の使用を許可しますか?") {
        func element(_ ref: Int, _ type: String, _ label: String, _ y: Double, _ height: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 40, y: y, width: 300, height: height), depth: type == "alert" ? 1 : 2)
        }
        board.tapClosesSystemAlert = true
        board.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: title, buttons: ["1度だけ許可", "許可しない"])
        board.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.apple.springboard", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "alert", title, 500, 300), element(2, "button", "1度だけ許可", 600, 48),
                       element(3, "button", "許可しない", 660, 48)], truncatedCount: 0)
    }

    private func batch(_ steps: String, _ extra: [String: Any] = [:]) async throws -> String {
        try await server.call(tool: "ft_batch", args: extra.merging(["steps": steps]) { a, _ in a })
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func failure(_ steps: String, _ extra: [String: Any] = [:]) async -> String {
        do { return "通った: " + (try await batch(steps, extra)) } catch { return error.localizedDescription }
    }

    /// 閉じてから手を撃ち、押したボタンと題名を手の行で言う(権限の状態が変わる)
    func testTheDeclaredAlertIsClosedAndReportedOnTheStep() async throws {
        raiseAlert()
        let text = try await batch("\(declaration); tap '#login_btn'")
        XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"])
        XCTAssertTrue(driver.calls.contains("tap(ref:1)"), "\(driver.calls)")
        let line = try XCTUnwrap(text.split(separator: "\n").first { $0.hasPrefix("2. tap") }, text)
        XCTAssertTrue(line.contains("pressed \"許可しない\" on the system alert"), String(line))
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
    }

    /// 出なければ何も押さず、そのまま通る(出るか分からないアラートに書けることが、この宣言の目的)
    func testNothingIsPressedWhenTheAlertNeverAppears() async throws {
        let text = try await batch("\(declaration); tap '#login_btn'")
        XCTAssertFalse(board.calls.contains { $0.hasPrefix("tap(") }, "\(board.calls)")
        XCTAssertFalse(text.contains("pressed \"許可しない\""), text)
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
    }

    /// 題名が違うアラートは、同じ名前のボタンがあっても押さない。対処は ft_batch で書ける形で言う
    func testAnAlertWithAnotherTitleIsNotAnswered() async {
        raiseAlert(title: "“マップ”は通知を送信します。よろしいですか?")
        let text = await failure("\(declaration); tap '#login_btn' waitSeconds: 0.2")
        XCTAssertFalse(board.calls.contains { $0.hasPrefix("tap(") }, "\(board.calls)")
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
        XCTAssertTrue(text.contains("Stopped at step 2 of 2"), text)
        XCTAssertTrue(text.contains("\"1度だけ許可\" / \"許可しない\""), text)
        XCTAssertTrue(text.contains("In a new ft_batch call"), text)
        XCTAssertFalse(text.contains("iosAlertHandler(...)"), text)
    }

    /// 1枚閉じた後に、残りの宣言が閉じない別のアラートが続けて出たら(Apple マップの初回起動 = 位置情報の次に連絡先)、予算を待たずに止まる。
    /// 使い切っていればそう言い、残っていれば一致しないと言う
    func testAnotherAlertAfterAPressStopsWithoutWaiting() async {
        for (suffix, reason) in [(" times: 1", "has already been used up"), ("", "None of the registered")] {
            startOver()
            raiseAlert()
            board.onTap = { [self] in
                board.onTap = nil
                raiseAlert(title: "“マップ”に連絡先へのアクセスを許可しますか?")
                board.tapClosesSystemAlert = false
            }
            let start = ContinuousClock().now
            let text = await failure("\(declaration)\(suffix); tap '#login_btn'")
            XCTAssertLessThan(ContinuousClock().now - start, .seconds(3), "閉じるものが無いのに待った")
            XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"], text)
            XCTAssertTrue(text.contains(reason), text)
            XCTAssertFalse(text.contains("entries ()"), text)
            XCTAssertTrue(text.contains("連絡先"), text)
        }
    }

    /// 既定の1行で2枚まで閉じる(`||` でまとめた別の題名も)。1枚と書けば2枚目で止まる
    func testOneDeclarationAnswersTwoAlertsByDefault() async {
        for (suffix, expected) in [("", 2), (" times: 1", 1)] {
            startOver()
            raiseAlert()
            board.onTap = { [self] in
                board.onTap = nil
                raiseAlert(title: "“マップ”に連絡先へのアクセスを許可しますか?")
            }
            let text = await failure("iosAlertHandler alert: '*位置情報*||*連絡先*' button: '許可しない'\(suffix); tap '#login_btn'")
            XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }.count, expected, text)
            XCTAssertEqual(text.contains("All 2 step(s) passed"), expected == 2, text)
        }
    }

    func testANumberBelowOneIsRefusedBeforeAnythingIsSent() async {
        let text = await failure("\(declaration) times: 0; tap '#login_btn'")
        XCTAssertTrue(text.contains("times"), text)
        XCTAssertEqual(driver.calls, [])
    }

    /// 既定と違う枚数は下書きにも残る
    func testTheDraftKeepsTheNumber() async throws {
        _ = try await batch("\(declaration) times: 3; tap '#login_btn'")
        let draft = try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(draft.contains("iosAlertHandler(alert: \"*位置情報*\", button: \"許可しない\", times: 3)"), draft)
    }

    /// 宣言は次の呼び出しに残らない・宣言の無い呼び出しは押さない
    func testTheDeclarationIsNotCarriedOverToTheNextCall() async throws {
        _ = try await batch("\(declaration); tap '#login_btn'")
        raiseAlert()
        _ = await failure("tap '#login_btn'")
        XCTAssertFalse(board.calls.contains { $0.hasPrefix("tap(") }, "\(board.calls)")
    }

    func testAndroidIsRefusedBeforeAnythingIsSent() async {
        let text = await failure("\(declaration); tap '#login_btn'", ["platform": "android", "launch": "com.example"])
        XCTAssertTrue(text.contains("step 1: iosAlertHandler is for iOS"), text)
        XCTAssertTrue(text.contains("the app was not launched"), text)
        XCTAssertEqual(driver.calls, [])
    }

    /// 題名の無い宣言・当たらないパターンは送る前に断る(DSL と同じ検査)
    func testAnIncompleteDeclarationIsRefusedBeforeAnythingIsSent() async {
        for steps in ["iosAlertHandler button: '許可しない'", "iosAlertHandler alert: '*位置情報*||' button: '許可しない'"] {
            let text = await failure("\(steps); tap '#login_btn'")
            XCTAssertTrue(text.contains("step 1:"), text)
            XCTAssertTrue(text.contains("alert"), text)
        }
        XCTAssertEqual(driver.calls, [])
    }

    /// 下書きにはシナリオの行で残る。呼び出しごとの同じ宣言は1行・1回の呼び出しに書いた2枚分は2行
    func testTheDraftKeepsOneLinePerExpectedAlert() async throws {
        let line = "iosAlertHandler(alert: \"*位置情報*\", button: \"許可しない\")"
        func lines() async throws -> Int {
            let draft = try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"])
                .compactMap { $0["text"] as? String }.joined()
            return draft.components(separatedBy: line).count - 1
        }
        for _ in 0..<2 { _ = try await batch("\(declaration); tap '#login_btn'") }
        let once = try await lines()
        XCTAssertEqual(once, 1)
        _ = try await batch("\(declaration); \(declaration); tap '#login_btn'")
        let twice = try await lines()
        XCTAssertEqual(twice, 2)
    }

    /// 呼び出しをまたいで押した枚数が1行の登録の枚数を超えたら、下書きの行を足す(既定2枚なので3枚で2行)
    func testTheDraftHasEnoughLinesForTheAnsweredAlertsAcrossCalls() async throws {
        for _ in 0..<3 {
            raiseAlert()
            _ = try await batch("\(declaration); tap '#login_btn'")
        }
        XCTAssertEqual(board.calls.filter { $0 == "tap(ref:3)" }.count, 3, "\(board.calls)")
        let draft = try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertEqual(draft.components(separatedBy: "iosAlertHandler(alert:").count - 1, 2, draft)
    }

    /// 前の launch で出なかった宣言に印を付けない(付けると、今の launch の範囲の下書きが1行足りなくなる)
    func testAnAnswerIsCountedOnlyInTheCurrentLaunch() {
        var log = InteractionLog()
        let step = FlowStep(action: "iosAlertHandler")
        func declare() { log.record(.init(step: step, unresolved: nil, summary: "D", deviceKey: "d")) }
        func launch() { log.record(.init(step: nil, unresolved: nil, isLaunch: true, summary: "launch", deviceKey: "d")) }
        launch(); declare(); launch(); declare()
        log.markAlertAnswered(summary: "D", device: "d")
        XCTAssertEqual(log.scope(all: false, device: "d").map(\.alertAnswers).reduce(0, +), 1)
        XCTAssertEqual(log.scope(all: true, device: "d").map(\.alertAnswers).reduce(0, +), 1)
        // 1つの宣言の枚数を超えたら、同じ宣言の行をその直後に足す(1回の呼び出しで前の行の残りと合わせて押した形)
        log.record(.init(step: FlowStep(action: "tap"), unresolved: nil, summary: "tap", deviceKey: "d"))
        for _ in 0..<2 { log.markAlertAnswered(summary: "D", device: "d") }
        XCTAssertEqual(log.scope(all: false, device: "d").filter { !$0.isLaunch }.map(\.summary), ["D", "D", "tap"])
    }

    /// 続きの宣言が閉じると言えるのは、閉じる手(最初に撃つ手)があるときだけ
    func testLeadingRulesNeedAStepThatClosesTheAlert() {
        func count(_ steps: String) -> Int { MCPServer.leadingAlertRules(["steps": steps]).count }
        XCTAssertEqual(count("\(declaration); tap 'a'"), 1)
        XCTAssertEqual(count("\(declaration); \(declaration); tap ref: 1"), 2)
        XCTAssertEqual(count(declaration), 0)
        XCTAssertEqual(count("\(declaration); rotateTo .landscape"), 0)
        XCTAssertEqual(count("tap 'a'; \(declaration)"), 0)
    }

    /// シナリオの書き方の対処は、ft_batch で書ける形に言い換える
    func testEveryScenarioAdviceIsRewordedForABatch() {
        for advice in [SystemUIGate.denyButtonAdvice, SystemUIGate.registerMatchingAdvice, SystemUIGate.unreadableButtonsAdvice,
                       SystemUIGate.rotateToPortraitCall] {
            XCTAssertFalse(MCPServer.batchWritableAdvice("x \(advice) y").contains(advice), advice)
        }
    }

    /// 宣言は木を変えないので、宣言の後の最初の手は ref を使える。その次の手は今までどおり断る
    func testTheFirstActingStepAfterADeclarationMayUseARef() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let text = try await batch("\(declaration); tap ref: 1")
        XCTAssertTrue(driver.calls.contains("tap(ref:1)"), "\(driver.calls)")
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)

        // 宣言したアラートが前面にある回も、ref の門で断らず、閉じてから撃つ(宣言していないアラートなら今までどおり断る)
        startOver()
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        raiseAlert()
        driver.scriptedSystemAlert = board.scriptedSystemAlert
        let closed = await failure("\(declaration); tap ref: 1")
        XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"], closed)
        XCTAssertFalse(closed.contains("refusing to act"), closed)
        let undeclared = await failure("iosAlertHandler alert: '*通知*' button: '許可しない'; tap ref: 1")
        XCTAssertTrue(undeclared.contains("refusing to act"), undeclared)

        let refused = await failure("\(declaration); tap '#login_btn'; tap ref: 1")
        XCTAssertTrue(refused.contains("step 3"), refused)
    }

    /// `alertButton` で1枚目を押した直後の2枚目が、続きの先頭で宣言したアラートなら続ける。宣言していないアラートなら今までどおり止まる
    func testAlertButtonGoesOnWhenTheNextAlertIsDeclared() async throws {
        func arrange() {
            let location = "“マップ”に位置情報の使用を許可しますか?", notice = "“マップ”は通知を送信します。よろしいですか?"
            let app = driver.snapshotResponse
            raiseAlert(title: location)
            driver.scriptedSystemAlert = board.scriptedSystemAlert
            driver.snapshotResponse = board.snapshotResponse
            driver.onTap = { [self] in
                driver.onTap = nil
                raiseAlert(title: notice)
                driver.scriptedSystemAlert = board.scriptedSystemAlert
                driver.snapshotResponse = app
            }
        }
        arrange()
        let stopped = await failure("tap '#login_btn'", ["alertButton": "許可しない"])
        XCTAssertTrue(stopped.contains("The rest of this call was not sent"), stopped)

        startOver()
        arrange()
        let text = await failure("iosAlertHandler alert: '*通知*' button: '許可しない'; tap '#login_btn'", ["alertButton": "許可しない"])
        XCTAssertTrue(text.contains("another one declared in steps came up"), text)
        XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"], text)
    }
}
