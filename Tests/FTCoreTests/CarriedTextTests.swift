// 1回の type の間に、アプリが1文字ごとに焦点を次の欄へ進める画面(1桁ずつ分かれた確認コード)。
// 打った欄の値だけを見ると残りが欠けた形なので、追送して打ち終えた欄を壊す・全部入っているのに赤にする、の両方が起きた

import XCTest
@testable import FTCore

final class CarriedTextTests: XCTestCase {

    private static func tree(_ values: [String], type: String = "textField") -> [ElementInfo] {
        values.indices.map { i in
            ElementInfo(ref: i + 1, type: type, identifier: "d\(i + 1)", label: nil, value: values[i].isEmpty ? nil : values[i],
                        placeholder: nil, enabled: true, frame: FTRect(x: 20 + 60 * Double(i), y: 200, width: 50, height: 40), depth: 1)
        }
    }

    private func answer(_ after: [String], before: [String]? = nil, typed: String = "135790", prior: String = "",
                        type: String = "textField") -> String {
        let trees = (Self.tree(before ?? after.map { _ in "" }, type: type), Self.tree(after, type: type))
        switch TypeReadback.carriedIntoFollowingFields(trees.1[0], expected: prior + typed, typed: typed, before: trees.0, after: trees.1) {
        case .whole?: return "whole"
        case .partly(let last)?: return "partly:\(last.identifier ?? "-")"
        case nil: return "no"
        }
    }

    func testTheRestInTheFollowingFieldsIsNotAMissingTail() {
        XCTAssertEqual(answer(["1", "3", "5", "7", "9", "0"]), "whole")
        XCTAssertEqual(answer(["1", "3", "", "", "", ""], typed: "13"), "whole")
        // 4桁ずつの欄
        XCTAssertEqual(answer(["1234", "5678"], typed: "12345678"), "whole")
        // 前のコードの残りがあっても、変わった欄があれば言える
        XCTAssertEqual(answer(["1", "3", "5"], before: ["", "3", "8"], typed: "135"), "whole")
        // 同じコードの打ち直し(どの欄も変わらない)は2つ以上の一致で認める
        XCTAssertEqual(answer(["1", "3", "5"], before: ["", "3", "5"], typed: "135"), "whole")
    }

    /// 末尾の改行1つは Return キーで、値には残らない
    func testATrailingLineBreakIsTheReturnKey() {
        XCTAssertEqual(answer(["1", "3", "5", "7", "9", "0"], typed: "135790\n"), "whole")
        XCTAssertEqual(answer(["1", "3", "5", "7"], typed: "1357\n"), "whole")
        XCTAssertEqual(answer(["91", "3"], before: ["9", "8"], typed: "13\n", prior: "9"), "whole")
        XCTAssertEqual(answer(["1", "3", "5"], typed: "1357\n"), "partly:d3", "桁が足りないことは言う")
        XCTAssertEqual(answer(["1", "", ""], typed: "1\n"), "no")
        XCTAssertEqual(answer(["1", "3"], typed: "13\n\n"), "partly:d2", "除くのは1つだけ")
        XCTAssertEqual(answer(["1", "3"], typed: "13\n", type: "textView"), "partly:d2", "複数行の欄の改行は値")
    }

