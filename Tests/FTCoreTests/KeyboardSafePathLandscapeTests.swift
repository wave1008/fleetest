// 横向きでキーボードが画面の中心線をまたぐと、path のある払いも帯の中へ作り直す(Android: 滑らせ入力で欄に単語が入った・2026-11-29 / iOS: 払いがキーを打った・2026-12-09)

import XCTest
@testable import FTCore

final class KeyboardSafePathLandscapeTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 2340, height: 1080)
    private let keyboard = FTRect(x: 136, y: 344, width: 2204, height: 736)

    private func snapshot() -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                         keyboardShown: true, keyboardFrame: keyboard)
    }

    private func executor(android: Bool) -> StepExecutor {
        StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()),
                     releasesScrollTouch: true, isAndroid: android, tunables: RunTunables(), uiFramework: .compose)
    }

    /// 全画面の viewport が作る、キーボードの上を通る軌跡(始点 y=900・終点 y=600)
    private let acrossKeyboard = FTSwipePath(fromX: 1200, fromY: 900, toX: 1200, toY: 600)

    func testPathStartingInsideTheKeyboardIsRebuiltInsideTheBand() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let made = try await executor(android: true).keyboardSafePath(
            acrossKeyboard, direction: .up, in: snapshot(), step: FlowStep(), phase: &phase)
        let path = try XCTUnwrap(made)
        XCTAssertNotEqual(path, acrossKeyboard)
        for y in [path.fromY, path.toY] { XCTAssertLessThan(y, keyboard.y) }
        XCTAssertGreaterThan(path.distance, 0)
    }

    /// 指を下ろす向き(上へ送る)の払いも、始点がステータスバーの帯(上端から 48dp)に入らない(Pixel 4a の横向きで通知シェードを引き出した)
    func testFingerDownPathDoesNotStartInTheStatusBarBand() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let downAcross = FTSwipePath(fromX: 1200, fromY: 600, toX: 1200, toY: 900)
        let made = try await executor(android: true).keyboardSafePath(
            downAcross, direction: .down, in: snapshot(), step: FlowStep(), phase: &phase)
        let path = try XCTUnwrap(made)
        for y in [path.fromY, path.toY] {
            XCTAssertGreaterThanOrEqual(y, 48, "ステータスバーの帯(48dp。定数で書くと定数を 0 にした変異が素通りする)")
            XCTAssertLessThan(y, keyboard.y)
        }
    }

    /// 浮いたキーボード(上端にも下端にも付かない)に始点がかかる払いは、閉じずに上下の広い側の空きで払い直す
    func testFloatingKeyboardMovesTheSwipeToTheWiderSideWithoutClosing() async throws {
        let tablet = FTRect(x: 0, y: 0, width: 1600, height: 2560)
        for (keyboard, isAbove) in [(FTRect(x: 200, y: 1500, width: 1200, height: 600), true),
                                    (FTRect(x: 200, y: 400, width: 1200, height: 600), false)] {
            let snap = SnapshotResponse(sessionBundleID: nil, screen: tablet, elements: [], truncatedCount: 0,
                                        keyboardShown: true, keyboardFrame: keyboard)
            let across = FTSwipePath(fromX: 800, fromY: keyboard.y + 300, toX: 800, toY: keyboard.y - 200)
            for requested in [across, nil] {
                let log = CallLog()
                let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: log), releasesScrollTouch: true,
                                            isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
                var phase = StepExecutor.PhaseAccumulator()
                let made = try await executor.keyboardSafePath(requested, direction: .up, in: snap, step: FlowStep(), phase: &phase)
                let path = try XCTUnwrap(made, "\(keyboard)")
                XCTAssertGreaterThan(path.distance, 0)
                for y in [path.fromY, path.toY] {
                    if isAbove { XCTAssertLessThan(y, keyboard.y); XCTAssertGreaterThanOrEqual(y, 48) }
                    else { XCTAssertGreaterThan(y, keyboard.y + keyboard.height) }
                }
                XCTAssertNil(executor.pendingScrollFrameNote, "キーボードを閉じた")
            }
        }
    }

    func testPathOutsideTheKeyboardIsKept() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let above = FTSwipePath(fromX: 1200, fromY: 300, toX: 1200, toY: 100)
        let made = try await executor(android: true).keyboardSafePath(
            above, direction: .up, in: snapshot(), step: FlowStep(), phase: &phase)
        XCTAssertEqual(made, above)
    }

    /// iOS の横向き(画面 874x402pt・パスワード欄のキーボード 0,178 874x224 = 中心線 201 をまたぐ)でも、キーボードに入る軌跡を帯の中へ
    /// 作り直す(E2EX-RN の xcuitest モードで 437,249>437,235 の払い 8 本がパスワード欄に 8 文字入れた)
    func testIOSLandscapePathInsideTheKeyboardIsRebuiltAboveIt() async throws {
        let screen = FTRect(x: 0, y: 0, width: 874, height: 402)
        let keyboard = FTRect(x: 0, y: 178, width: 874, height: 224)
        let snap = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                    keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertEqual(ScrollGeometry.viewport(screen, excludingKeyboard: keyboard), screen)
        var phase = StepExecutor.PhaseAccumulator()
        let observed = FTSwipePath(fromX: 437, fromY: 249, toX: 437, toY: 235)
        let made = try await executor(android: false).keyboardSafePath(
            observed, direction: .up, in: snap, step: FlowStep(), phase: &phase)
        let path = try XCTUnwrap(made)
        for y in [path.fromY, path.toY] {
            XCTAssertLessThan(y, keyboard.y)
            XCTAssertGreaterThanOrEqual(y, 48, "上端から指を下ろさない(通知センター)")
        }
        XCTAssertGreaterThanOrEqual(path.distance, ScrollGeometry.minUsableDistance)
        // ブリッジ既定(path なし)の払いも帯の中の軌跡を与える
        let fromDefault = try await executor(android: false).keyboardSafePath(
            nil, direction: .up, in: snap, step: FlowStep(), phase: &phase)
        XCTAssertLessThan(try XCTUnwrap(fromDefault).fromY, keyboard.y)
        // 縦向き(キーボードが中心線の下)の軌跡はもとから帯の中 = そのまま
        let portrait = FTRect(x: 0, y: 0, width: 402, height: 874)
        let portraitKeyboard = FTRect(x: 0, y: 538, width: 402, height: 336)
        let portraitSnap = SnapshotResponse(sessionBundleID: nil, screen: portrait, elements: [], truncatedCount: 0,
                                            keyboardShown: true, keyboardFrame: portraitKeyboard)
        let above = FTSwipePath(fromX: 201, fromY: 450, toX: 201, toY: 150)
        let kept = try await executor(android: false).keyboardSafePath(
            above, direction: .up, in: portraitSnap, step: FlowStep(), phase: &phase)
        XCTAssertEqual(kept, above)
        // 縦向きのブリッジ既定(path なし)は画面中央がキーボードの外 = 既定のまま(置き換えない)
        let keptDefault = try await executor(android: false).keyboardSafePath(
            nil, direction: .up, in: portraitSnap, step: FlowStep(), phase: &phase)
        XCTAssertNil(keptDefault)
    }

    /// 見切れの寄せの slowDrag の容器: 帯が中心線をまたぐ形では ScrollGeometry.viewport が画面全体を返すので、帯の中へ収める
    func testClipRecoveryViewportStaysAboveTheKeyboard() {
        XCTAssertEqual(ScrollGeometry.viewport(screen, excludingKeyboard: keyboard), screen)
        let area = executor(android: true).keyboardAvoidingViewport(screen, screen: screen, keyboard: keyboard)
        // 上端のステータスバーの分(48dp。この偽ドライバは 1pt = 1)を外す = 上端から指を下ろして通知シェードを引き出さない
        XCTAssertEqual(area.y, 48)
        XCTAssertEqual(area.height, keyboard.y - 48)
        // iOS も同じく帯の中へ収める(横向きの iPhone はキーボードが中心線をまたぐ)
        XCTAssertEqual(executor(android: false).keyboardAvoidingViewport(screen, screen: screen, keyboard: keyboard), area)
    }

    func testViewportAlreadyClippedIsUnchanged() {
        let portrait = FTRect(x: 0, y: 0, width: 1080, height: 2340)
        let kb = FTRect(x: 0, y: 1500, width: 1080, height: 840)
        let expected = ScrollGeometry.viewport(portrait, excludingKeyboard: kb)
        XCTAssertEqual(executor(android: true).keyboardAvoidingViewport(portrait, screen: portrait, keyboard: kb), expected)
    }

    /// iOS の横向きで帯の上辺にかかるナビゲーションバーの上からは払わない(SwiftUI: 始点 y 55 は中身が動かず、バーの下端 78 から下は動いた)。
    /// バーの無い木は従来どおり上端 48 から
    func testIOSLandscapeBandStartsBelowTheNavigationBar() async throws {
        let screen = FTRect(x: 0, y: 0, width: 874, height: 402)
        let keyboard = FTRect(x: 75, y: 218, width: 724, height: 184)
        let bar = ElementInfo(ref: 1, type: "navigationBar", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: 24, width: 874, height: 54), depth: 1)
        func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                             keyboardShown: true, keyboardFrame: keyboard)
        }
        // 全画面の払いの軌跡がキーボードに入る(xcuitest の横向きで帯の中へ作り直す経路)
        let crossing = FTSwipePath(fromX: 437, fromY: 150, toX: 437, toY: 300)
        var phase = StepExecutor.PhaseAccumulator()
        let withBarMade = try await executor(android: false).keyboardSafePath(
            crossing, direction: .down, in: snap([bar]), step: FlowStep(), phase: &phase)
        let withBar = try XCTUnwrap(withBarMade)
        for y in [withBar.fromY, withBar.toY] {
            XCTAssertGreaterThanOrEqual(y, 78, "ナビゲーションバー (24〜78) の上から払った")
            XCTAssertLessThan(y, keyboard.y)
        }
        // 足跡の全画面の軌跡(キーボードに入らない・始点がバーの中)も作り直す
        let observed = FTSwipePath(fromX: 437, fromY: 55, toX: 437, toY: 185)
        let rebuiltMade = try await executor(android: false).keyboardSafePath(
            observed, direction: .down, in: snap([bar]), step: FlowStep(), phase: &phase)
        let rebuilt = try XCTUnwrap(rebuiltMade)
        XCTAssertGreaterThanOrEqual(min(rebuilt.fromY, rebuilt.toY), 78, "\(rebuilt)")
        let keptMade = try await executor(android: false).keyboardSafePath(
            observed, direction: .down, in: snap([]), step: FlowStep(), phase: &phase)
        XCTAssertEqual(keptMade, observed, "バーの無い木の軌跡は変えない")
        // バーが帯の上端(48)より下から始まる形・バーが2本並ぶ形(シートの裏とシート)は、帯と交わるいちばん下のバーの下端から
        let lowBar = ElementInfo(ref: 2, type: "navigationBar", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 60, width: 874, height: 40), depth: 1)
        let twoMade = try await executor(android: false).keyboardSafePath(
            observed, direction: .down, in: snap([bar, lowBar]), step: FlowStep(), phase: &phase)
        let two = try XCTUnwrap(twoMade)
        XCTAssertGreaterThanOrEqual(min(two.fromY, two.toY), 100, "\(two)")
        // 書き手が scrollFrame を名指した払いは、端がバーの中でも付け替えない(キーボードに入らない限り)
        var framed = FlowStep(); framed.scrollFrame = FlowLocator(id: "tabs")
        let framedMade = try await executor(android: false).keyboardSafePath(
            observed, direction: .down, in: snap([bar]), step: framed, phase: &phase)
        XCTAssertEqual(framedMade, observed)
        let bareMade = try await executor(android: false).keyboardSafePath(
            crossing, direction: .down, in: snap([]), step: FlowStep(), phase: &phase)
        let bare = try XCTUnwrap(bareMade)
        XCTAssertLessThan(min(bare.fromY, bare.toY), 78, "バーの無い木で帯を縮めた: \(bare)")
        // Android はバーの型で縮めない(木は px・上端の余白は別の根拠)
        let androidMade = try await executor(android: true).keyboardSafePath(
            crossing, direction: .down, in: snap([bar]), step: FlowStep(), phase: &phase)
        let android = try XCTUnwrap(androidMade)
        XCTAssertLessThan(min(android.fromY, android.toY), 78)
    }

    /// 払う軌跡がキーボードの上に収まらず閉じたときは、閉じた事実を注記で言う(緑の scrollTo でも読み手に届く)
    func testClosingTheKeyboardBeforeSwipingLeavesANote() async throws {
        let tall = FTRect(x: 0, y: 60, width: 2340, height: 1020)
        let snap = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                    keyboardShown: true, keyboardFrame: tall)
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [[]])
        driver.keyboardShownFrames = [true, false]
        driver.keyboardFrames = [tall, nil]
        let exec = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await exec.keyboardSafePath(nil, direction: .up, in: snap, step: FlowStep(), phase: &phase)
        let note = try XCTUnwrap(exec.pendingScrollFrameNote)
        XCTAssertTrue(note.contains("closed the keyboard"), note)
    }

    /// Android の Chrome は、キーボードの直上に接する自動入力の帯の上から払うとページが動かない(Pixel 3a / 4a)。帯の上端より上で払う
    func testSwipeStartsAboveTheBrowserAccessoryBar() async throws {
        let portrait = FTRect(x: 0, y: 0, width: 1080, height: 2220)
        func made(barBottom: Double) async throws -> FTSwipePath {
            let bar = ElementInfo(ref: 1, type: "other", identifier: "keyboard_accessory", label: nil, value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: barBottom - 198, width: 1080, height: 198), depth: 1)
            let snap = SnapshotResponse(sessionBundleID: nil, screen: portrait, elements: [bar], truncatedCount: 0,
                                        keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 1284, width: 1080, height: 936))
            var phase = StepExecutor.PhaseAccumulator()
            let path = try await executor(android: true).keyboardSafePath(nil, direction: .up, in: snap, step: FlowStep(), phase: &phase)
            return try XCTUnwrap(path)
        }
        let path = try await made(barBottom: 1284)
        XCTAssertLessThan(max(path.fromY, path.toY), 1086, "\(path)")
        XCTAssertTrue(path.onlyAvoidsKeyboard, "呼び手の軌跡が無い回の印")
        // 覆いの矩形には足さない(帯の中のボタンを「キーボードの下」と読む)
        let bar = ElementInfo(ref: 1, type: "other", identifier: "keyboard_accessory", label: nil, value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 1086, width: 1080, height: 198), depth: 1)
        let keys = FTRect(x: 0, y: 1284, width: 1080, height: 936)
        XCTAssertEqual(KeyboardOcclusion.resolve(reported: keys, in: [bar], screen: portrait).frame, keys)
        let apart = try await made(barBottom: 700)
        XCTAssertGreaterThan(max(apart.fromY, apart.toY), 1086, "キーボードに接しない帯では縮めない: \(apart)")
    }

    /// E2E-iOS・xcuitest・横向き・Web の欄のキーボード(道具の帯の上端 164)に押し上がったタブ(93〜155)の木
    private func tabsOnKeyboard(tabsY: Double = 93, extra: [ElementInfo] = []) -> SnapshotResponse {
        func el(_ ref: Int, _ type: String, _ id: String?, _ f: (Double, Double, Double, Double)) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: f.0, y: f.1, width: f.2, height: f.3), depth: 1)
        }
        return SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
            elements: extra + [el(6, "textField", nil, (78, 70, 647, 45)), el(7, "button", "送信", (78, 131, 50, 45)),
                               el(12, "button", "tab_home", (62, tabsY, 250, 62)), el(13, "button", "tab_controls", (312, tabsY, 250, 62)),
                               el(14, "button", "tab_about", (562, tabsY, 250, 62))],
            truncatedCount: 0, keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 164, width: 874, height: 238))
    }

    private func upward(_ snap: SnapshotResponse, given: FTSwipePath? = nil, step: FlowStep = FlowStep(),
                        framework: AppUIFramework = .swiftUI) async throws -> FTSwipePath? {
        try await sent(snap, given: given, step: step, framework: framework).finger
    }

    /// 払いの出口を通して、in-app / XCUITest のどちらへどの軌跡が渡ったかを見る。`inApp` = 主が in-app(501 で断れば XCUITest へ回る)
    private func sent(_ snap: SnapshotResponse, given: FTSwipePath? = nil, step: FlowStep = FlowStep(), framework: AppUIFramework = .swiftUI,
                      inApp: Bool = false, inAppRefuses: Bool = false) async throws -> (inApp: FTSwipePath?, finger: FTSwipePath?) {
        let primary = FakeAppDriver(name: "p", log: CallLog())
        if inAppRefuses { primary.swipeError = DriverError.badResponse(status: 501, body: "no") }
        let runner = FakeAppDriver(name: "x", log: CallLog())
        let executor = StepExecutor(driver: primary, primaryCaptureOmitsSystemUI: inApp, typeDriver: inApp ? runner : nil, releasesScrollTouch: true,
                                    isAndroid: false, tunables: RunTunables(), uiFramework: framework)
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await executor.swipeWithFallback(.up, intent: .search, path: given, guardingKeyboardIn: snap, step: step, phase: &phase)
        return inApp ? (primary.swipePaths.last ?? nil, runner.swipePaths.last ?? nil) : (nil, primary.swipePaths.last ?? nil)
    }

    /// in-app の送りは始点の下を押さない = 軌跡を短くしない。501 で XCUITest へ回った回は、そこで避ける
    func testOnlySwipesSentByTheFingerAvoidTheTabs() async throws {
        let onTab = FTSwipePath(fromX: 437, fromY: 147, toX: 437, toY: 65)
        let accepted = try await sent(tabsOnKeyboard(), given: onTab, inApp: true)
        XCTAssertEqual(accepted.inApp, onTab)
        XCTAssertNil(accepted.finger)
        let handedOver = try await sent(tabsOnKeyboard(), given: onTab, inApp: true, inAppRefuses: true)
        XCTAssertLessThan(try XCTUnwrap(handedOver.finger).fromY, 93)
    }

    /// 払いの始点がタブの上(437,147)だとタブが替わった。帯をタブの上端で終える
    func testTheSwipeDoesNotStartOnTabsRestingOnTheKeyboard() async throws {
        let onTab = FTSwipePath(fromX: 437, fromY: 147, toX: 437, toY: 65)
        for given in [nil, onTab] {
            let made = try await upward(tabsOnKeyboard(), given: given)
            let path = try XCTUnwrap(made)
            XCTAssertLessThan(path.fromY, 93, "\(path)")
            XCTAssertGreaterThanOrEqual(path.toY, 48)
            XCTAssertGreaterThanOrEqual(path.distance, 30, "タッチの遊び 10pt の3倍")
        }
        var framed = FlowStep(); framed.scrollFrame = FlowLocator(id: "list")
        let kept = try await upward(tabsOnKeyboard(), given: onTab, step: framed)
        XCTAssertEqual(kept, onTab, "名指した容器の払いは付け替えない")
    }

    /// タブの上に残る長さがタブ自身より短い(タブは枠の上端より上でも反応する)なら、縮めずにキーボードを閉じる。
    /// 探索からの払い(`holdingAfterKeyboardClose`)は送らずに戻り、閉じた後の木で対象を探し直す。十分残るなら閉じない
    func testWithNoRoomAboveTheTabsTheKeyboardIsClosedBeforeSwiping() async throws {
        let onTab = FTSwipePath(fromX: 437, fromY: 147, toX: 437, toY: 65)
        func run(_ snap: SnapshotResponse, given: FTSwipePath, holding: Bool) async throws -> (paths: [FTSwipePath?], closed: Bool, note: String?) {
            let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [snap.elements])
            // 叩く点は、続けて2回の木で同じ点が選ばれてから決まる
            driver.keyboardShownFrames = [true, true, false]
            driver.keyboardFrames = [snap.keyboardFrame, snap.keyboardFrame, nil]
            let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .swiftUI)
            executor.keyboardClosedBeforeSwipe = nil
            var phase = StepExecutor.PhaseAccumulator()
            _ = try await executor.swipeWithFallback(.up, intent: .search, path: given, guardingKeyboardIn: snap, step: FlowStep(),
                                                     holdingAfterKeyboardClose: holding, phase: &phase)
            return (driver.swipePaths, executor.keyboardClosedBeforeSwipe != nil, executor.pendingScrollFrameNote)
        }
        let held = try await run(tabsOnKeyboard(), given: onTab, holding: true)
        XCTAssertTrue(held.closed)
        XCTAssertTrue(held.paths.isEmpty, "閉じる前の軌跡で払った: \(held.paths)")
        XCTAssertTrue((held.note ?? "").contains("no room to swipe above it"), held.note ?? "nil")
        let direct = try await run(tabsOnKeyboard(), given: onTab, holding: false)
        XCTAssertTrue(direct.closed)
        XCTAssertEqual(direct.paths, [onTab], "閉じた後は元の軌跡")
        // in-app が 501 で断って指へ回す最初の1本も、指で送る前に閉じる
        for holding in [true, false] {
            let snap = tabsOnKeyboard()
            let refusing = FakeAppDriver(name: "in-app", log: CallLog(), snapshotElements: [snap.elements])
            refusing.keyboardShownFrames = [true, true, false]
            refusing.keyboardFrames = [snap.keyboardFrame, snap.keyboardFrame, nil]
            refusing.swipeError = DriverError.badResponse(status: 501, body: "nothing on this screen scrolls via the in-app bridge")
            let finger = FakeAppDriver(name: "finger", log: CallLog())
            let executor = StepExecutor(driver: refusing, primaryCaptureOmitsSystemUI: true, typeDriver: finger, releasesScrollTouch: true,
                                        isAndroid: false, tunables: RunTunables(), uiFramework: .swiftUI)
            var phase = StepExecutor.PhaseAccumulator()
            _ = try await executor.swipeWithFallback(.up, intent: .search, path: onTab, guardingKeyboardIn: snap, step: FlowStep(),
                                                     holdingAfterKeyboardClose: holding, phase: &phase)
            XCTAssertNotNil(executor.keyboardClosedBeforeSwipe, "holding=\(holding)")
            XCTAssertEqual(finger.swipePaths, holding ? [] : [onTab])
        }
        // 縦向き: タブの上に十分残る
        let bar = ElementInfo(ref: 2, type: "button", identifier: "a", label: "a", value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: 376, width: 201, height: 62), depth: 1)
        var other = bar; other.ref = 3; other.identifier = "b"; other.label = "b"; other.frame = FTRect(x: 201, y: 376, width: 201, height: 62)
        // 欄がある = キーボードを閉じられる画面(閉じられない画面では、閉じようとしても差が出ない)
        let field = ElementInfo(ref: 1, type: "textField", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 78, y: 200, width: 240, height: 45), depth: 1)
        let portrait = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [field, bar, other],
                                        truncatedCount: 0, keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 438, width: 402, height: 436))
        let roomy = try await run(portrait, given: FTSwipePath(fromX: 150, fromY: 400, toX: 150, toY: 100), holding: true)
        XCTAssertFalse(roomy.closed)
        XCTAssertLessThan(try XCTUnwrap(roomy.paths.first ?? nil).fromY, 376)
    }

    /// 反例: タブがキーボードから離れている・タブの上に送れる長さが残らない・タブでない1つのボタン(本文)の上は、従来の軌跡のまま
    func testOtherButtonsUnderTheStartKeepTheSwipe() async throws {
        let onTab = FTSwipePath(fromX: 437, fromY: 100, toX: 437, toY: 55)
        let far = try await upward(tabsOnKeyboard(tabsY: 39), given: onTab)
        XCTAssertEqual(far, onTab, "キーボードとの間にもう1段入る")
        let start = FTSwipePath(fromX: 437, fromY: 147, toX: 437, toY: 65)
        let tight = try await upward(tabsOnKeyboard(tabsY: 86), given: start)
        XCTAssertEqual(tight, start, "上に 38pt しか残らない")
        let single = tabsOnKeyboard()
        var alone = single
        alone.elements.removeAll { $0.identifier == "tab_home" || $0.identifier == "tab_about" }
        let kept = try await upward(alone, given: start)
        XCTAssertEqual(kept, start, "幅いっぱいに並ばないボタン = 本文の部品")
    }

    /// 送る一覧が木から分かるときは、その子でない押せる部品だけを避ける(行の上からは今までどおり払う)
    func testWithAKnownListOnlyPressablesOutsideItAreAvoided() async throws {
        var list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 0, width: 874, height: 402), depth: 1, scrollable: true)
        list.keptDepth = 0
        func button(_ ref: Int, kept: Int) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: "button", identifier: "b\(ref)", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 400, y: 100, width: 80, height: 60), depth: 1 + kept)
            e.keptDepth = kept
            return e
        }
        let start = FTSwipePath(fromX: 437, fromY: 147, toX: 437, toY: 65)
        func made(_ kept: Int) async throws -> FTSwipePath? {
            try await upward(SnapshotResponse(sessionBundleID: nil, screen: list.frame, elements: [list, button(2, kept: kept)], truncatedCount: 0,
                                              keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 164, width: 874, height: 238)), given: start)
        }
        let row = try await made(1)
        XCTAssertEqual(row, start, "一覧の行")
        let outside = try await made(0)
        XCTAssertLessThan(try XCTUnwrap(outside).fromY, 100, "一覧の外に浮いたボタン")
    }
}
