// 子が終わった後も子孫が stdout / stderr を握り続けるとき、EOF を待たずに戻ること(`ChildOutputEnd`)。
// 合否の代わりに所要で見るので、子孫の寿命(30 秒)は負荷の揺れより十分長くとる。

import XCTest
@testable import FTCore

final class ScenarioHostLingeringDescendantTests: XCTestCase {

    private var savedPackageRoot: String?
    private var root: URL!

    override func setUpWithError() throws {
        savedPackageRoot = ProcessInfo.processInfo.environment["FT_PACKAGE_ROOT"]
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-lingering-\(UUID().uuidString)", isDirectory: true)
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

    private func makeRunner(_ name: String, script: String) throws -> TestProject {
        let project = TestProject(name: name, rootURL: root.appendingPathComponent("TestProjects/\(name)"))
        let path = root.appendingPathComponent(".build/debug").appendingPathComponent(project.productName)
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n\(script)\n".write(to: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path.path)
        setenv("FT_PACKAGE_ROOT", root.path, 1)
        return project
    }

    private func run(_ project: TestProject) async -> (passed: Bool, events: [ScenarioEvent], elapsed: Duration) {
        let sink = EventSink()
        let start = ContinuousClock.now
        let passed = await ScenarioHost.run(
            project: project, scenarioID: "Login.S0010",
            variant: nil,
            connection: DriverConnection(platform: "ios"), workspaceRoot: project.rootURL,
            deviceSession: RunDeviceSession(),
            classHasBeforeAll: false,
            scenarioTimeoutOverride: nil,
            settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false), scenarioTimeout: 60),
            reportDir: root.appendingPathComponent("reports").path) { sink.append($0) }
        return (passed, sink.events, ContinuousClock.now - start)
    }

    /// 直前の大量の行と改行で終わらない端数が全部届き、子孫の終了を待たない
    func testDescendantHoldingTheOutputDoesNotBlockAndNoLineIsLost() async throws {
        let project = try makeRunner("Lingering", script: """
            sleep 30 &
            seq 1 20000
            echo '{"kind":"scenarioFinished","passed":true}'
            echo 'stderr-last' >&2
            printf 'partial-tail'
            """)

        let result = await run(project)

        XCTAssertTrue(result.passed)
        XCTAssertLessThan(result.elapsed, .seconds(20), "子孫(sleep 30)の EOF を待っている")
        let logs = result.events.compactMap(\.message)
        let numbers = logs.filter { Int($0) != nil }
        XCTAssertEqual(numbers.count, 20000)
        XCTAssertEqual(numbers.last, "20000")
        XCTAssertTrue(logs.contains("partial-tail"))
        XCTAssertTrue(logs.contains("⚠️ stderr-last"))
    }

    /// 子孫が書き続けていても、子が書いた分を読んで戻る
    func testChattyDescendantDoesNotBlock() async throws {
        let project = try makeRunner("Chatty", script: """
            ( i=0; while [ $i -lt 300 ]; do echo tick; sleep 0.1; i=$((i+1)); done ) &
            echo '{"kind":"scenarioFinished","passed":true}'
            """)

        let result = await run(project)

        XCTAssertTrue(result.passed)
        XCTAssertLessThan(result.elapsed, .seconds(20))
    }

    /// 打ち切りの読みは、受け口が読む前にパイプへ残っている分も落とさない
    func testPendingBytesReadsOnlyWhatIsAlreadyInThePipe() throws {
        let pipe = Pipe()
        let written = Data("a\nb".utf8)
        try pipe.fileHandleForWriting.write(contentsOf: written)
        // 書込端は開いたまま(子孫が握っている形)
        XCTAssertEqual(ChildOutputEnd.pendingBytes(pipe.fileHandleForReading.fileDescriptor), written)
        XCTAssertEqual(ChildOutputEnd.pendingBytes(pipe.fileHandleForReading.fileDescriptor), Data())
    }

    /// 子が終わった後の猶予の間に受け口が1つ目の分を処理していて、続きがパイプに残ったまま打ち切りが先に入っても、続きを落とさない。
    /// 打ち切りと受け口のどちらが先かは実行ごとに替わるので、何本か並べる(どちらでも行は揃う)
    func testTheCutReadsWhatTheHandlerHasNotReadYet() async {
        await withTaskGroup(of: [String].self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let pipe = Pipe(), end = ChildOutputEnd(), wroteRest = LockedValue(false)
                    let lines = ScenarioHost.lineStream(pipe.fileHandleForReading, onChunk: {
                        let first = wroteRest.withLock { done -> Bool in defer { done = true }; return !done }
                        guard first else { return }
                        try? pipe.fileHandleForWriting.write(contentsOf: Data("second\n".utf8))
                        Thread.sleep(forTimeInterval: Shell.outputDrainGraceSeconds + 0.3)
                    }, childEnd: end)
                    end.childExited()   // ここから猶予を数える。受け口は猶予が尽きるまで1つ目を処理している
                    try? pipe.fileHandleForWriting.write(contentsOf: Data("first\n".utf8))
                    var received: [String] = []
                    for await line in lines { received.append(line) }
                    withExtendedLifetime(pipe) {}
                    return received
                }
            }
            for await received in group { XCTAssertEqual(received, ["first", "second"]) }
        }
    }

    /// 書込端が全部閉じた後の打ち切り(EOF の知らせが遅れただけ)では、残ったプロセスが居ると言わない
    func testCutAfterTheWriterClosedIsNotADescendant() throws {
        let held = Pipe(), closed = Pipe()
        try closed.fileHandleForWriting.close()
        let heldEnd = ChildOutputEnd(), closedEnd = ChildOutputEnd()
        heldEnd.noteCut(held.fileHandleForReading.fileDescriptor)
        closedEnd.noteCut(closed.fileHandleForReading.fileDescriptor)
        XCTAssertTrue(heldEnd.heldByDescendant)
        XCTAssertFalse(closedEnd.heldByDescendant)
        withExtendedLifetime(held) {}
    }

    /// `exit(0)` で結果を報告せずに終わった子は失敗(dry-run・片付けだけの子も同じ口を通る)
    func testZeroExitWithoutScenarioFinishedFails() async throws {
        let project = try makeRunner("SilentZero", script: "exit 0")

        let result = await run(project)

        XCTAssertFalse(result.passed)
        XCTAssertTrue(result.events.contains {
            ($0.message ?? "").contains("ended without reporting a result (exited with code 0)")
        })
        XCTAssertEqual(result.events.filter { $0.kind == "scenarioFinished" }.map(\.passed), [false])
    }

    private func runHook(_ project: TestProject) async -> (outcome: RunHookOutcome, elapsed: Duration, logs: [String]) {
        let logs = LockedValue<[String]>([])
        let start = ContinuousClock.now
        let outcome = await ScenarioHost.runRunHook(
            project: project, phase: .before, className: "Hooks", runMemo: [:],
            settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false)),
            reportDir: root.appendingPathComponent("reports").path,
            timeoutSeconds: 60, registerChildProcess: nil) { line in logs.withLock { $0.append(line) } }
        return (outcome, ContinuousClock.now - start, logs.withLock { $0 })
    }

    func testRunHookDoesNotWaitForADescendantHoldingTheOutput() async throws {
        let project = try makeRunner("HookLingering", script: """
            sleep 30 &
            echo '{"kind":"scenarioFinished","passed":true,"reportPath":"/tmp/hook.md"}'
            """)

        let result = await runHook(project)

        XCTAssertTrue(result.outcome.passed, result.outcome.failureReason ?? "")
        XCTAssertEqual(result.outcome.reportPath, "/tmp/hook.md")
        XCTAssertEqual(result.logs.filter { $0.contains("left a process running") }.count, 1, "\(result.logs)")
        XCTAssertLessThan(result.elapsed, .seconds(20), "子孫(sleep 30)の EOF を待っている")
    }

    func testRunHookExitingZeroWithoutAReportFails() async throws {
        let project = try makeRunner("HookSilent", script: "exit 0")

        let result = await runHook(project)

        XCTAssertFalse(result.logs.contains { $0.contains("left a process running") }, "\(result.logs)")
        XCTAssertFalse(result.outcome.passed)
        XCTAssertEqual(result.outcome.failureReason,
                       "beforeRun() ended without reporting a result (exited with code 0)")
    }

    /// 改行なしの出力の直後でも、結果の報告は独立した行で届く(子が書く形 `encodedChildLine` と親の読みを合わせて見る)
    func testResultReportSurvivesOutputWithoutATrailingNewline() async throws {
        var finished = ScenarioEvent(kind: "scenarioFinished")
        finished.passed = true
        let pipe = Pipe()
        pipe.fileHandleForWriting.write(Data(("{\"ok\":true}" + finished.encodedChildLine() + "\n").utf8))
        try pipe.fileHandleForWriting.close()
        var lines: [String] = []
        for await line in ScenarioHost.lineStream(pipe.fileHandleForReading) { lines.append(line) }
        XCTAssertEqual(lines.first, "{\"ok\":true}")
        XCTAssertEqual(lines.compactMap(ScenarioEvent.decodeChildLine).map(\.passed), [true])
    }

    /// 伏せる値の知らせも同じ。つながると登録されず、値が平文のまま記録される
    func testSecretAnnouncementSurvivesOutputWithoutATrailingNewline() async throws {
        let line = try XCTUnwrap(SecretRedactor.hostAnnouncementLine(["hunter2-secret"]))
        let pipe = Pipe()
        pipe.fileHandleForWriting.write(Data(("progress 50%" + line + "\n").utf8))
        try pipe.fileHandleForWriting.close()
        let redactor = SecretRedactor()
        var shown: [String] = []
        for await raw in ScenarioHost.lineStream(pipe.fileHandleForReading) {
            if let line = SecretRedactor.hostStdoutLine(raw, redactor: redactor) { shown.append(line) }
        }
        XCTAssertEqual(shown, ["progress 50%"])
        XCTAssertEqual(redactor.redact("hunter2-secret"), SecretRedactor.mask)
    }

    /// 実行バイナリの NDJSON は全部この書式を通す
    func testRunnerWritesEventsThroughTheChildLine() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTScenarioRunner")
        for name in ["RunHookRun.swift", "ScenarioRunnerMain.swift"] {
            let text = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            XCTAssertTrue(text.contains("encodedChildLine()"), name)
            XCTAssertFalse(text.contains(".encodedLine()"), name)
        }
    }
}
