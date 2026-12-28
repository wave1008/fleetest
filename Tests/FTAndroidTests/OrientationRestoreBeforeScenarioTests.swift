// 向きを戻す回復の操作: 戻せなかったら要求を戻して再び試し、続けて上限回失敗したら諦める。アラートの片付けの後に戻す。

import FTTestSupport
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
            try path == "Sources/FTCore/RunOrchestrator.swift"
                ? SplitSource.read(path, root: root)
                : String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let orchestrator = try text("Sources/FTCore/RunOrchestrator.swift")
        let call = try XCTUnwrap(orchestrator.range(of: "await restoreOrientationAtRunEnd?(worker)"))
        let tearDown = try XCTUnwrap(orchestrator.range(of: "ScenarioHost.runDeviceTearDowns("))
        XCTAssertLessThan(call.lowerBound, tearDown.lowerBound)
        // 利用者の中断でも撃つ(門に `stoppedByUser` を置くと、横向きの途中で止めた台が横向きのまま残る)
        let lineStart = orchestrator[..<call.lowerBound].lastIndex(of: "\n").map { orchestrator.index(after: $0) } ?? orchestrator.startIndex
        let lineEnd = orchestrator[call.upperBound...].firstIndex(of: "\n") ?? orchestrator.endIndex
        XCTAssertFalse(orchestrator[lineStart..<lineEnd].contains("stoppedByUser"), "中断の後も向きの戻しを撃つ")
        for path in ["Sources/fleetest/ProfileRunOrchestrator.swift", "Sources/fleetest/Fleetest.swift"] {
            XCTAssertTrue(try text(path).contains("ProfileWorkerFactory.restoreOrientationAtRunEnd(worker: worker)"), path)
        }
    }

    /// アプリの rotate が通っても、デバイスの向きも戻す(in-app ブリッジが受けた回はアプリの画面だけが縦に戻る)。2経路とも
    func testBothPathsAlsoTurnTheDeviceBack() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTAndroid/ProfileWorkerFactory.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "try await rotateAppAndDevice(worker.driver, device: client)").count - 1, 2)
        XCTAssertTrue(source.contains("""
                _ = try await app.rotate(to: .portrait)
                try await device?.setDeviceOrientation(.portrait)
        """))
    }

    // MARK: アプリが前面に無い台: 2つ目のデバイスの向きだけを戻す口

    func testBeforeScenarioDeviceRotateRescuesFailedRotate() async {
        let requests = OrientationRestoreRequests()
        XCTAssertTrue(requests.restoreFailed(udid: "U"), "前のシナリオで1回失敗した(要求が戻る)")
        var deviceCalls = 0
        let done = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests, rotate: { throw Boom() }, deviceRotate: { deviceCalls += 1 })
        XCTAssertEqual(done, OrientationRestoreRequests.restoredDeviceOrientationMessage(label: "L", atRunEnd: false))
        XCTAssertEqual(deviceCalls, 1)
        XCTAssertFalse(requests.take(udid: "U"), "要求は片付く")
        XCTAssertTrue(requests.restoreFailed(udid: "U"), "戻せたので連続の失敗の数は消える(消えなければ上限 2 に当たって諦める)")
    }

    func testRunEndDeviceRotateRescuesFailedRotate() async {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "U")
        var deviceCalls = 0
        let done = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests, rotate: { throw Boom() }, deviceRotate: { deviceCalls += 1 })
        XCTAssertEqual(done, OrientationRestoreRequests.restoredDeviceOrientationMessage(label: "L", atRunEnd: true))
        XCTAssertTrue(done?.contains("only the device's orientation was rotated back to portrait at the end of the run") == true, done ?? "nil")
        XCTAssertEqual(deviceCalls, 1)
        XCTAssertFalse(requests.take(udid: "U"))
    }

    func testBothRotatesFailingShowsBothReasons() async {
        let first = DriverError.badResponse(status: 422, body: "first-reason")
        let second = DriverError.badResponse(status: 422, body: "second-reason")
        let requests = OrientationRestoreRequests()
        requests.request(udid: "U")
        let runEnd = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests, rotate: { throw first }, deviceRotate: { throw second })
        XCTAssertTrue(runEnd?.contains("first-reason") == true && runEnd?.contains("second-reason") == true, runEnd ?? "nil")
        XCTAssertFalse(requests.take(udid: "U"), "run の終わりは要求を戻さない")
        requests.request(udid: "U")
        let before = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests, rotate: { throw first }, deviceRotate: { throw second })
        XCTAssertTrue(before?.contains("first-reason") == true && before?.contains("second-reason") == true, before ?? "nil")
        XCTAssertTrue(before?.contains("will try again") == true, before ?? "nil")
    }

    func testDeviceRotateIsNotFiredWhenFirstSucceedsOrIsNil() async {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "U")
        let a = await ProfileWorkerFactory.restoreOrientation(label: "L", udid: "U", requests: requests, rotate: {}, deviceRotate: { XCTFail("最初が成功") })
        XCTAssertEqual(a, OrientationRestoreRequests.restoredMessage(label: "L"))
        requests.request(udid: "U")
        let b = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests, rotate: {}, deviceRotate: { XCTFail("最初が成功") })
        XCTAssertEqual(b, OrientationRestoreRequests.restoredAtRunEndMessage(label: "L"))
        requests.request(udid: "U")
        let c = await ProfileWorkerFactory.restoreOrientationAtRunEnd(label: "L", udid: "U", requests: requests, rotate: { throw Boom() }, deviceRotate: nil)
        XCTAssertTrue(c?.contains("at the end of the run failed") == true && c?.contains("also failed") == false, c ?? "nil")
    }
}
