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

    /// 失敗の文は、次のシナリオが無い回(最後のシナリオ)でも偽にならない言い方(run の終わりにもう1回撃つ)
    func testRetryWordingDoesNotPromiseANextScenario() async {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "U")
        let first = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests) { throw Boom() }
        XCTAssertTrue(first?.contains("or when the run ends") == true, first ?? "nil")
    }

    /// run の終わり: 残った要求があれば1回戻す。要求が無ければ撃たない。失敗しても要求は戻さない(次が無い)
    func testRunEndRestoreRotatesOnlyWhenRequested() async {
        let requests = OrientationRestoreRequests()
        let none = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests) { XCTFail("要求が無い") }
        XCTAssertNil(none)
        requests.request(udid: "U")
        var calls = 0
        let done = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests) { calls += 1 }
        XCTAssertEqual(done, OrientationRestoreRequests.restoredAtRunEndMessage(label: "L"))
        XCTAssertEqual(calls, 1)
        XCTAssertFalse(requests.take(udid: "U"))
    }

    func testRunEndFailureSaysSoAndDoesNotRequeue() async {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "U")
        let failed = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests) {
            throw DriverError.badResponse(status: 422, body: "app is not in the foreground")
        }
        XCTAssertTrue(failed?.contains("at the end of the run failed") == true, failed ?? "nil")
        XCTAssertTrue(failed?.contains("422") == true, failed ?? "nil")
        XCTAssertFalse(failed?.contains("will try again") == true)
        XCTAssertFalse(requests.take(udid: "U"), "次が無いので要求を戻さない")
    }

    /// 接続断の文に「ランナーが止まったらしい」の帰属を付けない(復元は前面がアプリでなくなった後に撃つ)
    func testConnectionRefusedReasonDropsTheRunnerStoppedGuess() {
        let error = DriverError.bridgeConnectionRefused(
            context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "port 8124")
        XCTAssertTrue(ErrorText.user(error).contains("most likely stopped"), "前提: 通常の文には帰属が入る")
        let reason = OrientationRestoreRequests.reason(for: error)
        XCTAssertFalse(reason.contains("most likely stopped"), reason)
        XCTAssertTrue(reason.contains("port 8124"), reason)
        let rejected = OrientationRestoreRequests.reason(for: DriverError.badResponse(status: 422, body: "not in the foreground"))
        XCTAssertTrue(rejected.contains("422") && rejected.contains("not in the foreground"), rejected)
    }

    /// 配線: ワーカーがレーンを離れる所(片付けの前)で呼び、2つの production の経路が注入する
    func testRunEndRestoreIsWired() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func text(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let orchestrator = try text("Sources/FTCore/RunOrchestrator.swift")
        let call = try XCTUnwrap(orchestrator.range(of: "await restoreOrientationAtRunEnd?(worker)"))
        let tearDown = try XCTUnwrap(orchestrator.range(of: "ScenarioHost.runDeviceTearDowns("))
        XCTAssertLessThan(call.lowerBound, tearDown.lowerBound)
        for path in ["Sources/fleetest/ProfileRunOrchestrator.swift", "Sources/fleetest/Fleetest.swift"] {
            XCTAssertTrue(try text(path).contains("ProfileWorkerFactory.restoreOrientationAtRunEnd(worker: worker)"), path)
        }
    }
}
