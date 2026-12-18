import XCTest
@testable import FTBridgeClient
import FTCore

/// `StableBeforeTouchOverride.seconds` → `X-FT-Stable-Before-Touch` の値(常に載せる)。ランナーの読み(`StableBeforeTouch.seconds`)と往復で一致する
final class StableBeforeTouchHeaderTests: XCTestCase {
    func testValueRoundTripsThroughTheRunnerParser() {
        for seconds in [0.65, 0.3, 1.0, 2.0] {
            let value = BridgeClient.stableBeforeTouchHeaderValue(seconds: seconds)
            XCTAssertEqual(StableBeforeTouch.seconds(fromHeader: value), seconds)
        }
    }

    func testDefaultOverrideIsTheDefaultAndTaskLocalCarriesTheProfileValue() async {
        XCTAssertEqual(BridgeClient.stableBeforeTouchHeaderValue(seconds: StableBeforeTouchOverride.seconds), "0.65")
        await StableBeforeTouchOverride.$seconds.withValue(1.4) {
            XCTAssertEqual(BridgeClient.stableBeforeTouchHeaderValue(seconds: StableBeforeTouchOverride.seconds), "1.4")
        }
    }

    func testRequestBuilderAttachesTheHeaderAlways() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/BridgeClient.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("forHTTPHeaderField: BridgeAPI.stableBeforeTouchHeader"))
    }
}

/// **inapp-boost の XCUITest 経由のタッチは「前の読みを数えない」印を載せる**(`X-FT-Stable-Before-Touch-Fresh: 1`)。
/// その間の操作は in-app ブリッジが撃っておりランナーには見えないので、ランナーの木の履歴が「ずっと静止」を言い過ぎる。
/// 印は**タッチの要求だけ**に載せる(付け直しの /appstate・/session には載せない)。素の BridgeClient(xcuitest モード)は載せない
final class StableBeforeTouchFreshHeaderTests: XCTestCase {
    private static let freshLine = "\(BridgeAPI.stableBeforeTouchFreshHeader.lowercased()): 1"

    private func hasFresh(_ stub: RecordingStubServer, _ path: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard let headers = stub.headers(for: path) else {
            XCTFail("\(path) が届いていない: \(stub.paths)", file: file, line: line)
            return false
        }
        return headers.lowercased().components(separatedBy: "\r\n").contains(Self.freshLine)
    }

    func testAppAttachDriverTouchesCarryTheFreshMark() async throws {
        let cases: [(String, (AppAttachDriver) async throws -> Void)] = [
            ("POST /tap", { try await $0.tap(ref: 3) }),
            ("POST /tap", { try await $0.tap(x: 10, y: 20) }),
            ("POST /press", { try await $0.press(ref: 3, duration: 0.5) }),
            ("POST /press", { try await $0.press(x: 10, y: 20, duration: 0.5) }),
            ("POST /doubletap", { try await $0.doubleTap(x: 10, y: 20) }),
        ]
        for (index, (path, touch)) in cases.enumerated() {
            let stub = try RecordingStubServer()
            defer { stub.stop() }
            let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                         bundleID: "com.example.target", physicalUDID: nil)
            try await touch(driver)
            XCTAssertTrue(hasFresh(stub, path), "case \(index): \(path) に印が無い")
            for other in stub.paths where other != path {
                XCTAssertFalse(hasFresh(stub, other), "case \(index): タッチ以外(\(other))に印が載った")
            }
        }
    }

    func testPlainBridgeClientDoesNotCarryTheFreshMarkButCarriesTheThreshold() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.tap(x: 10, y: 20)
        XCTAssertFalse(hasFresh(stub, "POST /tap"))
        let threshold = "\(BridgeAPI.stableBeforeTouchHeader.lowercased()): 0.65"
        XCTAssertTrue(stub.headers(for: "POST /tap")?.lowercased().components(separatedBy: "\r\n").contains(threshold) == true,
                      "閾値のヘッダが載っていない: \(stub.headers(for: "POST /tap") ?? "nil")")
    }
}

/// 押す前の待ちが上限で切れた注記(ランナーの応答の `note`)は、座標のタップ・ダブルタップ・長押しでも `lastActionNote` へ運ぶ
/// (捨てると上限で撃った事実が結果に残らない)
final class TouchNotePlumbingTests: XCTestCase {
    func testCoordinateAndPressTouchesKeepTheRunnerNote() async throws {
        let cases: [(String, (BridgeClient) async throws -> Void)] = [
            ("tap(x:y:)", { try await $0.tap(x: 10, y: 20) }),
            ("doubleTap(x:y:)", { try await $0.doubleTap(x: 10, y: 20) }),
            ("press(ref:)", { try await $0.press(ref: 3, duration: 0.5) }),
            ("press(x:y:)", { try await $0.press(x: 10, y: 20, duration: 0.5) }),
        ]
        for (name, touch) in cases {
            let stub = try RecordingStubServer(body: #"{"ok":true,"note":"capped"}"#)
            defer { stub.stop() }
            let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
            try await touch(client)
            XCTAssertEqual(client.lastActionNote, "capped", name)
        }
    }
}
