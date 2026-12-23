import XCTest
import FTCore
@testable import FTAndroid

/// sleep/wake は端末の申告で届いたと確かめる・消灯は凍結と言わない(端末は偽物。実デバイスは触らない)
final class ScreenOffRecoveryTests: XCTestCase {

    private final class Device: @unchecked Sendable {
        let lock = NSLock()
        var awake = true
        var readable = true
        var grpcSleepWorks = true
        var grpcWakeWorks = true
        var adbWorks = true
        var sent: [String] = []
        func sync<T>(_ body: () -> T) -> T { lock.withLock(body) }

        var ports: AndroidHealthProbe.DisplayCyclePorts {
            .init(
                awake: { self.sync { self.readable ? self.awake : nil } },
                grpcSleep: { self.sync { self.sent.append("grpc-sleep"); if self.grpcSleepWorks { self.awake = false } }; return true },
                grpcWake: { self.sync { self.sent.append("grpc-wake"); if self.grpcWakeWorks { self.awake = true } }; return true },
                adbKey: { key in
                    self.sync {
                        self.sent.append(key)
                        if self.adbWorks { self.awake = key == "KEYCODE_WAKEUP" }
                    }
                },
                pause: { _ in })
        }
    }

    private func cycle(_ device: Device) async -> Bool {
        await AndroidHealthProbe.cycleDisplay(dwellNs: 1, ports: device.ports)
    }

    func testDeliveredGrpcKeysAreConfirmedWithoutAdb() async {
        let device = Device()
        let confirmed = await cycle(device)
        XCTAssertTrue(confirmed)
        XCTAssertEqual(device.sent, ["grpc-sleep", "grpc-wake"])
    }

    /// RPC は成功するのにキーが届かない形 = adb へ落ちる
    func testSilentlyDroppedGrpcKeysFallBackToAdb() async {
        let device = Device(); device.grpcSleepWorks = false; device.grpcWakeWorks = false
        let confirmed = await cycle(device)
        XCTAssertTrue(confirmed)
        XCTAssertEqual(device.sent, ["grpc-sleep", "KEYCODE_SLEEP", "KEYCODE_WAKEUP"])
    }

    func testGrpcWakeThatDoesNotLandIsFinishedByAdb() async {
        let device = Device(); device.grpcWakeWorks = false
        let confirmed = await cycle(device)
        XCTAssertTrue(confirmed)
        XCTAssertTrue(device.awake)
    }

    func testNothingLandingIsNotConfirmed() async {
        let device = Device(); device.grpcSleepWorks = false; device.adbWorks = false
        let confirmed = await cycle(device)
        XCTAssertFalse(confirmed)
    }

    func testUnreadableStateIsNotConfirmedAndTheScreenIsNotLeftOff() async {
        let device = Device(); device.readable = false
        let confirmed = await cycle(device)
        XCTAssertFalse(confirmed)
        XCTAssertTrue(device.awake)
        XCTAssertEqual(device.sent, ["grpc-sleep", "grpc-wake"], "申告が読めなければ adb には撃たない")
    }

    /// 一度読めなかったら以後は聞かない(固まった adb の締切が重ならない)
    func testAwakeIsNotAskedAgainAfterItFailedOnce() async {
        let asked = LockedValue(0)
        var ports = Device().ports
        ports.awake = { asked.withLock { $0 += 1 }; return nil }
        let latched = AndroidHealthProbe.latchingSilentAdb(ports)
        _ = await AndroidHealthProbe.cycleDisplay(dwellNs: 1, ports: latched)
        _ = await AndroidHealthProbe.cycleDisplay(dwellNs: 1, ports: latched)
        XCTAssertEqual(asked.withLock { $0 }, 1)
    }

    /// 最初から消えていた回は点けるが、消灯が届いたとは言えない
    func testStartingAsleepWakesButIsNotConfirmed() async {
        let device = Device(); device.awake = false; device.grpcSleepWorks = false; device.grpcWakeWorks = false
        let confirmed = await cycle(device)
        XCTAssertFalse(confirmed)
        XCTAssertTrue(device.awake)
    }

    // MARK: - 消灯と凍結

    private func frozen(awake: [Bool?], stillBlank: Bool) async -> (frozen: Bool, wakes: Int) {
        let answers = LockedValue(awake)
        let wakes = LockedValue(0)
        let result = await AndroidHealthProbe.frozenAfterWakingIfAsleep(
            reportedAwake: { answers.withLock { $0.isEmpty ? nil : $0.removeFirst() } },
            wake: { wakes.withLock { $0 += 1 } },
            stillBlank: { stillBlank })
        return (result, wakes.withLock { $0 })
    }

    func testAnAwakeOrUnreadableUniformScreenStaysFrozen() async {
        for answer in [true, nil] as [Bool?] {
            let outcome = await frozen(awake: [answer], stillBlank: false)
            XCTAssertTrue(outcome.frozen)
            XCTAssertEqual(outcome.wakes, 0)
        }
    }

    func testASleepingScreenThatDrawsAfterWakingIsNotFrozen() async {
        let outcome = await frozen(awake: [false, true], stillBlank: false)
        XCTAssertFalse(outcome.frozen)
        XCTAssertEqual(outcome.wakes, 1)
    }

    func testStillBlankAfterWakingIsFrozen() async {
        let outcome = await frozen(awake: [false, true], stillBlank: true)
        XCTAssertTrue(outcome.frozen)
    }

    func testADeviceThatStaysAsleepIsNotCalledFrozen() async {
        let outcome = await frozen(awake: [false, false], stillBlank: true)
        XCTAssertFalse(outcome.frozen)
    }

    // MARK: - 回復の記録

    private func repairKind(confirmed: Bool) async -> ScreenRepair {
        await DisplayFreezeWatch.repairEmulator(
            serial: "emulator-0", label: "lane", stillFrozen: { false }, sleepWakeMeasurable: true, locale: "ja_JP",
            sleepWake: { _ in .init(drawing: true, sleepWakeConfirmed: confirmed) }, log: { _ in })
    }

    func testSleepWakeIsRecordedOnlyWhenDeliveryWasConfirmed() async {
        let confirmed = await repairKind(confirmed: true)
        let unconfirmed = await repairKind(confirmed: false)
        XCTAssertEqual(confirmed, .fired(.displaySleepWake))
        XCTAssertEqual(unconfirmed, .drawingByUnconfirmedMeans)
    }

    /// 本番の 3 経路(実行中の事後判定・run の前の点検・境目の確認)が消灯の確かめを通る
    func testEveryEmulatorFreezeJudgementChecksForSleepFirst() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTAndroid")
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
        }
        XCTAssertTrue(try source("AndroidHealthProbe.swift")
            .contains("guard await blankIsFrozen(serial: serial, log: log) else { return false }"))
        XCTAssertTrue(try source("ProfileWorkerFactory.swift")
            .contains("guard await AndroidHealthProbe.blankIsFrozen(serial: serial"))
        XCTAssertTrue(try source("AndroidHealthProbe.swift")
            .contains("latchingSilentAdb(displayCyclePorts(serial: serial))"))
        XCTAssertTrue(try source("DisplayFreezeWatch.swift")
            .contains("await productionWakeIfAsleep(worker, log: log)"))
    }
}
