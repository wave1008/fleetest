// ref の出自がアプリを跨いだときに断る(2026-08-13・軸②「アプリ切替」の監査で実機再現)。
//
// ref の世代は sessionKey(= 機)ごとで、アプリでは区切っていない。同じ機で別アプリを起動すると
// 前のアプリで採った ref が次のアプリの木へ再照合され、#id が同じなら黙って当たる。
// E2E の 5 SUT は #id・ラベルが共通契約なので机上の話ではない —— 実測(iOS・同一機)で
// com.ftester.e2e の #nav_selector(ref 54)を採ってから com.ftester.e2e.ios を launch して
// 撃つと `tap [54] done` で別アプリの同名要素を叩き、注記は「1px 動いた・周囲のレイアウトが
// 変わった」と自信を持って誤説明した。

import XCTest
import FTCore
@testable import fleetest_mcp

final class RefAppProvenanceTests: XCTestCase {

    private func snapshot(_ bundleID: String?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: bundleID,
                         screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: [], truncatedCount: 0)
    }

    /// **本命**: 採った木と今の木でアプリが違えば断る
    func testARefTakenInAnotherAppIsRefused() {
        let message = MCPServer.refFromAnotherAppMessage(
            ref: 54, takenFrom: snapshot("com.ftester.e2e"), fresh: snapshot("com.ftester.e2e.ios"), screenAttached: false)
        XCTAssertNotNil(message)
        XCTAssertTrue(message!.contains("com.ftester.e2e"), message!)
        XCTAssertTrue(message!.contains("com.ftester.e2e.ios"),
                      "今どのアプリが前面かを名指ししていない: \(message!)")
        XCTAssertTrue(message!.contains("ft_snapshot"), message!)
    }

    /// 前面がシェード(systemui)のときは、読み直しでなく閉じ方を言う(読み直してもシェードの木で欄は出てこない)
    func testARefRefusedBehindTheShadeSaysHowToCloseIt() {
        let message = MCPServer.refFromAnotherAppMessage(
            ref: 3, takenFrom: snapshot("com.ftester.e2e"), fresh: snapshot("com.android.systemui"), screenAttached: false)
        XCTAssertNotNil(message)
        XCTAssertTrue(message!.contains("ft_navigate back"), message!)
        XCTAssertFalse(message!.contains("use the new refs"), message!)
    }

    /// 同じアプリなら何もしない(通常の再照合を邪魔しない)
    func testTheSameAppIsNotRefused() {
        XCTAssertNil(MCPServer.refFromAnotherAppMessage(
            ref: 1, takenFrom: snapshot("com.example.app"), fresh: snapshot("com.example.app"), screenAttached: false))
    }

    /// **「分からない」を「変わった」と読まない**(旧ブリッジは sessionBundleID を返さない)。
    /// ここで断ると、その構成では ref がまったく使えなくなる
    func testUnknownBundleIDOnEitherSideIsNotRefused() {
        XCTAssertNil(MCPServer.refFromAnotherAppMessage(
            ref: 1, takenFrom: snapshot(nil), fresh: snapshot("com.example.app"), screenAttached: false))
        XCTAssertNil(MCPServer.refFromAnotherAppMessage(
            ref: 1, takenFrom: snapshot("com.example.app"), fresh: snapshot(nil), screenAttached: false))
        XCTAssertNil(MCPServer.refFromAnotherAppMessage(
            ref: 1, takenFrom: nil, fresh: snapshot("com.example.app"), screenAttached: false))
    }

    // MARK: - 配線(純粋関数だけを固定すると、呼び出しを外す変異が生き残る)

    private func tree(_ bundleID: String, id: String) -> SnapshotResponse {
        SnapshotResponse(
            sessionBundleID: bundleID,
            screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [ElementInfo(ref: 1, type: "button", identifier: id, label: "セレクタ",
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 16, y: 166, width: 370, height: 48), depth: 1)],
            truncatedCount: 0)
    }

    /// **ft_tap がガードを通ること**。兄弟アプリは同じ id を出すので、木の見た目では区別が付かない
    /// —— 前のアプリで採った ref がそのまま当たってしまう形を、実際の呼び出しで固定する
    func testTapRefusesARefTakenBeforeTheAppChanged() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = tree("com.ftester.e2e", id: "nav_selector")
        _ = try await server.call(tool: "ft_snapshot", args: [:])

        // 同じ機で別アプリへ切り替える(id もラベルも同じ = 木では見分けが付かない)
        driver.snapshotResponse = tree("com.ftester.e2e.ios", id: "nav_selector")
        do {
            _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
            XCTFail("別アプリで採った ref がそのまま当たった")
        } catch {
            XCTAssertTrue("\(error)".contains("com.ftester.e2e.ios"), "\(error)")
            XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap") },
                           "拒否したはずなのに tap が発射されている: \(driver.calls)")
        }
    }

    /// 同じアプリのままなら従来どおり通る(ガードが常時拒否になっていないこと)
    func testTapStillWorksWhenTheAppDidNotChange() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = tree("com.ftester.e2e", id: "nav_selector")
        _ = try await server.call(tool: "ft_snapshot", args: [:])

        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("tap") }, "\(driver.calls)")
    }

    /// **2回目の試行でも断ること**(2026-08-13 のレビュー指摘)。`adoptSnapshot` は
    /// 「同じ木」なら世代を**その場で上書き**するが、`identity` は frame を見ないので
    /// **兄弟アプリの同じ画面は同じ木に見える**。アプリの一致を要求しないと、1回目の拒否で
    /// 世代が新しいアプリの `sessionBundleID` に塗り替わり、**同じ呼び出しの2回目が通る**
    /// —— 1回断ってから通すのは、黙って通すより悪い
    func testTheRefusalSurvivesAnImmediateRetry() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = tree("com.ftester.e2e", id: "nav_selector")
        _ = try await server.call(tool: "ft_snapshot", args: [:])

        driver.snapshotResponse = tree("com.ftester.e2e.ios", id: "nav_selector")
        for attempt in 1...2 {
            do {
                _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
                XCTFail("\(attempt) 回目で別アプリの ref が通った")
            } catch {
                XCTAssertTrue("\(error)".contains("com.ftester.e2e.ios"), "\(attempt): \(error)")
            }
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap") }, "\(driver.calls)")
    }

    /// **ref を食う3つ目の経路**(`scrollFrame: <ref>`)にも同じガードが要る。
    /// 容器の ref も id・ラベルで再照合されるので、放置すると別アプリの同名容器の中で
    /// ジェスチャが走る
    func testScrollFrameRefIsAlsoGuarded() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = tree("com.ftester.e2e", id: "list_rows")
        _ = try await server.call(tool: "ft_snapshot", args: [:])

        driver.snapshotResponse = tree("com.ftester.e2e.ios", id: "list_rows")
        do {
            _ = try await server.call(tool: "ft_swipe",
                                      args: ["finger": "up", "scrollFrame": 1])
            XCTFail("別アプリで採った scrollFrame の ref が通った")
        } catch {
            XCTAssertTrue("\(error)".contains("com.ftester.e2e.ios"), "\(error)")
        }
    }

    /// 今の画面を添えるときは撮り直しを促さない(添えた木の ref を使わせる)
    func testTheAttachedFormPointsAtTheScreenBelow() {
        let message = MCPServer.refFromAnotherAppMessage(
            ref: 12, takenFrom: snapshot("com.example.app"),
            fresh: snapshot("com.google.android.permissioncontroller"), screenAttached: true)!
        XCTAssertTrue(message.contains("shown below"), message)
        XCTAssertFalse(message.contains("Take a fresh ft_snapshot"), message)
    }

    /// **断りに今の画面を添える**(許可ダイアログが後から出た形。初見の評価で次に必ず ft_snapshot を撮っていた)。
    /// 添えた木の ref はそのまま撃てる = 撮り直しの1回が要らない
    func testTheRefusalCarriesTheCurrentScreenWithUsableRefs() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = tree("com.ftester.e2e", id: "nav_selector")
        _ = try await server.call(tool: "ft_snapshot", args: [:])

        driver.snapshotResponse = tree("com.google.android.permissioncontroller", id: "permission_deny_button")
        var refusal = ""
        do {
            _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
            XCTFail("別アプリの前面で ref が通った")
        } catch { refusal = error.localizedDescription }
        guard let line = refusal.split(separator: "\n").first(where: { $0.contains("id=permission_deny_button") }) else {
            return XCTFail("今の画面が添えられていない: \(refusal)")
        }
        let ref = Int(line.split(separator: "]").first!.split(separator: "[").last!)!
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap") }, "\(driver.calls)")
        _ = try await server.call(tool: "ft_tap", args: ["ref": ref])
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("tap") }, "添えた木の ref で押せない: \(driver.calls)")
    }

    /// シェード(systemui)の前では添えない(閉じ方を言う文言のまま。その木では欄が出てこない)
    func testTheShadeRefusalDoesNotAttachItsTree() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = tree("com.ftester.e2e", id: "nav_selector")
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = tree("com.android.systemui", id: "qs_tile")
        do {
            _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
            XCTFail("シェードの前で ref が通った")
        } catch {
            XCTAssertTrue("\(error)".contains("ft_navigate back"), "\(error)")
            XCTAssertFalse("\(error)".contains("id=qs_tile"), "\(error)")
        }
    }

    // MARK: - セレクタの一致なし(ref を使わない呼び手。Android の権限ダイアログは窓ごと別のアプリで、アラートの判定に掛からない)

    private func parsed(_ text: String) -> FTSelector { try! MCPServer.parseSelectorArgument(text, argument: "selector") }

    /// 起こしたアプリと木の持ち主が違えば、前面の木で探したと言い、撮り直しも一覧の送りも促さない
    func testASelectorMissOverAnotherAppSaysSoWithoutAskingForASnapshot() {
        let message = MCPServer.frontAppChangedMiss(
            "経路", parsed: parsed("経路"), launched: "com.example.app",
            snapshot: snapshot("com.google.android.permissioncontroller"), isAndroid: true, framework: nil)!
        XCTAssertTrue(message.contains("belongs to com.google.android.permissioncontroller"), message)
        XCTAssertTrue(message.contains("In that tree, no element matches 経路"), message)
        XCTAssertFalse(message.contains("Behind it"), message)
        XCTAssertFalse(message.contains("Take an ft_snapshot"), message)
        XCTAssertFalse(message.contains("ft_scroll_to"), message)
    }

    /// 同じアプリ・不明・シェードは従来の文(nil)
    func testASelectorMissKeepsThePlainFormOtherwise() {
        func miss(_ launched: String?, _ owner: String?) -> String? {
            MCPServer.frontAppChangedMiss("x", parsed: parsed("x"), launched: launched, snapshot: snapshot(owner),
                                          isAndroid: true, framework: nil)
        }
        XCTAssertNil(miss("com.example.app", "com.example.app"))
        XCTAssertNil(miss(nil, "com.example.app"))
        XCTAssertNil(miss("com.example.app", nil))
        XCTAssertNil(miss("com.example.app", "com.android.systemui"))
    }

    /// **配線**: セレクタが見つからず、木が別のアプリのものなら、今の画面(ref つき)を添えて断り、その ref で押せる
    func testASelectorMissOverAnotherAppCarriesTheCurrentScreen() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.ftester.e2e"
        driver.snapshotResponse = tree("com.google.android.permissioncontroller", id: "permission_deny_button")
        var refusal = ""
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "経路"])
            XCTFail("見つからないセレクタが通った")
        } catch { refusal = error.localizedDescription }
        XCTAssertTrue(refusal.contains("belongs to com.google.android.permissioncontroller"), refusal)
        guard let line = refusal.split(separator: "\n").first(where: { $0.contains("id=permission_deny_button") }) else {
            return XCTFail("今の画面が添えられていない: \(refusal)")
        }
        let ref = Int(line.split(separator: "]").first!.split(separator: "[").last!)!
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap") }, "\(driver.calls)")
        _ = try await server.call(tool: "ft_tap", args: ["ref": ref])
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("tap") }, "添えた木の ref で押せない: \(driver.calls)")
    }
}
