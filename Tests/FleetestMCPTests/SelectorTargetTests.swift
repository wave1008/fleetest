// ft_tap / ft_type / ft_long_press / ft_double_tap / ft_clear_input の `selector`:
// DSL と同じ解決で ref の経路へ畳まれ、一致なしは何も撃たず、下書きは渡された selector を書く。

import XCTest
import FTCore
@testable import fleetest_mcp

final class SelectorTargetTests: XCTestCase {

    private func element(_ ref: Int, id: String?, label: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 200, height: 40), depth: 1)
    }

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                         elements: elements, truncatedCount: 0)
    }

    private func make(_ elements: [ElementInfo]) -> (MCPServer, FakeDriver) {
        let fake = FakeDriver()
        fake.foregroundBundleID = "com.example.app"
        fake.snapshotResponse.elements = elements
        let server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        return (server, fake)
    }

    private func texts(_ result: [[String: Any]]) -> String {
        result.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    // MARK: - 解決は DSL と同じ

    /// Web の欄の名前: 欄を操作する手は欄、`linkText:` は名前の文字(シナリオの行と同じ相手)
    func testTheActionDecidesBetweenAWebFieldAndItsName() throws {
        var name = element(1, id: nil, label: "人数", y: 0), field = element(2, id: nil, label: "人数", y: 50)
        (name.type, name.web, field.type, field.web) = ("staticText", true, "textField", true)
        for act in [MCPServer.SelectorAct.tap, .doubleTap, .type, .clearInput, .setSliderValue, .setPickerValue, .linkText] {
            let picked = try MCPServer.resolveSelectorTarget("人数", in: snapshot([name, field]), isAndroid: false, inferring: true, act: act)
            XCTAssertEqual(picked.element.ref, act == .linkText ? 1 : 2, act.rawValue)
        }
        // 中にリンクのある文: 押すのはリンク、二度押しは文
        var sentence = element(3, id: nil, label: "利用規約をお読みください", y: 100), link = element(4, id: nil, label: "利用規約", y: 100)
        (sentence.type, sentence.web, link.type, link.web, link.depth) = ("staticText", true, "link", true, sentence.depth + 1)
        for (act, ref) in [(MCPServer.SelectorAct.tap, 4), (.doubleTap, 3)] {
            let picked = try MCPServer.resolveSelectorTarget("利用規約をお読みください", in: snapshot([sentence, link]), isAndroid: false, inferring: true, act: act)
            XCTAssertEqual(picked.element.ref, ref, act.rawValue)
        }
    }

    /// 純粋な解決が `LocatorResolver` の答えと同じ要素・複数一致の注記は先頭の要素を名指しする
    func testResolutionPicksTheElementTheDSLResolverPicks() throws {
        let tree = snapshot([element(1, id: nil, label: "Save", y: 0),
                                                  element(2, id: nil, label: "Save", y: 50),
                                                  element(3, id: "cancel", label: "Cancel", y: 100)])
        let step = FlowStep(action: "tap", locator: FTSelector.parse("Save").primary)
        let dsl = try XCTUnwrap(LocatorResolver.resolve(step: step, in: tree)).0
        let picked = try MCPServer.resolveSelectorTarget("Save", in: tree, isAndroid: false, inferring: true)
        XCTAssertEqual(picked.element.ref, dsl.ref)
        XCTAssertTrue(picked.note.contains("matched 2 separate elements; acted on [\(dsl.ref)]"), picked.note)
        XCTAssertTrue(picked.note.contains("a scenario line would pick"), picked.note)
        XCTAssertEqual(try MCPServer.resolveSelectorTarget("#cancel", in: tree, isAndroid: false, inferring: true).note, "", "一意なら注記なし")
    }

    /// ボタンとその中の文字が同じラベル(入れ子)= 同じ部品なので複数一致と言わない(実測: Apple マップの「今はしない」)
    func testNestedSameLabelIsNotReportedAsAmbiguous() throws {
        let tree = snapshot([element(1, id: nil, label: "Later", y: 0),
                             ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "Later", value: nil,
                                         placeholder: nil, enabled: true,
                                         frame: FTRect(x: 10, y: 5, width: 100, height: 30), depth: 2)])
        let picked = try MCPServer.resolveSelectorTarget("Later", in: tree, isAndroid: false, inferring: true)
        XCTAssertEqual(picked.element.ref, 1)
        XCTAssertEqual(picked.note, "")
    }

    /// 序数 `[n]` は自分で選んだ書き方なので複数一致の注記を出さない
    func testOrdinalSelectorIsNotReportedAsAmbiguous() throws {
        let tree = snapshot([element(1, id: nil, label: "Save", y: 0),
                                                  element(2, id: nil, label: "Save", y: 50)])
        let picked = try MCPServer.resolveSelectorTarget(".button[2]", in: tree, isAndroid: false, inferring: true)
        XCTAssertEqual(picked.element.ref, 2)
        XCTAssertEqual(picked.note, "")
    }

    // MARK: - ref の経路へ畳む

    /// selector で撃つと ref の経路(ネイティブ ref の tap)に着き、複数一致の注記が応答の先頭に付く
    func testTapBySelectorGoesThroughTheRefPath() async throws {
        let (server, fake) = make([element(1, id: nil, label: "Save", y: 0),
                                   element(2, id: nil, label: "Save", y: 50)])
        let text = texts(try await server.call(tool: "ft_tap", args: ["selector": "Save"]))
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("tap(ref:") }, "\(fake.calls)")
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(x:") }, "\(fake.calls)")
        XCTAssertTrue(text.hasPrefix("note: selector Save matched 2 separate elements"), text)
    }

    func testEveryOperationToolAcceptsSelector() {
        for tool in MCPServer.selectorTargetTools {
            let props = (MCPServer.toolDefinitions.first { $0["name"] as? String == tool }?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]
            XCTAssertNotNil(props?["selector"], "\(tool) に selector が無い")
        }
        XCTAssertEqual(MCPServer.selectorTargetTools,
                       ["ft_tap", "ft_type", "ft_long_press", "ft_double_tap", "ft_clear_input", "ft_set_picker_value", "ft_set_slider_value"])
    }

    // MARK: - 排他

    func testRefAndSelectorTogetherAreRefused() {
        for tool in MCPServer.selectorTargetTools {
            XCTAssertNotNil(MCPServer.targetExclusivityViolation(tool: tool, args: ["ref": 1, "selector": "Save"]), tool)
            XCTAssertNil(MCPServer.targetExclusivityViolation(tool: tool, args: ["selector": "Save"]), tool)
        }
        for tool in ["ft_tap", "ft_double_tap", "ft_long_press"] {
            XCTAssertNotNil(MCPServer.targetExclusivityViolation(tool: tool, args: ["selector": "Save", "x": 1.0, "y": 2.0]), tool)
        }
    }

    // MARK: - 一致なし

    /// 一致なしの断り: キーボードが出ていれば(Android・iOS とも。iOS の Compose Multiplatform は窓を詰めて下の要素が木から消える)
    /// 「→ ft_hide_keyboard」・出ていなければ画面外の案内
    func testNoMatchRefusalHintsAtTheKeyboardWhenShownAndAtScrollToOtherwise() {
        var tree = snapshot([element(1, id: "field_name", label: "Name", y: 0)])
        tree.keyboardFrame = FTRect(x: 0, y: 500, width: 390, height: 344)
        func refusal(_ tree: SnapshotResponse, android: Bool) -> String {
            do { _ = try MCPServer.resolveSelectorTarget("#field_phone", in: tree, isAndroid: android, inferring: true); return "" }
            catch { return "\(error)" }
        }
        let onAndroid = refusal(tree, android: true)
        XCTAssertTrue(onAndroid.contains("ft_hide_keyboard"), onAndroid)
        XCTAssertFalse(onAndroid.contains("ft_scroll_to"), onAndroid)
        let onIOS = refusal(tree, android: false)
        XCTAssertTrue(onIOS.contains("ft_hide_keyboard"), onIOS)
        XCTAssertFalse(onIOS.contains("ft_scroll_to"), onIOS)
        tree.keyboardFrame = FTRect(x: 0, y: 900, width: 390, height: 344)
        let hidden = refusal(tree, android: true)
        XCTAssertFalse(hidden.contains("ft_hide_keyboard"), "画面の外の矩形 = 出ていない: \(hidden)")
        XCTAssertTrue(hidden.contains("ft_scroll_to it first"), hidden)
    }

    /// スコープの容器が木の上で中身を持たない(iOS の CMP の testTag だけの Row)なら、DSL と同じ判定でその事実を言う
    func testNoMatchUnderAChildlessScopeContainerSaysSo() async throws {
        let row = ElementInfo(ref: 1, type: "other", identifier: "cart_item_1", label: nil, value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 0, width: 370, height: 94), depth: 10)
        let remove = ElementInfo(ref: 2, type: "button", identifier: "btn_remove_1", label: "削除", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 330, y: 0, width: 48, height: 48), depth: 10)
        let (server, fake) = make([row, remove])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "#cart_item_1 >> #btn_remove_1"])
            XCTFail("一致なしは断るはず")
        } catch {
            let message = (error as? MCPError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("no element matches"), message)
            XCTAssertTrue(message.contains("has nothing under it in the tree"), message)
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(") }, "\(fake.calls)")
    }

    /// 葉の型(文字)を容器にしたときは CMP の平坦化を持ち出さず「中身を持たない型」と言う(DSL と同じ選び方)
    func testChildlessLeafContainerSaysItIsALeafNotCompose() {
        let text = ElementInfo(ref: 1, type: "staticText", identifier: "txt_selected", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 0, width: 200, height: 20), depth: 5)
        let row = ElementInfo(ref: 2, type: "staticText", identifier: "row_02", label: nil, value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 40, width: 200, height: 20), depth: 5)
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: [text, row], truncatedCount: 0)
        var locator = FlowLocator(id: "row_02")
        locator.scope = [FlowLocator(id: "txt_selected")]
        for isAndroid in [false, true] {
            let hint = MCPServer.childlessScopeHint(locator, in: snapshot, isAndroid: isAndroid)
            XCTAssertTrue(hint.contains("it is a staticText"), hint)
            XCTAssertFalse(hint.contains("Compose"), hint)
        }
    }

    /// iOS の CMP の平坦化の文は、アプリが Compose と分かっているときだけ(DSL と同じ `LocatorResolver.childlessScopeMayBeComposeFlattening`)
    func testChildlessGroupSaysComposeOnlyWhenTheAppIsKnownCompose() {
        let row = ElementInfo(ref: 1, type: "other", identifier: "cart_item_1", label: nil, value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 0, width: 370, height: 94), depth: 10)
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: [row], truncatedCount: 0)
        var locator = FlowLocator(id: "btn_remove_1")
        locator.scope = [FlowLocator(id: "cart_item_1")]
        for (framework, android, expectCompose) in [(AppUIFramework.compose, false, true), (.swiftUI, false, false),
                                                    (nil, false, false), (.compose, true, false)] as [(AppUIFramework?, Bool, Bool)] {
            let hint = MCPServer.childlessScopeHint(locator, in: snapshot, isAndroid: android, framework: framework)
            XCTAssertEqual(hint.contains("Compose Multiplatform"), expectCompose, "\(String(describing: framework)) \(android): \(hint)")
            XCTAssertTrue(hint.contains("has nothing under it"), hint)
            XCTAssertEqual(LocatorResolver.childlessScopeMayBeComposeFlattening(isAndroid: android, framework: framework), expectCompose)
        }
    }

    /// スコープの外に対象そのものが居るなら、似た名前(隣の行)を勧めず「居る」と言う(57周目 alocal F1 の MCP 側)
    func testScopedMissNamesTheTargetOutsideTheScopeInsteadOfSimilarLabels() {
        let text = ElementInfo(ref: 1, type: "staticText", identifier: "txt_selected", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 0, width: 200, height: 20), depth: 5)
        let rows = (1...3).map { n in
            ElementInfo(ref: 1 + n, type: "button", identifier: "row_0\(n)", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: Double(40 * n), width: 200, height: 20), depth: 5)
        }
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: [text] + rows, truncatedCount: 0)
        let scoped = MCPServer.similarLabelsHint("#txt_selected >> #row_02", in: snapshot)
        XCTAssertTrue(scoped.contains("#row_02 itself is on screen, but not inside the scope"), scoped)
        XCTAssertFalse(scoped.contains("#row_01"), scoped)
        // スコープが無ければ従来どおり
        XCTAssertFalse(MCPServer.similarLabelsHint("#row_0", in: snapshot).contains("itself is on screen"))
    }

    /// 一致なしは何も撃たず、近いラベルを添えて断る
    func testNoMatchRefusesWithoutSendingAnything() async throws {
        let (server, fake) = make([element(1, id: nil, label: "Save", y: 0)])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "Savee"])
            XCTFail("一致なしは断るはず")
        } catch {
            let message = (error as? MCPError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("no element matches Savee") && message.contains("nothing was sent"), message)
            XCTAssertTrue(message.contains("Save"), "近いラベルを添える: \(message)")
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(") }, "\(fake.calls)")
    }

    /// **snapshotAfter を頼んだ一致なしは今の画面を添える**(断りの次に必ず ft_snapshot を撮っていた = Apple マップの計測)。
    /// 添えた木の ref でそのまま押せる。頼んでいなければ従来どおり「ft_snapshot を撮れ」で木を添えない
    func testNoMatchWithSnapshotAfterCarriesTheCurrentScreen() async throws {
        let (server, fake) = make([element(1, id: "save_button", label: "Save", y: 0)])
        var refusal = ""
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "Savee", "snapshotAfter": true])
            XCTFail("一致なしは断るはず")
        } catch { refusal = (error as? MCPError)?.message ?? "\(error)" }
        XCTAssertTrue(refusal.contains("no element matches Savee") && refusal.contains("nothing was sent"), refusal)
        XCTAssertTrue(refusal.contains(MCPServer.currentScreenShownBelow), refusal)
        XCTAssertFalse(refusal.contains("Take an ft_snapshot"), "木を添えたのに撮れと言う: \(refusal)")
        guard let line = refusal.split(separator: "\n").first(where: { $0.contains("id=save_button") }) else {
            return XCTFail("今の画面が添えられていない: \(refusal)")
        }
        let ref = Int(line.split(separator: "]").first!.split(separator: "[").last!)!
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(") }, "\(fake.calls)")
        _ = try await server.call(tool: "ft_tap", args: ["ref": ref])
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("tap(") }, "添えた木の ref で押せない: \(fake.calls)")

        let (plain, _) = make([element(1, id: "save_button", label: "Save", y: 0)])
        do {
            _ = try await plain.call(tool: "ft_tap", args: ["selector": "Savee"])
            XCTFail("一致なしは断るはず")
        } catch {
            let message = (error as? MCPError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("Take an ft_snapshot"), message)
            XCTAssertFalse(message.contains("id=save_button"), "頼まれていない木を添えた: \(message)")
        }
    }

    /// アラートの陰の一致なしでも、snapshotAfter なら添えた木にアラートのボタンが載る(アラートは先頭のまま)
    func testNoMatchBehindAnAlertWithSnapshotAfterStillLeadsWithTheAlert() async throws {
        let alert = ElementInfo(ref: 10, type: "alert", identifier: nil, label: "安全に目的地に到達するために", value: nil,
                                placeholder: nil, enabled: true, frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1)
        let ok = ElementInfo(ref: 11, type: "button", identifier: nil, label: "OK", value: nil, placeholder: nil,
                             enabled: true, frame: FTRect(x: 20, y: 440, width: 100, height: 40), depth: 2)
        let (server, _) = make([alert, ok])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "#TransitButton", "snapshotAfter": true])
            XCTFail("一致なしは断るはず")
        } catch {
            let message = (error as? MCPError)?.message ?? "\(error)"
            XCTAssertTrue(message.hasPrefix("refusing: "), message)
            XCTAssertTrue(message.contains(MCPServer.currentScreenShownBelow), message)
            XCTAssertTrue(message.contains("button \"OK\""), "添えた木にアラートのボタンが無い: \(message)")
        }
    }

    /// **アプリ内アラートの陰で一致しなかったら、アラートを先頭に書く**(末尾だと「要素が無い」と誤読された = Apple マップの計測)
    func testNoMatchBehindAnInAppAlertLeadsWithTheAlert() async throws {
        let alert = ElementInfo(ref: 10, type: "alert", identifier: nil, label: "安全に目的地に到達するために", value: nil,
                                placeholder: nil, enabled: true, frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1)
        let ok = ElementInfo(ref: 11, type: "button", identifier: nil, label: "OK", value: nil, placeholder: nil,
                             enabled: true, frame: FTRect(x: 20, y: 440, width: 100, height: 40), depth: 2)
        let (server, fake) = make([alert, ok])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "#TransitButton"])
            XCTFail("一致なしは断るはず")
        } catch {
            let message = (error as? MCPError)?.message ?? "\(error)"
            XCTAssertTrue(message.hasPrefix("refusing: "), message)
            let alertAt = try XCTUnwrap(message.range(of: "安全に目的地に到達するために"), message)
            let missAt = try XCTUnwrap(message.range(of: "no element matches #TransitButton"), message)
            XCTAssertTrue(alertAt.lowerBound < missAt.lowerBound, "アラートが先: \(message)")
            XCTAssertTrue(message.contains("[11] \"OK\""), message)
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(") }, "\(fake.calls)")
    }

    /// 文法の誤りはアラートが前面でもアラートを名指さない(閉じても直らない)
    func testSyntaxErrorBehindAnAlertDoesNotNameTheAlert() async throws {
        let alert = ElementInfo(ref: 10, type: "alert", identifier: nil, label: "安全に目的地に到達するために", value: nil,
                                placeholder: nil, enabled: true, frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1)
        let ok = ElementInfo(ref: 11, type: "button", identifier: nil, label: "OK", value: nil, placeholder: nil,
                             enabled: true, frame: FTRect(x: 20, y: 440, width: 100, height: 40), depth: 2)
        let (server, _) = make([alert, ok])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "#"])
            XCTFail("文法の誤りは断るはず")
        } catch {
            let message = (error as? MCPError)?.message ?? "\(error)"
            XCTAssertFalse(message.contains("安全に目的地に到達するために"), message)
            XCTAssertFalse(message.hasPrefix("refusing: "), message)
        }
    }

    /// アラートが無ければ従来の文のまま(先頭に何も足さない)
    func testSelectorMissMessageWithoutAlertIsUnchanged() {
        XCTAssertEqual(MCPServer.selectorMissMessage("no element matches X", alertClause: ""), "no element matches X")
    }

    // 関所のテスト(OwnDialogSearchGateTests)と同じ寸法: 全画面 1280x2856 の上の AlertDialog の窓
    private let dialogScreen = FTRect(x: 0, y: 0, width: 1280, height: 2856)
    private let dialogWindow = FTRect(x: 32, y: 1226, width: 1216, height: 487)
    private var dialogLine: String {
        "com.example.app/Dialog " + OwnDialogWindows.frameText(dialogWindow, notTouchModal: false) + OwnDialogWindows.marker
    }

    private func dialogTree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: dialogScreen, elements: elements, truncatedCount: 0, activeWindowFrame: dialogWindow)
    }

    private func list(_ ref: Int, _ frame: FTRect) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: ref)
        e.scrollable = true
        return e
    }

    private func dialogMiss(_ windows: [String], _ tree: SnapshotResponse) -> String? {
        MCPServer.ownDialogMissMessage(windows: windows, snapshot: tree) { "no element matches #behind" + ($0 ? " ft_scroll_to it" : "") }
    }

    /// Android でアプリ自身のダイアログの窓が前面なら、一致なしの断りの先頭で名指し、待ちでは戻らないと言う。
    /// 窓の中に一覧が無い = ft_scroll_to は関所が断るので勧めない
    func testSelectorMissNamesOwnDialogWindowFirst() throws {
        let text = try XCTUnwrap(dialogMiss(["StatusBar", dialogLine], dialogTree([])))
        XCTAssertTrue(text.hasPrefix("refusing: the app's own dialog window is in front of the app (\(dialogLine))"), text)
        XCTAssertTrue(text.contains("close the dialog first"), text)
        XCTAssertTrue(text.hasSuffix("No element matches #behind"), "関所が断る形で ft_scroll_to を勧めない: \(text)")
    }

    /// 送れる容器の無い木の案内は、探索が1本も払っていない(関所の断り)なら出さない(「全画面を払った」も scrollFrame: も言わない)。
    /// 容器のある木の候補は 0 本でも挙げる
    func testScrollAreaHintIsSilentWhenNoSwipeWasSent() throws {
        let tree = dialogTree([])
        XCTAssertEqual(MCPServer.scrollAreaHint(tree, args: [:], isAndroid: true, swipes: 0), "")
        // 容器が2つある木(前面のダイアログの中の一覧 = Android の木は操作を受ける窓だけ)は 0 本でも候補を挙げる(関所の断りが名指せと言う相手)
        let lists = dialogTree([list(1, FTRect(x: 80, y: 1300, width: 540, height: 300)), list(2, FTRect(x: 660, y: 1300, width: 540, height: 300))])
        let note = try XCTUnwrap(ScrollFrameCandidates.note(lists), "候補の注記が出る木である")
        XCTAssertEqual(MCPServer.scrollAreaHint(lists, args: [:], isAndroid: true, swipes: 0), " " + note.trimmingCharacters(in: .whitespacesAndNewlines))
        // nil = 探索の途中でドライバが投げて本数が記録されない(払ったかもしれない)= 従来どおり出す。
        // Android は申告の無い木に scrollFrame: を勧めない(一覧の無いダイアログで従えない案内になる)・iOS は XCUITest の木の欠けを添えて勧める
        for swipes in [3, nil] as [Int?] {
            let android = MCPServer.scrollAreaHint(tree, args: [:], isAndroid: true, swipes: swipes)
            XCTAssertTrue(android.contains("so the search swiped the whole screen"), android)
            XCTAssertFalse(android.contains("scrollFrame:"), android)
            let ios = MCPServer.scrollAreaHint(tree, args: [:], isAndroid: false, swipes: swipes)
            XCTAssertTrue(ios.contains("so the search swiped the whole screen"), ios)
            XCTAssertTrue(ios.contains("scrollFrame:"), ios)
        }
    }

    /// 窓の中に送れる一覧がちょうど1つ(関所がその一覧へ固定して通す)なら ft_scroll_to を残す(目的の項目がダイアログの一覧の中の形)
    func testSelectorMissKeepsScrollHintWhenTheDialogHasOneList() throws {
        let tree = dialogTree([list(1, FTRect(x: 80, y: 1300, width: 1120, height: 300))])
        let text = try XCTUnwrap(dialogMiss([dialogLine], tree))
        XCTAssertTrue(text.hasSuffix("ft_scroll_to it"), text)
    }

    /// 自前のダイアログの窓が無ければ名指さない(従来の文へ落ちる)。NOT_TOUCH_MODAL の小さな窓(カーソルのつまみ・PopupWindow)も
    /// 名指さない(点を持たない問い = 関所と同じ境界 `OwnDialogWindows.namedWithoutPoint`)
    func testSelectorMissWithoutOwnDialogWindowIsNil() {
        XCTAssertNil(dialogMiss(["StatusBar", "NavigationBar0"], dialogTree([])))
        XCTAssertNil(dialogMiss([], dialogTree([])))
        let handle = "com.example.app/PopupWindow:1 [frame 100,900 60x60 not-touch-modal] " + OwnDialogWindows.marker
        XCTAssertNil(dialogMiss([handle], dialogTree([])))
    }

    private final class WindowQueries: @unchecked Sendable {  // テストの中で直列にしか触らない
        var calls: [(String, String?, String)] = []
    }

    /// Android の偽ドライバで ft_tap の selector を外し、前面の窓の問い合わせを差し替える
    private func makeAndroid(windows: [String], launched: String? = "com.example.app") -> (MCPServer, FakeDriver, WindowQueries) {
        let (server, fake) = make([element(1, id: "present", label: "Present", y: 0)])
        fake.answers = .android
        let key = MCPServer.sessionKey([:])
        server.bridges[key] = "android"
        server.launchedBundleIDs[key] = launched
        server.connectedAndroidSerials[key] = "emulator-5554"
        let queries = WindowQueries()
        server.androidForegroundWindowLines = { package, also, serial in
            queries.calls.append((package, also, serial))
            return windows
        }
        return (server, fake, queries)
    }

    private func refusal(_ server: MCPServer, _ args: [String: Any]) async -> String {
        do { return texts(try await server.call(tool: "ft_tap", args: args)) } catch { return error.localizedDescription }
    }

    /// 配線: 一致なしで前面の窓を1回聞き、ダイアログを先頭で名指す。「一覧の外なら ft_scroll_to」は添えない(関所が断る手)
    func testAndroidMissQueriesWindowsAndNamesTheDialogFirst() async {
        let (server, fake, queries) = makeAndroid(windows: [dialogLine])
        fake.snapshotResponse = dialogTree(fake.snapshotResponse.elements)  // 一覧の無いダイアログの窓 = 関所が断る形
        fake.snapshotResponse.sessionBundleID = "com.example.owner"  // 起こしたアプリを先に聞く
        let text = await refusal(server, ["selector": "#missing"])
        XCTAssertTrue(text.contains("refusing: the app's own dialog window is in front of the app"), text)
        XCTAssertTrue(text.contains("No element matches #missing"), text)
        XCTAssertFalse(text.contains("ft_scroll_to"), text)
        XCTAssertEqual(queries.calls.count, 1)
        XCTAssertEqual(queries.calls.first?.0, "com.example.app")
        XCTAssertEqual(queries.calls.first?.1, "com.example.app", "alsoAccepted = 起こしたアプリ(関所と同じ問い)")
        XCTAssertEqual(queries.calls.first?.2, "emulator-5554")
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(") }, "\(fake.calls)")
    }

    /// 配線: 窓の中に一覧が1つ(関所が通す形)なら ft_scroll_to の案内を残す
    func testAndroidMissKeepsScrollHintWhenTheDialogHasOneList() async {
        let (server, fake, _) = makeAndroid(windows: [dialogLine])
        fake.snapshotResponse = dialogTree(fake.snapshotResponse.elements + [list(9, FTRect(x: 80, y: 1300, width: 1120, height: 300))])
        let text = await refusal(server, ["selector": "#missing"])
        XCTAssertTrue(text.contains("dialog window is in front of the app"), text)
        XCTAssertTrue(text.contains("ft_scroll_to"), text)
    }

    /// 起こした記憶が無ければ木の持ち主を聞く(関所と同じ問い)
    func testAndroidMissFallsBackToTheTreeOwner() async {
        let (server, fake, queries) = makeAndroid(windows: [], launched: nil)
        fake.snapshotResponse.sessionBundleID = "com.example.owner"
        let text = await refusal(server, ["selector": "#missing"])
        XCTAssertEqual(queries.calls.first?.0, "com.example.owner")
        XCTAssertFalse(text.contains("refusing:"), text)
        XCTAssertTrue(text.contains("ft_scroll_to"), "ダイアログが無ければ従来の文: \(text)")
    }

    /// 木にアプリ内アラートがあればそちらを名指し、窓は聞かない(アラートの文が ref つきのボタンまで言う)
    func testInAppAlertWinsOverTheDialogWindow() async {
        let (server, fake, queries) = makeAndroid(windows: [dialogLine])
        fake.snapshotResponse.elements = [
            ElementInfo(ref: 10, type: "alert", identifier: nil, label: "Delete?", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1),
            ElementInfo(ref: 11, type: "button", identifier: nil, label: "OK", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 20, y: 440, width: 100, height: 40), depth: 2),
        ]
        let text = await refusal(server, ["selector": "#missing"])
        XCTAssertTrue(text.contains("Delete?"), text)
        XCTAssertFalse(text.contains("dialog window"), text)
        XCTAssertEqual(queries.calls.count, 0)
    }

    /// 聞かない経路: 一致した(成功)・iOS・文法の誤り
    func testWindowsAreNotQueriedOnSuccessIOSOrSyntaxError() async {
        let (server, _, queries) = makeAndroid(windows: [])
        _ = await refusal(server, ["selector": "#present"])
        _ = await refusal(server, ["selector": "#"])
        XCTAssertEqual(queries.calls.count, 0, "成功・文法の誤りでは聞かない")
        let (ios, _) = make([])
        ios.connectedAndroidSerials[MCPServer.sessionKey([:])] = "emulator-5554"  // serial の guard で抜けないようにして isAndroid を確かめる
        ios.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.example.app"
        let iosQueries = WindowQueries()
        ios.androidForegroundWindowLines = { p, a, s in iosQueries.calls.append((p, a, s)); return [] }
        _ = await refusal(ios, ["selector": "#missing"])
        XCTAssertEqual(iosQueries.calls.count, 0, "iOS では聞かない")
    }

    /// 遷移の直後で1回目の読みに無くても、シナリオの行と同じ回数だけ撮り直して探す(2回目に現れたら撃つ)
    func testSelectorIsSearchedAgainLikeAScenarioLine() async throws {
        let (server, fake) = make([])
        var empty = fake.snapshotResponse
        empty.elements = []
        var arrived = fake.snapshotResponse
        arrived.elements = [element(1, id: "transit", label: "交通機関", y: 0)]
        fake.scriptedSnapshots = [empty, arrived]
        _ = try await server.call(tool: "ft_tap", args: ["selector": "#transit"])
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("tap(") }, "2回目の読みで現れた要素を撃つ: \(fake.calls)")
    }

    // MARK: - 下書き

    /// 下書きは推奨形でなく、渡された selector を書く
    func testDraftRecordsTheGivenSelector() async throws {
        let (server, _) = make([element(1, id: "save_btn", label: "Save", y: 0)])
        _ = try await server.call(tool: "ft_tap", args: ["selector": "Save"])
        let draft = texts(try await server.call(tool: "ft_draft_scenario", args: ["all": true, "commentLanguage": "en"]))
        XCTAssertTrue(draft.contains("tap(\"Save\""), draft)
        XCTAssertFalse(draft.contains("#save_btn"), "推奨の #id でなく渡された selector: \(draft)")
        XCTAssertFalse(draft.contains("index-based selector"), "一意に当たった書き方は位置依存と言わない: \(draft)")
    }

    /// `a||b` で後ろ側が当たったときは、当たった側で数える(先頭の外れた側で数えて安定に見せない)
    func testDraftCountsTheFallbackThatActuallyMatched() async throws {
        let (server, _) = make([element(1, id: nil, label: "OK", y: 0), element(2, id: nil, label: "OK", y: 100)])
        _ = try await server.call(tool: "ft_tap", args: ["selector": "Missing||OK"])
        let draft = texts(try await server.call(tool: "ft_draft_scenario", args: ["all": true, "commentLanguage": "en"]))
        XCTAssertTrue(draft.contains("index-based selector"), draft)
    }

    /// 別々の複数に当たった selector は木の順に頼る = 下書きは位置依存の注意を付ける(安定に見せない)
    func testDraftMarksAMultiMatchSelectorAsPositional() async throws {
        let (server, _) = make([element(1, id: nil, label: "OK", y: 0), element(2, id: nil, label: "OK", y: 100)])
        _ = try await server.call(tool: "ft_tap", args: ["selector": "OK"])
        let draft = texts(try await server.call(tool: "ft_draft_scenario", args: ["all": true, "commentLanguage": "en"]))
        XCTAssertTrue(draft.contains("tap(\"OK\""), draft)
        XCTAssertTrue(draft.contains("index-based selector"), draft)
    }
}
