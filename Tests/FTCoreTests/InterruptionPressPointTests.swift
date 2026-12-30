// 宣言された割り込みの閉じるボタンを、普通の tap と同じ点の選び方で押すこと。押せる部分が無ければ何も送らず事実を言うこと

import XCTest
@testable import FTCore

/// 閉じるボタンを押すと割り込みが消える固定の木
private final class PromoDriver: AppDriver {
    var shown: SnapshotResponse
    let clean: SnapshotResponse
    var bottomBand: Double?
    var coordinateError: Error?
    var refError: Error?
    var lastTapDelivery: TapDelivery?
    /// 読むたびに1枚ずつ進む木(尽きたら `shown`)
    var upcoming: [SnapshotResponse] = []
    private(set) var refTaps: [Int] = []
    private(set) var points: [(x: Double, y: Double)] = []
    private(set) var swipes = 0
    private(set) var reads = 0
    private var closed = false

    init(shown: SnapshotResponse) {
        self.shown = shown
        clean = SnapshotResponse(sessionBundleID: nil, screen: shown.screen, elements: [
            ElementInfo(ref: 1, type: "button", identifier: "target", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 16, y: 300, width: 200, height: 40), depth: 1, z: shown.elements.first?.z)], truncatedCount: 0)
    }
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
    func tap(ref: Int) async throws {
        refTaps.append(ref)
        if let refError { throw refError }
        closed = true
    }
    func tap(x: Double, y: Double) async throws {
        if let coordinateError { throw coordinateError }
        points.append((x, y)); closed = true
    }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func snapshot() async throws -> SnapshotResponse {
        reads += 1
        if !closed, !upcoming.isEmpty { shown = upcoming.removeFirst() }
        return closed ? clean : shown
    }
    func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? { bottomBand.map { (0, 0, $0) } }
}

final class InterruptionPressPointTests: XCTestCase {
    private let phone = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let close = FTRect(x: 16, y: 788, width: 370, height: 62)

