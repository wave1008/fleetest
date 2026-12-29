// OI-163 ⑬⑭: 入力接続を見る2つの直し(InputInjector)の形をソース走査で固定する(ブリッジはデバイスでしか動かない)。
// ⑬ 接続が閉じた欄への pressEnter を撃たずに no-input-focus で断る / ⑭ 押せるだけの要素への type を焦点の接続へ回す。

import XCTest

final class AndroidInputConnectionGuardSourceTests: XCTestCase {

    private func read(_ relative: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(relative)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// マーカーの中か直後の最初の `{` から、対応する `}` までの本体(両端を含む)。文字数で切らない = 本体が伸びても検査が範囲の外へ押し出されない。
    /// 深さは文字列("…"・"""…"""・'…')とコメント(//・/* */)の中の波括弧を数えない(Java と Swift の両方を読む)。
    /// 見つからない・閉じないのは走査が外れた = 退行かもしれない。飛ばさずに落とす
    private func body(of marker: String, in source: String) throws -> String {
        guard let r = source.range(of: marker) else { XCTFail("\(marker) が見つからない"); return "" }
        // マーカーの先頭から数える(マーカー自体が `{` で終わる形があるので、後ろから数えると本体の中の最初の `{` を開きと取り違える)
        let chars = Array(source[r.lowerBound...])
        var i = 0, depth = 0, start: Int?
        func at(_ k: Int, _ s: String) -> Bool {
            let p = Array(s)
            return k + p.count <= chars.count && Array(chars[k..<(k + p.count)]) == p
        }
        while i < chars.count {
            if at(i, "//") {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            if at(i, "/*") {
                i += 2
                while i < chars.count, !at(i, "*/") { i += 1 }
                i += 2
                continue
            }
            if at(i, "\"\"\"") {
                i += 3
                while i < chars.count, !at(i, "\"\"\"") { i += chars[i] == "\\" ? 2 : 1 }
                i += 3
                continue
            }
            if chars[i] == "\"" || chars[i] == "'" {
                let quote = chars[i]
                i += 1
                while i < chars.count, chars[i] != quote, chars[i] != "\n" { i += chars[i] == "\\" ? 2 : 1 }
                i += 1
                continue
            }
            if chars[i] == "{" {
                if start == nil { start = i }
                depth += 1
            } else if chars[i] == "}", start != nil {
                depth -= 1
                if depth == 0, let s = start { return String(chars[s...i]) }
            }
            i += 1
        }
        XCTFail("\(marker) の本体の閉じ括弧が見つからない")
        return ""
    }

    func testPressImeEnterRefusesWhenInputConnectionIsClosed() throws {
        let enter = try body(of: "static String pressImeEnter(UiAutomation ua) {", in: try read("AndroidRunner/src/com/example/ftbridge/InputInjector.java"))
        guard let guardAt = enter.range(of: "Boolean.FALSE.equals(served.live)"),
              let fireAt = enter.range(of: "performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER") else {
            return XCTFail("接続の確認か ACTION_IME_ENTER の発火が見つからない")
        }
        XCTAssertLessThan(guardAt.lowerBound, fireAt.lowerBound, "接続の確認は発火の前")
        let refusal = String(enter[guardAt.upperBound...].prefix(300))
        XCTAssertTrue(refusal.contains("409") && refusal.contains("\"no-input-focus: "),
                      "断りは 409 + no-input-focus 接頭辞(ホストが keyevent へ落とさない目印)")
    }

    func testServedInputConnectionReadsDumpsysAndTreatsUnreadableAsUnknown() throws {
        let source = try read("AndroidRunner/src/com/example/ftbridge/InputInjector.java")
        XCTAssertTrue(source.contains("\"mServedInputConnection=\""))
        let read = try body(of: "static Boolean servedInputConnection(UiAutomation ua) {", in: source)
        XCTAssertTrue(read.contains("!value.equals(\"null\")"), "null と明示されたときだけ FALSE")
        XCTAssertTrue(read.contains("return null;"), "読めないときは null(断らない)")
        // pressEnter は入力欄の情報と1回で読む。同じ3値(null = 読めない)
        let combined = try body(of: "private static ServedEditor servedEditor(UiAutomation ua) {", in: source)
        XCTAssertTrue(combined.contains("out.live = !value.equals(\"null\")"))
    }

    func testTypeWithRefFallsBackToFocusedConnectionAfterFocusGrace() throws {
        let source = try read("AndroidRunner/src/com/example/ftbridge/InputInjector.java")
        let typeAt = try body(of: "static String setTextAppendingAt(", in: source)
        guard let fb = typeAt.range(of: "SystemClock.uptimeMillis() >= focusGraceUntil\n                        && hasNodeWithId(root, shortId)") else {
            return XCTFail("焦点の猶予を待ってから回す条件が見つからない(前の欄へ打つ事故の砦)")
        }
        let tail = String(typeAt[fb.lowerBound...].prefix(800))
        XCTAssertTrue(tail.contains("focusMovedSincePress(focusedEditable(root), focusBeforePress)"))
        XCTAssertTrue(tail.contains("Boolean.TRUE.equals(servedInputConnection(ua))"))
        // 焦点の接続へ打つ(切られた末尾の注記があれば焦点の接続の注記に続ける)
        XCTAssertTrue(tail.contains("String truncated = setTextAppending(ua, text, SET_TEXT_APPENDING_DEADLINE_MS, replaceAll);")
                      && tail.contains("return truncated == null ? FOCUSED_CONNECTION_NOTE : FOCUSED_CONNECTION_NOTE + \"; \" + truncated;"), tail)
    }

    func testRouterCarriesTheFallbackNoteInOKResponse() throws {
        let router = try body(of: "private BridgeHttpServer.Response handleType(", in: try read("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java"))
        XCTAssertTrue(router.contains("String note = InputInjector.setTextAppendingAt("))
        XCTAssertTrue(router.contains("\\\"note\\\":"), "OKResponse.note に載せる(ホストは lastActionNote で拾う)")
    }

    /// ブリッジの注記(OKResponse.note)は BridgeClient.lastActionNote に入るが、Android の読み手は AndroidDriver.lastActionNote を読む。
    /// type が拾って渡し、読んだら消える(後の別の操作に古い注記を付けない)
    func testAndroidDriverCarriesTheTypeNoteOnceToTheReader() throws {
        let src = try read("Sources/FTAndroid/AndroidDriver.swift") + "\n" + read("Sources/FTAndroid/AndroidDriver+TextInput.swift")
        XCTAssertEqual(src.components(separatedBy: "return $0.lastActionNote").count - 1, 4,
                       "type の2経路(末尾の改行の有無)・clearInput・pressEnter のどれかで注記を拾っていない")
        let getter = try body(of: "public var lastActionNote: String? {", in: src)
        XCTAssertTrue(getter.contains("defer { pendingTypeNote = nil }"), "読んだ後に消していない")
    }
}
