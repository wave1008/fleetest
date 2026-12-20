// pickerWheel を値で合わせる 2 本のワイヤ。iOS = POST /pickerValue(ホストが候補を組み、ランナーの値を `PickerValueMatch` で照合する)・
// Android = POST /pickerStep(1段ずつ送って読み返す)。ドライバの層は素通し(AppAttachDriver は 501 に落とさない)。

import XCTest
@testable import FTBridgeClient
@testable import FTCore

final class PickerValueWireTests: XCTestCase {

    private let frame = FTRect(x: 10, y: 20, width: 100, height: 40)

    private func client(_ stub: RecordingStubServer) -> BridgeClient {
        BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
    }

    func testIOSSendsFrameAndCandidatesAndAcceptsAMatchingValue() async throws {
        let stub = try RecordingStubServer(body: #"{"matched":"19","value":"19時","tried":["19"]}"#)
        defer { stub.stop() }
        let outcome = try await client(stub).setPickerValue(ref: 3, frame: frame, identifier: nil,
                                                            currentValue: "14時", value: "19")
        XCTAssertEqual(outcome.value, "19時")
        XCTAssertEqual(stub.paths, ["POST /pickerValue"])
        let sent = try JSONDecoder().decode(PickerValueRequest.self,
                                            from: Data(try XCTUnwrap(stub.body(for: "POST /pickerValue")).utf8))
        XCTAssertEqual(sent.candidates, ["19", "19時"], "残りの候補をまとめて送る(ランナーが合った所で止まる)")
        XCTAssertEqual(sent.frame, frame, "ref ではなく frame で指す(inapp-boost モードの ref は別名前空間)")
    }

    func testIOSFailsWithTheValueItStoppedAt() async throws {
        let stub = try RecordingStubServer(body: #"{"value":"14時","tried":["19","19時"],"note":"boom"}"#)
        defer { stub.stop() }
        do {
            _ = try await client(stub).setPickerValue(ref: 3, frame: frame, identifier: nil,
                                                      currentValue: "14時", value: "19")
            XCTFail("合っていない値は失敗にする")
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertTrue(body.contains("stopped at '14時'") && body.contains("'19'") && body.contains("boom"), body)
        }
    }

    func testIOSFailsWhenTheValueCannotBeRead() async throws {
        let stub = try RecordingStubServer(body: #"{"tried":["19"]}"#)
        defer { stub.stop() }
        do {
            _ = try await client(stub).setPickerValue(ref: 3, frame: frame, identifier: nil, currentValue: nil, value: "19")
            XCTFail()
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertTrue(body.contains("could not be read"), body)
        }
    }

    /// 1つ目の候補で値が動いても合わなければ、残りの候補を次のリクエストで試す(ランナーは動いたら止まる = 試したのは1本)
    func testPickerSearchTriesNextCandidateWhenFirstOnlyMovedTheWheel() async throws {
        var sent: [String] = []
        var batches: [[String]] = []
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14 o’clock", startingValue: "9 o’clock") { cs in
            let c = cs[0]
            sent.append(c)
            batches.append(cs)
            return PickerValueResponse(matched: nil, value: c == "14" ? "12 o’clock" : "14 o’clock", tried: [c])
        }
        XCTAssertEqual(sent, ["14", "14 o’clock"])
        XCTAssertEqual(batches, [["14", "14 o’clock"], ["14 o’clock"]], "残りの候補をまとめて送り、止まった所から続ける")
        XCTAssertEqual(outcome.value, "14 o’clock")
        XCTAssertEqual(outcome.steps, 2)
    }

    /// ランナーが行に無い候補を飛ばして次で合わせた(1リクエストで2本試した)なら、往復は1回で済む
    func testPickerSearchLetsTheRunnerSkipARejectedCandidateInOneRequest() async throws {
        var batches: [[String]] = []
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["07", "7"], wanted: "7", startingValue: "10") { cs in
            batches.append(cs)
            return PickerValueResponse(matched: "7", value: "7", tried: cs, note: "not one of the possible values")
        }
        XCTAssertEqual(batches, [["07", "7"]])
        XCTAssertEqual(outcome.value, "7")
        XCTAssertEqual(outcome.steps, 2)
    }

    /// 試した数の答えが壊れていても止まらずに回り切る: 0本は1本と数えて進み、送った本数より多ければ全部試したと数える(撃ち直さない)
    func testPickerSearchCountsAnImplausibleTriedSafely() async throws {
        var batches: [[String]] = []
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14時", "14 o’clock"], wanted: "14",
                                                         startingValue: "12 o’clock") { cs in
                batches.append(cs)
                return PickerValueResponse(matched: nil, value: "12 o’clock", tried: batches.count == 1 ? [] : ["a", "b", "c"])
            }
            XCTFail()
        } catch DriverError.badResponse {
            XCTAssertEqual(batches, [["14", "14時", "14 o’clock"], ["14時", "14 o’clock"]])
        }
    }

    // 最初の候補への断り(未達が確定)は staleRef のまま通す = ホストが引き直せる。後の候補への断りは前の候補が届いた後なので引き直さない
    func testPickerSearchKeepsStaleRefOnlyForTheFirstCandidate() async throws {
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "9 o’clock") { _ in
                throw DriverError.staleRef(detail: "gone")
            }
            XCTFail()
        } catch DriverError.staleRef {
        }
        var sent = 0
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14 o’clock", startingValue: "9 o’clock") { cs in
                let c = cs[0]
                sent += 1
                if sent > 1 { throw DriverError.staleRef(detail: "gone") }
                return PickerValueResponse(matched: nil, value: "12 o’clock", tried: [c])
            }
            XCTFail()
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertEqual(body, "gone")
        }
    }

    func testPickerSearchReportsLastReadValueAndAllTriedWhenNothingMatches() async throws {
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "9 o’clock") { cs in
                let c = cs[0]
                return PickerValueResponse(matched: nil, value: c == "14" ? "12 o’clock" : nil, tried: [c], note: "n-\(c)")
            }
            XCTFail()
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertTrue(body.contains("stopped at '12 o’clock'") && body.contains("'14', '14 o’clock'") && body.contains("n-14 o’clock"), body)
        }
    }

    // adjust が手前の行で止まる(12 → 13)ホイールは、もう一巡すれば届く(実測の形)
    func testPickerSearchRunsAnotherRoundWhileTheValueKeepsMoving() async throws {
        var wheel = 9
        var sent: [String] = []
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "9 o’clock") { cs in
            let c = cs[0]
            sent.append(c)
            if c == "14 o’clock" { wheel = min(wheel + 1, 14) } else if wheel < 12 { wheel = min(wheel + 3, 12) }
            return PickerValueResponse(matched: nil, value: "\(wheel) o’clock", tried: [c])
        }
        XCTAssertEqual(outcome.value, "14 o’clock")
        XCTAssertEqual(sent, ["14", "14 o’clock", "14", "14 o’clock"])
    }

    // 一巡の終わりの値が前と同じなら止める(動かないホイールで回り続けない)・失敗文の候補は重ねない
    func testPickerSearchStopsWhenARoundEndsOnAValueSeenBefore() async throws {
        var sent = 0
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "12 o’clock") { cs in
                let c = cs[0]
                sent += 1
                return PickerValueResponse(matched: nil, value: "12 o’clock", tried: [c])
            }
            XCTFail()
        } catch DriverError.badResponse(_, let body) {
            XCTAssertEqual(sent, 2, "開始時の値から動かない = 1巡で止める")
            XCTAssertTrue(body.contains("(tried '14', '14 o’clock';"), body)
        }
    }

    // 巡の間に動いていれば、巡の終わりが開始時の値に戻っても次の巡へ進む(開始時の値を「見た値」に数えない)
    func testPickerSearchContinuesWhenARoundMovedButEndedOnTheStartingValue() async throws {
        var script = ["12 o’clock", "13 o’clock", "14 o’clock"]
        var sent = 0
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "13 o’clock") { cs in
            let c = cs[0]
            sent += 1
            return PickerValueResponse(matched: nil, value: script.removeFirst(), tried: [c])
        }
        XCTAssertEqual(outcome.value, "14 o’clock")
        XCTAssertEqual(sent, 3)
    }

    // 木の値とランナーの読みの書き方の違い("13" と "13 o’clock")は動いたと数えない = 動かないホイールは1巡で止まる
    func testPickerSearchTreatsAFormatOnlyDifferenceFromTheStartAsNotMoved() async throws {
        var sent = 0
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "13") { cs in
                let c = cs[0]
                sent += 1
                return PickerValueResponse(matched: nil, value: "13 o’clock", tried: [c])
            }
            XCTFail()
        } catch DriverError.badResponse { XCTAssertEqual(sent, 2, "書き方の違いを動いたと数えて2巡した") }
    }

    // 先頭の整数が同じでも別の行("1" → "1.5")へ動いたら動いたと数え、次の巡で届く
    func testPickerSearchCountsAMoveToARowSharingTheLeadingIntegerAsMoved() async throws {
        var script = ["1.5", "1.5", "2"]
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["2", "2.0"], wanted: "2", startingValue: "1") { cs in
            let c = cs[0]
            return PickerValueResponse(matched: nil, value: script.removeFirst(), tried: [c])
        }
        XCTAssertEqual(outcome.value, "2")
    }

    // 開始時の値が分からない(nil)ときは従来どおり、1巡の終わりの値が2回目に現れて止まる
    func testPickerSearchWithoutStartingValueStopsAfterTwoRounds() async throws {
        var sent = 0
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: nil) { cs in
                let c = cs[0]
                sent += 1
                return PickerValueResponse(matched: nil, value: "12 o’clock", tried: [c])
            }
            XCTFail()
        } catch DriverError.badResponse { XCTAssertEqual(sent, 4) }
    }

    func testAndroidStepWire() async throws {
        let stub = try RecordingStubServer(body: #"{"performed":true,"value":"15"}"#)
        defer { stub.stop() }
        let result = try await client(stub).pickerStep(ref: 7, direction: .forward)
        XCTAssertEqual(result, PickerStepResult(performed: true, value: "15"))
        let sent = try JSONDecoder().decode(PickerStepRequest.self,
                                            from: Data(try XCTUnwrap(stub.body(for: "POST /pickerStep")).utf8))
        XCTAssertEqual(sent.ref, 7)
        XCTAssertEqual(sent.direction, "forward")
    }

    /// AppAttachDriver(inapp-boost モードで XCUITest ブリッジへ回る口)は既定の 501 に落ちず、ランナーへ届く
    func testAppAttachDriverForwardsInsteadOfFalling501() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/AppAttachDriver.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("client.setPickerValue("), "AppAttachDriver が setPickerValue を素通ししていない")
        XCTAssertTrue(source.contains("func setPickerValue("))
        let hybrid = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/HybridFallbackDriver.swift"), encoding: .utf8)
        XCTAssertTrue(hybrid.contains("$0.setPickerValue("), "HybridFallbackDriver が fallback へ回していない")
    }
}

