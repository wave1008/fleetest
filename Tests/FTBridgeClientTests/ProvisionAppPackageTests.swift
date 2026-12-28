// 供給へ渡すパッケージ: 署名を調べるパスは autoInstall に関わらず渡り、入れ直しのパスは autoInstall のときだけ渡る

import XCTest
import FTCore
@testable import FTBridgeClient

final class ProvisionAppPackageTests: XCTestCase {
    private func package(autoInstall: Bool, physicalPath: String? = "/w/device/App.app") -> ProvisionAppPackage {
        ProvisionAppPackage(ResolvedAppTarget(bundleID: "com.example.app", appName: nil, appPath: "/w/sim/App.app",
                                              appPathPhysical: physicalPath, autoInstall: autoInstall))
    }

    func testSignaturePathIsKnownEvenWhenAutoInstallIsOff() {
        let off = package(autoInstall: false)
        XCTAssertEqual(off.path(physical: true), "/w/device/App.app")
        XCTAssertNil(off.preinstallPath(physical: true), "autoInstall を切ったら供給の中でも入れない")
        XCTAssertNil(off.preinstallPath(physical: false))
    }

    func testPreinstallPathFollowsTheKindOfDevice() {
        let on = package(autoInstall: true)
        XCTAssertEqual(on.preinstallPath(physical: true), "/w/device/App.app")
        XCTAssertEqual(on.preinstallPath(physical: false), "/w/sim/App.app")
        XCTAssertEqual(package(autoInstall: false, physicalPath: nil).path(physical: true), "/w/sim/App.app")
    }

    /// 署名の検査と注入の起動が、入れ直し用のパス(autoInstall:false で nil)を読む形へ戻らない
    func testSignatureChecksDoNotReadThePreinstallPath() throws {
        let provisioner = try source("Sources/FTBridgeClient/BridgeProvisioner.swift")
        XCTAssertTrue(provisioner.contains("appBundle: appPackage?.path(physical: true) ?? \"\""))
        XCTAssertTrue(provisioner.contains("signingAppPath: plan.sim.physical ? appPackage?.path(physical: true) : nil"))
        let execute = try source("Sources/FTBridgeClient/BridgeProvisioner+ExecuteBridge.swift")
        XCTAssertTrue(execute.contains("appBundle: signingAppPath"))
        XCTAssertFalse(execute.contains("appBundle: preinstallAppPath"))
        XCTAssertTrue(try source("Sources/FTAndroid/ProfileWorkerFactory.swift")
            .contains("appPackage: iosApp.map(ProvisionAppPackage.init)"))
        XCTAssertTrue(try source("Sources/fleetest-mcp/MCPServer+Dispatch.swift")
            .contains("appPackage: iosApp.map(ProvisionAppPackage.init)"))
    }

    private func source(_ path: String) throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return try String(contentsOf: url.appendingPathComponent(path), encoding: .utf8)
    }
}
