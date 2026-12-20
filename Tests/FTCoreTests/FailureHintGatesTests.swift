// 失敗文の帰属の門: ロック画面の節(lockScreenHint)・キーボードの例示(動いた対象)・キーボードの縮みの案内の門。

import XCTest
@testable import FTCore

final class FailureHintGatesTests: XCTestCase {

    private func element(_ ref: Int, id: String?, y: Double = 100, h: Double = 40) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y, width: 100, height: h), depth: 1)
    }

    private func snapshot(bundle: String?, elements: [ElementInfo], keyboard: FTRect? = nil) -> SnapshotResponse {
        var snap = SnapshotResponse(sessionBundleID: bundle, screen: FTRect(x: 0, y: 0, width: 1080, height: 2340),
                                    elements: elements, truncatedCount: 0)
        snap.keyboardFrame = keyboard
        return snap
    }

    // MARK: - lock screen

    func testLockScreenTreeNamesTheLockScreenAndDropsTheWaitAdvice() throws {
        let tree = snapshot(bundle: SystemUITreeKind.systemUIPackage,
                            elements: [element(1, id: "keyguard_header"), element(2, id: "keyguard_carrier_text")])
        let hint = try XCTUnwrap(StepExecutor.lockScreenHint(tree))
        XCTAssertTrue(hint.contains("lock screen"), hint)
        XCTAssertFalse(hint.contains("waitSeconds"), hint)
    }

    func testLockScreenHintIsNilForAnAppTreeAndForTheNotificationShadeAndWithoutATree() {
        XCTAssertNil(StepExecutor.lockScreenHint(snapshot(bundle: "com.example.app", elements: [element(1, id: "keyguard_header")])))
        XCTAssertNil(StepExecutor.lockScreenHint(snapshot(bundle: SystemUITreeKind.systemUIPackage,
                                                          elements: [element(1, id: "notification_panel"), element(2, id: "expanded_qs")])))
        XCTAssertNil(StepExecutor.lockScreenHint(nil))
    }

    func testLockOrLeftForegroundHintSpeaksTheLockScreenFirst() async throws {
        let ex = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog()), isAndroid: true, tunables: RunTunables())
        let tree = snapshot(bundle: SystemUITreeKind.systemUIPackage, elements: [element(1, id: "keyguard_header")])
        let hint = await ex.lockOrLeftForegroundHint(tree)
        XCTAssertTrue(try XCTUnwrap(hint).contains("lock screen"))
        let none = await ex.lockOrLeftForegroundHint(snapshot(bundle: "com.example.app", elements: []))
        XCTAssertNil(none)
    }

    // MARK: - keyboard example on a moved target

    private func armLastTap(_ ex: StepExecutor, target: ElementInfo) {
        ex.lastInteraction = StepExecutor.LastInteraction(
            description: "tap #\(target.identifier ?? "")", before: [target], pointTakenBy: nil, target: target)
    }

    func testMovedTargetOnlyMentionsTheKeyboardWhenItIsShown() {
        let tapped = element(1, id: "sheet")
        let moved = [element(1, id: "sheet", y: 400)]
        let plain = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog()), isAndroid: true, tunables: RunTunables())
        armLastTap(plain, target: tapped)
        plain.lastTreeThisStep = snapshot(bundle: nil, elements: moved)
        let noKeyboard = plain.tapDiagnosisHint(moved)
        XCTAssertTrue(noKeyboard.contains("hit has moved"), noKeyboard)
        XCTAssertFalse(noKeyboard.contains("keyboard"), noKeyboard)

        let withKeyboard = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog()), isAndroid: true, tunables: RunTunables())
        armLastTap(withKeyboard, target: tapped)
        withKeyboard.lastTreeThisStep = snapshot(bundle: nil, elements: moved, keyboard: FTRect(x: 0, y: 1267, width: 1080, height: 1073))
        XCTAssertTrue(withKeyboard.tapDiagnosisHint(moved).contains("soft keyboard is up"))

        let unread = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog()), isAndroid: true, tunables: RunTunables())
        armLastTap(unread, target: tapped)
        XCTAssertFalse(unread.tapDiagnosisHint(moved).contains("keyboard"))
    }

    // MARK: - keyboard shrink hint gate

    func testKeyboardShrinkHintOnlyForTargetsThatWereInTheKeyboardFreeTree() {
        let keyboardTree = snapshot(bundle: nil, elements: [element(1, id: "root", y: 136, h: 1131)],
                                    keyboard: FTRect(x: 0, y: 1267, width: 1080, height: 1073))
        let before = snapshot(bundle: nil, elements: [element(2, id: "btn_submit", y: 1400)])
        let present = FlowStep(action: "exist", locator: FlowLocator(id: "btn_submit"))
        let absent = FlowStep(action: "exist", locator: FlowLocator(id: "no_such_id_zz"))

        XCTAssertTrue(StepExecutor.truncationAndKeyboardHint(keyboardTree, step: present, keyboardFree: before).contains("soft keyboard"))
        XCTAssertEqual(StepExecutor.truncationAndKeyboardHint(keyboardTree, step: absent, keyboardFree: before), "")
        XCTAssertEqual(StepExecutor.truncationAndKeyboardHint(keyboardTree, step: present, keyboardFree: nil), "")
    }

    func testFullScreenKeyboardHidingTheTreeKeepsTheHintForAnyTarget() {
        var hidden = snapshot(bundle: nil, elements: [], keyboard: FTRect(x: 0, y: 100, width: 1080, height: 2000))
        hidden.elements = []
        let step = FlowStep(action: "exist", locator: FlowLocator(id: "anything"))
        XCTAssertTrue(KeyboardGeometry.mayExplainMissing(step, hidden, keyboardFree: nil))
    }
}
