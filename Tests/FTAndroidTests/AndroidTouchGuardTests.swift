// ref のタップ・長押しは guardRef を添えて撃ち、ブリッジの stale-ref の断りを撃ち直せる形で返すこと。
// ブリッジ側は注入の前に確かめること(Java はここから実行できないのでソースの順で固定する)。

import Darwin
import FTBridgeClient
import FTCore
import XCTest
@testable import FTAndroid

final class AndroidTouchGuardTests: XCTestCase {
    private var serial: String!

    override func setUp() {
        serial = "guard-\(UUID().uuidString.prefix(8))"
    }

    override func tearDown() {
        AndroidDriver.bridgeLock.lock()
        AndroidDriver.bridgeRegistry[serial] = nil
        AndroidDriver.bridgeLock.unlock()
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-android-\(serial!).json"))
    }

    private var snapshot: SnapshotResponse {
        let element = ElementInfo(ref: 1, type: "button", identifier: "msg_79", label: "79", value: nil,
                                  placeholder: nil, enabled: true,
                                  frame: FTRect(x: 10, y: 20, width: 100, height: 40), depth: 1)
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2400),
                                elements: [element], truncatedCount: 0)
    }

    private func driver(_ stub: GuardStubBridge) -> AndroidDriver {
        let driver = AndroidDriver(serial: serial, adbPath: "/usr/bin/false")
        AndroidDriver.bridgeLock.lock()
        AndroidDriver.bridgeRegistry[serial] = .active(BridgeClient(port: stub.port, timeoutSeconds: 5, token: ""))
        AndroidDriver.bridgeLock.unlock()
        driver.syncLocalState(from: snapshot)
        return driver
    }

    private func body(_ request: GuardStubBridge.Request) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(request.body.utf8)) as? [String: Any])
    }

    func testRefTouchSendsTheRefToBeChecked() async throws {
        let stub = try GuardStubBridge()
        defer { stub.stop() }
        let driver = driver(stub)
        try await driver.tap(ref: 1)
        try await driver.press(ref: 1, duration: 0.5)
        let requests = stub.requests
        XCTAssertEqual(requests.map(\.line), ["POST /tap", "POST /press"])
        for request in requests {
            let sent = try body(request)
            XCTAssertEqual(sent["guardRef"] as? Int, 1, request.line)
            XCTAssertEqual(sent["x"] as? Double, 60, request.line)
            XCTAssertEqual(sent["y"] as? Double, 40, request.line)
        }
    }

    /// ダブルタップは点で撃つので、相手の ref は `DoubleTapTargetScope` で受ける。点が ref の中心でなければ添えない(見えている部分・帯を避けた点)
    func testDoubleTapSendsTheRefOnlyAtItsCentre() async throws {
        let stub = try GuardStubBridge()
        defer { stub.stop() }
        let driver = driver(stub)
        try await DoubleTapTargetScope.$ref.withValue(1) {
            try await driver.doubleTap(x: 60, y: 40)
            try await driver.doubleTap(x: 60, y: 30)
        }
        try await driver.doubleTap(x: 60, y: 40)
        XCTAssertEqual(stub.requests.map(\.line), Array(repeating: "POST /doubletap", count: 3))
        XCTAssertEqual(try stub.requests.map { try body($0)["guardRef"] as? Int }, [1, nil, nil])
    }

    /// 座標の手は確かめない
    func testCoordinateTouchSendsNoGuard() async throws {
        let stub = try GuardStubBridge()
        defer { stub.stop() }
        let driver = driver(stub)
        try await driver.tap(x: 60, y: 40)
        let sent = try body(try XCTUnwrap(stub.requests.first))
        XCTAssertNil(sent["guardRef"])
    }

    func testRefusalIsRetryableAndTheNextReadBypassesTheCache() async throws {
        let stub = try GuardStubBridge()
        defer { stub.stop() }
        let driver = driver(stub)
        for operation in ["tap", "press"] {
            stub.answer(status: 422, body: #"{"error":"moved; nothing was sent","reason":"stale-ref"}"#)
            do {
                if operation == "tap" { try await driver.tap(ref: 1) } else { try await driver.press(ref: 1, duration: 0.5) }
                XCTFail("\(operation): 断りを成功にした")
            } catch {
                guard case DriverError.staleRef? = error as? DriverError else {
                    return XCTFail("\(operation): staleRef になっていない: \(error)")
                }
            }
            stub.answer(status: 200, body: String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self))
            _ = try await driver.snapshot()
            XCTAssertTrue(stub.requests.last?.line.contains("refresh=1") == true,
                          "\(operation): \(stub.requests.map(\.line))")
        }
    }

    /// 陰性: 断られていない手の後の読みは素のまま
    func testAcceptedTouchKeepsThePlainRead() async throws {
        let stub = try GuardStubBridge()
        defer { stub.stop() }
        let driver = driver(stub)
        try await driver.tap(ref: 1)
        stub.answer(status: 200, body: String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self))
        _ = try await driver.snapshot()
        XCTAssertEqual(stub.requests.last?.line, "GET /snapshot")
    }

    // MARK: - ブリッジのソース

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    func testBridgeChecksBeforeInjecting() throws {
        let router = try source("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java")
        for (handler, inject) in [("handleTap(JSONObject body)", "InputInjector.tap("),
                                  ("handleDoubleTap(JSONObject body)", "InputInjector.doubleTap("),
                                  ("handlePress(JSONObject body)", "InputInjector.press(")] {
            let start = try XCTUnwrap(router.range(of: "BridgeHttpServer.Response \(handler)"), handler)
            let rest = router[start.upperBound...]
            let fire = try XCTUnwrap(rest.range(of: inject), handler)
            XCTAssertTrue(rest[..<fire.lowerBound].contains("requireStillThere(body, "), handler)
        }
    }

    func testTextChangedMarkerMatchesTheHost() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/TouchTargetCheck.java")
        XCTAssertTrue(java.contains("TEXT_CHANGED_MARKER = \"\(StaleRefGuard.textChangedMarker)\""))
    }
}