/// 値で合わなかった輪の隣の行を押して読む(`BridgeClient.samplePickerRow`)。実測の形: Apple マップの日付の輪は XCTest の adjust で
/// 一度も動かず、1行を押すと1行ずつ動く。偽の輪は押した側へ1行動き、`adjustWorks` が false なら adjust で動かない
final class PickerRowSampleTests: XCTestCase {

    private let frame = FTRect(x: 81, y: 195, width: 133, height: 291)

    /// 行の並びと今の位置を持つ偽の輪
    private final class Wheel: @unchecked Sendable {  // テストの直列の await からだけ触る
        let rows: [String]
        var index: Int
        let adjustWorks: Bool
        var taps: [Double] = []
        var restores: [String] = []
        let centreY: Double
        init(_ rows: [String], at index: Int, adjustWorks: Bool, centreY: Double) {
            self.rows = rows; self.index = index; self.adjustWorks = adjustWorks; self.centreY = centreY
        }
        func tap(_ x: Double, _ y: Double) {
            taps.append(y)
            index = max(0, min(rows.count - 1, index + (y > centreY ? 1 : -1)))
        }
        func restore(_ value: String) -> String? {
            restores.append(value)
            if adjustWorks, let i = rows.firstIndex(of: value) { index = i }
            return rows[index]
        }
    }

