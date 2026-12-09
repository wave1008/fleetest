// 直指定の経路(--serial/--port の逐次・api run の runDirect)の台の条件(DR-237)。外れると確定した条件は対象外・読めない条件だけなら走らせる。
import XCTest
@testable import FTCore

final class DirectRunDeviceGateTests: XCTestCase {
    private let iosOnly = DeviceRequirementSet(required: [.os("iOS *")])

    /// 呼び手(`DirectAndroidPhysical.of` → `AndroidPhysicalness.resolve`)の代わりに serial の形だけを渡す(TCP の申告は下の専用のテスト)
    private func shape(_ c: DriverConnection) -> Bool? {
        c.platform == "android" ? c.serial.flatMap(DevicePicker.androidPhysicalnessFromSerialShape) : nil
    }

    private func gate(_ r: DeviceRequirementSet?, connection: DriverConnection, label: String) -> DirectRunDeviceGate.Verdict {
        DirectRunDeviceGate.verdict(r, connection: connection, androidPhysical: shape(connection), label: label)
    }

    /// TCP の adb(`host:port`)は形から言えない。端末の申告が読めなければ確かめずに走らせ、Emulator と読めたら `.physical` を外す
    func testNetworkSerialFollowsTheDeviceAnswer() {
        let tcp = DriverConnection(platform: "android", serial: "127.0.0.1:5555")
        let phys = DeviceRequirementSet(required: [.physical])
        XCTAssertNil(shape(tcp))
        guard case .unchecked = DirectRunDeviceGate.verdict(phys, connection: tcp, androidPhysical: nil, label: "a") else { return XCTFail() }
        guard case .notApplicable = DirectRunDeviceGate.verdict(phys, connection: tcp, androidPhysical: false, label: "a") else { return XCTFail() }
        XCTAssertEqual(DirectRunDeviceGate.verdict(phys, connection: tcp, androidPhysical: true, label: "a"), .run)
    }

    func testIOSOnlyDeclarationExcludesAnAndroidDeviceAsNotApplicable() {
        let v = gate(iosOnly, connection: DriverConnection(platform: "android", serial: "emulator-5554"),
                                            label: "android:emulator-5554")
        guard case .notApplicable(let reason) = v else { return XCTFail("\(v)") }
        XCTAssertTrue(reason.hasPrefix("not applicable: no matching device for required: .os(\"iOS *\")"), reason)
    }

    func testNoDeclarationAlwaysRuns() {
        let c = DriverConnection(platform: "android", serial: "x")
        XCTAssertEqual(gate(nil, connection: c, label: "a"), .run)
        XCTAssertEqual(gate(DeviceRequirementSet(), connection: c, label: "a"), .run)
    }

    /// 名指しの台で読めない性質(model 等)は、外しも赤にもせず走らせる(これまで走っていた組を赤にしない)
    func testUnreadableTraitRunsUncheckedNotFailedOrExcluded() {
        let v = gate(DeviceRequirementSet(required: [.model("Pixel*")]),
                                            connection: DriverConnection(platform: "android", serial: "x"), label: "a")
        guard case .unchecked = v else { return XCTFail("\(v)") }
    }

    func testPhysicalnessComesFromTheConnection() {
        XCTAssertFalse(DirectRunDeviceGate.traits(for: DriverConnection(platform: "android", serial: "emulator-5554"), androidPhysical: shape(DriverConnection(platform: "android", serial: "emulator-5554"))).physical)
        XCTAssertTrue(DirectRunDeviceGate.traits(for: DriverConnection(platform: "android", serial: "14141JEC"), androidPhysical: shape(DriverConnection(platform: "android", serial: "14141JEC"))).physical)
        XCTAssertTrue(DirectRunDeviceGate.traits(for: DriverConnection(platform: "ios", physical: true), androidPhysical: shape(DriverConnection(platform: "ios", physical: true))).physical)
        let phys = DeviceRequirementSet(required: [.physical])
        XCTAssertEqual(gate(phys, connection: DriverConnection(platform: "android", serial: "14141JEC"), label: "a"), .run)
        guard case .notApplicable = gate(phys, connection: DriverConnection(platform: "android", serial: "emulator-5554"), label: "a")
        else { return XCTFail() }
    }

    /// 外れると確定した条件が1つでもあれば、他の条件が読めなくても対象外(読めないを先に返す fit に引きずられない)
    func testAnUnfitConditionWinsOverAnUnreadableOne() {
        let set = DeviceRequirementSet(required: [.physical], excluded: [.model("iPad*")])
        let sim = DriverConnection(platform: "ios", udid: "SIM-1", physical: false)
        guard case .notApplicable(let reason) = gate(set, connection: sim, label: "ios")
        else { return XCTFail() }
        XCTAssertTrue(reason.contains(".physical"), reason)
        XCTAssertFalse(reason.contains("iPad"), reason)
        let other = DeviceRequirementSet(required: [.os("iOS *"), .model("iPhone*")])
        guard case .notApplicable = gate(other, connection: DriverConnection(platform: "android", serial: "emulator-5554"), label: "a")
        else { return XCTFail() }
    }

    /// iOS の --port で実機の記録も Simulator の UDID も無いときは、実機かどうかを確かめずに走らせる(Simulator と決めつけて外さない)
    func testIOSPortWithoutAnyUDIDLeavesPhysicalnessUnchecked() {
        let phys = DeviceRequirementSet(required: [.physical])
        guard case .unchecked(let reason) = gate(phys, connection: DriverConnection(platform: "ios", physical: false), label: "ios")
        else { return XCTFail() }
        XCTAssertTrue(reason.contains("physical"), reason)
        guard case .notApplicable = gate(phys, connection: DriverConnection(platform: "ios", udid: "SIM-1", physical: false), label: "ios")
        else { return XCTFail() }
    }

    /// `.os("iOS *")` は OS の版が読めなくても iOS の台に合う(毎回 ⚠️ を出さない)
    func testWildcardOSMatchesWithoutTheVersion() {
        XCTAssertEqual(gate(iosOnly, connection: DriverConnection(platform: "ios", udid: "SIM-1", physical: false), label: "ios"), .run)
        guard case .unchecked = gate(DeviceRequirementSet(required: [.os("iOS 27*")]),
                                                           connection: DriverConnection(platform: "ios", udid: "SIM-1", physical: false), label: "ios")
        else { return XCTFail("版を縛るパターンは版が要る") }
    }
}

final class RetrySummaryLinesTests: XCTestCase {
    func testHeadingCountsOnlyRequeuedAndLimitHasItsOwnHeading() {
        let lines = RetrySummaryLines.lines(requeued: ["a"], retryLimitReached: ["b", "c"])
        XCTAssertEqual(lines, ["🔁 Results discarded and requeued (1):", "   - a",
                               "⛔ Retry limit reached, failed result kept (2):", "   - b", "   - c"])
    }

    func testEmptySectionsAreOmitted() {
        XCTAssertEqual(RetrySummaryLines.lines(requeued: [], retryLimitReached: []), [])
        XCTAssertEqual(RetrySummaryLines.lines(requeued: [], retryLimitReached: ["x"]),
                       ["⛔ Retry limit reached, failed result kept (1):", "   - x"])
    }
}
