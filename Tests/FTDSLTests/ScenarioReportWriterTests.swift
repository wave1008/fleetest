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
        XCTAssertNil(ScenarioReportWriter.uncheckedActionLine([checked], language: .english))
        let line = ScenarioReportWriter.uncheckedActionLine([checked, unchecked], language: .english)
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
        let record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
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
        let record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
                                        app: "com.example.app", platform: "ios")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertFalse(content.contains("- Device:"), content)
    }

    func testWriteShowsStartEndAndElapsedOnlyWithAStart() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "sample", app: "com.example.app", platform: "ios")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let timed = try String(contentsOf: try ScenarioReportWriter.write(
            record: record, to: dir, startedAt: Date().addingTimeInterval(-6.854)), encoding: .utf8)
        let lines = timed.components(separatedBy: "\n")
        let started = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("- Started: ") }, timed)
        XCTAssertTrue(lines[started + 1].hasPrefix("- Ended: "), timed)
        XCTAssertTrue(lines[started + 2].hasPrefix("- Elapsed: 6.8"), timed)
        XCTAssertFalse(timed.contains("Timestamp"), timed)
        let untimed = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertFalse(untimed.contains("- Started:") || untimed.contains("- Elapsed:"), untimed)
        XCTAssertTrue(untimed.contains("- Ended: "), untimed)
    }

    func testWriteShowsProfileModeAndDisplaySettingsAfterTheDevice() throws {
        let record = ScenarioRecordData(id: "S.t", title: "sample", app: "a", platform: "ios", deviceName: "iPhone-01")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let context = ReportRunContext(profile: "ios-inapp-boost", mode: "inapp-boost",
                                       displaySettings: ReportNotice(english: "expected x", japanese: "期待 x"))
        let text = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir, context: context), encoding: .utf8)
        XCTAssertTrue(text.contains("- Device: iPhone-01\n- Profile: ios-inapp-boost\n- Mode: inapp-boost\n"
                                    + "- Display settings: expected x\n- Result: "), text)
        let bare = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertFalse(bare.contains("- Profile:") || bare.contains("- Mode:") || bare.contains("- Display settings:"), bare)
    }

    // MARK: - 言語(書き手の言葉に合わせる)

    private func described(_ descriptions: [String], comment: String? = nil) -> ScenarioRecordData {
        var scene = SceneRecordData(number: 1, title: "開く")
        scene.steps = descriptions.enumerated().map {
            DSLStepRecord(index: $0.offset + 1, section: "action", description: $0.element, comment: comment,
                          status: .passed, file: "", line: 0)
        }
        var record = ScenarioRecordData(id: "S.t", title: "ログイン", app: "a", platform: "ios")
        record.scenes = [scene]
        return record
    }

    func testLanguageIsJapaneseWhenAnyDSLDescriptionIsJapanese() {
        // 「"ログイン"をタップする」は日本語の文・「tap "#a"」は英語の文。表示のコメントは数える・題名は見ない
        let japanese = "tap \"ログイン\"", english = "tap \"#a\""
        XCTAssertEqual(ReportLanguage.of(described(Array(repeating: english, count: 9) + [japanese])), .japanese, "1つでも日本語")
        XCTAssertEqual(ReportLanguage.of(described(Array(repeating: english, count: 3))), .english)
        XCTAssertEqual(ReportLanguage.of(described([english], comment: "日本語のコメント")), .japanese,
                       "表示に使うコメントが日本語なら日本語(読み手が見る行で決める)")
        XCTAssertEqual(ReportLanguage.of(described([english], comment: "open the menu")), .english, "英語のコメントは英語のまま")
        XCTAssertEqual(ReportLanguage.of(described(["[グループ] tap \"ログイン\"", english])), .english,
                       "説明を作れないステップ(group の中)は数えない")
        XCTAssertEqual(ReportLanguage.of(described([])), .english, "説明が無ければ英語")
    }

    /// 不成立の ifCanSelect の行は印も理由も付けない(実行ログの StepLogLayout.isUnmetBranch と同じ規則 = DR-284)
    func testUnmetIfCanSelectRowHasNoSkipMark() {
        let unmet = DSLStepRecord(index: 1, section: "action", description: "ifCanSelect \"#x\" → false", comment: "あれば押す → false",
                                  status: .skipped(StepLogLayout.unmetBranchReason), file: "", line: 0, command: "ifCanSelect")
        XCTAssertEqual(ScenarioReportWriter.line(for: unmet, language: .japanese), "- あれば押す → false\n")
        let aborted = DSLStepRecord(index: 1, section: "action", description: "ifCanSelect \"#x\"", status: .skipped("scenario aborted"),
                                    file: "", line: 0, command: "ifCanSelect")
        XCTAssertTrue(ScenarioReportWriter.line(for: aborted, language: .japanese).hasSuffix("⚠️\n"))
        let outside = DSLStepRecord(index: 1, section: nil, description: "ifCanSelect \"#x\" → false", comment: "あれば押す",
                                    status: .skipped(StepLogLayout.unmetBranchReason), file: "", line: 0, command: "ifCanSelect")
        XCTAssertEqual(ScenarioReportWriter.line(for: outside, language: .japanese), "",
                       "condition / action / expectation の外の成功・スキップは出さない(ユーザー決定)")
    }

    /// condition / action / expectation の外は成功・スキップを出さず、失敗と注記つきは出す(黙って消すと気づけない)
    func testStepsOutsideTheSectionsAreShownOnlyWhenTheyNeedAttention() {
        func record(_ section: String?, _ status: StepResult.Status, note: String? = nil) -> DSLStepRecord {
            DSLStepRecord(index: 1, section: section, description: "tap \"#a\"", note: note, status: status, file: "", line: 0, command: "tap")
        }
        for section in [nil, "beforeAll", "afterEach"] as [String?] {
            XCTAssertEqual(ScenarioReportWriter.line(for: record(section, .passed), language: .japanese), "")
            XCTAssertEqual(ScenarioReportWriter.line(for: record(section, .skipped("x")), language: .japanese), "")
            XCTAssertTrue(ScenarioReportWriter.line(for: record(section, .failed("boom")), language: .japanese).contains("❌"))
            XCTAssertTrue(ScenarioReportWriter.line(for: record(section, .passed, note: "late"), language: .japanese).contains("late"))
        }
        XCTAssertFalse(ScenarioReportWriter.line(for: record("action", .passed), language: .japanese).isEmpty)
    }

    func testJapaneseReportUsesJapaneseFramesAndSuggestions() throws {
        var scene = SceneRecordData(number: 1, title: "開く")
        scene.steps = [DSLStepRecord(index: 1, section: "action", description: "tap \"ログイン\"",
                                     status: .skipped("condition not met"), file: "", line: 0)]
        var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "ios")
        record.scenes = [scene]
        record.fixSuggestions = [FixSuggestion(isStrong: false, message: "english text", japanese: "日本語の提案")]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = try String(contentsOf: try ScenarioReportWriter.write(
            record: record, to: dir, startedAt: Date(),
            context: ReportRunContext(profile: nil, mode: nil,
                                      displaySettings: ReportNotice(english: "light (unchanged)", japanese: "light(変更なし)"))),
                              encoding: .utf8)
        for expected in ["# シナリオの実行レポート\n- シナリオ: S.t\n", "- 表示設定: light(変更なし)\n", "- 結果: ✅ 成功\n", "- 開始: ", "- 終了: ", "- 経過時間: ",
                         "## scene 1: 開く — ⚠️ スキップ\n", "- tap \"ログイン\" (スキップ: condition not met) ⚠️\n",
                         "## 修正の提案\n- ・ 日本語の提案\n", "(ソースは自動では書き換えません。"] {
            XCTAssertTrue(text.contains(expected), "\(expected) が無い:\n\(text)")
        }
        XCTAssertFalse(text.contains("english text"), text)
        XCTAssertFalse(text.contains("light (unchanged)"), text)
    }

    /// 締めの「自己修復への依存がなくなります」は自己修復由来の提案があるときだけ
    func testHealingClosingSentenceOnlyWithAHealedSuggestion() throws {
        func report(_ suggestions: [FixSuggestion]) throws -> String {
            var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "ios")
            record.scenes = [SceneRecordData(number: 1, title: "a")]
            record.fixSuggestions = suggestions
            let dir = try makeTempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            return try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        }
        let plain = try report([FixSuggestion(isStrong: false, message: "m", japanese: "j")])
        XCTAssertFalse(plain.contains("self-healing"), plain)
        XCTAssertTrue(plain.contains("(Sources are not rewritten automatically.)"), plain)
        let healed = try report([FixSuggestion(isStrong: true, message: "m", japanese: "j", dependsOnHealing: true)])
        XCTAssertTrue(healed.contains("removes the dependency on self-healing"), healed)
    }

    /// 飛ばした scene の本体に日本語があるシナリオは、手前で落ちても日本語のレポート
    func testSkippedSceneBodyWithJapaneseSourceMakesTheReportJapanese() {
        var record = ScenarioRecordData(id: "S.t", title: "", app: "a", platform: "ios")
        var failed = SceneRecordData(number: 1, title: "")
        failed.steps = [DSLStepRecord(index: 1, section: "action", description: "tap \"#a\"", status: .failed("x"), file: "", line: 0)]
        var skipped = SceneRecordData(number: 2, title: "")
        skipped.skippedBodyHasJapanese = true
        record.scenes = [failed, skipped]
        XCTAssertEqual(ReportLanguage.of(record), .japanese)
        record.scenes[1].skippedBodyHasJapanese = false
        XCTAssertEqual(ReportLanguage.of(record), .english)
    }

    // MARK: - scene 見出しの印

    /// scene の外のステップの受け皿(scene 0)は、出す行が全部隠れていたら見出しも出さない(DR-296)。中身のある scene 0 は出す
    func testEmptySceneZeroHasNoHeading() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample", app: "com.example.app", platform: "ios")
        var hidden = SceneRecordData(number: 0, title: "")
        hidden.steps = [DSLStepRecord(index: 1, section: nil, description: "launchApp", status: .passed, file: "", line: 0)]
        var ran = SceneRecordData(number: 1, title: "passes")
        ran.steps = [DSLStepRecord(index: 2, section: "action", description: "tap", status: .passed, file: "", line: 0)]
        record.scenes = [hidden, ran]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertFalse(content.contains("## scene 0"), content)
        XCTAssertTrue(content.contains("## scene 1: passes\n"), content)
        hidden.steps = [DSLStepRecord(index: 1, section: nil, description: "exist", status: .failed("nope"), file: "", line: 0)]
        record.scenes = [hidden, ran]
        content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertTrue(content.contains("## scene 0 — ❌\n"), content)
    }

    /// 節の外の行は見出しを付けて出す(空行だけだと直前の `### action` の続きに読める = DR-296)。言語はレポートの言語に従う
    func testRowsOutsideSectionsGetTheirOwnHeading() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample", app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [DSLStepRecord(index: 1, section: "action", description: "tap", status: .passed, file: "", line: 0),
                       DSLStepRecord(index: 2, section: nil, description: "exist", status: .failed("nope"), file: "", line: 0)]
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertTrue(content.contains("### action\n"), content)
        XCTAssertTrue(content.contains("### (outside sections)\n"), content)
        scene.steps[0] = DSLStepRecord(index: 1, section: "action", description: "tap", comment: "ボタンを押す", status: .passed,
                                       file: "", line: 0)
        record.scenes = [scene]
        content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertTrue(content.contains("### (節の外)\n"), content)
    }

    /// 同じ番号の scene が2つある(scene の前と後ろの scene 0)と、失敗時の画像は別々の名前で残す(同じ名前だと前の証跡を上書きする)
    func testFailureScreenshotsOfScenesWithTheSameNumberDoNotCollide() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample", app: "com.example.app", platform: "ios")
        var before = SceneRecordData(number: 0, title: "")
        before.steps = [DSLStepRecord(index: 1, section: nil, description: "exist", status: .failed("nope"), file: "", line: 0)]
        before.failureScreenshot = Data([1])
        var after = before
        after.failureScreenshot = Data([2])
        record.scenes = [before, after]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        let names = content.components(separatedBy: "<img src=\"").dropFirst().map { $0.prefix { $0 != "\"" } }
        XCTAssertEqual(names.count, 2, content)
        XCTAssertEqual(Set(names).count, 2, "\(names)")
    }

    /// 打ち切りで本体を飛ばした scene は ✅ にしない(実行していない scene が成功に見える)
    func testSceneSkippedByAbortIsNotMarkedPassed() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
                                        app: "com.example.app", platform: "ios")
        var failed = SceneRecordData(number: 1, title: "fails")
        failed.steps = [DSLStepRecord(index: 1, section: nil, description: "exist \"#a\"",
                                      status: .failed("element not found"), file: "", line: 0)]
        var skipped = SceneRecordData(number: 2, title: "skipped by abort")
        skipped.steps = [DSLStepRecord(index: 2, section: nil, description: "skipped the body of scene 2",
                                       status: .skipped("not run because the scenario was aborted"),
                                       file: "", line: 0)]
        var ran = SceneRecordData(number: 3, title: "passes")
        ran.steps = [DSLStepRecord(index: 3, section: nil, description: "tap \"#b\"", status: .passed,
                                   file: "", line: 0)]
        record.scenes = [failed, skipped, ran]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let content = try String(contentsOf: try ScenarioReportWriter.write(record: record, to: dir),
                                 encoding: .utf8)
        XCTAssertTrue(content.contains("## scene 1: fails — ❌\n"), content)
        XCTAssertTrue(content.contains("## scene 2: skipped by abort — ⚠️ skipped\n"), content)
        XCTAssertTrue(content.contains("## scene 3: passes\n"), "成功した scene の見出しには印を付けない\n" + content)
    }

    // MARK: - screenshot() の埋め込み(該当ステップの直後)

    func testWriteEmbedsStepScreenshotImmediatelyAfterItsStep() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        let imageData = Data([0x01, 0x02, 0x03])
        scene.steps = [
            DSLStepRecord(index: 1, section: "action", description: "tap \"#a\"", status: .passed,
                         file: "", line: 0),
            DSLStepRecord(index: 2, section: "action", description: "screenshot \"before-tap.png\"",
                         status: .passed, file: "", line: 0,
                         screenshotData: imageData, screenshotLabel: "before-tap.png"),
            DSLStepRecord(index: 3, section: "action", description: "tap \"#b\"", status: .passed,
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

    private func reportForBlankEvidence(underSystemAlert: Bool, fromAppWindowOnly: Bool = false) throws -> String {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
                                        app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [DSLStepRecord(index: 1, section: nil, description: "exist \"#a\"",
                                     status: .failed("element not found"), file: "", line: 0)]
        scene.failureScreenshot = Data([0x01])
        scene.evidenceBlank = true
        scene.failureUnderSystemAlert = underSystemAlert
        scene.evidenceFromAppWindowOnly = fromAppWindowOnly
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try ScenarioReportWriter.write(record: record, to: dir)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// アプリ自身の window の描き直しの白は凍結と書かない(FrozenFrameJudgement と同じ判定)
    func testBlankRedrawOfTheAppWindowIsNotCalledFrozen() throws {
        let content = try reportForBlankEvidence(underSystemAlert: false, fromAppWindowOnly: true)
        XCTAssertFalse(content.contains("frozen device display"), content)
        XCTAssertTrue(content.contains("redraw of the app's own window"), content)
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
        let record = described(["tap \"ログイン\""])
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(
            record: record, to: dir,
            notices: [ReportNotice(english: "emulator-5560: the screen was off or locked when this scenario failed",
                                   japanese: "emulator-5560: 画面が消えていた")])
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(content.contains("> ⚠️ emulator-5560: 画面が消えていた"), "説明が日本語なので日本語の注記: \(content)")
    }

    /// 既存の呼び手(notices 省略)は挙動が変わらないこと
    func testWriteWithoutNoticesOmitsTheBlockquote() throws {
        let record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
                                        app: "com.example.app", platform: "ios")
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try ScenarioReportWriter.write(record: record, to: dir)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertFalse(content.contains("⚠️"), content)
    }

    // MARK: - inconclusive ステップの表示

    func testWriteMarksInconclusiveStepsWithQuestionIconAndReason() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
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
        let own = try markdown(["PopupWindow:a7ce221 " + OwnDialogWindows.marker])
        XCTAssertTrue(own.contains("the app's own dialog or popup window"), own)
        XCTAssertFalse(own.contains("owned by other processes"), own)
        let mixed = try markdown(["PopupWindow:a7ce221 " + OwnDialogWindows.marker, "NotificationShade"])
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
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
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

    /// 絵が撮れなかった失敗は、画像を置かず、撮れなかった理由をレポートと証跡に残す
    func testFailureWithoutAScreenshotSaysWhy() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample", app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [DSLStepRecord(index: 1, section: "action", description: "tap \"#a\"",
                                     status: .failed("element not found"), file: "", line: 0)]
        scene.failureScreenshotMissing = "empty screenshot (0 bytes)"
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try ScenarioReportWriter.write(record: record, to: dir)
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("empty screenshot (0 bytes)"))
        let written = try XCTUnwrap(FailureEvidence.read(forReport: url)?.scenes.first)
        XCTAssertNil(written.screenshotFile)
        XCTAssertEqual(written.screenshotMissing, "empty screenshot (0 bytes)")
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasSuffix(".png") })
    }

    /// 証跡の無い(通った)レポートには置かない
    func testPassingReportWritesNoEvidence() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample",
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
        let step = DSLStepRecord(index: 1, section: "action", description: "tap", status: .passed,
                                 file: "", line: 0, durationMs: 830)
        XCTAssertEqual(ScenarioReportWriter.line(for: step, language: .english), "- tap\n", "所要時間(durationMs)と番号は出さない")
    }

    /// ブロックの入れ子(depth)は Markdown の入れ子の箇条書き(1段2字)。失敗の理由の行も同じだけ下げる
    func testDepthNestsTheListItem() {
        let passed = DSLStepRecord(index: 1, section: "action", description: "tap", comment: "中", depth: 2,
                                   status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: passed, language: .english), "    - 中\n")
        let failed = DSLStepRecord(index: 2, section: "action", description: "tap", depth: 1,
                                   status: .failed("r"), file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed, language: .english), "  - tap ❌\n    - r\n")
    }

    /// 利用者が書いたコメントは Markdown の書式・HTML にならず文字どおりに出る。id の `_` は外さない
    func testCommentIsWrittenLiterallyInMarkdown() {
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("<input> を *確かめる* [x]"), "\\<input\\> を \\*確かめる\\* \\[x\\]")
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("# 見出しではない"), "\\# 見出しではない")
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("- 箇条書きではない"), "\\- 箇条書きではない")
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("1. 番号ではない"), "1\\. 番号ではない")
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("  - 頭の空白"), "\\- 頭の空白")
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("ログインする\n# 見出しではない"), "ログインする # 見出しではない", "改行で項目の外へ出ない(行の途中の # は見出しにならない)")
        XCTAssertEqual(ScenarioReportWriter.markdownLiteral("tap \"#btn_save\""), "tap \"#btn_save\"")
        let step = DSLStepRecord(index: 1, section: "action", description: "tap", comment: "<b>太字</b>", status: .passed,
                                 file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: step, language: .english), "- \\<b\\>太字\\</b\\>\n")
    }

    /// 出すか畳むかは記録の continuesLine だけで決まる(DR-281)。いちばん外の procedure の締めは記録の側が続きにしない = 名前の1行、
    /// まとまりの中の締めは続き = 畳む。レポートが名前や procedure の内外で畳み直さない
    func testProcedureClosingFollowsTheRecordedFold() {
        let closing = DSLStepRecord(index: 2, section: "action", description: "procedure \"手順\"", comment: "手順", continuesLine: false,
                                    status: .passed, file: "", line: 0, command: "procedure")
        XCTAssertEqual(ScenarioReportWriter.line(for: closing, language: .english), "- 手順\n")
        let nested = DSLStepRecord(index: 3, section: "action", description: "[G] procedure \"手順\"", comment: "G", continuesLine: true,
                                   status: .passed, file: "", line: 0, command: "procedure")
        XCTAssertEqual(ScenarioReportWriter.line(for: nested, language: .english), "")
    }

    /// procedure の前の説明だけの行(describeCommand。記録の時は procedure の中)も、記録が出す行ならレポートに出る
    func testDescriptionRowBeforeProcedureIsWritten() throws {
        var record = ScenarioRecordData(id: "Sample.testCase", title: "Sample", app: "com.example.app", platform: "ios")
        var scene = SceneRecordData(number: 1, title: "s")
        scene.steps = [
            DSLStepRecord(index: 1, section: "action", description: "describeCommand \"説明\"", comment: "説明",
                          status: .passed, file: "", line: 0, command: "describeCommand"),
            DSLStepRecord(index: 2, section: "action", description: "[手順] tap \"#a\"", comment: "手順", continuesLine: true,
                          status: .passed, file: "", line: 0, command: "tap"),
            DSLStepRecord(index: 3, section: "action", description: "procedure \"手順\"", comment: "手順",
                          status: .passed, file: "", line: 0, command: "procedure"),
        ]
        record.scenes = [scene]
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let markdown = try String(contentsOf: ScenarioReportWriter.write(record: record, to: dir), encoding: .utf8)
        XCTAssertTrue(markdown.contains("### action\n- 説明\n- 手順\n"), markdown)
    }

    /// 節の先頭のループ(記録の段 1 が続く)は、各周が同じ段に並ぶ(2周目以降を1周目の子にしない)
    func testLoopRoundsAtTheStartOfASectionShareOneDepth() {
        var depths = DisplayDepthStack()
        var shown: [Int] = []
        for _ in 0..<3 { shown.append(depths.shown(for: 1)); depths.record(1, failed: false) }
        XCTAssertEqual(shown, [0, 0, 0])
        XCTAssertEqual(depths.shown(for: 2), 1, "最後の周の中の深い行は、その周の1段下(前の周を親に数えない)")
        // 前に段 0 の行があれば、ループの各周はその子で揃う
        depths = DisplayDepthStack(); depths.record(0, failed: false)
        shown = []
        for _ in 0..<3 { shown.append(depths.shown(for: 1)); depths.record(1, failed: false) }
        XCTAssertEqual(shown, [1, 1, 1])
        // 失敗の行の下は理由の子 = 次の深い項目を失敗の行と同じ段に置く
        depths = DisplayDepthStack(); depths.record(0, failed: true)
        XCTAssertEqual(depths.shown(for: 1), 0)
    }

    /// 複数行の失敗の理由は行ごとの子の項目(各行もエスケープ)
    func testMultiLineFailureReasonBecomesSubItems() {
        let failed = DSLStepRecord(index: 1, section: "action", description: "tap", status: .failed("not found\n- <cand>"), file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed, language: .english), "- tap ❌\n  - not found\n  - \\- \\<cand\\>\n")
    }

    /// 入れ子の箇条書きは直前の項目より1段深くまで(自分の行を持たない if / for が重なって段が飛んでも、コードの段に化けない)
    func testNestedDepthIsCappedAtOneDeeperThanThePreviousItem() {
        var depths = DisplayDepthStack()
        XCTAssertEqual(depths.shown(for: 2), 0, "見出しの直後は段 0")
        depths.record(0, failed: false)
        XCTAssertEqual(depths.shown(for: 3), 1)
        depths.record(3, failed: false)
        XCTAssertEqual(depths.shown(for: 1), 1, "浅くなるのはそのまま")
        let step = DSLStepRecord(index: 1, section: "action", description: "tap", comment: "中", depth: 2, status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: step, language: .english), "    - 中\n", "記録の段をそのまま出す(詰めるのは記録の側)")
    }

    /// ブロックの中(字下げした入れ子の項目)の計測ステップにも、後から最初のフレームを足せる
    func testReportPatchFindsAnIndentedStepLine() {
        let response = measured(firstFrameMs: 54, readyMs: 72)
        var readyOnly = response
        readyOnly.firstFrameMs = nil
        readyOnly.firstFrameMissing = nil
        func line(_ r: ResponseMeasurementRecord) -> String {
            ScenarioReportWriter.line(for: DSLStepRecord(index: 3, section: "action", description: "tap \"#x\"", depth: 1, status: .passed,
                                                         file: "", line: 0, durationMs: 1100, response: r), language: .english)
        }
        XCTAssertEqual(ResponseReportPatch.insertingFirstFrame(markdown: "# t\n" + line(readyOnly), stepIndex: 3, response: response),
                       "# t\n" + line(response))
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
                    index: 3, section: "action", description: "tap \"#x\"", status: .passed, file: "", line: 0,
                    durationMs: 1100, response: r), language: .english)
            }
            XCTAssertEqual(ResponseReportPatch.insertingFirstFrame(
                markdown: "# t\n" + line(readyOnly), stepIndex: 3, response: response),
                           "# t\n" + line(response))
        }
    }

    func testLineAppendsResponseAfterDuration() {
        let step = DSLStepRecord(index: 2, section: "action", description: "tap", status: .passed,
                                 file: "", line: 0, durationMs: 830,
                                 response: measured(firstFrameMs: 54, readyMs: 72))
        XCTAssertEqual(ScenarioReportWriter.line(for: step, language: .english),
                       "- tap · first frame 54 ms · ready 72 ms <!-- step 2 -->\n")
    }

    /// レポートは利用者が読む文書 = ソースコメントがあればそれだけ(コマンドは結果 JSON に残る)。失敗の行は位置も出る
    func testLineShowsTheSourceCommentInsteadOfTheCommand() {
        let passed = DSLStepRecord(index: 5, section: "expectation", description: ##"exist "#screen_home""##,
                                   comment: "ホーム画面が表示されていること", status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: passed, language: .english), "- ホーム画面が表示されていること ✅\n")
        let failed = DSLStepRecord(index: 7, section: nil, description: ##"exist "#btn_add_to_cart""##,
                                   comment: "カートに追加ボタンが表示されていること", status: .failed("not found"),
                                   file: "scenarios/A.swift", line: 28)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed, language: .english),
                       "- カートに追加ボタンが表示されていること (A.swift:28) ❌\n  - not found\n")
    }

    /// 成功の ✅ は expectation の行だけ(実行ログと同じ規則 = StepLogLayout.marksPassedStep)。失敗・スキップの印は節を問わず残す
    func testPassedMarkOnlyOnExpectationSteps() {
        func step(_ section: String?, _ status: StepResult.Status) -> String {
            ScenarioReportWriter.line(for: DSLStepRecord(index: 1, section: section, description: "d", status: status,
                                                         file: "", line: 0), language: .english)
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
        XCTAssertEqual(ScenarioReportWriter.line(for: folded, language: .english), "")
        let failed = DSLStepRecord(index: 4, section: nil, description: "textIs", comment: "c", continuesLine: true,
                                   status: .failed("boom"), file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed, language: .english), "- c ❌\n  - boom\n")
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

extension ScenarioReportWriterTests {
    /// 注記(DR-283)は行の下の子の項目。失敗なら理由の子の項目の後。畳まれる行は注記を持たない = 出さない。説明には連結しない
    func testANoteIsAChildItemUnderTheStepLine() {
        let noted = DSLStepRecord(index: 1, section: "action", description: "tap", comment: "押す", depth: 1, note: "fell back to XCUITest",
                                  status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: noted, language: .english), "  - 押す\n    - ⚠️ fell back to XCUITest\n")
        let failed = DSLStepRecord(index: 2, section: "action", description: "tap", note: "n*", status: .failed("boom"), file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: failed, language: .english), "- tap ❌\n  - boom\n  - ⚠️ n\\*\n")
        let folded = DSLStepRecord(index: 3, section: "action", description: "x", continuesLine: true, note: "n", status: .passed, file: "", line: 0)
        XCTAssertEqual(ScenarioReportWriter.line(for: folded, language: .english), "")
    }
}

