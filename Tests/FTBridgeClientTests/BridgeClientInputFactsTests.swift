// in-app ブリッジの応答だけが知っている事実(座標タップの届き先・消した欄・断りの本文)が、足跡と呼び手の箱へ届くこと。
// どれも判定に使わない口なので、運び忘れても他のテストは赤にならない

import XCTest
@testable import FTCore
@testable import FTBridgeClient

final class BridgeClientInputFactsTests: XCTestCase {
    private func client(_ stub: RecordingStubServer) -> BridgeClient {
        BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
    }

    func testCoordinateTapReceiptReachesTheTrace() async throws {
        let answer = OKResponse(tapReceipt: TapReceipt(window: "UIWindow", receiver: "MenuBackdrop", delivery: .syntheticTouch))
        let stub = try RecordingStubServer(body: String(decoding: try JSONEncoder().encode(answer), as: UTF8.self))
        defer { stub.stop() }
        let client = client(stub)
        let items = await StepTraceSink.collecting { try? await client.tap(x: 370, y: 140.5) }.items
        XCTAssertEqual(items.map(\.stage), [.coordinateTapReceipt])
        XCTAssertEqual(items.first?.facts, ["point": "370,140.5", "window": "UIWindow", "receiver": "MenuBackdrop",
                                            "delivery": "syntheticTouch"])
        // 申告の無いブリッジ(XCUITest ランナー)では残さない
        stub.setBody(#"{"ok":true}"#)
        let none = await StepTraceSink.collecting { try? await client.tap(x: 1, y: 2) }.items
        XCTAssertTrue(none.isEmpty, "\(none.map(\.stage))")
    }

    func testClearedFieldReachesTheScope() async throws {
        let field = ClearedFieldReport(text: "14", frame: FTRect(x: 1, y: 2, width: 3, height: 4))
        let stub = try RecordingStubServer(body: String(decoding: try JSONEncoder().encode(OKResponse(clearedField: field)), as: UTF8.self))
        defer { stub.stop() }
        let client = client(stub)
        let box = LockedValue<ClearedFieldReport?>(nil)
        try await ClearedFieldScope.$current.withValue(box) { try await client.clearInput(ref: nil) }
        XCTAssertEqual(box.value, field)
    }

    /// DSL の失敗文には本文を載せないので、断った理由は足跡にだけ残る。長い案内の後ろの診断も上限で切れない
    func testRefusalBodyReachesTheTrace() async throws {
        let body = "keyboard focus is not on the tapped element — it is on another field. Diagnostics: receiver=(10,20)"
        let stub = try RecordingStubServer(body: #"{"ok":true}"#)
        defer { stub.stop() }
        let refusal = String(decoding: try JSONEncoder().encode(ErrorResponse(error: body)), as: UTF8.self)
        for route in ["/clear", "/type", "/pressEnter"] { stub.setResponse(status: 409, body: refusal, for: "POST \(route)") }
        let client = client(stub)
        let items = await StepTraceSink.collecting {
            try? await client.clearInput(ref: nil)
            try? await client.type(ref: nil, text: "3")
            try? await client.pressEnter()
        }.items
        XCTAssertEqual(items.map(\.stage), [.inputRefused, .inputRefused, .inputRefused])
        XCTAssertEqual(items.map { $0.facts["route"] }, ["/clear", "/type", "/pressEnter"])
        XCTAssertEqual(items.first?.facts["status"], "409")
        XCTAssertEqual(items.first?.facts["body"], "keyboard focus is not on the tapped element — it is on another field.")
        XCTAssertEqual(items.first?.facts["diagnostics"], "receiver=(10,20)")
    }

    /// 終端の向きの復元は、控えていた向きと答えた向きを箱へ残す(回していなければ何も残さない)
    func testOrientationRestoreRecordsWhatItAskedFor() async throws {
        let stub = try RecordingStubServer(body: #"{"ready":true,"device":"d","osVersion":"27","orientation":"landscape"}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"orientation":"landscape"}"#, for: "POST /rotate")
        let client = client(stub)
        let box = LockedValue<[String]>([])
        try await OrientationRestoreFacts.$current.withValue(box) { try await client.restoreOrientationIfNeeded() }
        XCTAssertEqual(box.value, [])
        _ = try await client.rotate(to: .landscape)
        try await OrientationRestoreFacts.$current.withValue(box) { try await client.restoreOrientationIfNeeded() }
        XCTAssertEqual(box.value.count, 1)
        XCTAssertTrue(try XCTUnwrap(box.value.first).contains("asked for landscape"), "\(box.value)")
        XCTAssertTrue(try XCTUnwrap(box.value.first).hasSuffix("answered landscape"), "\(box.value)")
    }

    /// 断りではない失敗(接続できない・500)は残さない
    func testOtherFailuresLeaveNoRefusal() {
        XCTAssertNil(InputRefusalTrace.facts(route: "/clear", error: URLError(.timedOut)))
        XCTAssertNil(InputRefusalTrace.facts(route: "/clear", error: DriverError.badResponse(status: 500, body: "x")))
        XCTAssertNotNil(InputRefusalTrace.facts(route: "/clear", error: DriverError.badResponse(status: 422, body: "x")))
    }
}
