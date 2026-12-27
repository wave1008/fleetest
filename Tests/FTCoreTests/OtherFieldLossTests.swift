// 1つの欄へ打つ間に別の入力欄が空になったら、注記と足跡に残す(消去の後か打った後かを足跡で分ける)

import XCTest
@testable import FTCore

/// #name(中身あり)と #pass の2つの欄。`losesOn` の操作で #name が空になる
private final class TwoFieldDriver: AppDriver {
    enum Loss { case clear, type, never }
    let losesOn: Loss
    let passType: String
    private(set) var snapshots = 0
    private var name = "hello123", pass = "old"
    init(losesOn: Loss, passType: String = "textField") { self.losesOn = losesOn; self.passType = passType }

    func snapshot() async throws -> SnapshotResponse {
        snapshots += 1
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: [field(1, "textField", "name", name, y: 100), field(2, passType, "pass", pass, y: 200)],
                                truncatedCount: 0)
    }
    private func field(_ ref: Int, _ type: String, _ id: String, _ value: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 10, y: y, width: 300, height: 40), depth: 1)
    }
    func clearInput(ref: Int?) async throws { pass = ""; if losesOn == .clear { name = "" } }
    func type(ref: Int?, text: String) async throws { pass += text; if losesOn == .type { name = "" } }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func launch(bundleID: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class OtherFieldLossTests: XCTestCase {
    private func run(_ driver: TwoFieldDriver) async -> StepOutcome {
        var step = FlowStep(action: "type", locator: FlowLocator(id: "pass"), text: "new")
        step.replace = true
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
    }
    private func stages(_ outcome: StepOutcome) -> [String] {
        outcome.trace.filter { $0.stage == StepTraceStage.otherFieldEmptied.rawValue }.compactMap { $0.facts["after"] }
    }

    func testALossDuringTheClearIsSeenInBothTrees() async {
        let outcome = await run(TwoFieldDriver(losesOn: .clear))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.otherFieldEmptied), "\(outcome.notes)")
        XCTAssertEqual(stages(outcome), ["clear", "type"])
        XCTAssertFalse(outcome.trace.contains { $0.facts.values.contains { $0.contains("hello123") } }, "値を載せない")
    }

    func testALossDuringTypingIsSeenOnlyAfterTyping() async {
        let outcome = await run(TwoFieldDriver(losesOn: .type))
        XCTAssertTrue(outcome.notes.contains(.otherFieldEmptied), "\(outcome.notes)")
        XCTAssertEqual(stages(outcome), ["type"])
    }

    /// 伏せ字の欄は値を読み返さないが、別の欄のために1回読む
    func testALossWhileTypingIntoAMaskedFieldIsSeen() async {
        let outcome = await run(TwoFieldDriver(losesOn: .type, passType: "secureTextField"))
        XCTAssertEqual(stages(outcome), ["type"])
    }

    func testNothingIsSaidWhenTheOtherFieldKeepsItsText() async {
        let outcome = await run(TwoFieldDriver(losesOn: .never))
        XCTAssertFalse(outcome.notes.contains(.otherFieldEmptied), "\(outcome.notes)")
        XCTAssertEqual(stages(outcome), [])
    }

    /// 前の木で同じ欄が1つに決まらない・後の木に居ない欄は数えない
    func testAmbiguousAndMissingFieldsAreNotCounted() {
        func field(_ ref: Int, _ id: String, _ value: String) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: Double(ref) * 50, width: 100, height: 40), depth: 1)
        }
        let target = field(1, "target", "")
        XCTAssertEqual(OtherFieldLoss.emptied(target: target, before: [target, field(2, "row", "a"), field(3, "row", "b")],
                                              after: [target, field(2, "row", "")]).map(\.priorCount), [])
        XCTAssertEqual(OtherFieldLoss.emptied(target: target, before: [target, field(2, "gone", "a")], after: [target]).map(\.priorCount), [])
        XCTAssertEqual(OtherFieldLoss.emptied(target: target, before: [target, field(2, "x", "ab")],
                                              after: [target, field(2, "x", "")]).map(\.priorCount), [2])
    }

    /// id の無い欄は、画面が送られて同じ枠に別の欄(placeholder が違う)が来た形を「空になった」と言わない
    func testAnotherUnidentifiedFieldAtTheSameFrameIsNotALoss() {
        func field(_ ref: Int, _ placeholder: String, _ value: String) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: nil, label: nil, value: value, placeholder: placeholder, enabled: true,
                        frame: FTRect(x: 0, y: Double(ref) * 50, width: 100, height: 40), depth: 1)
        }
        let target = field(1, "target", "")
        XCTAssertTrue(OtherFieldLoss.emptied(target: target, before: [target, field(2, "姓", "山田")], after: [target, field(2, "名", "")]).isEmpty)
        XCTAssertEqual(OtherFieldLoss.emptied(target: target, before: [target, field(2, "姓", "山田")], after: [target, field(2, "姓", "")]).count, 1)
    }
}
