// in-app の座標系・宛先の窓・ジェスチャの待ちの予算(dylib は swift test でリンクされないので、ソース走査で守る)

import XCTest

final class InAppScreenCoordinateSourceTests: XCTestCase {

    private static func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/\(name)"), encoding: .utf8)
    }

    private static func slice(_ code: String, from: String, to: String) throws -> String {
        let start = try XCTUnwrap(code.range(of: from), "見当たらない: \(from)")
        let end = try XCTUnwrap(code.range(of: to, range: start.upperBound..<code.endIndex), "見当たらない: \(to)")
        return String(code[start.lowerBound..<end.lowerBound])
    }

    /// 木の枠は画面座標。`convert(_:to: nil)` の窓の座標のまま返すのは `screenRect` の中と、窓の中だけで比べる並べ替えだけ
    func testViewFramesAreReportedInScreenCoordinates() throws {
        let snapshot = try Self.source("InAppSnapshot.swift")
        let frame = try Self.slice(snapshot, from: "static func axFrame(", to: "static func screenRect(_ view: UIView)")
        XCTAssertTrue(frame.contains("return screenRect(view)"))
        XCTAssertTrue(snapshot.contains("return window.convert(inWindow, to: nil as UIWindow?)"))
        let web = try Self.source("InAppWebViewDOM.swift")
        XCTAssertEqual(web.components(separatedBy: "InAppSnapshot.screenRect(CGRect(").count - 1, 2)
        let bridge = try Self.source("InAppBridge.swift")
        XCTAssertFalse(bridge.contains("view.convert(view.bounds, to: nil)"))
        XCTAssertFalse(bridge.contains("ancestor.convert(ancestor.bounds, to: nil)"))
        XCTAssertFalse(bridge.contains(".bounds, to: nil)"))
        XCTAssertTrue(bridge.contains("waitForStillFrame(window, rect: window.convert(rect, from: nil as UIWindow?)"))
        XCTAssertEqual(bridge.components(separatedBy: "window.convert(CGPoint(x: $0.fromX, y: $0.fromY), from: nil as UIWindow?)").count - 1, 2)
    }

    func testSynthTapConvertsTheScreenPointToTheWindow() throws {
        let body = try Self.slice(try Self.source("InAppBridge.swift"), from: "private func synthTap(", to: "private func notePageTap(")
        XCTAssertTrue(body.contains("let local = window.convert(point, from: nil as UIWindow?)"))
        XCTAssertTrue(body.contains("FTSynthTap(window, local)"))
    }

    func testPageFocusMarkConvertsTheScreenPointToTheWindow() throws {
        let body = try Self.slice(try Self.source("InAppWebViewDOM.swift"),
                                  from: "static func markFocusTarget(", to: "markFocusTargetJavaScript(")
        XCTAssertTrue(body.contains("webView.window?.convert(point, from: nil as UIWindow?)"))
    }

    /// ref 付きの type / clear の焦点のタップは、欄の載っている窓へ
    func testTypeAndClearTapTheWindowOfTheField() throws {
        let code = try Self.source("InAppBridge.swift")
        XCTAssertEqual(code.components(separatedBy: "try self.focusTapWindow(ref: ref, at: point, fallback: window,").count - 1, 2)
        XCTAssertTrue(code.contains("return nodeWindow(ref: ref) ?? fallback"))
    }

    /// 秒数を持つジェスチャは、その秒数を待ちの予算へ渡す(渡さないと実行中に 504「実行していない」)
    func testGestureSecondsEnterTheWaitBudget() throws {
        let code = try Self.source("InAppBridge.swift")
        XCTAssertTrue(code.contains("performWithSettle(blockBudgetMs: Int((press + moveSeconds) * 1000), operation: \"the drag\")"))
        XCTAssertTrue(code.contains("performWithSettle(blockBudgetMs: Int((points.map(\\.t).max() ?? 0) * 1000), operation: \"the pinch\")"))
    }

    /// 手前の別の面に隠れた一覧は選ばず、本物の払いへ回す
    func testSwipeDoesNotDriveAListBehindAnotherView() throws {
        let code = try Self.source("InAppBridge.swift")
        let target = try Self.slice(code, from: "private static func target(_ scrollViews: [UIScrollView]",
                                    to: "private static func hasRoom(")
        XCTAssertTrue(target.contains("return containing.filter { $0.isDescendant(of: hit) }"))
        XCTAssertTrue(code.contains("throughCover: true) {"))
        XCTAssertTrue(code.contains("InAppError(501, BridgeAPI.scrollCoveredPrefix"))
    }

    func testHiddenSubtreesAreNotSearchedForScrollViews() throws {
        let body = try Self.slice(try Self.source("InAppBridge.swift"), from: "private static func visibleScrollViews(",
                                  to: "private static func webContentScrollView(")
        let skip = try XCTUnwrap(body.range(of: "if v.isHidden || v.alpha <= 0.01 { continue }"))
        let descend = try XCTUnwrap(body.range(of: "stack.append(contentsOf: v.subviews)"))
        XCTAssertLessThan(skip.lowerBound, descend.lowerBound)
    }

    /// 根の画面がバーに置いた自前の `BackButton` は、去り際の戻るボタンとして落とさない
    func testRootOwnBarButtonIsNotDroppedAsALeavingBackButton() throws {
        let code = try Self.source("InAppSnapshot.swift")
        let body = try Self.slice(code, from: "private static func isLeavingBackButton(", to: "private static func isOwnBarItem(")
        XCTAssertTrue(body.contains("return !isOwnBarItem(node, of: nav.viewControllers.first)"))
    }
}
