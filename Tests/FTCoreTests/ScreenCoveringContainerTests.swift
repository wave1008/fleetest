import Foundation
import XCTest
@testable import FTCore

final class ScreenCoveringContainerTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1032, height: 1376)
    private let big = CGRect(x: 0, y: 90, width: 1032, height: 1200)

    private func dropped(_ frame: CGRect, id: String?, children: [CGRect]) -> Bool {
        ScreenCoveringContainer.isDropped(frame: frame, screen: screen, identifier: id, scrollChildFrames: { children })
    }

    func testKeepsAnIdentifiedFullScreenWrapperWhoseDirectChildScrollsTheSameFrame() {
        XCTAssertFalse(dropped(screen, id: "list_nested", children: [screen]))
        XCTAssertFalse(dropped(screen, id: "list_nested", children: [.zero, screen.insetBy(dx: 1, dy: 1)]))
    }

    func testDropsAnIdentifiedContainerCoveringTheWholeScreen() {
        XCTAssertTrue(dropped(screen, id: "screen_root", children: []))
        XCTAssertTrue(dropped(screen.insetBy(dx: 0, dy: 1), id: "screen_root", children: []))
        XCTAssertTrue(dropped(screen.insetBy(dx: -40, dy: -40), id: "screen_root", children: []), "はみ出す枠")
        XCTAssertTrue(dropped(screen, id: "screen_root", children: [screen.offsetBy(dx: 0, dy: 3)]))
        XCTAssertTrue(dropped(screen, id: "screen_root", children: [CGRect(x: 0, y: 90, width: 1032, height: 600)]))
    }

    /// 上下に固定の高さの帯がある画面の面は、背の高い機種ほど割合が上がる。割合で落とすと同じ `#id` が iPad でだけ消える
    func testKeepsAnIdentifiedContentAreaWhateverItsShareOfTheScreen() {
        XCTAssertFalse(dropped(CGRect(x: 0, y: 112, width: 1032, height: 1196), id: "pad_map", children: []))
        XCTAssertFalse(dropped(CGRect(x: 0, y: 40, width: 1032, height: 1336), id: "list_queue", children: []))
    }

    func testDropsAnUnidentifiedContainerEvenWithAMatchingScrollChild() {
        XCTAssertTrue(dropped(big, id: nil, children: [big]))
        XCTAssertTrue(dropped(big, id: "", children: [big]))
    }

    func testKeepsSmallContainersWithoutAskingForChildren() {
        XCTAssertFalse(ScreenCoveringContainer.isDropped(
            frame: CGRect(x: 0, y: 0, width: 1032, height: 1000), screen: screen, identifier: nil,
            scrollChildFrames: { XCTFail("children queried"); return [] }))
    }

    func testToleranceMatchesTheHostMerge() {
        XCTAssertEqual(Double(ScreenCoveringContainer.frameTolerance), SnapshotDedupe.frameTolerance)
    }

    func testTheKeptPairIsMergedByTheHost() {
        func element(_ ref: Int, type: String, id: String?, scrollable: Bool?) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 90, width: 1032, height: 1200), depth: ref, scrollable: scrollable)
        }
        XCTAssertFalse(dropped(big, id: "list_nested", children: [big]))
        let merged = SnapshotDedupe.wrapperScrollMerge([
            element(1, type: "other", id: "list_nested", scrollable: nil),
            element(2, type: "scrollView", id: nil, scrollable: true),
        ])
        XCTAssertEqual(merged.map(\.identifier), ["list_nested"])
        XCTAssertEqual(merged.first?.scrollable, true)
        XCTAssertEqual(merged.first?.type, "scrollView")
    }

    /// ブリッジは SPM の外なので、両方が共有の判定を通ることはソースで固定する
    func testBothIOSBridgesUseTheSharedJudgment() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for path in ["InAppBridge/Sources/InAppSnapshot.swift",
                     "Runner/FleetestRunnerUITests/BridgeRouter+Snapshot.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            XCTAssertTrue(source.contains("ScreenCoveringContainer.isDropped("), path)
            XCTAssertFalse(source.contains("0.85"), path)
        }
    }
}
