// 「欄へ何も送らずに断った」というブリッジの答え(`BridgeAPI.inputNotSentReason`)が FocusedInputProbe へ届き、
// 送り直してよいかの判断が誤って真にならないことの固定(真になると文字が二重に入る)

import XCTest
@testable import FTBridgeClient
import FTCore

final class FocusedInputProbeTests: FTBridgeClientSourceScanCase {

    private func refuse(reason: String?) throws {
        let response = try XCTUnwrap(HTTPURLResponse(url: URL(fileURLWithPath: "/"), statusCode: 409, httpVersion: nil, headerFields: nil))
        try BridgeClient.check(response: response, data: JSONEncoder().encode(ErrorResponse(error: "no-input-focus: x", reason: reason)))
    }

    private func nothingWasSent(_ body: () async throws -> Void) async -> Bool {
        let probe = FocusedInputProbe()
        try? await FocusedInputProbe.$current.withValue(probe) { try await body() }
        return probe.nothingWasSent
    }

    func testOnlyTheReasonCountsAsNotSent() async {
        for request in [FocusedInputProbe.Request.text, .clear, .enter] {
            let refused = await nothingWasSent {
                try await FocusedInputProbe.track(request, ref: nil) { try self.refuse(reason: BridgeAPI.inputNotSentReason) }
            }
            XCTAssertTrue(refused, "\(request)")
            let unexplained = await nothingWasSent {
                try await FocusedInputProbe.track(request, ref: nil) { try self.refuse(reason: nil) }
            }
            XCTAssertFalse(unexplained, "\(request)")
        }
    }

    func testARequestWithARefNeverCounts() async {
        let answer = await nothingWasSent {
            try await FocusedInputProbe.track(.text, ref: 3) { try self.refuse(reason: BridgeAPI.inputNotSentReason) }
        }
        XCTAssertFalse(answer)
    }

    /// 消去は届いていても送り直せる / 本文が届いた後の Enter の断りは送り直せない
    func testEarlierRequestsOfTheSameStepAreRemembered() async {
        func after(_ first: FocusedInputProbe.Request, _ second: FocusedInputProbe.Request) async -> Bool {
            await nothingWasSent {
                await FocusedInputProbe.track(first, ref: nil) {}
                try await FocusedInputProbe.track(second, ref: nil) { try self.refuse(reason: BridgeAPI.inputNotSentReason) }
            }
        }
        let clearThenText = await after(.clear, .text)
        XCTAssertTrue(clearThenText)
        let textThenEnter = await after(.text, .enter)
        XCTAssertFalse(textThenEnter)
    }

    func testTheDriverErrorIsUnchanged() {
        XCTAssertThrowsError(try refuse(reason: BridgeAPI.inputNotSentReason)) {
            guard case DriverError.badResponse(409, let body) = $0 else { return XCTFail("\($0)") }
            XCTAssertEqual(body, "no-input-focus: x")
        }
    }

    func testTheWaitIsSentOnlyWithoutARef() async throws {
        for (ref, expected) in [(nil, 1500), (1, nil)] as [(Int?, Int?)] {
            let stub = try RecordingStubServer()
            defer { stub.stop() }
            let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
            try await FocusedInputProbe.$current.withValue(FocusedInputProbe(focusWaitMs: 1500)) {
                try await client.type(ref: ref, text: "x")
                try await client.clearInput(ref: ref)
            }
            for path in ["POST /type", "POST /clear"] {
                let body = try XCTUnwrap(stub.body(for: path))
                let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
                XCTAssertEqual(json["focusWaitMs"] as? Int, expected, path)
            }
        }
    }

    /// Java 側: 理由の文字列が一致し、欄を操作しうる2か所は performAction を呼ぶ前に印を立てる
    func testAndroidAttachesTheReasonOnlyBeforeAnyAction() throws {
        let router = try Self.readSource("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java")
        XCTAssertTrue(router.contains("INPUT_NOT_SENT_REASON = \"\(BridgeAPI.inputNotSentReason)\";"))
        XCTAssertEqual(router.components(separatedBy: "focusWaitMs(body)").count - 1, 2)
        let injector = try Self.readSource("AndroidRunner/src/com/example/ftbridge/InputInjector.java")
        XCTAssertEqual(injector.components(separatedBy: "BridgeRouter.INPUT_NOT_SENT_REASON").count - 1, 3, "付ける場所が増減した")
        for signature in ["static String setTextAppending(UiAutomation ua, String text, long focusWaitMs, boolean replaceAll) {",
                          "static String clearFocused(UiAutomation ua, long timeoutMs, long focusWaitMs) {"] {
            let start = try XCTUnwrap(injector.range(of: signature), signature)
            let end = try XCTUnwrap(injector.range(of: "\n    }\n", range: start.upperBound..<injector.endIndex))
            let body = injector[start.upperBound..<end.lowerBound]
            let mark = try XCTUnwrap(body.range(of: "attempted = true;"), signature)
            let act = try XCTUnwrap(body.range(of: "focus.performAction("), signature)
            XCTAssertLessThan(mark.lowerBound, act.lowerBound, signature)
            XCTAssertEqual(body.components(separatedBy: "performAction(").count - 1, 1, signature)
            XCTAssertTrue(body.contains("attempted ? null : BridgeRouter.INPUT_NOT_SENT_REASON"), signature)
        }
    }
}
