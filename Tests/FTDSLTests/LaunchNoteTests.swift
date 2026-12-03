// launchApp / restartApp が起動の内訳から立てる注記(1つしか載らないので、起こし直した事実を先に)

import XCTest
@testable import FTDSL
import FTCore

final class LaunchNoteTests: XCTestCase {
    func testRelaunchAfterUnconfirmedLaunchWinsOverActivation() {
        XCTAssertEqual(launchNote(LaunchTiming(actionMs: 0, waitMs: 0, activatedBeforeForeground: true,
                                               relaunchedAfterUnconfirmedLaunch: true)),
                       .launchRetriedAfterUnconfirmedProcess)
        XCTAssertEqual(launchNote(LaunchTiming(actionMs: 0, waitMs: 0, activatedBeforeForeground: true)),
                       .launchActivatedBeforeForeground)
        XCTAssertNil(launchNote(LaunchTiming(actionMs: 0, waitMs: 0)))
        XCTAssertNil(launchNote(nil))
    }
}
