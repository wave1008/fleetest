import XCTest
@testable import FTDSL
import FTCore

final class ScenarioReportWriterTests: XCTestCase {

    // MARK: - 届いたことしか確かめていない操作の1行

    private func step(_ i: Int, _ section: String?, _ status: StepResult.Status = .passed) -> DSLStepRecord {
        DSLStepRecord(index: i, section: section, description: "s\(i)", status: status, file: "", line: 0)
    }

    func testUncheckedActionLineCountsOnlyActionBlocksNotFollowedByExpectation() {
        var checked = SceneRecordData(number: 1, title: "a")
        checked.steps = [step(1, "action"), step(2, "action"), step(3, "expectation")]
        var unchecked = SceneRecordData(number: 2, title: "b")
        unchecked.steps = [step(4, "action"), step(5, "action"), step(6, "condition"), step(7, "action"),
                           step(8, "action", .failed("x"))]
        XCTAssertNil(ScenarioReportWriter.uncheckedActionLine([checked]))
        let line = ScenarioReportWriter.uncheckedActionLine([checked, unchecked])
        XCTAssertTrue(line?.contains("3 passed step(s)") == true, line ?? "nil")
    }

    func testWriteAppendsTheUncheckedLineWithoutChangingTheResult() throws {
        var scene = SceneRecordData(number: 1, title: "a")
        scene.steps = [step(1, "action")]
        var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "ios")
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertTrue(text.contains("- Result: ✅ passed"), text)
        XCTAssertTrue(text.contains("1 passed step(s) in `action` blocks"), text)
    }

    func testHeadingsCarryNoBlankLinesThatMarkdownDoesNotNeed() throws {
        var first = SceneRecordData(number: 1, title: "a")
        first.steps = [step(1, "condition"), step(2, "expectation")]
        var second = SceneRecordData(number: 2, title: "b")
        second.steps = [step(3, "expectation")]
        var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "ios")
        record.scenes = [first, second]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("# Scenario run report\n- Scenario: S.t\n"), text)
        XCTAssertTrue(text.contains("\n## scene 1: a\n### condition\n- s1\n### expectation\n- s2 ✅\n## scene 2: b\n"), text)
    }

    func testHeadingKeepsTheBlankLineAfterHTMLAndQuotes() {
        // HTML の塊は空行まで続く(見出しを飲み込む)。引用の後も段落と分けて空行を残す
        XCTAssertEqual(ScenarioReportWriter.gapBeforeHeading("x\n</details>\n"), "\n")
        XCTAssertEqual(ScenarioReportWriter.gapBeforeHeading("x\n> ⚠️ n\n"), "\n")
        XCTAssertEqual(ScenarioReportWriter.gapBeforeHeading("- a\n  - reason\n"), "")
        XCTAssertEqual(ScenarioReportWriter.gapBeforeHeading("<a></a>\n\n"), "")
    }

    // MARK: - ファイル名の取り合い

    /// **同じミリ秒に同じシナリオを書く2本目は別の名前を取る**(--broadcast の別プロセスが同じ名前へ上書きし、片方の台の
    /// レポート・画像・failure.json が消えていた。18周目 ilocal・im4 F1)。形(拡張の正規表現との契約)は保つ
    func testSecondReportAtTheSameMillisecondGetsItsOwnName() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let at = Date(timeIntervalSince1970: 1_800_000_000.123)
        let first = try ScenarioReportWriter.reserveBaseName(scenarioSlug: "C_S0010", at: at, in: dir)
        let second = try ScenarioReportWriter.reserveBaseName(scenarioSlug: "C_S0010", at: at, in: dir)
        XCTAssertNotEqual(first, second)
        for name in [first, second] {
            XCTAssertNotNil(name.range(of: #"^scenario-\d{8}-\d{6}-\d{3}-C_S0010$"#, options: .regularExpression), name)
        }
        XCTAssertLessThan(first, second, "辞書順 = 時刻順が崩れた")
    }

    /// write を2回通しても両方の md が残る(本物の入口)
    func testTwoWritesOfTheSameScenarioBothSurvive() throws {
        var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "ios")
        record.scenes = [SceneRecordData(number: 1, title: "a")]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var urls: Set<URL> = []
        for _ in 0..<5 { urls.insert(try ScenarioReportWriter.write(record: record, to: dir)) }
        XCTAssertEqual(urls.count, 5)
        let mds = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".md") }
        XCTAssertEqual(mds.count, 5, "\(mds)")
    }

    // MARK: - deviceLine (フォーマット単体)

    func testDeviceLineBothPresent() {
        XCTAssertEqual(
            ScenarioReportWriter.deviceLine(name: "Pixel 9(Android 15)-03", identifier: "emulator-5560"),
            "Pixel 9(Android 15)-03 (emulator-5560)")
    }

    func testDeviceLineNameOnly() {
        XCTAssertEqual(ScenarioReportWriter.deviceLine(name: "iPhone 17 Pro", identifier: nil),
                       "iPhone 17 Pro")
    }

    func testDeviceLineIdentifierOnly() {
        XCTAssertEqual(ScenarioReportWriter.deviceLine(name: nil, identifier: "emulator-5560"),
                       "(emulator-5560)")
    }

    func testDeviceLineBothMissingIsNil() {
        XCTAssertNil(ScenarioReportWriter.deviceLine(name: nil, identifier: nil))
    }

    // MARK: - write() のヘッダへの反映

    func testWriteIncludesDeviceLineWhenAvailable() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "android",
                                        deviceName: "Pixel 9(Android 15)-03",
                                        deviceIdentifier: "emulator-5560")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(content.contains("- Device: Pixel 9(Android 15)-03 (emulator-5560)\n"),
                      content)
    }

    func testWriteOmitsDeviceLineWhenUnavailable() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertFalse(content.contains("- Device:"), content)
    }

    func testWriteShowsElapsedBeforeTheTimestampOnlyWhenGiven() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let timed = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir, elapsedSeconds: 6.854),
                               encoding: .utf8)
        XCTAssertTrue(timed.contains("- Elapsed: 6.85s\n- Timestamp: "), timed)
        let untimed = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertFalse(untimed.contains("- Elapsed:"), untimed)
    }

    // MARK: - scene 見出しの印

    /// 打ち切りで本体を飛ばした scene は ✅ にしない(実行していない scene が成功に見える)
    func testSceneSkippedByAbortIsNotMarkedPassed() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        var failed = SceneRecordData(number: 1, title: "落ちる")
        failed.steps = [DSLStepRecord(index: 1, section: nil, description: "exist \"#a\"",
                                      status: .failed("element not found"), file: "", line: 0)]
        var skipped = SceneRecordData(number: 2, title: "飛ばされる")
        skipped.steps = [DSLStepRecord(index: 2, section: nil, description: "skipped the body of scene 2",
                                       status: .skipped("not run because the scenario was aborted"),
                                       file: "", line: 0)]
        var ran = SceneRecordData(number: 3, title: "通る")
        ran.steps = [DSLStepRecord(index: 3, section: nil, description: "tap \"#b\"", status: .passed,
                                   file: "", line: 0)]
        record.scenes = [failed, skipped, ran]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir),
                                 encoding: .utf8)
        XCTAssertTrue(content.contains("## scene 1: 落ちる — ❌\n"), content)
        XCTAssertTrue(content.contains("## scene 2: 飛ばされる — ⚠️ skipped\n"), content)
        XCTAssertTrue(content.contains("## scene 3: 通る\n"), "成功した scene の見出しには印を付けない\n" + content)
    }

    // MARK: - screenshot() の埋め込み(該当ステップの直後)

    func testWriteEmbedsStepScreenshotImmediatelyAfterItsStep() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        let imageData = Data([0x01, 0x02, 0x03])
        scene.steps = [
            DSLStepRecord(index: 1, section: nil, description: "tap \"#a\"", status: .passed,
                         file: "", line: 0),
            DSLStepRecord(index: 2, section: nil, description: "screenshot \"before-tap.png\"",
                         status: .passed, file: "", line: 0,
                         screenshotData: imageData, screenshotLabel: "before-tap.png"),
            DSLStepRecord(index: 3, section: nil, description: "tap \"#b\"", status: .passed,
                         file: "", line: 0),
        ]
        record.scenes = [scene]

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        // 画像タグは screenshot ステップ(2行目)の直後・3行目より前に現れること
        guard let stepRange = content.range(of: "- screenshot"),
              let imgRange = content.range(of: "<img", range: stepRange.upperBound..<content.endIndex),
              let nextStepRange = content.range(of: "- tap \"#b\"", range: stepRange.upperBound..<content.endIndex)
        else {
            return XCTFail("期待した行が見つからない: \(content)")
        }
        XCTAssertLessThan(imgRange.lowerBound, nextStepRange.lowerBound,
                          "画像は screenshot ステップの直後・次のステップより前に埋め込まれること")

        // ディスクに書かれたファイルの中身が指定した Data と一致すること(生成名は実装詳細なので検索する)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let matching = try files.filter { try Data(contentsOf: $0) == imageData }
        XCTAssertEqual(matching.count, 1, "screenshot の画像データを持つファイルが1つ書かれること: \(files)")

        // screenshotData を持たないステップは画像参照を作らないこと(全体で img タグは1つだけ)
        let imgCount = content.components(separatedBy: "<img").count - 1
        XCTAssertEqual(imgCount, 1)
    }

    // MARK: - 白い証拠スクショの原因の書き分け

    private func reportForBlankEvidence(underSystemAlert: Bool) throws -> String {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [DSLStepRecord(index: 1, section: nil, description: "exist \"#a\"",
                                     status: .failed("element not found"), file: "", line: 0)]
        scene.failureScreenshot = Data([0x01])
        scene.evidenceBlank = true
        scene.failureUnderSystemAlert = underSystemAlert
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try ScenarioReportWriter.write(record: record, to: dir)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testBlankEvidenceWithoutSystemAlertIsCalledFrozen() throws {
        let content = try reportForBlankEvidence(underSystemAlert: false)
        XCTAssertTrue(content.contains("frozen device display"), content)
    }

    /// アラート中の白は凍結の証拠にしない(FrozenFrameJudgement)。レポートも同じ判定で書き分ける
    func testBlankEvidenceUnderSystemAlertIsNotCalledFrozen() throws {
        let content = try reportForBlankEvidence(underSystemAlert: true)
        XCTAssertFalse(content.contains("frozen device display"), content)
        XCTAssertTrue(content.contains("a system alert was in front of the app"), content)
    }

    /// システムアラートの下の失敗では要素一覧を伏せる(FTRuntime.handleFailure)。**伏せた理由を言う**
    /// (黙って消すと取り損ねたのか省いたのか区別できない)。アラートが無ければ言わない
    func testTheOmittedElementListUnderASystemAlertIsExplained() throws {
        XCTAssertTrue(try reportForBlankEvidence(underSystemAlert: true).contains("element list is left out"))
        XCTAssertFalse(try reportForBlankEvidence(underSystemAlert: false).contains("element list is left out"))
    }

    // MARK: - notices(シナリオ全体の注意書き。M6: Android 実機の画面消灯を stderr だけでなく
    // レポートにも載せる)

    func testWriteIncludesNoticesAsWarningBlockquotes() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "android")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(
            record: record, to: dir,
            notices: ["emulator-5560: the screen was off or locked when this scenario failed"])
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(content.contains(
            "> ⚠️ emulator-5560: the screen was off or locked when this scenario failed"), content)
    }

    /// 既存の呼び手(notices 省略)は挙動が変わらないこと
    func testWriteWithoutNoticesOmitsTheBlockquote() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertFalse(content.contains("⚠️"), content)
    }

    // MARK: - inconclusive ステップの表示

    func testWriteMarksInconclusiveStepsWithQuestionIconAndReason() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [
            DSLStepRecord(index: 1, section: nil, description: ##"verify "何か""##,
                         status: .inconclusive("verify block contains no assertions"),
                         file: "", line: 0),
        ]
        record.scenes = [scene]

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(content.contains("❓"), content)
        XCTAssertTrue(content.contains("inconclusive: verify block contains no assertions"), content)
    }

    // MARK: - 失敗の証跡(ft_run_scenario が読む `.failure.json`)

    /// 失敗した scene の要素一覧とスクショのファイル名を証跡に書く。スクショ名は md が参照する
    /// 実ファイルと同じ(読み手はこの名前でディレクトリから引く)
    /// 前面の窓がアプリ自身のダイアログ・PopupWindow だけなら「別のプロセスの窓」と言わない(Android のメニューの裏の失敗)
    func testOwnWindowsInFrontAreNotCalledOtherProcesses() throws {
        func markdown(_ windows: [String]) throws -> String {
            var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "android")
            var scene = SceneRecordData(number: 1, title: "a")
            scene.steps = [DSLStepRecord(index: 1, section: "action", description: "tap", status: .failed("x"), file: "", line: 0)]
            scene.failureForegroundWindows = windows
            record.scenes = [scene]
            let dir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            return try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        }
        let own = try markdown(["PopupWindow:a7ce221 " + StepExecutor.ownDialogWindowMarker])
        XCTAssertTrue(own.contains("the app's own dialog or popup window"), own)
        XCTAssertFalse(own.contains("owned by other processes"), own)
        let mixed = try markdown(["PopupWindow:a7ce221 " + StepExecutor.ownDialogWindowMarker, "NotificationShade"])
        XCTAssertTrue(mixed.contains("owned by other processes"), mixed)
    }

    /// md の「吸われた」は失敗の側の判定(`failureForegroundMaySwallow`)に従う(止めたアプリ・抜けた back の後にログだけ黙って md が言った
    /// = 探索 11/27 im4 F1)
    func testSwallowClaimFollowsTheFailureJudgement() throws {
        func markdown(maySwallow: Bool) throws -> String {
            var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "android")
            var scene = SceneRecordData(number: 1, title: "a")
            scene.steps = [DSLStepRecord(index: 1, section: "action", description: "tap", status: .failed("x"), file: "", line: 0)]
            scene.failureForegroundWindows = ["com.android.launcher"]
            scene.failureForegroundMaySwallow = maySwallow
            record.scenes = [scene]
            let dir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            return try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        }
        XCTAssertTrue(try markdown(maySwallow: true).contains("may have been swallowed"))
        let quiet = try markdown(maySwallow: false)
        XCTAssertFalse(quiet.contains("swallowed"), quiet)
        XCTAssertTrue(quiet.contains("Another window is in front of the app"), quiet)
    }

    func testFailedSceneWritesEvidenceNextToTheReport() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 2, title: "ログイン")
        scene.steps = [DSLStepRecord(index: 1, section: "action", description: "tap \"#login\"",
                                     status: .failed("element not found"), file: "", line: 0)]
        scene.failureElements = "[1] Button \"Sign in\" id=btn_signin (0,0 10x10)"
        scene.failureScreenshot = Data([0x89, 0x50])
        scene.evidenceBlank = true
        scene.failureForegroundWindows = ["SpringBoard alert"]
        record.scenes = [scene]

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try ScenarioReportWriter.write(record: record, to: dir)

        let evidence = try XCTUnwrap(FailureEvidence.read(forReport: url))
        XCTAssertEqual(evidence.scenes.count, 1)
        let written = try XCTUnwrap(evidence.scenes.first)
        XCTAssertEqual(written.number, 2)
        XCTAssertEqual(written.title, "ログイン")
        XCTAssertEqual(written.elements, "[1] Button \"Sign in\" id=btn_signin (0,0 10x10)")
        XCTAssertTrue(written.screenshotBlank)
        XCTAssertEqual(written.foregroundWindows, ["SpringBoard alert"])
        let file = try XCTUnwrap(written.screenshotFile)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(file)), Data([0x89, 0x50]))
        let markdown = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(markdown.contains("src=\"\(file)\""), "md が参照する絵と証跡の名前が食い違う")
    }

    /// 証跡の無い(通った)レポートには置かない
    func testPassingReportWritesNoEvidence() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "サンプル",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [DSLStepRecord(index: 1, section: nil, description: "tap \"#a\"",
                                     status: .passed, file: "", line: 0)]
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try ScenarioReportWriter.write(record: record, to: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: FailureEvidence.url(forReport: url).path))
    }

    // MARK: - 応答時間計測の列

    private func measured(firstFrameMs: Int? = nil, missing: ResponseMeasurementRecord.FirstFrameMissing? = nil,
                          readyMs: Int? = nil, readyMissing: String? = nil) -> ResponseMeasurementRecord {
        ResponseMeasurementRecord(busyBeforeAction: false, quietWaitMs: 10, firstFrameMs: firstFrameMs,
                                  firstFrameMissing: missing, readyMs: readyMs, readyMissing: readyMissing)
    }

    func testResponseTextShowsValues() {
        XCTAssertEqual(ScenarioReportWriter.responseText(measured(firstFrameMs: 54, readyMs: 72)),
                       " · first frame 54 ms · ready 72 ms")
    }

    func testResponseTextShowsMissingReasons() {
        XCTAssertEqual(ScenarioReportWriter.responseText(
            measured(missing: .busyBeforeAction, readyMissing: "noTarget")),
                       " · first frame - (busyBeforeAction) · ready - (noTarget)")
    }

    func testResponseTextOmitsReadyWhenNotJudged() {
        XCTAssertEqual(ScenarioReportWriter.responseText(measured(firstFrameMs: 54)), " · first frame 54 ms")
    }

    func testResponseTextEmptyWithoutMeasurement() {
        XCTAssertEqual(ScenarioReportWriter.responseText(nil), "")
        let step = DSLStepRecord(index: 1, section: nil, description: "tap", status: .passed,
                                 file: "", line: 0, durationMs: 830)
        XCTAssertEqual(ScenarioReportWriter.line(for: step), "- tap\n", "所要時間(durationMs)と番号は出さない")
    }

    /// 後から足す書式(ResponseReportPatch)が、書き手(responseText)が最初から出す書式と同一であること
    func testReportPatchProducesTheSameLineAsTheWriter() {
        let withBoth = measured(firstFrameMs: 54, readyMs: 72)
        let noFrame = measured(missing: .noFrame, readyMs: 72)
        for response in [withBoth, noFrame] {
            var readyOnly = response
            readyOnly.firstFrameMs = nil
            readyOnly.firstFrameMissing = nil
            func line(_ r: ResponseMeasurementRecord) -> String {
                ScenarioReportWriter.line(for: DSLStepRecord(
                    index: 3, section: nil, description: "tap \"#x\"", status: .passed, file: "", line: 0,
                    durationMs: 1100, response: r))
            }
            XCTAssertEqual(ResponseReportPatch.insertingFirstFrame(
                markdown: "# t\n" + line(readyOnly), stepIndex: 3, response: response),
                           "# t\n" + line(response))
        }
    }

    func testLineAppendsResponseAfterDuration() {
        let step = DSLStepRecord(index: 2, section: nil, description: "tap", status: .passed,
                                 file: "", line: 0, durationMs: 830,
                                 response: measured(firstFrameMs: 54, readyMs: 72))
        XCTAssertEqual(ScenarioReportWriter.line(for: step),
                       "- tap · first frame 54 ms · ready 72 ms <!-- step 2 -->\n")
    }

    /// レポートは利用者が読む文書 = ソースコメントがあればそれだけ(コマンドは結果 JSON に残る)。失敗の行は位置も出る
    func testLineShowsTheSourceCommentInsteadOfTheCommand() {
        let passed = DSLStepRecord(index: 5, section: "expectation", description: ##"exist "#screen_home""##,
                                   comment: "ホーム画面が表示されていること", status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: passed), "- ホーム画面が表示されていること ✅\n")
        let failed = DSLStepRecord(index: 7, section: nil, description: ##"exist "#btn_add_to_cart""##,
                                   comment: "カートに追加ボタンが表示されていること", status: .failed("not found"),
                                   file: "scenarios/A.swift", line: 28)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed),
                       "- カートに追加ボタンが表示されていること (A.swift:28) ❌\n  - not found\n")
    }

    /// 成功の ✅ は expectation の行だけ(実行ログと同じ規則 = StepLogLayout.marksPassedStep)。失敗・スキップの印は節を問わず残す
    func testPassedMarkOnlyOnExpectationSteps() {
        func step(_ section: String?, _ status: StepResult.Status) -> String {
            ScenarioReportWriter.line(for: DSLStepRecord(index: 1, section: section, description: "d", status: status,
                                                         file: "", line: 0))
        }
        XCTAssertEqual(step("condition", .passed), "- d\n")
        XCTAssertEqual(step("action", .passed), "- d\n")
        XCTAssertEqual(step("expectation", .passed), "- d ✅\n", "印は行末")
        XCTAssertEqual(step("action", .skipped("x")), "- d (skipped: x) ⚠️\n")
        XCTAssertTrue(step("action", .failed("x")).hasPrefix("- d ❌"))
    }

    func testReportFoldsContinuedPassedStepsButKeepsFailures() {
        let folded = DSLStepRecord(index: 4, section: nil, description: "textIs", comment: "c", continuesLine: true,
                                   status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: folded), "")
        let failed = DSLStepRecord(index: 4, section: nil, description: "textIs", comment: "c", continuesLine: true,
                                   status: .failed("boom"), file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed), "- c ❌\n  - boom\n")
    }

    func testReadyUpdateReachesEarlierSceneStepOnly() {
        func step(_ i: Int) -> DSLStepRecord {
            DSLStepRecord(index: i, section: nil, description: "s\(i)", status: .passed, file: "", line: 0,
                          response: measured(firstFrameMs: i))
        }
        var first = SceneRecordData(number: 1, title: "a"); first.steps = [step(1), step(2)]
        var second = SceneRecordData(number: 2, title: "b"); second.steps = [step(3)]
        var scenes = [first, second]
        scenes.applyReadyUpdate(ResponseReadyUpdate(readyMs: 99), toStepIndex: 2)
        XCTAssertEqual(scenes[0].steps.map { $0.response?.readyMs }, [nil, 99])
        XCTAssertEqual(scenes[1].steps.map { $0.response?.readyMs }, [nil])
        scenes.applyReadyUpdate(ResponseReadyUpdate(readyMs: 5), toStepIndex: 42)
        XCTAssertEqual(scenes.flatMap(\.steps).map { $0.response?.readyMs }, [nil, 99, nil])
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScenarioReportWriterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
