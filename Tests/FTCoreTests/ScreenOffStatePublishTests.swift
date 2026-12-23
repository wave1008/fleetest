import XCTest
@testable import FTCore

/// 消灯を申告する端末の一色の画面は、描画の状態(白紙)として公表しない
final class ScreenOffStatePublishTests: XCTestCase {
    private func published(screenOff: Bool) -> [DeviceScreenState?] {
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), screenshots: []),
                                    delegate: nil, isAndroid: true, tunables: RunTunables())
        let states = LockedValue<[DeviceScreenState?]>([])
        executor.screenStatePublisher = { state in states.withLock { $0.append(state) } }
        executor.screenReportedOff = { screenOff }
        executor.reflectScreenState(.blankAppArea(textElements: 3), clearsWhenHealthy: false)
        return states.withLock { $0 }
    }

    func testABlankAppAreaIsPublishedOnlyWhileTheScreenIsOn() {
        XCTAssertEqual(published(screenOff: false), [.blank])
        XCTAssertEqual(published(screenOff: true), [])
    }
}
