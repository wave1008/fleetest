// Wi-Fi だけの実機の inapp-boost は供給の前に断る・待つログは今回の起動のものだけ。
import XCTest
@testable import FTBridgeClient

final class InAppPhysicalWifiRefusalTests: XCTestCase {

    func testRefusalNamesTheFactAndTheRemedyOnSeparateLines() throws {
        let text = try XCTUnwrap(IOSDeviceTransportError.inAppNeedsUSB(port: 8131).errorDescription)
        let lines = text.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 2, text)
        XCTAssertTrue(lines[0].contains("needs a USB connection"), text)
        XCTAssertTrue(lines[1].contains("xcuitest"), text)
        XCTAssertFalse(text.contains("log:"), "古いログを案内しない")
    }

    func testRelaunchPhysicalRefusesBeforeEstablishWhenNotWired() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/InAppLauncher.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let refuse = try XCTUnwrap(src.range(of: "if wired == false { throw IOSDeviceTransportError.inAppNeedsUSB"))
        let establish = try XCTUnwrap(src.range(of: "IOSDeviceTransport.establish("))
        XCTAssertLessThan(refuse.lowerBound, establish.lowerBound, "断りは供給(establish)より前")
        let reuse = try XCTUnwrap(src.range(of: "if FileManager.default.fileExists(atPath: signed.path),"))
        XCTAssertLessThan(refuse.lowerBound, reuse.lowerBound, "再利用の分岐(古い署名済み dylib と endpoint)より前")
        let copy = try XCTUnwrap(src.range(of: "let containerPath = try copyDylibToContainer(signed: signedNew"))
        let sign = try XCTUnwrap(src.range(of: "InAppCodeSign.signedCopy("))
        XCTAssertLessThan(refuse.lowerBound, copy.lowerBound, "断る回に端末へ書かない(コンテナへのコピーより前)")
        XCTAssertLessThan(refuse.lowerBound, sign.lowerBound, "断る回に署名しない")
    }

    /// 供給(wired を渡す)で Wi-Fi なら断る。不明(シナリオ実行プロセスの起こし直し = nil)は断らず、本当の理由(起こし直しの記録が無い)を言う
    func testWifiRefusalOnlyOnTheSupplyPath() async throws {
        let root = URL(fileURLWithPath: "/nonexistent-ft-wifi")
        let supply = InAppLauncher(repoRoot: root, udid: "U", port: 9, physical: true, wired: false)
        do { _ = try await supply.relaunch(bundleID: "x.y"); XCTFail("Wi-Fi の供給は断る") } catch {
            XCTAssertTrue(error is IOSDeviceTransportError, "\(error)")
        }
        let scenario = InAppLauncher(repoRoot: root, udid: "U", port: 9, physical: true)
        do { _ = try await scenario.relaunch(bundleID: "x.y"); XCTFail("記録が無いので失敗") } catch {
            XCTAssertFalse(error is IOSDeviceTransportError, "不明の起こし直しに Wi-Fi の断りを言わない: \(error)")
            guard case InAppLauncherError.relaunchRecordsMissing(let port, let missing) = error else {
                return XCTFail("無い記録を言う: \(error)")
            }
            XCTAssertEqual(port, 9)
            XCTAssertEqual(missing.count, 2, "署名済み dylib と endpoint の両方: \(missing)")
        }
    }

    func testStaleLogIsNotRead() {
        let start = Date()
        XCTAssertFalse(IOSDeviceTransport.logIsFromThisLaunch(modifiedAt: nil, waitStartedAt: start))
        XCTAssertFalse(IOSDeviceTransport.logIsFromThisLaunch(
            modifiedAt: start.addingTimeInterval(-3600), waitStartedAt: start))
        XCTAssertTrue(IOSDeviceTransport.logIsFromThisLaunch(
            modifiedAt: start.addingTimeInterval(-5), waitStartedAt: start))
        XCTAssertTrue(IOSDeviceTransport.logIsFromThisLaunch(
            modifiedAt: start.addingTimeInterval(5), waitStartedAt: start))
    }
}
