// Web インスペクタの生ソケットは、相手が閉じても SIGPIPE でプロセスを落とさず、送信に時限を持つ。

import XCTest
@testable import FTBridgeClient

final class SafariInspectorSocketTests: XCTestCase {

    private func pair() throws -> (Int32, Int32) {
        var fds: [Int32] = [0, 0]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds), 0)
        return (fds[0], fds[1])
    }

    func testTheSocketHasNoSigpipeAndASendTimeout() throws {
        let (near, far) = try pair()
        defer { Darwin.close(far) }
        let connection = SafariInspectorConnection(fd: near)
        var noSignal: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        XCTAssertEqual(getsockopt(near, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, &size), 0)
        XCTAssertNotEqual(noSignal, 0)
        var timeout = timeval()
        var timeoutSize = socklen_t(MemoryLayout<timeval>.size)
        XCTAssertEqual(getsockopt(near, SOL_SOCKET, SO_SNDTIMEO, &timeout, &timeoutSize), 0)
        XCTAssertGreaterThan(timeout.tv_sec, 0)
        withExtendedLifetime(connection) {}
    }

    /// 設定が無いと、この送信はテストプロセスごと SIGPIPE で終わる
    func testSendingToAClosedPeerReturnsFalse() throws {
        let (near, far) = try pair()
        let connection = SafariInspectorConnection(fd: near)
        Darwin.close(far)
        XCTAssertFalse(connection.send(Data([1, 2, 3])))
    }

    func testTheUsbmuxdSocketIsGuardedToo() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/PhysicalSafariInspector.swift"),
            encoding: .utf8)
        XCTAssertTrue(source.contains("SafariInspectorConnection.guardWrites(sock)"))
    }
}
