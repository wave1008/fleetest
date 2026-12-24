// 書き間違えた手を断るときに、そのまま送り直せる書き方を返す(DR-378)

import XCTest
import FTCore
@testable import fleetest_mcp

final class AuthoringRewriteHintTests: XCTestCase {

    private func matches(_ selector: String, _ label: String) -> Bool {
        let parsed = FTSelector.parse(selector)
        let element = ElementInfo(ref: 1, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)
        return ([parsed.primary] + parsed.fallbacks).contains { LocatorResolver.candidates($0, elements: [element])?.isEmpty == false }
    }

    /// 途中の `*` は同じ意味の正規表現へ直して示し、示した形は実際に当たる
    func testInnerWildcardIsRewrittenAsARegexThatMatches() throws {
        let written = try XCTUnwrap(MCPServer.innerWildcardAsRegex("*22:5*–*||*23:*–*"))
        XCTAssertEqual(written, "textMatches=22:5.*–||textMatches=23:.*–")
        XCTAssertTrue(matches(written, "22:51 – 23:20"))
        XCTAssertTrue(matches(written, "23:05–23:40"))
        XCTAssertFalse(matches(written, "21:51 – 22:20"))
        XCTAssertTrue(try XCTUnwrap(MCPServer.innerWildcardWaitForRefusal("*22:5*–*||*23:*–*")).contains("\"\(written)\""))
    }

    /// **示した書き方は同じ検査を通る**(断ると同じ断りを繰り返す)。端の空白を落とした形でも画面の文字に当たる
    func testTheSuggestedFormIsNotRefusedAgain() throws {
        for written in ["*22:5*–*||*23:*–*", "19:* – *", "a*b"] {
            let rewritten = try XCTUnwrap(MCPServer.innerWildcardAsRegex(written), written)
            XCTAssertNil(MCPServer.innerWildcardWaitForRefusal(rewritten), rewritten)
            XCTAssertEqual(MCPServer.innerWildcardHint(rewritten), "")
        }
        XCTAssertNil(MCPServer.innerWildcardWaitForRefusal("textMatches=19:.*–"))
        XCTAssertTrue(matches(try XCTUnwrap(MCPServer.innerWildcardAsRegex("19:* – *")), "19:02 – 20:03"))
    }

    /// 端に `*` の無い側は留める・記号は文字どおり・ほかの節はそのまま
    func testRewriteKeepsAnchorsAndLiterals() throws {
        XCTAssertEqual(MCPServer.innerWildcardAsRegex("a*b"), "textMatches=^a.*b$")
        XCTAssertEqual(MCPServer.innerWildcardAsRegex("a*b*||#done"), "textMatches=^a.*b||#done")
        let money = try XCTUnwrap(MCPServer.innerWildcardAsRegex("*(1.5*km*"))
        XCTAssertNoThrow(try MCPServer.parseSelectorArgument(money, argument: "waitFor"))
        XCTAssertTrue(matches(money, "約(1.5 km)"))
        XCTAssertFalse(matches(money, "約(1x5 km)"))
    }

    /// 同じ意味に写せない形は書き換えを示さず、断片で待てと言う
    func testRewriteIsWithheldWhenItCannotBeWritten() throws {
        XCTAssertNil(MCPServer.innerWildcardAsRegex(".button&&a*b"))
        XCTAssertNil(MCPServer.innerWildcardAsRegex("(19:*分|20:*分)"), "代替の片方が消える")
        XCTAssertTrue(try XCTUnwrap(MCPServer.innerWildcardWaitForRefusal(".button&&a*b")).contains("Wait for one fragment"))
    }

    func testArgumentBeforeTheCommandNameShowsTheReorderedStep() {
        func message(_ line: String) -> String {
            do { _ = try MCPServer.planBatchStep(line, stepIndex: 0); return "" } catch { return error.localizedDescription }
        }
        XCTAssertTrue(message("ref: 196 tap").contains("follow: tap ref: 196 (a ref works only in the first step)"), message("ref: 196 tap"))
        XCTAssertTrue(message("ref: 196").contains("follow: tap ref: <n> ("), message("ref: 196"))
        XCTAssertTrue(message("ref: 196 foo").contains("follow: tap ref: <n> ("), message("ref: 196 foo"))
        XCTAssertTrue(message("waitSeconds: 10 tap").contains("tap '#id' waitSeconds: …"), message("waitSeconds: 10 tap"))
        XCTAssertTrue(message("ref: 196 tap waitSeconds: 10").contains("follow: tap ref: <n> ("), message("ref: 196 tap waitSeconds: 10"))
        XCTAssertTrue(message("x: 50 y: 90 tap").contains("follow: tap x: <n> y: <n>."), message("x: 50 y: 90 tap"))
        XCTAssertTrue(message("maxSwipes: 3 tap '#a'").contains("follow: <command> maxSwipes: …"), message("maxSwipes: 3 tap '#a'"))
        XCTAssertTrue(message("selector: '#a' tap").contains("follow: tap '#id'."), message("selector: '#a' tap"))
        XCTAssertNoThrow(try MCPServer.planBatchStep("tap ref: 196", stepIndex: 0))
    }

