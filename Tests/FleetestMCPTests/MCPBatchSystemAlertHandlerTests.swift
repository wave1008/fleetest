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
        // 続くアラートを後の応答でも聞く(DR-379)
        XCTAssertGreaterThan(server.sessions.values.map(\.alertProbesLeft).max() ?? 0, 0)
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

    /// ref の対象がキーボードの下でも宣言は効く。アラートが初めから前面にある回・キーボードを閉じる間に出た回・
    /// 最後に読んだ木がキーボードの出る前(直前が type)の回
    func testTheDeclarationAlsoCoversARefUnderTheKeyboard() async throws {
        for (alertUpFirst, afterType) in [(true, false), (false, false), (true, true)] {
            startOver()
            func tree(keyboard: Bool) -> SnapshotResponse {
                var tree = SnapshotResponse(
                    sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                    elements: [ElementInfo(ref: 1, type: "button", identifier: "btn_low", label: "送信", value: nil, placeholder: nil,
                                           enabled: true, frame: FTRect(x: 20, y: 700, width: 300, height: 40), depth: 1),
                               // 木に載る最も上の要素。これより下の空きを叩いてキーボードを閉じる
                               ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "見出し", value: nil, placeholder: nil,
                                           enabled: true, frame: FTRect(x: 20, y: 80, width: 300, height: 30), depth: 1)],
                    truncatedCount: 0)
                if keyboard { tree.keyboardFrame = FTRect(x: 0, y: 600, width: 402, height: 274) }
                return tree
            }
            func raise() {
                raiseAlert()
                driver.scriptedSystemAlert = board.scriptedSystemAlert
            }
            board.onTap = { [self] in driver.scriptedSystemAlert = nil }
            driver.snapshotResponse = tree(keyboard: !afterType)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            if afterType {
                server.pendingTypeKeyboardChecks[MCPServer.sessionKey([:])] =
                    PendingTypeKeyboardCheck(before: driver.snapshotResponse, typedNewline: false)
                driver.snapshotResponse = tree(keyboard: true)
            }
            driver.onTap = { [self] in
                driver.onTap = nil
                XCTAssertNil(driver.scriptedSystemAlert, "アラートが前面のままキーボードを閉じにいった")
                driver.snapshotResponse = tree(keyboard: false)
                if !alertUpFirst { raise() }
            }
            // ランナーと同じく、アラートが前面にある間の ref の tap は届けずに断る
            driver.onTapThrowing = { [self] in
                if driver.scriptedSystemAlert != nil { throw DriverError.systemAlertBlocked(detail: "a system alert is in front of the app") }
            }
            if alertUpFirst { raise() }
            let text = await failure("\(declaration); tap ref: 1")
            XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"], "\(alertUpFirst): \(text)")
            XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(ref") }, ["tap(ref:1)"],
                           "\(alertUpFirst): \(text)")
            XCTAssertTrue(text.contains("All 2 step(s) passed"), "\(alertUpFirst): \(text)")
        }
    }

    /// アプリの木に出るダイアログが1手目の ref を隠していたら、閉じて照合し直す: Android の許可(前面が別のアプリになる)・
    /// 対象が木から消えるアプリ内アラート。宣言が当たらなければ今までどおり断る
    func testADeclaredInterruptionThatHidesTheRefIsClosed() async throws {
        for (platform, owner) in [("android", "com.google.android.permissioncontroller"), ("ios", "com.example.app")] {
            startOver()
            if platform == "android" { driver.answers = .android }
            var args: [String: Any] = ["platform": platform]
            if platform == "android" { args["serial"] = "emulator-5554" }
            let app = driver.snapshotResponse
            _ = try await server.call(tool: "ft_snapshot", args: args)
            func raise() {
                func element(_ ref: Int, _ type: String, _ label: String, _ y: Double) -> ElementInfo {
                    ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 40, y: y, width: 300, height: 48), depth: type == "alert" ? 1 : 2)
                }
                driver.snapshotResponse = SnapshotResponse(
                    sessionBundleID: owner, screen: app.screen,
                    elements: [element(7, "alert", "お知らせ", 300), element(8, "button", "閉じる", 400)], truncatedCount: 0)
                driver.onTap = { [self] in
                    driver.onTap = nil
                    driver.snapshotResponse = app
                }
            }
            raise()
            let text = await failure("irregularHandler 'お知らせ' dismiss: '閉じる'; tap ref: 1", args)
            XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)", "tap(ref:1)"], "\(platform): \(text)")
            XCTAssertTrue(text.contains("All 2 step(s) passed"), "\(platform): \(text)")
            XCTAssertTrue(text.contains("closed the declared interruption"), "\(platform): \(text)")

            raise()
            let before = driver.calls.count
            let refused = await failure("irregularHandler '別のお知らせ' dismiss: '閉じる'; tap ref: 1", args)
            XCTAssertFalse(refused.hasPrefix("通った"), "\(platform): \(refused)")
            XCTAssertFalse(driver.calls[before...].contains { $0.hasPrefix("tap(") }, "\(platform): \(refused)")
        }
    }

    /// ダイアログを閉じた後に ref が断られても、閉じたことを言う(手は1つも送っていない)
    func testAClosedDialogIsReportedWhenTheRefIsThenRefused() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = noticeOnly()
        driver.onTap = { [self] in
            driver.onTap = nil
            driver.snapshotResponse.elements = []
        }
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertTrue(text.contains("no step was run"), text)
        XCTAssertTrue(text.contains("closed the declared interruption"), text)
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)"], text)
        // 宣言は下書きに残る(送り直しでは宣言を書かないことがある)
        let draft = try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(draft.contains("irregularHandler("), draft)
    }

    /// ref が断られた回に押した1枚も、下書きの枚数に数える(数えないと、送り直しでもう1枚押したとき登録の行が足りない)
    func testAPressBeforeARefusedRefIsCountedInTheDraft() async throws {
        let app = driver.snapshotResponse
        for _ in 0..<2 {
            driver.snapshotResponse = app
            driver.snapshotResponse.keyboardFrame = FTRect(x: 0, y: 700, width: 402, height: 174)   // 出ている間だけ照合の前に押す
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            raiseAlert()
            driver.scriptedSystemAlert = board.scriptedSystemAlert
            board.onTap = { [self] in
                driver.scriptedSystemAlert = nil
                driver.snapshotResponse.elements = []
            }
            let ref = try XCTUnwrap(server.lastSnapshots.values.first?.elements.first?.ref)
            let text = await failure("\(declaration) times: 1; tap ref: \(ref)")
            XCTAssertTrue(text.contains("no step was run"), text)
        }
        let draft = try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertEqual(draft.components(separatedBy: "iosAlertHandler(alert:").count - 1, 2, draft)
    }

    /// 自前のお知らせと、対象(#login_btn = ref 1)が両方載った木
    private func treeWithNotice() -> SnapshotResponse {
        var tree = driver.snapshotResponse
        func element(_ ref: Int, _ type: String, _ label: String, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 40, y: y, width: 300, height: 48), depth: 1)
        }
        tree.elements += [element(7, "staticText", "お知らせ", 300), element(8, "button", "閉じる", 400)]
        return tree
    }

    /// お知らせが対象を木から消している画面
    private func noticeOnly() -> SnapshotResponse {
        var tree = treeWithNotice()
        tree.elements.removeAll { $0.ref < 7 }
        return tree
    }

    private let notice = "irregularHandler 'お知らせ' dismiss: '閉じる'"

    /// 宣言が閉じた変化を「このセッションは何もしていない」と言わない
    func testClosingCountsAsThisSessionsOwnAction() async throws {
        let app = driver.snapshotResponse
        driver.snapshotResponse = treeWithNotice()
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = noticeOnly()
        driver.onTap = { [self] in
            driver.onTap = nil
            driver.snapshotResponse = app
        }
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
        XCTAssertFalse(text.contains("no action since that snapshot"), text)
        XCTAssertTrue(text.contains("this session's own actions since that snapshot"), text)
        XCTAssertFalse(text.contains("older snapshot"), "最新の ref を古いと言った: \(text)")
    }

    /// キーボードのために先に閉じたアラートは、照合が終わるまで自分の操作と数えない(数えると、位置とラベルの変わった対象を断る)
    func testAnAlertClosedFirstDoesNotTightenTheRefCheck() async throws {
        driver.snapshotResponse.keyboardFrame = FTRect(x: 0, y: 700, width: 390, height: 144)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let old = driver.snapshotResponse.elements[0]
        driver.snapshotResponse.elements = [
            ElementInfo(ref: 1, type: old.type, identifier: old.identifier, label: "続ける", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 10, y: 300, width: 100, height: 40), depth: 1)]
        raiseAlert()
        driver.scriptedSystemAlert = board.scriptedSystemAlert
        board.onTap = { [self] in driver.scriptedSystemAlert = nil }
        let text = await failure("\(declaration); tap ref: 1")
        XCTAssertEqual(board.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"], text)
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
    }

    /// 対象とダイアログが同じ木に載っている画面では、照合してから閉じる(先に閉じると、採った木との違いで動いていない対象を断る)
    func testATargetListedTogetherWithTheDialogIsNotRefused() async throws {
        func row(_ ref: Int, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: "btn_add", label: "追加\(ref)", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 40, y: y, width: 80, height: 40), depth: 1)
        }
        var app = driver.snapshotResponse
        app.elements = [row(1, 200), row(2, 320)]
        var covered = app
        covered.elements += [
            ElementInfo(ref: 7, type: "alert", identifier: nil, label: "お知らせ", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 20, y: 280, width: 340, height: 200), depth: 1),
            ElementInfo(ref: 8, type: "button", identifier: nil, label: "閉じる", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 200, y: 420, width: 100, height: 40), depth: 2)]
        driver.snapshotResponse = covered
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.onTap = { [self] in
            driver.onTap = nil
            driver.snapshotResponse = app
        }
        let text = await failure("\(notice); tap ref: 2")
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)", "tap(ref:2)"], text)
    }

    /// 1つ目の宣言の相手が閉じても残るとき、2つ目の宣言の相手も閉じる
    func testAnotherDeclarationIsStillClosedWhenOneStays() async throws {
        let app = driver.snapshotResponse
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        var both = noticeOnly()
        both.elements.append(ElementInfo(ref: 9, type: "button", identifier: "btn_promo", label: "広告", value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 40, y: 500, width: 300, height: 48), depth: 1))
        driver.snapshotResponse = both
        driver.onTap = { [self] in
            if driver.calls.last(where: { $0.hasPrefix("tap(") }) == "tap(ref:9)" { driver.snapshotResponse = app }
        }
        let text = await failure("\(notice); irregularHandler '#btn_promo'; tap ref: 1")
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)", "tap(ref:8)", "tap(ref:9)", "tap(ref:1)"], text)
        XCTAssertTrue(text.contains("All 3 step(s) passed"), text)
    }

    /// 先に閉じてよいかは ref を採った木の持ち主で決める。アプリの ref なら起動の記録が SpringBoard でも閉じ、
    /// SpringBoard の ref(ダイアログのボタンそのもの)なら起動の記録がアプリでも先に押さない
    func testWhetherADeclarationMayCloseFollowsTheOwnerOfTheRef() async throws {
        let app = driver.snapshotResponse
        func owned(_ owner: String, _ tree: SnapshotResponse) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: owner, screen: tree.screen, elements: tree.elements, truncatedCount: 0)
        }
        for (owner, launched, closes) in [("com.example.app", "com.apple.springboard", true), ("com.apple.springboard", "com.example.app", false)] {
            startOver()
            driver.snapshotResponse = owned(owner, app)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            server.launchedBundleIDs[MCPServer.sessionKey([:])] = launched
            driver.snapshotResponse = owned(owner, noticeOnly())
            driver.onTap = { [self] in driver.snapshotResponse = owned(owner, app) }
            let text = await failure("\(notice); tap ref: 1")
            XCTAssertEqual(driver.calls.contains("tap(ref:8)"), closes, "\(owner): \(driver.calls)\n\(text)")
        }
    }

    /// ref を採った木といま読んでいる木の片方だけが SpringBoard でも、宣言のボタンを押さない(手は必ず断られる)
    func testADeclarationIsNotPressedWhenTheRefAndTheSessionReadDifferentOwners() async throws {
        let app = driver.snapshotResponse
        func owned(_ owner: String, _ tree: SnapshotResponse) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: owner, screen: tree.screen, elements: tree.elements, truncatedCount: 0)
        }
        for (taken, now) in [("com.example.app", "com.apple.springboard"), ("com.apple.springboard", "com.example.app")] {
            startOver()
            driver.snapshotResponse = owned(taken, app)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            driver.snapshotResponse = owned(now, noticeOnly())
            let text = await failure("\(notice); tap ref: 1")
            XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(taken) -> \(now): \(driver.calls)\n\(text)")
        }
    }

    /// 宣言したシステムアラートが前面で ref が消えていたら、断りに添える画面はアラートを名指しし、背面を今の画面として見せない
    func testAGoneRefBehindADeclaredSystemAlertNamesTheAlert() async throws {
        let app = driver.snapshotResponse
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: app.sessionBundleID, screen: app.screen, elements: [
            ElementInfo(ref: 1, type: "staticText", identifier: "next_page", label: "次の画面", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 40, y: 100, width: 300, height: 48), depth: 1)], truncatedCount: 0)
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "“マップ”に位置情報の使用を許可しますか?", buttons: ["許可しない"])
        let text = await failure("\(declaration); tap ref: 1")
        XCTAssertTrue(text.contains("no longer in the tree") && text.contains("note: a system alert"), text)
        XCTAssertFalse(text.contains("id=next_page"), text)
    }

    /// ref の断りに添えた画面が絞られていれば、最初の1回はそう名乗る
    func testTheRefusalSaysTheAttachedScreenIsFiltered() async throws {
        let app = driver.snapshotResponse
        _ = try await server.call(tool: "ft_snapshot", args: ["interactiveOnly": true])
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: app.sessionBundleID, screen: app.screen, elements: [
            ElementInfo(ref: 1, type: "button", identifier: "other", label: "別のボタン", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 40, y: 400, width: 300, height: 48), depth: 1)], truncatedCount: 0)
        let text = await failure("tap ref: 1")
        XCTAssertTrue(text.contains("id=other") && text.contains("interactiveOnly: true inherited"), text)
    }

    /// 宣言で閉じてやり直すときに捨てる断りでは、今の画面を組み立てない(アラートを聞く残り回数を、読まれない応答で減らさない)
    func testARefusalDiscardedByADeclarationDoesNotSpendAnAlertProbe() async throws {
        let app = driver.snapshotResponse
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = noticeOnly()
        driver.onTap = { [self] in driver.snapshotResponse = app }
        server.expectMoreSystemAlerts(args: [:])
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
        XCTAssertEqual(server.sessions.values.map(\.alertProbesLeft).max(), MCPServer.alertProbesAfterPress - 1, text)
    }

    /// 送る前に断れる番号・落ちたアプリの代わりに前面へ出た別アプリでは、宣言のボタンも押さない
    func testNothingIsPressedForAnInvalidRefOrAnotherAppAfterACrash() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = noticeOnly()
        let unknown = await failure("\(notice); tap ref: 999")
        XCTAssertTrue(unknown.contains("unknown ref"), unknown)
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")

        // まだ1枚も撮っていないセッションでも同じ
        startOver()
        driver.snapshotResponse = noticeOnly()
        let neverRead = await failure("\(notice); tap ref: 999")
        XCTAssertTrue(neverRead.contains("unknown ref"), neverRead)
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")

        startOver()
        driver.answers = .android
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.example.app"
        server.androidPackageRunning = { _, _ in false }
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        var other = treeWithNotice()
        other.sessionBundleID = "com.example.other"
        driver.snapshotResponse = other
        server.bridges[MCPServer.sessionKey([:])] = "android"
        // 間引かれた木(上限を上げて読み直す)でも同じ
        for truncated in [0, 5] {
            driver.snapshotResponse.truncatedCount = truncated
            let crashed = await failure("\(notice); tap ref: 1")
            XCTAssertFalse(crashed.hasPrefix("通った"), crashed)
            XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(truncated): \(driver.calls)")
        }
    }

    /// SpringBoard に向けたセッションで名指したボタンより先に、宣言のボタンを押さない
    func testTheDeclarationDoesNotPreemptARefOnSpringBoard() async throws {
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.apple.springboard"
        raiseAlert()
        driver.scriptedSystemAlert = board.scriptedSystemAlert
        driver.snapshotResponse = board.snapshotResponse
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let text = await failure("\(declaration); tap ref: 2")
        XCTAssertFalse(board.calls.contains("tap(ref:3)"), text)
        XCTAssertTrue((driver.calls + board.calls).contains("tap(ref:2)"), "\(driver.calls) \(board.calls) \(text)")
    }

    /// 閉じる押しが届いたか分からなければ、押し直さず・手も送らず、宣言の押しだったと言う
    func testAnUncertainClosingPressIsReportedAndNotRepeated() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let both = treeWithNotice()
        driver.snapshotResponse = noticeOnly()
        // ダイアログが残ったまま対象も木に載る = 失敗を握りつぶすと照合し直しが通り、手の入口が同じボタンを押し直す
        driver.onTapThrowing = { [self] in
            driver.snapshotResponse = both
            throw DriverError.badResponse(status: 500, body: "lost")
        }
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)"], text)
        XCTAssertTrue(text.contains("without knowing whether it arrived"), text)
        XCTAssertTrue(text.contains("no step was run"), text)
    }

    /// ダイアログを閉じた後の照合がキーボードも閉じる回でも、渡された時点で最新だった ref を古いと言わない
    func testARefStaysCurrentWhenTheKeyboardIsClosedAfterTheDialog() async throws {
        func tree(keyboard: Bool) -> SnapshotResponse {
            func element(_ ref: Int, _ type: String, _ label: String, _ y: Double) -> ElementInfo {
                ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 20, y: y, width: 300, height: 40), depth: 1)
            }
            var tree = SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: [element(1, "button", "送信", 700), element(2, "staticText", "見出し", 80)],
                                        truncatedCount: 0)
            if keyboard { tree.keyboardFrame = FTRect(x: 0, y: 600, width: 402, height: 274) }
            return tree
        }
        driver.snapshotResponse = tree(keyboard: false)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = noticeOnly()
        driver.onTap = { [self] in
            driver.snapshotResponse = tree(keyboard: true)
            driver.onTap = { [self] in
                driver.onTap = nil
                driver.snapshotResponse = tree(keyboard: false)
            }
        }
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertTrue(text.contains("All 2 step(s) passed"), text)
        XCTAssertTrue(text.contains("the keyboard was closed first"), text)
        XCTAssertFalse(text.contains("older snapshot"), "最新の ref を古いと言った: \(text)")
    }

    /// 直前の入力のキーボードが上がるのを待ってから閉じる(上がる前の位置で押すと、上がってきたキーボードに当たる)
    func testTheKeyboardOfAPrecedingTypeIsAwaitedBeforeClosing() async throws {
        let app = driver.snapshotResponse
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let key = MCPServer.sessionKey([:])
        server.pendingTypeKeyboardChecks[key] = PendingTypeKeyboardCheck(before: app, typedNewline: false)
        let hidden = noticeOnly()
        var shown = hidden
        shown.keyboardFrame = FTRect(x: 0, y: 700, width: 402, height: 174)
        driver.snapshotResponse = shown
        driver.scriptedSnapshots = [hidden, hidden, shown]
        var keyboardAtPress: FTRect?
        driver.onTap = { [self] in
            driver.onTap = nil
            keyboardAtPress = driver.snapshotResponse.keyboardFrame
            driver.snapshotResponse = app
        }
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertEqual(driver.calls.first { $0.hasPrefix("tap(") }, "tap(ref:8)", text)
        XCTAssertNotNil(keyboardAtPress, "キーボードが上がる前に押した: \(text)")
    }

    /// 閉じる前の読みが失敗したら、入力のキーボードを待つ印を残す(次の呼び出しが待てる)
    func testTheKeyboardMarkSurvivesAFailedRead() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let key = MCPServer.sessionKey([:])
        server.pendingTypeKeyboardChecks[key] = PendingTypeKeyboardCheck(before: driver.snapshotResponse, typedNewline: false)
        driver.snapshotFailsFromReadNumber = 1
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertFalse(text.hasPrefix("通った"), text)
        XCTAssertNotNil(server.pendingTypeKeyboardChecks[key], text)
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, text)
    }

    /// 引数が足りない・併用できない手は、ダイアログを押す前に断る
    func testAMalformedRefStepIsRefusedBeforeAnythingIsPressed() async throws {
        for step in ["setPickerValue ref: 1", "type ref: 1", "tap ref: 1 x: 1 y: 2"] {
            startOver()
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            driver.snapshotResponse = noticeOnly()
            let text = await failure("\(notice); \(step)")
            XCTAssertFalse(text.hasPrefix("通った"), "\(step): \(text)")
            XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(step): \(text)")
        }
    }

    /// 閉じても消えない相手は、2回で見切ったら1手目の入口でも押し直さない
    func testADialogThatStaysIsNotPressedMoreOftenForARef() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let revealed = treeWithNotice()
        driver.snapshotResponse = noticeOnly()
        driver.onTap = { [self] in driver.snapshotResponse = revealed }
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)", "tap(ref:8)", "tap(ref:1)"], text)
    }

    /// 届いていないと確定した失敗を「届いたか分からない」と言わず、包まずに返す(包むと接続の復旧の対象から外れる)
    func testAnUndeliveredClosingPressIsNotReportedAsSent() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = noticeOnly()
        driver.tapError = DriverError.notDelivered(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "gone")
        let text = await failure("\(notice); tap ref: 1")
        XCTAssertFalse(text.contains("without knowing whether it arrived"), text)
        XCTAssertFalse(text.contains("a declaration acted"), text)
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:8)"], text)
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
