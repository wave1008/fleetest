// iOS でアプリ自身のアラートが木に描かれている(xcuitest モード = in-app の modalScope の申告が無い)とき、裏の要素への
// 見つからない失敗文がアラートを名指し、waitSeconds: を勧めない。アラートが無い木・Android は従来どおり

import XCTest
@testable import FTCore

final class InAppAlertNotFoundHintTests: XCTestCase {
    private final class AlertDriver: AppDriver {
        let withAlert: Bool
        init(withAlert: Bool) { self.withAlert = withAlert }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            func el(_ ref: Int, _ type: String, _ label: String?, _ frame: FTRect, depth: Int) -> ElementInfo {
                ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: depth)
            }
            let elements = withAlert
                ? [el(1, "alert", "確認", FTRect(x: 60, y: 350, width: 280, height: 160), depth: 1),
                   el(2, "button", "キャンセル", FTRect(x: 60, y: 460, width: 140, height: 50), depth: 2),
                   el(3, "button", "OK", FTRect(x: 200, y: 460, width: 140, height: 50), depth: 2)]
                : [el(1, "button", "other", FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)]
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func reason(withAlert: Bool, isAndroid: Bool) async -> String {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), timeout: 0)
        let outcome = await StepExecutor(driver: AlertDriver(withAlert: withAlert), isAndroid: isAndroid,
                                         tunables: RunTunables()).execute(step)
        if case .failed(let r) = outcome.status { return r }
        XCTFail("failed を期待: \(outcome.status)")
        return ""
    }

    func testTapBehindInAppAlertNamesTheAlertAndDoesNotSuggestWaiting() async {
        let m = await reason(withAlert: true, isAndroid: false)
        XCTAssertTrue(m.contains("alert \"確認\" (the app's own alert) is in front of the screen"), m)
        XCTAssertTrue(m.contains("\"キャンセル\" / \"OK\""), m)
        XCTAssertTrue(m.contains("close the alert first"), m)
        XCTAssertFalse(m.contains("waitSeconds:"), m)
    }

    func testNoAlertKeepsTheWaitAdvice() async {
        let m = await reason(withAlert: false, isAndroid: false)
        XCTAssertFalse(m.contains("the app's own alert"), m)
    }

    func testAndroidDoesNotUseTheIOSAlertHint() async {
        let m = await reason(withAlert: true, isAndroid: true)
        XCTAssertFalse(m.contains("the app's own alert"), m)
    }
}
