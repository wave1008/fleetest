import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FTCore

/// 描画崩壊の判定(`RenderCollapse`)と、実行機の義務の貯め方・区切りでの確かめ(`StepExecutor+RenderCollapse`)
final class RenderCollapseTests: XCTestCase {

    // 画面 400x800 pt・絵 400x800 px(倍率 1)
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
    private let keyboard = FTRect(x: 0, y: 500, width: 400, height: 300)
    private let texts = [FTRect(x: 20, y: 100, width: 200, height: 30), FTRect(x: 20, y: 200, width: 200, height: 30),
                         FTRect(x: 20, y: 300, width: 200, height: 30)]
    private let button = FTRect(x: 20, y: 400, width: 360, height: 50)

    private func elements(textFrames: [FTRect]? = nil) -> [ElementInfo] {
        let frames = textFrames ?? texts
        return frames.enumerated().map { i, f in
            ElementInfo(ref: i + 1, type: "staticText", identifier: nil, label: "見出し\(i)", value: nil, placeholder: nil,
                        enabled: true, frame: f, depth: 1)
        } + [ElementInfo(ref: 99, type: "button", identifier: "btn", label: "送信", value: nil, placeholder: nil,
                         enabled: true, frame: button, depth: 1)]
    }

    /// 白地に、`shapes` を紫で塗り、`inked` の枠に縞(文字の代わりの構造)を描いた絵
    /// `statusBar` = 上端に時計の代わりの構造を描く(アプリだけが崩れた形。false = 画面全体が写っていない形)
    static func png(width: Int = 400, height: Int = 800, shapes: [FTRect] = [], inked: [FTRect] = [],
                    keys: FTRect? = nil, statusBar: Bool = true) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func flip(_ r: FTRect) -> CGRect { CGRect(x: r.x, y: Double(height) - r.y - r.height, width: r.width, height: r.height) }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.4, green: 0.3, blue: 0.6, alpha: 1))
        for s in shapes { context.fill(flip(s)) }
        let clock = statusBar ? [FTRect(x: 20, y: 10, width: 60, height: 20)] : []
        for r in inked + clock + (keys.map { [$0] } ?? []) {
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            var x = r.x
            while x < r.x + r.width {
                context.fill(flip(FTRect(x: x, y: r.y, width: 2, height: r.height)))
                x += 4
            }
        }
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, context.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    private func judge(_ png: Data, elements: [ElementInfo]? = nil, keyboard: FTRect? = nil,
                       systemBarsDrawn: Bool? = nil) -> RenderCollapse.Finding? {
        RenderCollapse.judge(pngData: png, elements: elements ?? self.elements(), screen: screen, keyboard: keyboard,
                             inkThreshold: 12, minimumTextElements: RenderCollapse.minimumTextElements,
                             systemBarsDrawn: systemBarsDrawn)
    }

    // MARK: - 判定

    func testWholeAppAreaInOneColourWithTextInTheTreeIsBlank() {
        XCTAssertEqual(judge(Self.png()), .blankAppArea(textElements: 3))
    }

    /// ステータスバーまで一色 = 画面そのものが写っていない(アプリの描画の崩れとは書き分ける)
    func testWholeScreenInOneColourIncludingTheStatusBarIsNotCaptured() {
        XCTAssertEqual(judge(Self.png(statusBar: false)), .wholeScreenBlank(textElements: 3))
        // アプリの窓だけを描いた絵(iOS の in-app。ステータスバーは写らない)の全体の一色は、画面ごとではなくアプリの面が一色
        XCTAssertEqual(judge(Self.png(statusBar: false), systemBarsDrawn: false), .blankAppArea(textElements: 3))
        XCTAssertEqual(judge(Self.png(statusBar: false), systemBarsDrawn: true), .wholeScreenBlank(textElements: 3))
    }

    /// キーボード以外が真っ白(キーボードの範囲は除いて見る)
    func testBlankAboveTheKeyboardIsBlank() {
        let png = Self.png(keys: keyboard)
        XCTAssertEqual(judge(png, keyboard: keyboard), .blankAppArea(textElements: 3))
    }

    /// 形は描けているが文字が1つも無い(Compose の崩壊の形)
    func testShapesWithoutAnyTextIsNoTextDrawn() {
        XCTAssertEqual(judge(Self.png(shapes: [button])), .noTextDrawn(textElements: 3))
    }

    func testOneDrawnTextMeansNotCollapsed() {
        XCTAssertNil(judge(Self.png(shapes: [button], inked: [texts[1]])))
    }

    func testAllTextsDrawnIsNotCollapsed() {
        XCTAssertNil(judge(Self.png(shapes: [button], inked: texts)))
    }

    /// 文字の要素が閾値未満なら、文字が無いだけでは言わない(ラベルだけの単色の箱で偶然そろう)
    func testTooFewTextElementsAreNotJudgedForMissingText() {
        XCTAssertNil(judge(Self.png(shapes: [button]), elements: elements(textFrames: Array(texts.prefix(2)))))
    }

    /// 木に文字が無ければ一色でも言わない(白い画面そのものが正常かもしれない)
    func testBlankWithoutTextInTheTreeIsNotJudged() {
        XCTAssertNil(judge(Self.png(), elements: elements(textFrames: [])))
    }

    /// 絵と木の縦横が違う(横向きで絵だけ縦)なら判定しない
    func testOrientationMismatchIsNotJudged() {
        XCTAssertNil(judge(Self.png(width: 800, height: 400)))
    }

    /// キーボードの下の文字の要素は数えない(下にあって見えないのは崩壊ではない)
    func testTextUnderTheKeyboardIsNotCounted() {
        let under = texts + [FTRect(x: 20, y: 600, width: 200, height: 30)]
        let found = RenderCollapse.textElements(
            in: elements(textFrames: under), screen: screen,
            appArea: RenderCollapse.appArea(elements: elements(textFrames: under), screen: screen, keyboard: keyboard)!)
        XCTAssertEqual(found.count, 3)
    }

    /// Simulator の iOS の自前描画と、フレームワークが分からないときだけ確かめる
    func testOnlySelfRenderedOrUnknownFrameworksOnIOSSimulatorsAreChecked() {
        XCTAssertTrue(RenderCollapse.checks(platform: "ios", physical: false, framework: .compose))
        XCTAssertTrue(RenderCollapse.checks(platform: "ios", physical: false, framework: .flutter))
        XCTAssertTrue(RenderCollapse.checks(platform: "ios", physical: false, framework: nil))
        for framework in [AppUIFramework.swiftUI, .uikit, .reactNative] {
            XCTAssertFalse(RenderCollapse.checks(platform: "ios", physical: false, framework: framework),
                           "\(framework)")
        }
        XCTAssertFalse(RenderCollapse.checks(platform: "ios", physical: true, framework: .compose))
        XCTAssertFalse(RenderCollapse.checks(platform: "android", physical: false, framework: .compose))
    }

    func testDefaultsArePinned() {
        XCTAssertEqual(RenderCollapse.minimumTextElements, 3)
        XCTAssertEqual(RenderCollapse.orientationTolerance, 0.02)
        XCTAssertEqual(StepExecutor.renderCollapseRetakeSeconds, 1.0)
    }

    // MARK: - 測る回数と復号

    /// `inks` の順に答える測り手を渡し、答えと測った回数を返す
    private func undrawn(_ inks: [Double?]) -> (count: Int?, calls: Int) {
        let frames = inks.indices.map { FTRect(x: 0, y: Double($0) * 10, width: 100, height: 10) }
        let targets = elements(textFrames: frames).filter { $0.type == "staticText" }
        var calls = 0
        let count = RenderCollapse.undrawnCount(targets, inkThreshold: 12, minimum: 3) { element in
            calls += 1
            return inks[element.ref - 1]
        }
        return (count, calls)
    }

    /// 1つ描けていると分かったら残りを測らない(答えには出ないので回数で見る)。全部が無地なら全部測る
    func testMeasuringStopsAtTheFirstDrawnText() {
        for (inks, count, calls) in [([40, 0, 0, 0], nil, 1), ([0, 40, 0, 0], nil, 2),
                                     ([0, 0, 0, 40], nil, 4), ([0, 0, 0, 0], 4, 4)] as [([Double?], Int?, Int)] {
            let result = undrawn(inks)
            XCTAssertEqual(result.count, count, "\(inks)")
            XCTAssertEqual(result.calls, calls, "\(inks)")
        }
    }

    /// 閾値ちょうどは描けている側
    func testInkExactlyAtTheThresholdCountsAsDrawn() {
        XCTAssertNil(undrawn([0, 0, 0, 12]).count)
        XCTAssertEqual(undrawn([0, 0, 0, 11.999]).count, 4)
    }

    /// 測れない要素は数えず、測れた数で下限を見る。測れない要素の後も見続ける
    func testUnmeasurableTextsAreNotCounted() {
        XCTAssertEqual(undrawn([nil, 0, 0, 0]).count, 3)
        XCTAssertNil(undrawn([nil, 0, 0]).count)
        XCTAssertNil(undrawn([nil, 0, 0, 0, 40]).count)
    }

    /// 1つの復号済みの絵を使い回しても、PNG から毎回測るのと同じ値(縮小描画の後の切り抜きも含む)
    func testSharedImageGivesTheSameValuesAsThePNG() throws {
        let png = Self.png(shapes: [button], inked: [texts[1]])
        let image = try XCTUnwrap(RegionInk.decode(png))
        let area = FTRect(x: 0, y: 60, width: 400, height: 690)
        let blankPart = FTRect(x: 0, y: 500, width: 400, height: 200)
        for _ in 0..<2 {
            for region in [area, blankPart] {
                XCTAssertEqual(RenderCollapse.isUniform(image: image, region: region, screen: screen),
                               RenderCollapse.isUniform(pngData: png, region: region, screen: screen))
            }
            // 倍率 1 以外・画面の外へはみ出す枠・画面の外の枠(nil)も通す
            let half = FTRect(x: 0, y: 0, width: 200, height: 400)
            for frame in texts + [button, FTRect(x: 350, y: 80, width: 100, height: 60),
                                  FTRect(x: 900, y: 0, width: 10, height: 10)] {
                for screen in [screen, half] {
                    XCTAssertEqual(RegionInk.luminanceStdDev(image: image, frame: frame, screen: screen),
                                   RegionInk.luminanceStdDev(pngData: png, frame: frame, screen: screen), "\(frame)")
                }
            }
        }
        XCTAssertEqual(RenderCollapse.isUniform(image: image, region: area, screen: screen), false)
        XCTAssertEqual(RenderCollapse.isUniform(image: image, region: blankPart, screen: screen), true)
    }

    /// `judge` の領域と要素の測定は1回だけ復号した絵を使い、PNG を受ける版(呼ぶたびに復号する)を使わない
    /// (一色のときの `isUniformBlank` だけは別)。戻っても答えは同じなのでソースで見る
    func testJudgeDecodesThePNGOnce() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore/RenderCollapse.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "public static func judge("))
        let end = try XCTUnwrap(text.range(of: "static func undrawnCount(", range: start.upperBound..<text.endIndex))
        let body = text[start.upperBound..<end.lowerBound]
        XCTAssertEqual(body.components(separatedBy: "RegionInk.decode(").count - 1, 1)
        XCTAssertFalse(body.contains("luminanceStdDev(pngData:"))
        XCTAssertFalse(body.contains(" isUniform(pngData:"))
    }

    func testUnreadablePNGIsNotJudged() {
        XCTAssertNil(judge(Data()))
        XCTAssertNil(judge(Data([1, 2, 3])))
    }

    // MARK: - 実行機

    private func executor(screenshots: [Data], enabled: Bool = true) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements()])
        driver.screenshots = screenshots
        let executor = StepExecutor(driver: driver, occlusionGuardEnabled: false, isAndroid: false, tunables: RunTunables())
        executor.renderCollapseCheckEnabled = enabled
        return (executor, driver)
    }

    /// 画素を見ずに緑になった検証の後、区切りで崩壊を言う(失敗文に検証を名指しする)
    func testUnverifiedAssertionThenCollapsedScreenIsReported() async throws {
        let (executor, _) = executor(screenshots: [Self.png(shapes: [button])])
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let verdict = await executor.renderCollapseVerdict()
        let message = try XCTUnwrap(verdict)
        XCTAssertTrue(message.contains("the screen is not rendered"), message)
        XCTAssertTrue(message.contains("none of the 3 text element(s)"), message)
        XCTAssertTrue(message.contains("exists"), message)
        let again = await executor.renderCollapseVerdict()
        XCTAssertNil(again, "義務は1回の確かめで下りる")
    }

    /// 木から読んだだけの検証(select・掴んだ値で済ませた textIs)も義務に数え、確認が1度も無い回は「いつから」を言い分ける
    func testTreeReadChecksCountAndTheMessageNamesTheScenarioStart() async throws {
        let (executor, _) = executor(screenshots: [Self.png(shapes: [button])])
        let select = FlowStep(action: "select", locator: FlowLocator(id: "btn"))
        executor.noteTreeReadCheck("select", step: select, status: .passed, afterExecution: true)
        executor.noteTreeReadCheck("textEquals", step: FlowStep(assert: "textEquals", locator: FlowLocator(id: "btn")),
                                   status: .passed, afterExecution: false)
        let verdict = await executor.renderCollapseVerdict()
        let message = try XCTUnwrap(verdict)
        XCTAssertTrue(message.contains("2 check(s) since the start of the scenario"), message)
        XCTAssertTrue(message.contains("select"), message)
        XCTAssertTrue(message.contains("textEquals"), message)
    }

    /// 掴んだ値で済ませた回は前のステップの `pixelsShowedTextThisStep` を引き継がない(画素は見ていない)
    func testHeldValueCheckIgnoresStalePixelFlag() async {
        let (executor, _) = executor(screenshots: [Self.png(shapes: [button])])
        executor.pixelsShowedTextThisStep = true
        executor.noteTreeReadCheck("textEquals", step: FlowStep(assert: "textEquals"), status: .passed, afterExecution: false)
        XCTAssertEqual(executor.assertionsWithoutPixelProof.count, 1)
    }

    func testHealthyScreenIsNotReported() async {
        let (executor, _) = executor(screenshots: [Self.png(shapes: [button], inked: texts)])
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        let verdict = await executor.renderCollapseVerdict()
        XCTAssertNil(verdict)
    }

    /// 1枚目だけ崩れて見えた(遷移の一瞬)なら言わない
    func testCollapseSeenOnlyOnceIsNotReported() async {
        let (executor, driver) = executor(screenshots: [Self.png(), Self.png(shapes: [button], inked: texts)])
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        let verdict = await executor.renderCollapseVerdict()
        XCTAssertNil(verdict)
        XCTAssertEqual(driver.screenshotCallCount, 2, "撮り直して確かめるはず")
    }

    /// 検証が無ければ撮らない(費用は文字の検証が届かなかった区間だけ)
    func testNoPendingAssertionTakesNoScreenshot() async {
        let (executor, driver) = executor(screenshots: [Self.png()])
        let verdict = await executor.renderCollapseVerdict()
        XCTAssertNil(verdict)
        XCTAssertEqual(driver.screenshotCallCount, 0)
    }

    /// 画素で文字を確かめた検証は義務を下ろす
    func testPixelProofClearsTheDuty() async {
        let (executor, driver) = executor(screenshots: [Self.png()])
        executor.noteAssertionForRenderCollapse("exists", step: FlowStep(assert: "exists", locator: FlowLocator(id: "a")),
                                                status: .passed)
        executor.pixelsShowedTextThisStep = true
        executor.noteAssertionForRenderCollapse("textEquals", step: FlowStep(assert: "textEquals"), status: .passed)
        let verdict = await executor.renderCollapseVerdict()
        XCTAssertNil(verdict)
        XCTAssertEqual(driver.screenshotCallCount, 0)
    }

    /// 無効(実機・Android)なら貯めず撮らない
    func testDisabledDoesNothing() async {
        let (executor, driver) = executor(screenshots: [Self.png()], enabled: false)
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        let verdict = await executor.renderCollapseVerdict()
        XCTAssertNil(verdict)
        XCTAssertEqual(driver.screenshotCallCount, 0)
    }

    /// 計測の切り替え: 緑の検証のたびに確かめて、崩壊ならその検証を赤にする
    func testEveryAssertionModeTurnsThePassingCheckRed() async {
        let (executor, _) = executor(screenshots: [Self.png()])
        executor.renderCollapseEveryAssertion = true
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the app's area of the screenshot is a single colour"), message)
    }

    /// 陽性対照の注入は判定の答えだけを差し替える
    func testInjectionReportsCollapseOnAHealthyScreen() async {
        let (executor, _) = executor(screenshots: [Self.png(shapes: [button], inked: texts)])
        executor.renderCollapseInjected = true
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        let verdict = await executor.renderCollapseVerdict()
        XCTAssertNotNil(verdict)
    }

    // MARK: - 横向き(画素は縦のまま・向きは PNG の申告だけ)

    /// 表示が 800×400 の横向きの絵。保存の画素は 400×800 で、EXIF の向き 6(時計回り 90° で表示)を持つ
    private func landscapePNG(inked: [FTRect], orientation: Int?) throws -> Data {
        let shown = Self.png(width: 800, height: 400, inked: inked, statusBar: false)
        let image = try XCTUnwrap(RegionInk.decode(shown))
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // 表示の絵を反時計回り 90° で保存する(CGContext の原点は左下)
        context.translateBy(x: 400, y: 0)
        context.rotate(by: .pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: 800, height: 400))
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(dest, try XCTUnwrap(context.makeImage()), properties)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private let landscapeTexts = [FTRect(x: 450, y: 80, width: 200, height: 30), FTRect(x: 450, y: 160, width: 200, height: 30),
                                  FTRect(x: 450, y: 240, width: 200, height: 30)]

    private func landscapeRun(_ png: Data) async -> (verdict: String?, published: [DeviceScreenState?]) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements(textFrames: landscapeTexts)])
        driver.screenOrientation = .landscape
        driver.screenshots = [png]
        let executor = StepExecutor(driver: driver, occlusionGuardEnabled: false, isAndroid: false, tunables: RunTunables())
        executor.renderCollapseCheckEnabled = true
        let published = LockedValue<[DeviceScreenState?]>([])
        executor.screenStatePublisher = { state in published.withLock { $0.append(state) } }
        executor.noteTreeReadCheck("select", step: FlowStep(action: "select"), status: .passed, afterExecution: false)
        let verdict = await executor.renderCollapseVerdict()
        return (verdict, published.value)
    }

    func testLandscapeScreenIsJudgedInTheDisplayOrientation() async throws {
        let drawn = await landscapeRun(try landscapePNG(inked: landscapeTexts, orientation: 6))
        XCTAssertNil(drawn.verdict)
        XCTAssertEqual(drawn.published, [nil], "描けていると言えた回は公表を消す")
        let blankText = await landscapeRun(try landscapePNG(inked: [FTRect(x: 20, y: 300, width: 100, height: 40)],
                                                            orientation: 6))
        XCTAssertNotNil(blankText.verdict, "文字が描かれていない横向きの画面")
    }

    /// 向きを合わせられない絵では、崩れているとも描けているとも言わない
    func testUnorientableLandscapeScreenIsNotJudged() async throws {
        let result = await landscapeRun(try landscapePNG(inked: landscapeTexts, orientation: nil))
        XCTAssertNil(result.verdict)
        XCTAssertEqual(result.published, [])
    }

    /// iPhone の横向きはステータスバーが無い = 全面の一色を「ステータスバーごと」と言わない。iPad・開いた Duo の高さは従来どおり
    func testLandscapePhoneDoesNotClaimAStatusBar() {
        for (width, height, whole) in [(800.0, 400.0, false), (1180.0, 820.0, true), (951.0, 669.0, true),
                                       (400.0, 800.0, true)] {
            let finding = RenderCollapse.judge(
                pngData: Self.png(width: Int(width), height: Int(height), statusBar: false),
                elements: elements(textFrames: [FTRect(x: 20, y: 100, width: 200, height: 30)]),
                screen: FTRect(x: 0, y: 0, width: width, height: height), keyboard: nil, inkThreshold: 12,
                minimumTextElements: RenderCollapse.minimumTextElements, systemBarsDrawn: true)
            XCTAssertEqual(finding, whole ? .wholeScreenBlank(textElements: 1) : .blankAppArea(textElements: 1),
                           "\(width)x\(height)")
        }
    }

    /// 回した後も要素の枠が回す前の木のままの間は判定しない。配置し直されたら判定する
    func testStaleLayoutAfterRotationIsNotJudged() async throws {
        let stale = elements(textFrames: landscapeTexts)
        var before = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                      elements: stale, truncatedCount: 0)
        for (baseline, judged) in [(stale, false), (elements(), true)] {
            before.elements = baseline
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [stale])
            driver.screenOrientation = .landscape
            driver.screenshots = [try landscapePNG(inked: [], orientation: 6)]
            let executor = StepExecutor(driver: driver, occlusionGuardEnabled: false, isAndroid: false, tunables: RunTunables())
            executor.renderCollapseCheckEnabled = true
            executor.rotationBaseline = (.landscape, before)
            executor.noteTreeReadCheck("select", step: FlowStep(action: "select"), status: .passed, afterExecution: false)
            let verdict = await executor.renderCollapseVerdict()
            XCTAssertEqual(verdict != nil, judged)
        }
    }

    /// 確かめる文字の要素が無い回・絵が読めない回は、描けていると言わない(公表に触らない)
    func testScreenWithNothingToJudgeDoesNotClearThePublishedState() async {
        for (tree, png, label) in [([ElementInfo](), Self.png(shapes: [button]), "文字の要素が無い"),
                                   (elements(), Data([1, 2, 3]), "絵が読めない")] {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree])
            driver.screenshots = [png]
            let executor = StepExecutor(driver: driver, occlusionGuardEnabled: false, isAndroid: false, tunables: RunTunables())
            executor.renderCollapseCheckEnabled = true
            let published = LockedValue<[DeviceScreenState?]>([])
            executor.screenStatePublisher = { state in published.withLock { $0.append(state) } }
            executor.noteTreeReadCheck("select", step: FlowStep(action: "select"), status: .passed, afterExecution: false)
            let verdict = await executor.renderCollapseVerdict()
            XCTAssertNil(verdict, label)
            XCTAssertEqual(published.value, [], label)
        }
    }
}
