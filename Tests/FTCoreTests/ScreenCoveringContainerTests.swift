import Foundation
import XCTest
@testable import FTCore

final class ScreenCoveringContainerTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1032, height: 1376)
    private let big = CGRect(x: 0, y: 90, width: 1032, height: 1200)

    private func dropped(_ frame: CGRect, id: String?, children: [CGRect]) -> Bool {
        ScreenCoveringContainer.isDropped(frame: frame, screen: screen, identifier: id, scrollChildFrames: { children })
    }

    func testKeepsAnIdentifiedWrapperWhoseDirectChildScrollsTheSameFrame() {
        XCTAssertFalse(dropped(big, id: "list_nested", children: [big]))
        XCTAssertFalse(dropped(big, id: "list_nested", children: [.zero, big.insetBy(dx: 1, dy: 1)]))
    }

    func testDropsAScreenCoveringContainerWithoutAMatchingScrollChild() {
        XCTAssertTrue(dropped(big, id: "screen_root", children: []))
        XCTAssertTrue(dropped(big, id: "screen_root", children: [big.offsetBy(dx: 0, dy: 3)]))
        XCTAssertTrue(dropped(big, id: "screen_root", children: [CGRect(x: 0, y: 90, width: 1032, height: 600)]))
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
