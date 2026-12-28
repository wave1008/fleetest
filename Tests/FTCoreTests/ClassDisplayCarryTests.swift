import XCTest
@testable import FTCore

final class ClassDisplayCarryTests: XCTestCase {

    /// 端末の代わり。設定は状態へ反映し、呼ばれた設定を控える
    private final class FakeDisplay: DisplaySettingsTransport, @unchecked Sendable {
        var observation = DisplayObservation(appearance: "light", textSize: "default")
        var applied: [DisplayChange] = []
        func read(budget: DisplayCommandBudget) -> DisplayReadResult {
            DisplayReadResult(observation: observation, failure: nil, paused: false)
        }
        func apply(_ change: DisplayChange, budget: DisplayCommandBudget) -> DisplayApplyResult {
            applied.append(change)
            if let value = change.appearance { observation.appearance = value.rawValue }
            if let value = change.textSize { observation.textSize = value.rawValue }
            return DisplayApplyResult(failedKeys: [], failure: nil)
        }
    }

    private let dark = DisplayExpectation(appearance: .dark, textSize: nil)

    private func info(_ id: String, _ placement: ClassPlacement?) -> ScenarioInfo {
        ScenarioInfo(id: id, title: "t", platform: nil, deleted: false, placement: placement)
    }

    /// 1本ぶん: ScenarioHost.run が通る順(別の鍵の控えを解く → 引き取る → 開始 → 終了)
    private func runScenario(_ session: RunDeviceSession, _ fake: FakeDisplay, key: String?, passed: Bool = true,
                             platform: String = "android", deviceID: String = "dev", keptOrientation: Bool = false) {
        _ = ScenarioHost.releaseDisplayCarry(deviceSession: session, unlessKey: key)
        let inherited = session.displayCarry.value
        session.displayCarry.value = nil
        let started = DisplaySettingsEngine.start(expected: dark, transport: fake, lane: session.displaySettings)
        _ = ScenarioHost.finishDisplay(
            DisplayScenarioEnd(expected: dark, transport: fake, platform: platform, deviceID: deviceID,
                               started: started, inherited: inherited, orientationKeptByChild: keptOrientation),
            holdKey: passed ? key : nil, deviceSession: session)
    }

    /// 向きを持ち越さない経路の警告: 向きの指定があり、同じ順序付きクラス × バリアントのテストが2本以上のときだけ
    func testOrientationLossIsSaidOnlyForTwoTestsOfTheSameOrderedClass() {
        let one = info("A.one", .inOrder), two = info("A.two", .inOrder), other = info("B.one", .inOrder), free = info("A.three", nil)
        func loses(_ units: [(ScenarioInfo, String?)], set: Bool = true) -> Bool {
            ClassCarryRequest.losesOrientationBetweenTests(units.map { (info: $0.0, variant: $0.1) }, orientationSet: set)
        }
        XCTAssertTrue(loses([(one, nil), (two, nil)]))
        XCTAssertFalse(loses([(one, nil), (two, nil)], set: false), "向きの指定なし")
        XCTAssertFalse(loses([(one, nil), (other, nil)]), "別のクラス")
        XCTAssertFalse(loses([(one, "land"), (two, "dark")]), "別のバリアント")
        XCTAssertFalse(loses([(one, nil), (free, nil)]))
    }

    func testOnlyRunInOrderClassesCarry() {
        XCTAssertNotNil(ClassCarryRequest(info: info("A.one", .inOrder), variant: "dark", holdsOrientation: true))
        XCTAssertNil(ClassCarryRequest(info: info("A.one", .singleDevice), variant: "dark", holdsOrientation: true))
        XCTAssertNil(ClassCarryRequest(info: info("A.one", nil), variant: nil, holdsOrientation: true))
        XCTAssertEqual(ClassCarryRequest.key(info: info("A.one", .inOrder), variant: "v"),
                       ClassCarryRequest.key(info: info("A.two", .inOrder), variant: "v"))
        XCTAssertNotEqual(ClassCarryRequest.key(info: info("A.one", .inOrder), variant: "v"),
                          ClassCarryRequest.key(info: info("A.one", .inOrder), variant: "w"))
        XCTAssertNotEqual(ClassCarryRequest.key(info: info("A.one", .inOrder), variant: "v"),
                          ClassCarryRequest.key(info: info("B.one", .inOrder), variant: "v"))
    }

