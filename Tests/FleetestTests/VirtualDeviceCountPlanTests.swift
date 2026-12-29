// `profile setup --auto-device --count N` の振り分け(再利用 / 新規 / 何もしない)と、
// create-device の同名拒否文。simctl / avdmanager は呼ばない純粋部分だけ。

import XCTest
import FTAndroid
@testable import fleetest
@testable import FTCore

final class VirtualDeviceCountPlanTests: XCTestCase {

    private let base = "Pixel 10(Android 16, API 36, APIs)"
    private func n(_ number: Int) -> String { "\(base)-\(number < 10 ? "0" : "")\(number)" }

    func testReusesMatchingDevicesFromLowestNumberThenCreates() {
        let plan = VirtualDeviceFactory.countPlan(
            base: base, existing: [n(3), n(1), n(2)], registered: [], total: 4,
            isReusable: { $0 != self.n(2) })
        XCTAssertEqual(plan.reuse, [n(1), n(3)])
        // -02 は中身が違うが名前は使用中 = 新規は -04 から
        XCTAssertEqual(plan.create, [n(4), n(5)])
        XCTAssertEqual(plan.shortfall, 0)
    }

    func testRegisteredDevicesAreCountedAndNotReusedAgain() {
        let plan = VirtualDeviceFactory.countPlan(
            base: base, existing: [n(1), n(2)], registered: [n(1)], total: 2, isReusable: { _ in true })
        XCTAssertEqual(plan.reuse, [n(2)])
        XCTAssertEqual(plan.create, [])
    }

    func testRegisteredUnrelatedDeviceStillCountsTowardTotal() {
        let plan = VirtualDeviceFactory.countPlan(
            base: base, existing: [n(1)], registered: ["Pixel 9 (physical)"], total: 2, isReusable: { _ in true })
        XCTAssertEqual(plan.reuse, [n(1)])
        XCTAssertTrue(plan.create.isEmpty)
    }

    func testNothingToAddWhenAlreadyAtOrAboveTotal() {
        for registered in [2, 3] {
            let plan = VirtualDeviceFactory.countPlan(
                base: base, existing: [n(1), n(2), n(3)], registered: (1...registered).map(n), total: 2,
                isReusable: { _ in true })
            XCTAssertTrue(plan.isSatisfied, "registered=\(registered)")
        }
    }

    func testCreatedNamesAvoidEveryExistingNameOnTheMachine() {
        let plan = VirtualDeviceFactory.countPlan(
            base: base, existing: [n(1), n(2), n(4)], registered: [], total: 3, isReusable: { _ in false })
        XCTAssertEqual(plan.create, [n(3), n(5), n(6)])
    }

    func testDuplicateNamesAreReusedOnce() {
        let plan = VirtualDeviceFactory.countPlan(
            base: base, existing: [n(1), n(1), n(1)], registered: [], total: 2, isReusable: { _ in true })
        XCTAssertEqual(plan.reuse, [n(1)])
        XCTAssertEqual(plan.create, [n(2)])
    }

    func testShortfallWhenSerialNumbersAreExhausted() {
        let all = (1...99).map(n)
        let plan = VirtualDeviceFactory.countPlan(
            base: base, existing: all, registered: [], total: 2, isReusable: { _ in false })
        XCTAssertEqual(plan.shortfall, 2)
        XCTAssertFalse(plan.isSatisfied)
    }

    // MARK: - 同名拒否

    func testSameNameRefusalIsNilWhenNothingExists() {
        XCTAssertNil(VirtualDeviceFactory.sameNameRefusal(platform: "ios", name: "x", existing: []))
    }

