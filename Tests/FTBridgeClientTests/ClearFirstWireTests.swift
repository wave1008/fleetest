// `TypeRequest.clearFirst`(DR-375)の配線: 要求に載る・断られたら(何も送られていない)`ClearFirstRefused` で返す・引き受けるドライバだけが true

import XCTest
@testable import FTBridgeClient
import FTCore

final class ClearFirstWireTests: XCTestCase {

    private func type(refuse: String?, clearFirst: Bool) async throws -> (paths: [String], last: [String: Any], error: Error?) {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        if let refuse {
            stub.setResponse(status: 422, body: #"{"error":"refused","reason":"\#(refuse)"}"#, for: "POST /type")
        }
        let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
        var thrown: Error?
        do {
            try await TypeClearFirstScope.typing(clearFirst: clearFirst) { try await client.type(ref: 1, text: "x") }
        } catch { thrown = error }
        let body = try XCTUnwrap(stub.body(for: "POST /type"))
        return (stub.paths, try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]), thrown)
    }

    func testTheRequestCarriesClearFirstOnlyInsideTheScope() async throws {
        let on = try await type(refuse: nil, clearFirst: true)
        XCTAssertEqual(on.last["clearFirst"] as? Bool, true)
        XCTAssertEqual(on.paths, ["POST /type"], "消去を別に送らない")
        let off = try await type(refuse: nil, clearFirst: false)
        XCTAssertNil(off.last["clearFirst"])
    }

    /// 断りは `ClearFirstRefused` で返し、クライアントの中では消去も打鍵も撃たない。直後の1回は引き受けず、通れば戻る
    func testARefusalComesBackAndTheNextTypeIsNotJoined() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        stub.setResponse(status: 422, body: #"{"error":"refused","reason":"\#(BridgeAPI.clearFirstRefusedReason)"}"#, for: "POST /type")
        let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
        do {
            try await TypeClearFirstScope.typing(clearFirst: true) { try await client.type(ref: 1, text: "x") }
            XCTFail("the refusal must be thrown")
        } catch is ClearFirstRefused {}
        XCTAssertEqual(stub.paths, ["POST /type"])
        XCTAssertFalse(client.clearsEmptyFieldWhileTyping)
        stub.setResponse(status: 200, body: #"{"ok":true}"#, for: "POST /type")
        try await client.type(ref: 1, text: "x")
        XCTAssertTrue(client.clearsEmptyFieldWhileTyping)
    }

    /// ほかの断り・失敗は、届いたか分からない打鍵を含みうるのでやり直さない
    func testOtherFailuresAreNotRetried() async throws {
        let result = try await type(refuse: "other", clearFirst: true)
        XCTAssertEqual(result.paths, ["POST /type"])
        XCTAssertNotNil(result.error)
    }

    func testOnlyTheXCUITestClientTakesTheClear() {
        let client = BridgeClient(port: 1, timeoutSeconds: 1, token: "")
        XCTAssertTrue(client.clearsEmptyFieldWhileTyping)
    }
}
