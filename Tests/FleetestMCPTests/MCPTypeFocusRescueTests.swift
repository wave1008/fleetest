// `ft_tap(容器)` → ref なし `ft_type` の救済。
// Android は容器を叩いても前の欄の焦点を外さないので、ref なし type は前の欄へ入って
// 「Typed」とだけ返していた(Pixel 3a)。DSL の `retypeTargetIfUnfocused` と同じ規律で、
// 判定は `InputFocusRescue`(FTCore)を共有する: ①焦点が叩いた要素の外にあり、内側の入力欄が
// ちょうど1つ → そこへ撃つ ②一意でなければ従来どおり撃つが警告 ③焦点が叩いた欄(の内側)なら
// 何もしない ④直前が tap でなければ木を1枚も払わない

import XCTest
import FTCore
@testable import FTCore
@testable import fleetest_mcp

final class MCPTypeFocusRescueTests: XCTestCase {
    private var driver: FakeDriver!
    private var server: MCPServer!

    private func el(_ ref: Int, _ type: String, id: String?, frame: FTRect,
                    focused: Bool? = nil, value: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil,
                    enabled: true, frame: frame, depth: 1, focused: focused)
    }

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app",
                         screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                         elements: elements, truncatedCount: 0)
    }

    /// [1] 前の欄(焦点あり)/ [2] 容器 #field_wrapped / [3] その中身(id 無し)
    private func screen(focusOn: Int, innerFields: Int = 1, innerValue: String? = nil,
                        innerHeight: Double = 40) -> SnapshotResponse {
        var elements = [
            el(1, "textField", id: "field_single", frame: FTRect(x: 16, y: 100, width: 300, height: 40),
               focused: focusOn == 1, value: "kb"),
            el(2, "other", id: "field_wrapped", frame: FTRect(x: 16, y: 200, width: 300, height: 80)),
            el(3, "textField", id: nil, frame: FTRect(x: 24, y: 220, width: 280, height: innerHeight),
               focused: focusOn == 3, value: innerValue),
        ]
        if innerFields == 2 {
            elements.append(el(4, "textField", id: nil, frame: FTRect(x: 24, y: 262, width: 280, height: 16)))
        }
        return snapshot(elements)
    }

    private static func relabel(_ s: SnapshotResponse, from: Int, to: Int) -> SnapshotResponse {
        var out = s
        if let i = out.elements.firstIndex(where: { $0.ref == from }) {
            let o = out.elements[i]
            out.elements[i] = ElementInfo(ref: to, type: o.type, identifier: o.identifier, label: o.label, value: o.value,
                                          placeholder: o.placeholder, enabled: o.enabled, frame: o.frame, depth: o.depth,
                                          focused: o.focused)
        }
        return out
    }

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
    }

    private func typeCalls() -> [String] { driver.calls.filter { $0.hasPrefix("type(") } }

    private func text(_ result: [[String: Any]]) -> String {
        result.compactMap { $0["text"] as? String }.joined()
    }

    /// ①焦点が前の欄に残ったまま容器を叩いた → 中身の入力欄へ撃ち、そう言う
    func testFocusLeftOnAnotherFieldRetargetsToTheSingleInnerField() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        // 救済の1枚(焦点はまだ [1])→ 入力後の読み返し([3] に W3)
        driver.scriptedSnapshots = [screen(focusOn: 1), screen(focusOn: 3, innerValue: "W3")]

        let result = try await server.call(tool: "ft_type", args: ["text": "W3"])

        XCTAssertEqual(typeCalls(), ["type(ref:3,text:W3)"], "\(driver.calls)")
        let body = text(result)
        XCTAssertTrue(body.contains("tapping #field_wrapped left input focus on #field_single"), body)
        XCTAssertTrue(body.contains("sent to the input field inside it"), body)
    }

    /// id の無い欄を叩いてキーボードで画面が上がった後の ref なし type は、叩いた時点の枠へ来た隣の欄でなく、焦点の欄(叩いた欄)へ打つ
    func testAMovedFieldWithoutAnIdIsTypedIntoNotItsNeighbour() async throws {
        func form(y: Double, focused: Bool, refs: (Int, Int)) -> SnapshotResponse {
            func web(_ ref: Int, _ label: String, _ y: Double, _ focused: Bool?) -> ElementInfo {
                ElementInfo(ref: ref, type: "textField", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 24, y: y, width: 240, height: 30), depth: 1, focused: focused)
            }
            return snapshot([web(refs.0, "web1", y, focused ? true : nil), web(refs.1, "web2", y + 30, nil)])
        }
        driver.snapshotResponse = form(y: 44, focused: false, refs: (1, 2))
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        driver.snapshotResponse = form(y: 28, focused: true, refs: (11, 12))

        let body = text(try await server.call(tool: "ft_type", args: ["text": "xyz"]))

        XCTAssertEqual(typeCalls(), ["type(ref:nil,text:xyz)"], "\(driver.calls)")
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("clearInput(ref:12") }, "\(driver.calls)")
        XCTAssertFalse(body.contains("left input focus"), body)
    }

    /// 既定の置き換えは、救済の行き先の欄(叩いた容器の中)を消す。消去を先に撃つと `ref: nil` が焦点の欄 = 前の欄を空にしていた
    func testReplaceClearsTheRescuedFieldNotTheFocusedOne() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        let before = driver.calls.count
        // 救済の1枚(焦点はまだ [1])→ 消去後の引き直し → 入力後の読み返し
        // 消去後の引き直しでは ref が 3 → 9 にずれる(ブリッジの表の作り直し)。引き直しを外すと古い 3 へ撃つ
        let shifted = Self.relabel(screen(focusOn: 1), from: 3, to: 9)
        driver.scriptedSnapshots = [screen(focusOn: 1), shifted, Self.relabel(screen(focusOn: 3, innerValue: "W3"), from: 3, to: 9)]

        _ = try await server.call(tool: "ft_type", args: ["text": "W3"])

        let clears = driver.calls[before...].filter { $0.hasPrefix("clearInput(") }
        XCTAssertEqual(clears, ["clearInput(ref:3)"], "焦点の前の欄(ref なし)でなく救済の欄を消す: \(driver.calls)")
        XCTAssertEqual(typeCalls(), ["type(ref:9,text:W3)"], "消去後の木から引き直した ref で撃つ: \(driver.calls)")
    }

    /// タップで上がるキーボードが欄を動かし、消去が stale-ref(撃つ前の断り)で断られたら、読み直して1回だけやり直す
    func testAStaleRefOnTheRescuedClearIsRetriedOnceOnAFreshRead() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        let before = driver.calls.count
        let shifted = Self.relabel(screen(focusOn: 1), from: 3, to: 9)
        driver.scriptedSnapshots = [screen(focusOn: 1), shifted, shifted, Self.relabel(screen(focusOn: 3, innerValue: "W3"), from: 3, to: 9)]
        driver.clearInputErrors = [DriverError.staleRef(detail: "moved")]
        _ = try await server.call(tool: "ft_type", args: ["text": "W3"])
        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("clearInput(") }, ["clearInput(ref:3)", "clearInput(ref:9)"], "\(driver.calls)")
        XCTAssertEqual(typeCalls(), ["type(ref:9,text:W3)"], "\(driver.calls)")
    }

    /// 対象を省いた ft_clear_input も、叩いた容器の中の欄を消す(焦点の残った前の欄を空にしない)
    func testClearInputWithoutATargetClearsTheFieldInsideTheTappedContainer() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        let before = driver.calls.count

        let body = text(try await server.call(tool: "ft_clear_input", args: [:]))

        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("clearInput(") }, ["clearInput(ref:3)"], "\(driver.calls)")
        XCTAssertTrue(body.contains("left input focus"), body)
    }

    /// 救済の欄を消した後に引き直せなければ、救済の木の古い ref で撃たずに断る(別の要素へ打つ = MN-92.4)
    func testRescuedFieldLostAfterTheClearIsNotTypedInto() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        let before = driver.calls.count
        var withoutInner = screen(focusOn: 1)
        withoutInner.elements.removeAll { $0.ref == 3 }
        driver.scriptedSnapshots = [screen(focusOn: 1), withoutInner]
        do {
            _ = try await server.call(tool: "ft_type", args: ["text": "W3"])
            XCTFail("引けなければ断る")
        } catch {
            XCTAssertTrue("\(error)".contains("nothing was typed"), "\(error)")
        }
        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("type(") }, [], "\(driver.calls)")
    }

    /// 打つ前の読み(iOS の非 ASCII)でブリッジの ref の表が作り直されるので、救済の ref はその木から引き直す
    func testRescuedRefIsRelocatedAfterThePriorRead() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        var shifted = screen(focusOn: 1)
        if let i = shifted.elements.firstIndex(where: { $0.ref == 3 }) {
            let old = shifted.elements[i]
            shifted.elements[i] = ElementInfo(ref: 9, type: old.type, identifier: old.identifier, label: old.label, value: old.value,
                                              placeholder: old.placeholder, enabled: old.enabled, frame: old.frame, depth: old.depth,
                                              focused: old.focused)
        }
        // 救済の1枚 → 打つ前の読み(inner の ref が 9 にずれる)→ 入力後の読み返し
        driver.scriptedSnapshots = [screen(focusOn: 1), shifted, shifted]
        _ = try await server.call(tool: "ft_type", args: ["text": "日本語", "replace": false])
        XCTAssertEqual(typeCalls(), ["type(ref:9,text:日本語)"], "\(driver.calls)")
    }

    /// 既定の置き換え + 救済 + 非 ASCII: 消去後の引き直し(3 → 9)と打つ前の読みの引き直し(→ 11)が2回続き、最後の ref で撃つ
    func testDefaultReplaceRescuedRefIsRelocatedAfterBothReads() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        let afterClear = Self.relabel(screen(focusOn: 1), from: 3, to: 9)
        let priorRead = Self.relabel(screen(focusOn: 1), from: 3, to: 11)
        // 救済の1枚 → 消去後の引き直し → 打つ前の読み → 入力後の読み返し
        driver.scriptedSnapshots = [screen(focusOn: 1), afterClear, priorRead, priorRead]
        _ = try await server.call(tool: "ft_type", args: ["text": "日本語"])
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("clearInput(") }, ["clearInput(ref:3)"], "\(driver.calls)")
        XCTAssertEqual(typeCalls(), ["type(ref:11,text:日本語)"], "\(driver.calls)")
    }

    /// ref 無しの clear-only も救済の判定を通す: 容器を叩いた後に焦点が前の欄に残っていても、消すのは容器の中の欄(前の欄を空にしない)
    func testRefLessClearOnlyClearsTheRescuedFieldNotTheFocusedOne() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        let before = driver.calls.count
        driver.scriptedSnapshots = [screen(focusOn: 1)]
        let body = text(try await server.call(tool: "ft_type", args: ["text": ""]))
        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("clearInput(") }, ["clearInput(ref:3)"], "\(driver.calls)")
        XCTAssertTrue(body.contains("left input focus"), body)
        XCTAssertFalse(body.contains("the text was sent"), "clear-only は「文字を送った」と言わない: \(body)")
    }

    /// 改行入りの text も救済する(MCP は木の読みも撃つ手も同じドライバの ref 空間。DSL が外すのは in-app の ref を XCUITest へ渡せない構成だけ)
    func testTextWithANewlineIsRescuedToo() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        driver.scriptedSnapshots = [screen(focusOn: 1), screen(focusOn: 1), screen(focusOn: 3, innerValue: "W3\n")]
        _ = try await server.call(tool: "ft_type", args: ["text": "W3\n", "replace": false])
        XCTAssertEqual(typeCalls(), ["type(ref:3,text:W3\n)"], "\(driver.calls)")
    }

    /// 救済した欄へ置き換えたときの読み返しは、救済した欄で照合する(焦点の別の欄 = 前の欄の値と比べない)
    func testRescuedReplaceVerificationReadsTheRescuedField() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        // 救済 → 消去後の引き直し → 打った後の読み返し(焦点は前の欄 [1] = kb のまま・救済した欄 [3] は W3)
        driver.scriptedSnapshots = [screen(focusOn: 1), screen(focusOn: 1), screen(focusOn: 1, innerValue: "W3")]
        let body = text(try await server.call(tool: "ft_type", args: ["text": "W3"]))
        XCTAssertFalse(body.contains("does not match"), "焦点の前の欄(kb)で照合した: \(body)")
    }

    /// 救済の欄を消して 422 で断られたときの OCR の確かめは、救済の欄を読む(焦点の前の欄を読まない)
    func testRescuedFieldIsTheOneTheEmptyRefusalCheckReads() async throws {
        var read: [String] = []
        ClearResidualCheck.drawnOverrideForTesting = { left in read.append(left); return (false, nil) }
        defer { ClearResidualCheck.drawnOverrideForTesting = nil }
        func tree(_ value: String) -> SnapshotResponse {
            var s = screen(focusOn: 1, innerHeight: 56)
            if let i = s.elements.firstIndex(where: { $0.ref == 3 }) {
                s.elements[i] = el(3, "textField", id: nil, frame: s.elements[i].frame, value: value)
            }
            return s
        }
        driver.snapshotResponse = screen(focusOn: 1, innerHeight: 56)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        driver.clearInputError = DriverError.badResponse(
            status: 422, body: ClearResidualCheck.runnerEmptyRefusalPrefix + " (3 character(s) still there)")
        driver.scriptedSnapshots = [tree("INNER"), tree("INNER"), tree("INNER"), tree("W3")]
        // ft_type のスキーマは fmAndVision を宣言していない(ツール経由では断られる)ので、本体を直に呼んで OCR 経路の取り違えだけを見る
        do { _ = try await server.ftType(["text": "W3", "fmAndVision": true]) } catch { XCTFail("\(error)") }
        XCTAssertEqual(read, ["INNER"], "救済の欄(INNER)を読む。焦点の前の欄は kb: \(read)")
    }

    /// **ref つきの ft_type の後は、数手前の ft_tap をもとに救済しない**(ref なしの ft_type はその欄の続き。
    /// 残すと、遷移のタップ → ref つき type → ref なし type が、遷移先の別の欄へ打った。Emulator の E2EX で 2/2)
    func testTypeWithARefForgetsTheEarlierTap() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "a"])

        _ = try await server.call(tool: "ft_type", args: ["text": "b"])

        XCTAssertEqual(typeCalls().last, "type(ref:nil,text:b)", "名指しした欄の後の type を、前の ft_tap の容器の欄へ回した: \(driver.calls)")
    }

    /// ③焦点が叩いた容器の中身に立っている → 従来どおり焦点任せ(ref なし)で撃ち、救済の文言は出ない
    func testFocusInsideTheTappedElementTypesAsBefore() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        driver.scriptedSnapshots = [screen(focusOn: 3), screen(focusOn: 3, innerValue: "W3")]

        let result = try await server.call(tool: "ft_type", args: ["text": "W3"])

        XCTAssertEqual(typeCalls(), ["type(ref:nil,text:W3)"], "\(driver.calls)")
        XCTAssertFalse(text(result).contains("left input focus"), text(result))
    }

    /// ②焦点は外にあるが中身の入力欄が2つ → 撃つが警告(推測して選ばない)
    func testAmbiguousInnerFieldsTypeWithAWarningInstead() async throws {
        driver.snapshotResponse = screen(focusOn: 1, innerFields: 2)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        driver.scriptedSnapshots = [screen(focusOn: 1, innerFields: 2), screen(focusOn: 1, innerFields: 2)]

        let result = try await server.call(tool: "ft_type", args: ["text": "W3"])

        XCTAssertEqual(typeCalls(), ["type(ref:nil,text:W3)"], "\(driver.calls)")
        let body = text(result)
        XCTAssertTrue(body.contains("warning: tapping #field_wrapped left input focus on #field_single"), body)
        XCTAssertTrue(body.contains("no single input field inside the tapped element"), body)
    }

    /// 焦点が木に出ないがキーボードは出ている(隠し入力欄の OTP 等)→ 「焦点が nowhere」の警告は出さない
    /// (キーボードが出ていなければ従来どおり警告する)
    func testNoFocusWithKeyboardShownIsNotWarned() async throws {
        func withKeyboard(_ base: SnapshotResponse, shown: Bool) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: base.sessionBundleID, screen: base.screen, elements: base.elements,
                             truncatedCount: 0,
                             keyboardFrame: shown ? FTRect(x: 0, y: 544, width: 390, height: 300) : nil)
        }
        for shown in [true, false] {
            driver = FakeDriver()
            let fake = driver!
            server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
            let ambiguous = withKeyboard(screen(focusOn: 0, innerFields: 2), shown: shown)
            driver.snapshotResponse = ambiguous
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
            driver.scriptedSnapshots = [ambiguous, ambiguous]

            let result = try await server.call(tool: "ft_type", args: ["text": "123456"])

            let body = text(result)
            XCTAssertEqual(body.contains("left input focus nowhere"), !shown, body)
        }
    }

    /// ⑤叩いた操作が焦点を動かした(検索ボタン → 開いた検索欄に焦点)→ 意図どおりなので警告しない。
    /// 実測: Google マップの「目的地を入力」→ 検索欄へ正しく入ったのに「前の欄へ入ったかも」と警告していた
    func testFocusMovedByTheTapIsNotWarned() async throws {
        let button = el(1, "button", id: "destination_button", frame: FTRect(x: 16, y: 400, width: 300, height: 48))
        driver.snapshotResponse = snapshot([button])
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        let opened = snapshot([el(1, "textField", id: "search_box", frame: FTRect(x: 16, y: 60, width: 300, height: 40),
                                  focused: true)])
        driver.scriptedSnapshots = [opened, opened]

        let result = try await server.call(tool: "ft_type", args: ["text": "W3"])

        XCTAssertEqual(typeCalls(), ["type(ref:nil,text:W3)"], "\(driver.calls)")
        XCTAssertFalse(text(result).contains("left input focus"), text(result))
    }

    /// ④直前が tap でない(swipe を挟んだ)→ 救済の木を払わず、従来どおり撃つ
    func testNoPrecedingTapPaysNoRescueRead() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        _ = try await server.call(tool: "ft_swipe", args: ["finger": "up"])
        let before = driver.calls.count
        driver.scriptedSnapshots = [screen(focusOn: 1)]

        _ = try await server.call(tool: "ft_type", args: ["text": "W3"])

        XCTAssertEqual(typeCalls(), ["type(ref:nil,text:W3)"], "\(driver.calls)")
        // 入力の前に木を読んでいない(置き換えの消去 = clearInput(ref:nil) の後、最初の読みは type の後)
        let upToType = driver.calls[before...].prefix { !$0.hasPrefix("type(") }
        XCTAssertEqual(Array(upToType), ["clearInput(ref:nil)"], "\(driver.calls[before...])")
    }

    // MARK: - 打った後にアプリが焦点を次の欄へ進める画面(桁ごとに欄が分かれた暗証番号)

    /// 叩いた欄へ1度打った後は、アプリが進めた先の焦点に従う(叩いた欄へ戻ると、打ち終えた文字を消して緑だった)
    func testAfterTypingTheFocusTheAppMovedOnIsFollowed() async throws {
        for args in [["text": "2"], ["text": "2", "replace": false], ["text": ""]] as [[String: Any]] {
            driver = FakeDriver(); let fake = driver!
            server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
            driver.snapshotResponse = screen(focusOn: 1)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
            _ = try await server.call(tool: "ft_type", args: ["text": "1"])
            driver.snapshotResponse = screen(focusOn: 3)
            let before = driver.calls.count

            let result = try await server.call(tool: "ft_type", args: args)

            let sent = driver.calls[before...].filter { $0.hasPrefix("type(") || $0.hasPrefix("clearInput(") }
            XCTAssertFalse(sent.isEmpty)
            XCTAssertTrue(sent.allSatisfy { $0.contains("ref:nil") }, "\(args) \(sent)")
            XCTAssertFalse(text(result).contains("left input focus"), text(result))
        }
    }

    /// 間の1文字を ft_batch で打った回も「打った」に数える
    func testTypingThroughABatchCountsToo() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        _ = try await server.call(tool: "ft_batch", args: ["steps": "type '1' replace: false"])
        driver.snapshotResponse = screen(focusOn: 3)
        let before = typeCalls().count
        _ = try await server.call(tool: "ft_type", args: ["text": "2", "replace": false])
        XCTAssertGreaterThan(before, 0, "前提: batch が打った")
        XCTAssertEqual(Array(typeCalls().dropFirst(before)), ["type(ref:nil,text:2)"])
    }

    /// 焦点が前の欄に残ったまま叩いた欄へ打った後、同じ前の欄に焦点がある = アプリが進めた先。続けて打ち、叩いた欄は忘れる
    func testFocusBackOnTheEarlierFieldAfterTypingIsFollowed() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        for text in ["a", "b"] { _ = try await server.call(tool: "ft_type", args: ["text": text, "replace": false]) }
        driver.snapshotResponse = screen(focusOn: 0)
        _ = try await server.call(tool: "ft_type", args: ["text": "c", "replace": false])
        XCTAssertEqual(typeCalls(), ["type(ref:3,text:a)", "type(ref:nil,text:b)", "type(ref:nil,text:c)"])
    }

    /// 失敗で返った type の後: 届いたか分からない・焦点は叩いた欄にあった → 進んだ先へ。救済で撃った回(焦点は前の欄のまま)と、
    /// 届いていないと確定した断り → なお叩いた欄へ
    func testAfterAFailedTypeOnlyAPossiblyDeliveredOneCounts() async throws {
        let unknown = DriverError.badResponse(status: 500, body: "timed out"), refused = DriverError.badResponse(status: 409, body: "refused")
        for (tapped, error, expected) in [(1, unknown, "type(ref:nil,text:2)"), (2, unknown, "type(ref:3,text:2)"),
                                          (1, refused, "type(ref:1,text:2)")] {
            driver = FakeDriver(); let fake = driver!
            server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
            driver.snapshotResponse = screen(focusOn: 1)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            _ = try await server.call(tool: "ft_tap", args: ["ref": tapped])
            driver.typeError = error
            do { _ = try await server.call(tool: "ft_type", args: ["text": "1", "replace": false]); XCTFail("前提: 失敗する") } catch {}
            driver.typeError = nil
            if tapped == 1 { driver.snapshotResponse = screen(focusOn: 3) }
            _ = try await server.call(tool: "ft_type", args: ["text": "2", "replace": false])
            XCTAssertEqual(typeCalls().last, expected, "\(tapped) \(error)")
        }
    }

    /// 送り終えた後の照合だけが失敗した手は「打った」に数え、それ以外の失敗は数えない
    func testATypeWhoseCheckFailedAfterSendingCounts() async throws {
        // 空文字の type(欄を空にする・Enter だけ)は、成功しても「打った」に数えない
        for (text, failure, expected) in [("1", MCPServer.typedButNotVerified as String?, "type(ref:nil,text:2)"), ("1", "refused", "type(ref:3,text:2)"),
                                          ("", nil, "type(ref:3,text:2)")] {
            driver = FakeDriver(); let fake = driver!
            server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
            driver.snapshotResponse = screen(focusOn: 1)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
            var entry = InteractionLog.Entry(step: FlowStep(action: "type", text: text), unresolved: nil, summary: "type")
            entry.failure = failure
            server.recordAction(entry, args: [:])
            _ = try await server.call(tool: "ft_type", args: ["text": "2", "replace": false])
            XCTAssertEqual(typeCalls(), [expected], "\(text) \(failure ?? "成功")")
        }
    }

    /// 焦点を木に出さない画面は、打った後でキーボードが出ていれば欄を名指さない。閉じていれば叩いた欄へ
    func testUnreportedFocusFollowsTheKeyboard() async throws {
        for shown in [true, false] {
            driver = FakeDriver(); let fake = driver!
            server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
            driver.snapshotResponse = screen(focusOn: 0)
            if shown { driver.snapshotResponse.keyboardFrame = FTRect(x: 0, y: 540, width: 390, height: 304) }
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
            for text in ["a", "b"] { _ = try await server.call(tool: "ft_type", args: ["text": text, "replace": false]) }
            XCTAssertEqual(typeCalls(), ["type(ref:3,text:a)", shown ? "type(ref:nil,text:b)" : "type(ref:3,text:b)"])
        }
    }

    /// 対照: 叩き直したら、打った記録は最初から(前の欄に残った焦点を「アプリが進めた先」と読まない)
    func testANewTapForgetsTheEarlierTyping() async throws {
        driver.snapshotResponse = screen(focusOn: 1)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        _ = try await server.call(tool: "ft_type", args: ["text": "a", "replace": false])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        _ = try await server.call(tool: "ft_type", args: ["text": "b", "replace": false])
        XCTAssertEqual(typeCalls(), ["type(ref:nil,text:a)", "type(ref:3,text:b)"])
    }
}
