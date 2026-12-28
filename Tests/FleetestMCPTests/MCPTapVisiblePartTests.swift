// ft_tap(ref): 容器の縁で半分切れた行(frame の中心が容器の外)は、スクロールせず見えている部分の点を撃つ。
// 判定は DSL と共有の `TapTargetGeometry.visibleTapRect`。見えている部分が無ければ従来どおり ref で撃つ。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPTapVisiblePartTests: XCTestCase {

    private func element(_ ref: Int, id: String, frame: FTRect, type: String = "clickable", depth: Int = 2) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth)
    }

    /// 容器 y=100..500。同じ深さの行を中に1つ添える(容器の推測が兄弟2つ以上を要求する)
    private func make(rowY: Double) -> (MCPServer, FakeDriver) {
        let fake = FakeDriver()
        fake.foregroundBundleID = "com.example.app"
        fake.snapshotResponse.elements = [
            element(1, id: "list", frame: FTRect(x: 0, y: 100, width: 300, height: 400), type: "scrollable", depth: 1),
            element(2, id: "row_inside", frame: FTRect(x: 0, y: 110, width: 300, height: 100)),
            element(3, id: "row_cut", frame: FTRect(x: 0, y: rowY, width: 300, height: 100)),
        ]
        let server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        return (server, fake)
    }

    private func tap(_ server: MCPServer, ref: Int) async throws -> String {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        return try await server.call(tool: "ft_tap", args: ["ref": ref])
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    func testHalfCutRowIsTappedAtTheVisiblePart() async throws {
        // 行 y=460..560、容器の下端 500 → 見えているのは 460..500(40pt)・frame の中心 510 は容器の外
        let (server, fake) = make(rowY: 460)
        let text = try await tap(server, ref: 3)
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("tap(x:150.0,y:480.0)") }, "\(fake.calls)")
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(ref:") }, "\(fake.calls)")
        XCTAssertTrue(text.contains("the visible part was tapped at (150, 480)"), text)
        XCTAssertFalse(fake.calls.contains { $0.contains("swipe") || $0.contains("drag") }, "スクロールしない: \(fake.calls)")
    }

    /// めくられる途中のカレンダー: 枠が続けて同じになってから、その枠の見えている部分を押す(読んだ時の点は隣の日)
    func testAMovingCutRowIsTappedWhereItStops() async throws {
        let (server, fake) = make(rowY: 440)
        func tree(_ y: Double) -> SnapshotResponse { let r = make(rowY: y).1.snapshotResponse; return r }
        fake.scriptedSnapshots = [tree(455), tree(455), tree(465), tree(470), tree(470)]
        let text = try await tap(server, ref: 3)
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("tap(x:150.0,y:485.0)") }, "\(fake.calls) \(text)")
    }

    /// 読み直すと容器の外へ出切っていた行は押さない(枠の中心は容器の外の別の物の上)
    func testARowThatLeftTheContainerWhenReadAgainIsNotTapped() async throws {
        let (server, fake) = make(rowY: 460)
        func tree(_ y: Double) -> SnapshotResponse {
            var r = make(rowY: y).1.snapshotResponse
            r.elements[0].scrollable = true
            return r
        }
        fake.scriptedSnapshots = [tree(460), tree(460), tree(520), tree(520), tree(520)]
        do {
            let text = try await tap(server, ref: 3)
            XCTFail("断るはず: \(text) \(fake.calls)")
        } catch {
            XCTAssertTrue("\(error)".contains("moved completely out of it"), "\(error)")
        }
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(") }, "\(fake.calls)")
    }

    func testRowWithCentreInsideIsTappedByRef() async throws {
        // 行 y=420..520 → 中心 470 は容器の中
        let (server, fake) = make(rowY: 420)
        let text = try await tap(server, ref: 3)
        XCTAssertTrue(fake.calls.contains { $0.hasPrefix("tap(ref:") }, "\(fake.calls)")
        XCTAssertFalse(text.contains("visible part was tapped"), text)
    }

    func testNoVisiblePartKeepsTheRefTap() async throws {
        // 行 y=495..595 → 見えているのは 5pt(床未満)= 従来どおり ref
        let (server, fake) = make(rowY: 495)
        let text = try await tap(server, ref: 3)
        XCTAssertFalse(text.contains("visible part was tapped"), text)
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("tap(x:") }, "\(fake.calls)")
    }

    /// ブリッジが申告した可視域(中心が外)で寄せる前にも、別の層の覆いの確かめを通す(DSL の tap と同じ順)。
    /// 申告は兄弟の覆いを数えない = 覆いに届かないと言い切れたら撃たない・答えが無ければ申告の可視域を撃つ
    func testDeclaredVisiblePartStillPassesTheCoverCheck() async throws {
        func sheet(_ fake: FakeDriver) {
            var target = element(2, id: "row_main_07", frame: FTRect(x: 0, y: 400, width: 402, height: 60), type: "button")
            target.visibleFrame = FTRect(x: 0, y: 440, width: 402, height: 20)
            fake.snapshotResponse.screen = FTRect(x: 0, y: 0, width: 402, height: 874)
            fake.snapshotResponse.elements = [
                element(1, id: "list_main", frame: FTRect(x: 0, y: 0, width: 402, height: 874), type: "other", depth: 1),
                target,
                element(3, id: "list_queue", frame: FTRect(x: 0, y: 300, width: 402, height: 574), type: "other", depth: 1),
                element(4, id: "queue_row_03", frame: FTRect(x: 0, y: 380, width: 402, height: 60), type: "button"),
            ]
            fake.snapshotResponse.elements[0].scrollable = true
            fake.snapshotResponse.elements[2].scrollable = true
        }
        let (refusing, refusingFake) = make(rowY: 0)
        sheet(refusingFake)
        refusingFake.hitTestAnswer = .hittable(false)
        do {
            let text = try await tap(refusing, ref: 2)
            XCTFail("断るはず: \(text) \(refusingFake.calls)")
        } catch {
            XCTAssertTrue("\(error)".contains("refusing tap"), "\(error)")
        }
        XCTAssertFalse(refusingFake.calls.contains { $0.hasPrefix("tap(") }, "\(refusingFake.calls)")

        let (firing, firingFake) = make(rowY: 0)
        sheet(firingFake)
        let firedText = try await tap(firing, ref: 2)
        XCTAssertTrue(firedText.contains("XCUITest reports the element's frame centre as cut off"), firedText)
        XCTAssertTrue(firingFake.calls.contains { $0.hasPrefix("tap(x:201.0,y:450.0)") }, "\(firingFake.calls)")
    }
}
