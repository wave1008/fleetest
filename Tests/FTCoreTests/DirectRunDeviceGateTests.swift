// 直指定の経路(--serial/--port の逐次・api run の runDirect)の台の条件(DR-237)。外れると確定した条件は対象外・読めない条件だけなら走らせる。
import XCTest
@testable import FTCore

final class DirectRunDeviceGateTests: XCTestCase {
    private let iosOnly = DeviceRequirementSet(required: [.os("iOS *")])

    func testIOSOnlyDeclarationExcludesAnAndroidDeviceAsNotApplicable() {
        let v = DirectRunDeviceGate.verdict(iosOnly, connection: DriverConnection(platform: "android", serial: "emulator-5554"),
                                            label: "android:emulator-5554")
        guard case .notApplicable(let reason) = v else { return XCTFail("\(v)") }
        XCTAssertTrue(reason.hasPrefix("not applicable: no matching device for required: .os(\"iOS *\")"), reason)
    }

    func testNoDeclarationAlwaysRuns() {
        let c = DriverConnection(platform: "android", serial: "x")
        XCTAssertEqual(DirectRunDeviceGate.verdict(nil, connection: c, label: "a"), .run)
        XCTAssertEqual(DirectRunDeviceGate.verdict(DeviceRequirementSet(), connection: c, label: "a"), .run)
    }

    /// 名指しの台で読めない性質(model 等)は、外しも赤にもせず走らせる(これまで走っていた組を赤にしない)
    func testUnreadableTraitRunsUncheckedNotFailedOrExcluded() {
        let v = DirectRunDeviceGate.verdict(DeviceRequirementSet(required: [.model("Pixel*")]),
                                            connection: DriverConnection(platform: "android", serial: "x"), label: "a")
        guard case .unchecked = v else { return XCTFail("\(v)") }
    }

    func testPhysicalnessComesFromTheConnection() {
        XCTAssertFalse(DirectRunDeviceGate.traits(for: DriverConnection(platform: "android", serial: "emulator-5554")).physical)
        XCTAssertTrue(DirectRunDeviceGate.traits(for: DriverConnection(platform: "android", serial: "14141JEC")).physical)
        XCTAssertTrue(DirectRunDeviceGate.traits(for: DriverConnection(platform: "ios", physical: true)).physical)
        let phys = DeviceRequirementSet(required: [.physical])
        XCTAssertEqual(DirectRunDeviceGate.verdict(phys, connection: DriverConnection(platform: "android", serial: "14141JEC"), label: "a"), .run)
        guard case .notApplicable = DirectRunDeviceGate.verdict(phys, connection: DriverConnection(platform: "android", serial: "emulator-5554"), label: "a")
        else { return XCTFail() }
    }

    /// 外れると確定した条件が1つでもあれば、他の条件が読めなくても対象外(読めないを先に返す fit に引きずられない)
    func testAnUnfitConditionWinsOverAnUnreadableOne() {
        let set = DeviceRequirementSet(required: [.physical], excluded: [.model("iPad*")])
        let sim = DriverConnection(platform: "ios", udid: "SIM-1", physical: false)
        guard case .notApplicable(let reason) = DirectRunDeviceGate.verdict(set, connection: sim, label: "ios")
        else { return XCTFail() }
        XCTAssertTrue(reason.contains(".physical"), reason)
        XCTAssertFalse(reason.contains("iPad"), reason)
        let other = DeviceRequirementSet(required: [.os("iOS *"), .model("iPhone*")])
        guard case .notApplicable = DirectRunDeviceGate.verdict(other, connection: DriverConnection(platform: "android", serial: "emulator-5554"), label: "a")
        else { return XCTFail() }
    }

    /// iOS の --port で実機の記録も Simulator の UDID も無いときは、実機かどうかを確かめずに走らせる(Simulator と決めつけて外さない)
    func testIOSPortWithoutAnyUDIDLeavesPhysicalnessUnchecked() {
        let phys = DeviceRequirementSet(required: [.physical])
        guard case .unchecked(let reason) = DirectRunDeviceGate.verdict(phys, connection: DriverConnection(platform: "ios", physical: false), label: "ios")
        else { return XCTFail() }
        XCTAssertTrue(reason.contains("physical"), reason)
        guard case .notApplicable = DirectRunDeviceGate.verdict(phys, connection: DriverConnection(platform: "ios", udid: "SIM-1", physical: false), label: "ios")
        else { return XCTFail() }
    }

    /// `.os("iOS *")` は OS の版が読めなくても iOS の台に合う(毎回 ⚠️ を出さない)
    func testWildcardOSMatchesWithoutTheVersion() {
        XCTAssertEqual(DirectRunDeviceGate.verdict(iosOnly, connection: DriverConnection(platform: "ios", udid: "SIM-1", physical: false), label: "ios"), .run)
        guard case .unchecked = DirectRunDeviceGate.verdict(DeviceRequirementSet(required: [.os("iOS 27*")]),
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
