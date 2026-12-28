// occlusion-guard Tier-2(RegionText)の固定コーパス照合。実 run で FM の段に届いた crop を
// Tests/Fixtures/OcclusionCrops/ に置き、**拡大の段ごとに読めるかを等号で固定**する。
// 合成画像では拡大の効きが再現しない(実測: 6pt の合成文字は ×2 で悪化する)ので、
// はしごが要ることを示せるのは実 crop だけ。

import CoreGraphics
import Foundation
import ImageIO
import FTTestSupport
import XCTest
@testable import FTCore

final class RegionTextCorpusTests: XCTestCase {

    /// Vision / Core ML は複数プロセスが同時に撃つと答えを誤る(SharedResource.visionML の doc)。
    /// `swift test --parallel` でもこのクラスのテストは1本ずつ走らせる
    override func invokeTest() {
        do { try SharedResource.visionML.locked { OCRSupport.withOSSupportForTesting { super.invokeTest() } } } catch { XCTFail("\(error)") }
    }

    private struct Manifest: Decodable {
        struct Crop: Decodable {
            let file: String
            let expectedText: String
            /// 本番の規則(言語は期待文字列から決める)で読めるか
            let readableWithLanguageRule: Bool
            /// はしごが実際に撃つ回数(読めたら止まる / 1行も読めなければ段を上げない)
            let ladderAttemptsWithRule: Int
            /// 日本語モデルを載せたときの段ごとの読み取り(言語規則の効き目と、はしごの安全網としての値)
            let readableAtWithJapanese: [String: Bool]
        }
        let crops: [Crop]
    }

