// XCUITest ランナーのアプリへのスワイプ・ドラッグが、知らせを返さないアプリで木の止まりを見る待ち(`appGestureQuiescence`。DR-343)を
// 通ることと、その陽性対照の注入(FT_FAKE_GESTURE_NO_IDLE)がホストからランナーへ届くことの配線。ランナーは XCUITest の中でしか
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
        let start = try XCTUnwrap(code.range(of: "private func \(name)(") ?? code.range(of: "private func \(name)<"),
                                  "\(name) が見つからない(走査の前提が崩れた)")
        let rest = code[start.upperBound...]
        let end = rest.range(of: "\n    private func ")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    func testAppSwipesAndDragsGoThroughTheAppGestureWait() throws {
        let router = try source("Runner/FleetestRunnerUITests/BridgeRouter.swift")
        for name in ["handleSwipe", "pressDrag"] {
            let text = try body(of: name, in: router)
            XCTAssertTrue(text.contains("appGestureQuiescence(app)"), "\(name) がアプリのジェスチャーの待ちを通っていない")
            XCTAssertFalse(text.contains("QuiescenceWait.around("), "\(name) が XCTest の待ちを直接呼んでいる(知らせを返さないアプリで 6 秒 × 2 に戻る)")
        }
        let drag = try body(of: "performDrag", in: router)
        XCTAssertEqual(drag.components(separatedBy: "dragQuiescence(app, systemUI: systemUI)").count - 1, 2,
                       "performDrag の2つの送り方(速度の指定あり・なし)がアプリとシステム UI を分ける待ちを通っていない")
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
        XCTAssertEqual(text.components(separatedBy: "whileForeground: true").count - 1, 2,
                       "前・後の木の待ちが前面の確認をしていない")
        XCTAssertTrue(text.contains("try QuiescenceWait.around(skip: false, skipByDefault: true, body)"),
                      "木の経路が送った後の XCTest の待ちを飛ばしていない(知らせを返さないアプリで 6 秒の上限まで待つ形に戻る)")
        XCTAssertTrue(text.contains("_ = try requireForegroundAppForGesture()"),
                      "送る前の待ちの間に前面から外れたアプリへ、そのままジェスチャーを送っている(ランナーごと落ちる)")
        XCTAssertTrue(router.contains("if movesScreen, !treeSettledAfterAction { treeHistory = "),
                      "送った後に止まりを見届けた要求でも履歴を捨てている(次の待ちが閾値ぶん長くなる)")
        let tap = try body(of: "waitUntilStableBeforeTouch", in: router)
        XCTAssertTrue(tap.contains("whileForeground: false"), "タップの前の待ち(DR-340)の読み方が変わっている")
    }

    func testTheInjectionReachesTheRunner() throws {
        let router = try source("Runner/FleetestRunnerUITests/BridgeRouter.swift")
        XCTAssertTrue(router.contains("environment[\"\(ProcessEnvironmentKey.fakeGestureNoIdle)\"] == \"1\""),
                      "ランナーが読む注入の環境変数の名前が ProcessEnvironmentKey.fakeGestureNoIdle と食い違っている")
        let launcher = try source("Sources/FTBridgeClient/BridgeLauncher.swift")
        XCTAssertTrue(launcher.contains("env[ProcessEnvironmentKey.fakeGestureNoIdle] = \"1\""),
                      "ランナーの起動時に注入の環境変数を渡していない(陽性対照が黙って従来の経路を通る)")
    }
}
