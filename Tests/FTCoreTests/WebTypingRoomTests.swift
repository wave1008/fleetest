// iOS in-app の Web の1行の欄への本文の分け方。1桁ずつ分かれた欄ではページが焦点を進めた先へ続きを入れ、
// 値を非同期で書き戻す欄では、書き戻しが後の文字を消さないよう残りをまとめて入れる。本物の WKWebView で確かめる

import WebKit
import XCTest
@testable import FTCore

@MainActor
final class WebTypingRoomTests: XCTestCase {

    private final class Loaded: NSObject, WKNavigationDelegate {
        var done: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
    }

    private func page() async -> (WKWebView, Loaded) {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 600)), loaded = Loaded()
        web.navigationDelegate = loaded
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("""
                <!doctype html><body><textarea id=area></textarea><input id=plain><input id=limit maxlength=4>
                <div id=code></div><div id=lazy></div><div id=groups></div>
                <div id=late></div><div id=lateGroups></div><div id=blurs></div><div id=last></div>
                <input id=fmt0><input id=fmt30><input id=fmtAwait>
                <div id=renewed><input></div><div id=gone><input></div><div id=blursOpen><input><input></div><div id=date><input maxlength=2><input maxlength=2><input maxlength=4></div>
                <script>
                function fields(box, count, size, move) {
                  for (var i = 0; i < count; i++) {
                    var el = box.appendChild(document.createElement('input'));
                    el.maxLength = size;
                    el.addEventListener('input', function () {
                      var next = this.nextElementSibling;
                      if (this.value.length === size && next) move(next);
                    });
                  }
                }
                fields(code, 6, 1, function (next) { next.focus(); });
                fields(lazy, 6, 1, function (next) { setTimeout(function () { next.focus(); }, 0); });
                fields(groups, 4, 4, function (next) { next.focus(); });
                function later(next) { setTimeout(function () { next.focus(); }, 300); }
                fields(late, 6, 1, later);
                fields(lateGroups, 3, 4, later);
                fields(blurs, 4, 1, function (next) { document.activeElement.blur(); later(next); });
                // maxlength が無く、打った最後の1文字に差し替える欄(React の確認コード)
                fields(last, 6, 9, function () {});
                Array.from(last.children).forEach(function (el, i, all) {
                  el.addEventListener('input', function () { el.value = el.value.slice(-1); if (el.value && all[i + 1]) all[i + 1].focus(); });
                });
                // 打つたびに input を作り直す(焦点は遅れて戻る / 戻らない)。maxlength は無い
                function renew(box, back) {
                  box.firstChild.addEventListener('input', function () {
                    var next = document.createElement('input');
                    next.value = this.value;
                    this.replaceWith(next);
                    renew(box, back);
                    if (back) setTimeout(function () { next.focus(); next.setSelectionRange(9, 9); }, 300);
                  });
                }
                renew(renewed, true);
                renew(gone, false);
                // maxlength の無い欄で、焦点を外してから遅れて次へ進める
                blursOpen.firstChild.addEventListener('input', function () {
                  this.blur();
                  setTimeout(function () { blursOpen.lastChild.focus(); }, 300);
                });
                // 月・日は2文字で次へ進み、進むときに先頭の 0 を落とす
                Array.from(date.children).forEach(function (el, i, all) {
                  el.addEventListener('input', function () {
                    if (i < 2 && el.value.length === 2) { el.value = String(Number(el.value)); all[i + 1].focus(); }
                  });
                });
                function values(box) { return Array.from(box.children).map(function (el) { return el.value; }).join('|'); }
                // 打つたびに、その時の値を後で整形して書き戻す
                var writes = 0;
                function shape(v) { v = v.replace(/\\D/g, ''); return v.length > 3 ? v.slice(0, 3) + '-' + v.slice(3) : v; }
                [[fmt0, 0], [fmt30, 30]].forEach(function (pair) {
                  pair[0].addEventListener('input', function () {
                    var seen = pair[0].value;
                    writes++;
                    setTimeout(function () { pair[0].value = shape(seen); writes--; }, pair[1]);
                  });
                });
                fmtAwait.addEventListener('input', async function () {
                  var seen = fmtAwait.value;
                  writes++;
                  await null;
                  fmtAwait.value = shape(seen);
                  writes--;
                });
                </script>
                """, baseURL: nil)
        }
        return (web, loaded)
    }

    private func js(_ web: WKWebView, _ script: String) async throws -> String? {
        try await web.evaluateJavaScript(script) as? String
    }

    /// 満杯の欄・焦点の無い間に、焦点が移るのを待った回数
    private var waits = 0

    /// 続きを入れる欄が無くて入れなかった分(ブリッジは 422 にする)
    private var unsent = ""

    /// ブリッジ(`handleType`・`nextPiece`)と同じ順で入れ、挿入した分けを返す
    private func type(_ text: String, into element: String, of web: WKWebView) async throws -> [String] {
        _ = try await js(web, "\(element).focus(); ''")
        var rest = text, pieces: [String] = []
        unsent = ""
        while !rest.isEmpty {
            func ask() async throws -> Int {
                let room = try await web.callAsyncJavaScript(WebViewDOM.typingRoomJavaScript, arguments: ["starts": pieces.isEmpty],
                                                             in: nil, contentWorld: .page) as? String
                return try XCTUnwrap(room.flatMap { Int($0) })
            }
            let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
            var room = try await ask()
            while room == WebViewDOM.fullRoom || room == WebViewDOM.noFocusRoom, Date() < deadline {
                waits += 1
                try await Task.sleep(for: .seconds(FocusWait.pollSeconds))
                room = try await ask()
            }
            guard let piece = WebViewDOM.nextPiece(of: rest, room: room) else {
                unsent = rest
                break
            }
            _ = try await js(web, "document.execCommand('insertText', false, '\(piece)'); ''")
            pieces.append(piece)
            rest = String(rest.dropFirst(piece.count))
        }
        return pieces
    }

    func testTheRestFollowsTheFocusIntoTheNextFields() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (box, text, expected) in [("code", "135790", "1|3|5|7|9|0"), ("lazy", "135790", "1|3|5|7|9|0"),
                                      ("groups", "4242123456789012", "4242|1234|5678|9012")] {
            _ = try await type(text, into: "\(box).firstChild", of: web)
            let values = try await js(web, "values(\(box))")
            XCTAssertEqual(values, expected, box)
        }
    }

    /// 焦点を遅れて進めるページ(焦点を外してから進める形も)。満杯の欄へ残りを入れると捨てられる
    func testAFullFieldWaitsForTheFocusToMoveLater() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (box, text, expected) in [("late", "135790", "1|3|5|7|9|0"), ("lateGroups", "424212345678", "4242|1234|5678"),
                                      ("blurs", "1357", "1|3|5|7")] {
            waits = 0
            _ = try await type(text, into: "\(box).firstChild", of: web)
            let values = try await js(web, "values(\(box))")
            XCTAssertEqual(values, expected, box)
            XCTAssertGreaterThan(waits, 0, box)
        }
    }

    /// 待つのは満杯の欄だけ。上限の無い欄・まだ入る欄では待たず、焦点が移らない満杯の欄には待った後に残りを入れる
    func testOnlyAFullFieldWaits() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (id, text) in [("plain", "1234567"), ("area", "1234567"), ("limit", "1234"), ("fmt30", "1234567")] {
            _ = try await type(text, into: id, of: web)
            XCTAssertEqual(waits, 0, id)
        }
        _ = try await js(web, "limit.value = ''; ''")
        let sent = try await type("1234567", into: "limit", of: web)
        XCTAssertEqual(sent, ["1", "234", "567"])
        XCTAssertGreaterThan(waits, 0)
    }

    /// 続きの途中で焦点が無い間は maxlength によらず待ち、戻った欄へ入れる
    func testTheRestWaitsWhileNothingHasTheFocus() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (box, text, expected) in [("renewed", "123", "123"), ("blursOpen", "123", "1|23")] {
            waits = 0
            _ = try await type(text, into: "\(box).firstChild", of: web)
            let values = try await js(web, "values(\(box))")
            XCTAssertEqual(values, expected, box)
            XCTAssertEqual(unsent, "", box)
            XCTAssertGreaterThan(waits, 0, box)
        }
    }

    /// 焦点が戻らなければ入れない(どこにも入らないのに挿入は成功する)。最初の1片は焦点が無くても従来どおり全部
    func testTheRestIsNotSentWhenTheFocusNeverComesBack() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        let sent = try await type("123", into: "gone.firstChild", of: web)
        XCTAssertEqual(sent, ["1"])
        XCTAssertEqual(unsent, "23")
        _ = try await js(web, "document.activeElement.blur(); ''")
        let first = try await web.callAsyncJavaScript(WebViewDOM.typingRoomJavaScript, arguments: ["starts": true],
                                                      in: nil, contentWorld: .page) as? String
        XCTAssertEqual(first, "0")
    }

    /// 焦点が欄から欄へ移った回だけ、ページが先頭へ動かされうる(1つの欄は必ず2片に分かれるので、分けたことでは決めない)
    func testOnlyTypingAcrossFieldsMayMoveThePage() async throws {
        for (element, text, expected) in [("plain", "1234567", ""), ("limit", "1234", ""), ("area", "1234567", ""),
                                          ("code.firstChild", "13", "yes"), ("groups.firstChild", "42421", "yes")] {
            let (web, loaded) = await page()
            withExtendedLifetime(loaded) {}
            _ = try await type(text, into: element, of: web)
            let across = try await js(web, WebViewDOM.typedAcrossFieldsJavaScript)
            XCTAssertEqual(across, expected, element)
        }
    }

    func testOnlyAJumpToTheTopIsUndone() {
        XCTAssertTrue(WebViewDOM.jumpedToTop(from: 900, to: -62, top: -62))
        XCTAssertTrue(WebViewDOM.jumpedToTop(from: 900, to: 0.5, top: 0), "丸めの誤差")
        XCTAssertFalse(WebViewDOM.jumpedToTop(from: 900, to: 300, top: -62), "ページが自分で送った見出し")
        XCTAssertFalse(WebViewDOM.jumpedToTop(from: 900, to: 1500, top: -62))
        XCTAssertFalse(WebViewDOM.jumpedToTop(from: 900, to: 0, top: -62), "インセットの分だけ先頭でない")
        XCTAssertFalse(WebViewDOM.jumpedToTop(from: -62, to: -62, top: -62), "元から先頭")
    }

    /// 月・日の先頭の 0 を落とすページは、文字を捨てたと言わない
    func testLeadingZerosAPageTrimsAreNotReported() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        let trimmed = try await dropped("01022026", from: "date", of: web)
        let values = try await js(web, "values(date)")
        XCTAssertEqual(values, "1|2|2026")
        XCTAssertFalse(trimmed)
        for (typed, held) in [("0102", "1\n2"), ("1002", "10\n2"), ("0900", "9\n0"), ("01/02/2026", "1\n2\n2026")] {
            XCTAssertFalse(WebViewDOM.droppedText(typed: typed, heldIn: held), "\(typed) → \(held)")
        }
        for (typed, held) in [("0112", "1\n2"), ("1200", "1\n2"), ("01022026", "1\n2\n202"), ("1357902", "1\n3\n5\n7\n9\n2"),
                              ("1357900", "1\n3\n5\n7\n9\n0"), ("424200000", "4242\n0000")] {
            XCTAssertTrue(WebViewDOM.droppedText(typed: typed, heldIn: held), "\(typed) → \(held)")
        }
    }

    private func dropped(_ text: String, from box: String, of web: WKWebView) async throws -> Bool {
        _ = try await type(text, into: "\(box).firstChild", of: web)
        let fields = try await js(web, WebViewDOM.typedFieldsJavaScript)
        return WebViewDOM.droppedText(typed: text, heldIn: try XCTUnwrap(fields))
    }

    /// 欄の数を超えた桁を捨てたページ。最後の欄が満杯で捨てる形と、最後の1文字に差し替える形
    func testCharactersBeyondTheSplitFieldsAreReported() async throws {
        for (box, fits, tooMany) in [("code", "135790", "1357902"), ("last", "135790", "1357902"), ("late", "135790", "1357902")] {
            let (web, loaded) = await page()
            withExtendedLifetime(loaded) {}
            let extra = try await dropped(tooMany, from: box, of: web)
            XCTAssertTrue(extra, box)
            _ = try await js(web, "Array.from(\(box).children).forEach(function (el) { el.value = ''; }); ''")
            let whole = try await dropped(fits, from: box, of: web)
            XCTAssertFalse(whole, box)
        }
    }

    func testOneFieldOrAnEmptiedPageSaysNothing() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        _ = try await type("1234567", into: "limit", of: web)
        let single = try await js(web, WebViewDOM.typedFieldsJavaScript)
        XCTAssertEqual(single, "")
        _ = try await type("1357902", into: "code.firstChild", of: web)
        _ = try await js(web, "Array.from(code.children).forEach(function (el) { el.value = ''; }); ''")
        let emptied = try await js(web, WebViewDOM.typedFieldsJavaScript)
        XCTAssertFalse(WebViewDOM.droppedText(typed: "1357902", heldIn: try XCTUnwrap(emptied)), "そろった後に空にする")
        XCTAssertFalse(WebViewDOM.droppedText(typed: "1234-5678", heldIn: "1234\n5678"), "区切りだけを捨てる")
        XCTAssertFalse(WebViewDOM.droppedText(typed: "1234", heldIn: "•\n•\n•"), "伏せ字")
        XCTAssertFalse(WebViewDOM.droppedText(typed: "1234", heldIn: "9\n1\n2"), "打っていない文字が残る")
        XCTAssertFalse(WebViewDOM.droppedText(typed: "ab", heldIn: "A\nB"))
        XCTAssertTrue(WebViewDOM.droppedText(typed: "１２３", heldIn: "1\n2"))
    }

    /// 叩いた点(値の途中)にカーソルが立った欄。email / number は setSelectionRange が例外になる
    func testTheCursorGoesToTheEndOfTheField() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (type, value) in [("text", "abcdef"), ("tel", "123456"), ("password", "abcdef"), ("email", "a@bcdef"), ("number", "123456")] {
            _ = try await js(web, """
                plain.type = '\(type)'; plain.value = '\(value)'; plain.focus();
                try { plain.setSelectionRange(2, 2); } catch (e) {
                  getSelection().modify('move', 'backward', 'documentboundary');
                  getSelection().modify('move', 'forward', 'character');
                }
                document.execCommand('insertText', false, '9'); ''
                """)
            let middle = try await js(web, "plain.value")
            XCTAssertFalse(try XCTUnwrap(middle).hasSuffix("9"), "\(type): 途中に立っていない")
            _ = try await web.evaluateJavaScript(WebViewDOM.moveCursorToEndJavaScript, in: nil, contentWorld: .defaultClient)
            _ = try await js(web, "document.execCommand('insertText', false, '7'); ''")
            let end = try await js(web, "plain.value")
            XCTAssertEqual(end, middle.map { $0 + "7" }, type)
        }
        _ = try await js(web, "area.value = 'ab\\ncd'; area.focus(); area.setSelectionRange(1, 1); ''")
        _ = try await js(web, WebViewDOM.moveCursorToEndJavaScript)
        _ = try await js(web, "document.execCommand('insertText', false, '7'); ''")
        let lines = try await js(web, "area.value")
        XCTAssertEqual(lines, "ab\ncd7")
    }

    /// 入れた後に焦点の欄が見えなくなっていれば、ブリッジはページを入れる前の位置へ戻す
    func testTheFocusedFieldIsKnownToBeOffTheScreen() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        _ = try await js(web, "document.body.style.height = '4000px'; plain.focus(); plain.scrollIntoView(); ''")
        let shown = try await js(web, WebViewDOM.focusedFieldShownJavaScript)
        XCTAssertEqual(shown, "shown")
        _ = try await js(web, "document.body.style.paddingTop = '3000px'; scrollTo(0, 0); ''")
        let hidden = try await js(web, WebViewDOM.focusedFieldShownJavaScript)
        XCTAssertEqual(hidden, "hidden")
        _ = try await js(web, "plain.blur(); ''")
        let none = try await js(web, WebViewDOM.focusedFieldShownJavaScript)
        XCTAssertEqual(none, "")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        // 位置を戻すのは欄から欄へ移った回だけで、Enter を送る前
        XCTAssertTrue(source.contains("return hasTrailingNewline && !mayJump ? pressReturn() : true"))
        XCTAssertTrue(source.contains("mayJump = InAppWebViewDOM.mayJumpToTop(webView: typingPage, from: pageBefore)"))
        let gate = try XCTUnwrap(source.range(of: "if mayJump, let typingPage, let pageBefore {"))
        let restore = try XCTUnwrap(source.range(of: "InAppWebViewDOM.keepTypedFieldOnScreen(webView: typingPage, from: pageBefore)"))
        let enter = try XCTUnwrap(source.range(of: "continues: true) { _ in pressReturn() }"))
        XCTAssertLessThan(gate.lowerBound, restore.lowerBound)
        XCTAssertLessThan(restore.lowerBound, enter.lowerBound)
        let moved = try XCTUnwrap(source.range(
            of: "if hasTrailingNewline, focusedPage() !== typingPage || !InAppWebViewDOM.isFocusOnLastTypedField(webView: typingPage) {"))
        XCTAssertLessThan(restore.lowerBound, moved.lowerBound)
        XCTAssertLessThan(moved.lowerBound, enter.lowerBound)
        let page = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppWebViewDOM.swift"), encoding: .utf8)
        XCTAssertTrue(page.contains("evaluate(webView, { WebViewDOM.typedAcrossFieldsJavaScript }) == \"yes\""))
        XCTAssertTrue(page.contains("guard !disabled, jumped, evaluate(webView, { WebViewDOM.focusedFieldShownJavaScript }) == \"hidden\""))
    }

    /// そろうと自動で送信して焦点を移すページでは、Return を移った先へ送らない
    func testTheFocusIsKnownToHaveLeftTheLastTypedField() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        _ = try await type("12", into: "code.firstChild", of: web)
        let next = try await js(web, WebViewDOM.focusOnLastTypedFieldJavaScript)
        XCTAssertEqual(next, "yes", "桁が足りず、焦点は次の欄へ進んだ")
        _ = try await js(web, "code.firstChild.focus(); ''")
        let back = try await js(web, WebViewDOM.focusOnLastTypedFieldJavaScript)
        XCTAssertEqual(back, "", "誤りで最初の欄へ戻した")
        _ = try await js(web, "__fleetestTyped[__fleetestTyped.length - 1].focus(); ''")
        let stays = try await js(web, WebViewDOM.focusOnLastTypedFieldJavaScript)
        XCTAssertEqual(stays, "yes")
        _ = try await js(web, "plain.focus(); ''")
        let moved = try await js(web, WebViewDOM.focusOnLastTypedFieldJavaScript)
        XCTAssertEqual(moved, "")
        _ = try await js(web, "plain.blur(); delete window.__fleetestTyped; ''")
        let replaced = try await js(web, WebViewDOM.focusOnLastTypedFieldJavaScript)
        XCTAssertEqual(replaced, "", "ページが替わった")
    }

    /// 本文の一部が入った後の失敗は「まだ何もしていない」と言わず、撃ち直しを誘う 409 にもしない
    func testAFailureAfterTheFirstPartSaysWhatIsAlreadyInTheField() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let loop = try XCTUnwrap(source.range(of: "while inserted, !rest.isEmpty {"))
        let end = try XCTUnwrap(source.range(of: "guard hasTrailingNewline, !enterFired else {", range: loop.upperBound..<source.endIndex))
        let body = source[loop.upperBound..<end.lowerBound]
        XCTAssertEqual(body.components(separatedBy: "try performSettlingIfMoved(").count - 1, 2)
        XCTAssertEqual(body.components(separatedBy: "where error.status == 504 {\n").count - 1, 2)
        XCTAssertEqual(body.components(separatedBy: "throw Self.busyAfterTyping(").count - 1, 2)
        XCTAssertEqual(body.components(separatedBy: "where error.status == 409 {").count - 1, 2)
        XCTAssertTrue(body.contains("throw partlyTyped(missing: rest.count)"))
        let message = try XCTUnwrap(source.range(of: "private static func busyAfterTyping("))
        let text = source[message.upperBound...].prefix(1100)
        XCTAssertTrue(body.contains("(withReturn ? \" and the Return key\" : \"\")"), "続けて送った Return も後から届きうる")
        XCTAssertTrue(text.contains("; the Return key was not sent"))
        XCTAssertTrue(text.contains("character(s) are already in the field"))
        XCTAssertFalse(text.contains("nothing was performed"))
    }

    func testTheBridgeMovesTheCursorBeforeTheFirstInsertion() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let move = try XCTUnwrap(source.range(
            of: "if tappedField || followsFieldTap, let page = focusedPage() { InAppWebViewDOM.moveCursorToEnd(webView: page) }"))
        let insert = try XCTUnwrap(source.range(of: "inserted = FTInsertTextIntoFirstResponder(piece)"))
        XCTAssertLessThan(move.lowerBound, insert.lowerBound)
        // XCUITest が打つ欄(Compose・Flutter・RNCWebView)は /pagefocus が、焦点が移ったと確かめた後に寄せる
        let focus = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppPageFocus.swift"), encoding: .utf8)
        XCTAssertTrue(focus.contains("if moved, req.cursorToEnd == true { InAppWebViewDOM.moveCursorToEnd(webView: page) }"))
        XCTAssertTrue(source.contains("if wasSplit, let typingPage, InAppWebViewDOM.droppedText(webView: typingPage, typed: main) {"))
    }

    func testTheBridgeWaitsOnlyOnTheFullAndNoFocusAnswers() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppPageFocus.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("while room == WebViewDOM.fullRoom || room == WebViewDOM.noFocusRoom, Date() < deadline {"))
        XCTAssertTrue(source.contains("let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)\n        var room = InAppWebViewDOM.typingRoom("))
    }

    func testAFieldThatKeepsTheFocusGetsTheRestAtOnce() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (id, pieces) in [("plain", ["1", "234567"]), ("limit", ["1", "234", "567"]), ("area", ["1234567"])] {
            let sent = try await type("1234567", into: id, of: web)
            XCTAssertEqual(sent, pieces, id)
        }
    }

    /// 1文字ずつ全部入れると、前の文字までの書き戻しが後の文字を消しうる(30ms の書き戻しの間に次の文字が入る)
    func testAnAsynchronousWriteBackDoesNotLoseLaterCharacters() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for id in ["fmt0", "fmt30", "fmtAwait"] {
            _ = try await type("1234567", into: id, of: web)
            let deadline = Date().addingTimeInterval(5)
            while try await js(web, "String(writes)") != "0", Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
            let value = try await js(web, "\(id).value")
            XCTAssertEqual(value, "123-4567", id)
        }
    }

    func testAPieceNeverSplitsACharacter() {
        XCTAssertEqual(WebViewDOM.nextPiece(of: "abc", room: 0), "abc", "0 = 残り全部")
        XCTAssertEqual(WebViewDOM.nextPiece(of: "abc", room: WebViewDOM.fullRoom), "abc", "待っても移らなければ残り全部")
        XCTAssertNil(WebViewDOM.nextPiece(of: "abc", room: WebViewDOM.noFocusRoom), "焦点が戻らなければ入れない")
        XCTAssertEqual(WebViewDOM.nextPiece(of: "abc", room: 1), "a")
        XCTAssertEqual(WebViewDOM.nextPiece(of: "😀a", room: 1), "😀", "UTF-16 で2でも1文字は分けない")
        XCTAssertEqual(WebViewDOM.nextPiece(of: "a😀b", room: 2), "a")
    }
}
