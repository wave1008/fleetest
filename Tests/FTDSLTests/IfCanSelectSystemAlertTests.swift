import XCTest
@testable import FTDSL
import FTCore

/// `ifCanSelect` がシステム許可アラートに阻まれたときの振る舞い。
///
/// **one-shot のガードは窓が過ぎたら戻ってこない**ので、ここで閉じないとオンボーディングの
/// ガード列がアラートの上を全部素通りし、後続の exist 系で自動押下が効いた頃には手遅れになる
/// (受け手が実際に踏んだ形)。閉じたうえで**要求された要素を見直す**ところまでが契約
final class IfCanSelectSystemAlertTests: XCTestCase {

    private static func element(_ type: String, id: String? = nil, label: String?,
                                depth: Int, ref: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: depth)
    }

    /// アラートが閉じるまで対象を出さないアプリ側
    private final class AppDriverStub: AppDriver, @unchecked Sendable {
        var showsTarget = false
        /// 対象が無い間も別の要素を出す(空の木は `ifCanSelect` が別に読み直す)
        var showsOther = false
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(
                sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                elements: showsTarget
                    ? [element("button", id: "btnStart", label: "はじめる", depth: 0, ref: 9)]
                    : showsOther ? [element("staticText", label: "読み込み中", depth: 0, ref: 8)] : [],
                truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    /// SpringBoard 参照セッション。押されたらアプリ側の画面を進める
    private final class AlertDriverStub: AppDriver, @unchecked Sendable {
        let app: AppDriverStub
        private(set) var tappedRefs: [Int] = []
        var dismissed = false
        /// 押した後も木に写り続ける枚数(閉じるアニメーション)。写らなくなった時に対象が現れる
        var lingering = 0
        /// 押す要求の応答が返らない。`landsAnyway` = それでもアラートは閉じる
        var tapGetsNoAnswer = false
        var landsAnyway = false
        init(app: AppDriverStub) { self.app = app }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func snapshot() async throws -> SnapshotResponse {
            let gone = dismissed && lingering == 0
            if gone { app.showsTarget = true } else if dismissed { lingering -= 1 }
            return SnapshotResponse(
                sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                elements: gone ? [] : [
                    element("alert", label: "位置情報の使用を許可しますか?", depth: 1, ref: 1),
                    element("button", label: "許可しない", depth: 2, ref: 2),
                    element("button", label: "アプリの使用中は許可", depth: 2, ref: 3),
                ],
                truncatedCount: 0)
        }
        func tap(ref: Int) async throws {
            tappedRefs.append(ref)
            if !tapGetsNoAnswer || landsAnyway { dismissed = true }
            if dismissed, lingering == 0 { app.showsTarget = true }
            if tapGetsNoAnswer { throw DriverError.bridgeUnreachable(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "the request timed out") }
        }
        func systemAlert() async -> Probe<SystemAlertProbeResponse> {
            .value(dismissed ? SystemAlertProbeResponse(present: false)
                : SystemAlertProbeResponse(present: true, title: "位置情報の使用を許可しますか?", buttons: ["許可しない", "アプリの使用中は許可"]))
        }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func makeCore(app: AppDriver, alert: AppDriver, buttons: [String],
                          emit: @escaping (ScenarioEvent) -> Void = { _ in }) -> FTDriveCore {
        let core = FTDriveCore(driver: app, platform: "ios", app: "com.example.app",
                    scenarioID: "T.S0010", scenarioTitle: "t",
                    delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                    fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("ft-ifcanselect-alert-test.json"),
                    fallbackDriver: alert,
                    emit: emit)
        // DSL の iosAlertHandler と同じ登録経路(addSystemAlertRule → 台帳)を通す。
        // stub のアラート題名は「位置情報の使用を許可しますか?」
        for label in buttons {
            core.addSystemAlertRule(SystemAlertRule(alert: "*位置情報*", button: label))
        }
        return core
    }

    /// **押したら必ず run ログに残ること**。文言が正しくても配線が無ければ記録は出ない
    /// (権限を自動で変えておいて痕跡が無いのは沈黙)
    func test自動押下はrunログに残る() {
        let app = AppDriverStub()
        let alert = AlertDriverStub(app: app)
        var messages: [String] = []
        let core = makeCore(app: app, alert: alert, buttons: ["アプリの使用中は許可"]) { event in
            if event.kind == "log", let message = event.message { messages.append(message) }
        }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        scenario { scene(1, "s") { action { ifCanSelect("#btnStart") { } } } }

        let pressed = messages.filter { $0.contains("pressed") }
        // **添字で触らない**: 記録が0件の変異でプロセスごと落ち、失敗が「検出」ではなく
        // 「クラッシュ」に化けて後続テストまで隠れる(CLAUDE.md の罠。実際に踏んだ)
        guard pressed.count == 1, let only = pressed.first else {
            return XCTFail("押したら1回だけ記録すること(実際は \(pressed.count) 件): \(messages)")
        }
        XCTAssertTrue(only.contains("アプリの使用中は許可"), only)
        XCTAssertTrue(only.contains("位置情報"), "どのアラートかも出すこと: \(only)")
    }

    /// 本命: アラートに阻まれたガードが、閉じたうえで**成立する**こと
    func testガードがアラートを閉じて見直す() {
        let app = AppDriverStub()
        let alert = AlertDriverStub(app: app)
        FTRuntime.bootstrap(core: makeCore(app: app, alert: alert,
                                           buttons: ["アプリの使用中は許可", "許可"]),
                            dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        var ran = false
        scenario { scene(1, "s") { action { ifCanSelect("#btnStart") { ran = true } } } }

        XCTAssertEqual(alert.tappedRefs, [3], "一覧の先頭に一致するボタンを押すこと")
        XCTAssertTrue(ran, "閉じた後に見直して成立させること(閉じただけで not met は無意味)")
    }

    /// 前のガードが押したアラートがまだ閉じる途中なら、閉じ終わった画面を読み直して答える(押し直さない)
    func test閉じる途中のアラートを待ってから読み直す() {
        let app = AppDriverStub()
        let alert = AlertDriverStub(app: app)
        alert.lingering = 1
        app.showsOther = true
        FTRuntime.bootstrap(core: makeCore(app: app, alert: alert, buttons: ["アプリの使用中は許可"]), dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        var first = false, second = false
        scenario { scene(1, "s") { action {
            ifCanSelect("#btnStart") { first = true }
            ifCanSelect("#btnStart") { second = true }
        } } }

        XCTAssertEqual(alert.tappedRefs, [3])
        XCTAssertFalse(first)
        XCTAssertTrue(second, "閉じる前の画面で「無い」と答えた")
    }

    /// 押す要求の応答が無い回: 閉じていれば見直して成立・残っていれば「無い」と答えずに失敗。どちらも押し直さない(DR-136)
    func test届いたか分からない押しの後は押し直さず無いとも言わない() {
        for lands in [true, false] {
            let app = AppDriverStub()
            app.showsOther = true
            let alert = AlertDriverStub(app: app)
            alert.tapGetsNoAnswer = true
            alert.landsAnyway = lands
            let core = makeCore(app: app, alert: alert, buttons: ["アプリの使用中は許可"])
            let outcome = core.canSelect(FTSelector.parse("#btnStart"), waitSeconds: 0)
            XCTAssertEqual(alert.tappedRefs, [3], "lands=\(lands)")
            XCTAssertEqual(outcome.found, lands)
            if lands { XCTAssertNil(outcome.unread) } else {
                XCTAssertTrue(outcome.unread?.reason.contains("without knowing whether it reached the alert") ?? false, "\(outcome)")
            }
        }
    }

    /// 陰性対照: ラベル未設定なら閉じない(= 従来どおり not met)
    func testラベル未設定なら閉じない() {
        let app = AppDriverStub()
        let alert = AlertDriverStub(app: app)
        FTRuntime.bootstrap(core: makeCore(app: app, alert: alert, buttons: []),
                            dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        var ran = false
        scenario { scene(1, "s") { action { ifCanSelect("#btnStart") { ran = true } } } }

        XCTAssertTrue(alert.tappedRefs.isEmpty, "設定していないのに押してはいけない")
        XCTAssertFalse(ran)
    }

    /// **シナリオ自身のアラート操作は奪わない**: 要求された要素が SpringBoard 側で解決できたら、
    /// 自動押下は走らずに成立だけする(body の中で利用者が押す)
    func testアラートのボタン自体を要求したら自動では押さない() {
        let app = AppDriverStub()
        let alert = AlertDriverStub(app: app)
        FTRuntime.bootstrap(core: makeCore(app: app, alert: alert,
                                           buttons: ["アプリの使用中は許可"]),
                            dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        var ran = false
        scenario { scene(1, "s") { action { ifCanSelect("アプリの使用中は許可") { ran = true } } } }

        XCTAssertTrue(ran, "SpringBoard 側で解決できるので成立すること")
        XCTAssertTrue(alert.tappedRefs.isEmpty,
                      "解決できたなら自動押下は走らせない(シナリオの操作を奪わない)")
    }
}
