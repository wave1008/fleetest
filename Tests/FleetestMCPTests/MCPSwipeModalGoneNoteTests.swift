// 座標なしの ft_swipe の前(直近の ft_snapshot の控え)に前面にあったダイアログが、snapshotAfter の木で消えていたら注記する(DR-311)。
// 判定は FTCore の `FrontModalWatch`(DSL と共有)・文言は MCP のもの。読みを足さないので、控えか後の木が無ければ言わない
import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPSwipeModalGoneNoteTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 2)
    }
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
    private func snap(_ elements: [ElementInfo], scope: ModalScopeCover? = nil) -> SnapshotResponse {
        var s = SnapshotResponse(sessionBundleID: "app", screen: screen, elements: elements, truncatedCount: 0)
        s.modalScope = scope
        return s
    }
    private var dialog: SnapshotResponse {
        snap([el(1, "dlg_ok", FTRect(x: 100, y: 440, width: 100, height: 40))],
             scope: ModalScopeCover(droppedCount: 2, frames: [FTRect(x: 60, y: 300, width: 280, height: 200)]))
    }
    private var behind: SnapshotResponse {
        snap([el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40)), el(11, "btn_behind", FTRect(x: 16, y: 600, width: 370, height: 44))])
    }

    func testNotesWhenTheDialogInTheLastSnapshotIsGoneAfterTheSwipe() {
        let note = MCPServer.modalGoneAfterSwipeNote(before: dialog, after: behind, isAndroid: false)
        XCTAssertTrue(note.contains("a modal at"), note)
        XCTAssertTrue(note.contains("your last snapshot"), "控えの時点だと言う: \(note)")
        XCTAssertTrue(note.contains("scrollFrame:"), note)
    }

    func testSaysNothingWithoutBothTreesOrWhenTheDialogStays() {
        XCTAssertEqual(MCPServer.modalGoneAfterSwipeNote(before: nil, after: behind, isAndroid: false), "")
        XCTAssertEqual(MCPServer.modalGoneAfterSwipeNote(before: dialog, after: nil, isAndroid: false), "")
        XCTAssertEqual(MCPServer.modalGoneAfterSwipeNote(before: dialog, after: dialog, isAndroid: false), "", "開いたまま")
        XCTAssertEqual(MCPServer.modalGoneAfterSwipeNote(before: behind, after: behind, isAndroid: false), "", "前面に何も無い")
    }

    /// 控えを読んだ後に操作を撃っていたら(ref の ft_tap でダイアログを閉じた等)、その控えを前の木に使わない
    func testBaselineIsDroppedWhenAnActionFollowedTheTree() {
        XCTAssertNotNil(MCPServer.modalWatchBaseline(dialog, sessionActionCount: 3, treeActionCount: 3))
        XCTAssertNil(MCPServer.modalWatchBaseline(dialog, sessionActionCount: 4, treeActionCount: 3), "控えの後に1手撃った")
        XCTAssertNil(MCPServer.modalWatchBaseline(dialog, sessionActionCount: 0, treeActionCount: nil), "世代が無い")
        XCTAssertNil(MCPServer.modalWatchBaseline(nil, sessionActionCount: 0, treeActionCount: 0))
    }
}
