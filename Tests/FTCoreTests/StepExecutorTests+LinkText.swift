import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FTCore

/// `tap(sel, linkText:)` の OCR の撮り直し(LinkTextLocator.ocrShotAttempts)を StepExecutor ごと通す。
/// witness: E2EY-CMP の Android(M1Ultra)で、画面の切り替えの途中の白い絵を撮って「OCR read no text」で落ちた
final class StepExecutorLinkTextTests: XCTestCase {
    /// FakeAppDriver の木の画面と同じ寸法(400x800)の白い絵。text が nil なら文字を描かない
    private func shot(_ text: String?) throws -> Data {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 800))
        if let text {
            let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
            let attributed = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
            ])
            // CG は左下原点: y=410 の基線 = 上からおよそ 370〜400 の帯(要素の枠の中)
            ctx.textPosition = CGPoint(x: 10, y: 410)
            CTLineDraw(CTLineCreateWithAttributedString(attributed), ctx)
        }
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    private func paragraph() -> ElementInfo {
        ElementInfo(ref: 1, type: "staticText", identifier: "terms", label: "Please accept the Terms of Service",
                    value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 360, width: 400, height: 60), depth: 1)
    }

    private func run(screenshots: [Data], linkText: String, isAndroid: Bool = true,
                     commandTimeoutSeconds: TimeInterval? = nil, keyboard: FTRect? = nil,
                     overlays: [FTRect]? = nil) async -> (StepOutcome, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[paragraph()]],
                                   screenshots: screenshots)
        driver.keyboardFrame = keyboard
        driver.overlayWindowFrames = overlays
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: isAndroid, tunables: RunTunables(),
                                    commandTimeoutSeconds: commandTimeoutSeconds)
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"))
        step.linkText = linkText
        return (await executor.execute(step), driver)
    }

    /// iOS の inapp-boost で、主(in-app)の木に子の文字が無くアプリの XCUITest の木にはある形: **OCR が使える機械でも** XCUITest の木の
    /// 子の位置を本物のタッチで押し、OCR へ進まない(DR-253)。絵にはリンクを描いておく = OCR へ進めば「located by ocr」で通ってしまう
    func testUsesTheAppXCUITestTreeBeforeOCREvenWhenOCRIsAvailable() async throws {
        let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [[paragraph()]],
                                    screenshots: [try shot("Please accept the Terms of Service")])
        let link = ElementInfo(ref: 2, type: "link", identifier: nil, label: "Terms of Service", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 200, y: 370, width: 150, height: 30), depth: 2)
        let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [[paragraph(), link]])
        xcuitest.appForeground = true
        let executor = StepExecutor(driver: primary, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false,
                                    tunables: RunTunables())
        executor.launchedBundleID = "com.example.links"
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"))
        step.linkText = "Terms of Service"
        let outcome = await OCRSupport.$supportedOverride.withValue(true) { await executor.execute(step) }
        guard case .passed = outcome.status else { return XCTFail("実際は \(outcome.status)") }
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("located by the app's XCUITest tree"), note)
        XCTAssertFalse(note.contains("located by ocr"), note)
        XCTAssertEqual(primary.screenshotCallCount, 0, "OCR へ進んだ(絵を撮った)")
        XCTAssertEqual(xcuitest.coordinateTaps.map { [$0.0, $0.1] }, [[275, 385]], "XCUITest の木の子の中心を押すこと")
    }

    /// 反対側: XCUITest の木の同じ要素にリンクの子が無ければ(CMP・UIKit の形)、今までどおり OCR で決める
    func testFallsBackToOCRWhenTheAppXCUITestTreeHasNoLinkChild() async throws {
        // 差し替え口は OCR を動かさない(読みは TaskBudget の detached の中 = 実際の答え)。OCR の無い機械では確かめられない
        try XCTSkipUnless(OCRSupport.osSupportsOCR, "OCR の無い macOS では OCR の経路を確かめられない")
        let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [[paragraph()]],
                                    screenshots: [try shot("Please accept the Terms of Service")])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [[paragraph()]])
        xcuitest.appForeground = true
        let executor = StepExecutor(driver: primary, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false,
                                    tunables: RunTunables())
        executor.launchedBundleID = "com.example.links"
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"))
        step.linkText = "Terms of Service"
        let outcome = await OCRSupport.$supportedOverride.withValue(true) { await executor.execute(step) }
        guard case .passed = outcome.status else { return XCTFail("実際は \(outcome.status)") }
        XCTAssertTrue((outcome.driverFallback ?? "").contains("located by ocr"), outcome.driverFallback ?? "nil")
        XCTAssertGreaterThan(primary.screenshotCallCount, 0)
    }

    func testRetakesWhenTheFirstShotHasNoText() async throws {
        let (outcome, driver) = await run(screenshots: [try shot(nil), try shot("Please accept the Terms of Service")],
                                          linkText: "Terms of Service")
        guard case .passed = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertTrue((outcome.driverFallback ?? "").contains("located by ocr"), outcome.driverFallback ?? "nil")
        XCTAssertEqual(driver.screenshotCallCount, 2, "1枚目(文字の無い絵)で諦めず、撮り直した2枚目で決める")
    }

    func testDoesNotRetakeOnceTextWasRead() async throws {
        let (outcome, driver) = await run(screenshots: [try shot("Please accept the house rules")],
                                          linkText: "Terms of Service")
        guard case .failed = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertEqual(driver.screenshotCallCount, 1, "文字が読めた絵にリンクの語が無いなら、撮り直しても変わらない")
    }

    func testGivesUpAfterTheShotBudgetWhenNothingIsEverRead() async throws {
        let (outcome, driver) = await run(screenshots: [try shot(nil)], linkText: "Terms of Service")
        guard case .failed(let message) = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertTrue(message.contains("OCR read no text"), message)
        XCTAssertEqual(driver.screenshotCallCount, 3)
        // 読めなかったのが絵のせい(一色)であることを事実として添え、OCR が見た絵を証跡に持ち帰る
        XCTAssertTrue(message.contains("3 of the screenshots given to OCR was a single colour"), message)
        XCTAssertNotNil(outcome.evidenceImage, "OCR へ渡した絵を失敗の証跡に持ち帰る")
    }

    /// 文字が描かれた絵で見つからなかったときは「一色」を言わない(上の事実の添え方が常に出ないこと)
    func testDoesNotClaimABlankShotWhenTextWasDrawn() async throws {
        let (outcome, _) = await run(screenshots: [try shot("Please accept the house rules")],
                                     linkText: "Terms of Service")
        guard case .failed(let message) = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertFalse(message.contains("single colour"), message)
        XCTAssertNotNil(outcome.evidenceImage)
    }

    /// 文字の描かれた絵でも何も読めないなら、読み手の故障を確かめて理由に添える(注入口 FT_FAKE_OCR_DEAD)
    func testNamesADeadReaderInsteadOfAMissingLinkText() async throws {
        setenv(OCRDeadInjection.environmentKey, "1", 1)
        defer { unsetenv(OCRDeadInjection.environmentKey) }
        let (outcome, _) = await run(screenshots: [try shot("Please accept the Terms of Service")],
                                     linkText: "Terms of Service")
        guard case .failed(let message) = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertTrue(message.contains("OCR read nothing from a built-in image with known text either, just now"), message)
        XCTAssertFalse(message.contains("single colour"), message)
        XCTAssertFalse(message.contains("waited"), "外枠の無い呼び手(MCP)は読み手を待たない: \(message)")
    }

    /// 読み手がその瞬間に失敗していたら、外枠の中で戻るのを待って読み直す(読みは操作ではないので撃ち直しても二重にならない)
    func testWaitsForTheReaderToRecoverAndThenFindsTheLink() async throws {
        setenv(OCRDeadInjection.environmentKey, "1", 1)
        defer { unsetenv(OCRDeadInjection.environmentKey) }
        // 最初の1周(3 回撮る ≒ 1〜2 秒)が死んだまま終わってから戻す = 待つ経路を通る
        _ = await RegionText.awaitModelCompile(mode: .on)
        let revive = Task { try await Task.sleep(for: .seconds(4)); unsetenv(OCRDeadInjection.environmentKey) }
        defer { revive.cancel() }
        let (outcome, _) = await run(screenshots: [try shot("Please accept the Terms of Service")],
                                     linkText: "Terms of Service", commandTimeoutSeconds: 30)
        guard case .passed = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("located by ocr"), note)
        XCTAssertTrue(note.contains("waited") && note.contains("for the OCR reader to recover"), note)
    }

    /// 渡した絵が全部一色(描画か撮影が追いついていない)でも、外枠の中で待って撮り直す
    func testWaitsForANonBlankScreenshotWhenEveryShotWasBlank() async throws {
        _ = await RegionText.awaitModelCompile(mode: .on)
        let blank = try shot(nil)
        let (outcome, _) = await run(screenshots: [blank, blank, blank, try shot("Please accept the Terms of Service")],
                                     linkText: "Terms of Service", commandTimeoutSeconds: 30)
        guard case .passed = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("located by ocr"), note)
        XCTAssertTrue(note.contains("for a non-blank screenshot"), note)
    }

    /// 戻らなければ外枠の中で諦め、待った事実と読み手の故障の両方を言う(外枠を使い切って無情報の timeout にしない)
    func testGivesUpWithinTheCommandTimeoutWhenTheReaderStaysDead() async throws {
        setenv(OCRDeadInjection.environmentKey, "1", 1)
        defer { unsetenv(OCRDeadInjection.environmentKey) }
        // コンパイル待ちは締め切りから外す扱い(DeadlineExclusion)なので、先に済ませてから測る
        _ = await RegionText.awaitModelCompile(mode: .on)
        let clock = ContinuousClock()
        let start = clock.now
        let (outcome, _) = await run(screenshots: [try shot("Please accept the Terms of Service")],
                                     linkText: "Terms of Service", commandTimeoutSeconds: 4)
        let elapsed = clock.now - start
        guard case .failed(let message) = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertTrue(message.contains("OCR read nothing from a built-in image with known text either, just now"), message)
        XCTAssertTrue(message.contains("for the OCR reader to recover"), message)
        XCTAssertGreaterThan(elapsed, .seconds(2), "待たずに諦めた")
        // 外枠 4 秒 + 諦めた後の故障の確かめ1回ぶん
        XCTAssertLessThan(elapsed, .seconds(5), "外枠を越えて待った")
    }

    /// アプリの XCUITest の木を読んだ時間も、OCR の読み直しの予算(外枠)に数える。木の読みに 2 秒かかり読み手が死んだままの回が、
    /// 外枠 4 秒を越えて読み直さないこと(数えないと 2 + 4 秒まで読み直す)
    func testTheAppXCUITestTreeReadCountsTowardsTheCommandTimeout() async throws {
        try XCTSkipUnless(OCRSupport.osSupportsOCR, "OCR の無い macOS では OCR の経路を確かめられない")
        setenv(OCRDeadInjection.environmentKey, "1", 1)
        defer { unsetenv(OCRDeadInjection.environmentKey) }
        _ = await RegionText.awaitModelCompile(mode: .on)
        let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [[paragraph()]],
                                    screenshots: [try shot("Please accept the Terms of Service")])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [[paragraph()]])
        xcuitest.appForeground = true
        xcuitest.snapshotDelay = .seconds(2)
        let executor = StepExecutor(driver: primary, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false,
                                    tunables: RunTunables(), commandTimeoutSeconds: 4)
        executor.launchedBundleID = "com.example.links"
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"))
        step.linkText = "Terms of Service"
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await executor.execute(step)
        let elapsed = clock.now - start
        guard case .failed = outcome.status else { return XCTFail("実際は \(outcome.status)") }
        // 外枠 4 秒 + 諦めた後の故障の確かめ1回ぶん(既存の外枠のテストと同じ上限)
        XCTAssertLessThan(elapsed, .seconds(5), "XCUITest の木の読みを数えずに読み直した")
    }

    /// 生死の確認の絵そのものが、生きた読み手で読めること(読めない絵だと常に「故障」と言ってしまう)。
    /// **この機械の OCR が死んでいると落ちる**(それ自体が事実の報告)
    func testLivenessProbeImageIsReadableByAWorkingReader() async {
        let alive = await RegionText.readerIsAlive()
        XCTAssertTrue(alive, "埋め込みの絵が読めない = この Mac の Vision の文字認識が働いていないか、絵が壊れている")
    }

    func testOCRShotDefaultsArePinned() {
        XCTAssertEqual(LinkTextLocator.ocrShotAttempts, 3)
        XCTAssertEqual(LinkTextLocator.ocrReshotInterval, .milliseconds(500))
        XCTAssertEqual(LinkTextLocator.ocrBudget, .seconds(10))
    }

    /// **iOS は読みが要素のテキストと一致しない絵を撮り直す**(in-app の木は行き先の枠・絵は押し込みの遷移の途中 = 34周目 iultra F1 で
    /// 押し違いの ✅ と「見つからない」の赤)。一致した2枚目で決め、撮り直したことを注記に言う
    func testIOSRetakesWhileTheReadDoesNotMatchTheElement() async throws {
        let (outcome, driver) = await run(screenshots: [try shot("Scroll Terms of Service"), try shot("Please accept the Terms of Service")],
                                          linkText: "Terms of Service", isAndroid: false)
        guard case .passed = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertEqual(driver.screenshotCallCount, 2, "読みが要素と違う1枚目で決めた")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("retook the screenshot 1 time(s)"), outcome.driverFallback ?? "nil")
    }

    /// 最後の1枚は一致しなくても使う(OCR の誤読で毎回一致しない要素を赤にしない)・Android は撮り直さない(木が今の画面そのもの)
    func testMismatchUsesTheLastShotAndAndroidDoesNotRetake() async throws {
        let mismatched = try shot("Scroll Terms of Service")
        let (ios, iosDriver) = await run(screenshots: [mismatched], linkText: "Terms of Service", isAndroid: false)
        guard case .passed = ios.status else { XCTFail("実際は \(ios.status)"); return }
        XCTAssertEqual(iosDriver.screenshotCallCount, LinkTextLocator.ocrShotAttempts)
        let (android, androidDriver) = await run(screenshots: [mismatched], linkText: "Terms of Service")
        guard case .passed = android.status else { XCTFail("実際は \(android.status)"); return }
        XCTAssertEqual(androidDriver.screenshotCallCount, 1)
    }

    /// キーボードの枠の中の点は撃たずに失敗にする(撃つとキーを押して文字が入る)。枠の外は従来どおり撃つ
    func testRefusesToTapAPointUnderTheKeyboardAndTapsOutsideIt() async throws {
        let png = try shot("Please accept the Terms of Service")
        let (under, underDriver) = await run(screenshots: [png], linkText: "Terms of Service",
                                             keyboard: FTRect(x: 0, y: 340, width: 400, height: 460))
        guard case .failed(let message) = under.status else { XCTFail("実際は \(under.status)"); return }
        XCTAssertTrue(message.contains("under the software keyboard"), message)
        XCTAssertTrue(underDriver.coordinateTaps.isEmpty, "キーボードの下の点を撃った")
        let (clear, clearDriver) = await run(screenshots: [png], linkText: "Terms of Service",
                                             keyboard: FTRect(x: 0, y: 600, width: 400, height: 200))
        guard case .passed = clear.status else { XCTFail("実際は \(clear.status)"); return }
        XCTAssertEqual(clearDriver.coordinateTaps.count, 1)
    }

    /// 木に出ないオーバーレイ・ウィンドウの中の点も同じく撃たない
    func testRefusesToTapAPointUnderAnOverlayWindow() async throws {
        let png = try shot("Please accept the Terms of Service")
        let (under, driver) = await run(screenshots: [png], linkText: "Terms of Service",
                                        overlays: [FTRect(x: 0, y: 300, width: 400, height: 200)])
        guard case .failed(let message) = under.status else { XCTFail("実際は \(under.status)"); return }
        XCTAssertTrue(message.contains("overlay window"), message)
        XCTAssertTrue(driver.coordinateTaps.isEmpty)
        let (clear, _) = await run(screenshots: [png], linkText: "Terms of Service",
                                   overlays: [FTRect(x: 0, y: 600, width: 400, height: 100)])
        guard case .passed = clear.status else { XCTFail("実際は \(clear.status)"); return }
    }
}
