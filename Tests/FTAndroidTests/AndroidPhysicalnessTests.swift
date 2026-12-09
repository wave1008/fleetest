// Android の台が実機か。TCP の adb(`host:port`)は serial の形でなく端末の申告 `ro.kernel.qemu` で決める。
// 破ると: `adb connect` した Emulator を実機と数え、直指定の台の条件・プロファイル作成・MCP の実機向けの準備が逆に効く
import XCTest
@testable import FTAndroid

final class AndroidPhysicalnessTests: XCTestCase {
    /// 実測: Android 17 の Emulator は TCP 越しでも "1"・Pixel 4a / 3a は空。adb のデーモンの行は stderr から混ざる
    func testQemuPropertyDecidesTheNetworkCase() {
        XCTAssertEqual(AndroidPhysicalness.fromQemuProperty("1\n"), false)
        XCTAssertEqual(AndroidPhysicalness.fromQemuProperty("\n"), true)
        XCTAssertEqual(AndroidPhysicalness.fromQemuProperty("0\n"), true)
        XCTAssertEqual(AndroidPhysicalness.fromQemuProperty("* daemon not running; starting now at tcp:5037\n* daemon started successfully\n1\n"), false)
        XCTAssertNil(AndroidPhysicalness.fromQemuProperty("error: device offline\n"))
    }

    /// 待ってはいけない経路(モニターの周期・失敗文)の口は端末へ聞かない: 形で決まらない TCP は、読めた答えが無ければ nil
    func testKnownNeverAsksTheDevice() {
        XCTAssertEqual(AndroidPhysicalness.known(serial: "emulator-5554"), false)
        XCTAssertEqual(AndroidPhysicalness.known(serial: "14141JEC204922"), true)
        XCTAssertNil(AndroidPhysicalness.known(serial: "198.51.100.7:5555"))
    }

    /// 読めた答えは控え、切断で捨てる(同じ `host:port` が次は別の台でありうる)。MCP の切断の処理が捨てていること
    func testForgetDropsTheRememberedAnswer() throws {
        let serial = "198.51.100.9:5555"
        AndroidPhysicalness.answers.withLock { $0[serial] = false }
        XCTAssertEqual(AndroidPhysicalness.known(serial: serial), false)
        AndroidPhysicalness.forget(serial: serial)
        XCTAssertNil(AndroidPhysicalness.known(serial: serial))
        let mcp = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp/MCPServer+ConnectionLoss.swift"), encoding: .utf8)
        XCTAssertTrue(mcp.contains("AndroidPhysicalness.forget(serial: serial)"), "MCP の切断が控えを捨てていない")
    }

    /// 形で決まる serial は端末へ聞かない(adb が無くても答える)
    func testSerialShapeIsUsedWithoutAskingTheDevice() {
        XCTAssertEqual(AndroidPhysicalness.resolve(serial: "emulator-5554"), false)
        XCTAssertEqual(AndroidPhysicalness.resolve(serial: "14141JEC204922"), true)
    }
}
