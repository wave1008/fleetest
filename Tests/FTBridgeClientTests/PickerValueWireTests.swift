// pickerWheel を値で合わせる 2 本のワイヤ。iOS = POST /pickerValue(ホストが候補を組み、ランナーの値を `PickerValueMatch` で照合する)・
// Android = POST /pickerStep(1段ずつ送って読み返す)。ドライバの層は素通し(AppAttachDriver は 501 に落とさない)。

import XCTest
@testable import FTBridgeClient
import FTCore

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
        XCTAssertEqual(sent.candidates, ["19"], "候補は1本ずつ送る(合えば残りは送らない)")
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

    /// 1つ目の候補で値が動いても合わなければ、次の候補を別のリクエストで試す
    func testPickerSearchTriesNextCandidateWhenFirstOnlyMovedTheWheel() async throws {
        var sent: [String] = []
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14 o’clock", startingValue: "9 o’clock") { c in
            sent.append(c)
            return PickerValueResponse(matched: nil, value: c == "14" ? "12 o’clock" : "14 o’clock", tried: [c])
        }
        XCTAssertEqual(sent, ["14", "14 o’clock"])
        XCTAssertEqual(outcome.value, "14 o’clock")
        XCTAssertEqual(outcome.steps, 2)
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
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14 o’clock", startingValue: "9 o’clock") { c in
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
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "9 o’clock") { c in
                PickerValueResponse(matched: nil, value: c == "14" ? "12 o’clock" : nil, tried: [c], note: "n-\(c)")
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
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "9 o’clock") { c in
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
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "12 o’clock") { c in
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
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "13 o’clock") { c in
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
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: "13") { c in
                sent += 1
                return PickerValueResponse(matched: nil, value: "13 o’clock", tried: [c])
            }
            XCTFail()
        } catch DriverError.badResponse { XCTAssertEqual(sent, 2, "書き方の違いを動いたと数えて2巡した") }
    }

    // 先頭の整数が同じでも別の行("1" → "1.5")へ動いたら動いたと数え、次の巡で届く
    func testPickerSearchCountsAMoveToARowSharingTheLeadingIntegerAsMoved() async throws {
        var script = ["1.5", "1.5", "2"]
        let outcome = try await BridgeClient.searchPickerValue(candidates: ["2", "2.0"], wanted: "2", startingValue: "1") { c in
            PickerValueResponse(matched: nil, value: script.removeFirst(), tried: [c])
        }
        XCTAssertEqual(outcome.value, "2")
    }

    // 開始時の値が分からない(nil)ときは従来どおり、1巡の終わりの値が2回目に現れて止まる
    func testPickerSearchWithoutStartingValueStopsAfterTwoRounds() async throws {
        var sent = 0
        do {
            _ = try await BridgeClient.searchPickerValue(candidates: ["14", "14 o’clock"], wanted: "14", startingValue: nil) { c in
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
