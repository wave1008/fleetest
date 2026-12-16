// Android の NumberPicker を合わせるホスト側のループ(`PickerValueLoop`)。ブリッジは偽(値の並びを循環/端つきで持つ)。
// 止める条件は観測できる事象だけ: 一致 / 送れなかった / 値が動かない(端) / 既出の値に戻った(一周)。

import XCTest
@testable import FTCore

final class PickerValueLoopTests: XCTestCase {

    /// values を循環(wraps)または端つきで送る偽のホイール。送った向きを記録する
    private final class FakeWheel: @unchecked Sendable {
        let values: [String]
        let wraps: Bool
        var index: Int
        private(set) var sent: [PickerValueMatch.Step] = []
        var performed = true
        var unreadable = false
        /// 一周しないホイールの端で、その向きの送りを申告せず performed:false で返す(Android の NumberPicker の実際の形)
        var refusesAtEnd = false
        init(_ values: [String], at start: Int, wraps: Bool = true) {
            self.values = values; self.index = start; self.wraps = wraps
        }
        var current: String { values[index] }
        func step(_ direction: PickerValueMatch.Step) -> PickerStepResult {
            sent.append(direction)
            guard performed else { return PickerStepResult(performed: false, value: current) }
            let next = index + (direction == .forward ? 1 : -1)
            if refusesAtEnd, !wraps, next < 0 || next >= values.count { return PickerStepResult(performed: false, value: current) }
            if wraps { index = (next + values.count) % values.count }
            else if next >= 0 && next < values.count { index = next }
            return PickerStepResult(performed: true, value: unreadable ? nil : current)
        }
    }

    private func run(_ wheel: FakeWheel, wanted: String, start: String? = nil) async throws -> PickerValueOutcome {
        try await PickerValueLoop.run(start: start ?? wheel.current, wanted: wanted) { wheel.step($0) }
    }

    private let hours = (0..<24).map { String(format: "%02d", $0) }

    /// 打って合えば送りは撃たない(1段と数える)
    func testTypingFirstStopsWhenTheTypedValueMatches() async throws {
        let wheel = FakeWheel((0..<60).map { String(format: "%02d", $0) }, at: 41)
        var typedValues: [String] = []
        let outcome = try await PickerValueLoop.typingFirst(start: "41", wanted: "10", type: { v in
            typedValues.append(v); return (true, "10")
        }, step: { wheel.step($0) })
        XCTAssertEqual(outcome, PickerValueOutcome(value: "10", steps: 1))
        XCTAssertEqual(typedValues, ["10"])
        XCTAssertTrue(wheel.sent.isEmpty, "打って合ったのに送った")
    }

    /// 打てなかった(typed:false)ら打つ前の値から送る・打っても合わなければ読み直した値から送る(段数は打った1回を含む)
    func testTypingFirstFallsBackToSteppingFromTheValueItRead() async throws {
        let refused = FakeWheel(["午前", "午後"], at: 1, wraps: false)
        let viaSteps = try await PickerValueLoop.typingFirst(start: "午後", wanted: "午前", type: { _ in (false, "午後") },
                                                             step: { refused.step($0) })
        XCTAssertEqual(viaSteps.value, "午前")
        XCTAssertEqual(viaSteps.steps, refused.sent.count, "打っていない回は打った1回を数えない")

        let wheel = FakeWheel((0..<10).map(String.init), at: 5, wraps: false)
        let corrected = try await PickerValueLoop.typingFirst(start: "2", wanted: "7", type: { _ in (true, "5") },
                                                              step: { wheel.step($0) })
        XCTAssertEqual(corrected.value, "7")
        XCTAssertEqual(wheel.sent, [.forward, .forward], "読み直した 5 から送る(打つ前の 2 からではない)")
        XCTAssertEqual(corrected.steps, 3)
    }

