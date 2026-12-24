// ft_set_picker_value: selector(または ref)で pickerWheel を指し、DSL と同じドライバ経路(`setPickerValue`)で合わせる。
// pickerWheel 以外は撃たずに断り、失敗は止まった値を運び、下書きは `setPickerValue("<selector>", "<value>")` の行になる。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPSetPickerValueTests: XCTestCase {

    private func wheel(_ ref: Int, id: String, value: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "pickerWheel", identifier: id, label: nil, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 200, height: 40), depth: 1)
    }

    private func make() -> (MCPServer, FakeDriver) {
        let fake = FakeDriver()
        fake.foregroundBundleID = "com.example.app"
        fake.snapshotResponse.elements = [
            wheel(1, id: "hour", value: "14時", y: 0),
            wheel(2, id: "minute", value: "00分", y: 60),
            ElementInfo(ref: 3, type: "button", identifier: "ok", label: "OK", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 120, width: 100, height: 40), depth: 1),
        ]
        let server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        return (server, fake)
    }

    private func texts(_ result: [[String: Any]]) -> String {
        result.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    func testSelectorFiresTheDriverWithTheTreesCurrentValue() async throws {
        let (server, fake) = make()
        let text = texts(try await server.call(tool: "ft_set_picker_value", args: ["selector": "#hour", "value": "19"]))
        XCTAssertTrue(fake.calls.contains("setPickerValue(ref:1,id:hour,current:14時,value:19)"), "\(fake.calls)")
        XCTAssertTrue(text.contains("now reads \"19\""), text)
    }

    /// ref で撃つときも、ブリッジへはその木の番号で渡す(セッションの ref は木が変わると番号がずれる = 実測で別の要素(Button)を指した)
    func testRefIsSentToTheDriverInTheBridgesNumbering() async throws {
        let (server, fake) = make()
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        // 木が変わる(先頭に要素が1つ増える)= セッションの番号の世代が進む。ブリッジの番号では時のホイールは 2
        var changed = fake.snapshotResponse
        changed.elements = [ElementInfo(ref: 1, type: "staticText", identifier: "title", label: "時刻", value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 0, y: -60, width: 100, height: 40), depth: 1),
                            wheel(2, id: "hour", value: "14時", y: 0), wheel(3, id: "minute", value: "00分", y: 60)]
        fake.snapshotResponse = changed
        let second = texts(try await server.call(tool: "ft_snapshot", args: [:]))
        let line = try XCTUnwrap(second.split(separator: "\n").first { $0.contains("pickerWheel") && $0.contains("hour") })
        let sessionRef = try XCTUnwrap(Int(line.dropFirst().prefix { $0.isNumber }))
        XCTAssertNotEqual(sessionRef, 2, "セッションの番号がブリッジの番号と同じ(テストの前提が崩れている)")
        _ = try await server.call(tool: "ft_set_picker_value", args: ["ref": sessionRef, "value": "19"])
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("setPickerValue(ref:2,") }, "\(fake.calls)")
    }

    /// Android で分を回したら時が1行(14 → 13)動いた: 読み直した木の番号で時を戻して言う。snapshotAfter は撃つ前の木と比べる
    /// (戻しの判定で読み直すと lastSnapshots が操作後の木になる = 後の木どうしを比べて「変わっていない」と言っていた)
    func testAndroidSetsTheCarriedWheelBackAndComparesSnapshotAfterWithTheTreeBeforeTheAction() async throws {
        let (server, fake) = make()
        func tree(hour: String, minute: String, shift: Int) -> SnapshotResponse {
            let neighbours = [String(format: "%02d", Int(hour)! - 1), String(format: "%02d", Int(hour)! + 1)]
            var response = fake.snapshotResponse
            let row = { (ref: Int, label: String, y: Double) in
                ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 0, y: y, width: 200, height: 10), depth: 2)
            }
            response.elements = [wheel(1 + shift, id: "hour", value: hour, y: 0), row(2 + shift, neighbours[0], 0), row(3 + shift, neighbours[1], 30),
                                 wheel(4 + shift, id: "minute", value: minute, y: 60)]
            return response
        }
        fake.scriptedSnapshots = [tree(hour: "14", minute: "10", shift: 0), tree(hour: "14", minute: "10", shift: 0), tree(hour: "13", minute: "45", shift: 10),
                                  tree(hour: "14", minute: "45", shift: 20)]
        let text = texts(try await server.call(tool: "ft_set_picker_value",
                                               args: ["selector": "#minute", "value": "45", "platform": "android",
                                                      "snapshotAfter": true]))
        let sets = fake.calls.filter { $0.hasPrefix("setPickerValue(") }
        XCTAssertEqual(sets.count, 2, "\(fake.calls)")
        XCTAssertTrue(sets.last?.hasPrefix("setPickerValue(ref:11,id:hour,current:13,value:14)") == true, "\(sets)")
        XCTAssertTrue(text.contains("set back: \"13\" → \"14\""), text)
        XCTAssertFalse(text.contains("may not have changed the screen"), text)
    }

    /// 輪は回った後なので、確かめの読みの失敗でも下書きから黙って落とさない
    func testAReadFailureAfterTheWheelTurnedStaysInTheDraft() async throws {
        let (server, fake) = make()
        fake.snapshotsFailAfterCallPrefix = "setPickerValue("
        _ = try? await server.call(tool: "ft_set_picker_value", args: ["selector": "#hour", "value": "19", "platform": "android"])
        let draft = texts(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "en"]))
        XCTAssertTrue(draft.contains("this step FAILED during the exploration (setPickerValue"), draft)
        XCTAssertFalse(draft.contains("\n                    setPickerValue("), draft)
    }

    /// Android で ref で撃ち、繰り上がりの確かめで木を撮り直しても、応答のセレクタは撃った要素の世代の木で名付ける
    /// (最新の木で引いていた版は ref が見つからず、セレクタが黙って出なかった = Emulator で実測)
    func testSelectorIsNamedFromTheTreeTheRefCameFromAfterTheCarryReread() async throws {
        let (server, fake) = make()
        let before = fake.snapshotResponse
        var after = before
        after.elements = [ElementInfo(ref: 1, type: "staticText", identifier: "title", label: "時刻", value: nil, placeholder: nil,
                                      enabled: true, frame: FTRect(x: 0, y: -60, width: 100, height: 40), depth: 1),
                          wheel(2, id: "hour", value: "14時", y: 0), wheel(3, id: "minute", value: "45分", y: 60)]
        fake.scriptedSnapshots = [before, before, after, after]
        let listed = texts(try await server.call(tool: "ft_snapshot", args: ["platform": "android"]))
        let line = try XCTUnwrap(listed.split(separator: "\n").first { $0.contains("pickerWheel") && $0.contains("minute") })
        let ref = try XCTUnwrap(Int(line.dropFirst().prefix { $0.isNumber }))
        let text = texts(try await server.call(tool: "ft_set_picker_value",
                                               args: ["ref": ref, "value": "45", "platform": "android"]))
        XCTAssertTrue(text.contains("(selector: #minute)"), text)
    }

    /// 2本のホイールに当たるセレクタはシナリオの行と同じく撃たずに断る(MCP だけ最初の1本を回していた)。序数で選べば通る
    func testSelectorMatchingSeveralWheelsIsRefusedLikeTheScenarioLine() async throws {
        let (server, fake) = make()
        do {
            _ = try await server.call(tool: "ft_set_picker_value", args: ["selector": ".pickerWheel", "value": "19"])
            XCTFail("2本に当たるのに撃った")
        } catch let error as MCPError {
            XCTAssertTrue(error.message.contains("matches 2 picker wheels"), error.message)
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("setPickerValue(") }, "\(fake.calls)")
        _ = try await server.call(tool: "ft_set_picker_value", args: ["selector": ".pickerWheel[2]", "value": "30"])
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("setPickerValue(ref:2,") }, "\(fake.calls)")
    }

    func testRefusesAnythingButAPickerWheelWithoutSending() async throws {
        let (server, fake) = make()
        do {
            _ = try await server.call(tool: "ft_set_picker_value", args: ["selector": "#ok", "value": "19"])
            XCTFail("pickerWheel 以外は断る")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("is a button"), error.localizedDescription)
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("setPickerValue(") }, "\(fake.calls)")
    }

    func testRequiresANonEmptyValue() async throws {
        let (server, fake) = make()
        for args: [String: Any] in [["selector": "#hour"], ["selector": "#hour", "value": "  "]] {
            do {
                _ = try await server.call(tool: "ft_set_picker_value", args: args)
                XCTFail("value が無い・空は断る: \(args)")
            } catch {}
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("setPickerValue(") })
    }

    func testFailureCarriesTheValueTheWheelStoppedAt() async throws {
        let (server, fake) = make()
        fake.scriptedPickerFailure = "the picker stopped at '14時', not '99'"
        do {
            _ = try await server.call(tool: "ft_set_picker_value", args: ["selector": "#hour", "value": "99"])
            XCTFail()
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("stopped at '14時'"), error.localizedDescription)
        }
    }

    /// iOS で隣の行を押して合わせた回に他の輪が変わった(アプリが日付の変更で時刻を 0時 に戻した実測)なら、成功の応答で言う
    func testSuccessByTappingSaysTheOtherWheelsItChanged() async throws {
        let (server, fake) = make()
        fake.scriptedPickerTappedWheelChanges = [
            PickerValueMatch.WheelChange(frame: FTRect(x: 0, y: 60, width: 200, height: 40), before: "30分", after: "00分"),
        ]
        let text = texts(try await server.call(tool: "ft_set_picker_value", args: ["selector": "#hour", "value": "19"]))
        XCTAssertTrue(text.contains("also changed other picker wheels: \"30分\" → \"00分\""), text)
        fake.scriptedPickerTappedWheelChanges = []
        let plain = texts(try await server.call(tool: "ft_set_picker_value", args: ["selector": "#hour", "value": "19"]))
        XCTAssertFalse(plain.contains("also changed other picker wheels"), plain)
    }

    func testDraftWritesTheSelectorLine() async throws {
        let (server, _) = make()
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        _ = try await server.call(tool: "ft_set_picker_value", args: ["selector": "#minute", "value": "30"])
        let draft = texts(try await server.call(tool: "ft_draft_scenario", args: ["all": true, "commentLanguage": "en"]))
        XCTAssertTrue(draft.contains("setPickerValue(\"#minute\", \"30\")"), draft)
    }

    /// ft_batch で次の手も setPickerValue の iOS の手は落ち着き確認を省く(次の手の解決の読み1回だけ。`StepExecutor.nextStepSetsPicker`)。
    /// 次がピッカーでなければ今どおり確かめる(読み2回以上)
    func testBatchSkipsTheSettleOnlyBetweenPickers() async throws {
        func readsBetweenFirstTwoSends(_ steps: String, second: String) async throws -> Int {
            let (server, fake) = make()
            _ = try await server.call(tool: "ft_batch", args: ["steps": steps])
            guard let first = fake.calls.firstIndex(where: { $0.hasPrefix("setPickerValue(ref:1,") }),
                  let next = fake.calls[(first + 1)...].firstIndex(where: { $0.hasPrefix(second) }) else {
                XCTFail("2手目まで撃っていない: \(fake.calls)"); return -1
            }
            return fake.calls[first..<next].filter { $0.hasPrefix("snapshot") }.count
        }
        let betweenPickers = try await readsBetweenFirstTwoSends("setPickerValue '#hour' '19'; setPickerValue '#minute' '30'",
                                                                 second: "setPickerValue(ref:2,")
        XCTAssertEqual(betweenPickers, 1, "次がピッカーなら落ち着き確認を省き、次の手の解決だけ読む")
        let beforeTap = try await readsBetweenFirstTwoSends("setPickerValue '#hour' '19'; tap '#ok'", second: "tap")
        XCTAssertGreaterThanOrEqual(beforeTap, 2, "次がピッカーでなければ落ち着きを確かめる")
        // 最後のピッカーの手は確かめる(次の手を見る・置いた値を手ごとに置き直す)
        let (server, fake) = make()
        _ = try await server.call(tool: "ft_batch", args: ["steps": "setPickerValue '#hour' '19'; setPickerValue '#minute' '30'"])
        guard let last = fake.calls.lastIndex(where: { $0.hasPrefix("setPickerValue(ref:2,") }) else { return XCTFail("\(fake.calls)") }
        XCTAssertGreaterThanOrEqual(fake.calls[last...].filter { $0.hasPrefix("snapshot") }.count, 2, "\(fake.calls)")
    }

    func testBatchLineBuildsTheStep() async throws {
        let (server, fake) = make()
        _ = try await server.call(tool: "ft_batch", args: ["steps": "setPickerValue '#hour' '19'"])
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("setPickerValue(ref:1,") }, "\(fake.calls)")
    }
}
