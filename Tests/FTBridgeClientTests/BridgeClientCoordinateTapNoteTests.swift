// 座標の tap は、前の ref の tap の注記・当たり判定の外れ・届け方を持ち越さない(容器の推測の見えている部分・申告の可視域・
// MCP の ft_tap の座標で押したステップに、前のステップの事実が付いた)。本物の HTTP の偽サーバーで「ref → 座標」の順に撃つ

import XCTest
import FTCore
@testable import FTBridgeClient

final class BridgeClientCoordinateTapNoteTests: XCTestCase {
    func testCoordinateTapDoesNotCarryTheRefTapFacts() async throws {
        let refAnswer = OKResponse(note: "activate did not fire -> synthetic touch",
                                   hitAreaMiss: TapHitAreaMiss(x: 10, y: 20, receiver: "ChatInputBar"),
                                   tapDelivery: .syntheticTouch)
        let stub = try RecordingStubServer(body: String(decoding: try JSONEncoder().encode(refAnswer), as: UTF8.self))
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.tap(ref: 3)
        XCTAssertNotNil(client.lastActionNote, "対照: ref の tap は注記を拾う")
        XCTAssertNotNil(client.lastTapHitAreaMiss, "対照")
        XCTAssertEqual(client.lastTapDelivery, .syntheticTouch, "対照")
        stub.setBody(#"{"ok":true}"#)
        try await client.tap(x: 50, y: 60)
        XCTAssertNil(client.lastActionNote)
        XCTAssertNil(client.lastTapHitAreaMiss)
        XCTAssertNil(client.lastTapDelivery)
        XCTAssertEqual(stub.paths.filter { $0 == "POST /tap" }.count, 2, "\(stub.paths)")
    }

    /// pressEnter は応答の注記(XCUITest ランナーの静止の待ちが上限で切れた等)を控える
    func testPressEnterKeepsItsOwnNote() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"note":"enter note"}"#)
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.pressEnter()
        XCTAssertEqual(client.lastActionNote, "enter note")
    }

    /// back() は先に読んだ木の注記(取りこぼしの申告)を、撃った送りの注記として残す(drag の始まりで消えない)
    func testBackKeepsTheNoteOfTheTreeItRead() async throws {
        let stub = try RecordingStubServer(
            body: #"{"ok":true,"note":"tree note","screen":{"x":0,"y":0,"width":402,"height":874},"elements":[],"truncatedCount":0,"safeAreaTop":{"measured":false}}"#)
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.back()
        XCTAssertEqual(stub.paths.filter { $0.hasPrefix("POST /drag") }.count, 1, "\(stub.paths)")
        XCTAssertEqual(client.lastActionNote, "tree note")
    }
}
