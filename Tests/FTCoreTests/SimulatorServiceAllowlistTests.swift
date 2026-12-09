import XCTest
@testable import FTCore

final class SimulatorServiceAllowlistTests: XCTestCase {
    /// 許可表の追加は意図した変更だけにする(公開 API の窓口を足さない)ためリテラルで固定する
    func testAllowlistIsPinned() {
        XCTAssertEqual(SimulatorServiceAllowlist.labels, [
            "com.apple.newsd", "com.apple.nanotimekitcompaniond",
            "com.apple.SafariBookmarksSyncAgent", "com.apple.Maps.mapssyncd",
            "com.apple.findmy.findmylocated", "com.apple.healthcontentd", "com.apple.healthappd",
            "com.apple.fitnesscoachingd", "com.apple.fitnessintelligenced",
            "com.apple.tvremoted", "com.apple.photoanalysisd", "com.apple.geoanalyticsd",
            "com.apple.diagnosticextensionsd", "com.apple.ap.promotedcontentd", "com.apple.parsecd",
            "com.apple.parsec-fbf", "com.apple.siriinferenced", "com.apple.siriknowledged",
            "com.apple.spotlightknowledged", "com.apple.spotlightknowledged.updater", "com.apple.PosterBoard",
            "com.apple.Safari.passwordbreachd", "com.apple.icloudmailagent",
        ])
        XCTAssertEqual(SimulatorServiceAllowlist.ordered.count, SimulatorServiceAllowlist.labels.count)
        for forbidden in ["searchd", "siriactionsd", "corespeechd", "chronod", "healthd", "locationd", "maild"] {
            XCTAssertFalse(SimulatorServiceAllowlist.labels.contains { $0.hasSuffix(".\(forbidden)") }, forbidden)
        }
    }

    func testDefaultIsTheFullAllowlist() {
        XCTAssertEqual(SimulatorServiceAllowlist.defaultDisabled, SimulatorServiceAllowlist.labels)
    }

    private var tempDir: URL!
    private var project: TestProject!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SimSvc-\(UUID().uuidString)")
        project = TestProject(name: "P", rootURL: tempDir.appendingPathComponent("P"))
        for dir in [project.appsDir, project.runsDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data("""
        { "ios": { "appName": "A", "app": "com.example.a", "appPath": "builds/A.app" } }
        """.utf8).write(to: project.appsDir.appendingPathComponent("a.json"))
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tempDir) }

    private func resolve(extra: String, overrides: [String: RunProfileSetValue] = [:]) throws -> ResolvedProfile {
        try Data("""
        { "app": "a", "devices": [ { "platform": "ios", "machine": "local", "name": "d", "udid": "U" } ]\(extra) }
        """.utf8).write(to: project.runsDir.appendingPathComponent("r.json"))
        return try ProfileResolver.resolve(project: project, runName: "r", overrides: overrides)
    }

    func testAbsentKeyMeansFullAllowlist() throws {
        XCTAssertEqual(try resolve(extra: "").simulatorServices, SimulatorServiceAllowlist.labels)
        XCTAssertEqual(try resolve(extra: ", \"slimSimulator\": true").simulatorServices, SimulatorServiceAllowlist.labels)
    }

    /// false は nil(触らない)ではなく空集合 = 無効にした許可表のサービスを有効へ戻す
    func testFalseMeansEmptySetNotNil() throws {
        XCTAssertEqual(try resolve(extra: ", \"slimSimulator\": false").simulatorServices, [])
    }

    func testSetOverrideWorks() throws {
        XCTAssertEqual(try resolve(extra: "", overrides: ["slimSimulator": false]).simulatorServices, [])
    }

    func testSlimSimulatorIsProfileOnly() {
        XCTAssertTrue(RunProfileDocument.profileOnlyKeys.contains("slimSimulator"))
        XCTAssertTrue(RunProfileDocument.overridableKeys.contains("slimSimulator"))
    }
}
