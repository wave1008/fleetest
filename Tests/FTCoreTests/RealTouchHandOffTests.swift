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

    /// 同じ要素と照合できなければ撮った時の枠の中心(XCUITest の木に一意の id が無い)
    func testRealTouchFallsBackToTheSnapshotFrameWhenNotReResolved() async {
        let inApp = Fake(refTapError: refusal, rowY: 400)
        let td = Fake(rowY: nil)
        let outcome = await tap(inApp, typeDriver: td)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(td.coordinateTaps.count, 1)
        XCTAssertEqual(td.coordinateTaps.first?.1, 422)
    }

    /// in-app の木で id が一意でなければ XCUITest の木との照合を使わない(別の行の枠を押さない)= 撮った時の枠の中心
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
