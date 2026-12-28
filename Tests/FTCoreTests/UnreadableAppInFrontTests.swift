// 画面が読めない(422)まま落ちたとき、起こしたアプリが前面だと確かめられた回だけ、ブリッジの「前面に戻れば消える」を差し替える

import XCTest
@testable import FTCore

final class UnreadableAppInFrontTests: XCTestCase {
    private static let app = "com.example.app"
    private static let bridgeText = "It clears on its own once an app is in the foreground again."
    private let noWindow = DriverError.badResponse(
        status: 422, body: AndroidBridgeErrorPrefix.noActiveWindowRoot + " no root. " + bridgeText)

    private func make(errors: Int, front: Probe<String>, shade: Probe<Bool> = .value(false)) -> (StepExecutor, CallLog) {
        let log = CallLog()
        let ok = ElementInfo(ref: 1, type: "button", identifier: "ok", label: nil, value: nil, placeholder: nil,
                             enabled: true, frame: FTRect(x: 10, y: 100, width: 100, height: 40), depth: 1)
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [[ok]])
        driver.snapshotErrors = Array(repeating: noWindow, count: errors)
        driver.foregroundAppIDAnswer = front
        driver.systemUIHoldsInputFocusAnswer = shade
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = Self.app
        executor.appProcessRunning = { _ in true }
        return (executor, log)
    }

    private func failure(_ executor: StepExecutor, _ step: FlowStep) async -> String {
        let outcome = await executor.execute(step)
        guard case .failed(let text) = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return text
    }

    private var tap: FlowStep { FlowStep(action: "tap", locator: FlowLocator(id: "ok"), timeout: 1) }

    func testNamesTheAppWhenItIsConfirmedInFront() async {
        let (executor, _) = make(errors: 100, front: .value(Self.app))
        let text = await failure(executor, tap)
        XCTAssertTrue(text.contains("\(Self.app) is in front, but the device is not returning the elements"), text)
        XCTAssertTrue(text.contains("restartApp()"), text)
        XCTAssertFalse(text.contains(Self.bridgeText), text)
    }

    func testKeepsTheBridgeTextWhenTheFrontIsNotConfirmed() async {
        let cases: [(Probe<String>, Probe<Bool>)] = [
            (.value("com.example.launcher"), .value(false)), (.notAnswerable, .value(false)), (.failed("x"), .value(false)),
            (.value(Self.app), .value(true)), (.value(Self.app), .failed("x")),
        ]
        for (front, shade) in cases {
            let (executor, _) = make(errors: 100, front: front, shade: shade)
            let text = await failure(executor, tap)
            XCTAssertTrue(text.contains(Self.bridgeText), "\(front) \(shade): \(text)")
            XCTAssertFalse(text.contains("is in front, but"), "\(front) \(shade): \(text)")
        }
    }

    /// やり直しの途中では聞かない: 緑になる回は 0 回・やり直しが尽きて赤の回は 1 回
    func testFrontIsAskedOnlyOnceAfterTheRereadsGiveUp() async {
        let exists = FlowStep(assert: "exists", locator: FlowLocator(id: "ok"), timeout: 1)
        let (green, greenLog) = make(errors: 2, front: .value(Self.app))
        let outcome = await green.execute(exists)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(greenLog.entries.filter { $0 == "d.foregroundAppID" }.count, 0)

        let (red, redLog) = make(errors: 1000, front: .value(Self.app))
        let text = await failure(red, exists)
        XCTAssertTrue(text.contains("is in front, but"), text)
        XCTAssertEqual(redLog.entries.filter { $0 == "d.foregroundAppID" }.count, 1)
    }
}
