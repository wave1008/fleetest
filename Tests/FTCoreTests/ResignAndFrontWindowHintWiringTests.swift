// iOS の RN はキーボードを閉じる前に in-app の resign を試す・手前の窓が要素を落とした木の解決失敗は窓を名指す。

import XCTest
import FTTestSupport
@testable import FTCore

final class ResignAndFrontWindowHintWiringTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        if path == "Sources/FTCore/StepExecutor+Actions.swift" { return try SplitSource.read(path, root: root) }
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func snapshot(cover: FrontWindowCover?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: [], truncatedCount: 0, coveredByFrontWindow: cover)
    }

    func testHintNamesTheFrontWindowAndDoesNotSuggestWaiting() throws {
        let hint = try XCTUnwrap(StepExecutor.frontWindowCoverHint(snapshot(cover: FrontWindowCover(
            droppedCount: 7, frames: [FTRect(x: 20, y: 300, width: 362, height: 200)]))))
        XCTAssertTrue(hint.contains("(20,300 362x200)"))
        XCTAssertTrue(hint.contains("covers 7 element(s)"))
        XCTAssertTrue(hint.contains("waiting will not bring"))
    }

    func testNoHintWithoutTheReport() {
        XCTAssertNil(StepExecutor.frontWindowCoverHint(snapshot(cover: nil)))
        XCTAssertNil(StepExecutor.frontWindowCoverHint(snapshot(cover: FrontWindowCover(droppedCount: 0, frames: []))))
    }

    func testNotFoundMessagePrefersTheFrontWindowHintOverTheWaitHint() throws {
        let src = try source("Sources/FTCore/StepExecutor+Actions.swift")
        // 手前の窓 → XCUITest が読めた物 → 木が 0 要素だった事実 → 待ちの案内の順(どれも待ちの案内より先)
        XCTAssertTrue(src.contains("(reasonHint ?? Self.frontWindowCoverHint(hintSnapshot)\n"
            + "                            ?? SystemUIOverEmptyTree.emptyTreeClause(inApp: hintSnapshot, xcuitest: inFront) ?? Self.emptyTreeActionHint(hintSnapshot)\n"
            + "                            ?? (keyboardKeptUp ? \"\" : Self.waitHintAfterSearch("))
    }

    /// 焦点の欄を外して閉じられる構成(RN・Flutter・WebView のある画面)は、何も叩かずに閉じる。ほかの画面では撃たない
    func testClosesByResigningBeforeTappingAnything() async throws {
        func hide(_ framework: AppUIFramework?, _ type: String, web: Bool? = nil, error: Error? = nil) async -> ([String], StepOutcome) {
            let log = CallLog()
            var page = ElementInfo(ref: 1, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 60, width: 402, height: 400), depth: 0)
            page.web = web
            let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [[page]])
            driver.keyboardFrame = FTRect(x: 0, y: 538, width: 402, height: 336)
            driver.tapProbeAnswer = TapProbeResponse(background: true, receiver: nil, reason: nil)
            driver.hideKeyboardError = error
            driver.afterHideKeyboard = { driver.keyboardFrame = nil }
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2), uiFramework: framework)
            let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
            return (log.entries.filter { $0.contains("hideKeyboard") } + driver.coordinateTaps.map { _ in "tap" }, outcome)
        }
        for (framework, type, web, name) in [(AppUIFramework.reactNative, "scrollView", nil, "React Native"), (.flutter, "scrollView", nil, "Flutter"),
                                             (.swiftUI, "webView", nil, "web"), (.compose, "textField", true, "web")]
            as [(AppUIFramework, String, Bool?, String)] {
            let (calls, outcome) = await hide(framework, type, web: web)
            XCTAssertEqual(calls, ["d.hideKeyboard"], name)
            XCTAssertTrue(outcome.status.isSuccess, name)
            XCTAssertTrue((outcome.driverFallback ?? "").contains("resigning the focused \(name) text input"), outcome.driverFallback ?? "")
        }
        let native = await hide(.swiftUI, "scrollView")
        XCTAssertFalse(native.0.contains("d.hideKeyboard"), "\(native.0)")
        // 断られたら1回だけで、いつもの手順(空きを叩く)へ進む
        let refused = await hide(.swiftUI, "webView", error: DriverError.badResponse(status: 501, body: "no"))
        XCTAssertEqual(refused.0.filter { $0 == "d.hideKeyboard(throws)" }.count, 1, "\(refused.0)")
        XCTAssertTrue(refused.0.contains("tap"), "\(refused.0)")
    }
}