    /// 命令名や `launch:` に `:` を付けた形は「引数が先」と扱わない(命令ごとの案内を残す)
    func testCommandNamesFollowedByAColonKeepTheirOwnGuidance() {
        func message(_ line: String) -> String {
            do { _ = try MCPServer.planBatchStep(line, stepIndex: 0); return "" } catch { return error.localizedDescription }
        }
        XCTAssertTrue(message("launch: 'com.example.app'").contains("ft_batch does not run app launches"), message("launch: 'com.example.app'"))
        XCTAssertTrue(message("tap: '#btn_next'").contains("Signature: tap("), message("tap: '#btn_next'"))
        XCTAssertFalse(message("waitFor: '#a'").contains("tap '#id' waitFor"), message("waitFor: '#a'"))
    }

    /// プレースホルダーの案内は部分一致ではない = 動かない画面では上限まで待たずに切り上げ、外れた応答に案内を載せる
    func testPlaceholderHintDoesNotHoldTheWaitToTheDeadline() async throws {
        let field = ElementInfo(ref: 1, type: "textField", identifier: "q", label: nil, value: "東京駅", placeholder: "出発地を選択",
                                enabled: true, frame: FTRect(x: 0, y: 0, width: 200, height: 40), depth: 1)
        let tree = SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                    elements: [field], truncatedCount: 0)
        let driver = FakeDriver()
        driver.snapshotResponse = tree
        let waited = try await MCPServer.waitFor("出発地を選択", driver: driver, before: nil, first: tree, seconds: 0.5)
        XCTAssertFalse(waited.found)
        XCTAssertNil(waited.partialSeenAfter, waited.partialHint)
        XCTAssertTrue(MCPServer.notationHint("出発地を選択", in: tree).contains("placeholder=出発地を選択"))
    }

    private func refusal(_ lines: [String]) throws -> String? {
        MCPServer.tapOnHandledButtonRefusal(try lines.map { try MCPServer.planBatchStep($0, stepIndex: 1).step })
    }

    func testTapOnTheButtonTheHandlerAlwaysPressesIsRefused() throws {
        let text = try XCTUnwrap(try refusal(["irregularHandler '許可しない' dismiss: '許可しない'", "tap '許可しない'", "tap '次へ'"]))
        XCTAssertTrue(text.hasPrefix("step 2:"), text)
        XCTAssertTrue(text.contains("drop the tap"), text)
        // 後ろに手が無ければ tap を消せとは言わない(宣言だけではダイアログが閉じない)
        // 次が対象の無い手(その前では宣言が閉じない)でも同じ
        for tail in [[], ["swipe .up"], ["tap x: 10 y: 10", "tap '次へ'"]] {
            let last = try XCTUnwrap(try refusal(["irregularHandler '許可しない' dismiss: '許可しない'", "tap '許可しない'"] + tail))
            XCTAssertFalse(last.contains("drop the tap"), last)
            XCTAssertTrue(last.contains("drop the handler and keep the tap"), last)
        }
    }

    /// 題名で検出する宣言・使い切る宣言・別のボタン・宣言より前の tap は断らない
    func testLegitimateTapsAreNotRefused() throws {
        XCTAssertNil(try refusal(["irregularHandler '*位置情報*' dismiss: '許可しない'", "tap '許可しない'"]))
        XCTAssertNil(try refusal(["irregularHandler '閉じる' dismiss: '閉じる' times: 1", "tap '閉じる'"]))
        XCTAssertNil(try refusal(["irregularHandler '閉じる' dismiss: '閉じる'", "tap '次へ'"]))
        XCTAssertNil(try refusal(["tap '閉じる'", "irregularHandler '閉じる' dismiss: '閉じる'"]))
    }

    /// 断ったら1手も送らない。iOS では断らない(同じ書き方の tap がシステムアラートのボタンを押せる)
    func testTheRefusalSendsNothingAndIsAndroidOnly() async {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        do {
            _ = try await server.call(tool: "ft_batch", args: ["platform": "android", "serial": "emulator-5554",
                                                               "steps": "tap '#login_btn'; irregularHandler 'X' dismiss: 'X'; tap 'X'"])
            XCTFail("断らなかった")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("nothing was sent"), error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap") }, "\(driver.calls)")
        do {
            _ = try await server.call(tool: "ft_batch", args: ["steps": "irregularHandler 'X' dismiss: 'X'; tap '#login_btn'; tap 'X' waitSeconds: 0"])
        } catch {
            XCTAssertFalse(error.localizedDescription.contains("nothing was sent"), error.localizedDescription)
        }
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("tap") }, "\(driver.calls)")
    }
}
