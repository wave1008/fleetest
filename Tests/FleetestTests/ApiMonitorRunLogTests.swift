// 他人・CLI・リモートの run のログを実行ログビューへ流す読み手(RunLogTailer / monitorRunLog)の検証。
// 守るもの: ①先頭から読む ②追記ぶんだけ読む ③行の途中で切れたら持ち越す ④rename 後も同じ fd で読める
// ⑤参照が消え、読み切ってから閉じる ⑥整形は ScenarioLogFormatter 経由・stderr/text は素通し
// ⑦**件数で打ち切らない** ⑧台帳が指す任意のファイルは開かない。ファイルは一時ディレクトリ(共有資源ではない)

import XCTest
import FTCore
@testable import fleetest

final class ApiMonitorRunLogTests: XCTestCase {

    private var root: URL!
    private var eventsDir: URL!

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ApiMonitorRunLogTests-\(UUID().uuidString)", isDirectory: true)
        eventsDir = root.appendingPathComponent("events", isDirectory: true)
        try? FileManager.default.createDirectory(at: eventsDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func newLogPath() -> String {
        eventsDir.appendingPathComponent(".inflight-\(UUID().uuidString).ndjson").path
    }

    private func append(_ text: String, to path: String) throws {
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private func record(pid: Int32 = 100, owner: String? = "host:1", eventLog: String?,
                        laneName: String = "iPhone 17-01", platform: String? = "ios",
                        lanes extra: [RunProgressLane] = []) -> RunProgressRecord {
        let lane = RunProgressLane(key: "K", name: laneName, platform: platform, scenario: eventLog == nil ? nil : "S",
                                   scenarioStartedAt: nil, expectedSeconds: nil, eventLog: eventLog)
        return RunProgressRecord(pid: pid, runID: "r1", runGroup: nil, issuer: nil, project: "p", profile: nil,
                                 startedAt: "2026-09-20T10:00:00Z", total: 1, done: 0, failed: 0, actions: 0,
                                 requeued: 0, laneDropouts: 0, etaSeconds: nil, lanes: [lane] + extra,
                                 phase: "running", supply: [], videoClips: nil, owner: owner, jobID: nil)
    }

    /// 観測した表(record の lane の key → タイルの id。iOS はプロファイルの名前とタイルの名前が同じ)
    private let observed: [String: Set<String>] = ["K": ["ios:iPhone 17-01"], "K2": ["ios:iPhone 17-02"]]

    private func stdoutLine(_ eventJSON: String) -> String {
        #"{"t":"2026-09-20T10:00:00.000Z","stream":"stdout","event":\#(eventJSON)}"# + "\n"
    }

    private func textLine(stream: String, _ text: String) -> String {
        #"{"t":"2026-09-20T10:00:00.000Z","stream":"\#(stream)","text":"\#(text)"}"# + "\n"
    }

    // MARK: - pure

    func testSplitCarriesAPartialLineAndCompletesItNextTime() {
        let first = RunLogTailer.split(carry: Data(), chunk: Data("aaa\nbb".utf8))
        XCTAssertEqual(first.complete.map { String(decoding: $0, as: UTF8.self) }, ["aaa"])
        XCTAssertEqual(String(decoding: first.carry, as: UTF8.self), "bb")
        let second = RunLogTailer.split(carry: first.carry, chunk: Data("b\ncc\n".utf8))
        XCTAssertEqual(second.complete.map { String(decoding: $0, as: UTF8.self) }, ["bbb", "cc"])
        XCTAssertTrue(second.carry.isEmpty)
    }

    func testDisplayLinesFormatsEventsThroughScenarioLogFormatter() {
        let raw = #"{"t":"x","stream":"stdout","event":{"kind":"scenarioStarted","scenario":"05_検索","title":"検索"}}"#
        var expected = ScenarioEvent(kind: "scenarioStarted")
        expected.scenario = "05_検索"
        expected.title = "検索"
        XCTAssertEqual(RunLogTailer.displayLines(rawLine: raw), ScenarioLogFormatter.lines(for: expected, showsComments: true))
        XCTAssertEqual(RunLogTailer.displayLines(rawLine: raw), ["▶ running test", "scenario 05_検索: 検索"])
    }

    func testDisplayLinesPassesStderrAndTextThroughVerbatim() {
        XCTAssertEqual(RunLogTailer.displayLines(
            rawLine: #"{"t":"x","stream":"stderr","text":"boom: failed"}"#), ["boom: failed"])
        XCTAssertEqual(RunLogTailer.displayLines(
            rawLine: #"{"t":"x","stream":"stdout","text":"plain child output"}"#), ["plain child output"])
        XCTAssertEqual(RunLogTailer.displayLines(rawLine: "not json at all"), ["not json at all"],
                       "読めない行は原文を出す(黙って捨てない)")
    }

    func testReferencesBuildDeviceIDAndInferPlatformOnlyWhenUnambiguous() {
        let path = "/tmp/x/events/.inflight-A.ndjson"
        let named = RunLogTailer.references(records: [record(eventLog: path)])
        XCTAssertEqual(named[path], RunLogTailer.Meta(device: "ios:iPhone 17-01", key: "K", runID: "r1", project: "p", pid: 100, owner: "host:1"))
        let sibling = RunProgressLane(key: "K2", name: "iPhone 17-02", platform: "ios", scenario: nil,
                                      scenarioStartedAt: nil, expectedSeconds: nil)
        XCTAssertEqual(RunLogTailer.references(records: [record(eventLog: path, platform: nil, lanes: [sibling])])[path]?.device,
                       "ios:iPhone 17-01", "他の lane の platform が1種類ならそれで推せる")
        XCTAssertNil(RunLogTailer.references(records: [record(eventLog: path, platform: nil)])[path],
                     "推せないときは出さない")
    }

    /// 観測した周期の表だけ渡す。hold・一時停止で観測を飛ばした周期は nil(古い表で、使い回された Android の serial を引かない)
    func testRunLogRoutingPassesOnlyAFreshObservation() {
        XCTAssertNil(ApiMonitorCommand.runLogRouting(observed: nil, lastCycleSkippedObservation: false), "最初の観測を待つ")
        XCTAssertEqual(ApiMonitorCommand.runLogRouting(observed: ["K": ["android:A"]], lastCycleSkippedObservation: false),
                       ["K": ["android:A"]])
        XCTAssertNil(ApiMonitorCommand.runLogRouting(observed: ["K": ["android:A"]], lastCycleSkippedObservation: true),
                     "観測を飛ばした周期は古い表を使わない")
    }

    private let tile = "android:Pixel_10_Pro_Android_17_-03"
    private func androidRecord(_ path: String?) -> RunProgressRecord {
        record(eventLog: path, laneName: "Pixel 10 Pro(Android 17)-03", platform: "android")
    }

    /// 宛先はタイルの id(lane.key = udid / serial で引く)。プロファイルの表示名とタイルの名前は Android でずれる
    /// (表示名「Pixel 10 Pro(Android 17)-03」/ タイル = AVD 名「Pixel_10_Pro_Android_17_-03」)ので、名前で作ると
    /// 行がタイルの無いレーンへ出て、どのデバイスを選んでも見えなかった
    func testRunningLogIsRoutedToTheTileFoundByLaneKey() throws {
        let path = newLogPath()
        try append(textLine(stream: "stdout", "one"), to: path)
        let tailer = RunLogTailer()
        XCTAssertEqual(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: ["K": [tile]]).map(\.device), [tile])
        XCTAssertEqual(RunLogTailer.references(records: [androidRecord(path)])[path]?.device,
                       "android:Pixel 10 Pro(Android 17)-03", "台帳から作るのは名前の宛先(タイルは poll が key で引く)")
    }

    /// 宛先の決まっていないログは、台帳が指している間は表で key を引けるまで待つ(観測の無い周期・観測から一時的に外れた台)。
    /// 開くのは待たない = 待っている間に書かれた行も失わない
    func testRunningLogWaitsForItsTileWithoutLosingLines() throws {
        let path = newLogPath()
        try append(textLine(stream: "stdout", "early"), to: path)
        let tailer = RunLogTailer()
        XCTAssertTrue(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: nil).isEmpty, "観測の無い周期は待つ")
        XCTAssertEqual(tailer.trackedPaths, [path], "待つ間も開いておく")
        XCTAssertTrue(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: [:]).isEmpty, "観測から外れた台も待つ")
        try append(textLine(stream: "stdout", "late"), to: path)
        let events = tailer.poll(records: [androidRecord(path)], deviceIDsByKey: ["K": [tile]])
        XCTAssertEqual(events.map(\.device), [tile])
        XCTAssertEqual(events.first?.lines, ["early", "late"])
    }

    /// 一度決めた宛先は変えない: 観測から外れても・観測の無い周期でも・serial が使い回された表が来ても同じタイルへ
    func testResolvedLogKeepsItsTile() throws {
        let path = newLogPath()
        let tailer = RunLogTailer()
        try append(textLine(stream: "stdout", "one"), to: path)
        XCTAssertEqual(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: ["K": [tile]]).map(\.device), [tile])
        for (index, table) in ([[:], nil, ["K": ["android:Other_AVD"]]] as [[String: Set<String>]?]).enumerated() {
            try append(textLine(stream: "stdout", "line \(index)"), to: path)
            XCTAssertEqual(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: table).map(\.device), [tile],
                           "表 \(String(describing: table)) でも変えない")
        }
    }

    /// 宛先の決まらないまま台帳が指さなくなった(シナリオが終わった)ログは、名前の宛先で読み切って閉じる。終わった後の表は
    /// 引かない(serial が別の AVD に使い回されていると別のタイルへ流す)・観測の無い周期(hold)でも溜めずに閉じる
    func testEndedUnresolvedLogDrainsToTheNameDestinationWithoutTheLaterTable() throws {
        let path = newLogPath()
        try append(textLine(stream: "stdout", "held"), to: path)
        let tailer = RunLogTailer()
        XCTAssertTrue(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: nil).isEmpty)
        let renamed = path.replacingOccurrences(of: ".inflight-", with: "done-")
        try FileManager.default.moveItem(atPath: path, toPath: renamed)
        let events = tailer.poll(records: [androidRecord(nil)], deviceIDsByKey: ["K": ["android:Other_AVD"]])
        XCTAssertEqual(events.map(\.device), ["android:Pixel 10 Pro(Android 17)-03"], "終わった後の表は引かない")
        XCTAssertEqual(events.first?.lines, ["held"], "行は失わない")
        XCTAssertTrue(tailer.poll(records: [androidRecord(nil)], deviceIDsByKey: nil).isEmpty)
        XCTAssertTrue(tailer.trackedPaths.isEmpty, "読み切ったら閉じる(hold の間も溜めない)")
    }

