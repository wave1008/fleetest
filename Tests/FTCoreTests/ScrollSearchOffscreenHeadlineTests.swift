// 探索の最後の周で対象が木に居て中心が画面の外だった失敗は「element not found」と言わず、枠と画面を事実として言う。
// 破ると: E2EY-RN の横向き・大きい文字の A13 で、画面の下端に 13pt だけかかった `#row_q_04`(木に居る)への tap(scroll:) が
// 「element not found」と言った(送れない画面 = 押せないこと自体は SUT どおり)

import XCTest
@testable import FTCore

final class ScrollSearchOffscreenHeadlineTests: XCTestCase {
    private func row(_ y: Double) -> ElementInfo {
        ElementInfo(ref: 4, type: "button", identifier: "row_q_04", label: "Q04", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 400, height: 56), depth: 1)
    }

    private func reason(rowY: Double?) async -> String {
        let tree = rowY.map { [row($0)] } ?? []
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [tree])
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_q_04"), direction: "up", maxSwipes: 3)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .failed(let reason) = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return reason
    }

    func testTargetInTheTreeWithItsCentreOffScreenIsNotCalledNotFound() async {
        let text = await reason(rowY: 787)
        XCTAssertTrue(text.hasPrefix("element not brought onto the screen"), text)
        XCTAssertTrue(text.contains("in the tree at (0,787 400x56) with its centre outside the screen"), text)
    }

    func testTargetAbsentFromTheTreeIsStillNotFound() async {
        let text = await reason(rowY: nil)
        XCTAssertTrue(text.hasPrefix("element not found"), text)
    }
}
