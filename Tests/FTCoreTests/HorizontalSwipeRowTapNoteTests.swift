// 枠なしの横の払いの始点が、縦の向きだけを申告する一覧の中の押せる行の上か(`ScrollStartCover.rowUnderHorizontalStart`)
import XCTest
@testable import FTCore

final class HorizontalSwipeRowTapNoteTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)

    private func el(_ ref: Int, _ id: String, _ frame: FTRect, depth: Int, clickable: Bool? = nil,
                    scrollable: Bool? = nil, actions: [String]? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable, scrollActions: actions, clickable: clickable)
    }

    /// E2E-RN の Android の実測: 縦の一覧 `#list_rows`(申告 forward/down)の行の上に横の払いの既定の始点(0.8・中央の高さ)が落ちる
    private func tree(listActions: [String]?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [
            el(1, "root", screen, depth: 0),
            el(2, "list_rows", FTRect(x: 48, y: 745, width: 1184, height: 1561), depth: 1, scrollable: true, actions: listActions),
            el(3, "row_04", FTRect(x: 48, y: 1380, width: 1184, height: 168), depth: 2, clickable: true),
            el(4, "carousel_tags", FTRect(x: 48, y: 2330, width: 1184, height: 180), depth: 1, scrollable: true,
               actions: ["forward", "right"]),
        ], truncatedCount: 0)
    }

    func testRowInAVerticalOnlyListIsNamed() {
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .left, intent: .search, screen: screen)
        XCTAssertEqual(ScrollStartCover.rowUnderHorizontalStart(in: tree(listActions: ["forward", "down"]), at: start)?.ref, 3)
        XCTAssertNil(ScrollStartCover.rowUnderHorizontalStart(in: tree(listActions: ["forward", "left", "right"]), at: start),
                     "横にも送れる一覧の行は言わない")
        XCTAssertNil(ScrollStartCover.rowUnderHorizontalStart(in: tree(listActions: nil), at: start), "向きを申告しない一覧は言わない")
        XCTAssertNil(ScrollStartCover.rowUnderHorizontalStart(in: tree(listActions: ["forward", "down"]), at: (x: 640, y: 2400)),
                     "始点が行の外")
    }

    /// 固定コーパスの全数(Android・左右の既定の始点)。基準(2026-11-30 に見た): 縦の一覧の行の上に横の始点が落ちる E2EY-Flutter の
    /// 隠れるバーの画面だけ(同じ形)。増えたら1件ずつ見てから変える
    func testRealAppCorpus() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("and-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var named: [String] = []
        for file in files {
            let s = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for finger in [FTSwipeDirection.left, .right] {
                let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .search, screen: s.screen)
                if let row = ScrollStartCover.rowUnderHorizontalStart(in: s, at: start) {
                    named.append("\(file.lastPathComponent) \(finger.rawValue): \(TapTargetGeometry.describe(row))")
                }
            }
        }
        XCTAssertEqual(named, ["and-flutter_hide_bars.json left: #row_h_03", "and-flutter_hide_bars.json right: #row_h_03"],
                       named.joined(separator: "\n"))
    }
}
