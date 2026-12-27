// ft_tap・ft_long_press は行の幅いっぱいのスイッチで中のスイッチを押す(DSL と同じ `NestedSwitch`)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPNestedSwitchTests: XCTestCase {

    private func make() -> (MCPServer, FakeDriver) {
        let fake = FakeDriver()
        fake.foregroundBundleID = "com.example.app"
        fake.snapshotResponse.elements = [
            ElementInfo(ref: 1, type: "switch", identifier: "sw_all_day", label: "終日", value: "0", placeholder: nil,
                        enabled: true, frame: FTRect(x: 36, y: 621, width: 330, height: 28), depth: 2),
            ElementInfo(ref: 2, type: "switch", identifier: nil, label: nil, value: "0", placeholder: nil,
                        enabled: true, frame: FTRect(x: 305, y: 620, width: 63, height: 28), depth: 3),
        ]
        let server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        return (server, fake)
    }

    private func run(_ server: MCPServer, _ tool: String, _ args: [String: Any]) async throws -> String {
        _ = try await server.call(tool: "ft_snapshot", args: args.filter { $0.key == "platform" })
        return try await server.call(tool: tool, args: args)
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func refCalls(_ fake: FakeDriver) -> [String] {
        fake.calls.filter { $0.hasPrefix("tap(ref:") || $0.hasPrefix("press(ref:") }
    }

    func testTapByRefAndSelectorPressesTheInnerSwitch() async throws {
        for args: [String: Any] in [["ref": 1], ["selector": "#sw_all_day"]] {
            let (server, fake) = make()
            let text = try await run(server, "ft_tap", args)
            XCTAssertEqual(refCalls(fake), ["tap(ref:2)"], "\(args)")
            XCTAssertTrue(text.contains("touched the switch control inside"), text)
        }
    }

    func testLongPressPressesTheInnerSwitch() async throws {
        let (server, fake) = make()
        let text = try await run(server, "ft_long_press", ["ref": 1])
        XCTAssertEqual(refCalls(fake).count, 1, "\(fake.calls)")
        XCTAssertTrue(refCalls(fake).first?.hasPrefix("press(ref:2") == true, "\(fake.calls)")
        XCTAssertTrue(text.contains("touched the switch control inside"), text)
    }

    func testAndroidPressesTheNamedElement() async throws {
        let (server, fake) = make()
        let text = try await run(server, "ft_tap", ["ref": 1, "platform": "android"])
        XCTAssertEqual(refCalls(fake), ["tap(ref:1)"], "\(fake.calls)")
        XCTAssertFalse(text.contains("switch control inside"), text)
    }

    func testDoubleTapPressesTheInnerSwitch() async throws {
        let (server, fake) = make()
        let text = try await run(server, "ft_double_tap", ["ref": 1])
        XCTAssertTrue(fake.calls.contains("doubleTap(x:336.5,y:634.0)"), "\(fake.calls)")
        XCTAssertTrue(text.contains("touched the switch control inside [1]"), text)
        XCTAssertEqual(fake.doubleTapScopeRef, 2, "注入の直前の確かめに使う ref(押す相手)")
        let (android, androidFake) = make()
        _ = try await run(android, "ft_double_tap", ["ref": 1, "platform": "android"])
        XCTAssertTrue(androidFake.calls.contains("doubleTap(x:201.0,y:635.0)"), "\(androidFake.calls)")
    }
}
