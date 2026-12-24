// 待っても出ない画面で待ちを早く終える形と、最後の手の後に出た宣言済みダイアログ・続けて出るシステムアラートの扱い(DR-379)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPWaitEarlyStopTests: XCTestCase {
    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        restart()
    }

    private func restart() {
        driver = FakeDriver()
        driver.foregroundBundleID = "com.example.app"
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
    }

    private func el(_ ref: Int, _ type: String, _ label: String?, id: String? = nil, value: String? = nil,
                    placeholder: String? = nil, y: Double = 100) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: placeholder,
                    enabled: true, frame: FTRect(x: 20, y: y, width: 300, height: 44), depth: 1)
    }

    private func tree(_ elements: [ElementInfo], app: String = "com.example.app") -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: app, screen: FTRect(x: 0, y: 0, width: 390, height: 844), elements: elements, truncatedCount: 0)
    }

    private var home: SnapshotResponse { tree([el(1, "button", "経路")]) }
    private func search(value: String? = nil) -> SnapshotResponse {
        tree([el(1, "textField", nil, id: "query", value: value, placeholder: "出発地を選択"), el(2, "button", "現在地", y: 200)])
    }
    private func dialog(_ title: String = "位置情報の利用を許可しますか?", app: String = "com.google.android.permissioncontroller") -> SnapshotResponse {
        var dialog = tree([el(1, "staticText", title), el(2, "button", "許可しない", y: 300)], app: app)
        dialog.activeWindowFrame = FTRect(x: 15, y: 90, width: 360, height: 300)
        return dialog
    }

    private func wait(_ selector: String, before: SnapshotResponse?, _ screen: SnapshotResponse,
                      seconds: Double = 2) async throws -> MCPServer.WaitForOutcome {
        driver.snapshotResponse = screen
        return try await MCPServer.waitFor(selector, driver: driver, before: before, first: screen, seconds: seconds)
    }

    // MARK: - プレースホルダー

    /// 代替の側だけがプレースホルダーでも、上限を待たずに終え、書き方まで言う。見つかった扱いにはしない
    func testAnEmptyFieldShowingTheTextEndsTheWait() async throws {
        let selector = "許可しない||*出発地を選択*"
        let waited = try await wait(selector, before: home, search(), seconds: 5)
        XCTAssertFalse(waited.found)
        let stopped = try XCTUnwrap(waited.placeholderStopAfter)
        XCTAssertGreaterThanOrEqual(stopped, MCPServer.placeholderCutoffSeconds)
        XCTAssertLessThan(stopped, 2.5)
        let note = MCPServer.waitMissHeadline(selector, in: waited.snapshot, seconds: 5, quietStopAfter: nil, alertStopAfter: nil,
                                              framelessStopAfter: nil, placeholderStopAfter: stopped, before: home)
            + MCPServer.notationHint(selector, in: waited.snapshot)
        XCTAssertTrue(note.contains("an empty input field shows \"出発地を選択\" as its placeholder"), note)
        XCTAssertTrue(note.contains("write \"placeholder"), note)
        let withoutBefore = try await wait("出発地を選択", before: nil, search(), seconds: 5)
        XCTAssertNotNil(withoutBefore.placeholderStopAfter)
    }

    /// 値の入った欄・待つ前からあった欄・`#id` の候補も書いた式・動いている画面では止めない
    func testTheWaitGoesOnWhenTheTextMayStillAppear() async throws {
        let filled = try await wait("出発地を選択", before: home, search(value: "東京駅"))
        XCTAssertNil(filled.placeholderStopAfter)
        let already = try await wait("出発地を選択", before: search(), search())
        XCTAssertNil(already.placeholderStopAfter)
        let withID = try await wait("出発地を選択||#result", before: home, search())
        XCTAssertNil(withID.placeholderStopAfter)
        // 欄が出た後に画面が動き続けている間は待ち、遅れて出た本物に当たる
        driver.scriptedSnapshots = (0..<5).map { step in
            var tree = search()
            tree.elements[1].frame.y += Double(step * 40)
            return tree
        } + [tree([el(1, "button", "出発地を選択")])]
        let moving = try await MCPServer.waitFor("出発地を選択", driver: driver, before: home, first: search(), seconds: 5)
        XCTAssertTrue(moving.found)
    }

    /// `waitSeconds:` 付きの手も、画面が止まっていれば上限より前に終え、終えた理由と書き方を言う
    func testAStepWithWaitSecondsStopsEarlyToo() async throws {
        driver.snapshotResponse = search()
        let start = Date()
        do {
            _ = try await server.call(tool: "ft_batch", args: ["steps": "tap '出発地を選択' waitSeconds: 9"])
            XCTFail("欄を代わりに押した: \(driver.calls)")
        } catch {
            let text = error.localizedDescription
            XCTAssertTrue(text.contains("the wait stopped after"), text)
            XCTAssertTrue(text.contains("write \"placeholder=出発地を選択\""), text)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 7)
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// 待ちを早く終えるのは打ち切りの秒数を渡した実行器だけ(DSL は渡さない = 上限まで待つ)
    func testOnlyAnExecutorGivenTheCutoffStopsEarly() async throws {
        XCTAssertEqual(MCPServer.placeholderCutoffSeconds, 1.0)
        for cutoff in [nil, 0.3] as [Double?] {
            driver.snapshotResponse = search()
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            XCTAssertNil(executor.placeholderWaitCutoff)
            executor.placeholderWaitCutoff = cutoff.map { ($0, { MCPServer.placeholderStands($0, in: $1) }) }
            var step = FlowStep(action: "tap", locator: FlowLocator(label: "出発地を選択"))
            step.timeout = 2
            let start = Date()
            let outcome = await executor.execute(step)
            XCTAssertFalse(outcome.status.isSuccess)
            XCTAssertEqual("\(outcome.status)".contains("the wait stopped after"), cutoff != nil, "\(outcome.status)")
            if cutoff == nil { XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 2) }
        }
    }

    /// 待っている途中で割り込みを閉じたら、画面が止まっていた時間を数え直す。値だけが動く画面も止まったと数えない
    func testTheStepCutoffStartsOverAfterADismissalAndWhileAValueChanges() async throws {
        func run(_ prepare: (FakeDriver) -> Void) async throws -> StepOutcome {
            restart()
            driver.snapshotResponse = search()
            prepare(driver)
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            executor.interruptHandlers = [.init(detect: FlowLocator(label: "許可しない"), dismiss: FlowLocator(label: "許可しない"), dismissFallbacks: [])]
            executor.placeholderWaitCutoff = (1.0, { MCPServer.placeholderStands($0, in: $1) })
            var step = FlowStep(action: "tap", locator: FlowLocator(label: "出発地を選択"))
            step.timeout = 2.5
            let outcome = await executor.execute(step)
            XCTAssertFalse(outcome.status.isSuccess)
            return outcome
        }
        let field = search(), front = dialog(app: "com.example.app")
        let start = Date()
        var closedAt: Date?
        let dismissed = try await run { fake in
            fake.onSnapshot = { if closedAt == nil, Date().timeIntervalSince(start) >= 0.6 { fake.snapshotResponse = front } }
            fake.onTap = { closedAt = Date(); fake.snapshotResponse = field }
        }
        XCTAssertNotNil(closedAt)
        XCTAssertFalse("\(dismissed.status)".contains("the wait stopped after"), "\(dismissed.status)")

        var toggled = false
        let checking = try await run { fake in
            fake.onSnapshot = {
                toggled.toggle()
                fake.snapshotResponse.elements[1].checked = toggled
            }
        }
        XCTAssertFalse("\(checking.status)".contains("the wait stopped after"), "\(checking.status)")

        var tick = 0
        let progressing = try await run { fake in
            fake.onSnapshot = {
                tick += 1
                fake.snapshotResponse.elements[1].value = "\(tick)%"
            }
        }
        XCTAssertFalse("\(progressing.status)".contains("the wait stopped after"), "\(progressing.status)")
    }

    // MARK: - 宣言の無い Android のシステムダイアログ

    func testAnUndeclaredSystemDialogEndsTheWait() async throws {
        for before in [home, nil] {
            let waited = try await wait("*検索*", before: before, dialog(), seconds: 5)
            XCTAssertFalse(waited.found)
            XCTAssertLessThan(try XCTUnwrap(waited.alertStopAfter), 1.5)
        }
        // 前のダイアログを閉じた後に別のダイアログが出た
        XCTAssertTrue(MCPServer.waitBlockedBySystemDialog(before: dialog("通知"), previous: dialog(), now: dialog()))
    }

    /// 待つ前から同じダイアログ(閉じた直後の残り)・1回だけの読み・通知シェード・普通のアプリでは止めない
    func testTheWaitGoesOnForADialogThatIsNotNewOrNotADialog() {
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: dialog(), previous: dialog(), now: dialog()))
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: home, previous: home, now: dialog()))
        // 待つ前の木はセッションの番号(素の番号と違う)で来る
        var renumbered = dialog()
        renumbered.elements = renumbered.elements.map { var copy = $0; copy.ref += 60; return copy }
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: renumbered, previous: dialog(), now: dialog()))
        // 設定の権限の画面: 縦(全画面)・横(切り欠きの側だけ離れる)・横の3ボタンナビ(左右とも離れ、上下はいっぱい)
        for window in [FTRect(x: 0, y: 0, width: 390, height: 844), FTRect(x: 30, y: 40, width: 360, height: 764),
                       FTRect(x: 30, y: 0, width: 320, height: 844)] {
            var fullScreen = dialog()
            fullScreen.activeWindowFrame = window
            XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: home, previous: fullScreen, now: fullScreen), "\(window)")
        }
        // 途中の手が出して最後の tap が閉じたダイアログの残り(バッチの前の木には無い)
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: home, beforeLastStep: renumbered.elements, previous: dialog(), now: dialog()))
        XCTAssertTrue(MCPServer.waitBlockedBySystemDialog(before: home, beforeLastStep: home.elements, previous: dialog(), now: dialog()))
        let installer = dialog(app: "com.google.android.packageinstaller")
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: home, previous: installer, now: installer))
        let shade = dialog(app: "com.android.systemui")
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: home, previous: shade, now: shade))
        XCTAssertFalse(MCPServer.waitBlockedBySystemDialog(before: nil, previous: home, now: home))
    }

    // MARK: - 最後の手の後に出た宣言済みのダイアログ

    /// 「経路」を押すとダイアログが出て、「許可しない」を押すと消える画面
    private func raisesDialogOnTap(closes: Bool = true) {
        driver.snapshotResponse = home
        let fake = driver!, dialog = dialog(app: "com.example.app"), search = search(), home = home
        driver.onTap = {
            if fake.calls.last == "tap(ref:2)" {
                if closes { fake.snapshotResponse = search }
            } else if fake.snapshotResponse.elements.count == home.elements.count {
                fake.snapshotResponse = dialog
            }
        }
    }

    private func batch(_ steps: String, _ extra: [String: Any] = [:]) async throws -> String {
        try await server.call(tool: "ft_batch", args: extra.merging(["steps": steps]) { a, _ in a })
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private let declared = "irregularHandler '許可しない' dismiss: '許可しない'; tap '経路'"

    func testADeclaredDialogRaisedByTheLastStepIsClosedBeforeTheScreenIsRead() async throws {
        for extra: [String: Any] in [[:], ["waitFor": "現在地"]] {
            restart()
            raisesDialogOnTap()
            let text = try await batch(declared, extra)
            XCTAssertEqual(driver.calls.filter { $0 == "tap(ref:2)" }.count, 1, "\(driver.calls)")
            XCTAssertTrue(text.contains("after the last step: (closed the declared interruption"), text)
            XCTAssertTrue(text.contains("現在地"), text)
            XCTAssertFalse(text.contains("位置情報の利用"), text)
            XCTAssertFalse(text.contains("did not change after this tap"), text)
            XCTAssertEqual(server.sessionActionCounts[MCPServer.sessionKey([:])], 2)
        }
    }

    /// 宣言が無ければ閉じない・待つ相手がもう出ていれば画面を動かさない・押しても残る相手は押し続けない
    func testTheDialogIsLeftAloneOtherwise() async throws {
        raisesDialogOnTap()
        _ = try await batch("tap '経路'")
        XCTAssertFalse(driver.calls.contains("tap(ref:2)"))

        restart(); raisesDialogOnTap()
        _ = try await batch(declared, ["waitFor": "*位置情報*"])
        XCTAssertFalse(driver.calls.contains("tap(ref:2)"))

        restart(); raisesDialogOnTap(closes: false)
        let text = try await batch(declared, ["waitFor": "現在地", "waitSeconds": 2.0])
        XCTAssertTrue((1...2).contains(driver.calls.filter { $0 == "tap(ref:2)" }.count), "\(driver.calls)")
        XCTAssertTrue(text.contains("位置情報の利用"), text)
    }

    /// 届いたか分からない押しは、最後の手の後の読みが続いても押し直さない(DR-136)
    func testAPressThatMayHaveLandedIsNotRepeatedAfterTheLastStep() async throws {
        for extra: [String: Any] in [[:], ["waitFor": "現在地", "waitSeconds": 1.5]] {
            restart(); raisesDialogOnTap(closes: false)
            let fake = driver!
            driver.onTapThrowing = {
                if fake.calls.last == "tap(ref:2)" { throw NSError(domain: "t", code: 1, userInfo: [NSLocalizedDescriptionKey: "connection lost"]) }
            }
            let text = try await batch(declared, extra)
            XCTAssertEqual(driver.calls.filter { $0 == "tap(ref:2)" }.count, 1, "\(driver.calls)")
            XCTAssertTrue(text.contains("after the last step:"), text)
        }
    }

    /// ft_batch の `waitFor` の途中で出た宣言済みのダイアログも閉じる
    func testABatchClosesADeclaredDialogThatAppearsDuringItsWait() async throws {
        driver.snapshotResponse = home
        let fake = driver!, dialog = dialog(app: "com.example.app"), search = search(), loading = tree([el(1, "staticText", "読み込み中")])
        var readsAfterTap: Int?
        driver.onTap = {
            if fake.calls.last == "tap(ref:2)" {
                readsAfterTap = nil
                fake.snapshotResponse = search
            } else {
                readsAfterTap = 0
                fake.snapshotResponse = loading
            }
        }
        driver.onSnapshot = {
            guard let reads = readsAfterTap else { return }
            readsAfterTap = reads + 1
            if reads == 2 { fake.snapshotResponse = dialog }
        }
        let text = try await batch(declared, ["waitFor": "現在地"])
        XCTAssertEqual(driver.calls.filter { $0 == "tap(ref:2)" }.count, 1, "\(driver.calls)")
        XCTAssertTrue(text.contains("after the last step: (closed the declared interruption"), text)
        XCTAssertTrue(text.contains("waitFor \"現在地\" appeared"), text)
    }

    /// 途中の手が開いた画面の欄は、最後の手の前からあった欄。結果として出る同名のラベルを待ち続ける
    func testABatchKeepsWaitingForAFieldThatWasThereBeforeItsLastStep() async throws {
        driver.snapshotResponse = home
        let fake = driver!, search = search()
        driver.onTap = { fake.snapshotResponse = search }
        let text = try await batch("tap '経路'; tap '現在地'", ["waitFor": "出発地を選択", "waitSeconds": 2.0])
        XCTAssertFalse(text.contains("the wait stopped after"), text)
        restart()
        driver.snapshotResponse = home
        let again = driver!
        driver.onTap = { again.snapshotResponse = search }
        let opened = try await batch("tap '経路'", ["waitFor": "出発地を選択", "waitSeconds": 5.0])
        XCTAssertTrue(opened.contains("the wait stopped after"), opened)
    }

    /// 待っている途中で出た宣言済みのダイアログも閉じ、残りの時間で待ち直す
    func testADeclaredDialogThatAppearsDuringTheWaitIsClosed() async throws {
        let closed = LockedValue(0)
        driver.scriptedSnapshots = [home, dialog(app: "com.example.app"), search()]
        let waited = try await MCPServer.waitFor("現在地", driver: driver, before: home, first: home, seconds: 5) { tree in
            guard tree.elements.contains(where: { $0.label == "許可しない" }) else { return false }
            closed.withLock { $0 += 1 }
            return true
        }
        XCTAssertTrue(waited.found)
        XCTAssertEqual(closed.withLock { $0 }, 1)

        // 期限ぎりぎりに閉じても、閉じた後の画面を1回は読む
        driver.scriptedSnapshots = [dialog(app: "com.example.app"), search()]
        let late = try await MCPServer.waitFor("現在地", driver: driver, before: home, first: home, seconds: 0.1) { tree in
            tree.elements.contains { $0.label == "許可しない" }
        }
        XCTAssertTrue(late.found)
    }

    /// 閉じるのに使った時間は上限からも、応答で言う経過秒からも除く
    func testTheTimeSpentClosingIsNotCountedAgainstTheWait() async throws {
        let closing: (SnapshotResponse) async -> Bool = { tree in
            guard tree.elements.contains(where: { $0.label == "許可しない" }) else { return false }
            try? await Task.sleep(for: .seconds(2.2))
            return true
        }
        driver.scriptedSnapshots = [dialog(app: "com.example.app"), home, home, search()]
        let waited = try await MCPServer.waitFor("現在地", driver: driver, before: home, first: home, seconds: 2, closingDeclared: closing)
        XCTAssertTrue(waited.found)

        driver.scriptedSnapshots = [dialog(app: "com.example.app"), search()]
        let stopped = try await MCPServer.waitFor("出発地を選択", driver: driver, before: home, first: home, seconds: 2.5, closingDeclared: closing)
        XCTAssertLessThan(try XCTUnwrap(stopped.placeholderStopAfter), 2.5)
    }

    // MARK: - 続けて出る iOS のシステムアラート

    /// システムアラートを押した後の数回の応答だけ、次のアラートを聞く。押していなければ聞かない
    func testTheNextFewResponsesAskForAnotherSystemAlert() async throws {
        XCTAssertEqual(MCPServer.alertProbesAfterPress, 3)
        func probes(_ body: () async throws -> Void) async rethrows -> Int {
            let before = driver.calls.filter { $0 == "systemAlert" }.count
            try await body()
            return driver.calls.filter { $0 == "systemAlert" }.count - before
        }
        driver.snapshotResponse = home
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let idle = try await probes { _ = try await server.call(tool: "ft_snapshot", args: [:]) }
        XCTAssertEqual(idle, 0)
        server.expectMoreSystemAlerts(args: [:])
        for index in 1...MCPServer.alertProbesAfterPress {
            let asked = try await probes { _ = try await server.call(tool: "ft_snapshot", args: [:]) }
            XCTAssertEqual(asked, 1, "\(index) 回目")
        }
        let after = try await probes { _ = try await server.call(tool: "ft_snapshot", args: [:]) }
        XCTAssertEqual(after, 0)

        // SpringBoard の木を読みに行ったセッションでは聞かない(聞くとその木を伏せる)
        server.expectMoreSystemAlerts(args: [:])
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.apple.springboard"
        let board = try await probes { _ = try await server.call(tool: "ft_snapshot", args: [:]) }
        XCTAssertEqual(board, 0)
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = nil

        server.expectMoreSystemAlerts(args: [:])
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "連絡先へのアクセス", buttons: ["許可しない"])
        let text = try await server.call(tool: "ft_snapshot", args: [:]).compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.contains("連絡先へのアクセス"), text)
    }
}
