// 範囲スライダーの重なったつまみ: 置いた後の読み直しが隣のつまみを読まない・ラベルの名指しがそのつまみへ寄る・動かした後の断りの文

import XCTest
@testable import FTCore

final class OverlappingSliderThumbsTests: XCTestCase {
    private let area = FTRect(x: 0, y: 500, width: 1080, height: 144)

    private func thumb(_ ref: Int, _ value: String, x: Double, y: Double = 500) -> ElementInfo {
        ElementInfo(ref: ref, type: "slider", identifier: nil, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: 144, height: 144), depth: 2)
    }

    private func reread(_ after: [ElementInfo], moving target: ElementInfo, before: [ElementInfo],
                        wanted: Double) async throws -> String? {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [after])
        return try await SliderTapPosition.rereadHeldFailure(
            driver: driver, reported: SliderValueOutcome(value: SliderValueLoop.format(wanted), steps: 1), frame: target.frame,
            area: area, identifier: nil, wanted: wanted, before: before)
    }

    /// 78-80 の [2] を 95 へ: 元の枠には [1] だけが残る
    func testRereadDoesNotReadTheNeighbourLeftInTheOldFrame() async throws {
        let before = [thumb(1, "78", x: 780), thumb(2, "80", x: 800)]
        let after = [thumb(1, "78", x: 780), thumb(2, "95", x: 940)]
        let failure = try await reread(after, moving: before[1], before: before, wanted: 95)
        XCTAssertNil(failure)
    }

    /// 本当に書き戻されたつまみは失敗のまま(横に動いただけなのでスクロールとは言わない)
    func testRereadStillReportsAThumbThatWasPutBack() async throws {
        let before = [thumb(1, "78", x: 780), thumb(2, "80", x: 800)]
        let after = [thumb(1, "78", x: 780), thumb(2, "85", x: 850)]
        let text = try await reread(after, moving: before[1], before: before, wanted: 95)
        let failure = try XCTUnwrap(text)
        XCTAssertTrue(failure.contains("reads \"85\""), failure)
        XCTAssertTrue(failure.contains("frame moved"), failure)
        XCTAssertFalse(failure.contains("scrolled"), failure)
    }

    /// 同じつまみと言えない回(枠まで同じ・本数が変わった)は失敗と言わない
    func testRereadIsSilentWhenTheThumbCannotBeIdentified() async throws {
        let same = [thumb(1, "20", x: 200), thumb(2, "20", x: 200)]
        let first = try await reread([thumb(1, "20", x: 200), thumb(2, "60", x: 600)], moving: same[0], before: same, wanted: 60)
        XCTAssertNil(first)
        let before = [thumb(1, "78", x: 780), thumb(2, "80", x: 800)]
        let second = try await reread([thumb(1, "78", x: 780)], moving: before[1], before: before, wanted: 95)
        XCTAssertNil(second)
    }

    /// Android の Compose: 名前は無名のつまみの子の文字。近い2つのつまみの中心が両方ラベルの枠に入っても、親のつまみに決まる
    func testLabelInsideAThumbNamesThatThumb() {
        func element(_ ref: Int, _ type: String, label: String? = nil, value: String? = nil, x: Double, kept: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: value, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: 500, width: 144, height: 144), depth: kept, keptDepth: kept)
        }
        let tree = [element(1, "slider", value: "20", x: 200, kept: 0), element(2, "staticText", label: "start", x: 200, kept: 1),
                    element(3, "slider", value: "26", x: 260, kept: 0), element(4, "staticText", label: "end", x: 260, kept: 1)]
        for (label, thumb) in [(1, 1), (3, 3)] {
            guard case .target(let target) = SliderTarget.resolve(tree[label], in: tree) else { return XCTFail("曖昧にした") }
            XCTAssertEqual(target.ref, thumb)
        }
        // 親がスライダーでない文字は、枠の中に2つあれば決められないまま
        let loose = [tree[0], tree[2], element(5, "staticText", label: "range", x: 230, kept: 0)]
        guard case .ambiguous = SliderTarget.resolve(loose[2], in: loose) else { return XCTFail("勝手に決めた") }
    }

    func testRefusalAfterMovingDoesNotSayNothingWasSent() {
        let text = SliderValueLoop.refusedAfterMoving(before: "20%", now: "30%", refusal: "no slider is at [3]; nothing was sent")
        XCTAssertFalse(text.contains("nothing was sent"), text)
        XCTAssertTrue(text.contains("already moved from '20%' to '30%'"), text)
        XCTAssertTrue(text.contains("no slider is at [3]"), text)
    }
}
