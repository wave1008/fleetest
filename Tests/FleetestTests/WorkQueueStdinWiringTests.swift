// `--work-queue` / `--run-memo-link` の子は run の入口で最初に stdin を自分だけの fd へ移す(ParentLink.enable = WorkQueueStdin.claim)。
// 子プロセスが fd 0 を受け継いで読むと親の返事を横取りし、レーンが渡されたシナリオを受け取れずに止まる。
// claim はテストのプロセスの fd 0 を書き換えるので、ここでは配線をソース走査で固定する(効き目はデバイス実行で確かめた)

import XCTest
import FTTestSupport

final class WorkQueueStdinWiringTests: XCTestCase {

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try SplitSource.read(path, root: root)
    }

    /// `func run() async throws {` の直後の、コメントでない行(先頭から count 行)
    private func statementsOfRun(in text: String, file: String, count: Int) -> [String] {
        guard let range = text.range(of: "    func run() async throws {\n") else {
            XCTFail("\(file) に run() が見つからない")
            return []
        }
        return Array(text[range.upperBound...].split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }
            .prefix(count))
    }

    private func firstStatementOfRun(in text: String, file: String) -> String? {
        statementsOfRun(in: text, file: file, count: 1).first
    }

    /// 計測のプロファイルを --work-queue で断るのは、stdin を移した直後(供給・ビルドより前)。run / api run の両方
    func testBothRunEntriesRejectMeasurementWithWorkQueueBeforeSupply() throws {
        for file in ["Sources/fleetest/Fleetest.swift", "Sources/fleetest/ApiRunCommand.swift"] {
            let lines = statementsOfRun(in: try source(file), file: file, count: 2)
            XCTAssertEqual(lines.last, "try common.rejectWorkQueueMeasurement(setOverrides: setOverrides)",
                           "\(file): run() の2行目で計測と --work-queue の併用を断っていない")
        }
    }

    func testBothRunEntriesClaimStdinBeforeAnythingElse() throws {
        for file in ["Sources/fleetest/Fleetest.swift", "Sources/fleetest/ApiRunCommand.swift"] {
            let first = firstStatementOfRun(in: try source(file), file: file)
            XCTAssertEqual(first, "if common.linkedToParent { ParentLink.enable() }",
                           "\(file): run() の最初で stdin を移していない")
        }
    }

    /// リモートへ中継する子は、移した fd を ssh へ渡す(fd 0 は /dev/null に差し替え済み)
    func testRemoteRelayHandsTheClaimedDescriptorToSSH() throws {
        let text = try source("Sources/fleetest/RemoteRunDispatcher.swift")
        XCTAssertTrue(text.contains("? FileHandle(fileDescriptor: WorkQueueStdin.claim(), closeOnDealloc: false) : FileHandle.nullDevice"),
                      "ssh へ渡す stdin が移した fd ではない")
        XCTAssertFalse(text.contains("workQueue ? FileHandle.standardInput"), "fd 0(/dev/null)を ssh へ渡している")
    }

    func testPullSourceReadsTheClaimedDescriptorByDefault() throws {
        let text = try source("Sources/FTCore/StdioPullSource.swift")
        XCTAssertTrue(text.contains("public init(inputFD: Int32 = WorkQueueStdin.claim(),"),
                      "StdioPullSource の既定の入力が移した stdin ではない")
    }

    /// 制御の行を読むプロセスは `readLine`(fd 0 = 子が受け継ぐ)を使わず、移した fd を読む
    func testControlLineReadersDoNotReadTheInheritedStdin() throws {
        for file in ["Sources/fleetest/ApiMonitorCommand.swift", "Sources/fleetest/ApiLiveCommand.swift",
                     "Sources/fleetest/ApiRunCommand.swift", "Sources/FTScenarioRunner/ScenarioRunnerMain.swift"] {
            let text = try source(file)
            XCTAssertFalse(text.contains("= readLine("), "\(file): readLine が残っている")
            XCTAssertTrue(text.contains("WorkQueueStdin.claim()"), "\(file): stdin を移していない")
        }
    }

    func testResidentCommandsClaimStdinBeforeAnyChildProcess() throws {
        XCTAssertEqual(firstStatementOfRun(in: try source("Sources/fleetest/ApiMonitorCommand.swift"), file: "monitor"),
                       "_ = WorkQueueStdin.claim()")
        // 移した後の fd 0 は即 EOF = 読むとモニターが起動直後に止まる
        XCTAssertTrue(try source("Sources/fleetest/ApiMonitorCommand.swift").contains("FDLineReader(fd: WorkQueueStdin.claim())"))
        XCTAssertEqual(firstStatementOfRun(in: try source("Sources/fleetest/ApiLiveCommand.swift"), file: "live serve"),
                       "let input = FDLineReader(fd: WorkQueueStdin.claim())")
        XCTAssertTrue(statementsOfRun(in: try source("Sources/fleetest/ApiRunCommand.swift"), file: "api run", count: 3)
            .contains("if debug { _ = WorkQueueStdin.claim() }"))
    }

    /// 実行バイナリは読み手を1本だけ持つ(2本目を作ると先読みした行を失う)
    func testScenarioRunnerSharesOneLineReader() throws {
        let text = try source("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
        XCTAssertEqual(text.components(separatedBy: "FDLineReader(").count - 1, 1)
        XCTAssertEqual(text.components(separatedBy: "stdinLines.next()").count - 1, 2)
    }

    /// 親とつながる run の --debug は、親の返事の fd を2本目の読み手で読まない
    func testDebugReaderDoesNotCompeteWithTheParentLink() throws {
        XCTAssertTrue(try source("Sources/fleetest/ApiRunCommand.swift")
            .contains("FDLineReader(fd: common.linkedToParent ? STDIN_FILENO : WorkQueueStdin.claim())"))
    }
}
