import XCTest
@testable import FTCore

/// アプリプロファイルの ios セクションの `stableBeforeTouchSeconds`(読み・検査・RunTunables までの写像)
final class AppProfileStableBeforeTouchTests: XCTestCase {
    private var tempDir: URL!
    private var project: TestProject!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("FTCoreTests-\(UUID().uuidString)")
        project = TestProject(name: "SampleApp", rootURL: tempDir.appendingPathComponent("TestProjects/SampleApp"))
        for dir in [project.appsDir, project.runsDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tempDir) }

    private func resolve(iosSection: String) throws -> ResolvedProfile {
        try Data("""
        { "ios": { "app": "com.example.a" \(iosSection) } }
        """.utf8).write(to: project.appsDir.appendingPathComponent("a.json"))
        try Data("""
        { "app": "a", "devices": [ { "platform": "ios", "machine": "local", "name": "d", "osVersion": "iOS 27.0" } ] }
        """.utf8).write(to: project.runsDir.appendingPathComponent("r.json"))
        return try ProfileResolver.resolve(project: project, runName: "r")
    }

    func testDecodesAndIsAKnownKey() throws {
        let profile = try JSONDecoder().decode(AppProfile.self, from: Data(#"{"ios":{"stableBeforeTouchSeconds":0.8}}"#.utf8))
        XCTAssertEqual(profile.ios?.stableBeforeTouchSeconds, 0.8)
        XCTAssertTrue(AppProfileSection.knownKeys.contains("stableBeforeTouchSeconds"))
        let warnings = ProfileResolver.validate(kind: .app, data: Data(#"{"ios":{"app":"x","stableBeforeTouchSeconds":0.8}}"#.utf8),
                                                context: "x").warnings
        XCTAssertTrue(warnings.isEmpty, "\(warnings)")
    }

    func testValidateRejectsOutOfRange() {
        for bad in ["0", "-1", "2.5"] {
            let errors = ProfileResolver.validate(kind: .app, data: Data(#"{"ios":{"stableBeforeTouchSeconds":\#(bad)}}"#.utf8),
                                                  context: "x").errors
            XCTAssertEqual(errors.count, 1, "\(bad): \(errors)")
        }
    }

    func testAndroidSectionWarnsAndIsIgnored() throws {
        let warnings = ProfileResolver.validate(kind: .app, data: Data(#"{"android":{"stableBeforeTouchSeconds":0.8}}"#.utf8),
                                                context: "x").warnings
        XCTAssertEqual(warnings.count, 1, "\(warnings)")
        XCTAssertTrue(warnings[0].contains("ios section only"), warnings[0])
    }

    func testResolveRejectsOutOfRange() throws {
        XCTAssertThrowsError(try resolve(iosSection: #", "stableBeforeTouchSeconds": 3"#)) {
            XCTAssertTrue($0.localizedDescription.contains("stableBeforeTouchSeconds"), $0.localizedDescription)
        }
    }

    func testResolvedValueReachesRunTunablesAndDefaultsWhenOmitted() throws {
        let set = try resolve(iosSection: #", "stableBeforeTouchSeconds": 1.2"#)
        XCTAssertEqual(set.stableBeforeTouchSeconds, 1.2)
        XCTAssertEqual(ScenarioExecutionSettings(set).tunables.stableBeforeTouchSeconds, 1.2)
        let omitted = try resolve(iosSection: "")
        XCTAssertEqual(ScenarioExecutionSettings(omitted).tunables.stableBeforeTouchSeconds, 0.65)
    }

    /// 子プロセスへ `--tunables` の JSON で運ぶ。欄は必須(読み替えを置かない)ので往復で値が残る
    func testTunablesRoundTripCarriesTheValue() throws {
        var t = RunTunables()
        t.stableBeforeTouchSeconds = 1.1
        let back = try JSONDecoder().decode(RunTunables.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back.stableBeforeTouchSeconds, 1.1)
    }
}
