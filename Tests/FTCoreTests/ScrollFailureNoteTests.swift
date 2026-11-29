// scrollTo の失敗文にも scrollFrame の申告(複数一致)が載ること・失敗文が「何も動かなかった」と記録の「moved N」で矛盾しないこと

import XCTest
@testable import FTCore

private final class StillDriver: AppDriver {
    let elements: [ElementInfo]
    init(elements: [ElementInfo]) { self.elements = elements }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: elements, truncatedCount: 0)
    }
}

final class ScrollFailureNoteTests: XCTestCase {
    private func container(_ ref: Int, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 402, height: 300), depth: 1, scrollable: true)
    }

    /// 型だけの scrollFrame が複数一致して探索が見つからなかった回の失敗文に、先頭を使った事実と [n] の案内が載る(成功の注記と同じ文)
    func testScrollToFailureCarriesTheAmbiguousScrollFrameNote() async {
        let driver = StillDriver(elements: [container(1, y: 0), container(2, y: 400)])
        var frame = FlowLocator(); frame.type = "other"
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 4,
                            scrollFrame: frame)
        let result = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .failed(let reason) = result.status else { return XCTFail("見つからない探索は失敗のはず: \(result.status)") }
        XCTAssertTrue(reason.contains("the scrollFrame selector matched 2 elements"), reason)
        XCTAssertTrue(reason.contains("add [n] to pick another"), reason)
    }

    /// 記録が「moved N」を測った回は、同じ文で「何も動かなかった」と言い切らない。測っていなければ従来の文
    func testNothingMovedSentenceYieldsToAMeasuredShift() {
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "right", maxSwipes: 8)
        var result = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                                     swipes: 3, stoppedUnmoving: true, contentEverMoved: false)
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("nothing moved at all"))
        result.measuredShiftWhileUnmoving = 48
        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertFalse(message.contains("nothing moved at all"), message)
        XCTAssertTrue(message.contains("nothing the search was reading moved"), message)
        XCTAssertTrue(message.contains("up to 48"), message)
    }
}
