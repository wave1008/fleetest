// OI-545: `rotateTo` は端末の向きを変える操作(アプリを触らない)なので、登録済みの iosAlertHandler が一致するボタンを押せない
// システムアラート(横向きで下端が切れる等)が出ている間も門に塞がれない。縦へ回すのが押せるようにする唯一の手のため。
// 他の操作は従来どおり門に止められる(対照)。

import XCTest
@testable import FTCore

final class RotateToIgnoresSystemUIGateTests: XCTestCase {
    private func makeExecutor() -> (StepExecutor, FakeAppDriver, FakeAppDriver) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
        // 登録のボタン(許可)に一致しない = 閉じられず、ステップを期限まで塞ぐ形
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "写真ライブラリへのアクセス", buttons: ["許可しない"])]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*写真*", button: "許可"))
        return (executor, primary, fallback)
    }

    func testRotateToIsNotBlockedByAnUnclosableRegisteredAlert() async {
        let (executor, primary, _) = makeExecutor()
        let outcome = await executor.execute(FlowStep(action: "rotateTo", direction: "portrait", timeout: 0.3))
        if case .failed(let reason) = outcome.status { XCTAssertFalse(reason.contains("iosAlertHandler"), reason) }
        XCTAssertEqual(outcome.failureKind, nil)
        XCTAssertGreaterThanOrEqual(primary.rotateCallCount, 1, "回すところまで進む")
    }

    func testOtherActionsAreStillBlockedByTheGate() async {
        let (executor, _, _) = makeExecutor()
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "x"), timeout: 0.3))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .systemUICovered)
    }
}

/// 登録が一致して押そうとしたが押す手が失敗したとき、門の失敗文は「一致しない」と言わない
final class SystemAlertPressFailureWordingTests: XCTestCase {
    func testMatchedButUnpressableIsNotReportedAsNoMatch() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
        let alertButton = ElementInfo(ref: 7, type: "button", identifier: nil, label: "許可しない", value: nil, placeholder: nil,
                                      enabled: true, frame: FTRect(x: 10, y: 100, width: 100, height: 40), depth: 1)
        let alert = ElementInfo(ref: 6, type: "alert", identifier: nil, label: "写真ライブラリへのアクセス", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 50, width: 300, height: 200), depth: 0)
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[alert, alertButton]])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "写真ライブラリへのアクセス", buttons: ["許可しない"])]
        fallback.tapErrors = Array(repeating: DriverError.badResponse(status: 422, body: "cannot press in landscape"), count: 50)
        primary.statusOrientation = .landscape
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*写真*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "x"), timeout: 0.4))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .systemUICovered)
        XCTAssertFalse(message.contains("matched a button on it"), "一致したのに「一致しない」と言った: \(message)")
        XCTAssertTrue(message.contains("matched the button"), message)
        XCTAssertTrue(message.contains("rotateTo(.portrait)"), "横向きの対処を言う: \(message)")
    }
}

/// 押せなかった控え(`lastAlertPressFailure`)は、その後に一致しなかった回へ引きずらない(別のアラートに「前のアラートの押せなかった」を言わない)
final class SystemAlertPressFailureClearedOnNoMatchTests: XCTestCase {
    func testNoMatchRoundClearsThePreviousPressFailure() async {
        func el(_ type: String, _ label: String, ref: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 0)
        }
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
        fallback.tapErrors = [DriverError.badResponse(status: 422, body: "cannot press in landscape")]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*写真*", button: "許可しない"))
        let photos = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 300, height: 600),
                                      elements: [el("alert", "写真ライブラリへのアクセス", ref: 1), el("button", "許可しない", ref: 2)],
                                      truncatedCount: 0)
        let other = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 300, height: 600),
                                     elements: [el("alert", "位置情報の利用", ref: 1), el("button", "許可しない", ref: 2)],
                                     truncatedCount: 0)
        let first = await executor.dismissSystemAlert(in: photos, via: fallback)
        XCTAssertNil(first)
        XCTAssertEqual(executor.lastAlertPressFailure?.label, "許可しない", "押せなかった事実を控える")
        let second = await executor.dismissSystemAlert(in: other, via: fallback)
        XCTAssertNil(second)
        XCTAssertNil(executor.lastAlertPressFailure, "一致しなかった回は前のアラートの押せなかったを引きずらない")
    }
}
