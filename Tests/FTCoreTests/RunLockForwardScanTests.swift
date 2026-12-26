// `RunLockHost.forward` の呼び元(stdin・子の出力を読むスレッド)は、接続・送信の間も持つ forwardLock を取らない

import XCTest

final class RunLockForwardScanTests: XCTestCase {
    func testForwardCallerDoesNotWaitForTheConnectionLock() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTCore/RunLockHost.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private func forward(_ message:"))
        let queued = try XCTUnwrap(source.range(of: "forwardQueue.async",
                                                range: start.upperBound..<source.endIndex))
        let callerPart = source[start.upperBound..<queued.lowerBound]
        XCTAssertFalse(callerPart.contains("forwardLock"))
        XCTAssertTrue(callerPart.contains("pendingLock"))
    }
}
