import XCTest
@testable import FTAndroid
import FTCore

/// フォーカス不在以外の失敗(ロック画面の下の SET_TEXT 拒否・アプリが落ちた後の読み返し失敗)でも前面を言う。
/// 長押し・ドラッグの adb 切断(終了コード 255)は「届いたか分からない」
final class TypeFailureFrontAdviceTests: XCTestCase {
    func testNonFocusFailureNamesShadeAndMissingApp() {
        let error = DriverError.badResponse(status: 500, body: "this field does not accept ACTION_SET_TEXT")
        guard case .badResponse(_, let shade)? = AndroidDriver.noFocusFrontAdvice(
            after: error, front: "com.android.systemui", lastTreePackage: "com.app") else { return XCTFail() }
        XCTAssertTrue(shade.contains("holds the input focus"), shade)
        guard case .badResponse(_, let gone)? = AndroidDriver.noFocusFrontAdvice(
            after: error, front: "com.launcher", lastTreePackage: "com.app") else { return XCTFail() }
        XCTAssertTrue(gone.contains("com.launcher is in front, not com.app"), gone)
        // DSL の失敗にも出る文なので、MCP の道具名だけで対処を言わない(34周目 alocal F1・amax F2)
        XCTAssertTrue(gone.contains("DSL: tapAppIcon() or launchApp()"), gone)
        XCTAssertTrue(shade.contains("DSL: back()"), shade)
        XCTAssertNil(AndroidDriver.noFocusFrontAdvice(after: error, front: "com.app", lastTreePackage: "com.app"))
    }

    /// 422 = ブリッジが欄を読んで断った(伏せ字の欄への打ち足し)。欄は前に在るので「アプリが前に居ない」「覆い」を足さない
    func testReasonedFieldRefusalGetsNoFrontAdvice() {
        let refused = DriverError.badResponse(status: 422, body: "cannot append to a password field")
        XCTAssertNil(AndroidDriver.noFocusFrontAdvice(after: refused, front: "com.app", lastTreePackage: "com.launcher"))
        XCTAssertNil(AndroidDriver.noFocusFrontAdvice(after: refused, front: "com.android.systemui", lastTreePackage: "com.app"))
    }

    /// home → 別アプリの起動 → home → アイコンで戻る: 残ったランチャーを「落ちたか離れたアプリ」と名指さない
    func testTheLauncherIsNotADepartedApp() {
        var s = AndroidDriver.treeForegroundUpdate(previous: nil, departed: nil, new: "com.launcher", appUnderTest: "com.settings")
        s = AndroidDriver.treeForegroundUpdate(previous: s.last, departed: nil, new: "com.app", appUnderTest: "com.settings")
        XCTAssertEqual(s.departed, "com.launcher")
        XCTAssertNil(AndroidDriver.departedForAdvice(s.departed, last: s.last) { "com.launcher" })
        // 本当に離れたアプリは残す・ランチャーが読めない回は従来どおり・控えが無ければ照会しない
        XCTAssertEqual(AndroidDriver.departedForAdvice("com.app", last: "com.launcher") { "com.launcher" }, "com.app")
        XCTAssertEqual(AndroidDriver.departedForAdvice("com.launcher", last: "com.app") { nil }, "com.launcher")
        XCTAssertNil(AndroidDriver.departedForAdvice(nil, last: "com.app") { XCTFail("照会した"); return nil })
    }

    func testAdbExit255IsDeliveryUnknownOthersStayFailures() {
        let context = DriverErrorContext(bridge: .android, physicalDevice: false)
        let cut = AndroidDriver.shellInputCutOff(Shell.Result(status: 255, output: "closed"), verb: "long-press", context: context)
        guard case .bridgeUnreachable? = cut else { return XCTFail("\(String(describing: cut))") }
        XCTAssertNil(AndroidDriver.shellInputCutOff(Shell.Result(status: 1, output: "device not found"),
                                                    verb: "long-press", context: context))
    }
}
