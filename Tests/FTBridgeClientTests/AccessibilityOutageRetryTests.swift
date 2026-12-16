// XCTest の a11y サーバが一時的に落ちたとき(`kAXErrorAPIDisabled`)の扱いを固定する。
//
// **19件すべて同時刻クラスタ**(2026-08-04 00:55:29〜34 に6件・2026-08-01 に7件)で、
// 全レーンに一斉に出る = 環境要因。数秒で復旧するので、読み取りは待って撃ち直す。
// **書き込みは撃ち直さない**: 「撃つ前に落ちた」と断定できず、二重実行を作る方が高くつく
// (DriverError.isDefiniteDeliveryFailure と同じ判断)。

import XCTest
import FTCore
@testable import FTBridgeClient

private final class FlakyAccessibilityDriver: AppDriver, @unchecked Sendable {
    /// この回数だけ kAXErrorAPIDisabled を投げてから成功する
    var failuresBeforeSuccess: Int
    private(set) var snapshotAttempts = 0
    private(set) var tapAttempts = 0

    /// 下のドライバが操作の応答で付けた注記
    var baseNote: String?
    var lastActionNote: String? { baseNote }

    init(failuresBeforeSuccess: Int) { self.failuresBeforeSuccess = failuresBeforeSuccess }

    private static let outage = DriverError.badResponse(
        status: 500,
        body: #"Error Domain=com.apple.dt.xctest.automation-support.error Code=8 "Error getting main window kAXErrorAPIDisabled""#)

    func snapshot() async throws -> SnapshotResponse {
        snapshotAttempts += 1
        if snapshotAttempts <= failuresBeforeSuccess { throw Self.outage }
        return SnapshotResponse(sessionBundleID: "app",
                                screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                elements: [], truncatedCount: 0)
    }

    func tap(x: Double, y: Double) async throws {
        tapAttempts += 1
        if tapAttempts <= failuresBeforeSuccess { throw Self.outage }
    }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "d", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func tap(ref: Int) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class AccessibilityOutageRetryTests: XCTestCase {

    func testClassifiesTheOutageOnlyForItsOwnSignature() {
        let outage = DriverError.badResponse(status: 500, body: "… kAXErrorAPIDisabled …")
        let otherServerError = DriverError.badResponse(status: 500, body: "boom")
        let sessionLost = DriverError.badResponse(status: 409, body: "kAXErrorAPIDisabled")

        XCTAssertTrue(SessionRecoveryDriver.isAccessibilityTemporarilyDown(outage))
        XCTAssertFalse(SessionRecoveryDriver.isAccessibilityTemporarilyDown(otherServerError),
                       "500 なら何でも待つ、にしてはいけない(本物の失敗を遅らせるだけ)")
        XCTAssertFalse(SessionRecoveryDriver.isAccessibilityTemporarilyDown(sessionLost),
                       "409 はセッション消失の経路(回復方法が違う)")
    }

    /// 読み取りは待って撃ち直す(復旧は数秒)
    func testSnapshotRetriesThroughATransientOutage() async throws {
        let base = FlakyAccessibilityDriver(failuresBeforeSuccess: 1)
        let driver = SessionRecoveryDriver(base: base, openURLAttachWaitSeconds: nil)

        _ = try await driver.snapshot()

        XCTAssertEqual(base.snapshotAttempts, 2, "1回失敗したら撃ち直すこと")
        XCTAssertNil(driver.lastActionNote, "読みの撃ち直しは読みの側では言わない(次の操作で1回だけ言う)")
        base.failuresBeforeSuccess = 0
        try await driver.tap(x: 1, y: 2)
        XCTAssertEqual(driver.lastActionNote?.contains("kAXErrorAPIDisabled"), true,
                       "黙って遅くならないよう次の操作に注記を残すこと: \(driver.lastActionNote ?? "nil")")
    }

    /// **書き込みは撃ち直さない**(二重実行を作らない)
    func testWritesDoNotRetryThroughTheOutage() async {
        let base = FlakyAccessibilityDriver(failuresBeforeSuccess: 1)
        let driver = SessionRecoveryDriver(base: base, openURLAttachWaitSeconds: nil)

        do {
            try await driver.tap(x: 1, y: 2)
            XCTFail("書き込みはそのまま失敗させるはず")
        } catch {}
        XCTAssertEqual(base.tapAttempts, 1, "撃ち直してはいけない")
    }

    /// 撃ち直した読みの事実は、その読みで解決した次の操作に付き(a)、その次の操作へは持ち越さない(b)
    func testOutageNoteRidesOnTheNextOperationOnly() async throws {
        let base = FlakyAccessibilityDriver(failuresBeforeSuccess: 1)
        let driver = SessionRecoveryDriver(base: base, openURLAttachWaitSeconds: nil)
        _ = try await driver.snapshot()

        base.failuresBeforeSuccess = 0
        try await driver.tap(x: 1, y: 2)
        XCTAssertEqual(driver.lastActionNote?.contains("kAXErrorAPIDisabled"), true,
                       "読みの撃ち直しが次の tap に付いていない: \(driver.lastActionNote ?? "nil")")

        _ = try await driver.snapshot()
        try await driver.tap(x: 3, y: 4)
        XCTAssertNil(driver.lastActionNote, "その次の操作に前の撃ち直しが付いた")
    }

    /// 撃ち直しの直後に注記を読んだ並びでも、同じ撃ち直しは1回しか出ない(読みの直後と次の操作の両方に出さない)。
    /// 操作の注記は次の操作まで残る(base の注記と同じ)ので、比べるのは操作ごとの読みだけ
    func testOutageIsReportedOnceEvenWhenReadRightAfterTheRetry() async throws {
        let base = FlakyAccessibilityDriver(failuresBeforeSuccess: 1)
        let driver = SessionRecoveryDriver(base: base, openURLAttachWaitSeconds: nil)
        var seen: [String?] = []
        _ = try await driver.snapshot()
        seen.append(driver.lastActionNote)
        base.failuresBeforeSuccess = 0
        try await driver.tap(x: 1, y: 2)
        seen.append(driver.lastActionNote)
        try await driver.tap(x: 3, y: 4)
        seen.append(driver.lastActionNote)
        XCTAssertNil(seen[0], "読みの直後に撃ち直しが出た(次の操作と二重になる)")
        XCTAssertEqual(seen.compactMap { $0 }.filter { $0.contains("kAXErrorAPIDisabled") }.count, 1, "\(seen)")
    }

    /// 撃ち直さなかった読みの後の操作には何も付かない(c)
    func testNoOutageAttachesNothing() async throws {
        let base = FlakyAccessibilityDriver(failuresBeforeSuccess: 0)
        let driver = SessionRecoveryDriver(base: base, openURLAttachWaitSeconds: nil)
        _ = try await driver.snapshot()
        XCTAssertNil(driver.lastActionNote)
        try await driver.tap(x: 1, y: 2)
        XCTAssertNil(driver.lastActionNote)
    }

    /// 下のドライバの注記と撃ち直しの注記は片方を選ばず両方載せる
    func testOutageNoteIsJoinedWithTheBaseNote() async throws {
        let base = FlakyAccessibilityDriver(failuresBeforeSuccess: 1)
        base.baseNote = "base fact"
        let driver = SessionRecoveryDriver(base: base, openURLAttachWaitSeconds: nil)
        _ = try await driver.snapshot()
        base.failuresBeforeSuccess = 0
        try await driver.tap(x: 1, y: 2)
        let note = driver.lastActionNote ?? ""
        XCTAssertTrue(note.contains("base fact") && note.contains("kAXErrorAPIDisabled"), note)
    }

    /// 読み(撃ち直しの注記を控えるだけで渡さない)。ここに無い throw する public 関数は操作として `beginOperation` を呼ぶ
    private static let reads: Set<String> = [
        "status", "isAppForeground", "snapshot", "hitTest", "hitTestWithPoint", "observationSnapshot", "screenshot", "waitForSettle",
        "fetchResponseObservation", "stopResponseObservation", "prepareResponseMeasurement", "collectResponseMeasurement",
    ]

    /// throw する public 操作はすべて、頭で `beginOperation()` を呼ぶか `withRecovery`(読みの印なし)を通す。
    /// 足した操作が通し忘れると、前の操作に付いた撃ち直しがそこへ持ち越される
    func testEveryThrowingOperationBeginsAnOperation() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTBridgeClient/SessionRecoveryDriver.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        var searchFrom = text.startIndex
        var operations = 0
        while let found = text.range(of: "public func ", range: searchFrom..<text.endIndex) {
            searchFrom = found.upperBound
            let header = String(text[found.lowerBound...].prefix { $0 != "{" })
            let name = String(text[found.upperBound...].prefix { $0.isLetter || $0.isNumber })
            guard header.contains("throws") else { continue }
            guard let body = ActionNoteResetScanTests.body(of: String(header.prefix { $0 != "\n" }), in: text) else {
                XCTFail("\(name) の本体が読めない"); continue
            }
            if Self.reads.contains(name) {
                XCTAssertFalse(body.contains("beginOperation()") || body.contains("withRecovery {"),
                               "読みの SessionRecoveryDriver.\(name) が操作を始めている(控えた撃ち直しを次の操作へ渡す前に消す)")
                continue
            }
            operations += 1
            XCTAssertTrue(body.contains("beginOperation()") || body.contains("withRecovery {"),
                          "SessionRecoveryDriver.\(name) が操作を始めていない(前の操作の撃ち直しが付く)")
        }
        XCTAssertGreaterThan(operations, 25, "走査が外れた")
    }
}
