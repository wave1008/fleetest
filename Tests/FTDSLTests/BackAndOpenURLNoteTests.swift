// OI-186 ③: openURL の同意の確かめの後の張り戻しの失敗が注記として結果に載ること、
// Android で back() がアプリを抜けた後の失敗の ⚠️ が直前の back() を名指すこと。

import XCTest
import FTCore
@testable import FTDSL

final class BackAndOpenURLNoteTests: XCTestCase {

    private final class ScriptedDriver: AppDriver, @unchecked Sendable {
        var noteAfterOpenURL: String?
        var ownerAfterBack: String?
        /// 入れると、back() の前後ともこの木を返す(戻らない画面)
        var fixedElements: [ElementInfo]?
        var modalScope: ModalScopeCover?
        private var backed = false
        private(set) var lastActionNote: String?
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            if let fixedElements {
                return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                        elements: fixedElements, truncatedCount: 0, modalScope: modalScope)
            }
            return SnapshotResponse(sessionBundleID: backed ? ownerAfterBack : "com.example.app",
                             screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "button", identifier: backed ? "b" : "a", label: nil,
                                                    value: nil, placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)],
                             truncatedCount: 0)
        }
        func back() async throws { backed = true }
        func openURL(_ url: String, bundleID: String?) async throws { lastActionNote = noteAfterOpenURL }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(platform: String, driver: ScriptedDriver, overlays: [String] = [], processEvidence: [String] = [],
                     _ body: () -> Void) -> [ScenarioEvent] {
        var events: [ScenarioEvent] = []
        let core = FTDriveCore(driver: driver, platform: platform, app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-back-openurl-note-test.json"),
                               emit: { events.append($0) })
        core.foregroundOverlays = { _ in overlays }
        if !processEvidence.isEmpty { core.appProcessEvidence = { _ in processEvidence } }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        body()
        return events
    }

    func testOpenURLCarriesTheSessionNotRestoredNote() {
        let driver = ScriptedDriver()
        driver.noteAfterOpenURL = StepNote.openURLSessionNotRestoredPrefix + "com.example.app after checking (x)"
        let events = run(platform: "ios", driver: driver) { openURL("myapp://x") }
        let step = events.first { $0.kind == "step" }
        XCTAssertEqual(step?.notes, [StepNote.openURLSessionNotRestored.rawValue])
    }

    /// 戻らなかった back() は、前面に残っていた宣言済みの割り込み・モーダルを名指す(閉じない・合否は変えない)
    func testBackThatDidNotLeaveNamesWhatIsInFront() throws {
        func step(declares: Bool, id: String = "promo", modal: Bool = false) throws -> ScenarioEvent {
            let driver = ScriptedDriver()
            driver.fixedElements = [ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil,
                                                enabled: true, frame: FTRect(x: 10, y: 300, width: 100, height: 40), depth: 0)]
            if modal { driver.modalScope = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 20, y: 200, width: 360, height: 300)]) }
            let events = run(platform: "ios", driver: driver) {
                if declares { irregularHandler("#promo") }
                back()
            }
            return try XCTUnwrap(events.last { $0.kind == "step" })
        }
        let declared = try step(declares: true), other = try step(declares: true, id: "other")
        let modal = try step(declares: false, modal: true), plain = try step(declares: false)
        for event in [declared, other, modal, plain] {
            XCTAssertEqual(event.notes, [StepNote.backIneffective.rawValue])
            XCTAssertTrue((event.note ?? "").contains(StepNote.backIneffective.text), event.note ?? "nil")
        }
        XCTAssertTrue((declared.note ?? "").contains("the declared interruption id=promo was on screen"), declared.note ?? "nil")
        XCTAssertTrue((modal.note ?? "").contains("a modal at") && (modal.note ?? "").contains("was in front"), modal.note ?? "nil")
        for event in [other, plain] { XCTAssertEqual(event.note, StepNote.backIneffective.text) }
    }

    /// 名指すのは前後の両方の木に出ているものだけ。back() の後に出たもの・消えたもの、戻った回では言わない
    func testFrontIsNamedOnlyWhenItWasThereBeforeAndAfterBack() {
        func tree(_ id: String) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil,
                                                    enabled: true, frame: FTRect(x: 10, y: 300, width: 100, height: 40), depth: 0)],
                             truncatedCount: 0)
        }
        let executor = StepExecutor(driver: ScriptedDriver(), isAndroid: false, tunables: RunTunables())
        executor.interruptHandlers = [.init(detect: FlowLocator(id: "promo"), dismiss: FlowLocator(id: "promo"))]
        let shown = tree("promo"), clean = tree("other")
        XCTAssertNotNil(executor.frontNamedAfterBack(note: .backIneffective, before: shown, after: shown))
        XCTAssertNotNil(executor.frontNamedAfterBack(note: .backNoGesture, before: shown, after: nil))
        XCTAssertNil(executor.frontNamedAfterBack(note: .backStayedOnScreen, before: shown, after: clean))
        XCTAssertNil(executor.frontNamedAfterBack(note: .backStayedOnScreen, before: clean, after: shown))
        XCTAssertNil(executor.frontNamedAfterBack(note: .backClosedLayer, before: shown, after: shown))
        XCTAssertNil(executor.frontNamedAfterBack(note: nil, before: shown, after: shown))
    }

    /// 確かめが走らなかった回(注記が別の操作のもの・無い)には立てない
    func testOpenURLDoesNotCarryUnrelatedNotes() {
        let driver = ScriptedDriver()
        driver.noteAfterOpenURL = "fell back to XCUITest"
        let events = run(platform: "ios", driver: driver) { openURL("myapp://x") }
        XCTAssertNil(events.first { $0.kind == "step" }?.notes)
    }

    func testFailureAfterBackThatLeftTheAppNamesTheBack() {
        let driver = ScriptedDriver()
        driver.ownerAfterBack = "com.android.launcher"
        let events = run(platform: "android", driver: driver, overlays: ["com.android.launcher"]) {
            back()
            exist("#gone", waitSeconds: 0)
        }
        let logs = events.filter { $0.kind == "log" }.compactMap(\.message)
        XCTAssertTrue(logs.contains { $0.contains("Another window is in front") && $0.contains("the preceding back() left the app") },
                      "\(logs)")
        // 理由を付けない(最初の画面とは限らない)・back の後に何も送っていないので「吸われた」と言わない
        XCTAssertFalse(logs.contains { $0.contains("first screen") }, "\(logs)")
        XCTAssertFalse(logs.contains { $0.contains("may have been swallowed") }, "\(logs)")
    }

    /// アプリのプロセスが居ない失敗では手前の窓に「吸われた」と言わない(窓はアプリが居なくなって出ただけ。外から止めた 4/4 で
    /// 「nothing was sent」の直後に「吸われたかも」と並んだ = 探索 11/27 amax F1)
    func testAppProcessGoneDoesNotSayTheWindowSwallowedInput() {
        let events = run(platform: "android", driver: ScriptedDriver(), overlays: ["com.android.launcher"],
                         processEvidence: ["process not running"]) {
            launchApp(); tap("#b"); exist("#gone", waitSeconds: 0)
        }
        let logs = events.filter { $0.kind == "log" }.compactMap(\.message)
        XCTAssertTrue(logs.contains { $0.contains("Another window is in front") }, "\(logs)")
        XCTAssertFalse(logs.contains { $0.contains("may have been swallowed") }, "\(logs)")
    }

    /// back() と失敗の間に別のステップが挟まれば名指さない
    func testNotNamedWhenAnotherStepCameBetween() {
        let driver = ScriptedDriver()
        driver.ownerAfterBack = "com.android.launcher"
        let events = run(platform: "android", driver: driver, overlays: ["com.android.launcher"]) {
            back()
            tap("#b")
            exist("#gone", waitSeconds: 0)
        }
        let logs = events.filter { $0.kind == "log" }.compactMap(\.message)
        XCTAssertTrue(logs.contains { $0.contains("Another window is in front") }, "\(logs)")
        XCTAssertFalse(logs.contains { $0.contains("the preceding back() left the app") }, "\(logs)")
        // back の後に tap を送っている = その tap が前面の窓に吸われた可能性は言う(失敗した exist 自身は撃っていなくても)
        XCTAssertTrue(logs.contains { $0.contains("may have been swallowed") }, "\(logs)")
    }
}
