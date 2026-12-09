import XCTest
import FTCore
@testable import FTBridgeClient

final class SimulatorServiceSettingsTests: XCTestCase {
    func testParseDisabled() {
        let out = """
        disabled services = {
        \t\t"com.apple.newsd" => disabled
        \t\t"com.apple.PosterBoard" => enabled
        \t\t"com.example.other" => disabled
        }
        """
        XCTAssertEqual(SimulatorServiceSettings.parseDisabled(out), ["com.apple.newsd", "com.example.other"])
        XCTAssertEqual(SimulatorServiceSettings.parseDisabled(""), [])
    }

    func testPlanBothDirectionsAndOutsideAllowlistUntouched() {
        let allow: Set<String> = ["a", "b", "c"]
        let p = SimulatorServiceSettings.plan(currentDisabled: ["b", "outside"], desired: ["a", "b", "outside2"],
                                              allowlist: allow)
        XCTAssertEqual(p.toDisable, ["a"])
        XCTAssertEqual(p.toEnable, [])
        let q = SimulatorServiceSettings.plan(currentDisabled: ["a", "b", "outside"], desired: [], allowlist: allow)
        XCTAssertEqual(q.toDisable, [])
        XCTAssertEqual(q.toEnable, ["a", "b"])
    }

    private final class Recorder: @unchecked Sendable {
        let lock = NSLock()
        var commands: [[String]] = []
        var logs: [String] = []
        var shutdowns = 0
        var boots = 0
        func add(_ c: [String]) { lock.lock(); commands.append(c); lock.unlock() }
    }

    /// `afterBootOutput` = 起動し直した後の読み直しが返す出力(nil = 読めない)。既定は「全部望みどおり」を呼び手が渡す
    private func io(_ rec: Recorder, disabledOutput: String?, shutdown: SimulatorShutdownObservation = .stopped,
                    afterBootOutput: String? = nil)
        -> SimulatorServiceSettings.IO {
        SimulatorServiceSettings.IO(
            run: { args in
                rec.add(args)
                if args.contains("print-disabled") {
                    let output = rec.boots > 0 ? afterBootOutput : disabledOutput
                    return output.map { Shell.Result(status: 0, output: $0) }
                        ?? Shell.Result(status: 1, output: "")
                }
                return Shell.Result(status: 0, output: "")
            },
            shutdown: { rec.lock.lock(); rec.shutdowns += 1; rec.lock.unlock(); return shutdown },
            boot: { rec.lock.lock(); rec.boots += 1; rec.lock.unlock() })
    }

    private var allDisabledOutput: String {
        SimulatorServiceAllowlist.labels.map { "\t\t\"\($0)\" => disabled" }.joined(separator: "\n")
    }

    func testNoChangeIsSilentAndDoesNotReboot() {
        let rec = Recorder()
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: false,
                                       desired: SimulatorServiceAllowlist.labels,
                                       io: io(rec, disabledOutput: allDisabledOutput), log: { rec.logs.append($0) })
        XCTAssertEqual(rec.commands.count, 1)
        XCTAssertTrue(rec.logs.isEmpty)
        XCTAssertEqual(rec.shutdowns + rec.boots, 0)
    }

    func testChangeOnAlreadyBootedSimulatorDoesNotRebootAndSaysNextBoot() {
        let rec = Recorder()
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: true,
                                       desired: SimulatorServiceAllowlist.labels,
                                       io: io(rec, disabledOutput: ""), log: { rec.logs.append($0) })
        XCTAssertEqual(rec.commands.count, 1 + SimulatorServiceAllowlist.labels.count)
        XCTAssertTrue(rec.commands.dropFirst().allSatisfy { $0.contains("disable") })
        XCTAssertEqual(rec.shutdowns + rec.boots, 0)
        XCTAssertEqual(rec.logs.count, 1)
        XCTAssertTrue(rec.logs[0].contains("next boot"), rec.logs[0])
    }

    func testChangeOnJustBootedSimulatorRebootsThroughTheBootEntry() {
        let rec = Recorder()
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: false, desired: [],
                                       io: io(rec, disabledOutput: allDisabledOutput, afterBootOutput: ""),
                                       log: { rec.logs.append($0) })
        XCTAssertTrue(rec.commands.dropFirst().dropLast().allSatisfy { $0.contains("enable") })
        XCTAssertEqual(rec.commands.last, SimulatorServiceSettings.readCommand("U"))
        XCTAssertEqual(rec.shutdowns, 1)
        XCTAssertEqual(rec.boots, 1)
        XCTAssertEqual(rec.logs.count, 1)
        XCTAssertTrue(rec.logs[0].contains("rebooted the simulator to apply them"), rec.logs[0])
    }

    /// 起動し直した後に読み直し、効いていない変更は名前付きで言う(書き直さない = 次の供給が書く)
    func testChangesMissingAfterRebootAreNamed() {
        let rec = Recorder()
        let stillDisabled = "\t\t\"com.apple.newsd\" => disabled"
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: false, desired: [],
                                       io: io(rec, disabledOutput: allDisabledOutput, afterBootOutput: stillDisabled),
                                       log: { rec.logs.append($0) })
        XCTAssertEqual(rec.boots, 1)
        XCTAssertEqual(rec.logs.count, 1)
        XCTAssertTrue(rec.logs[0].contains("1 of \(SimulatorServiceAllowlist.labels.count) change(s) were not in effect"),
                      rec.logs[0])
        XCTAssertTrue(rec.logs[0].contains("com.apple.newsd"), rec.logs[0])

        let rec2 = Recorder()
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: false, desired: [],
                                       io: io(rec2, disabledOutput: allDisabledOutput, afterBootOutput: nil),
                                       log: { rec2.logs.append($0) })
        XCTAssertEqual(rec2.logs.count, 1)
        XCTAssertTrue(rec2.logs[0].contains("could not read them back"), rec2.logs[0])
    }

    func testNotStoppedSkipsBootAndReadFailureIsOneLine() {
        let rec = Recorder()
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: false, desired: [],
                                       io: io(rec, disabledOutput: allDisabledOutput, shutdown: .stillBooted),
                                       log: { rec.logs.append($0) })
        XCTAssertEqual(rec.boots, 0)
        XCTAssertEqual(rec.logs.count, 1)

        let rec2 = Recorder()
        SimulatorServiceSettings.apply(udid: "U", name: "n", wasBooted: false, desired: [],
                                       io: io(rec2, disabledOutput: nil), log: { rec2.logs.append($0) })
        XCTAssertEqual(rec2.logs.count, 1)
        XCTAssertEqual(rec2.commands.count, 1)
    }

    /// 既定の本数はリテラルで固定する(23 × 台数の simctl を一度に撃たない砦。DR-299)
    func testSpawnWidthIsPinned() {
        XCTAssertEqual(SimulatorServiceSettings.spawnWidth, 4)
    }

    /// 起こし直しの前に他のプロセス(MCP・別の run)の印を見る(供給を通る他の起動し直しと同じ門。緑の run では通らないのでソースで固定)
    func testRebootIsGatedByForeignLease() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/BridgeProvisioner.swift"),
                                encoding: .utf8)
        let body = try XCTUnwrap(source.components(separatedBy: "func applySimulatorServices(").dropFirst().first)
            .components(separatedBy: "\n    }\n").first ?? ""
        XCTAssertTrue(body.contains("RunnerAccessibilityHealth.hasForeignLease(udid: sim.udid"), "印を見ていない")
        XCTAssertTrue(body.contains("wasBooted: sim.booted || !mayReboot || foreign"), "印があっても起こし直す")
    }
}
