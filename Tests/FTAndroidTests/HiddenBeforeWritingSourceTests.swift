// 書く前にキーボードで欄が木から消えた回の復帰を固定する(ブリッジはデバイスでしか動かないのでソースを読む)。
// 破ると: 送った後にも閉じて書き直し、二重に入力する

import XCTest

final class HiddenBeforeWritingSourceTests: XCTestCase {

    private func read(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("AndroidRunner/src/com/example/ftbridge/\(file)"), encoding: .utf8)
    }

    /// 入力と消去の両方で、ACTION_SET_TEXT を1度も送っていない間だけ。印は送る前に立てる(受理されない・例外になった回も「送った」)
    func testRunsOnlyWhileNothingWasSent() throws {
        let source = try read("InputInjector.java")
        for (function, next) in [("static String setTextAppendingAt(", "private static String refindFacts("),
                                 ("static String clearTextAt(", "private static final String LOST_WHILE_CLEARING")] {
            let start = try XCTUnwrap(source.range(of: function)), end = try XCTUnwrap(source.range(of: next))
            let body = source[start.lowerBound..<end.lowerBound]
            XCTAssertTrue(body.contains("if (!attempted && hiddenBefore.closeIfHidden(ua, root, "), function)
            XCTAssertEqual(body.components(separatedBy: "ACTION_SET_TEXT, args)").count - 1, 1, function)
            XCTAssertEqual(body.components(separatedBy: "attempted = true;\n                        if (target.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args))").count - 1, 1, function)
            XCTAssertEqual(body.components(separatedBy: "attempted = false;").count - 1, 1, "印を下ろしている: \(function)")
            XCTAssertTrue(body.contains("hiddenBefore.fact()"), function)
            XCTAssertTrue(body.contains("hiddenBefore.note()"), function)
            XCTAssertTrue(body.contains("+ refusedSetTextFact(attempted, accepted)"), function)
        }
        XCTAssertEqual(source.components(separatedBy: "hiddenBefore.closeIfHidden(").count - 1, 2)
    }

    /// 1回だけ・同じ窓が前面・キーボードが出ている・別の欄が焦点を持たない、を確かめてから閉じる。書かない・押さない
    func testGatesComeBeforeTheBackKey() throws {
        let source = try read("HiddenBeforeWriting.java")
        for forbidden in ["performAction", "InputInjector.tap", "setTextAppending(", "reconnectInput"] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
        let close = try XCTUnwrap(source.range(of: "InputInjector.closeKeyboard(ua);"))
        for gate in ["if (found || closed || shortId == null || root == null) {",
                     "if (now - missingSince < MISSING_MS) return false;",
                     "if (seen == null && InputInjector.hasNodeWithId(root, shortId)) return false;",
                     "if (window < 0 || root.getWindowId() != window) return false;",
                     "if (focus != null && focus.refresh()) return false;",
                     "if (InputInjector.activeWindowId(ua) != window || !InputInjector.imeWindowVisible(ua)) return false;",
                     "closed = true;"] {
            let at = try XCTUnwrap(source.range(of: gate), gate)
            XCTAssertLessThan(at.lowerBound, close.lowerBound, gate)
        }
    }

    /// 端末に HTTP プロキシが設定されていると、端末内の VM サービスへの問い合わせ(URI は合言葉を含む)がプロキシへ出て失敗する
    func testTheVMServiceIsAskedWithoutTheDeviceProxy() throws {
        let source = try read("FlutterSemanticsOrder.java")
        XCTAssertEqual(source.components(separatedBy: ".openConnection(").count - 1, 1)
        XCTAssertTrue(source.contains(".openConnection(java.net.Proxy.NO_PROXY)"))
        XCTAssertTrue(source.contains("conn.setInstanceFollowRedirects(false);"))
    }
}
