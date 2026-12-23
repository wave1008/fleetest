import CoreGraphics
import XCTest
@testable import FTCore

/// 文字の照合に使う OCR は macOS 27+ だけ(OCRSupport)。非対応を「OCR の故障」「読めなかった」に倒さないことを、注入口
/// `FT_FAKE_OCR_UNSUPPORTED` で通す(macOS 27 の上で macOS 26 として振る舞わせる)。文字があるかだけの使い方は 26 でも撃つ(DR-334)
final class OCRSupportTests: XCTestCase {
    override func tearDown() {
        unsetenv(OCRSupport.fakeUnsupportedKey)
        super.tearDown()
    }

    func testIsSupportedFollowsOSAndInjection() {
        XCTAssertTrue(OCRSupport.isSupported(environment: [:], osSupported: true))
        XCTAssertFalse(OCRSupport.isSupported(environment: [:], osSupported: false))
        XCTAssertFalse(OCRSupport.isSupported(environment: [OCRSupport.fakeUnsupportedKey: "1"], osSupported: true))
        XCTAssertTrue(OCRSupport.isSupported(environment: [OCRSupport.fakeUnsupportedKey: "0"], osSupported: true))
    }

    /// 既定は実際の OS の答え(差し替えが残ると production の門が開いたままになる)。環境変数の「非対応」は差し替えより強い
    func testTheOSAnswerIsOverriddenOnlyInsideTheTestScope() {
        XCTAssertNil(OCRSupport.osSupportsOCRForTesting.value)
        OCRSupport.withOSSupportForTesting {
            XCTAssertTrue(OCRSupport.isSupported(environment: [:]))
            XCTAssertFalse(OCRSupport.isSupported(environment: [OCRSupport.fakeUnsupportedKey: "1"]))
        }
        XCTAssertEqual(OCRSupport.isSupported(environment: [:]), OCRSupport.osSupportsOCR)
    }

    func testRequirementNamesTheOSVersion() {
        XCTAssertEqual(OCRSupport.requirement,
                       "fleetest matches or locates text with on-device OCR (Vision text recognition) only on macOS 27+")
    }

    func testPresenceOnlyUseIsAllowedOnMacOS26() {
        setenv(OCRSupport.fakeUnsupportedKey, "1", 1)
        XCTAssertFalse(OCRSupport.allows(.textMatching))
        XCTAssertTrue(OCRSupport.allows(.presenceOnly))
        unsetenv(OCRSupport.fakeUnsupportedKey)
        XCTAssertEqual(OCRSupport.allows(.textMatching), OCRSupport.osSupportsOCR, "注入を外せば実際の OS の答え(macOS 26 の機械では false)")
        XCTAssertTrue(OCRSupport.allows(.presenceOnly))
    }

    func testPresenceModeStaysOnWhereTheVisibilityModeIsOff() {
        let mac26 = [OCRSupport.fakeUnsupportedKey: "1"]
        XCTAssertEqual(RegionText.mode(environment: mac26), .off)
        XCTAssertEqual(RegionText.presenceMode(environment: mac26), .on)
        XCTAssertEqual(RegionText.presenceMode(environment: mac26.merging(["FT_OCCLUSION_OCR": "off"]) { $1 }), .off,
                       "殺しスイッチは macOS 26 の消え残りの確かめにも効く")
        XCTAssertEqual(RegionText.presenceMode(environment: [:]), .on)
        XCTAssertEqual(RegionText.mode(environment: [:]), OCRSupport.osSupportsOCR ? .on : .off, "27+ では2つが同じ値")
    }

    func testModeIsOffWhenUnsupported() {
        XCTAssertEqual(RegionText.mode(environment: [OCRSupport.fakeUnsupportedKey: "1"]), .off)
        XCTAssertEqual(RegionText.mode(environment: [OCRSupport.fakeUnsupportedKey: "1", "FT_OCCLUSION_OCR": "measure"]), .off)
    }

