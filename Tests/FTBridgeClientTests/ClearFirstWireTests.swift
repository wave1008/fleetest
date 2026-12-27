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
            try await TypeClearFirstScope.typing(clearFirst: clearFirst, replacing: false, with: client) { try await client.type(ref: 1, text: "x") }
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

    /// 断りは `ClearFirstRefused` で返し、クライアントの中では消去も打鍵も撃たない。断った事実を次の手へ残さない(残すと、やり直しの失敗の後も消去を先に撃つ)
    func testARefusalComesBackAndIsNotRemembered() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        stub.setResponse(status: 422, body: #"{"error":"refused","reason":"\#(BridgeAPI.clearFirstRefusedReason)"}"#, for: "POST /type")
        let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
        do {
            try await TypeClearFirstScope.typing(clearFirst: true, replacing: false, with: client) { try await client.type(ref: 1, text: "x") }
            XCTFail("the refusal must be thrown")
        } catch is ClearFirstRefused {}
        XCTAssertEqual(stub.paths, ["POST /type"])
        XCTAssertTrue(client.clearsEmptyFieldWhileTyping)
    }

    /// ほかの断り・失敗は、届いたか分からない打鍵を含みうるのでやり直さない
    func testOtherFailuresAreNotRetried() async throws {
        let result = try await type(refuse: "other", clearFirst: true)
        XCTAssertEqual(result.paths, ["POST /type"])
        XCTAssertNotNil(result.error)
    }

    /// ランナーの「前の中身を消せずに残した」は、呼び手の箱へ届く(注記の文言では見分けない)。Enter が続く手(末尾の改行・returnFollows)は失敗にし、
    /// 失敗でも箱へは届く(別の呼び出しの Enter も止める)
    func testALeftoverInTheResponseReachesTheCaller() async throws {
        for (body, text, returnFollows, leftover, fails) in [
            (#"{"ok":true,"leftoverNotCleared":true}"#, "x", false, true, false), (#"{"ok":true,"leftoverNotCleared":true}"#, "x", true, true, true),
            (#"{"ok":true,"leftoverNotCleared":true}"#, "x\n", false, true, true), (#"{"ok":true,"note":"x"}"#, "x\n", true, false, false),
        ] {
            let stub = try RecordingStubServer()
            defer { stub.stop() }
            stub.setResponse(status: 200, body: body, for: "POST /type")
            let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
            let seen = LockedValue(false)
            var thrown: Error?
            do {
                try await TypeClearFirstScope.$leftoverSeen.withValue(seen) {
                    try await TypeClearFirstScope.typing(clearFirst: true, returnFollows: returnFollows, replacing: false, with: client) {
                        try await client.type(ref: 1, text: text)
                    }
                }
            } catch { thrown = error }
            XCTAssertEqual(seen.value, leftover, body)
            XCTAssertEqual(thrown?.localizedDescription.contains(TypeClearFirstScope.enterNotPressedAfterLeftover) ?? false, fails, "\(text) \(returnFollows)")
            XCTAssertEqual(thrown != nil, fails)
        }
    }

    func testOnlyTheXCUITestClientTakesTheClear() {
        let client = BridgeClient(port: 1, timeoutSeconds: 1, token: "")
        XCTAssertTrue(client.clearsEmptyFieldWhileTyping)
    }
}

extension ClearFirstWireTests {
    /// 置き換えの印は包んだ回だけ載る(載らないと、消した後にアプリが入れた中身へ継ぎ足す)
    func testTheRequestSaysWhenItReplacesTheContent() async throws {
        for replacing in [true, false] {
            let stub = try RecordingStubServer()
            defer { stub.stop() }
            let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
            try await TypeClearFirstScope.typing(clearFirst: false, replacing: replacing, with: client) { try await client.type(ref: 1, text: "x") }
            let body = try XCTUnwrap(stub.body(for: "POST /type"))
            let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            XCTAssertEqual(sent["replaceLateContent"] as? Bool, replacing ? true : nil)
        }
    }
}
