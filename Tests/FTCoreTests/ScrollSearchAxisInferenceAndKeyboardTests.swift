// OI-163 ⑨(向きを申告しない容器の軸を中の子の並びで決める)と ⑰(キーボードが容器の下部を覆ったまま動かない探索)。

import XCTest
@testable import FTCore

private func el(_ ref: Int, _ type: String, id: String? = nil, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                scrollable: Bool? = nil, actions: [String]? = nil) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                frame: FTRect(x: x, y: y, width: w, height: h), depth: 1, scrollable: scrollable, scrollActions: actions)
}

private final class KeyboardDriver: AppDriver {
    private(set) var hideCount = 0
    private let closes: Bool
    private var closed = false
    init(closes: Bool) { self.closes = closes }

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
    func hideKeyboard() async throws { hideCount += 1; if closes { closed = true } }
    func snapshot() async throws -> SnapshotResponse {
        var elements = [el(1, "other", id: "form", 48, 811, 1184, 1997, scrollable: true, actions: ["up", "down"]),
                        el(2, "clickable", id: "field_number", 48, 847, 1184, 168)]
        if closed { elements.append(el(3, "clickable", id: "field_bottom", 48, 2000, 1184, 168)) }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                elements: elements, truncatedCount: 0,
                                keyboardShown: !closed,
                                keyboardFrame: closed ? nil : FTRect(x: 0, y: 1848, width: 1280, height: 1008))
    }
}

/// キーボードが縦の一覧を下端で押さえて 22 の高さに縮めた画面(Flutter の iOS の横向きの形)。払うたびに中身は 7 だけ上へ動き続け、端に着かない。
/// 閉じると一覧が伸び、対象が見える
private final class SqueezedListDriver: AppDriver {
    private(set) var hideCount = 0
    private(set) var swipeCount = 0
    private let closes: Bool
    private var closed = false
    private var offset = 0.0
    /// 閉じた後、送りがこの量に達して初めて対象が出る(nil = 出ない)。キーボードが居る間は出ない
    private let targetAfterCloseAt: Double?
    /// 一覧の高さ(キーボードの上に見えている分)とキーボードの上端
    private let listHeight: Double
    /// 容器がキーボードの下へ伸びている量(0 = 窓が縮んで下端がキーボードの上端)
    private let underKeyboard: Double
    private var keyboardTop: Double { 209 + listHeight }
    /// 画面の高さ(440 = 一覧 209..231 が画面の中心を含む = 飛び越し(DR-263)で枠が立つ)
    private let screenHeight: Double
    /// この本数目の払いだけ 60 送る(共通の行が残らない = 飛び越し)。nil = 毎回 7
    private let jumpAtSwipe: Int?
    /// 閉じた後の払いの座標(nil = ブリッジの既定)
    private(set) var pathsAfterClose: [FTSwipePath?] = []
    /// iOS: キーボードの上の空きを叩いた点(叩くと閉じる)
    private(set) var tapPoints: [(x: Double, y: Double)] = []
    init(closes: Bool, targetAfterCloseAt: Double? = 0, listHeight: Double = 22, underKeyboard: Double = 0,
         screenHeight: Double = 1000, jumpAtSwipe: Int? = nil) {
        self.closes = closes; self.targetAfterCloseAt = targetAfterCloseAt; self.listHeight = listHeight
        self.underKeyboard = underKeyboard; self.screenHeight = screenHeight; self.jumpAtSwipe = jumpAtSwipe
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
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {
        tapPoints.append((x, y))
        if closes, !closed, y < keyboardTop { closed = true; closedAtOffset = offset }
    }
    func tapProbe(x: Double, y: Double) async -> TapProbeResponse? { TapProbeResponse(background: true, receiver: nil, reason: nil) }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .search, path: nil) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        swipeCount += 1
        offset += swipeCount == jumpAtSwipe ? 60 : 7
        if closed { pathsAfterClose.append(path) }
    }
    func hideKeyboard() async throws { hideCount += 1; if closes { closed = true; closedAtOffset = offset } }
    private var closedAtOffset = 0.0
    func snapshot() async throws -> SnapshotResponse {
        let height = closed ? max(700.0, listHeight + underKeyboard) : listHeight + underKeyboard
        var elements = [el(1, "other", id: "list", 0, 209, 874, height, scrollable: true, actions: ["up", "down"])]
        // 行は 10 ごと。一覧の枠に掛かる行だけ木に出す
        for k in 0..<400 {
            let y = 209 + Double(k) * 10 - offset
            if y + 10 > 209, y < 209 + height {
                elements.append(ElementInfo(ref: 2 + k, type: "staticText", identifier: "row_\(k)", label: "row \(k)", value: nil,
                                            placeholder: nil, enabled: true, frame: FTRect(x: 0, y: y, width: 874, height: 10), depth: 2))
            }
        }
        if closed, let at = targetAfterCloseAt, offset - closedAtOffset >= at {
            elements.append(el(1000, "clickable", id: "field_bottom", 0, min(600, screenHeight - 100), 874, 56))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: screenHeight),
                                elements: elements, truncatedCount: 0,
                                keyboardShown: !closed,
                                keyboardFrame: closed ? nil : FTRect(x: 0, y: keyboardTop, width: 874, height: screenHeight - keyboardTop))
    }
}