    private func sample(_ wheel: Wheel, stoppedAt: String, wanted: String,
                        readFails: Bool = false) async -> PickerRowSample {
        await BridgeClient.samplePickerRow(
            frame: frame, stoppedAt: stoppedAt, wanted: wanted,
            tap: { wheel.tap($0, $1) },
            read: { readFails ? nil : wheel.rows[wheel.index] },
            restore: { wheel.restore($0) })
    }

    /// 先頭の行(今日)で「明日」が外れた形: 下の行を見本に読み、逆側を押して戻す(値の指定は使わない)。上は端で動かない
    func testReadsTheRowBelowAndTapsBack() async {
        let wheel = Wheel(["今日", "12月21日, 月", "12月22日, 火"], at: 0, adjustWorks: false, centreY: frame.y + frame.height / 2)
        let result = await sample(wheel, stoppedAt: "今日", wanted: "明日")
        XCTAssertEqual(result.row, "12月21日, 月")
        XCTAssertEqual(result.leftAt, "今日", "逆側の1行で戻っていない")
        XCTAssertEqual(wheel.taps.count, 3, "下・戻し・上の3回: \(wheel.taps)")
        XCTAssertTrue(wheel.restores.isEmpty, "押して戻せたのに値の指定を撃った")
        XCTAssertNil(result.reached("明日"))
    }