    /// 打った後に読めなければ送らずに止める(打つ前の値から向きを決めない)
    func testTypingFirstStopsWithoutSteppingWhenTheValueAfterTypingIsUnreadable() async throws {
        let wheel = FakeWheel((0..<10).map(String.init), at: 5, wraps: false)
        do {
            _ = try await PickerValueLoop.typingFirst(start: "2", wanted: "7", type: { _ in (true, nil) },
                                                      step: { wheel.step($0) })
            XCTFail("読めないのに成功した")
        } catch let PickerValueLoop.Failure.stopped(lastValue, _, reason) {
            XCTAssertNil(lastValue)
            XCTAssertTrue(reason.contains("after typing"), reason)
        }
        XCTAssertTrue(wheel.sent.isEmpty, "読めないまま送った")
    }

    /// 既に合っていれば打たない
    func testTypingFirstSendsNothingWhenAlreadyMatching() async throws {
        var typed = false
        let outcome = try await PickerValueLoop.typingFirst(start: "07", wanted: "7", type: { _ in typed = true; return (true, "7") },
                                                            step: { _ in XCTFail(); return PickerStepResult(performed: false, value: nil) })
        XCTAssertEqual(outcome.steps, 0)
        XCTAssertFalse(typed)
    }

    func testAlreadyMatchingSendsNothing() async throws {
        let wheel = FakeWheel(hours, at: 14)
        let outcome = try await run(wheel, wanted: "14")
        XCTAssertEqual(outcome, PickerValueOutcome(value: "14", steps: 0))
        XCTAssertEqual(wheel.sent, [])
    }

    func testStopsOnMatchGoingForwardAndBackward() async throws {
        let forward = FakeWheel(hours, at: 14)
        let forwardOutcome = try await run(forward, wanted: "17")
        XCTAssertEqual(forwardOutcome.steps, 3)
        XCTAssertEqual(forward.sent, [.forward, .forward, .forward])
        let backward = FakeWheel(hours, at: 14)
        let backwardOutcome = try await run(backward, wanted: "12")
        XCTAssertEqual(backwardOutcome.value, "12")
        XCTAssertEqual(backward.sent, [.backward, .backward])
    }

    func testNonNumericGuessesForwardAndFlipsOnceAtTheEnd() async throws {
        let months = ["Jan", "Feb", "Mar", "Apr"]
        let wheel = FakeWheel(months, at: 2, wraps: false)
        let outcome = try await run(wheel, wanted: "Jan")
        XCTAssertEqual(outcome.value, "Jan")
        XCTAssertEqual(wheel.sent, [.forward, .forward, .backward, .backward, .backward],
                       "端で動かなかったら1度だけ反対へ振る(Apr の次は動かない → 反対へ)")
    }

