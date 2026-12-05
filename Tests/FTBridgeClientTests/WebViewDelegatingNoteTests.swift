// WebViewDelegatingDriver の注記: 経路の事実(委譲中)と撃ったドライバの注記は片方を選ばず両方載せる・その操作だけの事実は
// 次の操作へ持ち越さない・読み先は screenDriver ではなく実際に撃ったドライバ。

import XCTest
@testable import FTBridgeClient
import FTCore

private final class NoteStubDriver: AppDriver, @unchecked Sendable {
    var trees: [SnapshotResponse]
    var note: String?
    var noteSetByConsent: String?
    private(set) var snapshotCount = 0
    init(trees: [SnapshotResponse] = [], note: String? = nil) { self.trees = trees; self.note = note }
    var lastActionNote: String? { note }
    func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async { note = noteSetByConsent }
    func openURL(_ url: String, bundleID: String?) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        snapshotCount += 1
        return trees[min(snapshotCount - 1, trees.count - 1)]
    }
    func back() async throws {}
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func terminate() async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
}

private func element(_ ref: Int, _ type: String, label: String? = nil) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                frame: FTRect(x: 0, y: 0, width: 400, height: type == "webView" ? 800 : 40), depth: 0)
}

private func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
    SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                     elements: elements, truncatedCount: 0)
}

final class WebViewDelegatingNoteTests: XCTestCase {

    /// 委譲中: 経路の事実を先に、撃ったドライバ(XCUITest)の注記を続けて両方載せる(以前は経路の事実だけを選んでいた)
    func testDelegationNoteIsJoinedWithThePerformersNote() async throws {
        let primary = NoteStubDriver(trees: [tree([element(1, "webView")])])
        let delegated = NoteStubDriver(trees: [tree([element(1, "webView"), element(2, "button", label: "OK")])])
        let driver = WebViewDelegatingDriver(primary: primary, delegated: delegated, preActionPing: false)
        _ = try await driver.snapshot()
        delegated.note = "the XCUITest tap fact"
        try await driver.tap(x: 10, y: 10)
        let note = try XCTUnwrap(driver.lastActionNote)
        XCTAssertTrue(note.hasPrefix("WebView screen — delegated to XCUITest"), note)
        XCTAssertTrue(note.contains("the XCUITest tap fact"), note)
    }

    /// openURL の同意で戻せなかった事実はその openURL にだけ付く(次の tap へ持ち越さない)
    func testOperationNoteDoesNotOutliveItsOperation() async throws {
        let delegated = NoteStubDriver()
        delegated.noteSetByConsent = StepNote.openURLSessionNotRestoredPrefix + "app after checking (500)"
        let driver = WebViewDelegatingDriver(primary: NoteStubDriver(), delegated: delegated, preActionPing: false)
        try await driver.openURL("https://example.com", bundleID: "app")
        XCTAssertEqual(driver.lastActionNote, delegated.noteSetByConsent)
        try await driver.tap(x: 1, y: 1)
        XCTAssertNil(driver.lastActionNote, "openURL の事実が次の tap に付いた")
    }

    /// back は委譲状態を畳む(screenDriver = primary)が撃つのは delegated。注記は撃った側から読む
    func testNoteIsReadFromTheDriverThatFired() async throws {
        let primary = NoteStubDriver(note: "a stale in-app note")
        let delegated = NoteStubDriver(note: "the back fact")
        let driver = WebViewDelegatingDriver(primary: primary, delegated: delegated, preActionPing: false)
        try await driver.back()
        XCTAssertEqual(driver.lastActionNote, "the back fact")
    }

    /// throw する public 操作はすべて頭で `beginOperation` を呼ぶ(読み先とその操作だけの事実を決め直す)。
    /// 例外は observationSnapshot(注記を変えない契約)・status・isAppForeground(状態の照会)・screenshot(注記を持たない読み。操作と注記の読みの間に撮られうるので
    /// 読み先を動かさない)と snapshot()(snapshot(bypassingCache:) へ転送)
    func testEveryThrowingOperationBeginsAnOperation() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTBridgeClient/WebViewDelegatingDriver.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let exempt: Set<String> = ["observationSnapshot", "screenshot", "status", "isAppForeground"]
        var searchFrom = text.startIndex
        var operations = 0
        while let found = text.range(of: "public func ", range: searchFrom..<text.endIndex) {
            searchFrom = found.upperBound
            let header = String(text[found.lowerBound...].prefix { $0 != "{" })
            let name = String(text[found.upperBound...].prefix { $0.isLetter || $0.isNumber })
            guard header.contains("throws"), !exempt.contains(name) else { continue }
            operations += 1
            guard let body = ActionNoteResetScanTests.body(of: String(header.prefix { $0 != "\n" }), in: text) else {
                XCTFail("\(name) の本体が読めない"); continue
            }
            if name == "snapshot", body.contains("snapshot(bypassingCache: false)"), !header.contains("bypassingCache") { continue }
            guard let begin = body.range(of: "beginOperation(") else {
                XCTFail("WebViewDelegatingDriver.\(name) が beginOperation を呼んでいない"); continue
            }
            if let fire = body.range(of: "try await") {
                XCTAssertLessThan(begin.lowerBound, fire.lowerBound, "WebViewDelegatingDriver.\(name) が撃った後に読み先を決めている")
            }
        }
        XCTAssertGreaterThan(operations, 30, "走査が外れた")
    }
}
