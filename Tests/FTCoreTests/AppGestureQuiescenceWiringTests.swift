// XCUITest ランナーのアプリへのスワイプ・ドラッグが、知らせを返さないアプリで木の止まりを見る待ち(`appGestureQuiescence`。DR-343)を、
// 入力(打鍵・クリア・Enter)が XCTest の待ちを飛ばす待ち(`inputQuiescence`。DR-344)を通ることと、その陽性対照の注入(FT_FAKE_NO_IDLE)がホストからランナーへ届くことの配線。ランナーは XCUITest の中でしか
// 動かないので、ソースを読んで確かめる(外すと Apple マップのような画面でジェスチャー1本が約 12 秒に戻るが、自前の SUT は知らせを
// 返すのでデバイス実行は緑のまま通る)

import XCTest
import FTCore

final class AppGestureQuiescenceWiringTests: XCTestCase {

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// `name` の関数の本文(次の関数の宣言まで)
    private func body(of name: String, in code: String) throws -> String {
        let heads = ["private func \(name)(", "private func \(name)<", "private static func \(name)(", "func \(name)(", "func \(name)<"]
        let start = try XCTUnwrap(heads.lazy.compactMap { code.range(of: $0) }.first, "\(name) が見つからない(走査の前提が崩れた)")
        let rest = code[start.upperBound...]
        let ends = ["\n    private func ", "\n    private static func ", "\n    func ", "\n    static func "]
            .compactMap { rest.range(of: $0)?.lowerBound }
        return String(rest[..<(ends.min() ?? rest.endIndex)])
    }

    func testAppSwipesAndDragsGoThroughTheAppGestureWait() throws {
        let router = try source("Runner/FleetestRunnerUITests/BridgeRouter.swift")
        for name in ["handleSwipe", "pressDrag"] {
            let text = try body(of: name, in: router)
            XCTAssertTrue(text.contains("appGestureQuiescence(app)"), "\(name) がアプリのジェスチャーの待ちを通っていない")
            XCTAssertFalse(text.contains("QuiescenceWait.around("), "\(name) が XCTest の待ちを直接呼んでいる(知らせを返さないアプリで 6 秒 × 2 に戻る)")
        }
        let drag = try body(of: "performDrag", in: router)
        XCTAssertEqual(drag.components(separatedBy: "dragQuiescence(app, systemUI: systemUI)").count - 1, 3,
                       "performDrag の3つの送り方(経路・速度の指定あり・なし)がアプリとシステム UI を分ける待ちを通っていない")
        // 経路の合成は XCUICoordinate を通らない = XCTest の前後の待ちが中で呼ばれないので、自分で前後に呼ぶ(PT-8 の送った後の待ち)
        // 位置まで見る: 待ち → 主画面への合成(orientation: orientation)→ 待ち の順(2つとも前にあると送った後に待たない)
        let wait = "QuiescenceWait.waitPreEvent(app)"
        let send = "name: \"fleetest drag\", orientation: orientation,"
        let waits = drag.ranges(of: wait).map(\.lowerBound)
        let sends = drag.ranges(of: send).map(\.lowerBound)
        XCTAssertEqual(waits.count, 2, "経路のドラッグの合成の前後に XCTest の待ちを1回ずつ呼んでいない")
        XCTAssertEqual(sends.count, 1, "経路のドラッグの主画面への合成が1つではない")
        if waits.count == 2, let sent = sends.first {
            XCTAssertTrue(waits[0] < sent && sent < waits[1],
                          "経路のドラッグの合成の前後に XCTest の待ちが無い(探索の直後のタップが送った後の待ちを前提にしている)")
        }
        XCTAssertFalse(drag.contains("gestureQuiescence {"), "performDrag がアプリへのドラッグでも従来の待ちを直接呼んでいる")
        XCTAssertTrue(try body(of: "dragQuiescence", in: router)
                        .contains("systemUI ? try gestureQuiescence(body) : try appGestureQuiescence(app, body)"),
                      "dragQuiescence がアプリへのドラッグを木の止まりを見る待ちへ回していない")
    }

