// 凍結の判定の入力の記録(`FrozenJudgementLog`)。注入口(`FrozenInjection`)で記録の経路が通ること・
// 健全なデバイスでは何も書かないこと・絵の保存先と一様の読みが行に載ることを固定する。

import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import FTCore

final class FrozenJudgementLogTests: XCTestCase {
    private var stateDir: URL!
    private let noSleep: @Sendable (Int) async -> Void = { _ in }

    override func setUpWithError() throws {
        stateDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ft-frozen-judgement-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: stateDir) }

    private func logLines() -> [String] {
        let url = stateDir.appendingPathComponent(FrozenJudgementLog.fileName)
        return ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }

    private static func solidPNG(white: Bool) -> Data {
        let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(white ? CGColor(gray: 1, alpha: 1) : CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        if !white {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 64))
        }
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    /// 注入 → 判定は injected → 記録の経路が通って1行出る(絵は無い)
    func testInjectionRecordsThroughTheJudgementPath() async throws {
        let key = "inject-key"
        let verdict = await BlankWorkerTriage.observedVerdict(
            key: key, screenshot: { nil },
            environment: [FrozenInjection.environmentKey: key],
            recording: BlankWorkerTriage.JudgementRecording(stateDir: stateDir, label: "sim(ios:1)"), sleep: noSleep)
        XCTAssertEqual(verdict.evidence, [.injected])
        let lines = logLines()
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].contains("\"evidence\":[\"injected\"]"), lines[0])
        XCTAssertTrue(lines[0].contains("\"site\":\"pre-run-triage\""), lines[0])
        XCTAssertFalse(lines[0].contains("screenshotPath"), "注入に絵は無い(欄ごと省く)")
    }

    /// 一様が続いた判定: 入力の絵を保存し、パス・一様の読み・木の読み・nudge の結果を載せる
    func testUniformJudgementKeepsThePictureAndTheDeviceResponse() async throws {
        let white = Self.solidPNG(white: true)
        let verdict = await BlankWorkerTriage.observedVerdict(
            key: "k1", screenshot: { white }, nudge: { white },
            environment: [:],
            recording: BlankWorkerTriage.JudgementRecording(stateDir: stateDir, label: "sim(ios:2)",
                             treeRead: { .init(outcome: .read, elements: 3) }),
            sleep: noSleep)
        XCTAssertTrue(verdict.isFrozen)
        let lines = logLines()
        XCTAssertEqual(lines.count, 1)
        let line = lines[0]
        XCTAssertTrue(line.contains("\"screenshotUniform\":true"), line)
        XCTAssertTrue(line.contains("\"elements\":3"), line)
        XCTAssertTrue(line.contains("\"nudge\":\"still-uniform\""), line)
        let pictures = try FileManager.default.contentsOfDirectory(
            atPath: stateDir.appendingPathComponent(FrozenJudgementLog.pictureDirectory).path)
        XCTAssertEqual(pictures.count, 1)
        XCTAssertTrue(line.contains(pictures[0]), "行が保存した絵のパスを指す: \(line)")
    }

    /// 健全(一様でない)なら何も書かない = 記録が常時発火していない
    func testHealthyDeviceWritesNothing() async throws {
        let live = Self.solidPNG(white: false)
        let verdict = await BlankWorkerTriage.observedVerdict(
            key: "k2", screenshot: { live }, environment: [:],
            recording: BlankWorkerTriage.JudgementRecording(stateDir: stateDir, label: "sim(ios:3)",
                             treeRead: { XCTFail("健全機は木を引かない"); return .init(outcome: .failed) }),
            sleep: noSleep)
        XCTAssertTrue(verdict.evidence.isEmpty)
        XCTAssertTrue(logLines().isEmpty)
    }

    /// 絵は新しい `maxPictures` 枚だけ残る
    func testPicturesArePruned() throws {
        let png = Self.solidPNG(white: true)
        for _ in 0..<(FrozenJudgementLog.maxPictures + 3) {
            FrozenJudgementLog.record(
                FrozenJudgementFacts(site: .laneRetire, key: "k", label: nil, evidence: ["x"]),
                screenshot: png, stateDir: stateDir)
        }
        let pictures = try FileManager.default.contentsOfDirectory(
            atPath: stateDir.appendingPathComponent(FrozenJudgementLog.pictureDirectory).path)
        XCTAssertEqual(pictures.count, FrozenJudgementLog.maxPictures)
    }
}
