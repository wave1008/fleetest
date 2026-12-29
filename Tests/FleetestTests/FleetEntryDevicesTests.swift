// `--fleet --split` が割り当てに使う台は、エントリの host の機械の台だけ(子の run と同じ絞り方)。
// 破ると: その機械に無い OS のシナリオを割り当て、子が対象外として飛ばして緑で終わる(1本も走っていないのに pass)。

import XCTest
import FTCore
@testable import fleetest

final class FleetEntryDevicesTests: XCTestCase {
    private var tempDir: URL!
    private var project: TestProject!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FleetestTests-\(UUID().uuidString)")
        project = TestProject(name: "SampleApp", rootURL: tempDir.appendingPathComponent("TestProjects/SampleApp"))
        try FileManager.default.createDirectory(at: project.runsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: project.appsDir, withIntermediateDirectories: true)
        try Data(#"{ "ios": { "appName": "A", "app": "com.example.a" }, "android": { "appName": "A", "app": "com.example.a" } }"#.utf8)
            .write(to: project.appsDir.appendingPathComponent("a.json"))
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tempDir) }

    private func writeRun(_ name: String, _ devices: String) throws {
        try Data("{ \"app\": \"a\", \"devices\": \(devices) }".utf8)
            .write(to: project.runsDir.appendingPathComponent("\(name).json"))
    }

    private func resolve(_ host: String, _ profile: String) throws -> FleetEntryDevices {
        try FleetEntryDevices.resolve(FleetRunEntry(host: host, profile: profile), project: project, overrides: [:])
    }

    private func writeMixed() throws {
        try writeRun("all", """
        [ { "platform": "ios", "machine": "local", "name": "phone" },
          { "platform": "android", "machine": "runner1", "name": "phone" } ]
        """)
    }

    /// 機械ごとに OS が違うプロファイルを両方のエントリに使う(同名の台でも機械で分ける)
    func testEachEntryCountsOnlyItsOwnMachinesDevices() throws {
        try writeMixed()
        let local = try resolve("local", "all"), remote = try resolve("runner1", "all")
        XCTAssertEqual(local.platforms, ["ios"])
        XCTAssertEqual(local.entries.map(\.platform), ["ios"])
        XCTAssertEqual(remote.platforms, ["android"])
        XCTAssertEqual(remote.entries.map(\.platform), ["android"])
    }

    /// 割り当てまで通す: iOS は local、Android は runner1 にしか行かない
    func testPlanSendsEachPlatformToTheMachineThatHasIt() throws {
        try writeMixed()
        let platforms = try ["runner1", "local"].map { try resolve($0, "all").platforms }
        let (buckets, _) = try FleetSplit.plan(
            scenarios: (1...4).flatMap { [(id: "I.S\($0)", variant: nil, platform: "ios"),
                                          (id: "A.S\($0)", variant: nil, platform: "android")] },
            durations: [], entryPlatforms: platforms, unknownDurationMs: 1)
        XCTAssertEqual(Set(buckets[0].units.map(\.id)), ["A.S1", "A.S2", "A.S3", "A.S4"])
        XCTAssertEqual(Set(buckets[1].units.map(\.id)), ["I.S1", "I.S2", "I.S3", "I.S4"])
    }

    /// machine の指定が無いプロファイルは、どの機械でも自分の台として全部使う(従来どおり)
    func testProfileWithoutMachinesKeepsEveryDevice() throws {
        try writeRun("plain", #"[ { "platform": "ios", "name": "a" }, { "platform": "android", "name": "b" } ]"#)
        let devices = try resolve("runner1", "plain")
        XCTAssertEqual(devices.platforms, ["ios", "android"])
        XCTAssertEqual(devices.entries.count, 2)
    }

    func testEntryWhoseMachineHasNoDevicesIsRefused() throws {
        try writeMixed()
        XCTAssertThrowsError(try resolve("runner2", "all")) { error in
            XCTAssertTrue(error.localizedDescription.contains("runner2"), "\(error)")
        }
    }

    /// 割り当ての段が、この絞り方と利用者の `--set` を使っている(プロファイル全体の台で数える形へ戻さない)
    func testSplitResolvesItsEntriesHereWithTheUsersOverrides() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest/FleetRunner.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("try FleetEntryDevices.resolve($0, project: project, overrides: setOverrides)"))
        XCTAssertTrue(source.contains("let entryPlatforms = entryDevices.map(\\.platforms)"))
        XCTAssertTrue(source.contains("entries: entryDevices[index].entries"))
        XCTAssertFalse(source.contains("ProfileResolver.resolve("))
    }

    // MARK: - 集計

    func testOnlyThePathNoticeIsHiddenNotTheWarnings() {
        XCTAssertTrue(FleetRunner.isJUnitPathNotice("📄 JUnit report: /Users/x/remote/junit.xml (3 testcase(s))"))
        XCTAssertFalse(FleetRunner.isJUnitPathNotice("⚠️ Failed to write the JUnit report: /tmp/a.xml (x)"))
        XCTAssertFalse(FleetRunner.isJUnitPathNotice("warning: failed to write the JUnit report: /tmp/a.xml (x)"))
    }

    func testResultCellSaysHowManyWereSkipped() {
        XCTAssertEqual(FleetRunner.splitResultCell(exitCode: 0, skipped: 0), "✅ pass")
        XCTAssertEqual(FleetRunner.splitResultCell(exitCode: 0, skipped: 3), "✅ pass (3 skipped)")
        XCTAssertEqual(FleetRunner.splitResultCell(exitCode: 1, skipped: 2), "❌ fail (exit 1) (2 skipped)")
        XCTAssertEqual(FleetRunner.splitResultCell(exitCode: 0, skipped: nil), "✅ pass (skipped count unknown)")
        XCTAssertEqual(FleetRunner.splitResultCell(exitCode: 1, skipped: nil), "❌ fail (exit 1)")
    }

    func testSkippedCountReadsTheJUnitAndTellsUnreadableFromZero() {
        let xml = """
        <testsuites><testsuite name="a" tests="3" failures="0" errors="0" skipped="2" time="1.0"/>\
        <testsuite name="b" tests="1" failures="0" errors="0" skipped="1" time="0.0"/></testsuites>
        """
        XCTAssertEqual(JUnitMerge.skippedCount(inXML: xml, host: "h"), 3)
        XCTAssertNil(JUnitMerge.skippedCount(inXML: "broken", host: "h"))
        XCTAssertNil(JUnitMerge.skippedCount(inXML: nil, host: "h"))
    }
}
