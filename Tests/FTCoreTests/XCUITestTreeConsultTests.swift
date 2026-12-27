// inapp-boost の存在のアサーションが in-app の木で見つからずに締め切りへ来たとき、アプリの XCUITest の木を1回照会する(DR-199)。
// 採るのは「見つかって・可視性検証で文字を読めた」回だけ(XCUITest の木はモーダルの裏の要素も残す)
import XCTest
@testable import FTCore

final class XCUITestTreeConsultTests: XCTestCase {

    private static let emptyState = ElementInfo(ref: 1, type: "staticText", identifier: nil, label: "検索結果なし", value: nil,
                                                placeholder: nil, enabled: true,
                                                frame: FTRect(x: 0, y: 300, width: 200, height: 30), depth: 0)

    private func run(fmVisible: Bool, guardOn: Bool = true, fmEnabled: Bool = true, foreground: Bool = true, xcuitestTree: [ElementInfo] = [emptyState]) async -> StepOutcome {
        let shot = StepExecutorTests.blankPNG
        let inApp = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]], screenshots: [shot])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [xcuitestTree], screenshots: [shot])
        xcuitest.appForeground = foreground
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, delegate: FakeVisibilityDelegate(visible: fmVisible),
                                    occlusionOCRMode: .off, fmVisibilityCheckEnabled: fmEnabled, isAndroid: false, tunables: RunTunables(), uiFramework: .uikit)
        executor.launchedBundleID = "com.example.contacts"
        return await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(label: "検索結果なし"),
                                               timeout: 0.2, occlusionGuard: guardOn))
    }

    func testFoundInTheXCUITestTreeAndReadOnScreenPasses() async {
        let outcome = await run(fmVisible: true)
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertTrue(outcome.notes.contains(.foundInXCUITestTree), "\(outcome.notes)")
    }

    /// 木に在っても画面で読めない(モーダルの裏など)なら採らない
    func testFoundButNotReadOnScreenStaysRed() async {
        let outcome = await run(fmVisible: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.foundInXCUITestTree))
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeUnverified), "照会の結果(見つかったが確かめられない)を記録に残す: \(outcome.notes)")
    }

    /// 可視性検証が無効なら照会しない(見つかっただけでは採らない)
    func testVisibilityCheckOffDoesNotConsult() async {
        let outcome = await run(fmVisible: true, guardOn: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.foundInXCUITestTree))
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeNotConsulted), "\(outcome.notes)")
    }

    /// 段が1つも設定されていない(FM も OCR も切った)回は文字を読まずに素通りするので採らない
    func testPassThroughWithoutReadingTextDoesNotCount() async {
        let outcome = await run(fmVisible: true, fmEnabled: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.foundInXCUITestTree))
    }

    /// 前面を離れたアプリは照会しない(XCUITest の木の読みは activate して引き戻す)
    func testAppNotInFrontIsNotConsulted() async {
        let outcome = await run(fmVisible: true, foreground: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.foundInXCUITestTree))
    }

    func testAbsentFromBothTreesStaysRed() async {
        let outcome = await run(fmVisible: true, xcuitestTree: [])
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeNoMatch), "\(outcome.notes)")
    }
}

