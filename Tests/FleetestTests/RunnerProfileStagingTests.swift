// ランナーへ送る畳んだプロファイルを1件でも用意できないときは、失敗を返して黙って進まないこと
// (欠けたまま送ると、直前のプロジェクト転送が置いた生のプロファイルがランナーに残る)。

import Foundation
import XCTest
@testable import fleetest

final class RunnerProfileStagingTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("runner-profile-staging-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func stage(into target: URL) -> String? {
        RunnerProfileTransfer.stage(
            runs: [(name: "a.json", object: ["devices": [[String: Any]]()])], into: target,
            alias: "runner", annotated: false, physicalOff: false)
    }

    func testAStagedProfileIsWritten() {
        let target = dir.appendingPathComponent("runs")
        XCTAssertNil(stage(into: target))
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.appendingPathComponent("a.json").path))
    }

    func testAProfileThatCannotBeWrittenIsAFailure() throws {
        let target = dir.appendingPathComponent("runs")
        // 同名のディレクトリを置いて書き込みを失敗させる
        try FileManager.default.createDirectory(
            at: target.appendingPathComponent("a.json/x"), withIntermediateDirectories: true)
        XCTAssertEqual(stage(into: target)?.contains("a.json"), true)
    }

    /// 転送の側が失敗を捨てずに返すこと
    func testTheTransferReturnsTheStagingFailure() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/fleetest/RunnerProfileTransfer.swift"), encoding: .utf8)
        XCTAssertNotNil(source.range(
            of: #"if let failure = stage\([^{]*\{\s*return failure"#, options: .regularExpression))
    }

    func testAStagingDirectoryThatCannotBeCreatedIsAFailure() throws {
        let file = dir.appendingPathComponent("file")
        try Data().write(to: file)
        XCTAssertNotNil(stage(into: file.appendingPathComponent("runs")))
    }
}
