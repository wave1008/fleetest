// 入力・消去の欄の追い方と、NumberPicker の控え・払いの始点・失敗と注記の事実をソース走査で固定する(ブリッジはデバイスでしか動かない)。

import XCTest

final class InputInjectorHeldFieldSourceTests: XCTestCase {

    private func read(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("AndroidRunner/src/com/example/ftbridge/\(file)"), encoding: .utf8)
    }

    private func slice(_ text: String, from: String, to: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: from), from)
        let end = try XCTUnwrap(text.range(of: to, range: start.upperBound..<text.endIndex), to)
        return String(text[start.lowerBound..<end.lowerBound])
    }

    func testFieldIsResolvedBeforeThePressAndCarriedToTypingAndClearing() throws {
        let router = try read("BridgeRouter.java")
        for (from, to) in [("private BridgeHttpServer.Response handleType(", "private String withSingleLineNote("),
                           ("private BridgeHttpServer.Response handleClear(", "private BridgeHttpServer.Response handleSwipe(")] {
            let body = try slice(router, from: from, to: to)
            let held = try XCTUnwrap(body.range(of: "InputInjector.editableBeforePress("), from)
            let press = try XCTUnwrap(body.range(of: "tapUnlessAlreadyFocused(center"), from)
            XCTAssertLessThan(held.lowerBound, press.lowerBound, "欄は押す前に引く")
            XCTAssertTrue(body.contains("refIds.get(ref), held, windowBeforePress,"), "引いた欄・窓を渡していない")
            let window = try XCTUnwrap(body.range(of: "int windowBeforePress = InputInjector.activeWindowId("), from)
            XCTAssertLessThan(window.lowerBound, press.lowerBound, "窓は押す前に読む")
        }
    }

    func testHeldFieldIsUsedWhileItRefreshesAndOnlyWithoutAnId() throws {
        let injector = try read("InputInjector.java")
        let before = try slice(injector, from: "static AccessibilityNodeInfo editableBeforePress(", to: "static String setTextAppendingAt(")
        XCTAssertTrue(before.contains("if (shortId != null) return null;"))
        // 編集できない日付の欄は held が null になる。それでも窓は比べる
        XCTAssertTrue(before.contains("int before = held != null ? held.getWindowId() : windowBeforePress;"))
        XCTAssertTrue(before.contains("if (before == UNKNOWN_WINDOW || root == null || refound == null || before == root.getWindowId()) return true;"))
        XCTAssertTrue(before.contains("return refound.isFocused();"), "別の窓の焦点の無い欄を使っている")
        let typing = try slice(injector, from: "static String setTextAppendingAt(", to: "private static String refindFacts(")
        XCTAssertTrue(typing.contains("if (target == null && shortId == null && heldInFrontWindow(held, root)) {"))
        XCTAssertTrue(typing.contains("if (pinned == null && fresh) held = target;"))
        let clearing = try slice(injector, from: "static String clearTextAt(", to: "private static final String LOST_WHILE_CLEARING")
        XCTAssertTrue(clearing.contains(": heldInFrontWindow(held, root) ? held"))
        // 押して別の窓(日付のダイアログ)が開いたら、点に在る焦点の無い欄を消さない・書かない
        XCTAssertTrue(typing.contains("boolean otherWindow = pinned == null && shortId == null && !mayUseRefound(held, windowBeforePress, root, target);"))
        XCTAssertTrue(typing.contains("if (otherWindow) target = null;"))
        XCTAssertTrue(clearing.contains("if (pinned == null && shortId == null && !mayUseRefound(held, windowBeforePress, root, target)) {"))
    }

    func testPickerKeepsTheSameNodeForTheSameRefAndForgetsItOnSnapshot() throws {
        let router = try read("BridgeRouter.java")
        let lookup = try slice(router, from: "private AccessibilityNodeInfo numberPickerForRef(", to: "private BridgeHttpServer.Response handlePickerType(")
        XCTAssertTrue(lookup.contains("if (ref == cachedPickerRef && cachedPicker != null) {"))
        XCTAssertFalse(lookup.contains("cachedPicker.getBoundsInScreen"), "控えを枠で捨てて別のホイールを引いている")
        let snapshot = try slice(router, from: "private BridgeHttpServer.Response handleSnapshot(", to: "private BridgeHttpServer.Response handleTap(")
        XCTAssertTrue(snapshot.contains("cachedPickerRef = -1;"), "ref が振り直されても控えが残る")
    }

    func testDefaultSwipeStartsOutsideTheFocusedFieldOnlyWhenTheKeyboardIsHidden() throws {
        let router = try read("BridgeRouter.java")
        let swipe = try slice(router, from: "private BridgeHttpServer.Response handleSwipe(", to: "private void moveStartOffFocusedField(")
        let moved = try XCTUnwrap(swipe.range(of: "moveStartOffFocusedField(from, to, vertical, screen);"))
        let custom = try XCTUnwrap(swipe.range(of: "if (path != null) {"))
        XCTAssertLessThan(custom.lowerBound, moved.lowerBound, "ホストが指定した座標は変えない")
        let body = try slice(router, from: "private void moveStartOffFocusedField(", to: "private static final double SWIPE_FIELD_GAP")
        XCTAssertTrue(body.contains("if (InputInjector.imeWindowVisible(ua())) return;"))
        XCTAssertTrue(body.contains("if (!bounds.contains((int) from[0], (int) from[1])) return;"))
    }

    func testAppendToADecoratedReadbackAndWebNumberFailuresSayTheFact() throws {
        let injector = try read("InputInjector.java")
        XCTAssertTrue(injector.contains("readBack.contains(written)"))
        XCTAssertTrue(injector.contains("!decoratedNode.equals(node) || !current.equals(decoratedRead)) return null;"))
        XCTAssertEqual(injector.components(separatedBy: "joinNotes(decorationNote(").count - 1, 2, "ref あり・なしの2経路")
        XCTAssertEqual(injector.components(separatedBy: "rememberDecoration(").count - 1, 3)
        XCTAssertTrue(try read("WebNumberField.java").contains("!= android.text.InputType.TYPE_CLASS_NUMBER) return false;"))
        XCTAssertEqual(injector.components(separatedBy: "WebNumberField.fact(pinned != null ? pinned : held)").count - 1, 2,
                       "入力と消去の失敗文")
    }
}
