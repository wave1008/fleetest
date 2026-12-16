// DSL の setPickerValue(`StepExecutor` の action)。対象は pickerWheel 1本・値が空・型違い・複数本は撃たずに断る。
// 撃つときは座標系の違うブリッジ間で通じる frame を渡し、501 は typeDriver(XCUITest)へ回す(pinch と同じ)。

import XCTest
@testable import FTCore

extension StepExecutorTests {

    private func wheelElement(_ ref: Int, id: String, value: String?, y: Double, type: String = "pickerWheel") -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y, width: 100, height: 40), depth: 1)
    }

    func testSetPickerValuePassesFrameAndCurrentValue() async throws {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log,
                                    snapshotElements: [[wheelElement(1, id: "hour", value: "14時", y: 100)]])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())

        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "hour"), text: "19"))

        guard case .passed = outcome.status else { return XCTFail("passed を期待: \(outcome.status)") }
        XCTAssertEqual(primary.lastPickerSet?.value, "19")
        XCTAssertEqual(primary.lastPickerSet?.currentValue, "14時")
        XCTAssertEqual(primary.lastPickerSet?.frame, FTRect(x: 20, y: 100, width: 100, height: 40))
        // 頼んだ値と一致した確認文は警告(driverFallback)に載せない
        XCTAssertFalse(outcome.driverFallback?.contains("now reads") == true, outcome.driverFallback ?? "nil")
    }

    func testSetPickerValueRefusesANonPickerWheelWithoutSending() async throws {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log,
                                    snapshotElements: [[wheelElement(1, id: "hour", value: nil, y: 100, type: "datePicker")]])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())

        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "hour"), text: "19"))

        guard case .failed(let message) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(message.contains("needs a pickerWheel") && message.contains("datePicker"), message)
        XCTAssertNil(primary.lastPickerSet)
    }

    func testSetPickerValueRefusesSeveralWheelsAndEmptyValue() async throws {
        let log = CallLog()
        let two = [wheelElement(1, id: "w", value: "1", y: 100), wheelElement(2, id: "w", value: "2", y: 200)]
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [two])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())

        let ambiguous = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "w"), text: "9"))
        guard case .failed(let message) = ambiguous.status else { return XCTFail("failed を期待") }
        XCTAssertTrue(message.contains("matches 2 picker wheels"), message)

        let empty = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "w"), text: " "))
        guard case .failed(let emptyMessage) = empty.status else { return XCTFail("failed を期待") }
        XCTAssertTrue(emptyMessage.contains("non-empty value"), emptyMessage)
        XCTAssertNil(primary.lastPickerSet, "断った回は何も撃たない")
    }

    /// 序数で1本を選んだセレクタは、ホイールが複数あっても断らない(実測: `.pickerWheel[1]` まで「2本に当たる」で断っていた)
    func testSetPickerValueAcceptsAnIndexedSelectorAmongSeveralWheels() async throws {
        let log = CallLog()
        let two = [wheelElement(1, id: "w", value: "9", y: 100), wheelElement(2, id: "w", value: "30", y: 200)]
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [two])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        var second = FlowLocator(id: "w")
        second.index = 1
        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: second, text: "45"))
        guard case .passed = outcome.status else { return XCTFail("passed を期待: \(outcome.status)") }
        XCTAssertEqual(primary.lastPickerSet?.currentValue, "30", "2本目のホイールを回す")
    }

    /// 時 19・分 10 の時刻ピッカー。輪の枠の中に隣の行(時は 18 / 20・分は 09 / 11)が見えている。`refBase` で木ごとに ref をずらす
    private func timePicker(hour: String, minute: String, refBase: Int, hourRows: [String] = ["18", "20"],
                            minuteRows: [String] = ["09", "11"]) -> [ElementInfo] {
        func row(_ ref: Int, _ label: String, y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 20, y: y, width: 100, height: 10), depth: 2)
        }
        return [wheelElement(refBase + 1, id: "w", value: hour, y: 100),
                row(refBase + 2, hourRows[0], y: 100), row(refBase + 3, hourRows[1], y: 130),
                wheelElement(refBase + 4, id: "w", value: minute, y: 200),
                row(refBase + 5, minuteRows[0], y: 200), row(refBase + 6, minuteRows[1], y: 230)]
    }

    private var minuteWheel: FlowLocator {
        var minute = FlowLocator(id: "w")
        minute.index = 1
        return minute
    }

    /// 分を回したら時が1行(19 → 18)動いた: Android は直後に読んだ木の ref で 19 へ戻して注記する
    func testSetPickerValueSetsTheCarriedWheelBackOnAndroid() async throws {
        let before = timePicker(hour: "19", minute: "10", refBase: 0)
        let carried = timePicker(hour: "18", minute: "45", refBase: 10, hourRows: ["17", "19"], minuteRows: ["44", "46"])
        let fixed = timePicker(hour: "19", minute: "45", refBase: 20, minuteRows: ["44", "46"])
        let android = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried, carried, fixed])
        let outcome = await StepExecutor(driver: android, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        guard case .passed = outcome.status else { return XCTFail("passed を期待: \(outcome.status)") }
        XCTAssertEqual(android.pickerSets.map(\.value), ["45", "19"])
        XCTAssertEqual(android.pickerSets.last?.ref, 11, "戻すときの ref は合わせた直後に読んだ木のもの")
        XCTAssertTrue(outcome.driverFallback?.contains("set back: \"18\" → \"19\"") == true, outcome.driverFallback ?? "nil")
        XCTAssertFalse(outcome.driverFallback?.contains("changed while turning") == true, outcome.driverFallback ?? "nil")
    }

    /// 整定を省いた回(settle: false)も Android で段を送ったら1回読んで戻す(読まないとずらした値のまま緑)
    func testSetPickerValueSetsTheCarriedWheelBackEvenWithoutSettle() async throws {
        let before = timePicker(hour: "19", minute: "10", refBase: 0)
        let carried = timePicker(hour: "18", minute: "45", refBase: 10, hourRows: ["17", "19"], minuteRows: ["44", "46"])
        let fixed = timePicker(hour: "19", minute: "45", refBase: 20, minuteRows: ["44", "46"])
        let android = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried, carried, fixed])
        var step = FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45")
        step.settle = false
        let outcome = await StepExecutor(driver: android, isAndroid: true, tunables: RunTunables()).execute(step)
        guard case .passed = outcome.status else { return XCTFail("passed を期待: \(outcome.status)") }
        XCTAssertEqual(android.pickerSets.map(\.value), ["45", "19"])
    }

    /// 1行の移動でない変化(日の詰め 31 → 28・連動する輪の入れ替え)は戻さず、事実だけ注記する(赤にしない)
    func testSetPickerValueLeavesAChangeThatIsNotOneRowAndOnlyNotesIt() async throws {
        let before = timePicker(hour: "31", minute: "10", refBase: 0, hourRows: ["30", "01"])
        let clamped = timePicker(hour: "28", minute: "45", refBase: 10, hourRows: ["27", "01"])
        let android = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, clamped])
        let outcome = await StepExecutor(driver: android, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        guard case .passed = outcome.status else { return XCTFail("passed を期待: \(outcome.status)") }
        XCTAssertEqual(android.pickerSets.map(\.value), ["45"], "戻さない")
        XCTAssertTrue(outcome.driverFallback?.contains("changed while turning this one: \"31\" → \"28\"") == true,
                      outcome.driverFallback ?? "nil")
    }

    /// iOS は値を直接置くので戻さず注記だけ。送っていない回(0 段)は見ない
    func testSetPickerValueOnlyNotesOnIOSAndIgnoresAZeroStepTurn() async throws {
        let before = timePicker(hour: "19", minute: "10", refBase: 0)
        let carried = timePicker(hour: "18", minute: "45", refBase: 10)
        let ios = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried])
        let warned = await StepExecutor(driver: ios, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        XCTAssertEqual(ios.pickerSets.map(\.value), ["45"], "iOS は戻さない")
        XCTAssertTrue(warned.driverFallback?.contains("changed while turning this one: \"19\" → \"18\"") == true,
                      warned.driverFallback ?? "nil")

        let still = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried])
        still.pickerSteps = 0
        let quiet = await StepExecutor(driver: still, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        XCTAssertEqual(still.pickerSets.map(\.value), ["45"])
        XCTAssertFalse(quiet.driverFallback?.contains("picker wheel") == true, quiet.driverFallback ?? "nil")
    }

    /// 戻そうとした輪が戻らなかったら赤(ツールがずらした値のまま緑にしない)
    func testSetPickerValueFailsWhenTheMovedWheelCouldNotBeSetBack() async throws {
        let before = timePicker(hour: "19", minute: "10", refBase: 0)
        let carried = timePicker(hour: "18", minute: "45", refBase: 10, hourRows: ["17", "19"])
        let android = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried])
        android.pickerError = nil
        let outcome = await StepExecutor(driver: android, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        guard case .failed(let message) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(message.contains("\"19\" is now \"18\""), message)
        XCTAssertEqual(android.pickerSets.map(\.value), ["45", "19", "19"], "戻らなかった輪は上限(2回)まで試す")
    }

    /// 戻した輪につられて合わせた輪が外れたら赤(頼まれた値になっていない)。注記は失敗にも残す
    func testSetPickerValueFailsWhenSettingTheOtherWheelBackMovesTheTarget() async throws {
        let before = timePicker(hour: "19", minute: "10", refBase: 0)
        let carried = timePicker(hour: "18", minute: "45", refBase: 10, hourRows: ["17", "19"])
        let moved = timePicker(hour: "19", minute: "44", refBase: 20)
        let android = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried, carried, moved])
        let outcome = await StepExecutor(driver: android, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        guard case .failed(let message) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(message.contains("changed it to \"44\""), message)
        XCTAssertTrue(outcome.driverFallback?.contains("set back") == true, outcome.driverFallback ?? "nil")
    }

    /// 戻した後に合わせた輪を読み直せなければ赤(頼まれた値か確かめられていない = 緑にしない)
    func testSetPickerValueFailsWhenTheTargetCannotBeReadAfterSettingBack() async throws {
        let before = timePicker(hour: "19", minute: "10", refBase: 0)
        let carried = timePicker(hour: "18", minute: "45", refBase: 10, hourRows: ["17", "19"])
        let hourOnly = Array(timePicker(hour: "19", minute: "45", refBase: 20).prefix(3))
        let android = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before, carried, carried, hourOnly])
        let outcome = await StepExecutor(driver: android, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "setPickerValue", locator: minuteWheel, text: "45"))
        guard case .failed(let message) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(message.contains("could not be read again"), message)
    }

    func testSetPickerValueFailureCarriesTheStoppedValue() async throws {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log,
                                    snapshotElements: [[wheelElement(1, id: "hour", value: "14", y: 100)]])
        primary.pickerError = DriverError.badResponse(status: 422, body: "the picker stopped at '23', not '99'")
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())

        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "hour"), text: "99"))

        guard case .failed(let message) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(message.contains("stopped at '23'"), message)
    }

    func testSetPickerValueFallsBackToTypeDriverWhenBridgeIncapable() async throws {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log,
                                    snapshotElements: [[wheelElement(1, id: "hour", value: "14", y: 100)]])
        primary.pickerError = DriverError.badResponse(status: 501, body: "in-app")
        let typeDriver = FakeAppDriver(name: "typedriver", log: log, snapshotElements: [[]])
        let executor = StepExecutor(driver: primary, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables())

        let outcome = await executor.execute(FlowStep(action: "setPickerValue", locator: FlowLocator(id: "hour"), text: "19"))

        guard case .passed = outcome.status else { return XCTFail("passed を期待: \(outcome.status)") }
        XCTAssertEqual(typeDriver.lastPickerSet?.value, "19")
        XCTAssertTrue(outcome.driverFallback?.contains("fell back to XCUITest") == true, outcome.driverFallback ?? "nil")
    }
}
