//: 容器の外へはみ出して描かれていない行に「覆われている」と言わない

import XCTest
@testable import FTCore

final class CoveringHintClippedRowTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, id: String, y: Double, h: Double,
                    scrollable: Bool? = nil, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 400, height: h), depth: depth, scrollable: scrollable)
    }

    private func tree(rowY: Double) -> [ElementInfo] {
        [el(1, "scrollView", id: "list", y: 100, h: 300, scrollable: true),
         el(2, "staticText", id: "row_9", y: rowY, h: 40, depth: 2),
         el(3, "button", id: "echo_bar", y: 340, h: 160)]
    }

    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    func testNoCoveredClaimForARowPushedOutOfItsContainer() {
        let elements = tree(rowY: 420)   // 容器は 100..400。行は丸ごと外
        let hint = StepExecutor.coveringHint(element: elements[1], elements: elements, screen: screen, isAndroid: false, framework: nil)
        XCTAssertEqual(hint, "")
    }

    func testStillCoveredClaimForARowInsideItsContainer() {
        let elements = tree(rowY: 350)   // 容器の内側
        let hint = StepExecutor.coveringHint(element: elements[1], elements: elements, screen: screen, isAndroid: false, framework: nil)
        XCTAssertTrue(hint.contains("overlaps that of #echo_bar"), hint)
    }

    /// 重なり順の材料が無い画面では「覆われている」と断定しない。本物の塗り順(z・塗り順の答え)があれば断定する
    func testCoveredIsClaimedOnlyWhenTheFrontOrderIsKnown() {
        var elements = tree(rowY: 350)
        let unknown = StepExecutor.coveringHint(element: elements[1], elements: elements, screen: screen, isAndroid: false, framework: nil)
        XCTAssertFalse(unknown.contains("covered by"), unknown)
        for i in elements.indices { elements[i].z = i }
        let known = StepExecutor.coveringHint(element: elements[1], elements: elements, screen: screen, isAndroid: false, framework: nil)
        XCTAssertTrue(known.contains("covered by #echo_bar"), known)
        XCTAssertFalse(known.contains("overlaps"), known)
        // Android の Flutter・Compose の z は塗り順ではない = 材料にしない
        let selfDrawn = CoveringHint.coveringHintResult(element: elements[1], elements: elements, screen: screen,
                                                        isAndroid: true, framework: .compose)
        XCTAssertTrue(selfDrawn.hint.contains("overlaps that of #echo_bar"), selfDrawn.hint)
    }

    /// 検証の失敗文は何も撃っていないので「操作が吸われた」と言わない(事実は覆っている要素の名指しだけ)
    func testHintDoesNotClaimAnInteractionWasSwallowed() {
        let elements = tree(rowY: 350)
        let hint = StepExecutor.coveringHint(element: elements[1], elements: elements, screen: screen, isAndroid: false, framework: nil)
        XCTAssertFalse(hint.contains("swallowed"), hint)
    }

    /// Android の Flutter の同じウィンドウでは覆いを名指さない(括弧書き全体を出さない)。疑いの判定は変えず、抑止を報告する
    func testHintOmittedForFlutterButNotForOtherApps() {
        let elements = tree(rowY: 350)
        let flutter = CoveringHint.coveringHintResult(element: elements[1], elements: elements, screen: screen,
                                                      isAndroid: true, framework: .flutter)
        XCTAssertEqual(flutter.hint, "")
        XCTAssertTrue(flutter.namingSuppressed)
        for (isAndroid, fw) in [(true, AppUIFramework.compose), (true, nil), (false, .flutter)] as [(Bool, AppUIFramework?)] {
            let r = CoveringHint.coveringHintResult(element: elements[1], elements: elements, screen: screen,
                                                    isAndroid: isAndroid, framework: fw)
            XCTAssertTrue(r.hint.contains("overlaps that of #echo_bar"), r.hint)
            XCTAssertFalse(r.namingSuppressed)
        }
    }
}