/// WebView の中で固定の帯の下へ送られた要素は、XCUITest の木に残り押せるとも答える。その場所に別の部品が見えていれば採らない
final class WebPageCoverTests: XCTestCase {
    private static func e(_ ref: Int, _ type: String, _ label: String?, _ y: Double, _ height: Double, depth: Int, web: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 382, height: height), depth: depth, web: web)
    }
    /// 全面の縦縞(一色の領域は WebView の撮り逃しと読まれる)
    private static let stripedPNG: Data = {
        let context = CGContext(data: nil, width: 400, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 800))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for x in stride(from: 0, to: 400, by: 8) { context.fill(CGRect(x: x, y: 0, width: 4, height: 800)) }
        return CheckStateClassifierTests.png(context.makeImage()!)
    }()
    private static let bulk = e(2, "staticText", "まとめて取り消す", 45, 21, depth: 2)
    private static let tree = [e(1, "webView", nil, 44, 600, depth: 1), bulk]

    func testAnotherPartShownAtTheSamePlaceIsTheCover() {
        func cover(_ label: String, type: String = "staticText", web: Bool? = true, y: Double = 44, note: String? = nil, tree: [ElementInfo] = Self.tree) -> String? {
            var page = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                        elements: [Self.e(9, type, label, y, 40, depth: 1, web: web)], truncatedCount: 0)
            page.note = note
            return WebPageCover.cover(of: Self.bulk, in: tree, page: page)?.label
        }
        XCTAssertNil(cover("日付", type: "textField"), "欄は、読みに載らない文字(地域に合わせた日付)を自分で描く")
        XCTAssertNil(cover("last=select", note: "2 web component(s) are not readable"), "読めない部分がある")
        XCTAssertEqual(cover("last=select"), "last=select")
        XCTAssertNil(cover("last=select", y: 300), "その場所には何も載っていない")
        XCTAssertNil(cover("1件を選択中 まとめて取り消す"), "文の全体")
        XCTAssertNil(cover("まとめて"), "文の一部")
        XCTAssertNil(cover("last=select", web: nil), "ページの部品ではない")
        XCTAssertNil(cover("last=select", tree: [Self.e(1, "other", nil, 44, 600, depth: 1), Self.bulk]), "WebView の外")
    }

    /// 存在の検証も操作も、覆われた要素を採らない(覆いが無ければ採る)
    func testCoveredElementIsNotTakenFromTheXCUITestTree() async {
        func run(_ step: FlowStep, covered: Bool) async -> StepOutcome {
            let shot = Self.stripedPNG
            let page = Self.e(9, "staticText", "last=select", covered ? 44 : 300, 40, depth: 1, web: true)
            let inApp = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[Self.e(1, "webView", nil, 44, 600, depth: 0), page]], screenshots: [shot])
            let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [Self.tree], screenshots: [shot])
            xcuitest.appForeground = true
            xcuitest.hitTestAnswer = .hittable(true)
            let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, delegate: FakeVisibilityDelegate(visible: true),
                                        occlusionOCRMode: .off, fmVisibilityCheckEnabled: true, isAndroid: false, tunables: RunTunables(), uiFramework: .uikit)
            executor.launchedBundleID = "com.example.web"
            return await executor.execute(step)
        }
        let locator = FlowLocator(label: "まとめて取り消す")
        let exists = FlowStep(assert: "exists", locator: locator, timeout: 0.2, occlusionGuard: true)
        let red = await run(exists, covered: true), green = await run(exists, covered: false)
        XCTAssertTrue(red.notes.contains(.xcuitestTreeUnverified), "\(red.notes)")
        XCTAssertFalse(red.notes.contains(.foundInXCUITestTree))
        XCTAssertTrue(green.notes.contains(.foundInXCUITestTree), "\(green.notes)")
        let tap = FlowStep(action: "tap", locator: locator)
        let missed = await run(tap, covered: true), pressed = await run(tap, covered: false)
        XCTAssertFalse(missed.notes.contains(.actedViaXCUITestTree), "\(missed.notes)")
        XCTAssertTrue(pressed.notes.contains(.actedViaXCUITestTree), "\(pressed.notes)")
    }
}

/// テキスト比較(textIs 等)も、in-app の木で1度も見つからずに締め切りへ来たら同じ照会を通す(DR-199)。
/// 採るのは「値が期待に合い・可視性検証で文字を読めた」回だけ。in-app と XCUITest で id が違う形(マップの見出し)
final class XCUITestTreeTextConsultTests: XCTestCase {

    private static let heading = ElementInfo(ref: 3, type: "staticText", identifier: "PlaceHeaderTitle", label: "東京駅",
                                             value: nil, placeholder: nil, enabled: true,
                                             frame: FTRect(x: 16, y: 200, width: 200, height: 30), depth: 0)

