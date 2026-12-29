import XCTest
@testable import FTCore

final class SliderValueTests: XCTestCase {

    // MARK: - 照合

    /// 木に出る3つの書き方(iOS の割合・Compose の小数・Android の範囲の単位)を数で比べる
    func testNumberReadsEveryNotationTheTreesUse() {
        XCTAssertEqual(SliderValueMatch.number("75%"), 75)
        XCTAssertEqual(SliderValueMatch.number("50.0"), 50)
        XCTAssertEqual(SliderValueMatch.number("50"), 50)
        XCTAssertEqual(SliderValueMatch.number("-3.5 dB"), -3.5)
        XCTAssertEqual(SliderValueMatch.number("volume 12.25"), 12.25)
        XCTAssertNil(SliderValueMatch.number("off"))
        XCTAssertNil(SliderValueMatch.number(""))
    }

    /// **丸めない**: 刻みの無いスライダーで 33.3 に止まったのを 33 と言わない(誤った緑になる)
    func testMatchDoesNotRound() {
        XCTAssertTrue(SliderValueMatch.matches(current: "75%", wanted: 75))
        XCTAssertTrue(SliderValueMatch.matches(current: "75.0", wanted: 75))
        XCTAssertFalse(SliderValueMatch.matches(current: "33.333332", wanted: 33))
        XCTAssertFalse(SliderValueMatch.matches(current: "74%", wanted: 75))
        XCTAssertFalse(SliderValueMatch.matches(current: "n/a", wanted: 0))
    }

    // MARK: - 1段ずつ

    /// 刻み 25 のスライダー: 50 → 75 は1段で着く。向きは数の大小で決まる
    func testSteppingReachesTheValueInTheRightDirection() async throws {
        var value = 50.0
        var sent: [SliderValueLoop.Step] = []
        let outcome = try await SliderValueLoop.byStepping(start: "50%", wanted: 75) { step in
            sent.append(step)
            value += step == .increment ? 25 : -25
            return SliderStepResult(performed: true, value: "\(Int(value))%")
        }
        XCTAssertEqual(outcome, SliderValueOutcome(value: "75%", steps: 1))
        XCTAssertEqual(sent, [.increment])
    }

    func testSteppingGoesDownWhenTheValueIsAbove() async throws {
        var value = 100.0
        var sent: [SliderValueLoop.Step] = []
        _ = try await SliderValueLoop.byStepping(start: "100", wanted: 25) { step in
            sent.append(step)
            value += step == .increment ? 25 : -25
            return SliderStepResult(performed: true, value: "\(Int(value))")
        }
        XCTAssertEqual(sent, [.decrement, .decrement, .decrement])
    }

    /// 今の値で既に合っていれば撃たない
    func testAlreadyAtTheValueSendsNothing() async throws {
        let outcome = try await SliderValueLoop.byStepping(start: "75.0", wanted: 75) { _ in
            XCTFail("撃った")
            return SliderStepResult(performed: true, value: nil)
        }
        XCTAssertEqual(outcome.steps, 0)
    }

    /// **またいだら止まる**(刻み 10 で 75 は無い)。またいだ事実を言う
    func testSteppingThatSkipsTheValueStopsAndSaysSo() async throws {
        var value = 50.0
        do {
            _ = try await SliderValueLoop.byStepping(start: "50%", wanted: 75) { step in
                value += step == .increment ? 10 : -10
                return SliderStepResult(performed: true, value: "\(Int(value))%")
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("'80%'") && failure.description.contains("past the value"),
                          failure.description)
        }
    }

    /// 直接置く操作が値を動かした後の送りの断りは、動かした事実を失敗文に載せる
    func testMovedBySetNoteSaysOnlyWhatMoved() {
        XCTAssertEqual(SliderValueLoop.movedBySetNote(before: "80", after: "20"),
                       " (the direct set had already moved it from '80' to '20' before the steps; it was not moved back to '80')")
        XCTAssertNil(SliderValueLoop.movedBySetNote(before: "20", after: "20"))
        XCTAssertNil(SliderValueLoop.movedBySetNote(before: "50", after: "50.0"))
        XCTAssertNil(SliderValueLoop.movedBySetNote(before: "75%", after: "75"))
        XCTAssertNil(SliderValueLoop.movedBySetNote(before: nil, after: "20"))
        XCTAssertNil(SliderValueLoop.movedBySetNote(before: "80", after: nil))
    }

