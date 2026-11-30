// 前のブリッジが押下の途中で止まって残した注入の押下を、dumpsys input の行から見分ける(居残りがあるときだけ CANCEL を撃つ)。
// 破ると: 居残りを見落として新しいブリッジの注入が全部断られる / 居残りの無い台にも CANCEL を撃つ

import XCTest
@testable import FTAndroid

final class InjectedTouchLeftDownTests: XCTestCase {
    /// emulator-5568(Android 17)で /hold の最中に force-stop した後の実物の行
    private let stuck = """
          TouchStatesByDisplay:
            LogicalDisplayId 0:
              TouchedWindows:
                0: name='e704980 com.ftester.e2ey/com.ftester.e2ey.MainActivity', targetFlags=FOREGROUND | SPLIT, forwardingWindowToken=0x0, mDeviceStates=
                  DeviceId(-1):[touchingPointers=[Pointer(id=0, FINGER)], downTimeInTarget=3306955000000, hoveringPointers=[], pilferingPointerIds=<none>]
        """

    func testInjectedFingerLeftDownIsSeen() {
        XCTAssertTrue(AndroidDriver.injectedTouchIsDown(dumpsysInput: stuck))
    }

    func testNoTouchIsNotSeen() {
        XCTAssertFalse(AndroidDriver.injectedTouchIsDown(dumpsysInput: "  TouchStatesByDisplay: <no displays touched>\n"))
    }

    /// 本物の指(注入でない機器)は消さない
    func testARealFingerIsNotSeen() {
        XCTAssertFalse(AndroidDriver.injectedTouchIsDown(dumpsysInput: stuck.replacingOccurrences(of: "DeviceId(-1)", with: "DeviceId(3)")))
    }
}
