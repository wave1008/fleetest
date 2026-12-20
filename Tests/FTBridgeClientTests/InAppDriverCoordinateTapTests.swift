// in-app ブリッジの座標の tap は直近の /snapshot の表から要素を選ぶので、撃つ前に木を読み直すことの固定
import XCTest
@testable import FTBridgeClient
import FTCore

final class InAppDriverCoordinateTapTests: XCTestCase {

    /// 遷移の後に読まずに撃つと前の画面の表から選び、✅ のまま何も押さない。撃つ前に /snapshot を1回撃つ
    func testCoordinateTapReadsTheTreeBeforeTapping() async throws {
        // 1つの本文で /snapshot(SnapshotResponse)と /tap(OKResponse)の両方に答える(余分な欄は読み飛ばされる)
        let stub = try RecordingStubServer(
            body: #"{"ok":true,"screen":{"x":0,"y":0,"width":402,"height":874},"elements":[],"truncatedCount":0,"safeAreaTop":{"measured":false}}"#)
        defer { stub.stop() }
        let driver = InAppDriver(repoRoot: URL(fileURLWithPath: NSTemporaryDirectory()), udid: "no-such-udid", port: stub.port)
        try await driver.tap(x: 358, y: 744)
        let sent = stub.paths.filter { $0.hasPrefix("GET /snapshot") || $0.hasPrefix("POST /tap") }
        XCTAssertEqual(sent.map { $0.split(separator: "?")[0] }, ["GET /snapshot", "POST /tap"], "\(stub.paths)")
    }

    /// 撃つ前に読んだ木の注記(取りこぼしの申告)は、tap が始まりで注記を消しても、その tap の注記として残る。
    /// tap 自身の注記(in-app = 画面の外へ切れた点・XCUITest = 押す前の待ちの打ち切り)とは別物なので両方を1回ずつ残す。
    /// 偽サーバは /tap と /snapshot を分ける(本物の /tap は木の注記を返さない。同じ本文を返すと木の注記が二重に見える)
    func testTheNoteOfThePreReadTreeStaysWithTheTap() async throws {
        let stub = try RecordingStubServer(
            body: #"{"ok":true,"note":"tree note","screen":{"x":0,"y":0,"width":402,"height":874},"elements":[],"truncatedCount":0,"safeAreaTop":{"measured":false}}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"ok":true,"note":"tap note"}"#, for: "POST /tap")
        let driver = InAppDriver(repoRoot: URL(fileURLWithPath: NSTemporaryDirectory()), udid: "no-such-udid", port: stub.port)
        try await driver.tap(x: 358, y: 744)
        XCTAssertEqual(driver.lastActionNote, "tap note / tree note")
    }
}
