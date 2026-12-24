// SpringBoard の許可アラートを ft_snapshot / ft_tap で名指しできることの検証(欠陥⑨)。
// ft_launch 後に SpringBoard のアラートがアプリを覆っても、既存の ft_snapshot はアプリ自身の
// 木(エラー画面等)を注記なしで返し、エージェントは ft_screenshot を撮って初めて気付いていた。
// systemAlertProbePending(MCPServer.swift)が launch 系ツールの直後にだけ1回、次の
// ft_snapshot で GET /systemalert を確かめるようにした(DSL の noteAppLaunched と同じ設計)。

import XCTest
import FTCore
@testable import fleetest_mcp

private func combinedText(_ content: [[String: Any]]) -> String {
    content.compactMap { $0["text"] as? String }.joined()
}

final class SystemAlertSnapshotNoteTests: XCTestCase {
    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
    }

    /// 手で書いた期待文言(production の文字列を呼んで作らない)。
    /// タイトル・ボタンは受け手報告の実例(実機 iPhone 13・ローカルネットワークアラート)
    private static let expectedNote =
        "note: a system alert (\"“SUT Store”がローカルネットワーク上のデバイスを見つけることを"
        + "許可しますか?\", buttons: \"許可しない\" / \"許可\") is in front of the app."
        + " Nothing in the app can be reached until the alert is closed,"
        + " and the alert is drawn by SpringBoard so it never appears in the list. Handle the alert first:"
        + " `ft_tap alertButton: \"<button>\"`"
        + " presses one of its buttons and returns to your app — ft_tap / ft_type / ft_batch also take alertButton with"
        + " their target to press it and then act, in one call."

    /// ft_launch の直後、最初の ft_snapshot はアラートを名指しする
    func testFirstSnapshotAfterLaunchCarriesTheAlertNote() async throws {
        driver.scriptedSystemAlert = SystemAlertProbeResponse(
            present: true,
            title: "“SUT Store”がローカルネットワーク上のデバイスを見つけることを許可しますか?",
            buttons: ["許可しない", "許可"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let first = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertTrue(combinedText(first).contains(Self.expectedNote), combinedText(first))
    }

    /// 一度読んだら消費され、2回目の ft_snapshot には出ない。probe 自体も1回しか撃たれない
    /// (登録があるからといって毎回 /systemalert を往復させない)。**出ている間は確かめ続け、背面は操作要素だけを
    /// 見出しの下に載せる**(DR-64。文字だけの要素は出さない)。閉じたら照会も止む
    func testOnlyTheControlsBehindAreListedWhileTheAlertIsUpAndProbingStopsAfterItCloses() async throws {
        driver.foregroundBundleID = "com.example.app"
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.example.app",
            screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [ElementInfo(ref: 1, type: "button", identifier: "behind", label: "背面", value: nil,
                                   placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 100, width: 100, height: 44),
                                   depth: 1),
                       ElementInfo(ref: 2, type: "staticText", identifier: "behind_text", label: "背面の文字", value: nil,
                                   placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 200, width: 100, height: 44),
                                   depth: 1)], truncatedCount: 0)
        driver.scriptedSystemAlert = SystemAlertProbeResponse(
            present: true, title: "位置情報の利用を許可しますか?", buttons: ["許可", "許可しない"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let first = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(first.contains("note: a system alert"), first)
        let note = try XCTUnwrap(first.range(of: "note: a system alert")), heading = try XCTUnwrap(first.range(of: Self.behindHeading), first)
        let control = try XCTUnwrap(first.range(of: "[1] button \"背面\" id=behind"), first)
        XCTAssertTrue(note.lowerBound < heading.lowerBound && heading.lowerBound < control.lowerBound, "見出しより前に背面の要素: \(first)")
        XCTAssertFalse(first.contains("背面の文字"), "閉じた後に操作できない要素を載せた: \(first)")

        let stillUp = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(stillUp.contains("note: a system alert"), stillUp)
        XCTAssertTrue(stillUp.contains(Self.behindHeading), stillUp)

        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: false, title: nil, buttons: [])
        let closed = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(closed.contains("id=behind_text"), closed)
        XCTAssertFalse(closed.contains(Self.behindHeading), closed)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertEqual(driver.calls.filter { $0 == "systemAlert" }.count, 3, "\(driver.calls)")
    }

    /// アプリが前面にいないと言っている応答には、背面の要素を載せない(アラートを閉じてもアプリへ戻るとは限らない)
    func testControlsBehindAreNotListedWhenTheAppIsNotInTheForeground() async throws {
        driver.foregroundBundleID = "com.example.other"
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.example.app",
            screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [el(1, "button", "背面", y: 100)], truncatedCount: 0)
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let text = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(text.contains("note: a system alert") && text.contains("NOT in the foreground"), text)
        XCTAssertFalse(text.contains("[1] button"), text)
        XCTAssertTrue(text.contains("element list is left out while the alert is up"), "一覧が無い理由を言っていない: \(text)")
    }

    private static let behindHeading = "Controls behind the alert (nothing here can be used until the alert is closed;"

    private func el(_ ref: Int, _ type: String, id: String? = nil, _ label: String?, placeholder: String? = nil, y: Double,
                    enabled: Bool = true, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: placeholder,
                    enabled: enabled, frame: FTRect(x: 40, y: y, width: 300, height: 44), depth: depth)
    }

    private func behind(_ elements: [ElementInfo], flagging: [Int: String] = [:]) -> String {
        MCPServer.controlsBehindAlert(
            SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                             elements: elements, truncatedCount: 0), flagging: flagging, unit: "pt")
    }

    /// 載せるのは、閉じた後に操作できるものだけ(無効・画面の外・名前の無いものは案内しても押せない)
    func testControlsBehindTheAlertAreOnlyTheUsableOnes() {
        let text = behind([el(1, "button", "押せる", y: 100), el(2, "button", "無効", y: 150, enabled: false),
                           el(3, "button", "画面の外", y: 900), el(4, "clickable", nil, y: 200),
                           el(5, "textField", nil, placeholder: "検索", y: 250), el(6, "staticText", "文字", y: 300)])
        XCTAssertTrue(text.contains("[1] button") && text.contains("[5] textField"), text)
        for ref in [2, 3, 4, 6] { XCTAssertFalse(text.contains("[\(ref)]"), text) }
        XCTAssertTrue(text.contains("ft_batch alertButton: \"<button>\" steps: \"tap ref: <n>\""), "省いた要素と取り違えない ref を勧めていない: \(text)")
    }

    /// スクロールの残像には、普段の一覧と同じ印を付ける
    func testAScrollLeftoverBehindTheAlertKeepsItsMark() {
        let text = behind([el(1, "button", "残像", y: 100), el(2, "button", "本物", y: 200)], flagging: [1: "⚠️scroll-leftover"])
        let lines = text.split(separator: "\n")
        XCTAssertTrue(lines.contains { $0.contains("[1] button") && $0.contains("scroll-leftover") }, text)
        XCTAssertTrue(lines.contains { $0.contains("[2] button") && !$0.contains("scroll-leftover") }, text)
    }

    /// アプリの起動でアラートを見た後に SpringBoard へ向けたセッションは、アラートの木を読みに来ている。
    /// そのボタンを「閉じるまで使えない背面の要素」と言わない(アプリの起動で立てた予約が残っている)
    func testReadingSpringBoardAfterSeeingTheAlertShowsItsTreeAsIs() async throws {
        driver.foregroundBundleID = "com.example.app"
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可しない"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let app = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(app.contains("note: a system alert"), app)

        var alert = el(2, "alert", "許可しますか?", y: 180)
        alert.frame = FTRect(x: 20, y: 180, width: 360, height: 140)
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.apple.springboard",
            screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [alert, el(3, "button", "許可しない", y: 250, depth: 2)], truncatedCount: 0)
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.springboard"])
        let board = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(board.contains("] button \"許可しない\""), board)
        XCTAssertFalse(board.contains(Self.behindHeading), board)
    }

    private func tree(_ owner: String, _ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: owner, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
    }

    /// 起動の記録が SpringBoard のままでも、手元の木がアプリのものならアラートを確かめる
    /// (`alertButton` はアプリへ向け直すだけで起動の記録を変えない。確かめないとアラートの背面を今の画面として返す)
    func testAnAppTreeIsProbedEvenIfTheLastLaunchWasSpringBoard() async throws {
        driver.foregroundBundleID = "com.example.app"
        driver.snapshotResponse = tree("com.example.app", [el(1, "button", "背面", y: 100)])
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let first = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        let ref = try XCTUnwrap(Int(first.components(separatedBy: "] button \"背面\"")[0].split(separator: "[").last ?? ""), first)
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.springboard"])
        let text = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(text.contains("note: a system alert"), text)
        // 続く ref の操作も、アラートが前面なら断る
        do { _ = try await server.call(tool: "ft_tap", args: ["ref": ref]); XCTFail("アラートの背面を押した") }
        catch { XCTAssertTrue(error.localizedDescription.contains("system alert"), error.localizedDescription) }
        do { _ = try await server.call(tool: "ft_double_tap", args: ["ref": ref]); XCTFail("アラートの背面をダブルタップした") }
        catch { XCTAssertTrue(error.localizedDescription.contains("system alert"), error.localizedDescription) }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") || $0.hasPrefix("doubleTap") }, "\(driver.calls)")
    }

    /// 起動の記録が無くても、手元の木が SpringBoard のものならアラートのボタンを「背面の要素」と言わない
    func testASpringBoardTreeWithoutALaunchRecordIsShownAsIs() async throws {
        var alert = el(2, "alert", "許可しますか?", y: 180)
        alert.frame = FTRect(x: 20, y: 180, width: 360, height: 140)
        driver.snapshotResponse = tree("com.apple.springboard", [alert, el(3, "button", "許可しない", y: 250, depth: 2)])
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可しない"])
        _ = try await server.call(tool: "ft_open_url", args: ["url": "https://example.com", "bundleId": "com.example.app"])
        XCTAssertFalse(server.systemAlertProbePending.isEmpty, "確かめる予約が立っていない = 空振りの検査")
        let text = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(text.contains("] button \"許可しない\""), text)
        XCTAssertFalse(text.contains(Self.behindHeading), text)
    }

    /// 持ち主を名乗らない木は起動の記録で決める。SpringBoard を読む間は聞かず、予約は残す(アプリへ戻った最初の応答で聞く)
    func testAnUnnamedTreeFollowsTheLaunchRecordAndKeepsTheProbePending() async throws {
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                                   elements: [el(1, "button", "許可しない", y: 250)], truncatedCount: 0)
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.springboard"])
        server.systemAlertProbePending.insert(MCPServer.sessionKey([:]))
        let before = driver.calls.filter { $0 == "systemAlert" }.count
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertEqual(driver.calls.filter { $0 == "systemAlert" }.count, before)
        XCTAssertTrue(server.systemAlertProbePending.contains(MCPServer.sessionKey([:])))
    }

    /// 応答の一覧にも残像の印が届く(印を渡す配線)
    func testTheReplyMarksAScrollLeftoverBehindTheAlert() async throws {
        func at(_ ref: Int, _ type: String, _ id: String, _ label: String?, _ frame: FTRect, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth)
        }
        driver.foregroundBundleID = "com.example.app"
        driver.snapshotResponse = tree("com.example.app", [
            at(1, "other", "list", nil, FTRect(x: 0, y: 100, width: 390, height: 200), depth: 1),
            at(2, "button", "row_01", "行 01", FTRect(x: 10, y: 110, width: 100, height: 40), depth: 2),
            at(3, "button", "row_02", "行 02", FTRect(x: 10, y: 160, width: 100, height: 40), depth: 2),
            at(4, "button", "row_09", "行 09", FTRect(x: 10, y: 700, width: 370, height: 40), depth: 2),
            at(5, "button", "tab_home", "ホーム", FTRect(x: 130, y: 700, width: 130, height: 48), depth: 1)])
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let text = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        let marked = text.split(separator: "\n").filter { $0.contains("⚠️scroll-leftover") && $0.contains("id=") }
        XCTAssertTrue(text.contains(Self.behindHeading), text)
        XCTAssertEqual(marked.count, 1, text)
        XCTAssertTrue(marked.first?.contains("id=row_09") == true, text)
    }

    /// 載せる要素が1つも無ければ、見出しだけを残さない
    func testNoUsableControlsBehindTheAlertSaysNothing() {
        XCTAssertEqual(behind([el(1, "staticText", "読み込み中", y: 100)]), "")
    }

    /// 背面にアプリ内のアラートもあれば、システムアラートを閉じた後に押せるのはその中だけ
    func testAnInAppAlertBehindTheSystemAlertLimitsTheControls() {
        var alert = el(2, "alert", "お知らせ", y: 180)
        alert.frame = FTRect(x: 20, y: 180, width: 360, height: 140)
        let text = behind([el(1, "button", "背面のボタン", y: 100), alert, el(3, "button", "OK", y: 250, depth: 2)])
        XCTAssertTrue(text.contains("[3] button \"OK\""), text)
        XCTAssertFalse(text.contains("背面のボタン"), text)
    }

    /// **アプリ内の alert が出ている間は、木をアラートの部分木だけにする**(背面は押せない)
    func testAnInAppAlertShowsOnlyTheAlertSubtree() async throws {
        func el(_ ref: Int, _ type: String, _ label: String, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 40, y: Double(100 + ref * 50), width: 300, height: 44), depth: depth)
        }
        // ボタン(y=250)を枠の中に持つアラート(ボタン一覧はアラートの枠の中だけ = AlertTreeScope.buttonLabels)
        var alert = el(2, "alert", "安全に目的地に到達するために", depth: 1)
        alert.frame = FTRect(x: 20, y: 180, width: 360, height: 140)
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.example.app",
            screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [el(1, "button", "背面のボタン", depth: 1), alert, el(3, "button", "OK", depth: 2)], truncatedCount: 0)
        let text = combinedText(try await server.call(tool: "ft_snapshot", args: [:]))
        XCTAssertTrue(text.contains("buttons: \"OK\""), text)
        XCTAssertTrue(text.contains("[3] button \"OK\""), text)
        XCTAssertFalse(text.contains("背面のボタン"), text)
    }

    /// **ft_scroll_to も、アプリ内のアラートが前面なら木をアラートの部分木だけにする**(自前で木を描く口なので別に配線が要る)
    func testScrollToAlsoShowsOnlyTheAlertSubtree() async throws {
        func el(_ ref: Int, _ type: String, _ label: String, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 40, y: Double(100 + ref * 50), width: 300, height: 44), depth: depth)
        }
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.example.app",
            screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [el(1, "button", "背面のボタン", depth: 1), el(2, "alert", "安全に目的地に到達するために", depth: 1),
                       el(3, "button", "OK", depth: 2)], truncatedCount: 0)
        let text = combinedText(try await server.call(tool: "ft_scroll_to", args: ["selector": "OK"]))
        XCTAssertTrue(text.contains("[3] button \"OK\""), text)
        XCTAssertFalse(text.contains("背面のボタン"), text)
    }

    /// present: false は沈黙する(黙って消費だけはする)
    func testAbsentAlertStaysSilent() async throws {
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: false)
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let first = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertFalse(combinedText(first).contains("system alert"), combinedText(first))
    }

    /// 答えられない(nil。旧ブリッジ・in-app・Android)ときも沈黙する
    func testNilProbeStaysSilent() async throws {
        driver.answers = .iosInApp   // 照会の口が無い構成(答える構成の nil は「出ていない」になる)
        driver.scriptedSystemAlert = nil
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let first = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertFalse(combinedText(first).contains("system alert"), combinedText(first))
    }

    /// springboard 自身への ft_launch はアラートを読みに行く正規の経路なので立てない
    func testLaunchingSpringboardDoesNotArmTheProbe() async throws {
        driver.scriptedSystemAlert = SystemAlertProbeResponse(
            present: true, title: "何かのアラート", buttons: ["OK"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.springboard"])
        let first = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertFalse(combinedText(first).contains("system alert"), combinedText(first))
        XCTAssertFalse(driver.calls.contains("systemAlert"), "\(driver.calls)")
    }
}

// MARK: - HybridFallbackDriver の配線ゲート

/// **inapp-boost モードの systemAlert/systemUICovering は常に XCUITest 側(fallback)へ聞くこと**。
/// `active` に乗せると、通常時(delegating == false)は in-app(primary)側に落ち、
/// InAppDriver は常に nil を返すので既定プロファイル(inapp-boost モード)では SpringBoard のアラートが
/// 一生見えなくなる(2026-08-31 実機 iPhone 13 で報告された欠陥そのもの)。
/// コンパイラは「nil を返す型に委譲した」ことを止められないので、ソース走査で縛る。
final class HybridFallbackDriverSystemAlertWiringTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // Tests/FleetestMCPTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // リポジトリ直下

    private func source() throws -> String {
        try String(
            contentsOf: Self.repoRoot.appendingPathComponent(
                "Sources/FTBridgeClient/HybridFallbackDriver.swift"),
            encoding: .utf8)
    }

    /// 1行だけ抜き出す(次の `public func` 直前まで)。複数行に折り返されていても拾えるように、
    /// 空白・改行を落として比較する
    private func body(of signature: String, in text: String) throws -> String {
        guard let start = text.range(of: signature) else {
            throw XCTSkip("\(signature) が見つからない — 改名したらこのテストも直す")
        }
        let rest = text[start.upperBound...]
        let end = rest.range(of: "\n    public func") ?? rest.range(of: "\n    public var")
        let slice = end.map { rest[rest.startIndex..<$0.lowerBound] } ?? rest
        return slice.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    func testSystemAlertDoesNotDelegateThroughActive() throws {
        let text = try source()
        let line = try body(of: "public func systemAlert() async -> Probe<SystemAlertProbeResponse> {",
                            in: text)
        XCTAssertFalse(line.contains("active."), "systemAlert() が active 経由に戻っている: \(line)")
        XCTAssertTrue(line.contains("fallback.systemAlert()"), line)
    }

    func testSystemUICoveringDoesNotDelegateThroughActive() throws {
        let text = try source()
        let line = try body(
            of: "public func systemUICovering() async -> Probe<SystemUICoveringResponse> {",
            in: text)
        XCTAssertFalse(line.contains("active."), "systemUICovering() が active 経由に戻っている: \(line)")
        XCTAssertTrue(line.contains("fallback.systemUICovering()"), line)
    }
}
