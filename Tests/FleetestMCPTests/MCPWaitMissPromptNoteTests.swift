// 待ちが外れたとき、前面に新しく出たもの(alert・ボタンだけの全面シート)を名指しする(MCPServer.appearedPromptNote)。
// 操作の応答では曖昧ラベル・重複 id の表の明細を畳み、ft_snapshot だけ満額にする(MCPServer.briefKeys)

import XCTest
import FTCore
import FTTestSupport
@testable import fleetest_mcp

final class MCPWaitMissPromptNoteTests: XCTestCase {

    private func el(_ ref: Int, _ type: String, _ label: String?, id: String? = nil, depth: Int = 1,
                    y: Double = 100) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 20, y: y, width: 300, height: 44), depth: depth)
    }

    private func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: elements, truncatedCount: 0)
    }

    func testANewSheetWithOnlyNewButtonsIsNamedAndAnOrdinaryScreenIsNot() {
        let before = tree([el(1, "button", "経路"), el(2, "button", "共有"), el(3, "button", "閉じる"),
                           el(4, "staticText", "立川駅")])
        // 実測の全面シート: 押せるのは「通知を有効にする / 今はしない」だけ
        let sheet = tree([el(10, "staticText", "友達が到着予定時刻を共有するときに通知を受信"),
                          el(11, "button", "通知を有効にする", y: 722), el(12, "button", "今はしない", y: 784)])
        let note = MCPServer.appearedPromptNote(before: before, now: sheet)
        XCTAssertTrue(note.contains("offers only \"通知を有効にする\" / \"今はしない\""), note)
        // **1つが前の画面にもあるボタンでも言う**(実測: 販促シートの「閉じる」は経路画面にもあり、黙った)
        let sheet2 = tree([el(10, "staticText", "友達が到着予定時刻を共有するときに通知を受信"),
                           el(11, "button", "通知を有効にする", y: 722), el(12, "button", "閉じる", y: 784)])
        XCTAssertTrue(MCPServer.appearedPromptNote(before: before, now: sheet2).contains("offers only"))
        // 押せる物が減っていない(= 同じ規模の別画面)なら言わない
        let bigger = tree([el(20, "button", "A"), el(21, "button", "B"), el(22, "button", "C"), el(23, "button", "D")])
        XCTAssertEqual(MCPServer.appearedPromptNote(before: bigger, now: tree([el(30, "button", "X"), el(31, "button", "Y"), el(32, "button", "Z"), el(33, "button", "W")])), "")
        // 押せる物が前回もあった(= 同じ画面の続き)なら言わない
        XCTAssertEqual(MCPServer.appearedPromptNote(before: before, now: tree([el(1, "button", "経路")])), "")
        // 比べる木が無ければ言わない
        XCTAssertEqual(MCPServer.appearedPromptNote(before: nil, now: sheet), "")
    }

    func testANewAlertIsNamedWithItsButtons() {
        let before = tree([el(1, "button", "経路")])
        let now = tree([el(1, "button", "経路"), el(2, "alert", "安全に目的地に到達するために"),
                        el(3, "button", "OK", depth: 2)])
        let note = MCPServer.appearedPromptNote(before: before, now: now)
        XCTAssertTrue(note.contains("安全に目的地に到達するために"), note)
        XCTAssertTrue(note.contains("buttons: \"OK\""), note)
        XCTAssertFalse(note.contains("alert alert"), "型名と語が重なった: \(note)")
    }

    /// **先頭・末尾の空白を持つラベルはそう言う**(Google マップの `"  埼京線"`)。無ければ言わない
    func testLabelsWithLeadingSpacesAreCalledOut() {
        let spaced = tree([el(1, "button", "  埼京線", y: 100), el(2, "button", "  埼京線", y: 300)])
        XCTAssertTrue(MCPServer.ambiguousLabelsNote(spaced).contains("really has them"))
        let plain = tree([el(1, "button", "埼京線", y: 100), el(2, "button", "埼京線", y: 300)])
        XCTAssertFalse(MCPServer.ambiguousLabelsNote(plain).contains("really has them"))
    }

    /// 畳んだ群の行の同じ理由は1回だけ末尾に言う(5群が同じ文を5回繰り返していた)。1群だけ・理由が違う行はそのまま
    func testASharedTrailingReasonIsSaidOnce() {
        let reason = "repeats inside #list; every alternative is index-based, so tap by ref instead."
        let lines = ["note: header", "  #a ×2: [1] [2] — \(reason)", "  #b ×3: [3] [4] [5] — \(reason)",
                     "  #c ×2: [6] [7] — none of these have a selector on this screen; tap by ref instead."]
        let folded = MCPServer.foldingSharedReasons(lines)
        XCTAssertEqual(folded, ["note: header", "  #a ×2: [1] [2]", "  #b ×3: [3] [4] [5]",
                                "  #c ×2: [6] [7] — none of these have a selector on this screen; tap by ref instead.",
                                "  (lines above with no trailing note: \(reason))"])
        XCTAssertEqual(MCPServer.foldingSharedReasons(Array(lines.prefix(2))), Array(lines.prefix(2)))
    }

    /// `once` の鍵はデバイスごと(1つのサーバを2つのエージェントが別のデバイスで共有すると、2人目が初出を見ていないのに
    /// 「初出の注記を見よ」と言われた)
    func testOnceIsCountedPerDevice() {
        let server = MCPServer(write: { _ in }, makeDriver: { _ in FakeDriver() }, recordSnapshot: { _, _, _ in })
        server.noteScope = "ios:8137"
        XCTAssertEqual(server.once("k", full: "F", short: "S"), "F")
        server.noteScope = "android:emulator-5562"
        XCTAssertEqual(server.once("k", full: "F", short: "S"), "F", "別のデバイスなのに短縮された")
        server.noteScope = "ios:8137"
        XCTAssertEqual(server.once("k", full: "F", short: "S"), "S")
    }

    /// **ft_launch でそのデバイスの `once` の鍵を忘れる**(前の呼び手が初出を見ていると、次の呼び手が最初から短縮形を受け取った)
    func testLaunchResetsTheOnceNotesOfThatDevice() async throws {
        let server = MCPServer(write: { _ in }, makeDriver: { _ in FakeDriver() }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let scope = server.noteScope
        XCTAssertEqual(server.once("k", full: "F", short: "S"), "F")
        XCTAssertEqual(server.once("k", full: "F", short: "S"), "S")
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(server.noteScope, scope, "同じデバイスの鍵を見ていない")
        XCTAssertEqual(server.once("k", full: "F", short: "S"), "F", "ft_launch の後も短縮形のまま")
    }

    /// **ft_scroll_to の応答では残像の対処文に「先に ft_scroll_to で出せ」と言わない**(探索の結果に対して循環する)。
    /// 配線は実アプリの木(容器の上端より上へ送られた行が画面内に残る `ios-maps_transit_boarding_cards`)で ft_scroll_to を通して確かめる
    func testLeftoverRemedyAfterAScrollSearchDoesNotSuggestScrollingFirst() async throws {
        XCTAssertFalse(MCPServer.leftoverRemedy(afterScrollSearch: true).contains("ft_scroll_to"))
        XCTAssertTrue(MCPServer.leftoverRemedy(afterScrollSearch: false).contains("ft_scroll_to first"))
        let corpus = try RealAppSnapshotCorpus.all()
        let fixture = try XCTUnwrap(corpus.first { $0.name == "ios-maps_transit_boarding_cards" }).snapshot
        let driver = FakeDriver()
        driver.snapshotResponse = fixture
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let text = try await server.call(tool: "ft_scroll_to", args: ["selector": "#TransitNavigationEndButton"])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.contains("scroll-leftover"), "残像の注記が出る木を選べていない: \(text.prefix(300))")
        XCTAssertTrue(text.contains("rows the search scrolled past"), text)
        XCTAssertFalse(text.contains("ft_scroll_to first"), text)
    }

    /// **ft_scroll_to がアプリ内アラートで届かなかったら、ボタンを ref つきで名指し、alertButton ではないと言う**
    /// (計測: ref の無い注記を読んで alertButton を撃ち、断られた)
    func testScrollToBehindAnInAppAlertNamesButtonsWithRefs() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse.elements = [
            el(1, "staticText", "経路", y: 600),
            ElementInfo(ref: 10, type: "alert", identifier: nil, label: "安全に目的地に到達するために", value: nil,
                        placeholder: nil, enabled: true, frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1),
            el(11, "button", "OK", depth: 2, y: 440),
        ]
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        do {
            _ = try await server.call(tool: "ft_scroll_to", args: ["selector": "*円*", "maxSwipes": 1])
            XCTFail("アラートの陰では届かないはず")
        } catch {
            let message = (error as? MCPAnnotatedError)?.fullMessage ?? (error as? MCPError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("[11] \"OK\""), message)
            XCTAssertTrue(message.contains("ft_tap alertButton:"), message)
        }
    }

    /// **表の定型フッター(「…tap by ref…」)は初出だけ**(ref で打つ探索中は毎回読まない)
    func testTheTableFooterIsOnlyInTheFirstNote() {
        // 同じラベルで片方だけ一意な id = 群は畳めず、位置に依存しない形で書けない要素が混じるので brief では ref だけ並べてフッターが付く形
        let snapshot = tree([el(2, "button", "項目", id: "item_a", y: 100), el(3, "button", "項目", y: 200),
                             el(4, "button", "行", id: "row_a", y: 300), el(5, "button", "行", y: 400)])
        let first = MCPServer.ambiguousLabelsNote(snapshot, abbreviated: false, brief: true)
        XCTAssertTrue(first.contains("\"項目\" ×2: [2] [3]"), first)
        XCTAssertTrue(first.contains("For groups listed with refs only, tap by ref"), first)
        let later = MCPServer.ambiguousLabelsNote(snapshot, abbreviated: true, brief: true)
        XCTAssertTrue(later.contains("\"項目\" ×2"), later)
        XCTAssertFalse(later.contains("tap by ref"), later)
    }

    /// **全員が位置に依存しない形で書ける群は、brief でもそのセレクタを出し、ref へ誘わない**(MCP でシナリオを書く評価:
    /// 画面タイトルとタブの「ホーム」×2 がどちらも一意な `#id` を持つのに「Tap these by ref」と勧めた)。行は full と同じ
    func testBriefListsSelectorsWhenEveryMemberHasAStableOne() {
        let snapshot = tree([el(2, "staticText", "ホーム", id: "txt_screen_title", y: 100),
                             el(3, "button", "ホーム", id: "tab_home", y: 800)])
        let brief = MCPServer.ambiguousLabelsNote(snapshot, abbreviated: false, brief: true)
        XCTAssertTrue(brief.contains("\"ホーム\" ×2: [2] #txt_screen_title / [3] #tab_home\n"), brief)
        XCTAssertFalse(brief.lowercased().contains("by ref"), brief)
        let full = MCPServer.ambiguousLabelsNote(snapshot, abbreviated: false, brief: false)
        XCTAssertTrue(full.contains("\"ホーム\" ×2: [2] #txt_screen_title / [3] #tab_home\n"), "brief の行は full の行と同一: \(full)")
        // 見せる上限を超える群も、見せない件数を full と同じく添える
        let many = tree((0..<7).map { el(10 + $0, "button", "項目", id: "item_\($0)a", y: Double(100 * $0)) })
        let manyBrief = MCPServer.ambiguousLabelsNote(many, abbreviated: false, brief: true)
        XCTAssertTrue(manyBrief.contains("[15] #item_5a (+1 more matches not shown)\n"), manyBrief)
    }

    /// **brief は代替を列挙しないので「次のどれかを書け」と言わない**(実機 Pixel 4a の ft_launch snapshotAfter:
    /// 一意な id を持つ「ホーム」×2 に、凡例付きの「Write one of these instead」の後に ref だけが並んだ)
    func testBriefHeaderDoesNotPromiseAlternatives() {
        let labels = tree([el(2, "button", "項目", id: "item_a", y: 100), el(3, "button", "項目", id: "item_b", y: 200)])
        for abbreviated in [false, true] {
            let brief = MCPServer.ambiguousLabelsNote(labels, abbreviated: abbreviated, brief: true)
            XCTAssertTrue(brief.contains("\"項目\" ×2"), brief)
            XCTAssertFalse(brief.lowercased().contains("write one of these instead"), brief)
        }
        XCTAssertTrue(MCPServer.ambiguousLabelsNote(labels, abbreviated: false, brief: false)
            .contains("Write one of these instead"), "全形は代替を列挙するので言う")
        let ids = tree([el(2, "button", "A", id: "dup", y: 100), el(3, "button", "B", id: "dup", y: 200)])
        let briefIDs = MCPServer.duplicateIDsNote(ids, abbreviated: false, brief: true)
        XCTAssertTrue(briefIDs.contains("#dup ×2"), briefIDs)
        XCTAssertFalse(briefIDs.lowercased().contains("write one of these instead"), briefIDs)
    }

    /// **金額の表記が待った語と違うときに言う**(`*円*` で待ったのに画面は `¥715`)。同じ表記・金額の無い画面では黙る
    func testCurrencyNotationIsNamedWhenTheWaitUsedAnotherMark() {
        let yen = tree([el(1, "staticText", "2, 番線, ¥715 IC料金"), el(2, "button", "経路")])
        let hint = MCPServer.currencyNotationHint("*円*", in: yen)
        XCTAssertTrue(hint.contains("written with \"¥\", not \"円\""), hint)
        XCTAssertTrue(hint.contains("*¥*"), hint)
        XCTAssertEqual(MCPServer.currencyNotationHint("*¥*", in: yen), "", "同じ表記で外れたのなら表記の話ではない")
        XCTAssertEqual(MCPServer.currencyNotationHint("*円*", in: tree([el(1, "staticText", "¥マーク"), el(2, "button", "経路")])), "",
                       "数字の無いラベルは金額ではない")
        XCTAssertEqual(MCPServer.currencyNotationHint("*経路*", in: yen), "")
    }

    /// **scrollFrame の注記は、探索の後の木にその容器があれば後の木で作る**(前の木は `snapshotAfter: false` の後は古い画面の
    /// ことがあり、今ある容器を「無い」と言った)。後の木に無ければ前の木(探索がシートを畳んで容器が消えた形)
    func testScrollFrameHintUsesTheCurrentTreeWhenTheFrameIsThere() {
        let stale = tree([el(1, "scrollView", nil, id: "TransitDirectionsListView")])
        let current = tree([el(5, "scrollView", nil, id: "RoutePlanningOverviewViewController")])
        let args: [String: Any] = ["scrollFrame": "#RoutePlanningOverviewViewController"]
        XCTAssertEqual(MCPServer.scrollFrameHintTree(args, before: stale, after: current).elements.first?.ref, 5)
        let gone = tree([el(9, "button", "閉じる")])
        XCTAssertEqual(MCPServer.scrollFrameHintTree(args, before: current, after: gone).elements.first?.ref, 5)
    }

    /// scrollFrame を渡さない呼び出しは探索後の木で注記を作る(前の木は別のツールの呼び出しの木のことがある)
    func testScrollFrameHintWithoutScrollFrameUsesTheTreeAfterTheSearch() {
        let stale = tree([el(1, "scrollView", nil, id: "OldScreenList")])
        let current = tree([el(5, "scrollView", nil, id: "CurrentList")])
        XCTAssertEqual(MCPServer.scrollFrameHintTree([:], before: stale, after: current).elements.first?.ref, 5)
    }

    /// **同じ画面のスクロール領域の注記は繰り返さない**。画面が変わって文が変われば言う
    func testTheScrollAreaNoteIsNotRepeatedForTheSameScreen() async throws {
        func scroller(_ ref: Int, _ id: String, y: Double) -> ElementInfo {
            var e = el(ref, "scrollView", nil, id: id, y: y); e.scrollable = true
            e.frame = FTRect(x: 0, y: y, width: 402, height: 300); return e
        }
        let screenA = tree([scroller(1, "list_a", y: 100), el(2, "button", "A1", depth: 2, y: 120),
                            scroller(3, "list_b", y: 450), el(4, "button", "B1", depth: 2, y: 470)])
        let driver = FakeDriver()
        driver.snapshotResponse = screenA
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        func text() async throws -> String {
            try await server.call(tool: "ft_snapshot", args: [:]).compactMap { $0["text"] as? String }.joined()
        }
        let first = try await text()
        XCTAssertTrue(first.contains("scroll areas on screen"), first)
        let second = try await text()
        XCTAssertFalse(second.contains("scroll areas on screen"), second)
        driver.snapshotResponse = tree([scroller(1, "list_c", y: 100), el(2, "button", "C1", depth: 2, y: 120),
                                        scroller(3, "list_d", y: 450), el(4, "button", "D1", depth: 2, y: 470)])
        let changed = try await text()
        XCTAssertTrue(changed.contains("scroll areas on screen"), changed)
    }

    /// **「take a fresh ft_snapshot」の促しはデバイスごとに初回だけ**(木を返さない操作のたびに付いていた)
    func testTheTakeAFreshSnapshotHintIsGivenOnce() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = tree([el(1, "button", "保存", id: "save_btn")])
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let first = try await server.call(tool: "ft_tap", args: ["ref": 1]).compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(first.contains("take a fresh ft_snapshot"), first)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let second = try await server.call(tool: "ft_tap", args: ["ref": 1]).compactMap { $0["text"] as? String }.joined()
        XCTAssertFalse(second.contains("take a fresh ft_snapshot"), second)
    }

    /// **畳んだ群の注記は初出だけ**(2回目以降は木の畳み行が同じ事実を言っている)
    func testTheFoldedGroupNoteIsNotRepeated() {
        var snapshot = tree([el(1, "button", "A")])
        snapshot.bulkExemptCount = 150
        XCTAssertFalse(MCPServer.bulkExemptNote(snapshot, abbreviated: false).isEmpty)
        XCTAssertEqual(MCPServer.bulkExemptNote(snapshot, abbreviated: true), "")
    }

    /// **操作の応答では、操作できる要素を含まない群(レイアウト容器だけ)を表に並べない**。ft_snapshot は満額
    func testLayoutOnlyGroupsAreLeftOutOfActionResponses() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = tree([el(1, "button", "保存", id: "save_btn", y: 100), el(2, "button", "保存", id: "save_btn", y: 600),
                                        el(3, "other", nil, id: "TextStackView", y: 200), el(4, "other", nil, id: "TextStackView", y: 700)])
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let full = try await server.call(tool: "ft_snapshot", args: [:]).compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(full.contains("#TextStackView ×2"), full)
        let action = try await server.call(tool: "ft_tap", args: ["ref": 1, "snapshotAfter": true])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(action.contains("#save_btn ×2"), action)
        XCTAssertFalse(action.contains("#TextStackView ×2"), "容器だけの群を操作の応答に並べた: \(action)")
    }

    /// **操作の応答では表の明細を畳み、ft_snapshot では満額**(同じ木で比べる)。畳むのは位置に依存しない形で書けない要素が
    /// 混じる群(全員が書ける群は brief でも出す = testBriefListsSelectorsWhenEveryMemberHasAStableOne)
    func testSelectorTablesAreFoldedInActionResponsesButNotInFtSnapshot() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = tree([el(1, "button", "保存", id: "save_top", y: 100),
                                        el(2, "button", "保存", y: 600)])
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let full = try await server.call(tool: "ft_snapshot", args: [:]).compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(full.contains("[1] #save_top"), full)
        let action = try await server.call(tool: "ft_tap", args: ["ref": 1, "snapshotAfter": true])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(action.contains("\"保存\" ×2"), "事実(×N)は残す: \(action)")
        XCTAssertFalse(action.contains("[1] #save_top"), "明細を畳んでいない: \(action)")
    }

    /// **waitFor の一致は何に当たったかを名指しし、畳まれた群の中なら言う**(計測: `*円*` が畳まれた地図のピンの
    /// ラベルに当たり、運賃が出たと読み違えた)
    func testWaitForAppearedNamesTheMatchAndSaysWhenItIsFolded() {
        let pins = (0..<25).map { el(100 + $0, "other", $0 == 7 ? "ラーメン 900円" : "店 \($0)", id: "VKPointFeature",
                                     y: Double(20 * $0)) }
        let screen = tree([el(1, "button", "経路")] + pins)
        let folded = MCPServer.waitForAppearedNote("*円*", in: screen, collapsingBulk: true)
        XCTAssertTrue(folded.contains("matched [107]"), folded)
        XCTAssertTrue(folded.contains("ラーメン 900円"), folded)
        XCTAssertTrue(folded.contains("folded group #VKPointFeature"), folded)
        let expanded = MCPServer.waitForAppearedNote("*円*", in: screen, collapsingBulk: false)
        XCTAssertFalse(expanded.contains("folded"), expanded)
        let plain = MCPServer.waitForAppearedNote("経路", in: screen, collapsingBulk: true)
        XCTAssertTrue(plain.contains("matched [1]"), plain)
        XCTAssertFalse(plain.contains("folded"), plain)
    }

    /// **展開の後に容器の外で当たった一致は、そうと言う**(計測: `*立川*` がシートの見出しに当たり、リストの行に届いたと読まれた)
    func testAMatchOutsideTheScrollFrameIsNamed() {
        var step = FlowStep(action: "scrollTo")
        step.scrollFrameRect = FTRect(x: 0, y: 400, width: 402, height: 400)
        let screen = tree([el(1, "staticText", "立川駅", id: "TitleLabel", y: 100), el(2, "cell", "立川駅 5:48", y: 500)])
        let header = screen.elements[0], row = screen.elements[1]
        let outside = MCPServer.matchOutsideScrollFrameNote(header, step: step, in: screen)
        XCTAssertTrue(outside.contains("OUTSIDE the scrollFrame"), outside)
        XCTAssertFalse(outside.contains("ft_snapshot"), "広げた後の木は同じ応答に載る = 撮り直しを勧めない: \(outside)")
        XCTAssertEqual(MCPServer.matchOutsideScrollFrameNote(row, step: step, in: screen), "")
        // エラーにしない応答の見出しは「見つかった」と読まれない
        let headline = MCPServer.sheetExpandedWithoutMatchHeadline("*立川*", truncation: "")
        XCTAssertTrue(headline.contains("did NOT find"), headline)
        XCTAssertTrue(headline.contains("listed below"), headline)
        // 打ち切られた木なら「ここで読め」の前にそうと言う(打ち切りで落ちた行を「無い」と読ませない)
        let cut = MCPServer.sheetExpandedWithoutMatchHeadline("*立川*", truncation: " (the tree was truncated)")
        XCTAssertTrue(cut.contains("list (the tree was truncated). The sheet"), cut)
    }

    /// **広げた後は、容器の中の一致を先に採る**(計測: `*立川*` の先頭はシートの見出しで、一覧の中の「立川で降車」を見落とした)
    func testExpansionPrefersTheMatchInsideTheScrollFrame() {
        var step = FlowStep(action: "scrollTo", locator: FTSelector.parse("*立川*").primary)
        step.scrollFrameRect = FTRect(x: 0, y: 134, width: 402, height: 740)
        let both = tree([el(1, "staticText", "立川駅", id: "TitleLabel", y: 82), el(2, "staticText", "立川で降車", y: 722)])
        XCTAssertEqual(MCPServer.visibleAfterExpansion(step: step, in: both, scale: 1, inferring: true, paintOrderIsReal: false)?.ref, 2)
        // 中に無ければ従来どおり先頭(外の見出し)= 呼び手が「容器の外」と言う
        let outsideOnly = tree([el(1, "staticText", "立川駅", id: "TitleLabel", y: 82), el(2, "staticText", "新宿で降車", y: 722)])
        XCTAssertEqual(MCPServer.visibleAfterExpansion(step: step, in: outsideOnly, scale: 1, inferring: true, paintOrderIsReal: false)?.ref, 1)
        // 序数で選んだ書き方は触らない
        var first = FTSelector.parse("*立川*").primary
        first.index = 0
        var indexed = FlowStep(action: "scrollTo", locator: first)
        indexed.scrollFrameRect = step.scrollFrameRect
        XCTAssertEqual(MCPServer.visibleAfterExpansion(step: indexed, in: both, scale: 1, inferring: true, paintOrderIsReal: false)?.ref, 1)
        // 容器が分からなければ先頭のまま
        let noFrame = FlowStep(action: "scrollTo", locator: FTSelector.parse("*立川*").primary)
        XCTAssertEqual(MCPServer.visibleAfterExpansion(step: noFrame, in: both, scale: 1, inferring: true, paintOrderIsReal: false)?.ref, 1)
        // 多重一致の注記は、先頭でない要素を使ったときに「先頭を使った」と言わない
        let matched = both.elements
        XCTAssertTrue(MCPServer.multiMatchHint(matched, insideRef: 2).contains("[2] inside the scrollFrame list was used"))
        XCTAssertTrue(MCPServer.multiMatchHint(matched, insideRef: nil).contains("the first in tree order was used"))
        // 容器をロケータで指していて今の木で引けないなら選び直さない(外の一致を「中」として採らない)
        var unresolved = FlowStep(action: "scrollTo", locator: FTSelector.parse("*立川*").primary)
        unresolved.scrollFrame = FTSelector.parse("#gone").primary
        var zeroFirst = both
        zeroFirst.elements[0].frame = FTRect(x: 20, y: 82, width: 0, height: 0)
        XCTAssertNil(MCPServer.visibleAfterExpansion(step: unresolved, in: zeroFirst, scale: 1, inferring: true, paintOrderIsReal: false),
                     "容器が引けないのに、先頭(描かれていない)を飛ばして別の一致を採った")
    }

    /// **alertButton の断りは、前面がアプリ内アラートならそれを ref つきで名指す**(計測: 何で押すのか分からなかった)
    func testNoSystemAlertRefusalNamesTheInAppAlert() {
        let alert = el(10, "alert", "安全に目的地に到達するために")
        let named = MCPServer.noSystemAlertRefusal("閉じる", inApp: (alert: alert, buttons: ["OK"], buttonRefs: [11]))
        XCTAssertTrue(named.contains("[11] \"OK\""), named)
        XCTAssertTrue(named.contains("no button \"閉じる\"") && named.contains("安全に目的地に到達するために"), named)
        XCTAssertEqual(MCPServer.noSystemAlertRefusal("閉じる", inApp: nil),
                       "alertButton: no alert is in front of the app — nothing was tapped")
    }

    /// **途中の `*` は文字どおり**と言う(実測: `waitFor "19:*–*"` が `19:02 – 20:03` に当たらず上限まで待った = 3回)
    func testInnerStarIsNamedAsLiteral() {
        XCTAssertTrue(MCPServer.innerWildcardHint("19:*–*").contains("matched literally"))
        XCTAssertTrue(MCPServer.innerWildcardHint("*発車*19:*||*発車*20:*").contains("matched literally"))
        XCTAssertEqual(MCPServer.innerWildcardHint("*円*"), "")
        XCTAssertEqual(MCPServer.innerWildcardHint("19:*"), "")
        XCTAssertEqual(MCPServer.innerWildcardHint("*19:*||*20:*"), "")
        XCTAssertEqual(MCPServer.innerWildcardHint("=a*b"), "", "文字どおりと明示した書き方には言わない")
    }

    /// **ref が消えたのがアプリ内のアラートのせいなら、アラートを名指しする**(「画面が変わった」と言わない)
    func testAGoneRefBehindAnInAppAlertNamesTheAlert() {
        let target = el(5, "button", "交通機関", id: "TransitButton")
        let alertScreen = tree([ElementInfo(ref: 10, type: "alert", identifier: nil, label: "安全に目的地に到達するために",
                                            value: nil, placeholder: nil, enabled: true,
                                            frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1),
                                el(11, "button", "OK", depth: 2, y: 440)])
        let message = RefGuard.goneMessage(ref: 5, target: target,
                                           inAppAlert: MCPServer.frontInAppAlertWithButtons(alertScreen))
        XCTAssertTrue(message.contains("安全に目的地に到達するために"), message)
        XCTAssertTrue(message.contains("\"OK\""), message)
        XCTAssertFalse(message.contains("the screen changed"), message)
        XCTAssertNil(MCPServer.frontInAppAlertWithButtons(tree([target])))
    }

    /// **一致の名指しはラベルを重ねず、入れ子の一致を数えない**(計測: `clickable "立川駅" "立川駅" (+23 more)`)
    func testWaitForAppearedDoesNotRepeatTheLabelOrCountNestedMatches() {
        var elements: [ElementInfo] = []
        for row in 0..<3 {
            let y = Double(100 + row * 60)
            elements.append(el(10 + row * 2, "clickable", "立川駅", y: y))
            elements.append(el(11 + row * 2, "staticText", "立川駅", depth: 2, y: y))
        }
        let note = MCPServer.waitForAppearedNote("*立川駅*", in: tree(elements), collapsingBulk: true)
        XCTAssertFalse(note.contains("\"立川駅\" \"立川駅\""), note)
        XCTAssertTrue(note.contains("(+2 more)"), note)
    }

    /// **重複 id の表は操作の応答で同じなら繰り返さない。ft_snapshot では毎回出す**
    func testDuplicateTablesAreNotRepeatedInActionResponses() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = tree([el(1, "button", "経路", id: "StepsLabel", y: 100),
                                        el(2, "button", "経路", id: "StepsLabel", y: 300),
                                        el(3, "button", "経路", id: "StepsLabel", y: 500)])
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        func text(_ tool: String, _ args: [String: Any]) async throws -> String {
            try await server.call(tool: tool, args: args).compactMap { $0["text"] as? String }.joined()
        }
        let first = try await text("ft_tap", ["ref": 1, "snapshotAfter": true])
        XCTAssertTrue(first.contains("#StepsLabel"), first)
        let second = try await text("ft_tap", ["ref": 1, "snapshotAfter": true])
        XCTAssertFalse(second.contains("duplicate"), second)
        let snapshot = try await text("ft_snapshot", [:])
        XCTAssertTrue(snapshot.contains("duplicate"), snapshot)
    }

    /// **通貨の表記の違いだけでは満額待たない**: `*円*` を待っても画面が `¥715` のまま止まっていれば切り上げる
    /// (計測: 止まった画面を 8s の上限まで待っていた)。注記は外れた応答に出る
    func testACurrencyNotationDifferenceDoesNotForceAFullWait() async throws {
        let driver = FakeDriver()
        let screen = tree([el(1, "staticText", "¥715 IC料金")])
        driver.snapshotResponse = screen
        let waited = try await MCPServer.waitFor("*円*", driver: driver, before: nil, first: screen, seconds: 8)
        XCTAssertFalse(waited.found)
        XCTAssertNotNil(waited.quietStopAfter, "止まった画面を上限まで待った")
        XCTAssertTrue(MCPServer.notationHint("*円*", in: screen).contains("written with \"¥\""))
    }

    /// **通貨の注記は「この画面では」と限る**(計測: 運転の画面の「*￥* で待て」を次の交通機関の画面(円表記)に持ち越して外した)
    func testTheCurrencyNoteIsScopedToThisScreen() {
        let note = MCPServer.currencyNotationHint("*円*", in: tree([el(1, "staticText", "￥1350")]))
        XCTAssertTrue(note.contains("on this screen, wait for *￥* instead"), note)
        XCTAssertTrue(note.contains("other screens of the same app may use \"円\""), note)
    }

    /// **件数や行が少し変わっても、名前が前に出した表に含まれていれば繰り返さない**。新しい名前が加われば出す
    /// (全文で比べていた頃は、画面が少しずつ変わるたびに毎回出ていた = 計測4本で指摘)
    func testDuplicateTablesAreComparedByRowNames() async throws {
        let driver = FakeDriver()
        func screen(_ steps: Int, close: Bool, share: Bool = false) -> SnapshotResponse {
            var elements = (0..<steps).map { el(1 + $0, "button", "経路", id: "StepsLabel", y: Double(100 + 60 * $0)) }
            if close { elements += [el(50, "button", "閉じる", id: "Close", y: 700), el(51, "button", "閉じる", id: "Close", y: 760)] }
            if share { elements += [el(60, "button", "共有", id: "Share", y: 800), el(61, "button", "共有", id: "Share", y: 840)] }
            return tree(elements)
        }
        driver.snapshotResponse = screen(4, close: true)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        func text(_ tool: String, _ args: [String: Any]) async throws -> String {
            try await server.call(tool: tool, args: args).compactMap { $0["text"] as? String }.joined()
        }
        _ = try await text("ft_snapshot", [:])
        let first = try await text("ft_tap", ["ref": 1, "snapshotAfter": true])
        XCTAssertTrue(first.contains("#StepsLabel ×") && first.contains("#Close ×"), first)
        driver.snapshotResponse = screen(3, close: false)   // 名前が前の表の一部・件数も変わる
        let subset = try await text("ft_tap", ["ref": 1, "snapshotAfter": true])
        XCTAssertFalse(subset.contains("#StepsLabel ×"), "名前が前の表に含まれるのに繰り返した: \(subset)")
        driver.snapshotResponse = screen(3, close: false, share: true)   // 新しい名前が加わる
        let added = try await text("ft_tap", ["ref": 1, "snapshotAfter": true])
        XCTAssertTrue(added.contains("#Share"), added)
    }


    /// **救済の探し直しは、容器の id が一意なら矩形でなく `#id` で渡す**(矩形はシートが畳まれても追従せず、地図をドラッグし続けた)
    func testTheRescueRetryNamesTheContainerByAUniqueID() throws {
        let list = el(5, "scrollView", nil, id: "TransitDirectionsListView", y: 120)
        let unique = tree([list, el(6, "cell", "立川で降車", y: 300)])
        let locator = try XCTUnwrap(MCPServer.scrollFrameLocator(for: list, in: unique))
        XCTAssertEqual(LocatorResolver.match(locator, in: unique)?.ref, 5)
        let duplicated = tree([list, el(7, "scrollView", nil, id: "TransitDirectionsListView", y: 500)])
        XCTAssertNil(MCPServer.scrollFrameLocator(for: list, in: duplicated), "id が重複するなら矩形のまま")
        XCTAssertNil(MCPServer.scrollFrameLocator(for: el(8, "scrollView", nil), in: unique), "id が無いなら矩形のまま")
    }

    /// **ref で渡された容器は、id が一意なら最初から `#id` で渡す**(DSL のシナリオと同じ = 1本ごとに引き直し・消えれば止まる)。
    /// id が重複していれば従来どおり矩形
    func testARefScrollFrameWithAUniqueIDIsPassedAsASelector() async throws {
        let driver = FakeDriver()
        let unique = el(5, "scrollView", nil, id: "TransitDirectionsListView", y: 140)
        driver.snapshotResponse = tree([unique, el(6, "cell", "立川で降車", depth: 2, y: 300)])
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let arg = try await server.resolveScrollFrameArg(["scrollFrame": 5], driver: driver)
        XCTAssertNotNil(arg.locator)
        XCTAssertNil(arg.rect)

        driver.snapshotResponse = tree([unique, el(7, "scrollView", nil, id: "TransitDirectionsListView", y: 500)])
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let duplicated = try await server.resolveScrollFrameArg(["scrollFrame": 5], driver: driver)
        XCTAssertNil(duplicated.locator)
        XCTAssertNotNil(duplicated.rect)
    }

    /// 前の木に残った描かれていないアラート(0x0・画面の外)は「元からあった」に数えない。描かれている裏のアラートは数える
    func testOnlyDrawnAlertsCountAsAlreadyThere() {
        func alert(_ ref: Int, _ frame: FTRect, _ label: String = "確認") -> ElementInfo {
            ElementInfo(ref: ref, type: "alert", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
        }
        let shown = FTRect(x: 41, y: 355, width: 320, height: 192)
        let zero = FTRect(x: 0, y: 0, width: 0, height: 0), outside = FTRect(x: 0, y: 2000, width: 320, height: 192)
        let now = tree([alert(5, shown)])
        for hidden in [zero, outside] {
            XCTAssertTrue(MCPServer.appearedPromptNote(before: tree([alert(1, hidden)]), now: now).contains("has come up"))
            XCTAssertFalse(MCPServer.batchAlertAppearedNote(beforeBatch: tree([alert(1, hidden)]), final: now).isEmpty)
            XCTAssertEqual(MCPServer.batchAlertAppearedNote(beforeBatch: tree([]), final: tree([alert(1, hidden)])), "")
        }
        XCTAssertEqual(MCPServer.appearedPromptNote(before: tree([alert(1, shown), alert(2, shown, "手前")]), now: now), "")
    }
}