    private func element(_ ref: Int, _ type: String, _ id: String, _ frame: FTRect, z: Int?) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: 2, z: z)
    }

    private func tree(close: FTRect, cover: FTRect? = nil, z: Bool = true, screen: FTRect? = nil, keyboard: FTRect? = nil,
                      safeAreaTop: SafeAreaTop = .unknown) -> SnapshotResponse {
        var elements = [element(1, "staticText", "promo", FTRect(x: 16, y: 200, width: 300, height: 40), z: z ? 0 : nil),
                        element(2, "clickable", "btn_close", close, z: z ? 1 : nil)]
        if let cover { elements.append(element(3, "clickable", "cover", cover, z: z ? 2 : nil)) }
        return SnapshotResponse(sessionBundleID: nil, screen: screen ?? phone, elements: elements, truncatedCount: 0,
                                keyboardFrame: keyboard, safeAreaTop: safeAreaTop)
    }

    private func makeExecutor(_ driver: PromoDriver, typeDriver: PromoDriver? = nil, isAndroid: Bool = false,
                              inApp: Bool = false, framework: AppUIFramework? = nil) -> StepExecutor {
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inApp, typeDriver: typeDriver,
                                    isAndroid: isAndroid, tunables: RunTunables(), uiFramework: framework)
        executor.interruptHandlers = [.init(detect: FlowLocator(id: "promo"), dismiss: FlowLocator(id: "btn_close"), times: 1)]
        executor.beginInterruptionScope()
        return executor
    }

    /// 覆い・帯の無い普通の形は、今までどおり ref で押し、注記も増えない
    func testAPlainCloseButtonIsStillPressedByRef() async {
        let driver = PromoDriver(shown: tree(close: close))
        let executor = makeExecutor(driver)
        let dismissal = await executor.dismissDeclaredInterruption(in: driver.shown)
        XCTAssertEqual(dismissal?.count, 1)
        XCTAssertEqual(driver.refTaps, [2])
        XCTAssertTrue(driver.points.isEmpty)
        XCTAssertEqual(executor.noteWithInterrupt(nil), "dismissed the interruption id=promo")
    }

    /// 中心を覆われた閉じるボタンは、覆われていない部分を押す
    func testACoveredCloseButtonIsPressedOutsideTheCover() async throws {
        let cover = FTRect(x: 134, y: 778, width: 134, height: 62)
        let driver = PromoDriver(shown: tree(close: close, cover: cover))
        let executor = makeExecutor(driver)
        let dismissal = await executor.dismissDeclaredInterruption(in: driver.shown)
        XCTAssertEqual(dismissal?.count, 1)
        XCTAssertTrue(driver.refTaps.isEmpty, "中心(覆いの上)を押した")
        let point = try XCTUnwrap(driver.points.first)
        XCTAssertTrue(TapTargetGeometry.contains(close, FTRect(x: point.x, y: point.y, width: 0, height: 0)), "\(point)")
        XCTAssertFalse(TapTargetGeometry.contains(cover, FTRect(x: point.x, y: point.y, width: 0, height: 0)), "\(point)")
        let note = executor.noteWithInterrupt(nil) ?? ""
        XCTAssertTrue(note.contains("dismissed the interruption id=promo") && note.contains("not covered by #cover"), note)
    }

    /// 上端の安全領域の帯(iOS)・下端のジェスチャ帯(Android)に中心があれば、帯の外を押す
    func testACloseButtonInAScreenEdgeBandIsPressedOutsideTheBand() async throws {
        let top = PromoDriver(shown: tree(close: FTRect(x: 300, y: 10, width: 80, height: 80), safeAreaTop: .measured(59)))
        _ = await makeExecutor(top).dismissDeclaredInterruption(in: top.shown)
        XCTAssertTrue(top.refTaps.isEmpty)
        XCTAssertGreaterThan(try XCTUnwrap(top.points.first).y, 59)

        let bottom = PromoDriver(shown: tree(close: FTRect(x: 400, y: 2220, width: 280, height: 130),
                                             screen: FTRect(x: 0, y: 0, width: 1080, height: 2400)))
        bottom.bottomBand = 126
        let executor = makeExecutor(bottom, isAndroid: true)
        _ = await executor.dismissDeclaredInterruption(in: bottom.shown)
        XCTAssertTrue(bottom.refTaps.isEmpty)
        XCTAssertLessThan(try XCTUnwrap(bottom.points.first).y, 2400 - 126)
        XCTAssertTrue((executor.noteWithInterrupt(nil) ?? "").contains(StepExecutor.bottomBandTapNote))
    }

    /// 押せる部分が無ければ、画面を動かさずに残し、理由を言う。読み直すのは最初の1回だけ。覆いが消えた次の読みで閉じ直せる(回数を使わない)
    func testNothingIsSentWhenNoPartOfTheCloseButtonCanBeTouched() async throws {
        let driver = PromoDriver(shown: tree(close: FTRect(x: 16, y: 788, width: 370, height: 40),
                                             cover: FTRect(x: 0, y: 790, width: 402, height: 84)))
        let executor = makeExecutor(driver)
        let left = await executor.dismissDeclaredInterruption(in: driver.shown)
        XCTAssertNil(left)
        XCTAssertTrue(driver.refTaps.isEmpty && driver.points.isEmpty)
        XCTAssertEqual(driver.swipes, 0)
        let reads = driver.reads
        XCTAssertGreaterThan(reads, 0, "最初の断りの後は落ち着いた木で選び直す")
        _ = await executor.dismissDeclaredInterruption(in: driver.shown)
        XCTAssertEqual(driver.reads, reads, "同じ断りの2回目から読みを足さない")
        XCTAssertNotNil(executor.interruptionLeftOpen(in: driver.shown), "条件判定へ残っていることを伝える")
        XCTAssertNil(executor.interruptDismissUncertain)
        let note = executor.noteWithInterrupt(nil) ?? ""
        XCTAssertTrue(note.contains("id=promo is on screen, but its close button was not pressed") && note.contains("#cover"), note)
        XCTAssertFalse(note.contains("\n"), "対処の行は注記に入れない: \(note)")

        driver.shown = tree(close: close)
        let dismissal = await executor.dismissDeclaredInterruption(in: driver.shown)
        XCTAssertEqual(dismissal?.count, 1)
        XCTAssertEqual(driver.refTaps, [2])
        XCTAssertEqual(executor.noteWithInterrupt(nil), "dismissed the interruption id=promo")
        XCTAssertNil(executor.interruptionLeftOpen(in: tree(close: close)))
    }

    /// キーボードの下: 上に見えている部分があればそこを押し、丸ごと下なら押さない(キーを押さない)
    func testACloseButtonUnderTheKeyboard() async throws {
        let keyboard = FTRect(x: 0, y: 583, width: 402, height: 291)
        let hidden = PromoDriver(shown: tree(close: FTRect(x: 16, y: 700, width: 370, height: 50), keyboard: keyboard))
        let hiddenExecutor = makeExecutor(hidden)
        _ = await hiddenExecutor.dismissDeclaredInterruption(in: hidden.shown)
        XCTAssertTrue(hidden.refTaps.isEmpty && hidden.points.isEmpty)
        XCTAssertTrue((hiddenExecutor.noteWithInterrupt(nil) ?? "").contains("under the software keyboard"))

        let partly = PromoDriver(shown: tree(close: FTRect(x: 16, y: 540, width: 370, height: 120), keyboard: keyboard))
        _ = await makeExecutor(partly).dismissDeclaredInterruption(in: partly.shown)
        XCTAssertLessThan(try XCTUnwrap(partly.points.first).y, 583)
    }

    private var underKeyboard: SnapshotResponse {
        tree(close: FTRect(x: 16, y: 700, width: 370, height: 50), keyboard: FTRect(x: 0, y: 583, width: 402, height: 291))
    }
    private var webUnderKeyboard: SnapshotResponse {
        var tree = underKeyboard
        tree.elements[1].web = true
        return tree
    }
    /// せり上がりの途中: 押せる部分が無い
    private var moving: SnapshotResponse {
        tree(close: FTRect(x: 16, y: 788, width: 370, height: 40), cover: FTRect(x: 0, y: 790, width: 402, height: 84))
    }

    /// 丸ごとキーボードの下でも、in-app の主の木の要素はキーを打たずに届くので、フレームワークによらず ref で押してそう言う。
    /// 座標のタッチがキーを打つ構成(xcuitest・Android)と Web の要素は断る
    func testUnderTheKeyboardThePressIsSentOnlyThroughTheInAppBridge() async {
        for framework in [AppUIFramework.swiftUI, .uikit, .reactNative, .compose, .flutter, nil] {
            let driver = PromoDriver(shown: underKeyboard)
            driver.lastTapDelivery = .activate
            let executor = makeExecutor(driver, inApp: true, framework: framework)
            let dismissal = await executor.dismissDeclaredInterruption(in: driver.shown)
            XCTAssertEqual(dismissal?.count, 1, "\(String(describing: framework))")
            XCTAssertEqual(driver.refTaps, [2], "\(String(describing: framework))")
            XCTAssertTrue(driver.points.isEmpty, "\(String(describing: framework))")
            let note = executor.noteWithInterrupt(nil) ?? ""
            XCTAssertTrue(note.contains("under the software keyboard, so it was pressed by activating the element itself"), note)
        }

        let refused: [(inApp: Bool, framework: AppUIFramework?, isAndroid: Bool, tree: SnapshotResponse)] = [
            (false, .swiftUI, false, underKeyboard), (false, .uikit, false, underKeyboard), (false, .compose, true, underKeyboard),
            (true, .swiftUI, false, webUnderKeyboard)]
        for form in refused {
            let driver = PromoDriver(shown: form.tree)
            let executor = makeExecutor(driver, isAndroid: form.isAndroid, inApp: form.inApp, framework: form.framework)
            let left = await executor.dismissDeclaredInterruption(in: driver.shown)
            XCTAssertNil(left, "\(form)")
            XCTAssertTrue(driver.refTaps.isEmpty && driver.points.isEmpty, "\(form)")
            XCTAssertTrue((executor.noteWithInterrupt(nil) ?? "").contains("under the software keyboard (nothing was touched)"), "\(form)")
        }
    }

    /// 合成タッチになった回を「活性化で押した」と言わない
    func testASyntheticTouchUnderTheKeyboardIsNotCalledAnActivation() async {
        let driver = PromoDriver(shown: underKeyboard)
        driver.lastTapDelivery = .syntheticTouch
        let executor = makeExecutor(driver, inApp: true, framework: .uikit)
        _ = await executor.dismissDeclaredInterruption(in: driver.shown)
        let note = executor.noteWithInterrupt(nil) ?? ""
        XCTAssertTrue(note.contains("a synthetic touch") && !note.contains("activating"), note)
    }

    /// 要素へ直接押せない(501)とき、XCUITest の座標のタッチ(キーを打つ)へ回さず断る。同じ押しも繰り返さない
    func testARefusedActivationUnderTheKeyboardIsNotSentThroughXCUITest() async {
        let driver = PromoDriver(shown: underKeyboard)
        driver.refError = DriverError.badResponse(status: 501, body: "use XCUITest")
        let finger = PromoDriver(shown: underKeyboard)
        let executor = makeExecutor(driver, typeDriver: finger, inApp: true, framework: .swiftUI)
        for _ in 0..<2 { _ = await executor.dismissDeclaredInterruption(in: driver.shown) }
        XCTAssertEqual(driver.refTaps, [2])
        XCTAssertTrue(finger.refTaps.isEmpty && finger.points.isEmpty)
        XCTAssertNotNil(executor.interruptionLeftOpen(in: driver.shown))
        XCTAssertNil(executor.interruptDismissUncertain)
        XCTAssertTrue((executor.noteWithInterrupt(nil) ?? "").contains("its close button was not pressed"))
    }

    /// せり上がりの途中で押せなくても、落ち着いた木で押せるなら同じ1回の判定で閉じる(次の読みが無い waitSeconds: 0 のため)
    func testACloseButtonThatIsStillMovingIntoPlaceIsPressedInTheSamePass() async {
        let driver = PromoDriver(shown: moving)
        driver.upcoming = [tree(close: close)]
        let executor = makeExecutor(driver)
        let dismissal = await executor.dismissDeclaredInterruption(in: moving)
        XCTAssertEqual(dismissal?.count, 1)
        XCTAssertEqual(driver.refTaps, [2])
        XCTAssertNil(executor.interruptionLeftOpen(in: tree(close: close)))
        XCTAssertEqual(executor.noteWithInterrupt(nil), "dismissed the interruption id=promo")
    }

    /// 読み直したら消えていた割り込みは、押さず・閉じた数にも入れず、新しい木を渡す
    func testAnInterruptionGoneByTheSecondReadIsNotPressed() async {
        let driver = PromoDriver(shown: moving)
        driver.upcoming = [driver.clean]
        let executor = makeExecutor(driver)
        let dismissal = await executor.dismissDeclaredInterruption(in: moving)
        XCTAssertEqual(dismissal?.count, 0)
        XCTAssertEqual(dismissal?.snapshot.elements.first?.identifier, "target")
        XCTAssertTrue(driver.refTaps.isEmpty && driver.points.isEmpty)
        XCTAssertNil(executor.noteWithInterrupt(nil))
    }

    /// 座標の押しを in-app が 501 で断ったら、XCUITest の木の枠の同じ割合の点を押す(覆いの上の中心へ戻さない)
    func testARefusedPointIsMappedOntoTheTypeDriversFrame() async throws {
        let cover = FTRect(x: 134, y: 778, width: 134, height: 62)
        let control = PromoDriver(shown: tree(close: close, cover: cover))
        _ = await makeExecutor(control).dismissDeclaredInterruption(in: control.shown)
        let expected = try XCTUnwrap(control.points.first)

        let primary = PromoDriver(shown: tree(close: close, cover: cover))
        primary.coordinateError = DriverError.badResponse(status: 501, body: "use XCUITest")
        let shifted = PromoDriver(shown: tree(close: FTRect(x: close.x, y: close.y - 100, width: close.width, height: close.height)))
        _ = await makeExecutor(primary, typeDriver: shifted).dismissDeclaredInterruption(in: primary.shown)
        XCTAssertTrue(shifted.refTaps.isEmpty)
        let point = try XCTUnwrap(shifted.points.first)
        XCTAssertEqual(point.x, expected.x, accuracy: 0.5)
        XCTAssertEqual(point.y, expected.y - 100, accuracy: 0.5)
    }

    /// 塗り順の分からない木(Compose の Android)で中心が別の部品に重なるとき: 点は変えず(ref)、普通の tap と同じ疑いを注記で言う。
    /// 重なりが無い・要素を活性化して押した(座標を撃っていない)回には言わない
    func testACloseButtonThatMayBeCoveredSaysTheSameSuspicionAsAPlainTap() async {
        let suspicion = "may have hit"
        let cover = FTRect(x: 134, y: 778, width: 134, height: 62)
        func note(cover: FTRect?, delivery: TapDelivery? = nil) async -> String {
            let driver = PromoDriver(shown: tree(close: close, cover: cover, z: false))
            driver.lastTapDelivery = delivery
            let executor = makeExecutor(driver, isAndroid: true, framework: .compose)
            _ = await executor.dismissDeclaredInterruption(in: driver.shown)
            XCTAssertEqual(driver.refTaps, [2])
            XCTAssertTrue(driver.points.isEmpty)
            return executor.noteWithInterrupt(nil) ?? ""
        }
        let covered = await note(cover: cover)
        XCTAssertTrue(covered.contains("dismissed the interruption id=promo") && covered.contains(suspicion), covered)

        // 普通の tap と同じ文
        let plain = PromoDriver(shown: tree(close: close, cover: cover, z: false))
        let executor = StepExecutor(driver: plain, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        let advisory = await executor.occlusionAdvisoryNoted(for: plain.shown.elements[1], in: plain.shown)
        XCTAssertTrue(advisory.map(covered.contains) == true, "\(advisory ?? "nil") / \(covered)")

        let clear = await note(cover: nil)
        XCTAssertEqual(clear, "dismissed the interruption id=promo")
        let activated = await note(cover: cover, delivery: .activate)
        XCTAssertFalse(activated.contains(suspicion), activated)
    }

    /// 閉じるボタンの覆いの疑いを、同じ番号の要素を触った直前の操作の記録へ混ぜない
    func testTheCoverSuspectOfTheCloseButtonDoesNotLeakIntoTheStepsRecord() async throws {
        let covered = tree(close: close, cover: FTRect(x: 134, y: 778, width: 134, height: 62), z: false)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_close"))
        for leaks in [true, false] {
            let driver = PromoDriver(shown: covered)
            let executor = makeExecutor(driver)
            await executor.recordInteraction(step: step, element: covered.elements[1], in: covered)
            XCTAssertNil(executor.lastInteraction?.coverSuspect)
            if leaks {  // 陽性対照: 同じ判定を記録に触れる形で通すと疑いが付く
                _ = await executor.coveredTouchPlan(covered.elements[1], in: covered, step: step)
            } else {
                _ = await executor.dismissDeclaredInterruption(in: covered)
                XCTAssertEqual(driver.refTaps, [2])
            }
            XCTAssertNotNil(executor.lastInteraction)
            XCTAssertEqual(executor.lastInteraction?.coverSuspect != nil, leaks)
        }
    }
}
