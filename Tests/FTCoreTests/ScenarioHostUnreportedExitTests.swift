import XCTest
@testable import FTCore

private let testEffectiveSettings = EffectiveSettingsRecord(
    heal: false, fmTextVisibilityCheck: false, screenLooksLike: true, ocrTextVisibilityCheck: true)

final class ScenarioHostUnreportedExitTests: XCTestCase {

    private var savedPackageRoot: String?
    private var root: URL!

    override func setUpWithError() throws {
        savedPackageRoot = ProcessInfo.processInfo.environment["FT_PACKAGE_ROOT"]
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-unreported-exit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "// swift-tools-version: 6.0".write(
            to: root.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        if let savedPackageRoot { setenv("FT_PACKAGE_ROOT", savedPackageRoot, 1) } else { unsetenv("FT_PACKAGE_ROOT") }
        try? FileManager.default.removeItem(at: root)
    }

    private final class EventSink: @unchecked Sendable {
        private let lock = NSLock()
        private var _events: [ScenarioEvent] = []
        func append(_ event: ScenarioEvent) { lock.lock(); _events.append(event); lock.unlock() }
        var events: [ScenarioEvent] { lock.lock(); defer { lock.unlock() }; return _events }
    }

    private func writeRunner(project: TestProject, script: String) throws {
        let path = root.appendingPathComponent(".build/debug").appendingPathComponent(project.productName)
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n\(script)\n".write(to: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path.path)
    }

    private func runOnce(project: TestProject, scenarioTimeout: Int) async
        -> (passed: Bool, record: ScenarioRunRecord?, events: [ScenarioEvent]) {
        let recorder = RunRecorder.begin(project: project, profile: nil, trigger: "test",
                                         captureHostMetrics: false)
        let sink = EventSink()
        let passed = await ScenarioHost.run(
            project: project, scenarioID: "Login.S0010",
            variant: nil,
            connection: DriverConnection(platform: "ios"), workspaceRoot: project.rootURL,
            deviceSession: RunDeviceSession(),
            classHasBeforeAll: false,
            scenarioTimeoutOverride: nil,
            settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false),
                                                scenarioTimeout: scenarioTimeout),
            reportDir: root.appendingPathComponent("reports").path,
            recording: ScenarioRecording(recorder: recorder)) { sink.append($0) }
        recorder.finish(total: 1, passed: passed ? 1 : 0, failed: passed ? 0 : 1,
                        performanceMode: false, effectiveSettings: testEffectiveSettings, setOverrides: nil, servicesWarnings: [], responseMeasurement: nil)
        return (passed, RunResultsStore.records(runDir: recorder.runDir).first, sink.events)
    }


    func testSignalKilledChildWithoutScenarioFinishedLeavesFailureFacts() async throws {
        let project = TestProject(name: "KilledChild",
                                  rootURL: root.appendingPathComponent("TestProjects/KilledChild"))
        try writeRunner(project: project, script: "kill -9 $$")
        setenv("FT_PACKAGE_ROOT", root.path, 1)

        let result = await runOnce(project: project, scenarioTimeout: 60)

        XCTAssertFalse(result.passed)
        XCTAssertTrue(result.events.contains {
            ($0.message ?? "").contains("ended without reporting a result") && ($0.message ?? "").contains("signal 9")
        })
        XCTAssertEqual(result.events.filter { $0.kind == "scenarioFinished" }.map(\.passed), [false])
        let failed = try XCTUnwrap(result.record?.failedSteps?.first)
        XCTAssertTrue(failed.description.contains("signal 9"))
        XCTAssertNil(failed.failureKind, "原因を言えないので failureKind は省く")
        XCTAssertNotEqual(result.record?.timedOut, true)
    }

    func testNonZeroExitWithoutScenarioFinishedReportsExitCode() async throws {
        let project = TestProject(name: "ExitCodeChild",
                                  rootURL: root.appendingPathComponent("TestProjects/ExitCodeChild"))
        try writeRunner(project: project, script: "exit 3")
        setenv("FT_PACKAGE_ROOT", root.path, 1)

        let result = await runOnce(project: project, scenarioTimeout: 60)

        XCTAssertFalse(result.passed)
        XCTAssertEqual(result.record?.failedSteps?.first?.description.contains("exited with code 3"), true)
    }
}
