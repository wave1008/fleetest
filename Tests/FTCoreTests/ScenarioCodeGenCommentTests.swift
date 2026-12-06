// ScenarioCodeGen の `comments:`(コマンド行の前の1行コメント。DR-271)の固定。
// 既定(nil)では従来の出力と1バイトも変わらないこと・全ての行種に ja / en の文面があること・番号入り id の TODO・
// `scroll:` の理由・TODO 行を二重にコメントしないことを見る。

import XCTest
@testable import FTCore

final class ScenarioCodeGenCommentTests: XCTestCase {

    private func render(_ steps: [FlowStep], comments: ScenarioCommentLanguage?,
                        notes: [Int: [String]] = [:]) -> String {
        ScenarioCodeGen.render(
            flow: Flow(name: "n", app: "com.example.app", goal: nil, generatedBy: "t", steps: steps),
            className: "C", generatedBy: "t", emptyExpectation: true, notesBeforeStep: notes, comments: comments)
    }

    private func trimmedLines(_ code: String) -> [String] {
        code.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// コマンド行の1つ前の行
    private func lineBefore(_ command: String, in code: String) -> String? {
        let lines = trimmedLines(code)
        guard let index = lines.firstIndex(where: { $0.hasPrefix(command) }), index > 0 else { return nil }
        return lines[index - 1]
    }

    private func label(_ text: String) -> FlowLocator { FlowLocator(label: text) }

    private func assertComment(_ step: FlowStep, command: String, ja: String, en: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        let jaCode = render([step], comments: .ja), enCode = render([step], comments: .en)
        XCTAssertEqual(lineBefore(command, in: jaCode), "// " + ja, jaCode, file: file, line: line)
        XCTAssertEqual(lineBefore(command, in: enCode), "// " + en, enCode, file: file, line: line)
    }

    func testNilCommentsIsByteIdenticalToTheOldOutput() {
        let steps = [FlowStep(action: "tap", locator: label("Sign in")), FlowStep(assert: "exists", locator: label("Home"))]
        let plain = render(steps, comments: nil)
        XCTAssertEqual(plain, ScenarioCodeGen.render(
            flow: Flow(name: "n", app: "com.example.app", goal: nil, generatedBy: "t", steps: steps),
            className: "C", generatedBy: "t", emptyExpectation: true))
        XCTAssertFalse(plain.contains("Tap \"Sign in\""), plain)
        XCTAssertFalse(plain.contains("Launch the app"), plain)
        XCTAssertNotEqual(plain, render(steps, comments: .en))
    }

    func testLaunchAppAndTapAndCheck() {
        let code = render([FlowStep(action: "tap", locator: label("Sign in")),
                           FlowStep(assert: "exists", locator: label("Home"))], comments: .en)
        XCTAssertEqual(lineBefore("launchApp()", in: code), "// Launch the app", code)
        XCTAssertEqual(lineBefore("tap(\"Sign in\")", in: code), "// Tap \"Sign in\"", code)
        XCTAssertEqual(lineBefore("exist(\"Home\")", in: code), "// \"Home\" is shown", code)
        let ja = render([FlowStep(action: "tap", locator: label("ログイン")),
                         FlowStep(assert: "exists", locator: label("ホーム"))], comments: .ja)
        XCTAssertEqual(lineBefore("launchApp()", in: ja), "// アプリを起動する", ja)
        XCTAssertEqual(lineBefore("tap(\"ログイン\")", in: ja), "// 「ログイン」をタップする", ja)
        XCTAssertEqual(lineBefore("exist(\"ホーム\")", in: ja), "// 「ホーム」が表示されていること", ja)
    }

    func testActionKinds() {
        let field = label("Email")
        assertComment(FlowStep(action: "tap", locator: field, duration: 2), command: "tap(\"Email\", holdSeconds",
                      ja: "「Email」を長押しする", en: "Press and hold \"Email\"")
        assertComment(FlowStep(action: "press", locator: field), command: "tap(\"Email\", holdSeconds",
                      ja: "「Email」を長押しする", en: "Press and hold \"Email\"")
        assertComment(FlowStep(action: "tap", x: 10, y: 20), command: "tap(x:",
                      ja: "座標(10, 20)をタップする", en: "Tap at (10, 20)")
        assertComment(FlowStep(action: "doubleTap", locator: field), command: "doubleTap(\"Email\"",
                      ja: "「Email」をダブルタップする", en: "Double-tap \"Email\"")
        assertComment(FlowStep(action: "type", locator: field, text: "a@b.c"), command: "type(\"Email\"",
                      ja: "「Email」に「a@b.c」を入力する", en: "Type \"a@b.c\" into \"Email\"")
        assertComment(FlowStep(action: "type", locator: field, text: "x", replace: true), command: "type(\"Email\"",
                      ja: "「Email」の内容を「x」に置き換える", en: "Replace the content of \"Email\" with \"x\"")
        assertComment(FlowStep(action: "type", text: "x"), command: "type(\"x\"",
                      ja: "入力欄に「x」を入力する", en: "Type \"x\" into the focused field")
        assertComment(FlowStep(action: "clearInput", locator: field), command: "clearInput(\"Email\"",
                      ja: "「Email」の入力内容を消す", en: "Clear \"Email\"")
        assertComment(FlowStep(action: "clearInput"), command: "clearInput()",
                      ja: "入力欄の内容を消す", en: "Clear the focused field")
        assertComment(FlowStep(action: "swipe", direction: "up"), command: "swipe(.up",
                      ja: "画面を上にスワイプする", en: "Swipe up on the screen")
        assertComment(FlowStep(action: "back"), command: "back()", ja: "前の画面に戻る", en: "Go back")
        assertComment(FlowStep(action: "hideKeyboard"), command: "hideKeyboard()", ja: "キーボードを閉じる", en: "Hide the keyboard")
        assertComment(FlowStep(action: "pressEnter"), command: "pressEnter()", ja: "Enter キーを押す", en: "Press Enter")
        assertComment(FlowStep(action: "rotateTo", direction: "landscape"), command: "rotateTo(",
                      ja: "画面を横向きにする", en: "Rotate the screen to landscape")
        assertComment(FlowStep(action: "home"), command: "home()", ja: "ホーム画面に戻る", en: "Go to the home screen")
        assertComment(FlowStep(action: "terminate"), command: "terminateApp()", ja: "アプリを終了する", en: "Quit the app")
        assertComment(FlowStep(action: "openURL", text: "https://e.com"), command: "openURL(",
                      ja: "「https://e.com」を開く", en: "Open \"https://e.com\"")
        assertComment(FlowStep(action: "scrollTo", locator: field), command: "scrollTo(\"Email\"",
                      ja: "「Email」が見つかるまで下にスクロールする", en: "Scroll down until \"Email\" appears")
        assertComment(FlowStep(action: "scrollToEdge", direction: "up"), command: "scrollToBottom(",
                      ja: "一番下までスクロールする", en: "Scroll to the bottom")
        assertComment(FlowStep(action: "scroll", direction: "up"), command: "scrollDown(",
                      ja: "画面を下にスクロールする", en: "Scroll down")
        assertComment(FlowStep(action: "fold"), command: "fold()", ja: "端末を折りたたむ", en: "Fold the device")
        assertComment(FlowStep(action: "pinchOut", locator: field), command: "pinchOut(\"Email\"",
                      ja: "「Email」をピンチアウトする", en: "Pinch out on \"Email\"")
        assertComment(FlowStep(action: "swipeElementToElement", locator: label("A"), endLocator: label("B")),
                      command: "swipeElementToElement(", ja: "「A」から「B」までスワイプする", en: "Swipe from \"A\" to \"B\"")
        assertComment(FlowStep(action: "waitForSettle"), command: "waitForSettle(",
                      ja: "画面が落ち着くまで待つ", en: "Wait for the screen to settle")
        // セレクタも座標も無い doubleTap() は画面中心を押す(焦点の要素ではない)
        assertComment(FlowStep(action: "doubleTap"), command: "doubleTap(",
                      ja: "画面の中央をダブルタップする", en: "Double-tap the centre of the screen")
    }

    func testAssertionKinds() {
        let item = label("Cart")
        // exist の行は scroll を出さないので、向きを持っていても「スクロールして探す」と言わない
        assertComment(FlowStep(assert: "exists", locator: item, direction: "up"), command: "exist(\"Cart\"",
                      ja: "「Cart」が表示されていること", en: "\"Cart\" is shown")
        assertComment(FlowStep(assert: "notExists", locator: item), command: "notExist(\"Cart\"",
                      ja: "「Cart」が表示されていないこと", en: "\"Cart\" is not shown")
        assertComment(FlowStep(assert: "textEquals", locator: item, expected: "3"), command: "select(\"Cart\"",
                      ja: "「Cart」の文字が「3」であること", en: "The text of \"Cart\" is \"3\"")
        assertComment(FlowStep(assert: "valueEquals", locator: item, expected: "on"), command: "select(\"Cart\"",
                      ja: "「Cart」の値が「on」であること", en: "The value of \"Cart\" is \"on\"")
        assertComment(FlowStep(assert: "enabled", locator: item), command: "select(\"Cart\"",
                      ja: "「Cart」が有効であること", en: "\"Cart\" is enabled")
        assertComment(FlowStep(assert: "count", locator: item, expectedCount: 2), command: "countIs(",
                      ja: "「Cart」が2件あること", en: "There are 2 of \"Cart\"")
        assertComment(FlowStep(assert: "keyboardShown"), command: "keyboardIsShown(",
                      ja: "キーボードが表示されていること", en: "The keyboard is shown")
    }

    func testNameFallsBackFromBareLabelToRecordedNameToSelector() {
        // 裸のラベル: 記録した名前より優先
        var bare = FlowStep(action: "tap", locator: label("Sign in"))
        bare.targetName = "ignored"
        XCTAssertTrue(render([bare], comments: .en).contains("// Tap \"Sign in\""))
        // #id: 記録した短いラベル
        var byID = FlowStep(action: "tap", locator: FlowLocator(id: "btn_login"))
        byID.targetName = "Sign in"
        XCTAssertTrue(render([byID], comments: .en).contains("// Tap \"Sign in\""))
        // 名前が無い・長すぎる: セレクタそのもの
        let bareID = FlowStep(action: "tap", locator: FlowLocator(id: "btn_login"))
        XCTAssertTrue(render([bareID], comments: .en).contains("// Tap \"#btn_login\""))
        var long = FlowStep(action: "tap", locator: FlowLocator(id: "btn_login"))
        long.targetName = String(repeating: "あ", count: SnapshotRenderer.labelDisplayLimit + 1)
        XCTAssertTrue(render([long], comments: .en).contains("// Tap \"#btn_login\""))
    }

    func testScrollReasonIsAddedForSearchScroll() {
        var tap = FlowStep(action: "tap", locator: label("Sign in"))
        tap.direction = "up"   // 指が上 = コンテンツは下へ
        assertComment(tap, command: "tap(\"Sign in\"", ja: "「Sign in」をタップする(下にスクロールして探す)",
                      en: "Tap \"Sign in\" (scroll down to find it)")
        var absent = FlowStep(assert: "notExists", locator: label("Sign in"))
        absent.direction = "down"
        assertComment(absent, command: "notExist(\"Sign in\"", ja: "「Sign in」が表示されていないこと(上にスクロールして確かめる)",
                      en: "\"Sign in\" is not shown (scroll up to check)")
    }

    func testNumberedIDGetsAnExtraTodoLineAboveTheCommand() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_25"))
        let lines = trimmedLines(render([step], comments: .ja))
        let index = lines.firstIndex { $0.hasPrefix("tap(\"#row_25\")") }!
        XCTAssertEqual(lines[index - 1], "// TODO: #row_25 は番号入りの id。番号がデータで変わるなら、画面の文字で指す")
        XCTAssertEqual(lines[index - 2], "// 「#row_25」をタップする")
        let en = render([step], comments: .en)
        XCTAssertTrue(en.contains("// TODO: #row_25 carries a number; if the number changes with the data, point at the text on screen instead"), en)
        // 番号が節でない id は出さない・comments なしなら TODO も出ない
        XCTAssertFalse(render([FlowStep(action: "tap", locator: FlowLocator(id: "btn_2fa"))], comments: .en).contains("carries a number"))
        XCTAssertFalse(render([step], comments: nil).contains("番号入り"))
    }

    func testTodoNotesAndUnsupportedStepsAreNotCommentedTwice() {
        let code = render([FlowStep(action: "tap", locator: label("OK")), FlowStep(action: "hinge")],
                          comments: .en, notes: [1: ["TODO: no stable selector — tap"]])
        let lines = trimmedLines(code)
        XCTAssertTrue(lines.contains("// TODO: no stable selector — tap"), code)
        let unsupported = lines.firstIndex { $0.hasPrefix("// (unsupported step") }!
        // 未対応の手の前は TODO 行(説明コメントは足さない)
        XCTAssertEqual(lines[unsupported - 1], "// TODO: no stable selector — tap", code)
        XCTAssertEqual(lines.filter { $0 == "// Tap \"OK\"" }.count, 1, code)
    }
}