    /// 表は key ごとに名乗った id を全部持つ(どれにするかは RunLogTailer.destination が決める)
    func testDeviceIDsByKeyKeepsEveryClaim() {
        XCTAssertEqual(ApiMonitorCommand.deviceIDsByKey([
            (key: "emulator-5554", id: "android:X"), (key: "emulator-5554", id: "android:Y"),
            (key: "U1", id: "ios:A"), (key: "U1", id: "ios:A"),
        ]), ["emulator-5554": ["android:X", "android:Y"], "U1": ["ios:A"]])
    }

    /// 同じ serial を2つの登録が名乗る(同じ AVD を別の名前で書いた実行プロファイル)ときは、run が使った登録の名前のタイルへ
    /// シナリオの間に出す。名前のタイルが候補に無ければ決めずに待つ(run と関係の無い登録のタイルへ出さない)
    func testSharedKeyIsRoutedToTheTileOfTheRegistrationTheRunUsed() throws {
        let nameTile = "android:Pixel 10 Pro(Android 17)-03"
        XCTAssertEqual(RunLogTailer.destination(claimedBy: [tile], nameDestination: nameTile), tile, "1つならそれ")
        XCTAssertEqual(RunLogTailer.destination(claimedBy: [tile, nameTile], nameDestination: nameTile), nameTile)
        XCTAssertNil(RunLogTailer.destination(claimedBy: [tile, "android:Another"], nameDestination: nameTile))

        let path = newLogPath()
        try append(textLine(stream: "stdout", "one"), to: path)
        let tailer = RunLogTailer()
        XCTAssertTrue(tailer.poll(records: [androidRecord(path)], deviceIDsByKey: ["K": [tile, "android:Another"]]).isEmpty,
                      "名前のタイルが候補に無ければ待つ")
        let events = tailer.poll(records: [androidRecord(path)], deviceIDsByKey: ["K": [tile, nameTile]])
        XCTAssertEqual(events.map(\.device), [nameTile], "シナリオの間に出す(終わるのを待たない)")
        XCTAssertEqual(events.first?.lines, ["one"])
    }

