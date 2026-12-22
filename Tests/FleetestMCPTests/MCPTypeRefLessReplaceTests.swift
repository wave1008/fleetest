// ref なしの ft_type(既定 = 置き換え)の応答: 入った欄の名指し(typedIntoNote)・F1 の抑制・消す前の読み直しの失敗・空文字の記録。
// 既定が置き換えなので、普通の「tap → type」はこの形になる(DR-360)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPTypeRefLessReplaceTests: XCTestCase {

    private static func field(value: String?, focused: Bool?) -> ElementInfo {
        ElementInfo(ref: 1, type: "textField", identifier: "search", label: nil, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 200, height: 40), depth: 2, focused: focused)
    }

    private static func screen(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                         elements: elements, truncatedCount: 0)
    }

    private func server(_ driver: FakeDriver) -> MCPServer {
        MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
    }

    private func text(_ content: [[String: Any]]) -> String { content.first?["text"] as? String ?? "" }

    /// 既定の置き換えでも、入った欄を名指しする(「into #search, which now reads ...」)
    func testDefaultReplaceWithoutRefNamesTheFieldItWentInto() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: "hello", focused: true)])
        let body = text(try await server(driver).call(tool: "ft_type", args: ["text": "hello"]))
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("clearInput") }, "前提: 既定は消す: \(driver.calls)")
        XCTAssertTrue(body.contains("into #search"), body)
        XCTAssertTrue(body.contains("which now reads \"hello\""), body)
    }

    /// 既定の置き換えで焦点がどこにも無ければ、撃った先が無かったと言う(重複して言わない)
    func testDefaultReplaceWithoutRefAndNoFocusWarnsOnce() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: nil, focused: nil)])
        let body = text(try await server(driver).call(tool: "ft_type", args: ["text": "hello"]))
        XCTAssertEqual(body.components(separatedBy: "nothing has input focus").count - 1, 1, body)
    }

    /// F1: 注入器が欄を読み返せた(Android)なら、木に焦点が無くても「どこにも行っていないかも」とは言わない。置き換えでも同じ
    func testDefaultReplaceWithoutRefSuppressesTheNoFocusWarningWhenTheInjectorReadTheFieldBack() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: nil, focused: nil)])
        driver.scriptedTypeNote = "text typed and read back"
        let body = text(try await server(driver).call(tool: "ft_type", args: ["text": "hello", "platform": "android"]))
        XCTAssertFalse(body.contains("nothing has input focus"), body)
    }

    /// 消した後の読み直しが失敗したら、「欄は消した後・何も打っていない」を言い、読みの失敗を握りつぶさない
    func testPriorReadFailureAfterTheRescueClearSaysTheFieldWasAlreadyCleared() async throws {
        let wrapped = ElementInfo(ref: 2, type: "other", identifier: "wrap", label: nil, value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 16, y: 200, width: 300, height: 80), depth: 1)
        let inner = ElementInfo(ref: 3, type: "textField", identifier: nil, label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 24, y: 220, width: 280, height: 40), depth: 1, focused: false)
        let before = Self.field(value: "kb", focused: true)
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([before, wrapped, inner])
        let server = server(driver)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        // 救済の1枚と消去後の引き直しは読め、その後の読み直し(打つ前の読み = 非 ASCII)で失敗する
        driver.scriptedSnapshots = [Self.screen([before, wrapped, inner]), Self.screen([before, wrapped, inner])]
        driver.failAfterScripted = true
        do {
            _ = try await server.call(tool: "ft_type", args: ["text": "日本語"])
            XCTFail("読み直しに失敗したら断る")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("already been cleared"), message)
            XCTAssertTrue(message.contains("nothing was typed"), message)
            XCTAssertFalse(message.contains("could not be found"), "読みの失敗を「見つからない」にすり替えた: \(message)")
        }
        XCTAssertTrue(driver.calls.filter { $0.hasPrefix("type(") }.isEmpty, "\(driver.calls)")
    }

    /// 空文字の置き換え(= 消すだけ)は下書きに `type("", …)` として残る。Enter だけ(text 省略)は消さない
    func testEmptyTextClearIsRecordedInTheDraft() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: "old", focused: true)])
        let server = server(driver)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
        let draft = text(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertTrue(draft.contains("type(\"#search\", \"\")"), draft)
    }

    /// `{replace: true, pressEnter: true}`(text 省略)は欄を消した手なので、`text: ""` と同じに下書きへ残る
    func testReplaceWithEnterAndNoTextIsRecordedAsAClear() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: "old", focused: true)])
        let server = server(driver)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_type", args: ["ref": 1, "replace": true, "pressEnter": true])
        let draft = text(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertTrue(draft.contains("type(\"#search\", \"\")"), draft)
    }

    private static func shifted(_ s: SnapshotResponse, to ref: Int) -> SnapshotResponse {
        var out = s
        out.elements = out.elements.map { o in
            ElementInfo(ref: ref, type: o.type, identifier: o.identifier, label: o.label, value: o.value, placeholder: o.placeholder,
                        enabled: o.enabled, frame: o.frame, depth: o.depth, focused: o.focused)
        }
        return out
    }

    /// 消した後の生読みで ref の表が作り直される(1 → 5)。欄を押す手は読んだ木の ref(5)で撃つ(消す前の 1 で撃たない)
    func testClearOnlyFocusTapUsesTheRefOfTheReadAfterTheClear() async throws {
        let driver = FakeDriver()
        let before = Self.screen([Self.field(value: "old", focused: false)])
        driver.snapshotResponse = before
        let server = server(driver)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [before, Self.shifted(Self.screen([Self.field(value: "", focused: false)]), to: 5)]
        let start = driver.calls.count
        _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
        let taps = driver.calls[start...].filter { $0.hasPrefix("tap(ref:") }
        XCTAssertEqual(Array(taps), ["tap(ref:5)"], "\(driver.calls)")
    }

    /// 消した後の木に欄が無ければ、古い ref で押さずに断る
    func testClearOnlyFocusTapRefusesWhenTheFieldIsGoneAfterTheClear() async throws {
        let driver = FakeDriver()
        let before = Self.screen([Self.field(value: "old", focused: false)])
        driver.snapshotResponse = before
        let server = server(driver)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [before, Self.screen([])]
        let start = driver.calls.count
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
            XCTFail("引けなければ押さない")
        } catch {
            XCTAssertTrue("\(error)".contains("could not be found"), "\(error)")
        }
        XCTAssertTrue(driver.calls[start...].filter { $0.hasPrefix("tap(ref:") }.isEmpty, "\(driver.calls)")
    }

    // MARK: - 5回目レビュー

    private func clearOnlyServer(_ driver: FakeDriver, value: String = "old") async throws -> MCPServer {
        let before = Self.screen([Self.field(value: value, focused: false)])
        driver.snapshotResponse = before
        let server = server(driver)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        return server
    }

    /// clear-only + Enter: 消去の後の読みが失敗しても「見つからない」に化けさせず、元のエラーを抱え、消した手を下書きに残し、Enter は撃たない
    func testClearOnlyWithEnterReadFailureKeepsTheErrorAndRecordsTheClear() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.scriptedSnapshots = [Self.screen([Self.field(value: "old", focused: false)])]
        driver.failAfterScripted = true
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
            XCTFail("読みが失敗したら断る")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("snapshot failed after the script ran out"), "元のエラーを抱える: \(message)")
            XCTAssertTrue(message.contains("Enter was not pressed"), message)
            XCTAssertFalse(message.contains("could not be found"), message)
        }
        XCTAssertFalse(driver.calls.contains("pressEnter"), "\(driver.calls)")
        let draft = text(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertTrue(draft.contains("type(\"#search\", \"\")"), "消した手が下書きから落ちた: \(draft)")
    }

    /// clear-only + Enter で引けなければ「消した・Enter は撃っていない」と言って断り、消した手を残す
    func testClearOnlyWithEnterFieldGoneSaysClearedAndNotPressed() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.scriptedSnapshots = [Self.screen([Self.field(value: "old", focused: false)]), Self.screen([])]
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "replace": true, "pressEnter": true])
            XCTFail("引けなければ断る")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("was cleared"), message)
            XCTAssertTrue(message.contains("Enter was not pressed"), message)
        }
        XCTAssertFalse(driver.calls.contains("pressEnter"), "\(driver.calls)")
        let draft = text(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertTrue(draft.contains("type(\"#search\", \"\")"), draft)
    }

    /// clear-only で Enter が無ければ、消去で手は完了する: 焦点合わせの tap を撃たず、消去後の読みが失敗しても赤にしない
    func testClearOnlyWithoutEnterNeitherTapsNorFailsWhenTheReadFails() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.scriptedSnapshots = [Self.screen([Self.field(value: "old", focused: false)])]
        driver.failAfterScripted = true
        let start = driver.calls.count
        let body = text(try await server.call(tool: "ft_type", args: ["ref": 1, "text": ""]))
        XCTAssertTrue(driver.calls[start...].contains { $0.hasPrefix("clearInput") }, "\(driver.calls)")
        XCTAssertTrue(driver.calls[start...].filter { $0.hasPrefix("tap(") }.isEmpty, "\(driver.calls)")
        XCTAssertTrue(body.contains("could not be read back"), "確かめられなかった事実は注記で言う: \(body)")
    }

    /// clear-only + Enter の Enter 失敗は、欄を空にしたと言う(「Nothing was typed … the text was typed」と矛盾させない)
    func testClearOnlyEnterFailureWordingSaysTheFieldWasCleared() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.failing = ["pressEnter"]
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
            XCTFail("Enter の失敗は投げる")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("Cleared the field"), message)
            XCTAssertFalse(message.contains("the text was typed"), message)
            XCTAssertFalse(message.contains("Nothing was typed"), message)
        }
    }

    /// clear-only + Enter で焦点合わせの tap が失敗しても、消した事実を言い、消した手を下書きに残し、Enter は撃たない
    func testClearOnlyWithEnterFocusTapFailureSaysClearedAndRecordsTheClear() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.tapError = DriverError.staleRef(detail: "moved")
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
            XCTFail("tap の失敗は投げる")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("the field was cleared"), message)
            XCTAssertTrue(message.contains("Enter was not pressed"), message)
        }
        XCTAssertFalse(driver.calls.contains("pressEnter"), "\(driver.calls)")
        let draft = text(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertTrue(draft.contains("type(\"#search\", \"\")"), "消した手が下書きから落ちた: \(draft)")
        XCTAssertFalse(draft.contains("pressEnter()"), draft)
    }

    /// Enter だけの手(消していない)で焦点合わせの tap が失敗したら、「消した」と言わず、下書きにも消す手を残さない
    func testEnterOnlyFocusTapFailureDoesNotClaimAClear() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.tapError = DriverError.staleRef(detail: "moved")
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "pressEnter": true])
            XCTFail("tap の失敗は投げる")
        } catch {
            XCTAssertFalse("\(error)".contains("was cleared"), "\(error)")
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("clearInput") }, "\(driver.calls)")
        let draft = text(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertFalse(draft.contains("type(\"#search\", \"\")"), draft)
    }

    /// clear-only の Enter 失敗は、消え残りを読んだ応答でも「もう空」と言い切らない
    func testClearOnlyEnterFailureDoesNotClaimTheFieldIsEmpty() async throws {
        let driver = FakeDriver()
        let server = try await clearOnlyServer(driver)
        driver.failing = ["pressEnter"]
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "", "pressEnter": true])
            XCTFail("Enter の失敗は投げる")
        } catch {
            XCTAssertFalse("\(error)".contains("already empty"), "\(error)")
        }
    }

    // MARK: ref 無しの消去・アラート

    private static let noFocus422 = DriverError.badResponse(
        status: 422, body: "nothing has keyboard focus — If you passed a ref, it did not take focus")

    /// ref 無しの置き換えの消去が断られたとき、前面のアラートを名指しする(打鍵の失敗と同じ添え書き)
    func testRefLessClearRefusedWhileAnAlertIsInFrontNamesTheAlert() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: nil, focused: nil)])
        driver.clearInputError = Self.noFocus422
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "Allow Notifications?", buttons: ["Allow", "Don't Allow"])
        do {
            _ = try await server(driver).call(tool: "ft_type", args: ["text": "hello"])
            XCTFail("消去が断られたら投げる")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("Allow Notifications?"), message)
            XCTAssertTrue(message.contains("nothing has keyboard focus"), "元のエラーも抱える: \(message)")
        }
        XCTAssertTrue(driver.calls.filter { $0.hasPrefix("type(") }.isEmpty, "\(driver.calls)")
    }

    /// 消去が通った後の打鍵の失敗(アラートが前面)は、消した事実と、届いたか分からないなら入っているかもしれない旨も言う
    func testTypeFailureWithAnAlertAfterTheClearSaysTheFieldWasCleared() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen([Self.field(value: nil, focused: nil)])
        driver.typeError = DriverError.bridgeUnreachable(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "connection reset")
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "Allow Notifications?", buttons: ["Allow"])
        do {
            _ = try await server(driver).call(tool: "ft_type", args: ["text": "hello"])
            XCTFail("投げる")
        } catch {
            let message = "\(error)"
            XCTAssertTrue(message.contains("Allow Notifications?"), message)
            XCTAssertTrue(message.contains("already been cleared"), message)
            XCTAssertTrue(message.contains("may already have been typed"), message)
        }
    }
}
