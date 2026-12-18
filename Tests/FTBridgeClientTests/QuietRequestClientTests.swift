// BridgeClient.waitForQuiet の要求(Android の POST /quiet。契約は Sources/FTCore/BridgeOperations.swift の QuietRequest)を本物の HTTP スタブで固定する

import XCTest
@testable import FTBridgeClient
import FTCore

final class QuietRequestClientTests: XCTestCase {
    func testPostsTheCapInMillisecondsAndDecodesTheReply() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"quiet":false,"waitedMs":401}"#)
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        let reply = try await client.waitForQuiet(capSeconds: 0.4)
        XCTAssertEqual(stub.paths, ["POST /quiet"])
        let body = try XCTUnwrap(stub.body(for: "POST /quiet"))
        let sent = try JSONDecoder().decode(QuietRequest.self, from: Data(body.utf8))
        XCTAssertEqual(sent.capMs, 400)
        XCTAssertEqual(reply, QuietResponse(ok: true, quiet: false, waitedMs: 401))
    }
}