final class ScrollSearchAxisInferenceAndKeyboardTests: XCTestCase {
    /// E2E-Flutter 横向きのスクロール画面の形(軸の無い forward だけの容器 2 つ。横のカルーセルは子が横に並ぶ)
    private func flutterLandscape() -> SnapshotResponse {
        var elements = [el(1, "Other", id: "list_rows", 204, 648, 2604, 128),
                        el(2, "ScrollView", 204, 648, 2604, 128, scrollable: true, actions: ["forward"]),
                        el(3, "Button", id: "row_01", 204, 648, 2604, 128),
                        el(4, "Other", id: "carousel_tags", 204, 776, 2604, 180),
                        el(5, "ScrollView", 204, 776, 2604, 180, scrollable: true, actions: ["forward"])]
        for i in 0..<8 { elements.append(el(6 + i, "Button", id: "tag_0\(i + 1)", 204 + Double(i) * 360, 776, 360, 180)) }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                elements: elements, truncatedCount: 0)
    }

    func testAxisLessHorizontalContainerIsNotCountedForVerticalSearch() {
        let snapshot = flutterLandscape()
        let only = ContainerGeometry.uniqueScrollContainer(in: snapshot, vertical: true)
        XCTAssertEqual(only?.ref, 2)
        XCTAssertEqual(StepExecutor.directionMatchedScrollFrameCandidate(in: snapshot, vertical: true), "#list_rows")
    }

    func testUndeterminedAxisContainersStayAmbiguous() {
        var snapshot = flutterLandscape()
        // カルーセルの子を消す = 並びから軸が決まらない → 従来どおり 2 つと数えて nil
        snapshot = SnapshotResponse(sessionBundleID: nil, screen: snapshot.screen,
                                    elements: snapshot.elements.filter { !($0.identifier ?? "").hasPrefix("tag_") },
                                    truncatedCount: 0)
        XCTAssertNil(ContainerGeometry.uniqueScrollContainer(in: snapshot, vertical: true))
    }

    func testKeyboardCoverGeometry() {
        let container = FTRect(x: 48, y: 811, width: 1184, height: 1997)
        XCTAssertTrue(KeyboardGeometry.keyboardCoversContainerBottom(FTRect(x: 0, y: 1848, width: 1280, height: 1008), container: container))
        XCTAssertFalse(KeyboardGeometry.keyboardCoversContainerBottom(FTRect(x: 0, y: 2900, width: 1280, height: 100), container: container))
        // 丸ごと覆う形も救済の対象(横向きの E2EX-RN の入力の種類: 一覧 (16,228 842x67) がキーボード (0,218 874x184) の下)
        XCTAssertTrue(KeyboardGeometry.keyboardCoversContainerBottom(FTRect(x: 0, y: 500, width: 1280, height: 2300), container: container))
        XCTAssertTrue(KeyboardGeometry.keyboardCoversContainerBottom(FTRect(x: 0, y: 218, width: 874, height: 184), container: FTRect(x: 16, y: 228, width: 842, height: 67)))
        // 横に重ならないキーボードは覆っていない
        XCTAssertFalse(KeyboardGeometry.keyboardCoversContainerBottom(FTRect(x: 1300, y: 1848, width: 400, height: 1008), container: container))
        // 容器より上で終わる(縦に重ならない)キーボードは覆っていない
        XCTAssertFalse(KeyboardGeometry.keyboardCoversContainerBottom(FTRect(x: 0, y: 100, width: 874, height: 100), container: FTRect(x: 16, y: 228, width: 842, height: 67)))
    }

    private func step() -> FlowStep {
        FlowStep(action: "scrollTo", locator: FlowLocator(id: "field_bottom"), direction: "up", timeout: 1, maxSwipes: 4)
    }

    func testClosesKeyboardOnceAndFindsTarget() async {
        let driver = KeyboardDriver(closes: true)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertEqual(driver.hideCount, 1)
        guard case .passed = result.status else { return XCTFail("\(result.status)") }
    }

    func testKeyboardThatStaysOpenKeepsTheOriginalFailure() async {
        let driver = KeyboardDriver(closes: false)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertEqual(driver.hideCount, 1, "閉じられなかった探索で撃ち直さない")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("nothing moved at all"), reason)
    }

    /// 下端ちょうどで押さえる(窓が縮んだ一覧)と下部を覆う形は真、キーボードが一覧の下に離れている・上にある形は偽
    func testKeyboardBoundsContainerBottomGeometry() {
        let squeezed = FTRect(x: 0, y: 209, width: 874, height: 22)
        XCTAssertTrue(KeyboardGeometry.keyboardBoundsContainerBottom(FTRect(x: 0, y: 231, width: 874, height: 769), container: squeezed))
        XCTAssertTrue(KeyboardGeometry.keyboardBoundsContainerBottom(FTRect(x: 0, y: 220, width: 874, height: 780), container: squeezed))
        XCTAssertFalse(KeyboardGeometry.keyboardBoundsContainerBottom(FTRect(x: 0, y: 300, width: 874, height: 700), container: squeezed))
        XCTAssertFalse(KeyboardGeometry.keyboardBoundsContainerBottom(FTRect(x: 0, y: 100, width: 874, height: 900), container: squeezed))
    }

    private func squeezedStep() -> FlowStep {
        FlowStep(action: "scrollTo", locator: FlowLocator(id: "field_bottom"), direction: "up", timeout: 1, maxSwipes: 4)
    }

    /// キーボードに押さえられた一覧が動き続けたまま本数を使い切る間際に、1回だけ閉じて本数を数え直す。
    /// 閉じた後も数本払ってから見つかる形(数え直した本数で払い続ける)
    func testKeyboardHoldingAMovingListIsClosedOnceAndTheSearchStartsOver() async {
        let driver = SqueezedListDriver(closes: true, targetAfterCloseAt: 21)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 1)
        guard case .passed = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(result.driverFallback?.contains("held the scroll area") == true, result.driverFallback ?? "nil")
    }

    /// iOS はキーボードの上の空きを叩いて閉じる(戻るキーは無い)。閉じた後は Android と同じく数え直して見つける
    func testKeyboardHoldingAMovingListIsClosedByTappingAboveItOnIOS() async {
        let driver = SqueezedListDriver(closes: true, targetAfterCloseAt: 21)
        let result = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 0)
        XCTAssertEqual(driver.tapPoints.count, 1)
        XCTAssertTrue(driver.tapPoints.allSatisfy { $0.y < 231 }, "\(driver.tapPoints)")
        guard case .passed = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(result.driverFallback?.contains("held the scroll area") == true, result.driverFallback ?? "nil")
    }

    /// 閉じる前に飛び越し(DR-263)で縮んだ一覧の枠が立っていても、閉じた後は立てる前(枠なし = ブリッジの既定の払い)へ戻す。
    /// 戻さないと、伸びた一覧を閉じる前の高さ 22 の帯の中だけで払い続ける
    func testAreaFrameRaisedBeforeClosingTheKeyboardIsDroppedAfterTheRestart() async {
        let driver = SqueezedListDriver(closes: true, targetAfterCloseAt: 21, screenHeight: 440, jumpAtSwipe: 1)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 1)
        guard case .passed = result.status else { return XCTFail("\(result.status)") }
        XCTAssertFalse(driver.pathsAfterClose.isEmpty)
        XCTAssertTrue(driver.pathsAfterClose.allSatisfy { $0 == nil }, "\(driver.pathsAfterClose)")
    }

    /// 閉じて数え直しても見つからなければ、払った本数の多さは「閉じて数え直した」と言う(短い払いの重みのせいにしない)
    func testRecountAfterClosingTheKeyboardIsNamedInTheFailure() async {
        let driver = SqueezedListDriver(closes: true, targetAfterCloseAt: nil)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 1)
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("swipe count restarted"), reason)
    }

    /// 反例: 容器がキーボードの下へ少しだけ伸びている一覧(閉じても伸びるのは下端までの 22)では閉じない
    func testListReachingSlightlyUnderTheKeyboardIsNotClosedOnExhaustion() async {
        let driver = SqueezedListDriver(closes: true, targetAfterCloseAt: 0, listHeight: 238, underKeyboard: 22)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 0, "閉じても一覧はほとんど伸びないのにキーボードを閉じた")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("Raise maxSwipes"), reason)
    }

    /// 反例: キーボードの上に十分な高さが残る一覧(退いて渡る高さより見えている一覧が高い)では閉じず、従来どおり maxSwipes を案内する
    func testTallListAboveTheKeyboardIsNotClosedOnExhaustion() async {
        let driver = SqueezedListDriver(closes: true, targetAfterCloseAt: 0, listHeight: 500)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 0, "見えている一覧の方が高いのにキーボードを閉じた")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("Raise maxSwipes"), reason)
    }

    /// 閉じられなければ「maxSwipes を上げろ」と言わず、押さえられた事実と閉じ方を言う。閉じる試みは1回だけ
    func testKeyboardHoldingAMovingListThatWillNotCloseSaysSoInsteadOfRaisingMaxSwipes() async {
        let driver = SqueezedListDriver(closes: false)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(squeezedStep())
        XCTAssertEqual(driver.hideCount, 1, "閉じられなかった探索で撃ち直さない")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("still moving"), reason)
        XCTAssertTrue(reason.contains("held the scroll area to a height of 22"), reason)
        XCTAssertTrue(reason.contains("hideKeyboard()"), reason)
        XCTAssertFalse(reason.contains("Raise maxSwipes"), reason)
    }
}
