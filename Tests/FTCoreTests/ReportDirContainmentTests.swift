// 実行プロファイルの `reportDir` はサンドボックスの子が書ける場所になるので、プロジェクトの下だけを通す(DR-383)。

import XCTest
@testable import FTCore

final class ReportDirContainmentTests: XCTestCase {

    private var base: URL!
    private var project: URL { base.appendingPathComponent("TestProjects/P", isDirectory: true) }

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("ft-reportdir-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: project.appendingPathComponent("reports"), withIntermediateDirectories: true)
        try fm.createDirectory(at: base.appendingPathComponent("outside"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: project.appendingPathComponent("escape"),
                                  withDestinationURL: base.appendingPathComponent("outside"))
        try fm.createSymbolicLink(at: project.appendingPathComponent("dangling"),
                                  withDestinationURL: base.appendingPathComponent("not-yet"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: base) }

    private func inside(_ raw: String, workspace: URL? = nil) -> Bool {
        ProfileResolver.isReportDirInsideProject(raw, projectRoot: project, workspaceRoot: workspace)
    }

    func testPathsInsideTheProjectAreAccepted() {
        for raw in ["reports", "out/nightly", "reports/../out", project.appendingPathComponent("abs").path] {
            XCTAssertTrue(inside(raw), raw)
        }
    }

    func testPathsLeadingOutsideAreRefused() {
        for raw in ["..", "../Q/reports", "reports/../../x", "/tmp/reports", "~/Library/LaunchAgents", ".",
                    project.path, project.path + "/reports/../../Q", "escape", "escape/sub", "dangling",
                    "dangling/sub", ".git/hooks", "sub/.GIT"] {
            XCTAssertFalse(inside(raw), raw)
        }
    }

    func testProjectFoldersWithAnotherMeaningAreRefused() throws {
        let fm = FileManager.default
        for name in ["profiles/runs", "scenarios"] {
            try fm.createDirectory(at: project.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try fm.createSymbolicLink(at: project.appendingPathComponent("alias"),
                                  withDestinationURL: project.appendingPathComponent("scenarios"))
        // workspace はまだ無い状態(無くても断る)
        for raw in ["profiles", "profiles/runs", "PROFILES", "scenarios", "Scenarios/out", "workspace",
                    "WorkSpace/data", "alias", "alias/out", "reports/../profiles"] {
            XCTAssertFalse(inside(raw), raw)
        }
        for raw in ["reports", "profiles-out", "out/profiles", "my-workspace"] {
            XCTAssertTrue(inside(raw), raw)
        }
    }

    func testTheDeclaredWorkspaceIsRefused() {
        let workspace = project.appendingPathComponent("ws")
        for raw in ["ws", "ws/apps", "WS/scripts"] {
            XCTAssertFalse(inside(raw, workspace: workspace), raw)
        }
        XCTAssertTrue(inside("reports", workspace: workspace))
        // プロジェクト自身・祖先を指すワークスペースでは全部を断らない
        XCTAssertTrue(inside("reports", workspace: project))
        XCTAssertTrue(inside("reports", workspace: base))
        XCTAssertTrue(errors("ws/apps", workspace: "TestProjects/P/ws").contains { $0.hasPrefix("\"reportDir\"") })
    }

    private func errors(_ reportDir: String, workspace: String? = nil) -> [String] {
        let control = workspace.map { #","remoteControl":{"workspace":"\#($0)"}"# } ?? ""
        let json = #"{"app":"a","devices":[{"platform":"ios","machine":"local","name":"d"}],"reportDir":"\#(reportDir)"\#(control)}"#
        return ProfileResolver.validate(kind: .run, data: Data(json.utf8), context: "runs/r.json",
                                        projectRoot: project).errors
    }

    func testValidateRefusesAReportDirOutsideTheProject() {
        XCTAssertTrue(errors("../x").contains { $0.hasPrefix("\"reportDir\" points outside the project folder") })
        XCTAssertFalse(errors("reports").contains { $0.contains("reportDir") })
    }

    /// resolve は実行前に拒否する。コマンド行の `--set reportDir=` で上書きした回は通す
    func testResolveRefusesTheProfileValueButNotTheCommandLineOverride() throws {
        let testProject = TestProject(name: "P", rootURL: project)
        let fm = FileManager.default
        try fm.createDirectory(at: testProject.runsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: testProject.appsDir, withIntermediateDirectories: true)
        try Data(#"{"ios":{"app":"com.example.app"}}"#.utf8)
            .write(to: testProject.appsDir.appendingPathComponent("a.json"))
        try Data(#"{"app":"a","devices":[{"platform":"ios","machine":"local","name":"d"}],"reportDir":"/tmp/out"}"#.utf8)
            .write(to: testProject.runsDir.appendingPathComponent("r.json"))
        XCTAssertThrowsError(try ProfileResolver.resolve(project: testProject, runName: "r")) { error in
            guard case ProfileError.reportDirOutsideProject = error else { return XCTFail("\(error)") }
        }
        let resolved = try ProfileResolver.resolve(project: testProject, runName: "r",
                                                   overrides: ["reportDir": .string("/tmp/elsewhere")])
        XCTAssertEqual(resolved.reportDir.path, "/tmp/elsewhere")
    }

    /// 保持容量の掃除が見る置き場。run が拒否する外の場所のファイルを消さない
    func testRetentionOnlySeesDirectoriesInsideTheProject() throws {
        let testProject = TestProject(name: "P", rootURL: project)
        try FileManager.default.createDirectory(at: testProject.runsDir, withIntermediateDirectories: true)
        for (name, dir) in [("in", "nightly"), ("out", base.appendingPathComponent("outside").path)] {
            try Data(#"{"app":"a","devices":[],"reportDir":"\#(dir)"}"#.utf8)
                .write(to: testProject.runsDir.appendingPathComponent("\(name).json"))
        }
        XCTAssertEqual(ProfileResolver.configuredReportDirectories(project: testProject).map(\.lastPathComponent), ["nightly"])
    }
}
