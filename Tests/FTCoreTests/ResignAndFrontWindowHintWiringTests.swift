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

    func testReactNativeAndFlutterTryResignBeforeTappingAboveTheKeyboard() throws {
        let src = try source("Sources/FTCore/StepExecutor+DirectActions.swift")
        guard let body = src.range(of: "func closeKeyboardByTappingOutside(") else { return XCTFail("関数が無い") }
        let head = String(src[body.upperBound...].prefix(300))
        XCTAssertTrue(head.contains("if uiFramework == .reactNative || uiFramework == .flutter, let closed = try await closeKeyboardByResign("),
                      "空きを叩く前に RN・Flutter の resign を試していない")
    }
}
