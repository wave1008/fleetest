// 起こし直しの前の「居なかった」の根拠は connect の拒否だけ

import XCTest
@testable import FTBridgeClient

final class InAppLauncherBridgeRefusedTests: XCTestCase {
    func testOnlyARefusedPortSaysTheAppWasNotThere() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ft-refused-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let stub = try RecordingStubServer(body: "{}")
        let port = stub.port
        XCTAssertFalse(InAppLauncher.bridgeRefused(port: port, repoRoot: root))
        stub.stop()
        XCTAssertTrue(InAppLauncher.bridgeRefused(port: port, repoRoot: root))
    }
}
