// ft_batch で次の手も setPickerValue の iOS の手は落ち着き確認を省く(`StepExecutor.nextStepSetsPicker`)。Android は送った段の後に必ず読み、
// 既定(DSL)は省かない

import XCTest
@testable import FTCore

final class PickerSettleBetweenPickersTests: XCTestCase {

    private func wheel(_ ref: Int, value: String) -> ElementInfo {
        ElementInfo(ref: ref, type: "pickerWheel", identifier: "hour", label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: 100, width: 100, height: 40), depth: 1)
    }

    /// 撃った後に何回読んだか(1回目は解決の読み)
    private func readsAfterSending(isAndroid: Bool, nextIsPicker: Bool, steps: Int = 0) async -> (Int, StepOutcome) {
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[wheel(1, value: "14")]])
        primary.pickerSteps = steps
        let executor = StepExecutor(driver: primary, isAndroid: isAndroid, tunables: RunTunables())
        executor.nextStepSetsPicker = nextIsPicker
        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "hour"), text: "19"))
        return (primary.snapshotCallCount - 1, outcome)
    }

    func testIOSSkipsTheSettleWhenAPickerFollows() async {
        let (reads, outcome) = await readsAfterSending(isAndroid: false, nextIsPicker: true)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(reads, 0, "次の手が自分で読む")
    }

    func testIOSSettlesWhenNoPickerFollows() async {
        let (reads, _) = await readsAfterSending(isAndroid: false, nextIsPicker: false)
        XCTAssertGreaterThanOrEqual(reads, 2, "静止を2回の読みで確かめる")
    }

    /// Android は省かない(1段ずつ送って隣の輪を繰りうる = `PickerCarryRepair` が読んだ木で戻す)。段を送らなかった回も整定する
    func testAndroidDoesNotSkip() async {
        let (sent, _) = await readsAfterSending(isAndroid: true, nextIsPicker: true, steps: 1)
        XCTAssertGreaterThanOrEqual(sent, 1)
        let (unsent, _) = await readsAfterSending(isAndroid: true, nextIsPicker: true, steps: 0)
        XCTAssertGreaterThanOrEqual(unsent, 2, "Android へ省きを広げない")
    }

    private func wheelAt(_ ref: Int, id: String? = nil, y: Double, value: String) -> ElementInfo {
        ElementInfo(ref: ref, type: "pickerWheel", identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y, width: 100, height: 40), depth: 1)
    }

    /// 前の手が落ち着き確認を省いた後、解決の木の輪の並びが変わっていたら(止まり切る前の木)、落ち着いてから解決し直す =
    /// 序数のセレクタが一時的に挟まった輪を回さない
    func testAChangedWheelLayoutIsResolvedAgainAfterSettling() async {
        let a = wheelAt(1, y: 100, value: "1"), b = wheelAt(2, y: 200, value: "2")
        let transient = wheelAt(3, y: 150, value: "x")
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[a, b], [a, transient, b], [a, b]])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        var first = FlowLocator(type: "pickerWheel"); first.index = 0
        var second = FlowLocator(type: "pickerWheel"); second.index = 1
        executor.nextStepSetsPicker = true
        _ = await executor.execute(FlowStep(action: "setPickerValue", locator: first, text: "5"))
        executor.nextStepSetsPicker = false
        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: second, text: "7"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(primary.lastPickerSet?.frame, b.frame, "挟まった輪でなく、落ち着いた木の2本目を回す")
    }

    /// 落ち着き確認を省いて続いた手の間に、どの手も合わせていない輪が変わったら、最後の手が言う(省いた手は自分の後を見ない)
    func testTheLastPickerSaysWhatChangedDuringTheRun() async {
        let before = [wheelAt(1, id: "hour", y: 100, value: "14"), wheelAt(2, id: "minute", y: 200, value: "00"),
                      wheelAt(3, id: "day", y: 300, value: "1")]
        let after = [wheelAt(1, id: "hour", y: 100, value: "19"), wheelAt(2, id: "minute", y: 200, value: "00"),
                     wheelAt(3, id: "day", y: 300, value: "2")]
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, after])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        executor.nextStepSetsPicker = true
        _ = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "hour"), text: "19"))
        executor.nextStepSetsPicker = false
        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "minute"), text: "30"))
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("another picker wheel changed during these picker steps: \"1\" → \"2\""), note)
        XCTAssertFalse(note.contains("\"14\" → \"19\""), "合わせた輪は言わない: \(note)")
    }

    /// 既定は省かない(DSL は使わない。ft_batch だけが手ごとに置く)
    func testTheDefaultExecutorDoesNotSkip() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]]),
                                    isAndroid: false, tunables: RunTunables())
        XCTAssertFalse(executor.nextStepSetsPicker)
    }

    // MARK: 連続の間の変化(`PickerValueMatch.runWheelChanges`)

    private func w(_ y: Double, _ value: String, dy: Double = 0) -> ElementInfo {
        ElementInfo(ref: Int(y), type: "pickerWheel", identifier: nil, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y + dy, width: 100, height: 40), depth: 1)
    }

    /// 前の手で合わせた輪が後の手で動いたら、頼んだ値からの変化として言う(合わせた輪を一律に外さない)
    func testAWheelSetEarlierAndMovedLaterIsReported() {
        let base = [w(100, "14"), w(200, "00"), w(300, "1")]
        let final = [w(100, "20"), w(200, "30"), w(300, "1")]
        let changes = PickerValueMatch.runWheelChanges(base: base, final: final, set: [(w(100, "").frame, "19")],
                                                       excluding: w(200, "").frame)
        XCTAssertEqual(changes.map { "\($0.before)→\($0.after)" }, ["19→20"])
    }

    /// 合わせたとおりの輪・最後の手の輪・変わらない輪は言わず、合わせていない輪の変化は最初の木の値から言う
    func testOnlyUnrequestedChangesAreReported() {
        let base = [w(100, "14"), w(200, "00"), w(300, "1")]
        let final = [w(100, "19"), w(200, "30"), w(300, "2")]
        let changes = PickerValueMatch.runWheelChanges(base: base, final: final, set: [(w(100, "").frame, "19")],
                                                       excluding: w(200, "").frame)
        XCTAssertEqual(changes.map { "\($0.before)→\($0.after)" }, ["1→2"])
    }

    /// 途中でページが動いても(輪がまとめて平行移動)、最初の木の座標へ写して同じ輪を突き合わせる
    func testAPageShiftKeepsTheWheelsMatched() {
        let base = [w(100, "14"), w(200, "00"), w(300, "1")]
        let moved = [w(100, "19", dy: 50), w(200, "30", dy: 50), w(300, "1", dy: 50)]
        let lastTarget = PickerValueMatch.frameInBase(w(200, "", dy: 50).frame, base: base, tree: moved)
        XCTAssertEqual(lastTarget, w(200, "").frame)
        let changes = PickerValueMatch.runWheelChanges(base: base, final: moved, set: [(w(100, "").frame, "19")], excluding: lastTarget)
        XCTAssertTrue(changes.isEmpty, "\(changes)")
    }
}
