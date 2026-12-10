@testable import fleetest
import FTCore
import XCTest

/// `api start-all-devices --restart-machine`(DR-307)の計画。**指定しない機械へ中継しない・同名の台を他の機械で起動し直さない**
final class StartAllRestartPlanTests: XCTestCase {
    func testRelaysOnlyToTheNamedRemoteMachines() {
        let plan = StartAllRestartPlan.decide(requested: ["M1Ultra"], remoteMachines: ["M1Max", "M1Ultra", "M1mini"])
        XCTAssertEqual(plan, .init(local: false, remote: ["M1Ultra"], unknown: []))
        XCTAssertEqual(StartAllRestartPlan.machineArgs(plan), ["M1Ultra": ["--restart-machine", "local"]])
    }

    func testLocalIsNamedLocal() {
        let plan = StartAllRestartPlan.decide(requested: ["local", "M1Max"], remoteMachines: ["M1Max"])
        XCTAssertEqual(plan, .init(local: true, remote: ["M1Max"], unknown: []))
    }

    /// 子(`--device-machine local`)は remoteMachines が [] = 入れ子で中継しない
    func testChildRestartsItselfWithoutRelaying() {
        XCTAssertEqual(StartAllRestartPlan.decide(requested: ["local"], remoteMachines: []),
                       .init(local: true, remote: [], unknown: []))
    }

    func testMachinesWithoutDevicesInTheProfileAreReportedNotRelayed() {
        XCTAssertEqual(StartAllRestartPlan.decide(requested: ["M4Max"], remoteMachines: ["M1Max"]),
                       .init(local: false, remote: [], unknown: ["M4Max"]))
    }

    func testRestartRosterDropsPhysicalDevices() {
        let roster = DeviceRoster(
            ios: DeviceRosterList(devices: [DeviceSpec(name: "sim", kind: .virtual, udid: "U1"),
                                            DeviceSpec(name: "phone", kind: .physical, udid: "U2")]),
            android: DeviceRosterList(devices: [DeviceSpec(name: "emu", kind: .virtual, avd: "A1")]))
        let kept = StartAllRestartPlan.restartRoster(roster) { _, _ in true }
        XCTAssertEqual(kept.roster.ios?.devices?.map(\.name), ["sim"])
        XCTAssertEqual(kept.roster.android?.devices?.map(\.name), ["emu"])
        XCTAssertEqual(kept.notRunning, [])
    }

    /// 止まっている台は残さない(起動し直しの項目は止めた後に無条件で起動するので、残すと止まっていた台を起こす)
    func testRestartRosterLeavesStoppedDevicesAlone() {
        let roster = DeviceRoster(
            ios: DeviceRosterList(devices: [DeviceSpec(name: "up", kind: .virtual, udid: "U1"),
                                            DeviceSpec(name: "down", kind: .virtual, udid: "U2")]),
            android: DeviceRosterList(devices: [DeviceSpec(name: "emu-down", kind: .virtual, avd: "A1")]))
        let kept = StartAllRestartPlan.restartRoster(roster) { spec, _ in spec.name == "up" }
        XCTAssertEqual(kept.roster.ios?.devices?.map(\.name), ["up"])
        XCTAssertNil(kept.roster.android)
        XCTAssertEqual(kept.notRunning, ["down", "emu-down"])
    }

    /// 子の argv: 指定した機械にだけ足した引数が末尾に付く
    func testChildArgsCarryTheMachineArgsAtTheEnd() {
        XCTAssertEqual(
            RemoteDeviceFanout.childArgs(subcommand: "start-all-devices", machine: "M1Ultra", project: "P",
                                         profile: "android", extraArgs: ["--restart-machine", "local"]),
            ["remote", "exec", "M1Ultra", "--", "api", "start-all-devices", "--project", "P", "--profile", "android",
             "--device-machine", "local", "--restart-machine", "local"])
    }
}
