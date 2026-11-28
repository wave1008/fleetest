// 向きを戻す回復の操作: 戻せなかったら要求を戻して再び試し、続けて上限回失敗したら諦める。アラートの片付けの後に戻す。

import XCTest
@testable import FTAndroid
@testable import FTCore

final class OrientationRestoreBeforeScenarioTests: XCTestCase {
    private struct Boom: Error {}

    func testFailureRequeuesThenGivesUpAfterTheLimit() async {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "U")
        var calls = 0
        let first = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests) { calls += 1; throw Boom() }
        XCTAssertTrue(first?.contains("will try again") == true, first ?? "nil")
        let second = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests) { calls += 1; throw Boom() }
        XCTAssertTrue(second?.contains("not trying again") == true, second ?? "nil")
        let third = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests) { calls += 1 }
        XCTAssertNil(third, "諦めた後は要求が無いので撃たない")
        XCTAssertEqual(calls, 2)
    }

    func testSuccessReportsRestoredAndNoRequestMeansNothing() async {
        let requests = OrientationRestoreRequests()
        let none = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests) { XCTFail("要求が無い") }
        XCTAssertNil(none)
        requests.request(udid: "U")
        let done = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests) {}
        XCTAssertEqual(done, OrientationRestoreRequests.restoredMessage(label: "L"))
    }

    /// 残ったアラートの片付けが先(アラートが前面にあると回転が断られる)
    func testAlertIsClearedBeforeOrientationIsRestored() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTAndroid/ProfileWorkerFactory.swift"), encoding: .utf8)
        let alert = try XCTUnwrap(source.range(of: "let alertNotice = await clearResidualSystemAlertOnly"))
        let orientation = try XCTUnwrap(source.range(of: "let orientationNotice = await restoreOrientationBeforeScenario"))
        XCTAssertLessThan(alert.lowerBound, orientation.lowerBound)
    }
}