/// 打ち切りの回(飛ばした scene の本体)の言語は、最後まで回った回(`ReportLanguage.of` = ステップのコメントとラベル)と同じ材料で決める
final class SkippedBodyLanguageMaterialTests: XCTestCase {
    private func languageAfterAbort(source: String) throws -> ReportLanguage {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ft-skipped-lang-\(UUID().uuidString).swift")
        try source.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-skipped-lang-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = [FTDescribeCommands(file: url.path, byLine: [:], functionSpans: [1: 6])]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario {
            scene(1, "first") {
                action {
                    core.recordStep(description: "tap", status: .passed, file: url.path, line: 4, command: "tap")
                    core.scenarioCallSite = (url.path, 2)  // scenario { } はこのテストのファイルから呼ぶ = 材料の範囲を一時ファイルのシナリオの関数へ向ける
                    core.scenarioAborted = true
                }
            }
            scene(2, "second") { }
        }
        return ReportLanguage.of(core.finalRecord)
    }

    /// scene の題だけが日本語のシナリオは英語(最後まで回った回も英語)
    func testASceneTitleAloneDoesNotMakeAnAbortedRunJapanese() throws {
        let source = "func s() {\n    scene(1, \"日本語の題\") {\n        action {\n            tap(\"OK\")\n        }\n    }\n}\n"
        XCTAssertEqual(try languageAfterAbort(source: source), .english)
    }

