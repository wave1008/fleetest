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
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element()], treeSource: .main, previous: nil).record
        let result = StaleFrameDetector.judge(png: pngA, elements: [element()], treeSource: .main, previous: baseline)
        XCTAssertFalse(result.isStale)
    }

    /// 画像はバイト同一なのに木が変わった → stale(凍結フレームの証拠)
    func testByteIdenticalImageWithChangedTreeIsStale() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")],
                                                treeSource: .main, previous: nil).record
        let result = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")],
                                              treeSource: .main, previous: baseline)
        XCTAssertTrue(result.isStale)
    }

    /// 画像が変わっていれば、木も変わっていても stale ではない(通常の画面遷移)
    func testChangedImageIsNeverStaleRegardlessOfTree() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")],
                                                treeSource: .main, previous: nil).record
        let result = StaleFrameDetector.judge(png: pngB, elements: [element(label: "B")],
                                              treeSource: .main, previous: baseline)
        XCTAssertFalse(result.isStale)
    }

    /// **record は常に最新の観測へ更新される**契約: stale と判定された直後でも、
    /// 返った record をそのまま次回の previous として使うと(木も画像も不変のまま)
    /// 2回目は「静止画面」と区別できず not stale になる(同じ凍結フレームへの注記は最初の1回だけ)
    func testConsecutiveJudgeAfterStaleDoesNotRepeatTheStaleVerdict() {
        let baseline = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")],
                                                treeSource: .main, previous: nil).record
        let first = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")],
                                             treeSource: .main, previous: baseline)
        XCTAssertTrue(first.isStale)

        let second = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")],
                                              treeSource: .main, previous: first.record)
        XCTAssertFalse(second.isStale)
    }

    /// 木の出どころが替わっただけの回は、中身が違っても古いと言わない。間に別の出どころを挟んでも、
    /// 同じ出どころ同士の変化は古いと言う
    func testTreesAreComparedOnlyWithinTheSameSource() {
        let main = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")], treeSource: .main, previous: nil).record
        let consulted = StaleFrameDetector.judge(png: pngA, elements: [element(label: "B")], treeSource: .xcuitest, previous: main)
        XCTAssertFalse(consulted.isStale)

        let mainAgain = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")], treeSource: .main,
                                                 previous: consulted.record)
        XCTAssertFalse(mainAgain.isStale)
        XCTAssertTrue(StaleFrameDetector.judge(png: pngA, elements: [element(label: "C")], treeSource: .main,
                                               previous: mainAgain.record).isStale)
        XCTAssertTrue(StaleFrameDetector.judge(png: pngA, elements: [element(label: "C")], treeSource: .xcuitest,
                                               previous: mainAgain.record).isStale)
    }

    /// 絵が変わったら、今回読まなかった出どころの指紋も捨てる(前の絵の木と比べると、普通の画面遷移を古いと言う)
    func testAChangedImageDropsTheOtherSourcesBaseline() {
        let first = StaleFrameDetector.judge(png: pngA, elements: [element(label: "A")], treeSource: .xcuitest, previous: nil).record
        let moved = StaleFrameDetector.judge(png: pngB, elements: [element(label: "B")], treeSource: .main, previous: first).record
        XCTAssertFalse(StaleFrameDetector.judge(png: pngB, elements: [element(label: "C")], treeSource: .xcuitest,
                                                previous: moved).isStale)
    }

    /// 主ドライバの画面に WebView が現れた・消えたのに絵が同じなら古い(委譲へ替わる遷移は木どうしを比べられない)。
    /// 同じ WebView の画面が読めたり読めなかったりする間は古いと言わない
    func testAWebViewAppearingAcrossTheDelegationIsAScreenChange() {
        func judge(_ type: String, _ source: StaleFrameDetector.TreeSource, _ previous: StaleFrameDetector.Record?)
            -> (record: StaleFrameDetector.Record, isStale: Bool) {
            StaleFrameDetector.judge(png: pngA, elements: [ElementInfo(ref: 1, type: type, identifier: nil, label: "A", value: nil,
                placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 0, width: 9, height: 9), depth: 0)],
                treeSource: source, previous: previous)
        }
        let native = judge("button", .main, nil).record
        let entered = judge("staticText", .delegated, native)
        XCTAssertTrue(entered.isStale)
        // 間に照会(WebView が居るかを言わない)を挟んでも覚えている
        XCTAssertTrue(judge("staticText", .delegated, judge("button", .xcuitest, native).record).isStale)
        XCTAssertFalse(judge("webView", .main, entered.record).isStale)
        XCTAssertFalse(judge("staticText", .delegated, judge("webView", .main, nil).record).isStale)
        XCTAssertTrue(judge("button", .main, judge("staticText", .delegated, nil).record).isStale)
    }

    /// WebView を XCUITest へ委譲した主ドライバの snapshot は、主ドライバの木とも照会した木とも別の出どころ
    func testDelegatedSnapshotsAreTheirOwnSource() {
        func source(_ path: String?) -> StaleFrameDetector.TreeSource {
            .init(ofMainDriver: SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1, height: 1),
                                                 elements: [], truncatedCount: 0, webViewPath: path))
        }
        XCTAssertEqual(source(WebViewPath.delegated), .delegated)
        XCTAssertEqual(source(WebViewPath.delegatedEmpty), .delegated)
        XCTAssertEqual(source(WebViewPath.domUnread), .main)
        XCTAssertEqual(source(nil), .main)
    }

    /// previous が nil(初回観測)は判定材料が無いので not stale
    func testNoPreviousRecordIsNeverStale() {
        let result = StaleFrameDetector.judge(png: pngA, elements: [element()], treeSource: .main, previous: nil)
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

    /// 対象と無関係な行が足されただけでは「絵が古い」と言わない。対象が新しい・消えた・動いた要素があるときは今までどおり
    /// 対象に重なる物が足された(覆いが出た)・値が変わった木は「足されただけ」ではない
    func testAddedCoverOrChangedValueIsNotOnlyAdded() {
        func el(_ ref: Int, _ label: String, _ y: Double, _ height: Double, value: String? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: "other", identifier: nil, label: label, value: value, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 400, height: height), depth: 1)
        }
        let title = el(1, "注文", 100, 40)
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(title, before: [title], after: [title, el(2, "行", 200, 40)]))
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(title, before: [title], after: [title, el(2, "覆い", 0, 800)]))
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(el(1, "欄", 100, 40, value: "a"), before: [el(1, "欄", 100, 40)],
                                                                after: [el(1, "欄", 100, 40, value: "a"), el(2, "消去", 200, 40)]))
    }

    /// 一覧の外へ丸ごと出た行(描かれていない)が木では対象の枠に重なっていても「足されただけ」。一覧の中で重なる行は覆い
    func testARowOutsideItsListIsNotDrawnOverTheTarget() {
        func el(_ ref: Int, _ label: String, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: "other", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true, frame: frame,
                        depth: depth, scrollable: scrollable)
        }
        let title = el(1, "見出し", FTRect(x: 16, y: 34, width: 139, height: 24), depth: 1)
        func list(_ top: Double) -> ElementInfo { el(2, "", FTRect(x: 0, y: top, width: 402, height: 840 - top), depth: 1, scrollable: true) }
        let row = el(3, "投稿 07", FTRect(x: 0, y: 52, width: 402, height: 56), depth: 2)
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(title, before: [title, list(266)], after: [title, list(266), row]))
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(title, before: [title, list(266), row], after: [title, list(266)]))
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(title, before: [title, list(0)], after: [title, list(0), row]))
    }

    func testRowsOnlyCameOrWent() {
        func row(_ ref: Int, _ label: String, y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 200, height: 40), depth: 1)
        }
        let target = row(1, "プロフィール見出し", y: 60), a = row(2, "投稿 05", y: 300), b = row(3, "投稿 06", y: 340)
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [target, a], after: [row(7, "プロフィール見出し", y: 60), a, b]))
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [target, a, b], after: [target, a]), "行が消えただけ")
        var changed = a; changed.value = "3"
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [target, a], after: [target, changed, b]), "ほかの要素の値")
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [a], after: [target, a]), "対象が新しい")
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [target, a], after: [target, b]), "行が別の行に替わった")
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [target, a], after: [target, row(2, "投稿 05", y: 280), b]), "動いた要素がある")
        XCTAssertFalse(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(target, before: [row(1, "プロフィール見出し", y: 90)], after: [target]), "対象が動いた")
        // 呼び手が削られた枠を戻した後の対象(同じ ref・木とは違う枠)でも、木の枠で照合する
        var restored = target; restored.frame.height = 48
        XCTAssertTrue(StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget(restored, before: [target, a], after: [target, a, b]), "戻した枠")
    }
}
