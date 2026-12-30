// in-app が押す前の当たり判定で断った(`DriverError.realTouchElsewhere`)tap を、StepExecutor が同じ点へ XCUITest の本物のタッチで送る。
// 頼む(RealTouchHandOffScope)のは typeDriver があるときだけ。XCUITest の送信が投げたら撃ち直さない(DR-136)。

import XCTest
@testable import FTCore

final class RealTouchHandOffTests: XCTestCase {

    private final class Fake: AppDriver, @unchecked Sendable {
        let refTapError: Error?
        let coordinateTapError: Error?
        private(set) var refTaps = 0
        private(set) var coordinateTaps: [(Double, Double)] = []
        private(set) var snapshots = 0
        private(set) var handOffRequested: [Bool] = []
        /// 木の行の上端(nil = 行が木に無い)。in-app 役と XCUITest 役で変えて、押す点がどちらの木の枠かを見分ける
        let rowY: Double?
        /// 同じ id の行をもう1つ(y = この値)載せる
        let twinRowY: Double?
        let keyboard: FTRect?
        /// 読むたびに返す要素(尽きたら最後の1枚)。空なら rowY の木
        var scripted: [[ElementInfo]] = []
        /// 経った時間で返す要素(読みは一瞬で返る = in-app)
        var moving: ((Duration) -> [ElementInfo])?
        private var firstRead: ContinuousClock.Instant?
        /// ref の tap を断った後は、どの読みにも要素が居ない
        var goneAfterRefusal = false
        init(refTapError: Error? = nil, coordinateTapError: Error? = nil, rowY: Double? = 400,
             twinRowY: Double? = nil, keyboard: FTRect? = nil) {
            self.refTapError = refTapError
            self.coordinateTapError = coordinateTapError
            self.rowY = rowY
            self.twinRowY = twinRowY
            self.keyboard = keyboard
        }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            snapshots += 1
            if let moving {
                let began = firstRead ?? .now
                firstRead = began
                return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: moving(.now - began), truncatedCount: 0)
            }
            if !scripted.isEmpty {
                let now = goneAfterRefusal && refTaps > 0 ? [] : scripted.count > 1 ? scripted.removeFirst() : scripted[0]
                return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: now, truncatedCount: 0)
            }
            let elements = [(1, rowY), (2, twinRowY)].compactMap { ref, y in
                y.map { ElementInfo(ref: ref, type: "button", identifier: "row", label: "行",
                                    value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 100, y: $0, width: 200, height: 44), depth: 0) }
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                    elements: elements, truncatedCount: 0, keyboardFrame: keyboard)
        }
        func tap(ref: Int) async throws {
            refTaps += 1
            handOffRequested.append(RealTouchHandOffScope.enabled)
            if let refTapError { throw refTapError }
        }
        func tap(x: Double, y: Double) async throws {
            coordinateTaps.append((x, y))
            if let coordinateTapError { throw coordinateTapError }
        }
        /// `/touchlands` の答え(nil = 答えられない)
        var lands: TouchLandsResponse?
        func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? { lands }
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private let refusal = DriverError.realTouchElsewhere(detail: "lands on another view (UIDimmingView)")

    private func tap(_ inApp: Fake, typeDriver: Fake?) async -> StepOutcome {
        await StepExecutor(driver: inApp, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "tap", locator: FlowLocator(id: "row"), timeout: 1))
    }

    /// 行(ref 1)の中心を、行の親でも子でもないバー(ref 20)が覆う木(塗り順なし = SwiftUI の inapp-boost)
    private func tapUnderBar(lands: [Int]?, unresolved: [Int] = [], typeDriver: Fake?) async -> (StepOutcome, Fake) {
        let inApp = Fake()
        func el(_ ref: Int, _ type: String, _ id: String, _ frame: FTRect) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 0)
        }
        inApp.scripted = [[el(1, "button", "row", FTRect(x: 100, y: 400, width: 200, height: 44)),
                           el(20, "button", "bar", FTRect(x: 0, y: 380, width: 402, height: 90))]]
        inApp.lands = lands.map { TouchLandsResponse(receiver: "HostingView", lands: $0, unresolved: unresolved) }
        let outcome = await StepExecutor(driver: inApp, primaryCaptureOmitsSystemUI: true, typeDriver: typeDriver, isAndroid: false,
                                         tunables: RunTunables(), uiFramework: .swiftUI)
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "row"), timeout: 1))
        return (outcome, inApp)
    }

    /// 撃つ前の当たり判定が「対象でなく中心を覆うバーに届く」と答えたら、in-app では押さず(行のアクションが走る)本物のタッチを1回送り、注記で言う
    func testATouchThatLandsOnTheBarOverTheTargetIsSentAsARealTouch() async {
        let td = Fake()
        let (outcome, inApp) = await tapUnderBar(lands: [20], typeDriver: td)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(inApp.refTaps, 0)
        XCTAssertEqual(td.coordinateTaps.map(\.1), [422])
        XCTAssertTrue(outcome.notes.contains(.realTouchAfterInAppHitMiss), "\(outcome.notes)")
    }

    /// 反例: 対象にも届く(自前描画)・何にも届かない(木に無い透明な欄)・対象の view を引けない・答えなし・回す先が無い形は、従来どおり in-app が押す
    func testOtherAnswersStillPressThroughTheInAppBridge() async {
        for (lands, unresolved) in [([1, 20], []), ([], []), ([20], [1]), (nil, [])] as [([Int]?, [Int])] {
            let td = Fake()
            let (outcome, inApp) = await tapUnderBar(lands: lands, unresolved: unresolved, typeDriver: td)
            XCTAssertEqual(inApp.refTaps, 1, "\(String(describing: lands)) \(unresolved): \(outcome.status)")
            XCTAssertTrue(td.coordinateTaps.isEmpty)
        }
        let (outcome, inApp) = await tapUnderBar(lands: [20], typeDriver: nil)
        XCTAssertEqual(inApp.refTaps, 1, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.inAppTapOutsideHitArea), "回す先が無い回は、別の要素に届くことを注記で言う: \(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("#bar"), outcome.driverFallback ?? "")
        let (reached, _) = await tapUnderBar(lands: [1, 20], typeDriver: nil)
        XCTAssertFalse(reached.notes.contains(.inAppTapOutsideHitArea), "\(reached.notes)")
    }

    func testScopeDefaultsToOff() {
        XCTAssertFalse(RealTouchHandOffScope.enabled)
    }

    func testTapRequestOmitsTheFlagUnlessSet() throws {
        let off = try JSONEncoder().encode(TapRequest(ref: 1))
        XCTAssertFalse(String(decoding: off, as: UTF8.self).contains("handOffWhenHitElsewhere"))
        let on = try JSONEncoder().encode(TapRequest(ref: 1, handOffWhenHitElsewhere: true))
        XCTAssertTrue(String(decoding: on, as: UTF8.self).contains("\"handOffWhenHitElsewhere\":true"))
    }

    /// 断られたら: XCUITest の座標タップが、XCUITest の木で照合した今の枠の中心へ1回だけ・緑・注記コード。in-app へは頼んで撃っている
    func testRefusalIsSentAsARealTouchAtTheFrameCentre() async {
        let inApp = Fake(refTapError: refusal)
        let td = Fake()
        let outcome = await tap(inApp, typeDriver: td)

        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(inApp.refTaps, 1)
        XCTAssertEqual(inApp.handOffRequested, [true])
        XCTAssertEqual(td.coordinateTaps.count, 1)
        XCTAssertEqual(td.coordinateTaps.first?.0, 200)
        XCTAssertEqual(td.coordinateTaps.first?.1, 422)
        XCTAssertGreaterThanOrEqual(td.snapshots, 1, "座標の前に XCUITest の木を読んでセッションを揃える")
        XCTAssertTrue(outcome.notes.contains(.realTouchAfterInAppHitMiss), "\(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("real touch through XCUITest"), outcome.driverFallback ?? "")
    }

    /// 押す点は XCUITest の木で同じ要素(一意の id)と照合した今の枠(in-app は撃つ前に枠を取り直す = 撮った時の枠は古くなりうる)
    func testRealTouchUsesTheFrameReResolvedInTheXCUITestTree() async {
        let inApp = Fake(refTapError: refusal, rowY: 400)
        let td = Fake(rowY: 500)
        let outcome = await tap(inApp, typeDriver: td)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(td.coordinateTaps.first?.1, 522)
    }

    /// 読み直した枠の中心が画面の外なら送らない(上の外はステータスバーのタップになり、一覧が先頭へ戻る)
    func testACentreOutsideTheScreenIsNotSent() async {
        let td = Fake(rowY: -30)
        let outcome = await tap(Fake(refTapError: refusal, rowY: 400), typeDriver: td)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("its centre was outside the screen"), message)
        XCTAssertTrue(td.coordinateTaps.isEmpty)
    }

    /// 日のマスの形(id 無し・ラベルだけ)で、読むたびに枠が変わる木
    private func dayElement(_ x: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: nil, label: "2月10日", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: 380, width: 40, height: 40), depth: 0)
    }

    /// Web の日付ピッカーのめくりの途中: 容器(28〜374)の右端に細く残った「15日」は、止まると左の列へ動く
    private func calendar(_ dayX: Double?) -> [ElementInfo] {
        func cell(_ ref: Int, _ label: String, _ x: Double, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: 47, height: 40), depth: 2)
        }
        return [ElementInfo(ref: 1, type: "scrollView", identifier: "grid", label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 28, y: 300, width: 346, height: 300), depth: 1, scrollable: true),
                cell(3, "3日", 100, 420), cell(4, "4日", 150, 420)] + (dayX.map { [cell(2, "15日", $0, 340)] } ?? [])
    }

    private func tapDay15(_ xs: [Double?]) async -> (StepOutcome, Fake) {
        let inApp = Fake()
        inApp.scripted = xs.map(calendar)
        let outcome = await StepExecutor(driver: inApp, typeDriver: nil, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "tap", locator: FlowLocator(label: "15日"), timeout: 1))
        return (outcome, inApp)
    }

    /// 中心が容器の外の対象は、止まるまで読み直してから押す(撮った時の枠の見えている部分 = 隣の日を押さない)
    func testATargetPartlyOutsideItsContainerIsReadAgainUntilItStops() async {
        // 2回目の読みでも中心は容器の外(1回読み直しただけで押すと、見えている部分 = 隣の日を座標で押す)
        let (outcome, inApp) = await tapDay15([368, 360, 352, 271, 271])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(inApp.coordinateTaps.isEmpty, "めくりの途中の枠を押した: \(inApp.coordinateTaps)")
        XCTAssertEqual(inApp.refTaps, 1)
    }

    /// 読みが一瞬で返る木でも、0.8 秒動き続ける対象を途中で押さない(回数で数えると動きが終わる前に尽きる)
    func testAFastTreeDoesNotRunOutOfRereadsWhileTheTargetIsStillMoving() async {
        let inApp = Fake()
        inApp.moving = { elapsed in
            let t = Double(elapsed.components.attoseconds) / 1e18 + Double(elapsed.components.seconds)
            return self.calendar(t < 0.8 ? 370 - t * 15 : 271)
        }
        let outcome = await StepExecutor(driver: inApp, typeDriver: nil, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "tap", locator: FlowLocator(label: "15日"), timeout: 1))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(inApp.coordinateTaps.isEmpty, "めくりの途中の枠を押した: \(inApp.coordinateTaps)")
        XCTAssertEqual(inApp.refTaps, 1)
        XCTAssertFalse((outcome.driverFallback ?? "").contains(ElementCorrespondence.stillMovingNote))
    }

    /// 上限まで動き続ける対象は押して、動いていた事実を注記に残す
    func testATargetThatNeverStopsIsPressedWithANote() async {
        let inApp = Fake()
        // 読むたびに 10pt ずれる(時間で動かすと、読みの間によっては「止まった」と読む)。どちらの位置も中心は容器の外・一部は中
        let reads = LockedValue(0)
        inApp.moving = { _ in
            self.calendar(reads.withLock { $0 += 1; return $0 } % 2 == 0 ? 352 : 362)
        }
        let outcome = await StepExecutor(driver: inApp, typeDriver: nil, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "tap", locator: FlowLocator(label: "15日"), timeout: 1))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(inApp.coordinateTaps.count, 1)
        XCTAssertTrue((outcome.driverFallback ?? "").contains(ElementCorrespondence.stillMovingNote), outcome.driverFallback ?? "nil")
    }

    /// 端に細く残った対象が、読み直すと容器の外へ出切っていたら押さない(枠の中心は隣の物の上)
    func testATargetThatLeftItsContainerWhenReadAgainIsNotTapped() async {
        let (outcome, inApp) = await tapDay15([370, 400, 400])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("moved completely out of the container"), message.description)
        XCTAssertTrue(inApp.coordinateTaps.isEmpty)
        XCTAssertEqual(inApp.refTaps, 0)
    }

    /// 対照: 止まっている対象は従来どおり見えている部分の中心を押し、読み直しは1回だけ
    func testAStillTargetPartlyOutsideItsContainerIsTappedAtItsVisiblePart() async {
        let (outcome, inApp) = await tapDay15([355])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(inApp.coordinateTaps.map(\.0), [364.5])
        XCTAssertEqual(inApp.snapshots, 2)
    }

    /// 読み直した木に居なければ押さない
    func testATargetGoneWhenReadAgainIsNotTapped() async {
        let (outcome, inApp) = await tapDay15([360, nil])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("Nothing was tapped"), message.description)
        XCTAssertTrue(inApp.coordinateTaps.isEmpty)
    }

    private func tapDay(inAppX: [Double?], xcX: [Double?], goneAfterRefusal: Bool = false) async -> (StepOutcome, Fake, Fake) {
        let inApp = Fake(refTapError: refusal), td = Fake()
        inApp.scripted = inAppX.map { $0.map { [dayElement($0)] } ?? [] }
        inApp.goneAfterRefusal = goneAfterRefusal
        td.scripted = xcX.map { $0.map { [dayElement($0)] } ?? [] }
        let outcome = await StepExecutor(driver: inApp, typeDriver: td, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "tap", locator: FlowLocator(label: "2月10日"), timeout: 1))
        return (outcome, inApp, td)
    }

    /// 横へめくられる途中: 撮った時は x=213、今は動いている = 2回続けて同じ枠になった所を押す(撮った時の枠でも、途中の枠でもない)
    func testAMovingElementIsPressedWhereItCameToRest() async {
        let (outcome, _, td) = await tapDay(inAppX: [213], xcX: [180, 150, 133, 133])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(td.coordinateTaps.map(\.0), [153])
    }

    /// in-app が断った後の読み直しで、一覧の外へ出切っていたら送らない(枠の中心は隣の物の上)
    func testNothingIsSentWhenTheElementCameToRestOutsideItsContainer() async {
        // 271 = in-app の木だけが撮った時の枠のまま(XCUITest の木が外へ出たと言ったら、in-app の木で引き直さない)
        for inAppAfter in [400.0, 271] {
            let inApp = Fake(refTapError: refusal), td = Fake()
            td.scripted = [340, 400, 400].map(calendar)
            inApp.moving = { _ in self.calendar(inApp.refTaps == 0 ? 271 : inAppAfter) }
            let outcome = await StepExecutor(driver: inApp, typeDriver: td, isAndroid: false, tunables: RunTunables()).execute(
                FlowStep(action: "tap", locator: FlowLocator(label: "15日"), timeout: 1))
            guard case .failed(let reason) = outcome.status else { XCTFail("\(inAppAfter): \(outcome.status)"); continue }
            XCTAssertTrue(reason.description.contains("nothing was sent"), reason.description)
            XCTAssertEqual(inApp.refTaps, 1)
            XCTAssertTrue(td.coordinateTaps.isEmpty)
        }
    }

    /// 今どこに居るか決まらなければ送らない(撮った時の枠を押すと、そこへ来た別の要素が押される)
    func testNothingIsSentWhenTheElementCannotBeFoundAgain() async {
        let (outcome, inApp, td) = await tapDay(inAppX: [213], xcX: [nil], goneAfterRefusal: true)
        XCTAssertEqual(inApp.refTaps, 1)
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("nothing was sent"), reason)
        XCTAssertTrue(td.coordinateTaps.isEmpty)
    }

    /// XCUITest の木で照合できなければ、in-app の木を撮り直して同じ枠に居ることを確かめて押す
    func testRealTouchFallsBackToTheSnapshotFrameWhenNotReResolved() async {
        let inApp = Fake(refTapError: refusal, rowY: 400)
        let td = Fake(rowY: nil)
        let outcome = await tap(inApp, typeDriver: td)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(td.coordinateTaps.count, 1)
        XCTAssertEqual(td.coordinateTaps.first?.1, 422)
    }

    /// in-app の木で id が一意でなければ XCUITest の木との照合を使わない(別の行の枠を押さない)= in-app の撮り直しで同じ枠に居る方
    func testDuplicateIDInTheInAppTreeKeepsTheSnapshotFrame() async {
        let inApp = Fake(refTapError: refusal, rowY: 400, twinRowY: 600)
        let td = Fake(rowY: 500)
        let outcome = await tap(inApp, typeDriver: td)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(td.coordinateTaps.first?.1, 422)
    }

    /// 押す点がキーボードの下なら本物のタッチを送らずに赤(キーを打たない)。撮った時の枠はキーボードの上(撃つ前の守りを通る)で、
    /// XCUITest の木で照合し直した今の枠がキーボードの下 = 本物のタッチの分岐でだけ止まる形
    func testRealTouchIsNotSentUnderTheKeyboard() async {
        let inApp = Fake(refTapError: refusal, rowY: 300, keyboard: FTRect(x: 0, y: 380, width: 402, height: 494))
        let td = Fake(rowY: 400)
        let outcome = await tap(inApp, typeDriver: td)
        XCTAssertEqual(inApp.refTaps, 1, "in-app へ撃つ前に止まった = 本物のタッチの分岐を通っていない")
        if case .passed = outcome.status { XCTFail("キーボードの下へ送った") }
        XCTAssertTrue(td.coordinateTaps.isEmpty)
    }

    /// typeDriver が無ければ頼まない(従来どおり in-app が押して注記だけ)
    func testNoTypeDriverMeansNoHandOffRequest() async {
        let inApp = Fake()
        let outcome = await tap(inApp, typeDriver: nil)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(inApp.handOffRequested, [false])
    }

    /// 本物のタッチの送信が投げたら撃ち直さない(届いたか分からない)= 1回だけ撃ってステップは失敗
    func testFailedRealTouchIsNotRetried() async {
        struct Boom: Error {}
        let inApp = Fake(refTapError: refusal)
        let td = Fake(coordinateTapError: Boom())
        let outcome = await tap(inApp, typeDriver: td)

        if case .passed = outcome.status { XCTFail("失敗にならなかった") }
        XCTAssertEqual(td.coordinateTaps.count, 1, "撃ち直さない")
        XCTAssertEqual(inApp.refTaps, 1)
    }
}
