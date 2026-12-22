// LogGenerations: ブリッジを起動し直しても、前の回のログが数回ぶん残ること

import XCTest
@testable import FTCore

final class LogGenerationsTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("log-gen-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    private var log: URL { directory.appendingPathComponent("bridge-8123.log") }
    private func read(_ name: String) -> String? {
        try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    func testKeepsTheLastThreeRunsInOrder() throws {
        for run in 1...7 {
            LogGenerations.rotate(log)
            try "run\(run)".write(to: log, atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(read("bridge-8123.log"), "run7")
        XCTAssertEqual(["prev", "prev2", "prev3", "prev4"].map { read("bridge-8123.\($0).log") },
                       ["run6", "run5", "run4", nil])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 4)
    }

    /// 空のログ(起動直後に終わった回)は、中身のある世代を押し出さない
    func testAnEmptyLogDoesNotPushOutARealOne() throws {
        try "crash".write(to: log, atomically: true, encoding: .utf8)
        LogGenerations.rotate(log)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        LogGenerations.rotate(log)
        XCTAssertEqual(read("bridge-8123.prev.log"), "crash")
        XCTAssertNil(read("bridge-8123.prev2.log"))
    }

    /// Android は、起動が端末側のログを作り直す前にホストへ写す
    func testAndroidSavesTheDeviceLogBeforeStartingAgain() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTAndroid/AndroidBridge.swift"), encoding: .utf8)
        let save = try XCTUnwrap(source.range(of: "_ = persistInstrumentLog(repoRoot: repoRoot)"))
        let start = try XCTUnwrap(source.range(of: "Self.instrumentCommand("))
        XCTAssertLessThan(save.lowerBound, start.lowerBound)
    }

    /// 両ブリッジの起動がこの入口を通る(片方だけ1世代へ戻さない)
    func testBothBridgesRotateThroughThisHelper() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Sources/FTBridgeClient/BridgeLauncher.swift", "Sources/FTAndroid/AndroidBridge.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            XCTAssertTrue(source.contains("LogGenerations.rotate(logPath)"), path)
        }
    }
}