    func testSettingsStayBetweenTestsOfTheSameGroupAndReturnOnRelease() {
        let session = RunDeviceSession()
        let fake = FakeDisplay()
        runScenario(session, fake, key: "A")
        runScenario(session, fake, key: "A")
        XCTAssertEqual(fake.applied, [DisplayChange(appearance: .dark)], "2本目の前後で掛け直さない")
        XCTAssertNotNil(ScenarioHost.releaseDisplayCarry(deviceSession: session))
        XCTAssertEqual(fake.observation.appearance, "light")
        XCTAssertNil(ScenarioHost.releaseDisplayCarry(deviceSession: session))
    }

    func testAnotherClassAFailureAndAPlainScenarioRestore() {
        for (next, passed) in [("B", true), (nil, true), ("A", false)] as [(String?, Bool)] {
            let session = RunDeviceSession()
            let fake = FakeDisplay()
            runScenario(session, fake, key: "A")
            fake.applied = []
            runScenario(session, fake, key: next, passed: passed)
            if next == "A" {
                XCTAssertNil(session.displayCarry.value, "失敗したら控えない")
                XCTAssertEqual(fake.observation.appearance, "light")
            } else {
                XCTAssertEqual(fake.applied.first, DisplayChange(appearance: .light), "別のまとまりの前に戻す")
            }
        }
    }

    func testHeldOnlyWhenTheScenarioPassedToTheEnd() {
        let request = ClassCarryRequest(info: info("A.one", .inOrder), variant: nil, holdsOrientation: false)
        func holds(_ request: ClassCarryRequest?, passed: Bool? = true, timedOut: Bool = false,
                   notApplicable: Bool = false, interrupted: Bool = false) -> Bool {
            ScenarioHost.holdsDisplayCarry(request: request, passed: passed, timedOut: timedOut,
                                           notApplicable: notApplicable, interrupted: interrupted)
        }
        XCTAssertTrue(holds(request))
        XCTAssertFalse(holds(nil))
        XCTAssertFalse(holds(request, passed: false))
        XCTAssertFalse(holds(request, passed: nil))
        XCTAssertFalse(holds(request, timedOut: true))
        XCTAssertFalse(holds(request, notApplicable: true))
        XCTAssertFalse(holds(request, interrupted: true))
    }

    func testHeldOrientationIsRequestedOnReleaseAndNotBefore() {
        let serial = "carry-\(UUID().uuidString)"
        let udid = "carry-\(UUID().uuidString)"
        for (platform, id) in [("android", serial), ("ios", udid)] {
            let session = RunDeviceSession()
            let fake = FakeDisplay()
            runScenario(session, fake, key: "A", platform: platform, deviceID: id, keptOrientation: true)
            runScenario(session, fake, key: "A", platform: platform, deviceID: id)
            XCTAssertFalse(platform == "android" ? AndroidRotationRestoreRequests.shared.take(serial: id)
                           : OrientationRestoreRequests.shared.take(udid: id))
            _ = ScenarioHost.releaseDisplayCarry(deviceSession: session)
            XCTAssertTrue(platform == "android" ? AndroidRotationRestoreRequests.shared.take(serial: id)
                          : OrientationRestoreRequests.shared.take(udid: id))
        }
    }

    func testNoOrientationRequestWhenNothingWasKept() {
        let id = "carry-\(UUID().uuidString)"
        let session = RunDeviceSession()
        runScenario(session, FakeDisplay(), key: "A", deviceID: id)
        _ = ScenarioHost.releaseDisplayCarry(deviceSession: session)
        XCTAssertFalse(AndroidRotationRestoreRequests.shared.take(serial: id))
    }
}