    /// 木の経路の要点: 聞けなかった(nil)は従来の待ちへ・前後とも前面を確かめながら木を読む(前面に居ないアプリの木を読むとランナーごと落ちる)
    func testTheTreePathFallsBackWhenItCannotAskAndReadsOnlyAForegroundApp() throws {
        let router = try source("Runner/FleetestRunnerUITests/BridgeRouter.swift")
        let text = try body(of: "appGestureQuiescence", in: router)
        XCTAssertTrue(text.contains("case nil, true?: return try gestureQuiescence(body)"),
                      "知らせを聞けなかった回まで木の経路へ回している(知らせを返すアプリでも毎回 XCTest の待ちを飛ばす)")
        XCTAssertEqual(text.components(separatedBy: "waitForStableTree(app,").count - 1, 2,
                       "前・後の木の待ちが前面を確かめる待ちを通っていない")
        XCTAssertTrue(try body(of: "waitForStableTree", in: router).contains("if app.state != .runningForeground {"),
                      "木の待ちが前面の確認をしていない(前面に居ないアプリの木を読むとランナーごと落ちる)")
        XCTAssertTrue(text.contains("try QuiescenceWait.around(skip: false, skipByDefault: true, body)"),
                      "木の経路が送った後の XCTest の待ちを飛ばしていない(知らせを返さないアプリで 6 秒の上限まで待つ形に戻る)")
        XCTAssertTrue(text.contains("_ = try requireForegroundAppForGesture()"),
                      "送る前の待ちの間に前面から外れたアプリへ、そのままジェスチャーを送っている(ランナーごと落ちる)")
        XCTAssertTrue(router.contains("if movesScreen, !treeSettledAfterAction { treeHistory = "),
                      "送った後に止まりを見届けた要求でも履歴を捨てている(次の待ちが閾値ぶん長くなる)")
        // 履歴を残すのは送った後に止まりを見届けた回だけ: 送った直後に履歴を捨ててから読む(捨てないと、操作がまだ木に出ていない時点で
        // 送る前の静止を引き継いで「止まった」と読む)・印は後の木の待ちの戻り値そのもの(常に true にすると止まらない回も履歴を残す)
        XCTAssertTrue(text.contains("let result = try QuiescenceWait.around(skip: false, skipByDefault: true, body)\n"
            + "        treeHistory = StableBeforeTouch.History()\n"
            + "        let afterStart = Date()\n"
            + "        treeSettledAfterAction = waitForStableTree(app, threshold: threshold, since: afterStart, label: \"gesture (after)\")"),
                      "送った後の木の待ちの前に履歴を捨てていないか、止まりの印を待ちの戻り値から作っていない")
        XCTAssertEqual(router.components(separatedBy: "treeSettledAfterAction = ").count - 1, 3,
                       "止まりの印を立てる所が増えた(宣言の初期値・要求ごとに下ろす1箇所・後の木の待ちの1箇所だけ)")
        let tap = try body(of: "waitUntilStableBeforeTouch", in: router)
        XCTAssertTrue(tap.contains("waitForStableTree(app,"), "タップの前の待ち(DR-340)が前面を確かめる待ちを通っていない")
    }

