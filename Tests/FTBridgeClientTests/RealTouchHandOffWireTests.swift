// ref の `/tap` が載せる `handOffWhenHitElsewhere`(DR-306)の固定: RealTouchHandOffScope の中だけ true・外では欄ごと省く。

import XCTest
@testable import FTBridgeClient
import FTCore

final class RealTouchHandOffWireTests: XCTestCase {

    private func sentTap(inScope: Bool) async throws -> [String: Any] {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
        if inScope {
            try await RealTouchHandOffScope.$enabled.withValue(true) { try await client.tap(ref: 3) }
        } else {
            try await client.tap(ref: 3)
        }
        let body = try XCTUnwrap(stub.body(for: "POST /tap"), "/tap を受けていない: \(stub.paths)")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
    }

    func testFlagIsSentOnlyInsideTheScope() async throws {
        let on = try await sentTap(inScope: true)
        XCTAssertEqual(on["handOffWhenHitElsewhere"] as? Bool, true)
        let off = try await sentTap(inScope: false)
        XCTAssertNil(off["handOffWhenHitElsewhere"])
    }
}
