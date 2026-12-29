// 覆い・メニュー・押す前の確かめ: 横向きの端のメニュー・文字の無い暗幕の下の Web の文字・別のアプリを起こした後の
// フレームワーク・閉じかけの暗幕(Android)
import WebKit
import XCTest
@testable import FTCore

private func element(_ ref: Int, _ type: String, _ label: String?, _ frame: FTRect, depth: Int = 1,
                     web: Bool? = nil, z: Int? = nil) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                frame: frame, depth: depth, web: web, z: z)
}

final class LandscapeEdgeMenuTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 874, height: 402)
    private var menu: [ElementInfo] {
        var scroll = element(1, "scrollView", nil, screen)
        scroll.scrollable = true
        return [scroll] + (0..<3).map { element($0 + 2, "button", "item\($0)", FTRect(x: 78, y: 154 + Double($0) * 48, width: 112, height: 48)) }
    }
    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }

    func testAMenuAttachedToAnEdgeIsFoundInLandscapeToo() throws {
        let found = try XCTUnwrap(SheetScrim.edgeMenuItems(in: snap(menu)))
        XCTAssertEqual(found.items.count, 3)
        let path = try XCTUnwrap(SheetScrim.startingOnMenuItem(FTSwipePath(fromX: 437, fromY: 300, toX: 437, toY: 100), menu: found))
        XCTAssertTrue(found.items.contains { $0.frame.containsClosed(x: path.fromX, y: path.fromY) })
        XCTAssertLessThan(path.toY, found.island.y)
    }

    func testALandscapeScreenWithOtherContentIsNotAMenu() {
        let title = element(9, "staticText", "title", FTRect(x: 78, y: 100, width: 90, height: 24))
        XCTAssertNil(SheetScrim.edgeMenuItems(in: snap(menu + [title])))
    }
}

/// 文字の無い暗幕の下の文字は、DOM の読みが載せない代わりに `coveredWebTexts` で申告する
final class CoveredWebTextTests: XCTestCase {
    private let button = element(2, "button", "宿の案内", FTRect(x: 16, y: 100, width: 200, height: 40), depth: 2)
    private var tree: [ElementInfo] { [element(1, "webView", nil, FTRect(x: 0, y: 0, width: 400, height: 800)), button] }

    private func cover(covered: [ElementInfo]?, shown: [ElementInfo] = [], note: String? = nil, usesReport: Bool = true) -> ElementInfo? {
        var page = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: shown, truncatedCount: 0, coveredWebTexts: covered)
        page.note = note
        return WebPageCover.cover(of: button, in: tree, page: page, usesReport: usesReport)
    }

    func testTheReportedTextUnderAScrimIsNotTaken() {
        let under = element(0, "staticText", "宿の案内", button.frame, web: true)
        XCTAssertNotNil(cover(covered: [under]))
        XCTAssertNil(cover(covered: [under], usesReport: false), "検証は画素で決める")
        XCTAssertNotNil(cover(covered: [under], note: "1 cross-origin iframe(s)"), "覆いの申告は読めない部分があっても言える")
    }

    /// 名前の無い欄は placeholder で比べる(ラベルだけだと、手前の窓に覆われた欄を XCUITest の答えで押す)
    func testAnUnnamedFieldIsMatchedByItsPlaceholder() {
        var field = element(2, "textField", nil, button.frame, depth: 2)
        field.placeholder = "会員ID"
        let web = [element(1, "webView", nil, FTRect(x: 0, y: 0, width: 400, height: 800)), field]
        func cover(_ covered: [ElementInfo]?, shown: [ElementInfo] = []) -> ElementInfo? {
            WebPageCover.cover(of: field, in: web, page: SnapshotResponse(
                sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                elements: shown, truncatedCount: 0, coveredWebTexts: covered))
        }
        XCTAssertNotNil(cover([element(0, "textField", "会員ID", field.frame, web: true)]))
        XCTAssertNil(cover([element(0, "staticText", "会員ID", field.frame, web: true)]), "欄の真下に隠れた同じ文字では言わない")
        XCTAssertNil(cover(nil, shown: [element(0, "staticText", "必須", field.frame, web: true)]), "欄の上の別の文字では言わない")
    }

    func testPartsTheReportDoesNotNameAreStillTaken() {
        XCTAssertNil(cover(covered: nil), "DOM で読めないだけの部品")
        XCTAssertNil(cover(covered: [element(0, "staticText", "支払い方法", button.frame, web: true)]), "別の文字")
        XCTAssertNil(cover(covered: [element(0, "staticText", "宿の案内", FTRect(x: 16, y: 600, width: 200, height: 40), web: true)]), "別の場所")
        XCTAssertNil(cover(covered: [element(0, "staticText", "宿の案内", button.frame, web: true)],
                           shown: [element(0, "button", "宿の案内", button.frame, web: true)]), "手前の面の同じ文字")
    }

    @MainActor
    func testThePageReportsTextUnderADimmedScrimOnly() async throws {
        final class Loaded: NSObject, WKNavigationDelegate {
            var done: (() -> Void)?
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
        }
        func covered(_ overlay: String) async throws -> [String] {
            let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800)), loaded = Loaded()
            web.navigationDelegate = loaded
            await withCheckedContinuation { next in
                loaded.done = { next.resume() }
                web.loadHTMLString("<!doctype html><meta charset=utf-8><button>宿の案内</button><p>割引の説明</p>" + overlay, baseURL: nil)
            }
            let raw = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String
            return (try WebViewDOM.decode(XCTUnwrap(raw)).covered ?? []).map(\.label).sorted()
        }
        let dimmed = try await covered("<div style='position:fixed;inset:0;background:rgba(0,0,0,.4)'></div>")
        XCTAssertEqual(dimmed, ["割引の説明", "宿の案内"].sorted())
        let none = try await covered("")
        XCTAssertEqual(none, [])
        let clear = try await covered("<div style='position:fixed;inset:0'></div>")
        XCTAssertEqual(clear, [], "塗らない面の下は言わない")
        // 同じサイトの iframe の中の文字も、外側の暗幕の下なら言う
        let inFrame = try await covered("<iframe srcdoc='<button>枠の中</button>' style='width:300px;height:200px'></iframe>"
            + "<div style='position:fixed;inset:0;background:rgba(0,0,0,.4)'></div>")
        XCTAssertTrue(inFrame.contains("枠の中"), "\(inFrame)")
    }
}

