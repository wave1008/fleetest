// StaleFrameDetector の純ロジック(画像ハッシュ×木指紋)を検証する。デバイスに触れない。

import XCTest
@testable import FTCore

final class StaleFrameDetectorTests: XCTestCase {
    private func element(ref: Int = 1, label: String = "こんにちは") -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil,
                   placeholder: nil, enabled: true,
                   frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 0)
    }

    private let pngA = Data([0x89, 0x50, 0x4E, 0x47, 0x01])
    private let pngB = Data([0x89, 0x50, 0x4E, 0x47, 0x02])

    /// 画像・木ともに不変 → not stale
    func testUnchangedImageAndTreeIsNotStale() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element()], previous: nil).record
        let result = StaleFrameDetector.judge(png: pngA, elements: [element()], previous: baseline)
        XCTAssertFalse(result.isStale)
    }

    /// 画像はバイト同一なのに木が変わった → stale(凍結フレームの証拠)
    func testByteIdenticalImageWithChangedTreeIsStale() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")],
                                                previous: nil).record
        let result = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")],
                                              previous: baseline)
        XCTAssertTrue(result.isStale)
    }

    /// 画像が変わっていれば、木も変わっていても stale ではない(通常の画面遷移)
    func testChangedImageIsNeverStaleRegardlessOfTree() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")],
                                                previous: nil).record
        let result = StaleFrameDetector.judge(png: pngB, elements: [element(label: "B")],
                                              previous: baseline)
        XCTAssertFalse(result.isStale)
    }

    /// **record は常に最新の観測へ更新される**契約: stale と判定された直後でも、
    /// 返った record をそのまま次回の previous として使うと(木も画像も不変のまま)
    /// 2回目は「静止画面」と区別できず not stale になる(同じ凍結フレームへの注記は最初の1回だけ)
    func testConsecutiveJudgeAfterStaleDoesNotRepeatTheStaleVerdict() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")],
                                                previous: nil).record
        let first = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")],
                                             previous: baseline)
        XCTAssertTrue(first.isStale)

        let second = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")],
                                              previous: first.record)
        XCTAssertFalse(second.isStale)
    }

    /// previous が nil(初回観測)は判定材料が無いので not stale
    func testNoPreviousRecordIsNeverStale() {
        let result = StaleFrameDetector.judge(png: pngA, elements: [element()], previous: nil)
        XCTAssertFalse(result.isStale)
    }

    private func at(_ label: String, id: String? = nil, y: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "cell", identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 100, height: 20), depth: 0)
    }

    /// 足跡の差(OI-552 の測る口): 足された・消えた・枠の変わった要素を指紋と同じ欄で数え、同じ鍵は出現順に対にする
    func testTreeDiffFactsNamesAddedRemovedAndMovedElements() {
        let before = [at("A", y: 0), at("B", id: "row_b", y: 20), at("dup", y: 40), at("dup", y: 60), at("gone", y: 80)]
        let after = [at("A", y: 0), at("B", id: "row_b", y: 25.4), at("dup", y: 40), at("dup", y: 60), at("new", y: 90)]
        let facts = StaleFrameDetector.treeDiffFacts(before: before, after: after)
        XCTAssertEqual(facts["treeCount"], "5→5")
        XCTAssertEqual(facts["added"], "1: cell#|new")
        XCTAssertEqual(facts["removed"], "1: cell#|gone")
        XCTAssertEqual(facts["moved"], "1: cell#row_b|B 0,20,100,20→0,25,100,20")
    }

    /// 指紋が同じ丸め(整数)で同じなら動いたと言わない・例は上限で切り件数は全部数える
    func testTreeDiffFactsIgnoresSubPointJitterAndCapsExamples() {
        let before = (0..<5).map { at("r\($0)", y: Double($0) * 20) }
        let after = (0..<5).map { at("r\($0)", y: Double($0) * 20 + 0.3) } + (5..<10).map { at("r\($0)", y: 0) }
        let facts = StaleFrameDetector.treeDiffFacts(before: before, after: after, exampleLimit: 2)
        XCTAssertEqual(facts["moved"], "0")
        XCTAssertEqual(facts["removed"], "0")
        XCTAssertEqual(facts["added"], "5: cell#|r5 / cell#|r6")
    }
}