    /// Android の 422 の経路がこの注記を通る(通さないと値を動かした事実が失敗文から落ちる)
    func testAndroidDriverAppendsMovedBySetNote() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/FTAndroid/AndroidDriver.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("SliderValueLoop.movedBySetNote(before: currentValue, after: set.value)"))
        XCTAssertTrue(source.contains("throw DriverError.badResponse(status: 422, body: failure.description + moved)"),
                      "the 422 body no longer carries the moved-by-set note")
    }

    /// 端で動かなくなったら止まる(範囲の外)
    func testSteppingStopsAtTheEnd() async throws {
        do {
            _ = try await SliderValueLoop.byStepping(start: "100", wanted: 150) { _ in
                SliderStepResult(performed: true, value: "100")
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("did not change"), failure.description)
        }
    }

    /// 読めなかったら次を撃たない(届いたか分からない送りを重ねない)
    func testUnreadableValueStopsWithoutAnotherStep() async throws {
        var calls = 0
        do {
            _ = try await SliderValueLoop.byStepping(start: "50", wanted: 75) { _ in
                calls += 1
                return SliderStepResult(performed: true, value: nil)
            }
            XCTFail("通った")
        } catch is SliderValueLoop.Failure {
            XCTAssertEqual(calls, 1)
        }
    }

    /// 今の値が読めないときは増やす向きを試し、読めた値から向きを決め直す(端なら反対へ)
    func testUnknownStartTriesIncrementThenFollowsTheReadValue() async throws {
        var value = 100.0
        var sent: [SliderValueLoop.Step] = []
        let outcome = try await SliderValueLoop.byStepping(start: nil, wanted: 75) { step in
            sent.append(step)
            if step == .decrement { value -= 25 }
            return SliderStepResult(performed: true, value: "\(Int(value))")
        }
        XCTAssertEqual(outcome.value, "75")
        XCTAssertEqual(sent, [.increment, .decrement])
    }

    // MARK: - 位置

    /// 刻み 25(0〜100)のスライダーを位置で合わせる。位置 p の値は 25 刻みに丸められる
    private func steppedValue(_ p: Double) -> String { "\(Int((p * 4).rounded()) * 25)%" }

    func testPositionReachesASteppedValue() async throws {
        var probes: [Double] = []
        let outcome = try await SliderValueLoop.byPosition(start: (0.5, "50%"), wanted: 75, resolution: 1.0 / 370) { p in
            probes.append(p)
            return self.steppedValue(p)
        }
        XCTAssertEqual(outcome.value, "75%")
        XCTAssertEqual(probes.first, 1, "目当ての側の端を先に読む")
        XCTAssertLessThanOrEqual(probes.count, 3, "\(probes)")
    }

    /// 刻みが目当てを飛ばすなら、1pt より狭くなる前に止まって間の値が無いことを言う(回数を数えずに終わる)
    func testPositionStopsWhenNoPositionGivesTheValue() async throws {
        var probes = 0
        do {
            _ = try await SliderValueLoop.byPosition(start: (0.5, "50%"), wanted: 60, resolution: 1.0 / 370) { p in
                probes += 1
                return self.steppedValue(p)
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("nothing in between"), failure.description)
            XCTAssertLessThan(probes, 20, "1pt の幅で止まっていない")
        }
    }

    /// 百分率で読めるスライダーへ 0〜1 の小数を渡した(作成者が 0.75 と書いた)回は、表示の数で比べると添える。
    /// 表示の数を渡して刻みに当たらない回(上の 60)には添えない
    func testAFractionForAPercentSliderSaysToPassTheShownNumber() async throws {
        do {
            _ = try await SliderValueLoop.byPosition(start: (0.5, "50%"), wanted: 0.75, resolution: 1.0 / 370) { self.steppedValue($0) }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("pass that number, not a fraction"), failure.description)
        }
        do {
            _ = try await SliderValueLoop.byPosition(start: (0.5, "50%"), wanted: 60, resolution: 1.0 / 370) { self.steppedValue($0) }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertFalse(failure.description.contains("not a fraction"), failure.description)
        }
    }

    /// XCUITest が値の無い UIAccessibilityElement としか見ないスライダー(Flutter)だけを「in-app なら合わせられる」の対象にする。
    /// RN の community slider(値の無い UIView)は in-app でも合わせられない・値の読める要素は XCUITest で合わせられる
    func testOnlyAValueLessAccessibilityElementIsTheFlutterShape() {
        func slider(_ axClass: String?, value: String?) -> ElementInfo {
            var e = ElementInfo(ref: 1, type: "other", identifier: "slider_volume", label: nil, value: value, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 48), depth: 1)
            e.axClass = axClass
            return e
        }
        XCTAssertTrue(SliderTarget.isValueLessSemanticsNode(slider("UIAccessibilityElement", value: nil)))
        XCTAssertFalse(SliderTarget.isValueLessSemanticsNode(slider("UIView", value: nil)))
        XCTAssertFalse(SliderTarget.isValueLessSemanticsNode(slider("UIAccessibilityElement", value: "50%")))
    }

    /// 刻みの無いスライダーは比例配分で1回で当たる
    func testPositionHitsAContinuousValueByInterpolation() async throws {
        var probes = 0
        let outcome = try await SliderValueLoop.byPosition(start: (0.2, "20.0"), wanted: 60, resolution: 1.0 / 370) { p in
            probes += 1
            return String(format: "%.1f", p * 100)
        }
        XCTAssertEqual(outcome.value, "60.0")
        XCTAssertEqual(probes, 2)
    }

    /// 範囲の外は目当ての側の端を読んだところで止まり、その端で止まったと言う(片側しか読んでいないので範囲は言わない)
    func testPositionOutOfRangeStops() async throws {
        do {
            _ = try await SliderValueLoop.byPosition(start: (0.5, "50%"), wanted: 120, resolution: 1.0 / 370) { p in
                self.steppedValue(p)
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("stopped at '100%'"), failure.description)
            XCTAssertTrue(failure.description.contains("beyond the slider's end"), failure.description)
        }
    }

    /// **始点が無い(帯をタップする)形で左端が当たったら、つまみを左端へ戻してから成功を言う**(両端を 0→1 の順に撃つので、
    /// 左端の値で成功を返すとつまみは右端に残っていた = RN の Android で 0 を狙って 100 のまま ✅)
    func testPositionWithoutStartLeavesTheThumbOnTheMatchingEnd() async throws {
        var probes: [Double] = []
        let outcome = try await SliderValueLoop.byPosition(start: nil, wanted: 0, resolution: 1.0 / 370) { p in
            probes.append(p)
            return self.steppedValue(p)
        }
        XCTAssertEqual(outcome.value, "0%")
        XCTAssertEqual(probes.last, 0, "最後に撃ったのが左端でない = つまみが別の所に残る: \(probes)")
    }

    /// **端を撃っても値が変わらない部品(読み取り専用の進捗バー)は「範囲の外」と言わない**(両端の同じ値を範囲と読み、
    /// 木の range の中の 50 に「outside what the slider reaches ('0' to '0')」と言っていた = Android の View・RN の進捗バー)
    func testPositionOnAPartThatDoesNotMoveSaysItDoesNotMove() async throws {
        for start in [nil, (0.5, "0")] as [(position: Double, value: String)?] {
            do {
                _ = try await SliderValueLoop.byPosition(start: start, wanted: 50, resolution: 1.0 / 370) { _ in "0" }
                XCTFail("通った")
            } catch let failure as SliderValueLoop.Failure {
                XCTAssertTrue(failure.description.contains("left the value at '0', so it does not move this way"), failure.description)
                XCTAssertFalse(failure.description.contains("outside"), failure.description)
            }
        }
    }

    /// **範囲の外は、目当てに近い端につまみを置き、そこで止まったと言う**。片側の端しか読んでいなければ範囲を「A〜B」と言わない
    /// (撃つ前の値を端と取り違えて「'50%' to '100%'」と言い、下向きでは動かした後の値でなく撃つ前の値を「止まった」と言っていた)
    func testPositionOutOfRangeNamesTheEndItRestsOn() async throws {
        var probes: [Double] = []
        do {
            _ = try await SliderValueLoop.byPosition(start: (0.5, "50%"), wanted: -10, resolution: 1.0 / 370) { p in
                probes.append(p)
                return self.steppedValue(p)
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("stopped at '0%'"), failure.description)
            XCTAssertFalse(failure.description.contains("'0%' to '50%'"), failure.description)
            XCTAssertEqual(probes.last, 0)
        }
        // 両端を読んだ形(始点なし)は範囲を言い、目当てに近い端(下)へつまみを戻す
        probes = []
        do {
            _ = try await SliderValueLoop.byPosition(start: nil, wanted: -10, resolution: 1.0 / 370) { p in
                probes.append(p)
                return self.steppedValue(p)
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("stopped at '0%'"), failure.description)
            XCTAssertTrue(failure.description.contains("'0%' to '100%'"), failure.description)
            XCTAssertEqual(probes.last, 0, "\(probes)")
        }
    }

    /// **開始の値が既に目当ての側の端なら、反対の端も読んで「範囲の外」と言う**(片側の読みだけで両端が同じ値に見え、
    /// 動く部品に「it does not move this way」と言っていた)。つまみは目当てに近い端へ撃ち直して残す
    func testPositionOutOfRangeFromTheEndItAlreadyRestsOn() async throws {
        for (start, wanted, nearEnd, shown) in [((1.0, "100%"), 120.0, 1.0, "100%"), ((0.0, "0%"), -5.0, 0.0, "0%")] as [((Double, String), Double, Double, String)] {
            var probes: [Double] = []
            do {
                _ = try await SliderValueLoop.byPosition(start: (start.0, start.1), wanted: wanted, resolution: 1.0 / 370) { p in
                    probes.append(p)
                    return self.steppedValue(p)
                }
                XCTFail("通った")
            } catch let failure as SliderValueLoop.Failure {
                XCTAssertTrue(failure.description.contains("it is outside what the slider reaches ('0%' to '100%')"), failure.description)
                XCTAssertFalse(failure.description.contains("does not move"), failure.description)
                XCTAssertTrue(failure.description.contains("stopped at '\(shown)'"), failure.description)
                XCTAssertEqual(probes, [nearEnd, 1 - nearEnd, nearEnd], "端 → 反対の端 → 近い端へ撃ち直し: \(probes)")
            }
        }
    }

    /// 端に居る開始の値でも、反対の端も同じ値なら動かない部品(両端を読んだ文)。撃った位置は 端 → 反対の端 だけ
    func testPositionFromTheEndOnAPartThatDoesNotMoveSaysSo() async throws {
        var probes: [Double] = []
        do {
            _ = try await SliderValueLoop.byPosition(start: (1.0, "100"), wanted: 120, resolution: 1.0 / 370) { p in
                probes.append(p)
                return "100"
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("moving to either end of it left the value at '100', so it does not move this way"),
                          failure.description)
            XCTAssertEqual(probes, [1, 0])
        }
    }

    // MARK: - どれを動かすか

    private func el(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, value: String? = nil,
                    x: Double = 0, width: Double = 400, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: 100, width: width, height: 48), depth: depth)
    }

    /// Flutter の Android: id は外側の入れ物、スライダーは子(値はラベル)
    func testContainerWithOneSliderMovesTheInnerSlider() {
        let container = el(1, "other", id: "slider_volume")
        let inner = el(2, "slider", label: "50%", x: 180, width: 48, depth: 2)
        guard case .target(let target) = SliderTarget.resolve(container, in: [container, inner]) else {
            return XCTFail("寄せなかった")
        }
        XCTAssertEqual(target.ref, 2)
        XCTAssertEqual(SliderTarget.currentValue(target), "50%")
    }

    /// 範囲スライダー(つまみ2つ)は撃たずに断る
    func testContainerWithTwoSlidersIsAmbiguous() {
        let container = el(1, "other", id: "range")
        let low = el(2, "slider", value: "20", x: 10, width: 48, depth: 2)
        let high = el(3, "slider", value: "80", x: 300, width: 48, depth: 2)
        guard case .ambiguous(let count, _, _) = SliderTarget.resolve(container, in: [container, low, high]) else {
            return XCTFail("断らなかった")
        }
        XCTAssertEqual(count, 2)
    }

    /// 子にスライダーが無ければそのまま(iOS の Compose・RN は other。調整できるかはブリッジが決める)
    func testOtherWithoutInnerSliderIsPassedAsIs() {
        let element = el(1, "other", id: "slider_volume", value: "50.0")
        guard case .target(let target) = SliderTarget.resolve(element, in: [element]) else { return XCTFail() }
        XCTAssertEqual(target.ref, 1)
        XCTAssertEqual(SliderTarget.currentValue(target), "50.0")
        // slider でない要素のラベルは値として読まない(ボタンのラベル等を値と取り違えない)
        XCTAssertNil(SliderTarget.currentValue(el(2, "other", label: "音量")))
    }

    // MARK: - Android で撃つ前に断る

    /// ボタン・RangeSlider(CMP の Android = other の中のつまみは staticText・範囲なし)はスライダーと読めない。
    /// View・CMP・RN(slider 型 + range)と Flutter(入れ物の中の slider)は読める(5 SUT の木の実測の形)
    func testAndroidNoSliderIsToldFromTheTree() {
        let button = el(1, "button", id: "btn_x")
        XCTAssertTrue(SliderTarget.androidHasNoSlider(element: button, target: button, in: [button]))
        let rangeSlider = el(1, "other", id: "range_slider")
        let thumbs = [el(2, "staticText", label: "範囲の先頭", x: 60, width: 18, depth: 2),
                      el(3, "staticText", label: "範囲の末尾", x: 300, width: 18, depth: 2)]
        XCTAssertTrue(SliderTarget.androidHasNoSlider(element: rangeSlider, target: rangeSlider, in: [rangeSlider] + thumbs))

        var view = el(1, "slider", id: "slider_volume", value: "50")
        view.range = "0-100"
        XCTAssertFalse(SliderTarget.androidHasNoSlider(element: view, target: view, in: [view]))
        let container = el(1, "other", id: "slider_volume")
        let inner = el(2, "slider", label: "50%", x: 180, width: 48, depth: 2)
        XCTAssertFalse(SliderTarget.androidHasNoSlider(element: container, target: container, in: [container, inner]))
        // 範囲だけを持つ要素(型は他)もスライダーと読む
        var ranged = el(2, "other", value: "3", x: 100, width: 100, depth: 2)
        ranged.range = "0-10"
        XCTAssertFalse(SliderTarget.androidHasNoSlider(element: container, target: container, in: [container, ranged]))
    }

    /// iOS はスイッチ・文字入力だけ断る。slider 型でない要素(CMP・RN の iOS のスライダーは other)は通す
    func testIOSRefusesSwitchAndTextInputButNotOtherTypedSliders() {
        for type in ["switch", "toggle", "textField", "secureTextField", "searchField", "textView"] {
            XCTAssertTrue(SliderTarget.iosHasNoSlider(target: el(1, type, id: "x", value: "0")), type)
        }
        for type in ["slider", "other", "button", "adjustable"] {
            XCTAssertFalse(SliderTarget.iosHasNoSlider(target: el(1, type, id: "x", value: "50")), type)
        }
    }

    func testOutOfRangeIsRefusedFromTheTreesRange() {
        var slider = el(1, "slider", value: "50")
        slider.range = "0-100"
        XCTAssertEqual(SliderTarget.outOfRangeRefusal(slider, wanted: 150),
                       "150 is outside what the slider reaches (0 to 100, from its range in the tree), so nothing was moved")
        XCTAssertNotNil(SliderTarget.outOfRangeRefusal(slider, wanted: -10))
        XCTAssertNil(SliderTarget.outOfRangeRefusal(slider, wanted: 100))
        XCTAssertNil(SliderTarget.outOfRangeRefusal(slider, wanted: 0))
        slider.range = "-10-10"
        XCTAssertNil(SliderTarget.outOfRangeRefusal(slider, wanted: -5))
        XCTAssertNotNil(SliderTarget.outOfRangeRefusal(slider, wanted: -11))
        XCTAssertNil(SliderTarget.outOfRangeRefusal(el(2, "slider", value: "50"), wanted: 150), "範囲の無い木では言わない")
    }

    // MARK: - 撃てなかった・木の親子に頼らない・タップで合わせる

    /// ブリッジが1段目を撃てなかったら、持っている操作を運んで止まる(Android の自前の View = 実測)
    func testNotPerformedCarriesTheNodesActions() async throws {
        do {
            _ = try await SliderValueLoop.byStepping(start: "50", wanted: 75) { _ in
                SliderStepResult(performed: false, value: "50", actions: ["ACTION_FOCUS - null"])
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            guard case .notPerformed = failure else { return XCTFail("\(failure)") }
            XCTAssertTrue(failure.description.contains("ACTION_FOCUS"), failure.description)
        }
    }

    /// 1段目で値が動かなければ別の経路へ回せるように分けて言う(iOS の in-app で SwiftUI・RN の自前の View = 実測)
    func testFirstStepThatDoesNotMoveIsReportedSeparately() async throws {
        do {
            _ = try await SliderValueLoop.byStepping(start: "50%", wanted: 75) { _ in
                SliderStepResult(performed: true, value: "50%")
            }
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            guard case .firstStepDidNotMove = failure else { return XCTFail("\(failure)") }
        }
    }

    /// iOS の in-app の Flutter: 入れ物と中のスライダーが親子で並ばない(同じ深さ)。枠の中のスライダーちょうど1つへ寄せる
    func testInnerSliderIsFoundByItsFrameWhenTheTreeDoesNotNestIt() {
        let container = el(1, "other", id: "slider_volume", x: 16, width: 370)
        let inner = el(2, "slider", value: "50%", x: 177, width: 48, depth: 1)
        guard case .target(let target) = SliderTarget.resolve(container, in: [container, inner]) else {
            return XCTFail("寄せなかった")
        }
        XCTAssertEqual(target.ref, 2)
    }

    /// 帯の上のタップで合わせる: タップした位置の値が木に出る作り(25 刻み)。撃つ x は枠の中、値は撮り直した木から読む
    func testTapPositionSetsAJumpingSlider() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        func tree(_ value: Int) -> [ElementInfo] {
            [ElementInfo(ref: 1, type: "other", identifier: "slider_volume", label: nil, value: "\(value)%", placeholder: nil,
                         enabled: true, frame: frame, depth: 1)]
        }
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [tree(50)])
        driver.afterCoordinateTap = { [unowned driver] in
            let x = driver.coordinateTaps.last!.x
            let stepped = Int(((x - frame.x) / frame.width * 4).rounded()) * 25
            driver.snapshotElements = [tree(min(100, max(0, stepped)))]
        }
        let outcome = try await SliderTapPosition.set(driver: driver, frame: frame, area: frame,
                                                      identifier: "slider_volume", current: "50%", wanted: 75, tap: driver.tap(x:y:))
        XCTAssertEqual(outcome.value, "75%")
        XCTAssertTrue(driver.coordinateTaps.allSatisfy { $0.x > frame.x && $0.x < frame.x + frame.width && $0.y == frame.centerY },
                      "\(driver.coordinateTaps)")
    }

    /// タップで値が変わらない(つまみを引かないと動かない UISlider)なら、両端を読んだところで「動かない」と言って止まる
    func testTapPositionStopsWhenTappingDoesNotMoveIt() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 459, width: 370, height: 31)
        let still = [ElementInfo(ref: 1, type: "slider", identifier: "s", label: nil, value: "50%", placeholder: nil,
                                 enabled: true, frame: frame, depth: 1)]
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [still])
        do {
            _ = try await SliderTapPosition.set(driver: driver, frame: frame, area: frame, identifier: "s", current: "50%", wanted: 75, tap: driver.tap(x:y:))
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("left the value at '50%', so it does not move this way"), failure.description)
            XCTAssertEqual(driver.coordinateTaps.count, 2, "両端を読んだところで止まる")
        }
    }

    /// 値が木に出ないスライダー(iOS の XCUITest の木の Flutter)は1回もタップせずに断る
    func testTapPositionRefusesWithoutTappingWhenTheValueIsUnreadable() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 494, width: 370, height: 48)
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [])
        do {
            _ = try await SliderTapPosition.set(driver: driver, frame: frame, area: frame, identifier: "slider_volume",
                                                current: nil, wanted: 75, tap: driver.tap(x:y:))
            XCTFail("通った")
        } catch let failure as SliderValueLoop.Failure {
            XCTAssertTrue(failure.description.contains("nothing was tapped"), failure.description)
        }
        XCTAssertTrue(driver.coordinateTaps.isEmpty, "\(driver.coordinateTaps)")
    }

    private func heldTree(_ value: String, y: Double = 473) -> [ElementInfo] {
        [ElementInfo(ref: 1, type: "slider", identifier: "s", label: nil, value: value, placeholder: nil, enabled: true,
                     frame: FTRect(x: 16, y: y, width: 370, height: 44), depth: 1)]
    }

    func testHeldFailureIsNilWhenTheValueIsStillHeld() {
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        XCTAssertNil(SliderTapPosition.heldFailure(reported: SliderValueOutcome(value: "75", steps: 1), tappedFrame: frame, area: frame,
                                                   identifier: "s", wanted: 75, settled: heldTree("75")))
    }

    func testHeldFailureNamesBothValuesWhenTheValueReverted() throws {
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        let text = try XCTUnwrap(SliderTapPosition.heldFailure(
            reported: SliderValueOutcome(value: "75", steps: 1), tappedFrame: frame, area: frame,
            identifier: "s", wanted: 75, settled: heldTree("50")))
        XCTAssertTrue(text.contains("\"75\"") && text.contains("\"50\""), text)
        XCTAssertFalse(text.contains("frame moved"), text)
    }

    func testHeldFailureMentionsTheFrameMove() throws {
        let frame = FTRect(x: 16, y: 664, width: 370, height: 44)
        let text = try XCTUnwrap(SliderTapPosition.heldFailure(
            reported: SliderValueOutcome(value: "75", steps: 1), tappedFrame: frame, area: frame,
            identifier: "s", wanted: 75, settled: heldTree("50", y: 201)))
        XCTAssertTrue(text.contains("frame moved") && text.contains("scrolled"), text)
    }

    /// Material 1.13 の Android: 本体は名前だけの slider、値は中の唯一のつまみ
    func testSliderHostWithOnlyALabelResolvesToItsThumb() {
        let host = el(1, "slider", id: "slider", label: "メディアの音量", x: 16, width: 370, depth: 1)
        let thumb = el(2, "slider", value: "8", x: 79, width: 24, depth: 2)
        guard case .target(let target) = SliderTarget.resolve(host, in: [host, thumb]) else { return XCTFail() }
        XCTAssertEqual(target.ref, 2)
        XCTAssertNil(SliderTapPosition.heldFailure(reported: SliderValueOutcome(value: "8", steps: 1), tappedFrame: thumb.frame,
                                                   area: host.frame, identifier: "slider", wanted: 8, settled: [host, thumb]))
    }

    /// 中が値を持たなければ本体のまま(Flutter の Android はラベルに値を出す)
    func testSliderHostKeepsItselfWhenTheInnerOneHasNoValue() {
        let host = el(1, "slider", label: "50%", x: 16, width: 370, depth: 1)
        let inner = el(2, "slider", x: 79, width: 24, depth: 2)
        guard case .target(let target) = SliderTarget.resolve(host, in: [host, inner]) else { return XCTFail() }
        XCTAssertEqual(target.ref, 1)
    }

    // MARK: - 範囲スライダーの名指し(OI-474)

    /// Compose Multiplatform: つまみは入れ物の兄弟(枠の中にあるだけ)・ラベルで名指す
    func testSiblingThumbsWithLabelsAreNamedByLabel() {
        let container = el(1, "other", id: "range_slider", x: 16, width: 370, depth: 2)
        let low = el(2, "slider", label: "範囲の先頭", value: "20.0", x: 79, width: 24, depth: 2)
        let high = el(3, "slider", label: "範囲の末尾", value: "80.0", x: 298, width: 24, depth: 2)
        guard case .ambiguous(_, let sliders, let areDescendants) = SliderTarget.resolve(container, in: [container, low, high]) else {
            return XCTFail("断らなかった")
        }
        XCTAssertFalse(areDescendants)
        let candidates = SliderTarget.candidates(of: sliders, areDescendants: areDescendants)
        XCTAssertEqual(candidates.map(\.label), ["範囲の先頭", "範囲の末尾"])
        XCTAssertEqual(candidates.map(\.ordinal), [nil, nil])
        XCTAssertEqual(StepExecutor.ambiguousSliderNaming(containerIdentifier: "range_slider", candidates: candidates),
                       ": \"範囲の先頭\" (now 20.0), \"範囲の末尾\" (now 80.0)")
    }

    /// `>>` は木に出した祖先の数(keptDepth)で子孫を引く。depth だけで引くと、出さなかった入れ物の中の別のスライダーを数えて
    /// 曖昧と言い、提案する `.slider[n]` の n が `>>` の数え方とずれる
    func testDescendantPoolIsTheScopePoolOfTheChildCombinator() {
        var container = el(1, "other", id: "box", depth: 1)
        container.keptDepth = 1
        var inside = el(2, "slider", label: "音量", value: "30", x: 60, width: 24, depth: 2)
        inside.keptDepth = 2
        var stranger = el(3, "slider", label: "別", value: "80", x: 300, width: 24, depth: 2)
        stranger.keptDepth = 1
        guard case .target(let target) = SliderTarget.resolve(container, in: [container, inside, stranger]) else {
            return XCTFail("`>>` の子孫は1つだけ = 曖昧ではない")
        }
        XCTAssertEqual(target.ref, 2)
    }

    /// Flutter: つまみは入れ物の子孫・ラベルは値と同じ(使えない)ので `#id >> .slider[n]` で名指す
    func testDescendantThumbsWithoutUsableLabelsAreNamedByOrdinal() {
        let container = el(1, "other", id: "range_slider", depth: 1)
        let low = el(2, "slider", label: "30%", value: "30%", x: 60, width: 24, depth: 2)
        let high = el(3, "slider", label: "80%", x: 300, width: 24, depth: 2)
        guard case .ambiguous(_, let sliders, let areDescendants) = SliderTarget.resolve(container, in: [container, low, high]) else {
            return XCTFail("断らなかった")
        }
        XCTAssertTrue(areDescendants)
        let candidates = SliderTarget.candidates(of: sliders, areDescendants: areDescendants)
        XCTAssertEqual(candidates.map(\.label), [nil, nil], "値と同じ・数字/百分率だけのラベルは使わない")
        XCTAssertEqual(candidates.map(\.ordinal), [1, 2])
        XCTAssertEqual(StepExecutor.ambiguousSliderNaming(containerIdentifier: "range_slider", candidates: candidates),
                       ": #range_slider >> .slider[1] (now 30%), #range_slider >> .slider[2] (now 80%)")
    }

    func testNothingNameableSaysSo() {
        let candidates = SliderTarget.candidates(of: [el(2, "slider", label: "30%", x: 60, width: 24, depth: 2),
                                                      el(3, "slider", label: "80%", x: 300, width: 24, depth: 2)],
                                                 areDescendants: false)
        XCTAssertTrue(StepExecutor.ambiguousSliderNaming(containerIdentifier: nil, candidates: candidates)
            .contains("none can be named by a selector"))
    }

    // MARK: - 範囲スライダーの断り

    /// ①View の RangeSlider: 外側が slider 型でも値・範囲が無く中につまみが2つなら曖昧さの断りにする
    func testValuelessOuterSliderHoldingTwoThumbsIsAmbiguous() {
        let outer = el(1, "slider", id: "range_slider", depth: 1)
        let low = el(2, "slider", label: "Range start, 20", value: "20", x: 60, width: 24, depth: 2)
        let high = el(3, "slider", label: "Range end, 80", value: "80", x: 300, width: 24, depth: 2)
        guard case .ambiguous(let count, _, _) = SliderTarget.resolve(outer, in: [outer, low, high]) else {
            return XCTFail("外側が slider 型だと子を数えずに対象にしていた")
        }
        XCTAssertEqual(count, 2)
    }

    /// 反例: 値か範囲を持つ slider は、中に別の slider が重なって見えても対象のまま
    func testOuterSliderWithAValueOrRangeIsTheTarget() {
        let withValue = el(1, "slider", id: "s", value: "50")
        let other = el(2, "slider", value: "20", x: 60, width: 24)
        let third = el(3, "slider", value: "80", x: 300, width: 24)
        guard case .target(let a) = SliderTarget.resolve(withValue, in: [withValue, other, third]) else { return XCTFail() }
        XCTAssertEqual(a.ref, 1)
        var withRange = el(4, "slider", id: "r")
        withRange.range = "0-100"
        guard case .target(let b) = SliderTarget.resolve(withRange, in: [withRange, other, third]) else { return XCTFail() }
        XCTAssertEqual(b.ref, 4)
        let lone = el(5, "slider", id: "lone")
        guard case .target(let c) = SliderTarget.resolve(lone, in: [lone]) else { return XCTFail() }
        XCTAssertEqual(c.ref, 5)
    }

    /// ②RN の Android: つまみは入れ物の兄弟でラベルが無い。候補自身の id で名指す
    func testSiblingThumbsWithOwnIdsAreNamedById() {
        let container = el(1, "other", id: "range_slider", depth: 1)
        let low = el(2, "slider", id: "range_slider_min", value: "20", x: 60, width: 24, depth: 1)
        let high = el(3, "slider", id: "range_slider_max", value: "80", x: 300, width: 24, depth: 1)
        guard case .ambiguous(_, let sliders, let areDescendants) = SliderTarget.resolve(container, in: [container, low, high]) else {
            return XCTFail("断らなかった")
        }
        let candidates = SliderTarget.candidates(of: sliders, areDescendants: areDescendants)
        XCTAssertEqual(StepExecutor.ambiguousSliderNaming(containerIdentifier: "range_slider", candidates: candidates),
                       ": #range_slider_min (now 20), #range_slider_max (now 80)")
    }

    // MARK: - `/sliderSet` の置いた値が保たれたかの読み直し

    func testRereadHeldFailureFlagsAValueTheAppWroteBack() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [heldTree("29")])
        let text = try await SliderTapPosition.rereadHeldFailure(
            driver: driver, reported: SliderValueOutcome(value: "30", steps: 1), frame: frame, area: frame, identifier: "s", wanted: 30)
        let failure = try XCTUnwrap(text)
        XCTAssertTrue(failure.contains("right after the set") && failure.contains("\"29\""), failure)
        XCTAssertTrue(driver.coordinateTaps.isEmpty, "読み直すだけで撃たない")
    }

    func testRereadHeldFailureIsNilWhenHeldOrWhenTheSliderCannotBeIdentified() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        let held = FakeAppDriver(name: "d", log: log, snapshotElements: [heldTree("30")])
        let ok = try await SliderTapPosition.rereadHeldFailure(
            driver: held, reported: SliderValueOutcome(value: "30", steps: 1), frame: frame, area: frame, identifier: "s", wanted: 30)
        XCTAssertNil(ok)
        // id が無く、置いたスライダー自身の枠でも1つに決まらない(つまみが重なる)なら確かめられない = 断らない
        let twin = [el(2, "slider", value: "20", x: 60, width: 24), el(3, "slider", value: "80", x: 60, width: 24)]
        let ambiguous = FakeAppDriver(name: "d", log: log, snapshotElements: [twin])
        let none = try await SliderTapPosition.rereadHeldFailure(
            driver: ambiguous, reported: SliderValueOutcome(value: "30", steps: 1), frame: twin[0].frame, area: frame,
            identifier: nil, wanted: 30)
        XCTAssertNil(none)
    }

    /// つまみが元の枠から去り、その枠に入れ物の中心だけが残っても、入れ物の名前を値と読まない(設定アプリの音量で 8 → 3 が赤になった)
    func testRereadHeldFailureReadsTheThumbWhenOnlyItsContainerIsLeftInTheOldFrame() async throws {
        let log = CallLog()
        func tree(_ value: String, x: Double) -> [ElementInfo] {
            [ElementInfo(ref: 1, type: "slider", identifier: "slider", label: "メディアの音量", value: nil, placeholder: nil,
                         enabled: true, frame: FTRect(x: 96, y: 500, width: 944, height: 144), depth: 1),
             ElementInfo(ref: 2, type: "slider", identifier: nil, label: nil, value: value, placeholder: nil,
                         enabled: true, frame: FTRect(x: x, y: 500, width: 144, height: 144), depth: 2)]
        }
        let old = FTRect(x: 523, y: 500, width: 144, height: 144)  // 入れ物の中心 x=568 を含む
        let area = FTRect(x: 96, y: 500, width: 944, height: 144)
        let held = FakeAppDriver(name: "d", log: log, snapshotElements: [tree("3", x: 247)])
        let ok = try await SliderTapPosition.rereadHeldFailure(
            driver: held, reported: SliderValueOutcome(value: "3", steps: 1), frame: old, area: area, identifier: nil, wanted: 3)
        XCTAssertNil(ok)
        let lost = FakeAppDriver(name: "d", log: log, snapshotElements: [tree("4", x: 302), tree("4", x: 302)])
        let failure = try await SliderTapPosition.rereadHeldFailure(
            driver: lost, reported: SliderValueOutcome(value: "3", steps: 1), frame: old, area: area, identifier: nil, wanted: 3)
        XCTAssertTrue(try XCTUnwrap(failure).contains("\"4\""), failure ?? "")
    }

    /// id がある側でも、落ち着いた後の木にそのスライダーが無い(1つに決められない)なら断らない
    func testRereadHeldFailureIsNilWhenTheIdentifiedSliderIsGoneFromTheTree() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        let gone = FakeAppDriver(name: "d", log: log, snapshotElements: [[el(9, "button", id: "other")]])
        let text = try await SliderTapPosition.rereadHeldFailure(
            driver: gone, reported: SliderValueOutcome(value: "30", steps: 1), frame: frame, area: frame, identifier: "s", wanted: 30)
        XCTAssertNil(text)
    }

    /// id がある側は入れ物の枠でなく渡された area で探す: id の要素が木に無くても、area の中に slider が1つならそれを読む(frame の外でも)
    func testRereadHeldFailureWithAnIdentifierSearchesTheWiderAreaNotTheFrame() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        let area = FTRect(x: 0, y: 0, width: 400, height: 800)
        let outside = el(7, "slider", value: "29", x: 0, width: 400)  // 中心 y=124 = frame の外・area の中
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [[outside], [outside]])
        let text = try await SliderTapPosition.rereadHeldFailure(
            driver: driver, reported: SliderValueOutcome(value: "30", steps: 1), frame: frame, area: area, identifier: "s", wanted: 30)
        let failure = try XCTUnwrap(text)
        XCTAssertTrue(failure.contains("\"29\""), failure)
    }

    /// 値が動き続けるスライダー(2回の読みが違う)は離れた理由が分からないので「保たれなかった」と言わない。落ち着いて同じ値なら言う
    func testRereadHeldFailureIsNilWhenTheValueKeepsMoving() async throws {
        let log = CallLog()
        let frame = FTRect(x: 16, y: 473, width: 370, height: 44)
        let moving = FakeAppDriver(name: "d", log: log, snapshotElements: [heldTree("41"), heldTree("42")])
        let text = try await SliderTapPosition.rereadHeldFailure(
            driver: moving, reported: SliderValueOutcome(value: "30", steps: 1), frame: frame, area: frame, identifier: "s", wanted: 30)
        XCTAssertNil(text)
        let settled = FakeAppDriver(name: "d", log: log, snapshotElements: [heldTree("29"), heldTree("29")])
        let held = try await SliderTapPosition.rereadHeldFailure(
            driver: settled, reported: SliderValueOutcome(value: "30", steps: 1), frame: frame, area: frame, identifier: "s", wanted: 30)
        XCTAssertNotNil(held)
    }

    /// 位置を答えない部品(Web の range は常に 0)を小さい値へ合わせる: 動かす前の位置を信じず、両端を読む
    func testAPartThatAlwaysReportsPositionZeroCanGoDown() async throws {
        let got = try await SliderValueLoop.byPosition(start: (0, "80"), wanted: 30, resolution: 1.0 / 300) { String(Int(($0 * 100).rounded())) }
        XCTAssertEqual(got.value, "30")
    }

    /// 位置を答えない部品でも、着いた端が目当てならそこで終える(反対の端へ動かさない)
    func testAPartThatAlwaysReportsPositionZeroStopsAtTheWantedEnd() async throws {
        var moved: [Double] = []
        let got = try await SliderValueLoop.byPosition(start: (0, "80"), wanted: 0, resolution: 1.0 / 300) {
            moved.append($0); return String(Int(($0 * 100).rounded()))
        }
        XCTAssertEqual(got.value, "0")
        XCTAssertEqual(moved, [0])
    }
}