final class LaunchedAppFrameworkTests: XCTestCase {
    func testLaunchingAnotherAppSwitchesTheFramework() {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        executor.noteAppLaunched(bundleID: "a")
        XCTAssertEqual(executor.uiFramework, .compose, "引き方が無ければ変えない")
        executor.uiFrameworkForApp = { $0 == "other.flutter" ? .flutter : ($0 == "a" ? .compose : nil) }
        executor.noteAppLaunched(bundleID: "other.flutter")
        XCTAssertEqual(executor.uiFramework, .flutter)
        executor.noteAppLaunched(bundleID: "unknown")
        XCTAssertNil(executor.uiFramework, "分からないアプリを前のアプリの答えで判定しない")
        executor.noteAppLaunched(bundleID: "a")
        XCTAssertEqual(executor.uiFramework, .compose)
    }

    /// 別のアプリの後に openURL で対象アプリへ戻った回も、対象アプリの答えに戻す(描画崩壊の確かめも一緒に)
    func testComingBackByURLSwitchesTheFrameworkBack() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]]),
                                    isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        executor.uiFrameworkForApp = { $0 == "a" ? .compose : .androidView }
        executor.renderCollapseCheckForFramework = { $0 == .compose }
        executor.noteAppLaunched(bundleID: "other")
        XCTAssertEqual(executor.uiFramework, .androidView)
        XCTAssertFalse(executor.renderCollapseCheckEnabled)
        executor.noteAppEnteredByURL(bundleID: "a")
        XCTAssertEqual(executor.uiFramework, .compose)
        XCTAssertTrue(executor.renderCollapseCheckEnabled)
    }

    /// アイコンで戻る経路も同じ(前面を確かめた後に呼ぶ)
    func testComingBackByIconIsWired() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("core.executor.noteAppInFront(bundleID: core.appBundleID)"))
    }
}

/// Android: 閉じかけの暗幕(画面全体は覆わない)の下の tap は、waitSeconds を明示した回だけ読み直す
final class AndroidClosingCoverWaitTests: XCTestCase {
    private let target = element(1, "button", "ドロワーを開く", FTRect(x: 44, y: 275, width: 992, height: 121), z: 1)
    private let scrim = element(2, "button", "Close drawer", FTRect(x: 0, y: 231, width: 1080, height: 1989), z: 2)

    private func tap(waitSeconds: Double?) async -> (StepOutcome, [String]) {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[target, scrim]])
        driver.elementsAfter = (at: Date().addingTimeInterval(1), elements: [target])  // 暗幕は1秒で消える
        driver.screenOverride = FTRect(x: 0, y: 0, width: 1080, height: 2220)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .reactNative)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "ドロワーを開く"),
                                                      timeout: waitSeconds, occlusionGuard: false))
        return (outcome, log.entries.filter { $0.hasPrefix("primary.tap") })
    }

    func testAnExplicitWaitRereadsUntilTheCoverIsGone() async {
        let (outcome, taps) = await tap(waitSeconds: 5)
        if case .failed(let message) = outcome.status { XCTFail("\(message)") }
        XCTAssertEqual(taps.count, 1, "\(taps)")
    }

    func testWithoutAnExplicitWaitItRefusesAtOnce() async {
        let (outcome, taps) = await tap(waitSeconds: nil)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(taps, [])
    }
}