    private func run(expected: String, fmVisible: Bool = true, inAppTree: [ElementInfo] = [],
                     xcuitestTree: [ElementInfo] = [heading]) async -> StepOutcome {
        let shot = StepExecutorTests.blankPNG
        let inApp = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [inAppTree], screenshots: [shot])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [xcuitestTree], screenshots: [shot])
        xcuitest.appForeground = true
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, delegate: FakeVisibilityDelegate(visible: fmVisible),
                                    occlusionOCRMode: .off, fmVisibilityCheckEnabled: true, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .uikit)
        executor.launchedBundleID = "com.apple.Maps"
        return await executor.execute(FlowStep(assert: "textEquals", locator: FlowLocator(id: "PlaceHeaderTitle"),
                                               expected: expected, timeout: 0.2, occlusionGuard: true))
    }

    func testMatchingValueReadOnScreenPasses() async {
        let outcome = await run(expected: "東京駅")
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertTrue(outcome.notes.contains(.foundInXCUITestTree), "\(outcome.notes)")
    }

    /// 値が期待と違うなら採らない(失敗の文言は従来どおり not found = 照会で結論を変えない)
    func testDifferentValueStaysRed() async {
        let outcome = await run(expected: "大阪駅")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("element not found"), message.description)
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeNoMatch), "\(outcome.notes)")
    }

    func testFoundButNotReadOnScreenStaysRed() async {
        let outcome = await run(expected: "東京駅", fmVisible: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.foundInXCUITestTree))
    }

    /// in-app の木で見つかって値が違う(= 本当の不一致)ときは照会しない
    func testMismatchInTheInAppTreeIsNotConsulted() async {
        var inApp = Self.heading
        inApp.label = "大阪駅"
        let outcome = await run(expected: "東京駅", inAppTree: [inApp])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("expected \"東京駅\""), message.description)
        XCTAssertFalse(outcome.notes.contains(.foundInXCUITestTree))
        XCTAssertFalse(outcome.notes.contains(.xcuitestTreeNoMatch), "\(outcome.notes)")
    }
}

/// 操作(tap・type)の対象が in-app の木で解けないとき、キーボードを閉じる前に XCUITest の木を1回照会し、
/// 見つかって XCUITest が押せると答えた要素だけ XCUITest で撃つ(DR-202)
final class XCUITestTreeActionConsultTests: XCTestCase {

    private static let field = ElementInfo(ref: 7, type: "textField", identifier: nil, label: "タイトル", value: nil,
                                           placeholder: nil, enabled: true,
                                           frame: FTRect(x: 20, y: 300, width: 300, height: 40), depth: 0)

    private func run(_ step: FlowStep, hittable: HitTestAnswer, foreground: Bool = true,
                     xcuitestTree: [ElementInfo] = [field]) async -> (StepOutcome, [String]) {
        let log = CallLog()
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [xcuitestTree])
        xcuitest.appForeground = foreground
        xcuitest.hitTestAnswer = hittable
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, delegate: FakeVisibilityDelegate(visible: true),
                                    occlusionOCRMode: .off, fmVisibilityCheckEnabled: false, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .uikit)
        executor.launchedBundleID = "com.example.reminders"
        let outcome = await executor.execute(step)
        return (outcome, log.entries)
    }

    private var tapStep: FlowStep {
        FlowStep(action: "tap", locator: FlowLocator(label: "タイトル", type: "textField"), occlusionGuard: false)
    }

    func testHittableInTheXCUITestTreeIsTappedThroughXCUITest() async {
        let (outcome, log) = await run(tapStep, hittable: .hittable(true))
        if case .failed(let message) = outcome.status { return XCTFail(message.description) }
        XCTAssertTrue(log.contains("xcuitest.tap(ref:7)"), "\(log)")
        XCTAssertFalse(log.contains { $0.hasPrefix("primary.tap") }, "\(log)")
        XCTAssertTrue(outcome.notes.contains(.actedViaXCUITestTree), "\(outcome.notes)")
    }

    func testTypeIntoTheFieldGoesThroughXCUITest() async {
        let step = FlowStep(action: "type", locator: FlowLocator(label: "タイトル", type: "textField"), text: "牛乳",
                            occlusionGuard: false)
        let (outcome, log) = await run(step, hittable: .hittable(true))
        XCTAssertTrue(log.contains { $0.hasPrefix("xcuitest.type(ref:7)") }, "\(log) \(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.actedViaXCUITestTree), "\(outcome.notes)")
    }

    /// 木に在っても押せない(モーダルの裏など)と答えたら撃たない
    func testNotHittableIsNotActedOn() async {
        let (outcome, log) = await run(tapStep, hittable: .hittable(false))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(log.contains { $0.contains(".tap(ref:") }, "\(log)")
        XCTAssertFalse(outcome.notes.contains(.actedViaXCUITestTree))
    }

    /// 押せるかを答えられないなら撃たない(推測で採らない)
    func testUnansweredHitTestIsNotActedOn() async {
        let (outcome, log) = await run(tapStep, hittable: .unavailable)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(log.contains { $0.contains(".tap(ref:") }, "\(log)")
    }

    /// 前面を離れたアプリは照会しない(XCUITest の木の読みは activate して引き戻す)
    func testAppNotInFrontIsNotConsulted() async {
        let (outcome, log) = await run(tapStep, hittable: .hittable(true), foreground: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(log.contains("xcuitest.tap(ref:7)"), "\(log)")
    }
}
