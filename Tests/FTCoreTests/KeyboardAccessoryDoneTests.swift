// iOS の WebView の欄でキーボードを出すと、ページに空きの点が無く hideKeyboard が閉じる手段を失って Enter まで送っていた。
// 木に載っている OS の入力補助バー(型 toolbar・識別子 Toolbar)の Done を、空きが無いときに押す。アプリ独自のバーは押さない。

import XCTest
@testable import FTCore

final class KeyboardAccessoryDoneTests: XCTestCase {
    private let keyboard = FTRect(x: 0, y: 538, width: 402, height: 336)

    private func element(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, depth: Int,
                         _ x: Double, _ y: Double, _ w: Double, _ h: Double, enabled: Bool = true) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: enabled,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: depth)
    }

    /// 実測の木(iPhone 17 Pro・E2E-iOS の WebView の欄): Toolbar の下に Previous / Next(無効)/ Done
    private func osToolbar(id: String? = "Toolbar", nextEnabled: Bool = false) -> [ElementInfo] {
        [element(22, "toolbar", id: id, label: "Toolbar", depth: 4, 0, 480, 402, 48),
         element(23, "button", label: "Previous", depth: 5, 21, 485, 40, 38, enabled: nextEnabled),
         element(24, "button", label: "Next", depth: 5, 75, 485, 40, 38, enabled: nextEnabled),
         element(25, "button", label: "Done", depth: 5, 341, 485, 40, 38)]
    }

    func testPicksTheLastEnabledButtonOfTheOSToolbarAboveTheKeyboard() throws {
        let done = try XCTUnwrap(KeyboardAccessoryDone.target(in: osToolbar(), keyboard: keyboard))
        XCTAssertEqual(done.ref, 25)
        // 欄が複数ある形(Previous / Next が有効)でも最後が Done
        let multi = try XCTUnwrap(KeyboardAccessoryDone.target(in: osToolbar(nextEnabled: true), keyboard: keyboard))
        XCTAssertEqual(multi.ref, 25)
    }

    /// アプリ独自のバーの最後のボタンは「送信」かもしれない: OS の識別子でなければ押さない
    func testAnAppsOwnToolbarIsNotTouched() {
        XCTAssertNil(KeyboardAccessoryDone.target(in: osToolbar(id: "chat_toolbar"), keyboard: keyboard))
        XCTAssertNil(KeyboardAccessoryDone.target(in: osToolbar(id: nil), keyboard: keyboard))
    }

    /// 実測: 予測変換の帯を挟むとバーの下端とキー面の上端の間が 55pt 空く
    func testAPredictionBarBetweenTheToolbarAndTheKeysIsAllowed() {
        let keys = FTRect(x: 0, y: 583, width: 402, height: 233)
        XCTAssertEqual(KeyboardAccessoryDone.target(in: osToolbar(), keyboard: keys)?.ref, 25)
    }

    /// キーボードの上に付いていないバー(画面の上の方のツールバー)は対象外
    func testAToolbarFarFromTheKeyboardIsNotTouched() {
        let far = osToolbar().map { element -> ElementInfo in
            var moved = element
            moved.frame.y -= 300
            return moved
        }
        XCTAssertNil(KeyboardAccessoryDone.target(in: far, keyboard: keyboard))
    }

    /// 画面全体の Toolbar(メッセージ = 固定コーパスの `ios-messages_keyboard`。0,0 402x874)は入力補助バーではない。
    /// 下端の差だけで見るとキー面の 2 本分以内に入り、最後のボタンを Done として押す・キーボードの覆いが画面全体になる
    func testAFullScreenToolbarIsNotTheAccessoryBar() {
        let keys = FTRect(x: 0, y: 583, width: 402, height: 233)
        let screenWide = [element(30, "toolbar", id: "Toolbar", label: "Toolbar", depth: 2, 0, 0, 402, 874),
                          element(31, "button", label: "Send", depth: 3, 350, 540, 40, 38)]
        XCTAssertTrue(KeyboardAccessoryDone.toolbars(in: screenWide, keyboard: keys).isEmpty)
        XCTAssertNil(KeyboardAccessoryDone.target(in: screenWide, keyboard: keys))
    }

    /// 実測(2026-12-08 iOS 27.2・E2E-RN / Flutter の WebView・日本語かなのキーボード): XCUITest の申告は 538 から(バーを含まない)、
    /// バーは 480〜528、変形ボタンは 466〜511(中心 488.5 = バーの中)。バーを覆いに入れないと「覆われていない」と読み、
    /// 撃った点がバーに吸われて ✅ のまま押されていなかった。バーの部品(Done)は覆う側なので「覆われている」と言わない
    func testKeyboardOcclusionIncludesTheAccessoryBarAboveTheKeys() throws {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let target = element(40, "button", label: "変形ボタン", depth: 3, 76, 466, 98, 45)
        let above = element(41, "button", label: "WebView アリアラベル", depth: 3, 16, 405, 34, 45)
        let elements = [target, above] + osToolbar() + [element(50, "other", id: "inputView", depth: 4, 0, 538, 402, 336)]
        let occlusion = KeyboardOcclusion.resolve(reported: keyboard, in: elements, screen: screen)
        XCTAssertEqual(try XCTUnwrap(occlusion.frame).y, 480)
        XCTAssertTrue(occlusion.covers(target))
        XCTAssertFalse(occlusion.covers(above))
        XCTAssertFalse(occlusion.covers(osToolbar()[3]), "Done は覆う側")
        // 実効矩形(上端 = バーの上端)を渡しても Done を見つける(hideKeyboard は実効矩形で探す)
        XCTAssertEqual(KeyboardAccessoryDone.target(in: elements, keyboard: try XCTUnwrap(occlusion.frame))?.ref, 25)
    }

    func testNoToolbarMeansNoTarget() {
        XCTAssertNil(KeyboardAccessoryDone.target(in: [element(1, "button", label: "Done", depth: 1, 0, 0, 40, 40)],
                                                  keyboard: keyboard))
    }

    /// 本命: ページ全体が押せる部品で埋まり空きの点が無い WebView の形で、Enter を送らず Done を押して閉じる
    func testHideKeyboardTapsDoneInsteadOfSendingEnterWhenThereIsNoEmptySpot() async {
        let log = CallLog()
        let page = element(1, "button", label: "page", depth: 1, 0, 0, 402, 538)
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[page] + osToolbar()])
        primary.keyboardFrame = keyboard
        primary.afterCoordinateTap = {
            primary.keyboardFrame = nil
            primary.keyboardShownFrames = [false]
        }
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.5))

        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))

        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(primary.coordinateTaps.count, 1, "Done を1回だけ押す: \(primary.coordinateTaps)")
        XCTAssertEqual(primary.coordinateTaps.first?.x, 361)
        XCTAssertEqual(primary.coordinateTaps.first?.y, 504)
        XCTAssertFalse(log.entries.contains { $0.contains("pressEnter") }, "Enter を送っている: \(log.entries)")
        XCTAssertTrue(outcome.driverFallback?.contains("Done button of its toolbar") == true, outcome.driverFallback ?? "nil")
    }

    /// inapp-boost モード: バーは主ドライバの木に載らないので、XCUITest の木で見つけて XCUITest で押す
    func testInAppPrimaryFindsDoneInTheXCUITestTreeAndTapsItThere() async {
        let log = CallLog()
        let page = element(1, "button", label: "page", depth: 1, 0, 0, 402, 538)
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[page]])
        primary.keyboardFrame = keyboard
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [[page] + osToolbar()])
        xcuitest.keyboardFrame = keyboard
        xcuitest.afterCoordinateTap = {
            primary.keyboardFrame = nil
            primary.keyboardShownFrames = [false]
        }
        let executor = StepExecutor(driver: primary, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.5))

        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))

        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(xcuitest.coordinateTaps.first?.x, 361)
        XCTAssertTrue(primary.coordinateTaps.isEmpty, "主ドライバで撃っている: \(primary.coordinateTaps)")
        XCTAssertFalse(log.entries.contains { $0.contains("pressEnter") }, "Enter を送っている: \(log.entries)")
    }

    /// 縮んだページの下の外(上がったタブ列とバーのすき間)に出たボタン: 押しても届かないときだけ、閉じてから押す
    func testATapOnAButtonPushedBelowThePageClosesTheKeyboardFirst() async {
        // tap と、別の入口(`reachBeforeTouch`)を通る操作
        for (action, answer, closes) in [("tap", HitTestAnswer.hittable(false), true), ("tap", .hittable(true), false),
                                         ("doubleTap", .hittable(false), true), ("doubleTap", .hittable(true), false)] {
            let page = element(1, "webView", depth: 1, 0, 127, 402, 273)
            var button = element(2, "button", id: "btn", label: "変形ボタン", depth: 2, 76, 433, 98, 45)
            button.visibleFrame = FTRect(x: 0, y: 0, width: 0, height: 0)
            let shown = element(2, "button", id: "btn", label: "変形ボタン", depth: 2, 76, 300, 98, 45)
            let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[page, button] + osToolbar()])
            primary.keyboardFrame = keyboard
            primary.hitTestQueryAnswer = answer
            primary.afterCoordinateTap = {
                primary.keyboardFrame = nil
                primary.keyboardShownFrames = [false]
                primary.hitTestQueryAnswer = .hittable(true)
                primary.snapshotElements = [[page, shown]]
            }
            let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.5))
            let outcome = await executor.execute(FlowStep(action: action, locator: FlowLocator(id: "btn")))
            XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
            XCTAssertEqual(outcome.driverFallback?.contains("below its scroll view") == true, closes, outcome.driverFallback ?? "nil")
        }
    }
}
