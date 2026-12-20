import XCTest
@testable import fleetest
@testable import FTCore
@testable import FTBridgeClient

/// 失敗後の生存確認へ渡す「in-app のポートの台帳が消えているか」。読めない・対象外は nil(判定しない)
final class InAppBridgeRecordsGoneTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ft-records-gone-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".fleetest"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func connection(physical: Bool = true, mode: String? = "inapp-boost", xcui: UInt16? = 8124) -> DriverConnection {
        DriverConnection(platform: "ios", port: 8123, mode: mode, udid: "u", xcuiPort: xcui, physical: physical)
    }

    private func write(_ name: String, _ text: String) throws {
        try text.write(to: root.appendingPathComponent(".fleetest/\(name)"), atomically: true, encoding: .utf8)
    }

    func testMissingEndpointRecordIsGone() {
        XCTAssertEqual(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(), repoRoot: root), true)
    }

    func testLanEndpointWithTokenIsPresent() throws {
        try write("bridge-8123.endpoint", "192.168.20.7\ntok")
        XCTAssertEqual(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(), repoRoot: root), false)
    }

    func testEndpointWithoutTokenIsGone() throws {
        try write("bridge-8123.endpoint", "192.168.20.7")
        XCTAssertEqual(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(), repoRoot: root), true)
    }

    func testUSBEndpointWithoutIproxyIsGone() throws {
        try write("bridge-8123.endpoint", "127.0.0.1\ntok")
        XCTAssertEqual(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(), repoRoot: root), true)
    }

    func testUnparsableEndpointIsUnknown() throws {
        try write("bridge-8123.endpoint", "bad host with spaces")
        XCTAssertNil(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(), repoRoot: root))
    }

    func testSimulatorXcuitestAndMissingXcuiPortAreOutOfScope() {
        XCTAssertNil(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(physical: false), repoRoot: root))
        XCTAssertNil(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(mode: nil), repoRoot: root))
        XCTAssertNil(ProfileRunOrchestrator.inAppBridgeRecordsGone(connection(xcui: nil), repoRoot: root))
    }
}