    func testOnlyInflightEventLogPathsAreOpenable() {
        XCTAssertTrue(RunLogTailer.isEventLogPath("/r/events/.inflight-A.ndjson"))
        XCTAssertFalse(RunLogTailer.isEventLogPath("/etc/passwd"))
        XCTAssertFalse(RunLogTailer.isEventLogPath("/r/events/scenario.ndjson"))
        XCTAssertFalse(RunLogTailer.isEventLogPath("/r/other/.inflight-A.ndjson"))
        XCTAssertFalse(RunLogTailer.isEventLogPath("events/.inflight-A.ndjson"))
    }

    // MARK: - tail

    func testReadsFromTheStartThenOnlyWhatWasAppended() throws {
        let path = newLogPath()
        try append(textLine(stream: "stderr", "one"), to: path)
        let tailer = RunLogTailer()
        let rec = record(eventLog: path)
        let first = tailer.poll(records: [rec], deviceIDsByKey: observed)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].lines, ["one"], "後から開いても先頭から出す")
        XCTAssertEqual(first[0].device, "ios:iPhone 17-01")
        XCTAssertEqual(first[0].pid, 100)
        XCTAssertEqual(first[0].owner, "host:1")
        XCTAssertNil(first[0].machine)
        XCTAssertTrue(tailer.poll(records: [rec], deviceIDsByKey: observed).isEmpty, "増えていなければ何も出さない")
        try append(textLine(stream: "stderr", "two"), to: path)
        XCTAssertEqual(tailer.poll(records: [rec], deviceIDsByKey: observed).first?.lines, ["two"], "追記ぶんだけ")
    }

    func testPartialLineIsCarriedToTheNextPoll() throws {
        let path = newLogPath()
        let full = textLine(stream: "stderr", "split me")
        let cut = full.index(full.startIndex, offsetBy: 20)
        try append(String(full[..<cut]), to: path)
        let tailer = RunLogTailer()
        let rec = record(eventLog: path)
        XCTAssertTrue(tailer.poll(records: [rec], deviceIDsByKey: observed).isEmpty)
        try append(String(full[cut...]), to: path)
        XCTAssertEqual(tailer.poll(records: [rec], deviceIDsByKey: observed).first?.lines, ["split me"])
    }

    func testKeepsReadingAfterTheInflightFileIsRenamed() throws {
        let path = newLogPath()
        try append(textLine(stream: "stderr", "before"), to: path)
        let tailer = RunLogTailer()
        let rec = record(eventLog: path)
        XCTAssertEqual(tailer.poll(records: [rec], deviceIDsByKey: observed).first?.lines, ["before"])
        try FileManager.default.moveItem(atPath: path, toPath: eventsDir.appendingPathComponent("final.ndjson").path)
        // rename 後に書き手が書く(finish は fd を閉じた後に rename するので実際は無いが、同じ inode を読めることの確認)
        try append(textLine(stream: "stderr", "after"), to: eventsDir.appendingPathComponent("final.ndjson").path)
        XCTAssertEqual(tailer.poll(records: [rec], deviceIDsByKey: observed).first?.lines, ["after"])
    }

    func testDrainsThenClosesOnlyAfterTheReferenceIsGone() throws {
        let path = newLogPath()
        try append(textLine(stream: "stderr", "last"), to: path)
        let tailer = RunLogTailer()
        _ = tailer.poll(records: [record(eventLog: path)], deviceIDsByKey: observed)
        XCTAssertEqual(tailer.trackedPaths, [path])
        try append(textLine(stream: "stderr", "tail end"), to: path)
        // 参照が消えた周期でも、増分があれば読み切って出す(まだ閉じない)
        let drained = tailer.poll(records: [record(eventLog: nil)], deviceIDsByKey: observed)
        XCTAssertEqual(drained.first?.lines, ["tail end"])
        XCTAssertEqual(tailer.trackedPaths, [path], "増分が0になるまで閉じない")
        XCTAssertTrue(tailer.poll(records: [record(eventLog: nil)], deviceIDsByKey: observed).isEmpty)
        XCTAssertTrue(tailer.trackedPaths.isEmpty, "参照なし + 増分0 で閉じる")
    }

    func testRecordDisappearingStillDrainsBeforeClosing() throws {
        let path = newLogPath()
        try append(textLine(stream: "stderr", "a"), to: path)
        let tailer = RunLogTailer()
        _ = tailer.poll(records: [record(eventLog: path)], deviceIDsByKey: observed)
        try append(textLine(stream: "stderr", "b"), to: path)
        XCTAssertEqual(tailer.poll(records: [], deviceIDsByKey: observed).first?.lines, ["b"])
        XCTAssertTrue(tailer.poll(records: [], deviceIDsByKey: observed).isEmpty)
        XCTAssertTrue(tailer.trackedPaths.isEmpty)
    }

    func testFormatsEventsAndEmitsAllLinesWithoutTruncation() throws {
        let path = newLogPath()
        var body = stdoutLine(#"{"kind":"scenarioStarted","scenario":"S","title":"T"}"#)
        let count = 5_000
        for index in 1...count {
            body += stdoutLine(#"{"kind":"step","index":\#(index),"section":"action","description":"tap","status":"passed"}"#)
        }
        body += textLine(stream: "stderr", "warn")
        try append(body, to: path)
        let events = RunLogTailer().poll(records: [record(eventLog: path)], deviceIDsByKey: observed)
        XCTAssertEqual(events.count, 1, "lane ごと・周期ごとに1件")
        XCTAssertEqual(events[0].lines.count, 2 + count + 1, "件数で打ち切らない・間引かない")
        XCTAssertEqual(Array(events[0].lines.prefix(2)), ["▶ running test", "scenario S: T"])
        XCTAssertEqual(events[0].lines[2], "      tap")
        XCTAssertEqual(events[0].lines.last, "warn")
    }

    /// 拡張の「レポートを開く」が CLI の run でも開けるように、シナリオの終わりのレポートを構造で運ぶ(行の文字列から拾わせない)
    func testCarriesTheReportPathOfTheLastFinishedScenarioInTheIncrement() throws {
        let path = newLogPath()
        try append(stdoutLine(#"{"kind":"scenarioStarted","scenario":"S","title":"T"}"#)
                   + stdoutLine(#"{"kind":"step","index":1,"description":"tap","status":"passed"}"#), to: path)
        let tailer = RunLogTailer()
        let first = tailer.poll(records: [record(eventLog: path)], deviceIDsByKey: observed)
        XCTAssertNil(first.first?.reportPath, "終わりが無い増分は載せない")
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(first[0])) as? [String: Any])
        XCTAssertNil(encoded["reportPath"], "無いときは欄ごと省く")

        try append(stdoutLine(#"{"kind":"scenarioFinished","scenario":"S","passed":true,"reportPath":"/r/a.md"}"#)
                   + stdoutLine(#"{"kind":"scenarioStarted","scenario":"S2","title":"T2"}"#)
                   + stdoutLine(#"{"kind":"scenarioFinished","scenario":"S2","passed":false,"reportPath":"/r/b.md"}"#)
                   + textLine(stream: "stderr", "after"), to: path)
        let second = tailer.poll(records: [record(eventLog: path)], deviceIDsByKey: observed)
        XCTAssertEqual(second.first?.reportPath, "/r/b.md", "増分の中で最後に終わったシナリオ")
    }

    func testCarriesTheSourceOfEachStepLineIndexedIntoTheEventLines() throws {
        let path = newLogPath()
        try append(stdoutLine(#"{"kind":"scenarioStarted","scenario":"S","title":"T"}"#)
                   + stdoutLine(#"{"kind":"step","section":"action","index":1,"description":"tap","status":"passed","file":"scenarios/A.swift","line":12}"#)
                   + stdoutLine(#"{"kind":"step","section":"action","index":2,"description":"tap","status":"passed"}"#)
                   + stdoutLine(#"{"kind":"step","section":"action","index":3,"description":"exist","status":"passed","file":"scenarios/A.swift","line":14}"#),
                   to: path)
        let event = try XCTUnwrap(RunLogTailer().poll(records: [record(eventLog: path)], deviceIDsByKey: observed).first)
        let sources = try XCTUnwrap(event.sources)
        XCTAssertEqual(Set(sources.map(\.line)), [12, 14], "位置の無いステップは載せない")
        for source in sources {
            XCTAssertTrue(event.lines.indices.contains(source.index), "\(source) / \(event.lines)")
        }
        XCTAssertEqual(sources.first?.file, "scenarios/A.swift")
        XCTAssertTrue(sources[0].index > 0, "見出しの行の後ろ(ステップの行)を指す: \(event.lines)")
        XCTAssertEqual(sources.map(\.index), sources.map(\.index).sorted())
        XCTAssertEqual(event.lines[sources.last!.index], event.lines.last, "最後のステップの行まで")

        let quiet = newLogPath()
        try append(textLine(stream: "stderr", "x"), to: quiet)
        let plain = try XCTUnwrap(RunLogTailer().poll(records: [record(eventLog: quiet)], deviceIDsByKey: observed).first)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        XCTAssertNil(encoded["sources"], "ステップの行が無い増分は欄ごと省く")
    }

    func testCarriesTheRunProjectAndIDForTheTestSession() throws {
        let path = newLogPath()
        try append(textLine(stream: "stderr", "x"), to: path)
        let event = try XCTUnwrap(RunLogTailer().poll(records: [record(eventLog: path)], deviceIDsByKey: observed).first)
        XCTAssertEqual(event.project, "p", "台帳の project")
        XCTAssertEqual(event.runID, "r1")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        XCTAssertEqual(object["project"] as? String, "p")
    }

    func testDoesNotOpenFilesOutsideTheEventLogShape() throws {
        let outside = root.appendingPathComponent("secret.txt").path
        try append("secret\n", to: outside)
        let tailer = RunLogTailer()
        XCTAssertTrue(tailer.poll(records: [record(eventLog: outside)], deviceIDsByKey: observed).isEmpty)
        XCTAssertTrue(tailer.trackedPaths.isEmpty)
    }

    func testTwoLanesProduceSeparateEvents() throws {
        let a = newLogPath(), b = newLogPath()
        try append(textLine(stream: "stderr", "from a"), to: a)
        try append(textLine(stream: "stderr", "from b"), to: b)
        let laneB = RunProgressLane(key: "K2", name: "iPhone 17-02", platform: "ios", scenario: "S",
                                    scenarioStartedAt: nil, expectedSeconds: nil, eventLog: b)
        let events = RunLogTailer().poll(records: [record(eventLog: a, lanes: [laneB])], deviceIDsByKey: observed)
        XCTAssertEqual(Set(events.map(\.device)), ["ios:iPhone 17-01", "ios:iPhone 17-02"])
        XCTAssertEqual(events.first { $0.device == "ios:iPhone 17-02" }?.lines, ["from b"])
    }

    func testEventEncodesWithoutMachineForLocalAndTheKind() throws {
        let event = ApiMonitorRunLogEvent(device: "ios:A", runID: nil, project: "p", pid: 1, owner: nil, lines: ["x"])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(event)) as? [String: Any])
        XCTAssertEqual(object["kind"] as? String, "monitorRunLog")
        XCTAssertNil(object["machine"], "手元は machine を省略する(monitorRuns と同じ綴り)")
        XCTAssertEqual(object["lines"] as? [String], ["x"])
    }
}