    /// 範囲は `scenario { }` を呼んだ関数(@Test の関数)。最後のステップが別の関数(手順・beforeEach)にあっても、シナリオの本体のラベルを見る
    func testTheMaterialIsTheScenarioFunctionNotTheFunctionOfTheLastStep() throws {
        let source = "func helper() {\n    tap(\"OK\")\n}\nfunc s() {\n    scenario {\n        tap(\"設定\")\n    }\n}\n"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ft-skipped-lang-\(UUID().uuidString).swift")
        try source.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-skipped-lang-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = [FTDescribeCommands(file: url.path, byLine: [:], functionSpans: [1: 3, 4: 8])]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "first") { action {
            core.recordStep(description: "tap", status: .passed, file: url.path, line: 2, command: "tap")  // 最後のステップは手順の中
        } } }
        core.scenarioCallSite = nil
        XCTAssertFalse(core.scenarioSourceHasJapanese(), "呼んだ位置が無ければ最後のステップの関数(手順)を見る")
        core.scenarioCallSite = (url.path, 5)
        XCTAssertTrue(core.scenarioSourceHasJapanese(), "シナリオの関数のラベルを見る")
    }

    /// 陽性対照: DSL 呼び出しの文字列引数(ラベル)が日本語なら日本語
    func testAJapaneseLabelInTheSkippedBodyMakesItJapanese() throws {
        let source = "func s() {\n    scene(1, \"title\") {\n        action {\n            tap(\"設定\")\n        }\n    }\n}\n"
        XCTAssertEqual(try languageAfterAbort(source: source), .japanese)
    }
}
