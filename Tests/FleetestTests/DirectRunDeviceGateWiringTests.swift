// 台の条件(@RequiresDevice / @ExcludesDevice)は RunOrchestrator を通らない2経路(runSequential・ApiRunCommand.runDirect)でも
// 同じ入口(DirectRunDeviceGate)を通す。破ると: その経路で宣言が黙って効かず、外れるはずの組が走って緑に数えられる。
import XCTest

final class DirectRunDeviceGateWiringTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/fleetest/\(name)"), encoding: .utf8)
    }

    func testSequentialInFleetestCallsTheGate() throws {
        XCTAssertTrue(try source("Fleetest.swift").contains("DirectRunDeviceGate.verdict("), "runSequential が入口を呼んでいない")
    }

    /// dry-run は外さない(全件を構文検査する。MCP の ft_dry_run と同じ)= 本番だけ照合する
    func testApiRunDirectCallsTheGateOnlyForTheRealRun() throws {
        let text = try source("ApiRunCommand.swift")
        XCTAssertTrue(text.contains("dryRun ? .run\n                : DirectRunDeviceGate.verdict("))
    }

    /// 両経路とも Android の実機かどうかは `DirectAndroidPhysical.of`(→ `AndroidPhysicalness.resolve`)で決めて渡す。
    /// 破ると: TCP でつないだ Emulator を serial の形で実機と数え、`.physical` / `.virtual` が逆に効く
    func testBothPathsPassTheResolvedPhysicalness() throws {
        for file in ["Fleetest.swift", "ApiRunCommand.swift"] {
            XCTAssertTrue(try source(file).contains("androidPhysical: DirectAndroidPhysical.of(connection, requirements: "), file)
        }
        XCTAssertTrue(try source("DirectAndroidSerial.swift").contains("return AndroidPhysicalness.resolve(serial: serial)"))
    }

    /// 観測した性質もプロファイルの経路の関数(`DeviceTraitsObservation`)から両経路が渡す
    func testBothPathsPassObservedTraits() throws {
        for file in ["Fleetest.swift", "ApiRunCommand.swift"] {
            XCTAssertTrue(try source(file).contains("observed: DirectObservedTraits.of(connection, requirements: "), file)
        }
        let text = try source("DirectAndroidSerial.swift")
        XCTAssertTrue(text.contains("DeviceTraitsObservation.serialTraits(serial:"))
        XCTAssertTrue(text.contains("DeviceTraitsObservation.portTraits("))
    }

    /// 実機の接続では Simulator の名前引きと警告を出さない
    func testResolveUdidSkipsPhysicalConnections() throws {
        XCTAssertTrue(try source("Fleetest.swift").contains("guard !PortDirectIOSTarget(port: port).physical else { return nil }"))
    }

    func testRetryHeadingsComeFromTheSharedRenderer() throws {
        for file in ["Fleetest.swift", "ApiRunCommand.swift", "ProfileRunner.swift"] {
            let text = try source(file)
            XCTAssertTrue(text.contains("RetrySummaryLines.lines("), file)
            XCTAssertFalse(text.contains("Results discarded and requeued"), "\(file) が見出しを自前で組んでいる")
        }
    }
}
