// type の後の pressEnter() はキーボードを正当に閉じうる(改行で終わった type と同じ扱い)。
// 破ると: 次のロケータ操作が閉じたキーボードの戻りを約3秒待ち切り、事実と違う keyboard-not-shown-after-type を立てる
// (E2E-RN / SwiftUI / Flutter の iOS・テキスト入力 S0010 の pressEnter の次の select で waitMs 3092〜3240)

import XCTest
@testable import FTCore

final class PressEnterKeyboardWaitTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func button() -> ElementInfo {
        ElementInfo(ref: 2, type: "button", identifier: "b", label: "送信", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 20, y: 400, width: 100, height: 40), depth: 1)
    }

    func testTheStepAfterPressEnterDoesNotWaitForTheClosedKeyboard() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: Array(repeating: [button()], count: 40))
        driver.keyboardFrames = [nil]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        // type の直後の状態: 打つ前は出ていた・印が立っている・改行では終わっていない
        executor.carryPendingTypeKeyboardCheck(keyboardBefore: FTRect(x: 0, y: 538, width: 402, height: 336), typedNewline: false)
        let enter = await executor.execute(FlowStep(action: "pressEnter"))
        guard case .passed = enter.status else { return XCTFail("\(enter.status)") }
        XCTAssertEqual(executor.pendingTypeKeyboard?.endedWithNewline, true, "Enter を改行で終わった type と同じに扱っていない")
        let next = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "b")))
        guard case .passed = next.status else { return XCTFail("\(next.status)") }
        XCTAssertFalse(next.notes.contains(.keyboardNotShownAfterType), "\(next.notes)")
    }
}