    /// 隣の行が頼まれた値ならそこで止めて合わせたとする(戻さない)
    func testStopsOnTheNeighbourThatIsTheWantedValue() async {
        let wheel = Wheel(["今日", "12月21日, 月"], at: 0, adjustWorks: false, centreY: frame.y + frame.height / 2)
        let result = await sample(wheel, stoppedAt: "今日", wanted: "12月21日, 月")
        XCTAssertEqual(result.reached("12月21日, 月"), "12月21日, 月")
        XCTAssertEqual(wheel.taps.count, 1)
        XCTAssertTrue(wheel.restores.isEmpty)
        XCTAssertEqual(wheel.rows[wheel.index], "12月21日, 月")
    }

    /// 上の行が頼まれた値なら、下を見て戻してから上で合わせる
    func testReachesTheRowAbove() async {
        let wheel = Wheel(["今日", "12月21日, 月", "12月22日, 火"], at: 1, adjustWorks: false, centreY: frame.y + frame.height / 2)
        let result = await sample(wheel, stoppedAt: "12月21日, 月", wanted: "今日")
        XCTAssertEqual(result.reached("今日"), "今日")
        XCTAssertEqual(wheel.taps.count, 3, "下・戻し・上: \(wheel.taps)")
        XCTAssertEqual(wheel.rows[wheel.index], "今日")
    }

    /// 押した結果が読めなければ次を押さない。戻しは値の指定で試し、その答えを残す
    func testStopsTappingWhenTheWheelCannotBeRead() async {
        let wheel = Wheel(["今日", "12月21日, 月"], at: 0, adjustWorks: true, centreY: frame.y + frame.height / 2)
        let result = await sample(wheel, stoppedAt: "今日", wanted: "明日", readFails: true)
        XCTAssertEqual(wheel.taps.count, 1, "読めないのに押し続けた: \(wheel.taps)")
        XCTAssertNil(result.row)
        XCTAssertEqual(wheel.restores, ["今日"])
        XCTAssertEqual(result.leftAt, "今日")
    }

    /// 逆側を押して戻らなければ値の指定で戻し、それでも戻らなければもう押さずに今の値を言う
    func testReportsWhereTheWheelWasLeftWhenTurningBackFails() async {
        let wheel = Wheel(["今日", "12月21日, 月", "12月22日, 火"], at: 0, adjustWorks: false, centreY: frame.y + frame.height / 2)
        let result = await BridgeClient.samplePickerRow(
            frame: frame, stoppedAt: "今日", wanted: "明日",
            tap: { x, y in if wheel.taps.isEmpty { wheel.tap(x, y) } else { wheel.taps.append(y) } },  // 2回目以降の押しは効かない
            read: { wheel.rows[wheel.index] },
            restore: { wheel.restore($0) })
        XCTAssertEqual(wheel.taps.count, 2, "戻らないのに上を押した: \(wheel.taps)")
        XCTAssertEqual(wheel.restores, ["今日"], "押して戻らなければ値の指定を1回")
        XCTAssertEqual(result.leftAt, "12月21日, 月")
        XCTAssertTrue(result.sentence(stoppedAt: "今日").contains("the wheel now reads '12月21日, 月'"))
    }

    /// 押して戻らなくても値の指定で戻れば、不一致の文を出さない
    func testTurnsBackByValueWhenTheOppositeTapDoesNot() async {
        let wheel = Wheel(["9 o’clock", "10 o’clock", "11 o’clock"], at: 0, adjustWorks: true, centreY: frame.y + frame.height / 2)
        let result = await BridgeClient.samplePickerRow(
            frame: frame, stoppedAt: "9 o’clock", wanted: "25",
            tap: { x, y in if wheel.taps.isEmpty { wheel.tap(x, y) } else { wheel.taps.append(y) } },
            read: { wheel.rows[wheel.index] },
            restore: { wheel.restore($0) })
        XCTAssertEqual(result.row, "10 o’clock")
        XCTAssertEqual(result.leftAt, "9 o’clock")
        XCTAssertEqual(wheel.restores, ["9 o’clock"])
        XCTAssertFalse(result.sentence(stoppedAt: "9 o’clock").contains("did not hold"))
    }