    func testGateThrowsInsteadOfReturningEmptyWhenUnsupported() async throws {
        setenv(OCRSupport.fakeUnsupportedKey, "1", 1)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(ctx.makeImage())
        do {
            _ = try await RegionText.recognizeObservations(image, languages: ["en-US"], use: .textMatching)
            XCTFail("非対応なのに Vision を撃った(または [] を返した)")
        } catch is OCRUnsupportedError {
        }
    }

    /// 消え残りの確かめの下回り(コンパイル)は macOS 26 でも頼む(DR-334)。門を戻すと 26 では読みが毎回コールドになる
    func testCompileIsRequestedOnMacOS26() {
        setenv(OCRSupport.fakeUnsupportedKey, "1", 1)
        let before = RegionText.modelCompileRequestCount
        RegionText.compileModelIfNeeded(mode: RegionText.presenceMode(environment: [OCRSupport.fakeUnsupportedKey: "1"]))
        XCTAssertEqual(RegionText.modelCompileRequestCount, before + 1)
    }

    /// 消え残りの確かめの読みは `.presenceOnly` で撃つ(`.textMatching` にすると macOS 26 で投げて判断不能 = 赤に戻る)
    func testClearResidualReadsWithThePresenceOnlyUse() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/FTCore/ClearResidualCheck.swift"), encoding: .utf8)
        let body = source.components(separatedBy: "static func readFieldLines(").dropFirst().first.map { String($0.prefix(900)) } ?? ""
        XCTAssertTrue(body.contains("use: .presenceOnly"), body)
        XCTAssertFalse(body.contains(".textMatching"), body)
    }

    /// 消え残りの確かめの入口に OS の門を戻さない(差し替え口が手前で返すので、配線のテストは門を戻しても緑のまま)
    func testClearResidualReadHasNoOSGate() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/FTCore/ClearResidualCheck.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("OCRSupport.isSupported"), "消え残りの確かめが macOS 26 で判断不能に戻る(DR-334)")
    }

    /// 可視性検証の近道の待ち(文字の照合の下回り)は macOS 26 では探りを撃たない
    func testReadableVisionWaitDoesNotProbeOnMacOS26() async {
        setenv(OCRSupport.fakeUnsupportedKey, "1", 1)
        RegionText.modelReadyOverrideForTesting = false
        defer { RegionText.modelReadyOverrideForTesting = nil }
        let outcome = await RegionText.awaitReadableVisionOutcome(cap: .milliseconds(1))
        XCTAssertEqual(outcome, .noProbe)
    }

    private func paragraph() -> ElementInfo {
        ElementInfo(ref: 1, type: "staticText", identifier: "terms", label: "Please accept the Terms of Service",
                    value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 360, width: 400, height: 60), depth: 1)
    }

    func testLinkTextRefusesBeforeShootingWhenUnsupported() async {
        setenv(OCRSupport.fakeUnsupportedKey, "1", 1)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[paragraph()]], screenshots: [])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: true, tunables: RunTunables())
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"))
        step.linkText = "Terms of Service"
        let outcome = await executor.execute(step)
        guard case .failed(let message) = outcome.status else { XCTFail("実際は \(outcome.status)"); return }
        XCTAssertTrue(message.contains(OCRSupport.requirement), message)
        XCTAssertEqual(driver.screenshotCallCount, 0, "撮る前に断る")
    }

    func testTypedTextIsOnScreenIsUnknownWhenUnsupported() async {
        setenv(OCRSupport.fakeUnsupportedKey, "1", 1)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[paragraph()]], screenshots: [])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: true, tunables: RunTunables())
        let answer = await executor.typedTextIsOnScreen(driver, element: paragraph(), text: "abc",
                                                        deadline: Date().addingTimeInterval(5))
        XCTAssertNil(answer.visible, "分からない(nil)= 追送しない。false に倒すと二重入力になる")
        XCTAssertEqual(answer.fact, OCRSupport.requirement)
        XCTAssertEqual(driver.screenshotCallCount, 0)
    }
}
