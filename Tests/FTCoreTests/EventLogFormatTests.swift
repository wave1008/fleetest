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
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123 [stderr] boom"])
    }

    func testTextLineOnHostStreamShowsStreamTag() {
        let raw = ##"{"t":"2026-09-28T00:14:03.123Z","stream":"host","text":"watchdog extended"}"##
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123 [host] watchdog extended"])
    }

    func testSkippedSceneLineIsShownOnlyWhenSkipped() {
        let skipped = line(##"{"kind":"sceneFinished","scene":3,"sceneTitle":"x","passed":true,"skipped":true}"##)
        XCTAssertTrue(EventLogFormat.format(skipped, showsComments: true, timeZone: utc).joined().contains("scene 3: x — skipped (not run)"))
        let ran = line(##"{"kind":"sceneFinished","scene":3,"sceneTitle":"x","passed":true,"skipped":false}"##)
        XCTAssertFalse(EventLogFormat.format(ran, showsComments: true, timeZone: utc).joined().contains("skipped"))
    }

    // MARK: - 壊れた行

    func testMalformedJSONIsPassedThroughNotSkipped() {
        XCTAssertEqual(EventLogFormat.format("not json at all", showsComments: true, timeZone: utc), ["?? not json at all"])
    }

    func testEmptyLineProducesNoOutput() {
        XCTAssertEqual(EventLogFormat.format("", showsComments: true, timeZone: utc), [])
        XCTAssertEqual(EventLogFormat.format("   ", showsComments: true, timeZone: utc), [])
    }

    func testLineWithNeitherEventNorTextIsPassedThrough() {
        let raw = ##"{"t":"2026-09-28T00:14:03.123Z","stream":"stdout"}"##
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["?? \(raw)"])
    }

    func testMissingTimestampFallsBackToPlaceholder() {
        let raw = ##"{"stream":"stdout","event":{"kind":"log","message":"hi"}}"##
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["??:??:??.??? hi"])
    }

    // MARK: - step

    func testPassedStepShowsCheckAndDuration() {
        let raw = line(##"{"kind":"step","index":1,"section":"action","description":"tap \"#login\"","status":"passed","durationMs":820}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       [##"00:14:03.123       tap "#login" (820ms)"##], "操作の成功は印を付けない")
    }

    func testFailedStepShowsCrossAndDetailOnSecondLine() {
        let raw = line(##"{"kind":"step","index":3,"section":"expectation","description":"exist \"#ok\"","status":"failed","detail":"not found","durationMs":50}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       [##"00:14:03.123       exist "#ok" (50ms) ❌"##,
                        "00:14:03.123          not found"])
    }

    func testHealedStepShowsWrenchAndDetail() {
        let raw = line(##"{"kind":"step","index":2,"section":"action","description":"tap \"#ok\"","status":"healed","detail":"resolved via #ok_v2"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       [##"00:14:03.123       tap "#ok" → resolved via #ok_v2 🔧"##])
    }

    func testStepWithoutDurationOmitsDurationSuffix() {
        let raw = line(##"{"kind":"step","index":1,"section":"action","description":"launch app","status":"passed"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123       launch app"])
    }

    // MARK: - scenario / scene

    func testScenarioStartedShowsIDAndTitle() {
        let raw = line(##"{"kind":"scenarioStarted","scenario":"Login.成功する","title":"ログイン成功"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: false, timeZone: utc), ["00:14:03.123 ▶ Login.成功する — ログイン成功"])
    }

    func testSceneStartedShowsNumberAndTitle() {
        let raw = line(##"{"kind":"sceneStarted","scene":2,"sceneTitle":"ホーム画面"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123   scene 2: ホーム画面"])
    }

    func testScenarioFinishedPassedShowsReportPath() {
        let raw = line(##"{"kind":"scenarioFinished","passed":true,"reportPath":"/tmp/r.md"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: false, timeZone: utc),
                       ["00:14:03.123   → ✅ passed", "00:14:03.123   → report: /tmp/r.md"])
    }

    func testScenarioFinishedFailedWithoutReportPath() {
        let raw = line(##"{"kind":"scenarioFinished","passed":false}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: false, timeZone: utc), ["00:14:03.123   → ❌ failed"])
    }

    // MARK: - log / deviceFrozen

    func testLogEventShowsMessageOnly() {
        let raw = line(##"{"kind":"log","message":"⚠️ scene 2 is duplicated"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123 ⚠️ scene 2 is duplicated"])
    }

    func testDeviceFrozenShowsScenario() {
        let raw = line(##"{"kind":"deviceFrozen","scenario":"Login.成功する"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       ["00:14:03.123   🥶 device frozen (Login.成功する)"])
    }

    // MARK: - 未知の kind

    func testUnknownKindDumpsSortedFields() {
        let raw = line(##"{"kind":"somethingNew","zeta":"z","alpha":1,"flag":true}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       ["00:14:03.123   [somethingNew] alpha=1 flag=true zeta=z"])
    }

    func testUnknownKindWithNoOtherFields() {
        let raw = line(##"{"kind":"pingOnly"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123   [pingOnly]"])
    }

    // MARK: - ソースコメント(@TestClass の表から子が引いた comment)

    func testStepWithSourceCommentShowsTheCommentInsteadOfTheCommand() {
        let raw = line(##"{"kind":"step","index":5,"section":"condition","description":"exist \"#screen_home\"","comment":"ホーム画面が表示されていること","status":"failed","detail":"not found","durationMs":50}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       ["00:14:03.123       ホーム画面が表示されていること (50ms) ❌",
                        "00:14:03.123          not found"])
    }

    func testScenarioLogFormatterShowsCommentsOnlyWhenAsked() {
        var event = ScenarioEvent(kind: "step")
        event.index = 5
        event.description = ##"exist "#screen_home""##
        event.comment = "ホーム画面が表示されていること"
        event.status = "passed"
        event.section = "expectation"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true),
                       ["      ホーム画面が表示されていること ✅"])
        // MCP の応答はコマンドのまま・従来の形(AI が失敗をセレクタで突き合わせる)
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: false),
                       [##"    ✅ 5. [expectation] exist "#screen_home""##])
        event.comment = nil
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true),
                       [##"      exist "#screen_home" ✅"##])
    }

    func testRunLogFormatterShowsTheComment() {
        let step = StepResult(index: 7, description: ##"exist "#btn_add_to_cart""##, status: .passed,
                              section: "expectation", comment: "カートに追加ボタンが表示されていること")
        XCTAssertEqual(RunLogFormatter.lines(for: step),
                       ["    カートに追加ボタンが表示されていること ✅"])
    }

    /// 運搬経路の継ぎ目(型の効かない所)を押さえる: FTRuntime が event に載せ、親の StepResult と並列経路の NDJSON 再構築が写す
    /// (落とすとその経路だけコマンド表示に戻り、緑のまま気づけない)
    func testCarrierSitesWriteTheCommentField() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        XCTAssertTrue(try read("Sources/FTDSL/FTRuntime+Recording.swift").contains("event.comment = comment"))
        XCTAssertTrue(try read("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
            .contains("core.describeCommands = testClass.describeCommands"))
        XCTAssertTrue(try read("Sources/FTCore/ScenarioRunner.swift").contains("comment: event.comment,"))
        XCTAssertTrue(try read("Sources/fleetest/ApiRunCommand.swift").contains("step.comment = result.comment"))
        XCTAssertTrue(try read("Sources/FTDSL/FTRuntime+Recording.swift").contains("event.continuesLine = continuesLine ? true : nil"))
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

    /// 1行でつないだコマンドの最後(chainTail)が束の頭: 前のコマンドは畳み、最後のコマンドで頭。ループの次の周も同じ
    func testChainTailBecomesTheHeadOfTheLine() {
        var c = StepLineContinuation()
        XCTAssertTrue(c.next(lineKey: "A.swift:20", command: "select", chainTail: "textIs"))
        XCTAssertFalse(c.next(lineKey: "A.swift:20", command: "textIs", chainTail: "textIs"))
        XCTAssertTrue(c.next(lineKey: "A.swift:20", command: "select", chainTail: "textIs"), "次の周の頭の select も畳む")
        XCTAssertFalse(c.next(lineKey: "A.swift:20", command: "textIs", chainTail: "textIs"))
        // コメントの無い行(lineKey nil)は畳まない
        XCTAssertFalse(c.next(lineKey: nil, command: "select", chainTail: "textIs"))
    }

    /// 同じコマンド名が鎖に入る行(`tap("#a").tap()`): 鎖のコマンド数だけは同じ名前も続き・最後が頭・数え終えたら次の周
    func testRepeatedNameInChainFoldsByPosition() {
        var c = StepLineContinuation()
        XCTAssertTrue(c.next(lineKey: "A.swift:30", command: "tap", chainTail: "tap", chainLength: 3))
        XCTAssertTrue(c.next(lineKey: "A.swift:30", command: "tap", chainTail: "tap", chainLength: 3))
        XCTAssertFalse(c.next(lineKey: "A.swift:30", command: "tap", chainTail: "tap", chainLength: 3))
        // 次の周(ループ)は新しい束
        XCTAssertTrue(c.next(lineKey: "A.swift:30", command: "tap", chainTail: "tap", chainLength: 3))
        XCTAssertTrue(c.next(lineKey: "A.swift:30", command: "tap", chainTail: "tap", chainLength: 3))
        XCTAssertFalse(c.next(lineKey: "A.swift:30", command: "tap", chainTail: "tap", chainLength: 3))
        // 頭が失敗して自分の行で出た: 残りは全部続き
        XCTAssertTrue(c.next(lineKey: "A.swift:31", command: "tap", chainTail: "tap", chainLength: 2))
        c.headShown()
        XCTAssertTrue(c.next(lineKey: "A.swift:31", command: "tap", chainTail: "tap", chainLength: 2))
        // 同じ名前が入らない鎖(chainLength なし)は従来どおり
        XCTAssertTrue(c.next(lineKey: "A.swift:32", command: "select", chainTail: "textIs"))
        XCTAssertFalse(c.next(lineKey: "A.swift:32", command: "textIs", chainTail: "textIs"))
    }

    func testContinuedPassedStepIsFoldedOnlyWhenShowingComments() {
        var event = ScenarioEvent(kind: "step")
        event.index = 4
        event.description = ##"textIs "result=-""##
        event.comment = "結果の欄が初期値であること"
        event.section = "expectation"
        event.continuesLine = true
        event.status = "passed"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true), [])
        // MCP(コマンドで出す)は畳まない
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: false),
                       [##"    ✅ 4. [expectation] textIs "result=-""##])
        // 失敗は畳まない
        event.status = "failed"
        event.detail = "expected result=-"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true),
                       ["      結果の欄が初期値であること ❌", "         expected result=-"])
    }

    func testEventLogFormatAndRunLogFormatterFoldContinuedPassedSteps() {
        let folded = line(##"{"kind":"step","index":4,"description":"textIs \"x\"","comment":"c","continuesLine":true,"status":"passed"}"##)
        XCTAssertEqual(EventLogFormat.format(folded, showsComments: true, timeZone: utc), [])
        // スキップの続きも畳む(頭の行と同じ理由で走らなかっただけ)・続きでないスキップは出す
        let skippedContinuation = line(##"{"kind":"step","index":4,"description":"textIs \"x\"","comment":"c","continuesLine":true,"status":"skipped","detail":"r"}"##)
        XCTAssertEqual(EventLogFormat.format(skippedContinuation, showsComments: true, timeZone: utc), [])
        let shown = line(##"{"kind":"step","index":4,"section":"action","description":"textIs \"x\"","comment":"c","status":"skipped","detail":"r"}"##)
        XCTAssertEqual(EventLogFormat.format(shown, showsComments: true, timeZone: utc), ["00:14:03.123       c (skipped: r) ⚠️"])
        let step = StepResult(index: 4, description: "textIs", status: .passed, comment: "c", continuesLine: true)
        XCTAssertEqual(RunLogFormatter.lines(for: step), [])
        let failed = StepResult(index: 4, description: "textIs", status: .failed("boom"), comment: "c", continuesLine: true)
        XCTAssertEqual(RunLogFormatter.lines(for: failed), ["  c ❌", "     boom"])
    }

    // MARK: - 節の見出しと行末の印(StepLogLayout)

    /// 節の初めに [section] の見出し。✅ は expectation の成功だけ(前提・操作の成功は印なし)
    func testSectionHeaderAndCheckOnlyForPassedExpectations() {
        func step(_ index: Int, _ section: String, starts: Bool, _ text: String) -> ScenarioEvent {
            var e = ScenarioEvent(kind: "step")
            e.index = index; e.section = section; e.comment = text; e.description = "cmd"; e.status = "passed"
            e.startsSection = starts ? true : nil
            return e
        }
        let events = [step(1, "condition", starts: true, "アプリを起動する"),
                      step(2, "expectation", starts: true, "ホーム画面が表示されていること"),
                      step(3, "expectation", starts: false, "画面の題名がホームであること"),
                      step(5, "action", starts: true, "セレクタ画面を開く")]
        XCTAssertEqual(events.flatMap { ScenarioLogFormatter.lines(for: $0, showsComments: true) },
                       ["    condition", "      アプリを起動する",
                        "    expectation", "      ホーム画面が表示されていること ✅", "      画面の題名がホームであること ✅",
                        "    action", "      セレクタ画面を開く"])
        let locator = FlowLocator(id: "b")
        let viaFallback = StepResult(index: 6, description: "tap", status: .passedViaFallback(locator),
                                     section: "action", startsSection: true)
        XCTAssertEqual(RunLogFormatter.lines(for: viaFallback),
                       ["  action", "    tap(resolved via fallback \(locator.summary))"])
        // サブプロセス境界を渡った locator は raw に前置き込みの文を持つ = 前置きを2回言わない
        let crossed = StepResult(index: 7, description: "tap", status: .passedViaFallback(FlowLocator(raw: "resolved via fallback text=20")),
                                 section: "action", startsSection: true)
        XCTAssertEqual(RunLogFormatter.lines(for: crossed),
                       ["  action", "    tap(resolved via fallback text=20)"])
        let raw = line(##"{"kind":"step","index":2,"section":"expectation","startsSection":true,"description":"exist","status":"passed","durationMs":5}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       ["00:14:03.123     expectation", "00:14:03.123       exist (5ms) ✅"])
    }

    /// ホストが合成した失敗(index 0)も他のステップと同じ形(番号なし)。節を持たない = 見出しと同じ段(DR-296)
    func testHostSynthesizedFailureHasNoIndex() {
        var e = ScenarioEvent(kind: "step")
        e.index = 0; e.description = "child exited"; e.status = "failed"; e.detail = "d"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true), ["    child exited ❌", "       d"])
    }

    /// 並列経路の修正提案(synthetic の合成行)は番号を付けない(付けると実際のステップと番号が重なる)
    func testRunLogFormatterShowsSyntheticSuggestionWithoutIndex() {
        let suggestion = StepResult(index: 5, description: "💡 Suggested fix: x", status: .passed, synthetic: true)
        XCTAssertEqual(RunLogFormatter.lines(for: suggestion), ["  💡 Suggested fix: x"])
    }

    /// 子が startsSection を立て、親の StepResult と並列経路の NDJSON 再構築が写す(型の効かない継ぎ目)
    func testCarrierSitesWriteStartsSection() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let runtime = try read("Sources/FTDSL/FTRuntime+Recording.swift")
        XCTAssertTrue(runtime.contains("event.startsSection = sectionKey != _lastSectionKey ? true : nil"))
        // 畳まれるステップは見出しを持たない(持つと見出しごと消える)
        XCTAssertTrue(runtime.contains("if !StepLineFolding.folds(continuesLine: event.continuesLine, status: status.eventStatus.status),"))
        // condition / action / expectation の外で出さないステップも見出しを持たない
        XCTAssertTrue(runtime.contains("!StepLogLayout.hiddenOutsideSections(section: currentSection, status: status.eventStatus.status, note: note) {"))
        XCTAssertTrue(try read("Sources/FTCore/ScenarioRunner.swift").contains("startsSection: event.startsSection,"))
        XCTAssertTrue(try read("Sources/fleetest/ApiRunCommand.swift").contains("step.startsSection = result.startsSection"))
    }

    /// ブロックの入れ子(depth)は1段2字で、ステップの行と失敗の理由の行を字下げする。3つの経路(子の出力・並列の再構築・events の整形)が同じ
    func testDepthIndentsTheStepAndItsFailureDetail() {
        var e = ScenarioEvent(kind: "step")
        e.index = 3; e.section = "action"; e.comment = "中のステップ"; e.description = "tap"; e.status = "failed"; e.detail = "d"
        e.depth = 2
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true),
                       ["          中のステップ ❌", "             d"])
        let result = StepResult(index: 3, description: "tap", status: .passed, section: "action", comment: "中", depth: 1)
        XCTAssertEqual(RunLogFormatter.lines(for: result), ["      中"])
        let raw = line(##"{"kind":"step","index":2,"section":"action","depth":1,"description":"tap","status":"passed","durationMs":5}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123         tap (5ms)"])
    }

    /// describeCommand だけの行(DR-273)は検証ではないので、expectation の中でも ✅ を付けない(普通のステップには付く)
    func testDescribeCommandOnlyLineHasNoCheckMark() {
        var e = ScenarioEvent(kind: "step")
        e.index = 4; e.section = "expectation"; e.comment = "説明だけ"; e.description = "describeCommand \"説明だけ\""
        e.status = "passed"; e.command = "describeCommand"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true), ["      説明だけ"])
        e.command = "exist"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true), ["      説明だけ ✅"])
    }

    /// 子が depth を書き、親の StepResult と並列経路の NDJSON 再構築が写す(型の効かない継ぎ目)
    func testCarrierSitesWriteDepth() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        XCTAssertTrue(try read("Sources/FTDSL/FTRuntime+Recording.swift").contains("event.depth = depth == 0 ? nil : depth"))
        XCTAssertTrue(try read("Sources/FTCore/ScenarioRunner.swift").contains("depth: event.depth,"))
        XCTAssertTrue(try read("Sources/fleetest/ApiRunCommand.swift").contains("step.depth = result.depth"))
    }

    // MARK: - シナリオ開始の見出し(ScenarioHeaderLayout)

    func testScenarioStartedHeaderShowsPlatformClassAndScenario() {
        var e = ScenarioEvent(kind: "scenarioStarted")
        e.scenario = "実行ログにステップのコメントが出ること.S0010"; e.title = "直前の行"; e.platform = "ios"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true),
                       ["▶ running test", #"platform: "ios""#, "class 実行ログにステップのコメントが出ること", "scenario S0010: 直前の行"])
        // MCP の応答は従来の1行
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: false), ["▶ 実行ログにステップのコメントが出ること.S0010 — 直前の行"])
        // platform が言えない・クラス名の無い ID・バリアント
        XCTAssertEqual(ScenarioHeaderLayout.lines(scenario: "S1", title: nil, platform: nil, variant: "dark"),
                       ["▶ running test", "scenario S1 [dark]"])
        let raw = line(##"{"kind":"scenarioStarted","scenario":"A.S1","title":"t","platform":"android"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc),
                       ["00:14:03.123 ▶ running test", ##"00:14:03.123 platform: "android""##,
                        "00:14:03.123 class A", "00:14:03.123 scenario S1: t"])
    }

    /// 子が scenarioStarted に platform を載せる(型の効かない継ぎ目)
    func testChildPutsPlatformOnScenarioStarted() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTScenarioRunner/ScenarioRunnerMain.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("started.platform = runPlatform"))
    }

    func testScenarioFinishedShowsMethodOutcomeAndReport() {
        var e = ScenarioEvent(kind: "scenarioFinished")
        e.scenario = "A.S0010"; e.passed = true; e.reportPath = "/tmp/r.md"
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true), ["S0010: ✅ passed", "report: /tmp/r.md"])
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: false), ["  → ✅ passed", "  → report: /tmp/r.md"])
        e.passed = false; e.reportPath = nil
        XCTAssertEqual(ScenarioLogFormatter.lines(for: e, showsComments: true), ["S0010: ❌ failed"])
        let raw = line(##"{"kind":"scenarioFinished","scenario":"A.S1","passed":true}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: true, timeZone: utc), ["00:14:03.123 S1: ✅ passed"])
    }

    /// MCP(ft_results)の形でも、対象外の宣言は ⏭ で出す(✅ passed にしない)
    func testCommandFormShowsNotApplicableAsSkipped() {
        let raw = line(##"{"kind":"scenarioFinished","scenario":"A.S1","passed":true,"notApplicableReason":"no biometrics"}"##)
        XCTAssertEqual(EventLogFormat.format(raw, showsComments: false, timeZone: utc),
                       ["00:14:03.123   → ⏭ skipped (not applicable)"])
    }
}

extension EventLogFormatTests {
    /// 同じ行の続きは成功とスキップを畳む(スキップは頭の行と同じ理由で走らなかっただけ)・失敗は畳まない
    func testContinuationFoldsPassedAndSkippedButNotFailed() {
        XCTAssertTrue(StepLineFolding.folds(continuesLine: true, status: "passed"))
        XCTAssertTrue(StepLineFolding.folds(continuesLine: true, status: "skipped"))
        XCTAssertFalse(StepLineFolding.folds(continuesLine: true, status: "failed"))
        XCTAssertFalse(StepLineFolding.folds(continuesLine: false, status: "skipped"))
        XCTAssertFalse(StepLineFolding.folds(continuesLine: nil, status: "passed"))
    }
}

extension EventLogFormatTests {
    /// 範囲の区切りの1行(command "comment")は検証ではない = expectation でも ✅ を付けない(DR-275)
    func testCommentRowHasNoCheckMark() {
        XCTAssertFalse(StepLogLayout.marksPassedStep(section: "expectation", command: "comment"))
        XCTAssertTrue(StepLogLayout.marksPassedStep(section: "expectation", command: "exist"))
    }
}