    /// 欄から欄へ移った後に焦点が無くなった回の Enter は、in-app と同じく失敗でなく注記。ほかの回は失敗のまま
    func testTheRunnerExcusesTheReturnKeyOnlyAfterTheTextCarriedOn() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runner = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertEqual(runner.components(separatedBy: "if hasTrailingNewline, !typeLeftLeftover { return try sendReturn(app, after: note) }").count - 1, 2)
        XCTAssertTrue(runner.contains("TypeReadback.excusesUnsentReturn(note: note, focusIsAbsent: Self.focusIsAbsent(app),\n"
            + "                                                   appIsInFront: app.state == .runningForeground) else { throw error }"))
        XCTAssertTrue(runner.contains("return failure == nil && !found"), "聞けなかった回を焦点が無いと読まない")
        let carried = "x; " + TypeReadback.carriedOnNote
        XCTAssertTrue(TypeReadback.excusesUnsentReturn(note: carried, focusIsAbsent: true, appIsInFront: true))
        XCTAssertFalse(TypeReadback.excusesUnsentReturn(note: carried, focusIsAbsent: true, appIsInFront: false), "落ちた回")
        XCTAssertFalse(TypeReadback.excusesUnsentReturn(note: carried, focusIsAbsent: false, appIsInFront: true), "焦点がある・読めない回")
        XCTAssertFalse(TypeReadback.excusesUnsentReturn(note: "x", focusIsAbsent: true, appIsInFront: true))
        XCTAssertFalse(TypeReadback.excusesUnsentReturn(note: nil, focusIsAbsent: true, appIsInFront: true))
    }

    /// 値の入った欄が1文字に切り詰めない(続きは前の値の後ろか前に付く)
    func testTextAddedToFilledFieldsArrived() {
        let filled = ["", "2", "3", "4"]
        XCTAssertEqual(answer(["5", "26", "37", "48"], before: filled, typed: "5678"), "whole")
        XCTAssertEqual(answer(["5", "62", "73", "84"], before: filled, typed: "5678"), "whole")
        XCTAssertEqual(answer(["5", "234678", "", ""], before: ["", "234", "", ""], typed: "5678"), "whole")
        XCTAssertEqual(answer(["5", "26", "37", "4"], before: filled, typed: "5678"), "partly:d3")
        XCTAssertEqual(answer(["5", "2", "3", "4"], before: filled, typed: "5678"), "no", "続く欄が変わっていない")
        XCTAssertEqual(answer(["5", "29", "3", "4"], before: filled, typed: "5678"), "no", "増えた分が続きでない")
        XCTAssertEqual(answer(["5", "26"], before: ["", ""], typed: "5678"), "no", "空だった欄の値は全体で比べる")
    }

    func testARealDropIsStillADrop() {
        XCTAssertEqual(answer(["1", "", "", ""]), "no")
        // 前からあった値との1つだけの一致は偶然と見分けられない
        XCTAssertEqual(answer(["a", "b"], before: ["", "b"], typed: "ab"), "no")
        // 続く欄の中身が残りの続きでない(郵便番号から住所を埋める画面)
        XCTAssertEqual(answer(["100000", "東京都"], typed: "1000001"), "no")
        // 間の欄が空 = 順に入っていない
        XCTAssertEqual(answer(["1", "", "5"], typed: "135"), "no")
        // 打った文字が1つも入っていない欄
        XCTAssertEqual(answer(["9", "1", "2"], typed: "12", prior: "9"), "no")
        XCTAssertEqual(answer(["", "1", "2"], typed: "12"), "no")
        XCTAssertEqual(answer(["12", "x"], typed: "12"), "no")
    }

    func testPartOfTheRestIsSaidNotRepaired() {
        XCTAssertEqual(answer(["1", "2", "3"], typed: "1234"), "partly:d3")
        XCTAssertEqual(answer(["1", "2", "4"], typed: "1234"), "partly:d2")
    }

    private final class Driver: AppDriver, @unchecked Sendable {
        var values = [String](repeating: "", count: 6)
        var focus = 0
        /// 打鍵のうちこの番目の文字が落ちる
        var drops: Int?
        /// ランナーの役(自分で読み返し、注記の文だけを返す)
        var verifiesTypedText = false
        var lastActionNote: String?
        private(set) var typed: [String] = []

        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                             elements: CarriedTextTests.tree(values), truncatedCount: 0)
        }
        func tap(ref: Int) async throws { focus = ref - 1 }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {
            typed.append(text)
            if let ref { focus = ref - 1 }
            for (i, character) in text.enumerated() where i != drops {
                values[focus] = String(character)
                focus = min(focus + 1, 5)
            }
        }
        func clearInput(ref: Int?) async throws { values[ref.map { $0 - 1 } ?? focus] = "" }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func type(_ text: String, _ driver: Driver) async -> StepOutcome {
        await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "type", locator: FlowLocator(id: "d1"), text: text, timeout: 1))
    }

    func testTheStepPassesWithANoteAndSendsTheTextOnce() async {
        let driver = Driver()
        let outcome = await type("135790", driver)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typed, ["135790"])
        XCTAssertEqual(driver.values, ["1", "3", "5", "7", "9", "0"])
        XCTAssertTrue(outcome.notes.contains(.typeCarriedToNextFields), "\(outcome.notes)")
    }

    /// 読み返しを済ませるドライバ(XCUITest)の回は、応答の文からコードを立てる。ロケータの無い type も同じ
    func testTheNoteFromTheRunnerCarriesTheSameCode() async {
        for (note, expected) in [("retyped; " + TypeReadback.carriedOnNote, true), ("retyped", false), (nil, false)] {
            for locator in [FlowLocator(id: "d1"), nil] {
                let driver = Driver()
                driver.verifiesTypedText = true
                driver.lastActionNote = note
                let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                    .execute(FlowStep(action: "type", locator: locator, text: "135790", timeout: 1))
                XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
                XCTAssertEqual(outcome.notes.contains(.typeCarriedToNextFields), expected, "\(note ?? "-") \(outcome.notes)")
                if expected { XCTAssertEqual(outcome.driverFallback?.components(separatedBy: TypeReadback.carriedOnNote).count, 2) }
            }
        }
    }

    func testTheStepFailsWithoutResendingWhenOnlyPartCarriedOn() async {
        let driver = Driver()
        driver.drops = 5
        let outcome = await type("135790", driver)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("not re-sent") && message.contains("#d5"), message)
        XCTAssertEqual(driver.typed, ["135790"])
    }

    func testTheRunnerAndTheMCPShareTheAnswer() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runner = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        let check = try XCTUnwrap(runner.range(of: "if case .resend = plan, valueAtLastResend == nil, retypes == 0, let carried {"))
        let resend = try XCTUnwrap(runner.range(of: "valueAtLastResend = actual\n"))
        XCTAssertLessThan(check.lowerBound, resend.lowerBound, "追送より前に見る")
        XCTAssertTrue(runner.contains("if carriedOn { return TypeReadback.carriedOnNote }"))
        let mcp = try String(contentsOf: root.appendingPathComponent("Sources/fleetest-mcp/MCPServer+ScreenTools.swift"), encoding: .utf8)
        XCTAssertTrue(mcp.contains("carriedOn = typeDriver.lastActionNote?.contains(TypeReadback.carriedOnNote) == true"))
        XCTAssertEqual(mcp.components(separatedBy: "!carriedOn").count - 1, 3)
        XCTAssertEqual(StepNote.typeCarriedToNextFields.text, TypeReadback.carriedOnNote)
    }
}
