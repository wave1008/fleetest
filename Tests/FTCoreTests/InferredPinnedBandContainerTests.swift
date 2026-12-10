import XCTest
@testable import FTCore

/// 推定する貼り付く見出しの帯は、容器の中に居る文字だけ(容器の真下の文字を列に貼り付いた帯と読まない)
final class InferredPinnedBandContainerTests: XCTestCase {
    private func el(_ ref: Int, label: String?, _ f: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true, frame: f, depth: 1)
    }

    /// 横に送るタブの列(高さ 144)の真下(gap 144)の高さ 153 の文字: gap <= 文字の高さ でも容器の外
    func testTextJustBelowAShortContainerIsNotAPinnedBand() {
        let container = FTRect(x: 156, y: 645, width: 2700, height: 144)
        let target = el(1, label: "tab", FTRect(x: 300, y: 660, width: 96, height: 100))
        let below = el(2, label: "content", FTRect(x: 156, y: 789, width: 342, height: 153))
        XCTAssertNil(TapTargetGeometry.inferredPinnedBand(below, over: target, in: container))
    }

    /// 容器の上端に居る文字(Flutter の貼り付く見出し)は今までどおり帯に広げる
    func testTextInsideTheContainerTopStillInfersTheBand() {
        let container = FTRect(x: 0, y: 100, width: 400, height: 600)
        let target = el(1, label: "row", FTRect(x: 0, y: 200, width: 100, height: 40))
        let header = el(2, label: "header", FTRect(x: 16, y: 120, width: 83, height: 20))
        let band = TapTargetGeometry.inferredPinnedBand(header, over: target, in: container)
        XCTAssertEqual(band, FTRect(x: 0, y: 100, width: 400, height: 60))
    }
}