    /// 入力系(DR-344): 打鍵・クリア・Enter が知らせを返さないアプリで XCTest の待ちを飛ばす経路を通ること・聞けなかった回は従来の
    /// 上限の形へ戻ること・入れ子の待ちの口が外側の状態へ戻すこと(無条件に下ろすと打鍵の待ちが上限なしの 60 秒になる)・
    /// 飛ばす経路でも焦点の待ちの延長が残ること(空振りすると窓が 3 秒に縮み、遅れて立つ焦点を取りこぼす)
    func testTextInputGoesThroughTheInputWaitAndKeepsItsSafeguards() throws {
        let router = try source("Runner/FleetestRunnerUITests/BridgeRouter.swift")
        let input = try source("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift")
        for (name, code, skipPost) in [("handleType", input, true), ("handleClear", input, false), ("handlePressEnter", router, false)] {
            let text = try body(of: name, in: code)
            XCTAssertTrue(text.contains("inputQuiescence(skipPostEvent: \(skipPost))"), "\(name) が入力の待ちを通っていない(後の待ちの扱いも込み)")
            XCTAssertFalse(text.contains("QuiescenceWait.capping("), "\(name) が XCTest の待ちを直接呼んでいる(知らせを返さないアプリで 6 秒 × 2 に戻る)")
        }
        let wait = try body(of: "inputQuiescence", in: router)
        XCTAssertTrue(wait.contains("case nil, true?: return try QuiescenceWait.capping(skipPostEvent: skipPostEvent, body)"),
                      "知らせを聞けなかった・来た回まで待ちを飛ばしている")
        XCTAssertTrue(wait.contains("try QuiescenceWait.around(skip: false, skipByDefault: true, body)"),
                      "知らせが来なかった回に XCTest の待ちを飛ばしていない")
        let quiescence = try source("Runner/FleetestRunnerUITests/QuiescenceWait.swift")
        XCTAssertTrue(quiescence.contains("let outer = skipping") && quiescence.contains("defer { skipping = outer }")
                        && quiescence.contains("let outer = capArmed") && quiescence.contains("defer { capArmed = outer }"),
                      "QuiescenceWait.around が抜けるときに外側の状態へ戻していない(入力の中のタップの後、打鍵の待ちが上限なしになる)")
        let focus = try body(of: "requireKeyboardFocus", in: input)
        XCTAssertTrue(focus.contains("if QuiescenceWait.skipping {") && focus.contains("addingTimeInterval(QuiescenceWait.quiescenceCapSeconds)"),
                      "待ちを飛ばす経路で焦点の待ちの延長が空振りする")
        let type = try body(of: "typeAndReadBack", in: input)
        XCTAssertTrue(type.contains("let markBefore = landing || focusOffTree ? Self.focusMark(app) : nil")
                        && type.contains("if landing { awaitFocusOnTappedField(app, ref: ref, tapped: point, before: markBefore) }"),
                      "待ちを飛ばす経路で、欄を叩いた直後に焦点を待たずに打つ(前の欄へ入る・焦点が無ければランナーごと落ちる)")
        let landing = try body(of: "awaitFocusOnTappedField", in: input)
        XCTAssertTrue(landing.contains("addingTimeInterval(QuiescenceWait.quiescenceCapSeconds)"),
                      "叩いた欄の焦点を待つ上限が従来の XCTest の待ちと揃っていない")
        XCTAssertTrue(landing.contains("mark.frame.contains(tapped) || (!byIdIsAmbiguous && mark != before && focusIsRefField(mark, ref: ref))"),
                      "叩く前の焦点のままでも id の一致で「乗った」と読む(同じ id の欄が並ぶ画面で前の欄へ打って 200 になる)")
        XCTAssertTrue(landing.contains("let byIdIsAmbiguous = focusIsRefField(before, ref: ref)"),
                      "叩く前の焦点が同じ id の欄のとき、枠が動いただけで「乗った」と読む")
        XCTAssertTrue(landing.contains("while app.state == .runningForeground"), "前面から外れたアプリへ焦点のライブクエリを撃つ")
        let clear = try body(of: "clearFocusedInput", in: input)
        XCTAssertEqual(clear.components(separatedBy: "if QuiescenceWait.skipping {").count - 1, 2,
                       "クリアの2つの周回(焦点の要素・木の読み返し)が、待ちを飛ばす経路で消去の反映を待っていない")
        XCTAssertTrue(wait.contains("app.state == .runningForeground"), "前面に居ないアプリへ知らせを聞いている(ランナーごと落ちうる)")
    }

    func testTheInjectionReachesTheRunner() throws {
        let router = try source("Runner/FleetestRunnerUITests/BridgeRouter.swift")
        XCTAssertTrue(router.contains("environment[\"\(ProcessEnvironmentKey.fakeNoIdle)\"] == \"1\""),
                      "ランナーが読む注入の環境変数の名前が ProcessEnvironmentKey.fakeNoIdle と食い違っている")
        let launcher = try source("Sources/FTBridgeClient/BridgeLauncher.swift")
        XCTAssertTrue(launcher.contains("env[ProcessEnvironmentKey.fakeNoIdle] = \"1\""),
                      "ランナーの起動時に注入の環境変数を渡していない(陽性対照が黙って従来の経路を通る)")
    }
}