    /// `Tests/FTCoreTests/このファイル` から相対に `Tests/Fixtures/OcclusionCrops` を指す
    private var fixtureDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/OcclusionCrops")
    }

    private func manifest() throws -> Manifest {
        let data = try Data(contentsOf: fixtureDirectory.appendingPathComponent("manifest.json"))
        return try JSONDecoder().decode(Manifest.self, from: data)
    }

    /// crop はすでに切り出し済みなので frame = screen = 画像全体を渡す(OcclusionCrop.rect が
    /// 画像内にクランプするので、余白の付け直しは起きない)
    private func png(_ name: String) throws -> (data: Data, rect: FTRect) {
        let url = fixtureDirectory.appendingPathComponent(name)
        let data = try Data(contentsOf: url)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (data, FTRect(x: 0, y: 0, width: Double(image.width), height: Double(image.height)))
    }

    /// 日本語モデルを載せた集合(= 言語補正あり)での読みを段ごとに等号で固定する。
    /// 補正なしの頃は ASCII を誤読した(`swipe=aown` / `selectea`)が、2026-09-15 の言語補正で
    /// 日本語込みでも等倍で読める。言語規則(ASCII は英語だけ)は速度(2.3 倍)のために残す。
    /// ここが動いたら言語補正・拡大の段・一致規則・Vision の版のどれかが変わっている
    func testJapaneseModelMisreadsAsciiAndTheLadderRescuesIt() async throws {
        // 実物の Vision の読みを固定している(製品が OCR を使う macOS 27 以降のモデル。26 は同じ画像を別の読みで返す)
        guard #available(macOS 27, *) else { throw XCTSkip("macOS 27 の Vision の読みを固定したテスト") }
        for crop in try manifest().crops {
            let (data, rect) = try png(crop.file)
            for (step, expected) in crop.readableAtWithJapanese {
                let factor = try XCTUnwrap(Int(step))
                let readingRaw = await RegionText.read(pngData: data, frame: rect, screen: rect,
                                                       languages: RegionText.defaultLanguages,
                                                       upscale: factor, use: .textMatching)
                let reading = try XCTUnwrap(readingRaw)
                XCTAssertEqual(RegionText.readable(expected: crop.expectedText, lines: reading.lines),
                               expected,
                               "\(crop.file) ja+en ×\(factor): 読めた行 \(reading.lines)")
            }
        }
    }

    /// 本番の経路(言語は期待文字列から決める)。**ASCII の期待文字列は等倍で読める**ので段は上がらず、
    /// **描かれていない crop は読めないまま FM へ回る** —— ここが逆転すると見逃し(誤った緑)になる
    func testResolveFollowsTheLanguageRule() async throws {
        // 実物の Vision の読みを固定している(製品が OCR を使う macOS 27 以降のモデル。26 は同じ画像を別の読みで返す)
        guard #available(macOS 27, *) else { throw XCTSkip("macOS 27 の Vision の読みを固定したテスト") }
        for crop in try manifest().crops {
            let (data, rect) = try png(crop.file)
            let resolvedRaw = await RegionText.resolve(expected: crop.expectedText, pngData: data,
                                                       frame: rect, screen: rect)
            let resolved = try XCTUnwrap(resolvedRaw)
            XCTAssertEqual(resolved.readable, crop.readableWithLanguageRule,
                           "\(crop.file): はしごの結果 \(resolved.reading.lines)")
            XCTAssertEqual(resolved.reading.attempts, crop.ladderAttemptsWithRule, "\(crop.file)")
        }
    }

    /// 呼び手が言語を明示したらそれを使う。日本語モデル込み(= 言語補正あり)でも `swipe=down` は
    /// 等倍で読める(補正なしの頃は ×2 で拾っていた = はしごの witness だったが、補正で不要になった)
    func testResolveUsesTheLanguagesGivenByTheCaller() async throws {
        let crop = try XCTUnwrap(try manifest().crops.first { $0.file == "swipe-down.png" })
        let (data, rect) = try png(crop.file)
        let resolvedRaw = await RegionText.resolve(expected: crop.expectedText, pngData: data,
                                                   frame: rect, screen: rect,
                                                   languages: RegionText.defaultLanguages)
        let resolved = try XCTUnwrap(resolvedRaw)
        XCTAssertTrue(resolved.readable, "読めた行 \(resolved.reading.lines)")
        XCTAssertEqual(resolved.reading.attempts, 1)
    }

    /// 要素の枠の下 24px に、途中で隠れた隣の行の切れ端が入った実 crop(帯 `last=…` の下を本文が流れる画面)。
    /// 余白つきでは全倍率で誤読し、上下の余白を外した読み直し(4回目)で読める
    private func clippedNeighbourRow() throws -> (data: Data, frame: FTRect, screen: FTRect) {
        let (data, image) = try png("clipped-row-below.png")
        return (data, FTRect(x: 0, y: 24, width: image.width, height: image.height - 48), image)
    }

    /// 予算は尽きない長さ(読みの中身を見るテスト。予算の側は最後のテスト)
    private func read(expecting expected: String, frame: FTRect? = nil,
                      budget: Duration = .seconds(120)) async throws -> (readable: Bool, reading: RegionText.Reading) {
        let crop = try clippedNeighbourRow()
        let outcome = await RegionText.resolveWithinBudget(expected: expected, pngData: crop.data, frame: frame ?? crop.frame,
                                                           screen: crop.screen, budget: budget)
        guard case .read(let readable, let reading) = outcome else {
            throw NSError(domain: "\(outcome)", code: 1)
        }
        return (readable, reading)
    }

    func testRereadsWithoutVerticalPaddingWhenANeighbourRowIsClippedIntoTheCrop() async throws {
        guard #available(macOS 27, *) else { throw XCTSkip("macOS 27 の Vision の読みを固定したテスト") }
        let resolved = try await read(expecting: "last=bulk:suzuki")
        XCTAssertTrue(resolved.readable, "読めた行 \(resolved.reading.lines)")
        XCTAssertEqual(resolved.reading.attempts, 4)
    }

    /// 描かれていない値は読み直しても読めず、返す行は余白つきの読みのまま(赤の側の文言・判定を変えない)
    func testKeepsThePaddedReadingWhenTheRereadDoesNotFindTheExpectedText() async throws {
        guard #available(macOS 27, *) else { throw XCTSkip("macOS 27 の Vision の読みを固定したテスト") }
        let resolved = try await read(expecting: "last=bulk:tanaka")
        XCTAssertFalse(resolved.readable)
        XCTAssertEqual(resolved.reading.attempts, 4)
        XCTAssertFalse(resolved.reading.lines.contains { $0.contains("suzuki") }, "\(resolved.reading.lines)")
    }

    /// 読み直しが外すのは上下の余白だけ(左右を外すと枠からはみ出した字が切れ、別の短い文字に読めうる)。読ませた画素数で確かめる
    func testRereadKeepsTheHorizontalPadding() async throws {
        let full = try clippedNeighbourRow().frame
        let frame = FTRect(x: 64, y: full.y, width: full.width - 128, height: full.height)
        let reads = LockedValue(0)
        RegionText.readRecognizeOverrideForTesting = { _ in
            let nth = reads.withLock { $0 += 1; return $0 }
            return [nth == 4 ? "last=bulk:suzuki" : "別の文字"]
        }
        defer { RegionText.readRecognizeOverrideForTesting = nil }
        let resolved = try await read(expecting: "last=bulk:suzuki", frame: frame)
        XCTAssertTrue(resolved.readable)
        XCTAssertEqual(resolved.reading.pixels, (Int(frame.width) + 24 * 2) * Int(frame.height))
    }

    /// 1行も読めない回は読み直さない(覆いが消えるのを待つ周回で毎周の費用を増やさない)
    func testDoesNotRereadWhenNothingWasRead() async throws {
        let reads = LockedValue(0)
        RegionText.readRecognizeOverrideForTesting = { _ in reads.withLock { $0 += 1 }; return [] }
        defer { RegionText.readRecognizeOverrideForTesting = nil }
        let resolved = try await read(expecting: "last=bulk:suzuki")
        XCTAssertFalse(resolved.readable)
        XCTAssertEqual(reads.value, 1)
    }

    /// 読み直しだけが予算に間に合わない回は段を上げ切った誤読を返し、次の近道も塞がない
    /// (どちらが崩れても、OCR だけで決める経路の赤が素通りに変わる)
    func testLateRereadNeitherDropsTheLadderReadingNorBlocksTheNextShortcut() async throws {
        let reads = LockedValue(0)
        let release = LockedValue(false)
        RegionText.readRecognizeOverrideForTesting = { _ in
            let nth = reads.withLock { $0 += 1; return $0 }
            if nth == 4 { while !release.value { try await Task.sleep(for: .milliseconds(10)) } }
            return ["別の文字"]
        }
        defer {
            release.value = true
            RegionText.readRecognizeOverrideForTesting = nil
        }
        let before = RegionText.abandonedInFlight
        let resolved = try await read(expecting: "last=bulk:suzuki", budget: .seconds(3))
        XCTAssertEqual(reads.value, 4, "読み直しを撃っていない")
        XCTAssertFalse(resolved.readable)
        XCTAssertEqual(resolved.reading.lines, ["別の文字"])
        XCTAssertEqual(resolved.reading.attempts, 3)
        XCTAssertEqual(RegionText.abandonedInFlight, before)
    }
}
