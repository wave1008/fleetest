// 待ちのループの締め切り延長の判定(`GuardDeadlineExtension.decide`)。評価順は ①撮り直し → ②起動直後の門 → ③ガード評価の所要。
import XCTest
@testable import FTCore

final class GuardDeadlineExtensionTests: XCTestCase {

    private func decide(mayRetake: Bool = true, freshRetryArmable: Bool = false,
                        firstFrameExtended: Bool = false, firstFrameBlankObserved: Bool = false,
                        guardCostExtended: Bool = false, isFirstLook: Bool = false,
                        hasLastOcclusion: Bool = true, stepTimeoutSeconds: Double = 5) -> GuardDeadlineExtension.Decision {
        GuardDeadlineExtension.decide(
            mayRetake: mayRetake, freshRetryArmable: freshRetryArmable,
            firstFrameExtended: firstFrameExtended, firstFrameBlankObserved: firstFrameBlankObserved,
            guardCostExtended: guardCostExtended, isFirstLook: isFirstLook,
            hasLastOcclusion: hasLastOcclusion, stepTimeoutSeconds: stepTimeoutSeconds)
    }

    func testNothingToExtendByDefault() {
        XCTAssertEqual(decide(), .none)
    }

    func testFreshRetakeWhenArmable() {
        XCTAssertEqual(decide(freshRetryArmable: true), .freshRetake)
        // 覆いが無くても撮り直しは延長する(失敗と決める前の確かめ)
        XCTAssertEqual(decide(freshRetryArmable: true, hasLastOcclusion: false), .freshRetake)
    }

    func testFirstFramePendingNeedsBlankObservedAndOcclusionAndNotYetExtended() {
        XCTAssertEqual(decide(firstFrameBlankObserved: true), .firstFramePending)
        XCTAssertEqual(decide(firstFrameBlankObserved: true, hasLastOcclusion: false), .none)
        XCTAssertEqual(decide(firstFrameExtended: true, firstFrameBlankObserved: true), .none)
        XCTAssertEqual(decide(firstFrameBlankObserved: false), .none)
    }

    func testGuardCostNeedsTheFirstEvaluationAndAPositiveTimeout() {
        XCTAssertEqual(decide(isFirstLook: true), .guardCost)
        XCTAssertEqual(decide(isFirstLook: false), .none)
        XCTAssertEqual(decide(guardCostExtended: true, isFirstLook: true), .none)
        XCTAssertEqual(decide(isFirstLook: true, hasLastOcclusion: false), .none)
        XCTAssertEqual(decide(isFirstLook: true, stepTimeoutSeconds: 0), .none, "timeout 0 は初回1回だけの意味")
    }

    func testNothingIsExtendedWhenTheCommandBudgetIsSpent() {
        XCTAssertEqual(decide(mayRetake: false, freshRetryArmable: true, firstFrameBlankObserved: true,
                              isFirstLook: true), .none)
    }

    /// 順番: ① が使えれば ② ③ の条件も満たしていても ① を返す。① が使えなければ ② が ③ に先立つ
    func testOrderIsFreshRetakeThenFirstFrameThenGuardCost() {
        XCTAssertEqual(decide(freshRetryArmable: true, firstFrameBlankObserved: true, isFirstLook: true), .freshRetake)
        XCTAssertEqual(decide(freshRetryArmable: false, firstFrameBlankObserved: true, isFirstLook: true), .firstFramePending)
        XCTAssertEqual(decide(firstFrameExtended: true, firstFrameBlankObserved: true, isFirstLook: true), .guardCost)
    }

    /// 枠だけで決めた赤(画面の外)の後の、最初の絵の判定は1回目。絵の判定が2回目になれば1回目ではない
    func testTheFirstPictureVerdictAfterAnOffscreenOneIsStillTheFirstLook() {
        var tally = GuardEvalTally()
        tally.begin(); tally.recordRed(stage: "offscreen", ms: 0, judgedPicture: false)
        XCTAssertTrue(tally.isFirstLook, "1回だけの評価は、絵を見ていなくても1回目")
        tally.begin(); tally.recordRed(stage: "offscreen", ms: 0, judgedPicture: false)
        XCTAssertFalse(tally.isFirstLook, "絵を見ない赤の繰り返しは延ばさない")
        tally.begin(); tally.recordRed(stage: "fmRed", ms: 7906, judgedPicture: true)
        XCTAssertTrue(tally.isFirstLook)
        XCTAssertEqual(tally.facts, ["evaluations": "3", "firstRed": "#1 offscreen 0ms (no picture)", "lastRed": "#3 fmRed 7906ms"])
        tally.begin(); tally.recordRed(stage: "fmRed", ms: 100, judgedPicture: true)
        XCTAssertFalse(tally.isFirstLook, "絵の判定が2回目なら延ばさない")
    }

    /// 赤にならない評価(古い絵の見送り)の後の最初の絵の赤も1回目。絵を見た赤の後の枠だけの赤は1回目にしない
    func testStaleEvaluationsDoNotUseUpTheFirstLook() {
        var tally = GuardEvalTally()
        tally.begin()
        tally.begin(); tally.recordRed(stage: "fmRed", ms: 6000, judgedPicture: true)
        XCTAssertTrue(tally.isFirstLook)
        tally.begin(); tally.recordRed(stage: "offscreen", ms: 0, judgedPicture: false)
        XCTAssertFalse(tally.isFirstLook)
    }
}
