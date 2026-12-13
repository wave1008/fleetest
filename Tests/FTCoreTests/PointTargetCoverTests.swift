// `PointTarget.writableSelector`: キーボード・前面の別ウィンドウ(ブリッジの申告)に覆われた点は、覆いの下の要素のセレクタに写さない。

import XCTest
@testable import FTCore

final class PointTargetCoverTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                         inOverlayWindow: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: 1, inOverlayWindow: inOverlayWindow)
    }

    private func tree(_ elements: [ElementInfo], keyboard: FTRect? = nil, overlays: [FTRect]? = nil) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: elements, truncatedCount: 0, keyboardFrame: keyboard, overlayWindowFrames: overlays)
    }

    private var tab: ElementInfo { element(1, "button", id: "tab_controls", 0, 700, 130, 60) }

    func testPointUnderTheKeyboardIsNotWrittenAsTheElementBeneath() {
        let keyboard = FTRect(x: 0, y: 500, width: 400, height: 300)
        XCTAssertEqual(PointTarget.writableSelector(atX: 60, y: 730, in: tree([tab]))?.selector, "#tab_controls")
        XCTAssertNil(PointTarget.writableSelector(atX: 60, y: 730, in: tree([tab], keyboard: keyboard)))
    }

    func testPointUnderAnOverlayWindowIsNotWrittenAsTheElementBeneath() {
        let overlay = FTRect(x: 0, y: 0, width: 400, height: 800)
        XCTAssertNil(PointTarget.writableSelector(atX: 60, y: 730, in: tree([tab], overlays: [overlay])))
    }

    func testAnElementOfTheOverlayWindowItselfIsStillWritten() {
        let overlay = FTRect(x: 0, y: 0, width: 400, height: 800)
        let ok = element(2, "button", id: "dialog_ok", 100, 700, 200, 50, inOverlayWindow: true)
        XCTAssertEqual(PointTarget.writableSelector(atX: 150, y: 720, in: tree([tab, ok], overlays: [overlay]))?.selector, "#dialog_ok")
    }

    func testPointOutsideTheCoverIsStillWritten() {
        let keyboard = FTRect(x: 0, y: 500, width: 400, height: 300)
        let top = element(2, "button", id: "top", 0, 100, 100, 50)
        XCTAssertEqual(PointTarget.writableSelector(atX: 50, y: 120, in: tree([top, tab], keyboard: keyboard))?.selector, "#top")
    }
}