    func testSameNameRefusalNamesTheExistingDeviceAndTheWaysOut() throws {
        let ios = try XCTUnwrap(VirtualDeviceFactory.sameNameRefusal(
            platform: "ios", name: "iPhone 17(iOS 27.2)-02", existing: ["UDID AAA", "UDID BBB"]))
        XCTAssertTrue(ios.contains("UDID AAA") && ios.contains("UDID BBB"))
        XCTAssertTrue(ios.contains("--device-name") && ios.contains("--overwrite"))
        let android = try XCTUnwrap(VirtualDeviceFactory.sameNameRefusal(
            platform: "android", name: "P-02", existing: ["AVD id P_02"]))
        XCTAssertTrue(android.contains("AVD id P_02") && android.contains("--avd") && android.contains("--overwrite"))
    }

    // MARK: - AVD の上書き

    /// ASCII 以外を畳むと別の名前が同じ ID になる。消すのは名前が同じ AVD だけ
    func testOverwritePlanNeverTouchesAnAVDThatOnlySharesTheID() {
        let installed: [(id: String, displayName: String?)] = [("avd", "検証機"), ("avd_2", "本番機")]
        let plan = VirtualDeviceFactory.avdPlan(name: "本番機", installed: installed)
        XCTAssertEqual(plan.sameName, ["avd_2"])
        XCTAssertEqual(plan.avdID, "avd_2")

        // 名前が実行プロファイルにだけ残っている(実体が無い)形
        let absent = VirtualDeviceFactory.avdPlan(name: "予備機", installed: installed)
        XCTAssertEqual(absent.sameName, [])
        XCTAssertEqual(absent.avdID, "avd_3")
    }

    func testOverwritePlanTakesEverySameNameAVDAndReusesTheID() {
        let plan = VirtualDeviceFactory.avdPlan(
            name: "P-02", installed: [("P-02", nil), ("P-02_2", "P-02"), ("other", "Other")])
        XCTAssertEqual(plan.sameName, ["P-02", "P-02_2"])
        XCTAssertEqual(plan.avdID, "P-02")
        let fresh = VirtualDeviceFactory.avdPlan(name: "New", installed: [("other", "Other")])
        XCTAssertEqual(fresh.sameName, [])
        XCTAssertEqual(fresh.avdID, "New")
    }

    /// 後ろの1台が起動中でも、消し始める前に拒否する
    func testOverwriteIsRefusedWhenAnyOfTheAVDsIsRunning() throws {
        XCTAssertNil(VirtualDeviceFactory.overwriteRefusal(avdIDs: ["a", "b"], verdict: { _ in .notRunning }))
        let message = try XCTUnwrap(VirtualDeviceFactory.overwriteRefusal(
            avdIDs: ["a", "b"], verdict: { $0 == "b" ? .running(serial: "emulator-5554") : .notRunning }))
        XCTAssertTrue(message.contains("cannot overwrite b") && message.contains("create it again"), message)
        // 動いているか決められないときも消さない
        let unknown = try XCTUnwrap(VirtualDeviceFactory.overwriteRefusal(
            avdIDs: ["a", "b"], verdict: { $0 == "b" ? .unknown(reason: "adb down") : .notRunning }))
        XCTAssertTrue(unknown.contains("cannot overwrite b") && unknown.contains("adb down"), unknown)
    }

    func testLocalDeviceNamesByPlatform() throws {
        let object: [String: Any] = ["devices": [
            ["platform": "ios", "machine": "local", "name": "a"],
            ["platform": "android", "machine": "local", "name": "b"],
            ["platform": "ios", "machine": "Remote1", "name": "c"],
        ]]
        XCTAssertEqual(try RunProfileDeviceEditor.localDeviceNames(inRunProfileObject: object, platform: "ios"), ["a"])
    }

    /// `avdmanager delete avd` が固まっても create は待ち続けない
    func testDeletingAnExistingAVDHasATimeout() throws {
        XCTAssertEqual(VirtualDeviceFactory.avdManagerDeleteTimeoutSeconds, 60)
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/fleetest/VirtualDeviceFactory.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("timeout: avdManagerDeleteTimeoutSeconds)"))
    }
}
