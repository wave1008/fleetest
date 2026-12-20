// XCUITest ランナーは XCTest の非公開 `visibleFrame` を読まず、木を歩きながら祖先の枠で切った可視域を自分で計算する(DR-351)。
// 破ると: 要素ごとに XCTest が祖先まで計算し直してデバッグログを Xcode へ送り、木の読み取りが約3割遅くなる(テストは緑のまま)
import XCTest

final class RunnerVisibleFrameSourceTests: XCTestCase {
    func testTheRunnerComputesTheVisibleFrameInsteadOfAskingXCTest() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Runner/FleetestRunnerUITests")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" || $0.pathExtension == "m" }
        XCTAssertGreaterThan(files.count, 10, "ランナーのソースに届いていない")
        var readers: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            if source.contains("\"visibleFrame\"") || source.contains("@\"visibleFrame\"") { readers.append(file.lastPathComponent) }
        }
        XCTAssertEqual(readers, [], "XCTest の visibleFrame を読んでいる: \(readers)")
        let snapshot = try String(contentsOf: dir.appendingPathComponent("BridgeRouter+Snapshot.swift"), encoding: .utf8)
        XCTAssertTrue(snapshot.contains("RunnerVisibleFrame.report(read: ownVisible"), "自分で計算した可視域を申告に渡していない")
    }
}