    /// 一周しない輪が端で「送れなかった」(performed:false = 撃っていない)と答える形でも、向きを推した回は一度だけ反対へ振る
    /// (実測・E2EX-Android の文字の値の輪: M → S が XXL で「could not scroll forward」で止まった)
    func testNonNumericFlipsOnceWhenTheEndRefusesTheStep() async throws {
        let sizes = ["S", "M", "L", "XL", "XXL"]
        let wheel = FakeWheel(sizes, at: 1, wraps: false)
        wheel.refusesAtEnd = true
        let outcome = try await run(wheel, wanted: "S")
        XCTAssertEqual(outcome.value, "S")
        XCTAssertEqual(wheel.sent, [.forward, .forward, .forward, .forward, .backward, .backward, .backward, .backward],
                       "L・XL・XXL と送り、4回目が端で断られて反対へ(XL・L・M・S)")
        // 反対の端でも見つからなければ、2度目は振らずに止まる(必ず終わる)
        let missing = FakeWheel(sizes, at: 1, wraps: false)
        missing.refusesAtEnd = true
        do {
            _ = try await run(missing, wanted: "XS")
            XCTFail("両端で止まるはず")
        } catch let failure as PickerValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("could not scroll the picker backward"), failure.description)
            XCTAssertEqual(missing.sent.count, 4 + 5, "前へ4回(最後は断られた)・後ろへ5回(最後は断られた)")
        }
    }

    func testStopsWhenTheValueDoesNotChangeAtTheEnd() async throws {
        let wheel = FakeWheel(hours, at: 22, wraps: false)
        do {
            _ = try await run(wheel, wanted: "30")   // 範囲外: 数値の向きは forward・端で止まる
            XCTFail("端で止まるはず")
        } catch let failure as PickerValueLoop.Failure {
            guard case let .stopped(last, wanted, reason) = failure else { return XCTFail() }
            XCTAssertEqual(last, "23")
            XCTAssertEqual(wanted, "30")
            XCTAssertTrue(reason.contains("did not change"), reason)
            XCTAssertEqual(wheel.sent.count, 4 + 5 + 1,
                           "逆向きを4段試して戻り(一周しない)、端で動かなかった回で止まる(数値の向きは反対へ振らない)")
        }
    }

    func testStopsAfterOneFullTurnOfAWrappingWheel() async throws {
        let wheel = FakeWheel(hours, at: 3)
        do {
            _ = try await run(wheel, wanted: "99")
            XCTFail("一周で止まるはず")
        } catch let failure as PickerValueLoop.Failure {
            guard case let .stopped(last, _, reason) = failure else { return XCTFail() }
            XCTAssertEqual(last, "23", "逆向きで一周(03 → 23)を見た後、そこから一周して戻る")
            XCTAssertTrue(reason.contains("all the way round"), reason)
            XCTAssertEqual(wheel.sent.count, 4 + 24, "逆向きの4段 + 一周 = 値の数だけ送って戻る")
        }
    }

    func testStopsWhenTheBridgeCouldNotScrollOrReadTheValue() async throws {
        let refused = FakeWheel(hours, at: 3)
        refused.performed = false
        do {
            _ = try await run(refused, wanted: "10")
            XCTFail()
        } catch let failure as PickerValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("could not scroll"), failure.description)
            XCTAssertEqual(refused.sent.count, 2,
                           "送れなかった(撃つ前に断られた = 届いていない)ら、逆向きを試すのをやめ、数値の向きで1回だけ試して止まる")
        }
        let blind = FakeWheel(hours, at: 3)
        blind.unreadable = true
        do {
            _ = try await run(blind, wanted: "10")
            XCTFail()
        } catch let failure as PickerValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("could not be read"), failure.description)
            XCTAssertEqual(blind.sent.count, 1, "読めなければ次を撃たない(届いたか分からない送りを重ねない)")
        }
    }

    /// **一周する分のホイールは逆向きで近道する**(実測: Google マップの分を 53 → 00 で後ろへ約50段・17.3 秒)
    func testAWrappingWheelTakesTheShortWayRound() async throws {
        let minutes = (0..<60).map { String(format: "%02d", $0) }
        let wheel = FakeWheel(minutes, at: 53)
        let outcome = try await run(wheel, wanted: "00")
        XCTAssertEqual(outcome.value, "00")
        XCTAssertEqual(wheel.sent, Array(repeating: .forward, count: 7), "前へ7段(53 → 59 → 00)")
    }

    /// 一周しないホイールでは試した分だけ戻る(上乗せは試した段数の往復 = 数値の向きの段数以下)
    func testANonWrappingWheelComesBackAfterTheProbe() async throws {
        let years = (2000...2060).map(String.init)
        let wheel = FakeWheel(years, at: 50, wraps: false)   // 2050 → 2010(後ろへ40段)
        let outcome = try await run(wheel, wanted: "2010")
        XCTAssertEqual(outcome.value, "2010")
        XCTAssertEqual(wheel.sent.filter { $0 == .forward }.count, 11, "前へ試すのは端(2060)までの10段 + 端で動かなかった1回")
        XCTAssertLessThanOrEqual(wheel.sent.count, 40 * 2)
    }

    func testUnknownStartStillFindsTheValue() async throws {
        let wheel = FakeWheel(hours, at: 5)
        let outcome = try await PickerValueLoop.run(start: nil, wanted: "07") { wheel.step($0) }
        XCTAssertEqual(outcome.value, "07")
    }
}
