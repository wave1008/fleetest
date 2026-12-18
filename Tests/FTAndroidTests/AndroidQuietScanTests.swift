// Android ブリッジの POST /quiet(BridgeRouter.handleQuiet)と QuietWaiter.quietWaitSince のソース走査。
// Java は Swift から呼べないので要所を固定する。走査はコメントを落としてから行う(名前が doc コメントにも出るため)。
// 契約は Sources/FTCore/BridgeOperations.swift の QuietRequest / QuietResponse。

import XCTest

final class AndroidQuietScanTests: XCTestCase {
    private func source(_ file: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("AndroidRunner/src/com/example/ftbridge/\(file)")
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") { return nil }
            guard let range = line.range(of: " //") else { return String(line) }
            return String(line[..<range.lowerBound])
        }.joined(separator: "\n")
    }

    private func body(after signature: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: signature), "\(signature) が見つからない")
        let open = try XCTUnwrap(text[start.upperBound...].firstIndex(of: "{"))
        var depth = 0
        var index = open
        while index < text.endIndex {
            if text[index] == "{" { depth += 1 }
            if text[index] == "}" { depth -= 1; if depth == 0 { return String(text[open...index]) } }
            index = text.index(after: index)
        }
        XCTFail("\(signature) の本体が閉じていない")
        return ""
    }

    func testQuietRouteIsDispatchedToHandleQuiet() throws {
        let router = try source("BridgeRouter.java")
        XCTAssertTrue(router.contains("case \"POST /quiet\": return handleQuiet(body(request));"))
    }

    /// 読むだけの口: 入力を注入する門(rejectWhileHolding)も操作後の待ち(settle)も通らない。床は直近の snapshot の読み始め
    func testHandleQuietIsReadOnlyAndUsesTheSnapshotFloor() throws {
        let router = try source("BridgeRouter.java")
        let handler = try body(after: "private BridgeHttpServer.Response handleQuiet(", in: router)
        XCTAssertFalse(handler.contains("rejectWhileHolding"), handler)
        XCTAssertFalse(handler.contains("settle("), handler)
        XCTAssertFalse(handler.contains("InputInjector"), handler)
        XCTAssertTrue(handler.contains("quietWaiter.quietWaitSince(pkg, floor, QuietWaiter.QUIET_MS, t0 + capMs)"), "上限を呼び出しの開始から数えていない"); XCTAssertTrue(handler.contains("stableActivePackage(Math.min(STABLE_PACKAGE_BUDGET_MS, capMs))"), handler)
        XCTAssertTrue(handler.contains("long floor = lastSnapshotStartedMs == 0 ? t0 : lastSnapshotStartedMs;"), handler)
        XCTAssertTrue(handler.contains("throw new BridgeException(400"), "capMs の無い要求を断っていない")
        let snapshot = try body(after: "private BridgeHttpServer.Response handleSnapshot(", in: router)
        XCTAssertTrue(snapshot.contains("lastSnapshotStartedMs = SystemClock.uptimeMillis();"), "snapshot の読み始めを記録していない")
    }

    /// 呼び出し開始を関連イベントに数えない(数えると既に静かなアプリでも毎回 QUIET_MS 待つ)
    func testQuietWaitSinceDoesNotCountTheCallStartAsAnEvent() throws {
        let waiter = try source("QuietWaiter.java")
        let method = try body(after: "boolean quietWaitSince(", in: waiter)
        XCTAssertTrue(method.contains("Math.max(floorMs, lastRelevantEventMs)"), method)
        XCTAssertFalse(method.contains("callStart"), method)
        // 床から呼び出しまでのイベントを、前の target で落とした分も対象のパッケージで引き直す
        XCTAssertTrue(method.contains("lastEventMsByPackage.get(pkg)") && method.contains("last = Math.max(last, pkgLast)"), method)
        let listener = try body(after: "private void onEvent(", in: waiter)
        // ウィンドウ切替に限らず全イベントで記録する(切替の分岐の中へ移すと、内容の変化のイベントが数えられない)
        let lock = try XCTUnwrap(listener.range(of: "synchronized (lock) {"))
        XCTAssertTrue(listener[lock.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            .hasPrefix("if (pkg != null) lastEventMsByPackage.put(pkg, now);"), listener)
        // 待っている間の pkg のイベントを lastRelevantEventMs で数えるため、対象を pkg へ向けてから待つ
        XCTAssertTrue(method.contains("target = pkg;"), method)
        let quietReturn = try XCTUnwrap(method.range(of: "if (quietElapsed >= quietMs) return true;"), method)
        let capReturn = try XCTUnwrap(method.range(of: "if (remaining <= 0) return false;"), method)
        XCTAssertLessThan(quietReturn.lowerBound, capReturn.lowerBound)
        XCTAssertTrue(method.contains("return true;") && method.contains("return false;"), method)
        XCTAssertTrue(method.contains("lock.wait("), "busy-wait にしない")
    }
}