    /// 文言: 見本の行を言い、押す位置や「値で動かない」の一般化は言わない
    func testSentenceQuotesTheRowAndNothingMore() {
        let text = PickerRowSample(row: "12月21日, 月", leftAt: "今日", tapped: true).sentence(stoppedAt: "今日")
        XCTAssertTrue(text.contains("A row next to '今日' reads '12月21日, 月'"), text)
        XCTAssertFalse(text.contains("tap at") || text.contains("did not hold"), text)
        XCTAssertEqual(PickerRowSample(row: nil, leftAt: "今日", tapped: true).sentence(stoppedAt: "今日"), "")
    }

    /// 他の輪が変わった事実の文(無ければ空)
    func testSiblingSentenceNamesTheChangedWheels() {
        XCTAssertEqual(PickerRowSample.siblingSentence([]), "")
        let change = PickerValueMatch.WheelChange(frame: FTRect(x: 219, y: 195, width: 48, height: 291), before: "12時", after: "0時")
        let text = PickerRowSample.siblingSentence([change])
        XCTAssertTrue(text.contains("'12時' → '0時'"), text)
    }

    /// **配線**: 値で合わなかったら setPickerValue が隣の行を押しに行く(偽サーバは同じ本文を返す = 輪は動かず見本は出ない)
    func testSetPickerValueTapsTheWheelAfterAStop() async throws {
        let stub = try RecordingStubServer(body: #"{"value":"今日","tried":["明日"]}"#)
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        do {
            _ = try await client.setPickerValue(ref: 3, frame: frame, identifier: nil, currentValue: "今日", value: "明日")
            XCTFail("合っていない値は失敗にする")
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertTrue(body.contains("stopped at '今日'"), body)
        }
        XCTAssertTrue(stub.paths.contains("POST /tap"), "隣の行を押していない: \(stub.paths)")
    }

    /// 日付の輪(`frame`)と右隣の時の輪だけの木(SnapshotResponse の JSON)
    private func tree(date: String, hour: String) throws -> String {
        let hourFrame = FTRect(x: frame.x + frame.width + 5, y: frame.y, width: 48, height: frame.height)
        let wheel = { (ref: Int, frame: FTRect, value: String) in
            ElementInfo(ref: ref, type: "pickerWheel", identifier: nil, label: nil, value: value, placeholder: nil,
                        enabled: true, frame: frame, depth: 1)
        }
        let response = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: [wheel(1, frame, date), wheel(2, hourFrame, hour)], truncatedCount: 0)
        return String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
    }

    /// **配線**: 押した隣の行が頼まれた値なら成功を返し、押す前と後の木で変わった他の輪を `tappedWheelChanges` に載せる
    /// (Apple マップの実測: 日付を動かすと時・分が 0時・00分 に戻った)
    func testSetPickerValueReturnsTheTappedRowAndTheOtherWheelsItChanged() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"value":"今日","tried":["12月21日, 月"]}"#, for: "POST /pickerValue")
        // 押す前の木 → 押した後に読む木(隣の行・時が 0時 に戻った)→ 以後同じ
        stub.setResponses([try tree(date: "今日", hour: "13時"), try tree(date: "12月21日, 月", hour: "0時")], for: "GET /snapshot")
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        let outcome = try await client.setPickerValue(ref: 1, frame: frame, identifier: nil, currentValue: "今日", value: "12月21日, 月")
        XCTAssertEqual(outcome.value, "12月21日, 月")
        XCTAssertEqual(outcome.tappedWheelChanges.map { "\($0.before)→\($0.after)" }, ["13時→0時"])
        XCTAssertEqual(stub.paths.filter { $0 == "POST /tap" }.count, 1, "合った後に押し足した: \(stub.paths)")
    }

    /// **配線**: 押しても合わなかった失敗の文言に、押す前と後の木で変わった他の輪を添える
    func testSetPickerValueFailureSaysTheOtherWheelsTheTapsChanged() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"value":"今日","tried":["明日"]}"#, for: "POST /pickerValue")
        // 押す前の木 → 下を押して読む木(隣の行・時が 0時 に戻った)→ 上を押して戻した木 → 以後同じ
        stub.setResponses([try tree(date: "今日", hour: "13時"), try tree(date: "12月21日, 月", hour: "0時"),
                           try tree(date: "今日", hour: "0時")], for: "GET /snapshot")
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        do {
            _ = try await client.setPickerValue(ref: 1, frame: frame, identifier: nil, currentValue: "今日", value: "明日")
            XCTFail("合っていない値は失敗にする")
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertTrue(body.contains("reads '12月21日, 月'"), body)
            XCTAssertTrue(body.contains("'13時' → '0時'"), body)
        }
    }
}