/// 要求を順に記録し、差し替えた応答を返すループバックの偽ブリッジ
/// @unchecked: `_requests` / `_response` は lock の下・`serverFD` は init と stop(テストのスレッド)だけが書く
private final class GuardStubBridge: @unchecked Sendable {
    struct Request { let line: String; let body: String }
    struct Failure: Error {}

    let port: UInt16
    private let serverFD: Int32
    private let lock = NSLock()
    private var _requests: [Request] = []
    private var _response = (status: 200, body: #"{"ok":true}"#)

    var requests: [Request] { lock.lock(); defer { lock.unlock() }; return _requests }
    func answer(status: Int, body: String) { lock.lock(); _response = (status, body); lock.unlock() }
    func stop() { shutdown(serverFD, SHUT_RDWR); close(serverFD) }

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure() }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, size) }
        }
        guard bound == 0, listen(fd, 8) == 0 else { close(fd); throw Failure() }
        var assigned = sockaddr_in()
        var length = size
        _ = withUnsafeMutablePointer(to: &assigned) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        serverFD = fd
        port = UInt16(bigEndian: assigned.sin_port)
        Thread.detachNewThread { [weak self, fd] in
            while true {
                let connection = accept(fd, nil, nil)
                if connection < 0 { break }
                self?.serve(connection)
                close(connection)
            }
        }
    }

    private func serve(_ connection: Int32) {
        var noSigPipe: Int32 = 1
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var raw = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = read(connection, &buffer, buffer.count)
            if count <= 0 { return }
            raw.append(contentsOf: buffer[0..<count])
            guard let text = String(data: raw, encoding: .utf8),
                  let headerEnd = text.range(of: "\r\n\r\n") else { continue }
            let header = text[..<headerEnd.lowerBound].components(separatedBy: "\r\n")
            let expected = header.first { $0.lowercased().hasPrefix("content-length:") }
                .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
            let body = String(text[headerEnd.upperBound...])
            guard body.utf8.count >= expected else { continue }
            let line = header[0].split(separator: " ").prefix(2).joined(separator: " ")
            lock.lock()
            _requests.append(Request(line: line, body: body))
            let response = _response
            lock.unlock()
            let reply = "HTTP/1.1 \(response.status) X\r\nContent-Type: application/json\r\n"
                + "Content-Length: \(response.body.utf8.count)\r\nConnection: close\r\n\r\n\(response.body)"
            _ = reply.withCString { write(connection, $0, strlen($0)) }
            return
        }
    }
}
