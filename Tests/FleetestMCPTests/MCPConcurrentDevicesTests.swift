// 別のデバイスへの呼び出しは並行・同じデバイスと宛先の決まらない呼び出しは到着順(MCPServer+Concurrency.swift)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPConcurrentDevicesTests: XCTestCase {
    private typealias Queue = CallQueue<String>

    /// 呼び出しの名前 "A1" の先頭の文字がデバイス・"X" は単独
    private static func lane(_ item: String) -> Queue.Lane {
        item.hasPrefix("X") ? .exclusive : .device(String(item.prefix(1)))
    }

    private func start(_ queue: inout Queue) -> [String] { queue.takeStartable(lane: Self.lane).map(\.item) }

    func testDifferentDevicesStartTogetherAndTheSameDeviceWaitsItsTurn() {
        var queue = Queue()
        for item in ["A1", "A2", "B1", "A3"] { queue.add(item) }
        XCTAssertEqual(start(&queue), ["A1", "B1"])
        XCTAssertEqual(start(&queue), [])
        queue.finish(0)
        XCTAssertEqual(start(&queue), ["A2"], "同じデバイスは到着順に1つずつ")
        queue.finish(1)
        XCTAssertEqual(start(&queue), ["A3"])
        queue.finish(2)
        queue.finish(3)
        XCTAssertTrue(queue.isIdle)
    }

    /// 宛先の決まらない呼び出しは、前が全部終わるまで始めず、後ろにも追い越させない
    func testAnExclusiveCallIsABarrier() {
        var queue = Queue()
        for item in ["A1", "X1", "B1"] { queue.add(item) }
        XCTAssertEqual(start(&queue), ["A1"])
        queue.finish(0)
        XCTAssertEqual(start(&queue), ["X1"])
        XCTAssertEqual(start(&queue), [], "単独の呼び出しの間は何も始めない")
        queue.finish(1)
        XCTAssertEqual(start(&queue), ["B1"])
    }

    /// 宛先は始める直前に決める(前の呼び出しが接続を作った後は、待っていた呼び出しも並行に走れる)
    func testTheLaneIsDecidedWhenTheCallStarts() {
        var queue = Queue()
        for item in ["X1", "A1", "B1"] { queue.add(item) }
        XCTAssertEqual(queue.takeStartable { _ in .exclusive }.map(\.item), ["X1"])
        queue.finish(0)
        XCTAssertEqual(start(&queue), ["A1", "B1"])
    }

    // MARK: - 宛先の決め方

    private func server() -> MCPServer {
        let server = MCPServer(write: { _ in }, makeDriver: { _ in FakeDriver() }, recordSnapshot: { _, _, _ in })
        connect(server, "direct:ios:8123:") { $0.udid = .some("UDID-A"); $0.connectedPort = 8123 }
        connect(server, "direct:ios:8124:") { $0.udid = .some("UDID-B"); $0.connectedPort = 8124 }
        connect(server, "direct:android:0:emulator-5554") { $0.connectedAndroidSerial = "emulator-5554" }
        connect(server, "profile::p:") { $0.udid = .some("UDID-A"); $0.connectedPort = 8123 }
        return server
    }

    private func connect(_ server: MCPServer, _ key: String, _ fill: (inout DeviceSession) -> Void) {
        var session = DeviceSession()
        session.driver = FakeDriver()
        fill(&session)
        server.sessions[key] = session
    }

    func testLaneNamesTheDeviceOfAConnectedExplicitTarget() {
        let server = server()
        let a: CallQueue<[String: Any]>.Lane = .device("ios:UDID-A")
        XCTAssertEqual(server.callLane(tool: "ft_tap", arguments: ["port": 8123]), a)
        XCTAssertEqual(server.callLane(tool: "ft_tap", arguments: ["udid": "UDID-A"]), a, "udid でも port でも同じデバイス")
        XCTAssertEqual(server.callLane(tool: "ft_batch", arguments: ["profile": "p"]), a, "profile でも同じデバイス")
        XCTAssertEqual(server.callLane(tool: "ft_snapshot", arguments: ["serial": "emulator-5554"]), .device("android:emulator-5554"))
        XCTAssertEqual(server.callLane(tool: "ft_tap", arguments: ["udid": "UDID-A", "port": 8123]), a)
    }

    func testAnythingUncertainRunsAlone() {
        let server = server()
        let uncertain: [(String, [String: Any])] = [
            ("ft_tap", [:]),                                    // 宛先の省略
            ("ft_tap", ["port": 8130]),                         // まだ接続していない
            ("ft_tap", ["udid": "UDID-C"]),
            ("ft_tap", ["udid": "UDID-B", "port": 8123]),       // 食い違い
            ("ft_snapshot", ["serial": "emulator-5556"]),
            ("ft_run_scenario", ["udid": "UDID-A"]),            // ビルドとプロジェクトに触る
            ("ft_list_devices", [:]), ("ft_run_status", ["waitSeconds": 50]),
        ]
        for (tool, args) in uncertain {
            XCTAssertEqual(server.callLane(tool: tool, arguments: args), .exclusive, "\(tool) \(args)")
        }
        connect(server, "direct:ios:8125:") { $0.connectedPort = 8125 }
        XCTAssertEqual(server.callLane(tool: "ft_tap", arguments: ["port": 8125]), .exclusive, "どの機か分からない接続")
        XCTAssertEqual(server.callLane(tool: "ft_tap", arguments: nil), .exclusive)
        connect(server, "direct:android:0:192.0.2.1:5555") { $0.connectedAndroidSerial = "192.0.2.1:5555" }
        XCTAssertNotNil(server.sessions[MCPServer.sessionKey(["serial": "192.0.2.1:5555"])]?.driver)
        XCTAssertEqual(server.callLane(tool: "ft_tap", arguments: ["serial": "192.0.2.1:5555"]), .exclusive, "USB の serial の別名でありうる")
    }

    /// 並行の表は実在するデバイスのツールだけ
    func testConcurrentToolsAreDeviceTools() {
        for tool in MCPServer.concurrentTools { XCTAssertTrue(MCPServer.holdsDeviceLease(tool), tool) }
        XCTAssertFalse(MCPServer.concurrentTools.contains("ft_run_scenario"))
    }

    func testTheKillSwitchIsOnlyZero() {
        XCTAssertTrue(MCPServer.concurrentDevicesEnabled(fromEnvironment: nil))
        XCTAssertTrue(MCPServer.concurrentDevicesEnabled(fromEnvironment: "1"))
        XCTAssertFalse(MCPServer.concurrentDevicesEnabled(fromEnvironment: "0"))
    }

    // MARK: - 要求の流れから通す

    /// **2台への呼び出しは重なり、同じデバイスの2件は重ならない**。EOF の後も、届いた要求には全部答える
    func testServeOverlapsDifferentDevicesOnly() async throws {
        let result = try await serveTwoDevices(concurrent: true)
        XCTAssertEqual(Set(result.replies), [1, 2, 3])
        XCTAssertTrue(result.devices, "別のデバイスの呼び出しが重ならなかった")
        XCTAssertFalse(result.sameDevice, "同じデバイスの呼び出しが重なった")
        // サーバの状態に排他が無いので、答えを組み立てる側は必ず直列の列の上(待ちから戻った後も)
        XCTAssertEqual(result.queues, [SerialTaskExecutor.label])
    }

    /// 無効スイッチ: 全部を到着順に1つずつ
    func testServeRunsOneAtATimeWhenDisabled() async throws {
        let result = try await serveTwoDevices(concurrent: false)
        XCTAssertEqual(result.replies, [1, 2, 3])
        XCTAssertFalse(result.devices)
    }

    /// 注記の名前空間は呼び出しごと(同時に走る別のデバイスの呼び出しに書き換えられない)
    func testNoteScopeBelongsToTheCall() {
        let server = server()
        MCPServer.$currentCallID.withValue(1) { server.noteScope = "A" }
        MCPServer.$currentCallID.withValue(2) { server.noteScope = "B" }
        MCPServer.$currentCallID.withValue(1) { XCTAssertEqual(server.noteScope, "A") }
    }

    private func serveTwoDevices(concurrent: Bool) async throws
        -> (replies: [Int], devices: Bool, sameDevice: Bool, queues: Set<String>) {
        let queues = LockedValue<Set<String>>([])
        let replies = LockedValue<[Int]>([])
        let active = LockedValue<[String: Int]>([:])
        let overlapped = LockedValue<(devices: Bool, sameDevice: Bool)>((false, false))
        let seen = LockedValue<Set<String>>([])
        let server = MCPServer(write: { data in
            guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let id = object["id"] as? Int else { return }
            replies.withLock { $0.append(id) }
            queues.withLock { _ = $0.insert(String(cString: __dispatch_queue_get_label(nil))) }
        }, makeDriver: { args in
            let driver = FakeDriver()
            let name = (args["port"] as? Int).map(String.init) ?? "?"
            driver.onSnapshotAwait = {
                active.withLock { $0[name, default: 0] += 1 }
                seen.withLock { _ = $0.insert(name) }
                // もう1台が入ってくるのを待つ(上限 0.5 秒。1つずつ処理する作りなら来ないまま尽きる)
                for _ in 0..<50 where seen.withLock({ $0.count }) < 2 { try? await Task.sleep(for: .milliseconds(10)) }
                let now = active.withLock { $0 }
                overlapped.withLock {
                    if now.values.filter({ $0 > 0 }).count == 2 { $0.devices = true }
                    if now.values.contains(where: { $0 > 1 }) { $0.sameDevice = true }
                }
                active.withLock { $0[name, default: 0] -= 1 }
            }
            return driver
        }, recordSnapshot: { _, _, _ in })
        for (port, udid) in [(8123, "UDID-A"), (8124, "UDID-B")] {
            connect(server, "direct:ios:\(port):") { $0.udid = .some(udid); $0.connectedPort = UInt16(port) }
        }
        let pipe = Pipe()
        for (id, port) in [(1, 8123), (2, 8123), (3, 8124)] {
            pipe.fileHandleForWriting.write(Data(
                #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"ft_snapshot","arguments":{"port":\#(port)}}}"#.utf8) + [0x0A])
        }
        try pipe.fileHandleForWriting.close()
        let stream = try XCTUnwrap(fdopen(dup(pipe.fileHandleForReading.fileDescriptor), "r"))
        defer { fclose(stream) }
        await server.serve(stream, concurrent: concurrent)
        return (replies.value, overlapped.value.devices, overlapped.value.sameDevice, queues.value)
    }
}
