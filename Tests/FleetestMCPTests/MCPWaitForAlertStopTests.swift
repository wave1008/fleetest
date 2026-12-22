// waitFor の待ちの途中で、待つ前の木に無かったボタン付きのアプリ内アラートが2回続けて前面に出たら、その時点で返す
// (MCPServer.waitBlockingAlert / waitFor の alertStopAfter / waitMissHeadline)

import XCTest
import FTCore
import FTTestSupport
@testable import fleetest_mcp

final class MCPWaitForAlertStopTests: XCTestCase {

    private func el(_ ref: Int, _ type: String, _ label: String?, depth: Int = 1, y: Double = 100) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 20, y: y, width: 300, height: 44), depth: depth)
    }

    private func alert(_ ref: Int, _ label: String) -> ElementInfo {
        ElementInfo(ref: ref, type: "alert", identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 10, y: 300, width: 360, height: 200), depth: 1)
    }

    private func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: elements, truncatedCount: 0)
    }

    private var plain: SnapshotResponse { tree([el(1, "button", "経路")]) }
    private var withAlert: SnapshotResponse {
        tree([el(1, "button", "経路"), alert(10, "安全に目的地に到達するために"), el(11, "button", "OK", depth: 2, y: 440)])
    }

    func testANewAlertSeenTwiceStopsTheWait() {
        XCTAssertEqual(MCPServer.waitBlockingAlert(before: plain, first: withAlert, previous: withAlert, now: withAlert)?.ref, 10)
        // 比べる木が無ければ待ちの最初の読みと比べる
        XCTAssertEqual(MCPServer.waitBlockingAlert(before: nil, first: plain, previous: withAlert, now: withAlert)?.ref, 10)
    }

    /// 1回だけの読み(閉じる途中で残った alert)・待つ前の木にあった alert・ボタンの無い alert・alert の無い画面では止めない
    func testAnAlertSeenOnceOrAlreadyThereOrWithoutButtonsDoesNotStopTheWait() {
        XCTAssertNil(MCPServer.waitBlockingAlert(before: plain, first: plain, previous: plain, now: withAlert))
        XCTAssertNil(MCPServer.waitBlockingAlert(before: withAlert, first: withAlert, previous: withAlert, now: withAlert))
        XCTAssertNil(MCPServer.waitBlockingAlert(before: nil, first: withAlert, previous: withAlert, now: withAlert))
        let noButtons = tree([el(1, "button", "経路"), alert(10, "読み込み中"), el(11, "staticText", "お待ちください", depth: 2, y: 440)])
        XCTAssertNil(MCPServer.waitBlockingAlert(before: plain, first: noButtons, previous: noButtons, now: noButtons))
        XCTAssertNil(MCPServer.waitBlockingAlert(before: plain, first: plain, previous: plain, now: plain))
    }

    /// 閉じる途中の alert が待ちの最初の読みに1回だけ残る形(ft_batch の `tap 'OK'` の直後)では止めない
    func testAnAlertClosingInTheFirstReadDoesNotStopTheWait() async throws {
        let driver = FakeDriver()
        driver.scriptedSnapshots = [plain]
        let waited = try await MCPServer.waitFor("*円*", driver: driver, before: plain, first: withAlert, seconds: 0.7)
        XCTAssertNil(waited.alertStopAfter, "閉じる途中のアラートで止めた")
        // 読み直しの途中の1回だけに出た alert でも止めない(2回続けて見る規則を外すとここで止まる)
        driver.scriptedSnapshots = [withAlert, plain]
        let blip = try await MCPServer.waitFor("*円*", driver: driver, before: plain, first: plain, seconds: 0.7)
        XCTAssertNil(blip.alertStopAfter, "1回だけの読みのアラートで止めた")
    }

    /// 待ちの途中で出たら上限まで待たずに返す(上限 5 秒・最初の読み直しで出る)
    func testTheWaitReturnsWhenTheAlertComesUp() async throws {
        let driver = FakeDriver()
        driver.scriptedSnapshots = [withAlert, withAlert]
        let start = Date()
        let waited = try await MCPServer.waitFor("*円*", driver: driver, before: plain, first: plain, seconds: 5)
        XCTAssertFalse(waited.found)
        XCTAssertNotNil(waited.alertStopAfter)
        XCTAssertNil(waited.quietStopAfter)
        XCTAssertTrue(waited.refetched)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2, "アラートが出た後も待ち続けた")
    }

    /// 待つ前に無く、待ちの最初の読みに出ていたら、次の読みで返す
    func testAnAlertAlreadyInTheFirstReadReturnsOnTheNextRead() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = withAlert
        let start = Date()
        let waited = try await MCPServer.waitFor("*円*", driver: driver, before: plain, first: withAlert, seconds: 5)
        XCTAssertNotNil(waited.alertStopAfter)
        XCTAssertTrue(waited.refetched)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    /// 待つ対象がアラートの中にあれば、止めずに当たりを返す
    func testATargetInsideTheAlertIsStillFound() async throws {
        let waited = try await MCPServer.waitFor("OK", driver: FakeDriver(), before: plain, first: withAlert, seconds: 5)
        XCTAssertTrue(waited.found)
        XCTAssertNil(waited.alertStopAfter)
    }

    func testTheHeadlineSaysTheAlertStoppedTheWait() {
        let after = MCPServer.waitMissHeadline("*円*", in: plain, seconds: 10, quietStopAfter: nil, alertStopAfter: 0.63,
                                               canWaitForChange: true)
        XCTAssertTrue(after.contains("an alert came up in front of the app, so the wait stopped after 0.6s"), after)
        XCTAssertTrue(after.contains("instead of running to the 10s cap"), after)
    }

    /// 配線: ft_tap(snapshotAfter)と ft_batch は**操作前の木**と比べる。操作の直後の最初の読みに出たアラートで止まる
    /// (最初の読みと比べる形に戻すと、出たアラートは「前からあった」になり 3 秒の静止まで待つ)
    func testTapAndBatchCompareWithTheTreeBeforeTheAction() async throws {
        for tool in ["ft_tap", "ft_batch"] {
            let driver = FakeDriver()
            driver.snapshotResponse = plain
            let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
            server.settleWaitSeconds = 0
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            let alertScreen = withAlert
            driver.onTap = { driver.snapshotResponse = alertScreen }
            let args: [String: Any] = tool == "ft_tap"
                ? ["selector": "経路", "snapshotAfter": true, "waitFor": "*円*", "waitSeconds": 8.0]
                : ["steps": "tap '経路'", "waitFor": "*円*", "waitSeconds": 8.0]
            let start = Date()
            let text = try await server.call(tool: tool, args: args).compactMap { $0["text"] as? String }.joined()
            XCTAssertLessThan(Date().timeIntervalSince(start), 2.5, "\(tool): アラートが出た後も待ち続けた")
            XCTAssertTrue(text.contains("an alert came up in front of the app"), "\(tool): \(text)")
        }
    }

    /// 配線: ft_snapshot の waitFor が止まり、見出しとアラートの名前が応答に出る
    func testSnapshotWaitForStopsAndSaysWhy() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = plain
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        // 前回の読み = plain・この呼び出しの最初の読みにもうアラート(最初の読みと比べる形に戻すと「前からあった」になり止まらない)
        driver.snapshotResponse = withAlert
        let start = Date()
        let text = try await server.call(tool: "ft_snapshot", args: ["waitFor": "*円*", "waitSeconds": 8.0])
            .compactMap { $0["text"] as? String }.joined()
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.5, "アラートが出た後も待ち続けた")
        XCTAssertTrue(text.contains("an alert came up in front of the app"), text)
        XCTAssertTrue(text.contains("安全に目的地に到達するために"), text)
    }
}
