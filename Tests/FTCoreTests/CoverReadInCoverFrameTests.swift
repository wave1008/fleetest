// 対象の枠の読みで決まらなかった回に、覆いの枠を読んで「手前」と言う条件(`VerificationCover.isDrawnInFront`)と、その読みの配線。
// 画像は E2EY-RN の「半分覆われた行」「半分のシート」を大きい文字で撮った切り抜き(枠は同じ時の木から切り抜きの分だけ上へずらした値)
import XCTest
@testable import FTCore

final class CoverReadInCoverFrameTests: XCTestCase {
    private let row = FTRect(x: 0, y: 36, width: 402, height: 56)
    private let cover = FTRect(x: 16, y: 60, width: 370, height: 44)

    private func inFront(_ lines: [String], centre: (x: Double, y: Double)?) -> Bool {
        VerificationCover.isDrawnInFront(coverText: "覆うボタン", cover: cover, target: row, lines: lines, textCentre: centre)
    }

    func testCoverIsInFrontWhenOnlyItsTextIsReadInsideTheTarget() {
        XCTAssertTrue(inFront(["覆うボタン"], centre: (200, 81.5)))
    }

    /// 裏にある部品のはみ出した部分の文字は、対象が手前でも読める
    func testTextReadOutsideTheTargetSaysNothing() {
        XCTAssertFalse(inFront(["覆うボタン"], centre: (200, 98)))
        XCTAssertFalse(inFront(["覆うボタン"], centre: nil))
    }

    /// 対象の文字や化けた行が混じる回は決めない(覆うボタンを押すときに、裏の行を手前と読む形)
    func testAnyOtherLineSaysNothing() {
        XCTAssertFalse(inFront(["行 Q03", "覆うボタン"], centre: (200, 81.5)))
        XCTAssertFalse(inFront([], centre: (200, 81.5)))
    }

    // MARK: - 実物の絵

    private func image(_ name: String) throws -> Data {
        // 製品が OCR を使う macOS 27 以降のモデルの読みを固定している
        guard #available(macOS 27, *) else { throw XCTSkip("macOS 27 の Vision の読みを固定したテスト") }
        return try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/CoverReadCrops/\(name).png"))
    }

    private func judge(_ name: String, height: Double, coverText: String, cover: FTRect, target: FTRect) async throws -> (Bool, [String]) {
        let png = try image(name)
        let located = await RegionText.locateLink(linkText: coverText, pngData: png, frame: cover,
                                                  screen: FTRect(x: 0, y: 0, width: 402, height: height), elementTexts: [coverText])
        let lines = located?.lines ?? []
        return (VerificationCover.isDrawnInFront(coverText: coverText, cover: cover, target: target, lines: lines,
                                                 textCentre: located?.point), lines)
    }

    func testTheCoverOverTheHalfCoveredRowIsReadAtLargeTextSizes() async throws {
        let accessibility = try await judge("partial-accessibility", height: 130, coverText: "覆うボタン", cover: cover, target: row)
        XCTAssertTrue(accessibility.0, "\(accessibility.1)")
        let extraLarge = try await judge("partial-extra-large", height: 130, coverText: "覆うボタン",
                                         cover: FTRect(x: 16, y: 46, width: 370, height: 44), target: FTRect(x: 0, y: 22, width: 402, height: 55))
        XCTAssertTrue(extraLarge.0, "\(extraLarge.1)")
    }

    /// 対象が手前の形: 裏の候補の文字は読めない
    func testWhatIsBehindTheTargetIsNotReadAsInFront() async throws {
        let rowBehindTheButton = try await judge("partial-accessibility", height: 130, coverText: "行 Q03", cover: row, target: cover)
        XCTAssertFalse(rowBehindTheButton.0, "\(rowBehindTheButton.1)")
        let queue = FTRect(x: 8, y: 59, width: 386, height: 48)
        let bodyBehindTheSheet = try await judge("sheet-accessibility", height: 140, coverText: "本文 07",
                                                 cover: FTRect(x: 8, y: 42, width: 386, height: 48), target: queue)
        XCTAssertFalse(bodyBehindTheSheet.0, "\(bodyBehindTheSheet.1)")
    }

    // MARK: - 諦めた読みの数え方

    /// 諦めた読みは戻るまで `abandonedInFlight` に居て(次の読みの門が閉じる)、戻ったら消える
    func testAnAbandonedReadIsCountedUntilItReturns() async {
        let before = RegionText.abandonedInFlight
        let returned = expectation(description: "諦めた読みが戻った")
        RegionText.lateFinishObserverForTesting = { returned.fulfill() }
        defer { RegionText.lateFinishObserverForTesting = nil }
        let (release, signal) = AsyncStream.makeStream(of: Void.self)
        let outcome = await RegionText.countingAbandoned(budget: .milliseconds(1)) { () async -> Int in
            for await _ in release { break }
            return 1
        }
        guard case .exhausted = outcome else { return XCTFail("戻らない読みを諦めていない") }
        XCTAssertEqual(RegionText.abandonedInFlight, before + 1)
        signal.yield()
        await fulfillment(of: [returned], timeout: 300)   // 刺さったときの逃げ道だけ
        XCTAssertEqual(RegionText.abandonedInFlight, before)
    }

    func testAReadThatReturnsInTimeIsNotCounted() async {
        let before = RegionText.abandonedInFlight
        let outcome = await RegionText.countingAbandoned(budget: .seconds(300)) { 1 }
        guard case .value(1) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(RegionText.abandonedInFlight, before)
    }

    // MARK: - 配線

    func testTheCoverFrameReadCountsWhatItAbandons() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore/StepExecutor+VisibilityPipeline.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private func coverReadInItsOwnFrame("))
        let body = source[start.lowerBound...].prefix(1800)
        XCTAssertTrue(body.contains("RegionText.countingAbandoned("))
        XCTAssertFalse(body.contains("TaskBudget.run("))
    }

    /// 「決まらなかった」2つの出口の両方で読み直す。検証(V3)では読まない
    func testBothUndecidedExitsReadTheCoverFrameOnlyBeforeATouch() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore/StepExecutor+VisibilityPipeline.swift"), encoding: .utf8)
        let call = "if !forVerification, let cover = await coverReadInItsOwnFrame("
        for reason in ["unexplained-line", "no-cover-text-readable"] {
            let exit = try XCTUnwrap(source.range(of: "trace(.coverDrawnCheck, [\"reason\": \"\(reason)\""), reason)
            XCTAssertTrue(source[..<exit.lowerBound].suffix(250).contains(call), reason)
        }
        XCTAssertEqual(source.components(separatedBy: call).count - 1, 2)
    }
}
