import XCTest

/// ランナー(XCUITest ブリッジ)の「押す前に木が閾値ぶん変わっていない」待ち(DR-340)の配線をソース走査で固定する。
/// ランナーは xcodebuild でしかコンパイルされず、`swift test` からは呼べない
final class StableBeforeTouchRunnerWiringTests: XCTestCase {
    private func runnerSource(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/\(name)"), encoding: .utf8)
    }

    private func keepingPaths(_ router: String) throws -> [String] {
        let start = try XCTUnwrap(router.range(of: "historyKeepingPostPaths: Set<String> = [")?.upperBound)
        let end = try XCTUnwrap(router[start...].range(of: "]")?.lowerBound)
        return router[start..<end].components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            .filter { !$0.isEmpty }
    }

    /// 履歴を捨てない POST の表は**実在する POST の経路だけ**(綴りを誤ると黙って捨てる側に倒れ、読むだけの要求のたびに閾値ぶん待つ)。
    /// 押す・入力する・セッションを向け直す経路は入れない(入れると操作の前の木を「ずっと静止」と読んで遷移の途中に撃つ)
    func testHistoryKeepingPathsAreRealReadOnlyPostRoutes() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let keep = try keepingPaths(router)
        XCTAssertFalse(keep.isEmpty)
        for path in keep {
            XCTAssertTrue(router.contains("case (\"POST\", \"\(path)\")"), "\(path) はルータの POST の経路に無い")
        }
        for moving in ["/session", "/tap", "/press", "/doubletap", "/type", "/clear", "/pressEnter", "/swipe", "/drag",
                       "/systemui/tap", "/home", "/terminate", "/hold", "/gesture", "/pinch", "/rotate"] {
            XCTAssertFalse(keep.contains(moving), "\(moving) は画面を動かす = 履歴を捨てる側")
        }
    }

    /// POST の後で履歴を捨てるのは**関数の defer**(if の中の defer は if を抜けた時点で走り、処理の前に捨てる)
    func testScreenMovingPostResetsHistoryAfterHandling() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let handle = try XCTUnwrap(router.range(of: "func handle(_ request: BridgeHTTPServer.Request)"))
        let switchAt = try XCTUnwrap(router[handle.upperBound...].range(of: "switch (request.method, request.path)")?.lowerBound)
        let prologue = String(router[handle.upperBound..<switchAt])
        XCTAssertTrue(prologue.contains("let movesScreen = request.method == \"POST\" && !Self.historyKeepingPostPaths.contains(request.path)"))
        // 操作の後に木の止まりを確かめた回(DR-343)だけ残す。印は要求ごとに defer より前で下ろす(残すと次の要求が捨て損なう)
        XCTAssertTrue(prologue.contains("treeSettledAfterAction = false\n        defer { if movesScreen, !treeSettledAfterAction { treeHistory = StableBeforeTouch.History() } }"))
    }

    /// 履歴へ入れるのはセッションのアプリの読みだけ(SpringBoard の照会が交互に入ると、静止した画面でも毎回待つ)
    func testOnlyTheSessionAppReadsFeedTheHistory() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let start = try XCTUnwrap(router.range(of: "func captureOnce(_ app: XCUIApplication) throws -> Captured {")?.upperBound)
        let end = try XCTUnwrap(router[start...].range(of: "\n    }")?.lowerBound)
        let body = String(router[start..<end])
        XCTAssertTrue(body.contains("if app === self.app { treeHistory.observe("), body)
        XCTAssertEqual(router.components(separatedBy: "treeHistory.observe(").count - 1, 1, "observe は captureOnce の1箇所だけ")
    }

    /// 「前の読みを数えない」印(inapp-boost の XCUITest 経由のタッチ)は待ちの入口で履歴を捨て、ヘッダから読む
    func testFreshMarkResetsHistoryAtTheStartOfTheWait() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let start = try XCTUnwrap(router.range(of: "private func waitUntilStableBeforeTouch(")?.upperBound)
        let loop = try XCTUnwrap(router[start...].range(of: "while true")?.lowerBound)
        XCTAssertTrue(router[start..<loop].contains("if stableBeforeTouchFresh { treeHistory = StableBeforeTouch.History() }"))
        XCTAssertTrue(router.contains("stableBeforeTouchFresh = request.stableBeforeTouchFresh"))
        let server = try runnerSource("BridgeHTTPServer.swift")
        XCTAssertTrue(server.contains("BridgeAPI.stableBeforeTouchFreshHeader"))
    }

    /// 閾値はヘッダから読み、待ちはその値を使う(読みを外すと黙って既定の 0.65 秒になる)
    func testThresholdComesFromTheHeader() throws {
        let server = try runnerSource("BridgeHTTPServer.swift")
        XCTAssertTrue(server.contains("let stableHeaderKey = BridgeAPI.stableBeforeTouchHeader.lowercased()"))
        XCTAssertTrue(server.contains("case stableHeaderKey: stableBeforeTouchSeconds = StableBeforeTouch.seconds(fromHeader: value)"))
        let router = try runnerSource("BridgeRouter.swift")
        XCTAssertTrue(router.contains("stableBeforeTouchSeconds = request.stableBeforeTouchSeconds"))
        let start = try XCTUnwrap(router.range(of: "private func waitUntilStableBeforeTouch(")?.upperBound)
        let loop = try XCTUnwrap(router[start...].range(of: "while true")?.lowerBound)
        XCTAssertTrue(router[start..<loop].contains("let threshold = stableBeforeTouchSeconds"))
    }

    /// まず XCTest の待ちを上限 = 閾値で呼び、知らせが来たら押す。来なければ木で見る(上限を閾値より長くすると、知らせを出さない
    /// アプリで毎回その上限を払う = DR-340 の前の 6 秒)
    func testXCTestWaitRunsFirstCappedAtTheThreshold() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let start = try XCTUnwrap(router.range(of: "private func waitUntilStableBeforeTouch(")?.upperBound)
        let loop = try XCTUnwrap(router[start...].range(of: "while true")?.lowerBound)
        XCTAssertTrue(router[start..<loop].contains(
            "if QuiescenceWait.waitPreEventReportingIdle(app, capSeconds: threshold) { return nil }"))
        let quiescence = try runnerSource("QuiescenceWait.swift")
        // 縮められないときは呼ばない(既定 60s になる)・上限の差し替えは呼ぶ間だけ
        XCTAssertTrue(quiescence.contains("guard canReportIdle, !capArmed else { return nil }"))
        XCTAssertTrue(quiescence.contains("static var canReportIdle: Bool { available && timeoutGetter != nil && timeoutSetter != nil }"))
        // タップの入口も門のある3値版を通る(waitPreEvent を直に呼ぶと、上限を縮められないときに既定 60s の待ちになる)
        XCTAssertTrue(quiescence.contains("static func waitPreEventReportingIdle(_ app: XCUIApplication, capSeconds: TimeInterval) -> Bool {\n"
            + "        preEventIdle(app, capSeconds: capSeconds) == true\n    }"))
        XCTAssertTrue(quiescence.contains("let cap = capOverrideSeconds ?? quiescenceCapSeconds"))
        XCTAssertTrue(quiescence.contains("defer { capOverrideSeconds = nil }"))
        // 上限の差し替えを実際に立てて効かせる(外すと知らせを出さないアプリで毎回 6s に戻る)
        XCTAssertTrue(quiescence.contains("capOverrideSeconds = capSeconds\n"))
        XCTAssertTrue(quiescence.contains("set(min(previous, cap))"))
        // 上限で抜けたら false = 木で見る(常に true にすると木の段が消える)
        XCTAssertTrue(quiescence.contains("return elapsed < capSeconds - idleMarginSeconds"))
        // 差し替え中の上限到達は 6s の注記に数えない(来なければ木で見るので、その注記は誤り)
        XCTAssertTrue(quiescence.contains("if capOverrideSeconds == nil, elapsed >= quiescenceCapSeconds - 0.2 {"))
    }

    /// タップ・ダブルタップ・長押しの3つが待ちを通る
    func testThreeTouchHandlersWait() throws {
        let router = try runnerSource("BridgeRouter.swift")
        for handler in ["handleTap(_ body: Data)", "handleDoubleTap(_ body: Data)", "handlePress(_ body: Data)"] {
            let start = try XCTUnwrap(router.range(of: "private func \(handler)")?.upperBound, handler)
            let end = router[start...].range(of: "\n    private func ")?.lowerBound ?? router.endIndex
            XCTAssertTrue(router[start..<end].contains("waitUntilStableBeforeTouch(app, skip: skipSettle)"), handler)
        }
    }
}
