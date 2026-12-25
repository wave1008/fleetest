// Emulator の停止と起動が、停止を確かめられないまま2つ目を起こさないこと。

import XCTest
@testable import FTAndroid

final class EmulatorStopConfirmationTests: XCTestCase {

    func testAnUnreadableListingIsNotReadAsGone() {
        XCTAssertTrue(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: nil))
        XCTAssertTrue(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: ["emulator-5554"]))
        XCTAssertFalse(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: ["emulator-5556"]))
        XCTAssertFalse(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: []))
    }
}
