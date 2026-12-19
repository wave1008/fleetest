// iOS の slowDrag(`RestingDrag.requested`)が `/drag` と `/systemui/drag` の本文に経路(`DragRequest.path`)を載せることの固定。
// 載らなくなると探索の寄せ・逆走査が一定の遅さ(最長 3 秒)へ黙って戻る —— 結果は緑のままなので、ここか実測でしか気付けない。
// 逆に頼まれていないドラッグ(DSL の swipePointToPoint・MCP の ft_drag)に載ると、指定の duration を無視して速く動かす

import XCTest
@testable import FTBridgeClient
import FTCore

final class RestingDragWireTests: XCTestCase {
    private enum Failure: Error { case noBody }

    private func sent(_ route: String, resting: Bool, distance: Double = 400, duration: Double = 3) async throws -> DragRequest {
        let stub = try BodyRecordingStubServer()
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await RestingDrag.$requested.withValue(resting) {
            if route == "/drag" {
                try await client.drag(fromX: 200, fromY: 600, toX: 200, toY: 600 - distance, pressSeconds: 0.15, durationSeconds: duration)
            } else {
                try await client.systemUIDrag(fromX: 200, fromY: 600, toX: 200, toY: 600 - distance, pressSeconds: 0.15, durationSeconds: duration)
            }
        }
        guard let raw = stub.body(for: "POST \(route)"), let data = raw.data(using: .utf8) else { throw Failure.noBody }
        return try JSONDecoder().decode(DragRequest.self, from: data)
    }

    func testRestingDragCarriesThePathOnBothRoutes() async throws {
        for route in ["/drag", "/systemui/drag"] {
            let request = try await sent(route, resting: true)
            let path = try XCTUnwrap(request.path, "\(route): 経路が載っていない = 一定の遅さのまま")
            XCTAssertEqual(path.first?.y, 600, "\(route): 経路は始点から")
            XCTAssertEqual(path.last?.y, 200, "\(route): 経路は終点で止まる")
            XCTAssertLessThan(path.last?.t ?? 99, 3, "\(route): 一定の遅さより短い")
            XCTAssertEqual(request.duration, 3, "\(route): 縮退先の一定の速さも併せて送る")
        }
    }

    func testOrdinaryDragCarriesNoPath() async throws {
        for route in ["/drag", "/systemui/drag"] {
            let request = try await sent(route, resting: false)
            XCTAssertNil(request.path, "\(route): 頼まれていないドラッグに経路が載ると指定の duration を無視する")
        }
    }

    /// 短いドラッグは一定の遅さのほうが速いので経路を載せない(`RestingDrag.points` が nil)
    func testShortRestingDragStaysLinear() async throws {
        let request = try await sent("/drag", resting: true, distance: 60, duration: 0.6)
        XCTAssertNil(request.path)
    }
}
