// 申告の無い木(XCUITest)で、前面の sheet の外を探す探索を払う前に断る判定。木は E2EX-iOS の確認ダイアログの実物の形(Tests/Fixtures/TreeCoverageTrees/ios-action-sheet.json)。
// 破ると: sheet を出したまま裏の対象を `scroll:` で探すと、払いが sheet を閉じて裏の対象を押し、注記なしの緑になる

import XCTest
@testable import FTCore

final class FrontSheetGateTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let sheetFrame = FTRect(x: 81, y: 62, width: 240, height: 136)

    private func el(_ type: String, id: String? = nil, label: String? = nil, _ frame: FTRect, ref: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
    }

    private func tree(_ extra: [ElementInfo] = [], sheetType: String = "sheet", modal: ModalScopeCover? = nil) -> SnapshotResponse {
        var s = SnapshotResponse(sessionBundleID: nil, screen: screen,
                                 elements: [el(sheetType, sheetFrame, ref: 1),
                                            el("scrollView", FTRect(x: 81, y: 62, width: 240, height: 136), ref: 2),
                                            el("button", label: "写真を撮る", FTRect(x: 97, y: 78, width: 208, height: 48), ref: 3)] + extra,
                                 truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
        s.modalScope = modal
        return s
    }

    func testTargetNotInTreeBehindSheetIsRefused() {
        XCTAssertEqual(FrontSheetGate.verdict(tree(), target: nil, namedContainer: nil), .refuse(sheet: sheetFrame, target: nil))
    }

    func testTargetInTreeOutsideSheetIsRefusedWithItsFrame() {
        let behind = el("button", id: "btn_alert", FTRect(x: 20, y: 400, width: 100, height: 44), ref: 4)
        XCTAssertEqual(FrontSheetGate.verdict(tree([behind]), target: behind, namedContainer: nil), .refuse(sheet: sheetFrame, target: behind.frame))
    }

    // MARK: 反例

    func testTargetInsideSheetIsNotRefused() {
        let inside = tree().elements[2]
        XCTAssertEqual(FrontSheetGate.verdict(tree(), target: inside, namedContainer: nil), .clear)
    }

    func testNamedContainerInsideSheetIsNotRefused() {
        XCTAssertEqual(FrontSheetGate.verdict(tree(), target: nil, namedContainer: FTRect(x: 81, y: 62, width: 240, height: 136)), .clear)
        XCTAssertEqual(FrontSheetGate.verdict(tree(), target: nil, namedContainer: FTRect(x: 90, y: 70, width: 200, height: 100)), .clear)
    }

    func testNamedContainerOutsideSheetIsRefused() {
        XCTAssertEqual(FrontSheetGate.verdict(tree(), target: nil, namedContainer: FTRect(x: 0, y: 300, width: 402, height: 500)),
                       .refuse(sheet: sheetFrame, target: nil))
    }

    func testNoSheetInTreeIsNotRefused() {
        XCTAssertEqual(FrontSheetGate.verdict(tree(sheetType: "other"), target: nil, namedContainer: nil), .clear)
    }

    /// アプリ自身のアラートは `AlertTreeScope` の領分(この関所は重ねない)
    func testAlertTypeIsNotThisGate() {
        XCTAssertEqual(FrontSheetGate.verdict(tree(sheetType: "alert"), target: nil, namedContainer: nil), .clear)
    }

    /// 申告のあるモーダルは `searchesOutsideModalScope` の関所が見る
    func testSnapshotWithModalScopeIsLeftToTheDeclaredGate() {
        let scope = ModalScopeCover(droppedCount: 1, frames: [sheetFrame])
        XCTAssertEqual(FrontSheetGate.verdict(tree(modal: scope), target: nil, namedContainer: nil), .clear)
    }

    func testSheetOutsideTheScreenOrEmptyIsNotFront() {
        var s = tree()
        s.elements[0] = el("sheet", FTRect(x: 0, y: 900, width: 402, height: 100), ref: 1)
        XCTAssertNil(FrontSheetGate.frontSheet(in: s))
        s.elements[0] = el("sheet", FTRect(x: 81, y: 62, width: 0, height: 0), ref: 1)
        XCTAssertNil(FrontSheetGate.frontSheet(in: s))
    }

    func testRefusalWordingNamesTheSheetAndSaysNothingWasSwiped() {
        let text = FrontSheetGate.refusal(headline: "did not find", locator: "id=btn_alert", sheet: sheetFrame)
        XCTAssertTrue(text.contains("(81,62 240x136)") || text.contains("81,62"), text)
        XCTAssertTrue(text.contains("nothing was swiped"), text)
        XCTAssertTrue(text.contains("close it first"), text)
    }
}
