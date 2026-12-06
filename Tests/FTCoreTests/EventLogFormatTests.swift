// EventLogFormat.format(_:) の境界。events/*.ndjson の1行が既定でどう見えるかを
// リテラルで固定する(fleetest results log の唯一の整形経路)。
// セレクタの `#id` と JSON のクォートが両方出るので、リテラルは二重ハッシュの raw string(`##"…"##`)で
// 統一する(単ハッシュだと `"#` の並びが raw string の終端と衝突する)。

import XCTest
@testable import FTCore

final class EventLogFormatTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!

    private func line(_ eventJSON: String, t: String = "2026-09-28T00:14:03.123Z",
                      stream: String = "stdout") -> String {
        ##"{"t":"\##(t)","stream":"\##(stream)","event":\##(eventJSON)}"##
    }

    // MARK: - text 行

    func testTextLineOnStderrShowsStreamTag() {
        let raw = ##"{"t":"2026-09-28T00:14:03.123Z","stream":"stderr","text":"boom"}"##
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123 [stderr] boom"])
    }

    func testTextLineOnHostStreamShowsStreamTag() {
        let raw = ##"{"t":"2026-09-28T00:14:03.123Z","stream":"host","text":"watchdog extended"}"##
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123 [host] watchdog extended"])
    }

    // MARK: - 壊れた行

    func testMalformedJSONIsPassedThroughNotSkipped() {
        XCTAssertEqual(EventLogFormat.format("not json at all", timeZone: utc), ["?? not json at all"])
    }

    func testEmptyLineProducesNoOutput() {
        XCTAssertEqual(EventLogFormat.format("", timeZone: utc), [])
        XCTAssertEqual(EventLogFormat.format("   ", timeZone: utc), [])
    }

    func testLineWithNeitherEventNorTextIsPassedThrough() {
        let raw = ##"{"t":"2026-09-28T00:14:03.123Z","stream":"stdout"}"##
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["?? \(raw)"])
    }

    func testMissingTimestampFallsBackToPlaceholder() {
        let raw = ##"{"stream":"stdout","event":{"kind":"log","message":"hi"}}"##
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["??:??:??.??? hi"])
    }

    // MARK: - step

    func testPassedStepShowsCheckAndDuration() {
        let raw = line(##"{"kind":"step","index":1,"section":"action","description":"tap \"#login\"","status":"passed","durationMs":820}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       [##"00:14:03.123     ✅ 1. [action] tap "#login" (820ms)"##])
    }

    func testFailedStepShowsCrossAndDetailOnSecondLine() {
        let raw = line(##"{"kind":"step","index":3,"section":"expectation","description":"exist \"#ok\"","status":"failed","detail":"not found","durationMs":50}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       [##"00:14:03.123     ❌ 3. [expectation] exist "#ok" (50ms)"##,
                        "00:14:03.123        not found"])
    }

    func testHealedStepShowsWrenchAndDetail() {
        let raw = line(##"{"kind":"step","index":2,"description":"tap \"#ok\"","status":"healed","detail":"resolved via #ok_v2"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       [##"00:14:03.123     🔧 2. tap "#ok" → resolved via #ok_v2"##])
    }

    func testStepWithoutDurationOmitsDurationSuffix() {
        let raw = line(##"{"kind":"step","index":1,"description":"launch app","status":"passed"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123     ✅ 1. launch app"])
    }

    // MARK: - scenario / scene

    func testScenarioStartedShowsIDAndTitle() {
        let raw = line(##"{"kind":"scenarioStarted","scenario":"Login.成功する","title":"ログイン成功"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123 ▶ Login.成功する — ログイン成功"])
    }

    func testSceneStartedShowsNumberAndTitle() {
        let raw = line(##"{"kind":"sceneStarted","scene":2,"sceneTitle":"ホーム画面"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123   scene 2: ホーム画面"])
    }

    func testScenarioFinishedPassedShowsReportPath() {
        let raw = line(##"{"kind":"scenarioFinished","passed":true,"reportPath":"/tmp/r.md"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       ["00:14:03.123   → ✅ passed", "00:14:03.123   → report: /tmp/r.md"])
    }

    func testScenarioFinishedFailedWithoutReportPath() {
        let raw = line(##"{"kind":"scenarioFinished","passed":false}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123   → ❌ failed"])
    }

    // MARK: - log / deviceFrozen

    func testLogEventShowsMessageOnly() {
        let raw = line(##"{"kind":"log","message":"⚠️ scene 2 is duplicated"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123 ⚠️ scene 2 is duplicated"])
    }

    func testDeviceFrozenShowsScenario() {
        let raw = line(##"{"kind":"deviceFrozen","scenario":"Login.成功する"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       ["00:14:03.123   🥶 device frozen (Login.成功する)"])
    }

    // MARK: - 未知の kind

    func testUnknownKindDumpsSortedFields() {
        let raw = line(##"{"kind":"somethingNew","zeta":"z","alpha":1,"flag":true}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       ["00:14:03.123   [somethingNew] alpha=1 flag=true zeta=z"])
    }

    func testUnknownKindWithNoOtherFields() {
        let raw = line(##"{"kind":"pingOnly"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc), ["00:14:03.123   [pingOnly]"])
    }

    // MARK: - ソースコメント(@TestClass の表から子が引いた comment)

    func testStepWithSourceCommentShowsTheCommentInsteadOfTheCommand() {
        let raw = line(##"{"kind":"step","index":5,"section":"condition","description":"exist \"#screen_home\"","comment":"ホーム画面が表示されていること","status":"failed","detail":"not found","durationMs":50}"##)
        XCTAssertEqual(EventLogFormat.format(raw, timeZone: utc),
                       ["00:14:03.123     ❌ 5. [condition] ホーム画面が表示されていること (50ms)",
                        "00:14:03.123        not found"])
    }

    func testScenarioLogFormatterShowsCommentsOnlyWhenAsked() {
        var event = ScenarioEvent(kind: "step")
        event.index = 5
        event.description = ##"exist "#screen_home""##
        event.comment = "ホーム画面が表示されていること"
        event.status = "passed"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true),
                       ["    ✅ 5. ホーム画面が表示されていること"])
        // MCP の応答はコマンドのまま(AI が失敗をセレクタで突き合わせる)
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: false),
                       [##"    ✅ 5. exist "#screen_home""##])
        event.comment = nil
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true),
                       [##"    ✅ 5. exist "#screen_home""##])
    }

    func testRunLogFormatterShowsTheStepComment() {
        let step = StepResult(index: 7, description: ##"exist "#btn_add_to_cart""##, status: .passed,
                              section: "expectation", comment: "カートに追加ボタンが表示されていること")
        XCTAssertEqual(RunLogFormatter.lines(for: step),
                       ["  ✅ 7. [expectation] カートに追加ボタンが表示されていること"])
    }

    /// 運搬経路の継ぎ目(型の効かない所)を押さえる: FTRuntime が event に載せ、親の StepResult と並列経路の NDJSON 再構築が写す
    /// (落とすとその経路だけコマンド表示に戻り、緑のまま気づけない)
    func testCarrierSitesWriteTheCommentField() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        XCTAssertTrue(try read("Sources/FTDSL/FTRuntime.swift").contains("event.comment = comment"))
        XCTAssertTrue(try read("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
            .contains("core.stepComments = testClass.stepComments"))
        XCTAssertTrue(try read("Sources/FTCore/ScenarioRunner.swift").contains("comment: event.comment,"))
        XCTAssertTrue(try read("Sources/fleetest/ApiRunCommand.swift").contains("step.comment = result.comment"))
        XCTAssertTrue(try read("Sources/FTDSL/FTRuntime.swift").contains("event.continuesLine = continuesLine ? true : nil"))
        XCTAssertTrue(try read("Sources/FTCore/ScenarioRunner.swift").contains("continuesLine: event.continuesLine,"))
        XCTAssertTrue(try read("Sources/fleetest/ApiRunCommand.swift").contains("step.continuesLine = result.continuesLine"))
    }

    /// 記録(結果 JSON)にはコマンドとコメントの両方を残す(調べるときはコマンド・画面はコメント)
    func testResultRecordsKeepBothTheCommandAndTheComment() throws {
        var builder = ScenarioRecordBuilder(scenarioID: "Foo.a", variant: nil, platform: "ios",
                                            title: nil, worker: nil, mode: nil)
        var step = ScenarioEvent(kind: "step")
        step.index = 7
        step.description = ##"exist "#btn_add_to_cart""##
        step.comment = "カートに追加ボタンが表示されていること"
        step.status = "failed"
        step.detail = "not found"
        builder.consume(step)
        let built = builder.build(passed: false, timedOut: false, startedAt: Date(), durationMs: 1, packageRoot: nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let record = try JSONDecoder().decode(ScenarioRunRecord.self, from: try encoder.encode(built))
        XCTAssertEqual(record.failedSteps?.first?.description, ##"exist "#btn_add_to_cart""##)
        XCTAssertEqual(record.failedSteps?.first?.comment, "カートに追加ボタンが表示されていること")
        XCTAssertEqual(record.timeline?.first?.description, ##"exist "#btn_add_to_cart""##)
        XCTAssertEqual(record.timeline?.first?.comment, "カートに追加ボタンが表示されていること")
    }

    // MARK: - 同じ行の続き(つないだ呼び出し)を前の行に畳む

    /// つないだ呼び出しは続き・1行のループの繰り返し(同じコマンド)は続きでない・コメントの無い行は束を切る
    func testLineContinuationFoldsChainedCallsButNotLoopRepeats() {
        var c = StepLineContinuation()
        XCTAssertFalse(c.next(lineKey: "A.swift:10", command: "select"))
        XCTAssertTrue(c.next(lineKey: "A.swift:10", command: "textIs"))
        // ループの次の周: 同じ行の select = 新しい束(畳まない)、その textIs は続き
        XCTAssertFalse(c.next(lineKey: "A.swift:10", command: "select"))
        XCTAssertTrue(c.next(lineKey: "A.swift:10", command: "textIs"))
        // 1行のループで同じコマンドの繰り返し
        XCTAssertFalse(c.next(lineKey: "A.swift:12", command: "tap"))
        XCTAssertFalse(c.next(lineKey: "A.swift:12", command: "tap"))
        // コメントの無いステップ(lineKey nil)は続きにならず、束も切る
        XCTAssertFalse(c.next(lineKey: nil, command: "exist"))
        XCTAssertFalse(c.next(lineKey: "A.swift:12", command: "exist"))
        // 別の行は続きでない
        XCTAssertFalse(c.next(lineKey: "A.swift:13", command: "textIs"))
    }

    func testContinuedPassedStepIsFoldedOnlyWhenShowingComments() {
        var event = ScenarioEvent(kind: "step")
        event.index = 4
        event.description = ##"textIs "result=-""##
        event.comment = "結果の欄が初期値であること"
        event.continuesLine = true
        event.status = "passed"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true), [])
        // MCP(コマンドで出す)は畳まない
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: false),
                       [##"    ✅ 4. textIs "result=-""##])
        // 失敗は畳まない
        event.status = "failed"
        event.detail = "expected result=-"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true),
                       ["    ❌ 4. 結果の欄が初期値であること", "       expected result=-"])
    }

    func testEventLogFormatAndRunLogFormatterFoldContinuedPassedSteps() {
        let folded = line(##"{"kind":"step","index":4,"description":"textIs \"x\"","comment":"c","continuesLine":true,"status":"passed"}"##)
        XCTAssertEqual(EventLogFormat.format(folded, timeZone: utc), [])
        let shown = line(##"{"kind":"step","index":4,"description":"textIs \"x\"","comment":"c","continuesLine":true,"status":"skipped","detail":"r"}"##)
        XCTAssertEqual(EventLogFormat.format(shown, timeZone: utc), ["00:14:03.123     ⚠️ 4. c (skipped: r)"])
        let step = StepResult(index: 4, description: "textIs", status: .passed, comment: "c", continuesLine: true)
        XCTAssertEqual(RunLogFormatter.lines(for: step), [])
        let failed = StepResult(index: 4, description: "textIs", status: .failed("boom"), comment: "c", continuesLine: true)
        XCTAssertEqual(RunLogFormatter.lines(for: failed), ["  ❌ 4. c", "     boom"])
    }
}
