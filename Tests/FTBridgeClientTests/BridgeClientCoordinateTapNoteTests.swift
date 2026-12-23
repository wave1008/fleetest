// 座標の tap は、前の ref の tap の注記・当たり判定の外れ・届け方を持ち越さない(容器の推測の見えている部分・申告の可視域・
// MCP の ft_tap の座標で押したステップに、前のステップの事実が付いた)。本物の HTTP の偽サーバーで「ref → 座標」の順に撃つ

import XCTest
@testable import FTCore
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
        // 送りの応答は木と分ける(本物の /drag は木の注記を返さない。同じ本文だと送りが注記を運ぶようになった日に二重に見える)
        stub.setResponse(status: 200, body: #"{"ok":true}"#, for: "POST /drag")
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.back()
        XCTAssertEqual(stub.paths.filter { $0.hasPrefix("POST /drag") }.count, 1, "\(stub.paths)")
        XCTAssertEqual(client.lastActionNote, "tree note")
    }
    private func snapshotBody(elements: [ElementInfo]) throws -> String {
        let json = String(decoding: try JSONEncoder().encode(elements), as: UTF8.self)
        return #"{"ok":true,"screen":{"x":0,"y":0,"width":400,"height":800},"elements":"# + json + #","truncatedCount":0,"safeAreaTop":{"measured":false}}"#
    }

    /// 道筋に空きが無い back() は真ん中(y=400)で撃ち、旗を立てる。次の操作の始まりで旗が消える
    func testBackWithNoFreeLaneFiresInTheMiddleAndRaisesTheFlag() async throws {
        let wall = ElementInfo(ref: 1, type: "button", identifier: nil, label: "row", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 150, width: 400, height: 500), depth: 1)
        let stub = try RecordingStubServer(body: try snapshotBody(elements: [wall]))
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.back()
        XCTAssertEqual(stub.paths.filter { $0 == "POST /drag" }.count, 1, "\(stub.paths)")
        XCTAssertTrue(client.lastBackCrossedTappables)
        XCTAssertTrue(try XCTUnwrap(stub.body(for: "POST /drag")).contains("\"fromY\":400"), stub.body(for: "POST /drag") ?? "")
        try await client.hideKeyboard()
        XCTAssertFalse(client.lastBackCrossedTappables, "beginAction で消える")
    }

    /// 空きがあれば旗は立たない(陰性対照)
    func testBackWithAFreeLaneDoesNotRaiseTheFlag() async throws {
        let stub = try RecordingStubServer(body: try snapshotBody(elements: []))
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        try await client.back()
        XCTAssertEqual(stub.paths.filter { $0 == "POST /drag" }.count, 1)
        XCTAssertFalse(client.lastBackCrossedTappables)
    }

    /// 戻る身振りが無いと判定された back() は左端のドラッグを撃たず、箱に「撃たなかった」を書く(DR-294)
    func testBackUnderANoGestureGateDoesNotDrag() async throws {
        let stub = try RecordingStubServer(body: try snapshotBody(elements: []))
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        let gate = BackGestureGate { .absent }
        try await BackGestureGate.$current.withValue(gate) { try await client.back() }
        XCTAssertEqual(stub.paths.filter { $0 == "POST /drag" }.count, 0, "\(stub.paths)")
        XCTAssertTrue(gate.skippedDrag)
        XCTAssertFalse(client.lastBackCrossedTappables)
    }

    /// 戻るボタンがあれば照会せずに押す(門は左端のドラッグだけに効く)・unknown / present ではドラッグを撃つ(陰性対照)
    func testBackGateLeavesTheBackButtonAndTheUnknownCaseAlone() async throws {
        let button = ElementInfo(ref: 1, type: "button", identifier: "BackButton", label: "Back", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 16, y: 62, width: 44, height: 44), depth: 1)
        let stub = try RecordingStubServer(body: try snapshotBody(elements: [button]))
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        let probed = LockedValue(0)
        let gate = BackGestureGate { probed.withLock { $0 += 1 }; return .absent }
        try await BackGestureGate.$current.withValue(gate) { try await client.back() }
        XCTAssertEqual(stub.paths.filter { $0 == "POST /tap" }.count, 1, "\(stub.paths)")
        XCTAssertFalse(gate.skippedDrag)
        XCTAssertEqual(probed.withLock { $0 }, 0, "戻るボタンがあれば照会しない")
        stub.setBody(try snapshotBody(elements: []))
        for verdict in [BackGestureVerdict.unknown, .present] {
            let open = BackGestureGate { verdict }
            try await BackGestureGate.$current.withValue(open) { try await client.back() }
            XCTAssertFalse(open.skippedDrag)
        }
        XCTAssertEqual(stub.paths.filter { $0 == "POST /drag" }.count, 2, "\(stub.paths)")
    }

    /// XCUITest の木に戻るボタンがあっても、積みが根だと言えたら押さない(pop の直後は去り際の戻るボタンが残る)。言えなければ押す
    func testBackButtonIsNotPressedAtTheStackRoot() async throws {
        let button = ElementInfo(ref: 1, type: "button", identifier: "BackButton", label: "Back", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 16, y: 62, width: 44, height: 44), depth: 1)
        let stub = try RecordingStubServer(body: try snapshotBody(elements: [button]))
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5)
        let root = BackGestureGate(probe: { .absent }, stackAtRoot: { true })
        try await BackGestureGate.$current.withValue(root) { try await client.back() }
        XCTAssertTrue(root.skippedDrag)
        XCTAssertEqual(root.firedFacts.traceFacts?["fired"], "none")
        XCTAssertEqual(root.firedFacts.traceFacts?["stackAtRoot"], "true")
        XCTAssertEqual(stub.paths.filter { $0 == "POST /tap" || $0 == "POST /drag" }.count, 0, "\(stub.paths)")
        let pushed = BackGestureGate(probe: { .absent }, stackAtRoot: { false })
        try await BackGestureGate.$current.withValue(pushed) { try await client.back() }
        XCTAssertFalse(pushed.skippedDrag)
        XCTAssertEqual(stub.paths.filter { $0 == "POST /tap" }.count, 1, "\(stub.paths)")
    }
}
