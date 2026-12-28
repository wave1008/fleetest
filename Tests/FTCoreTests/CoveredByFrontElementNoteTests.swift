import XCTest
@testable import FTCore

/// 塗り順が本物の木で、tap なら撃つ前に断る覆いの下にある要素への exist は、合否を変えずに `covered-by-front-element` を付ける
/// (35周目 im4 F2: RN の払う前の行の裏のスワイプのボタンへの exist が 13/13 で ✅、同じ要素への tap は「露出 0」で断っていた)
final class CoveredByFrontElementNoteTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, _ id: String, _ label: String, _ frame: FTRect, z: Int?, depth: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, z: z)
    }

    private func exist(_ elements: [ElementInfo]) async -> StepOutcome {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn_archive"),
                                               timeout: 0, occlusionGuard: true))
    }

    func testExistUnderAPressableRowIsNotedButStillPasses() async {
        // 行(手前・z 2)がボタン(裏・z 1)を丸ごと覆う = 払う前のスワイプのボタン
        let row = element(1, "clickable", "sw_row_3", "行 3", FTRect(x: 0, y: 300, width: 400, height: 60), z: 2, depth: 1)
        let button = element(2, "button", "btn_archive", "アーカイブ", FTRect(x: 300, y: 300, width: 100, height: 60), z: 1, depth: 1)
        let outcome = await exist([row, button])
        guard case .passed = outcome.status else { return XCTFail("合否を変えた: \(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.coveredByFrontElement), "\(outcome.notes)")
        XCTAssertTrue(outcome.driverFallback?.contains("an element drawn in front of it covers it") == true,
                      "文言がステップの説明に出ない: \(outcome.driverFallback ?? "nil")")
    }

    func testNoNoteWhenNothingCoversOrPaintOrderIsUnknown() async {
        let row = element(1, "clickable", "sw_row_3", "行 3", FTRect(x: 0, y: 300, width: 280, height: 60), z: 2, depth: 1)
        let button = element(2, "button", "btn_archive", "アーカイブ", FTRect(x: 300, y: 300, width: 100, height: 60), z: 1, depth: 1)
        let apart = await exist([row, button])
        XCTAssertFalse(apart.notes.contains(.coveredByFrontElement), "覆われていないのに付いた")
        // 塗り順の無い木(z が無い = SwiftUI・CMP・Flutter)では推測しない
        // 行を木の後ろ(ref 3)に置く = 木の順で読めば行が手前。塗り順を見ない実装ならここで注記が出る
        var coveringRow = row; coveringRow.frame = FTRect(x: 0, y: 300, width: 400, height: 60); coveringRow.z = nil; coveringRow.ref = 3
        var bare = button; bare.z = nil
        let unknown = await exist([coveringRow, bare])
        XCTAssertFalse(unknown.notes.contains(.coveredByFrontElement), "塗り順の無い木で手前を推測した")
    }

    /// 在り続けた覆われた要素への notExist の赤は覆いを名指す(36周目 im4 F2: 「element still exists」だけだった)。塗り順の無い木では言わない
    func testNotExistFailureNamesTheFrontElementOnlyWithPaintOrder() async {
        let row = element(1, "clickable", "sw_row_3", "行 3", FTRect(x: 0, y: 300, width: 400, height: 60), z: 2, depth: 1)
        let button = element(2, "button", "btn_archive", "アーカイブ", FTRect(x: 300, y: 300, width: 100, height: 60), z: 1, depth: 1)
        let real = await notExist([row, button])
        XCTAssertTrue(real.contains("#sw_row_3 covers it"), real)
        var coveringRow = row; coveringRow.z = nil; coveringRow.ref = 3
        var bare = button; bare.z = nil
        let unknown = await notExist([coveringRow, bare])
        XCTAssertTrue(unknown.contains("element still exists"), unknown)
        XCTAssertFalse(unknown.contains("covers it"), "塗り順の無い木で手前を推測した: \(unknown)")
    }

    private func notExist(_ elements: [ElementInfo]) async -> String {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "btn_archive"), timeout: 0))
        guard case .failed(let message) = outcome.status else { return "not failed: \(outcome.status)" }
        return message
    }

    /// Android のアプリ自身のダイアログの窓が手前のとき、見つからない exist の赤はダイアログを名指す(36周目 amax F2。tap の赤と同じ)
    func testExistFailureNamesTheAppsOwnDialogWindow() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[
            element(1, "button", "btn_open", "開く", FTRect(x: 0, y: 100, width: 200, height: 60), z: nil, depth: 1)]])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: true, tunables: RunTunables())
        executor.foregroundWindowLines = { _ in ["com.example.app/Dialog " + OwnDialogWindows.marker] }
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_behind"), timeout: 0))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the app's own dialog window is in front"), message)
    }
}

/// 塗り順の分からない木で、重なる要素のラベルが対象の枠に描かれていたら注記を付ける(合否は変えない)。
/// 実測の形: E2EY-Flutter の Android の半分のシートの裏の行 `#row_main_10`(本文 10)にシートの行 `#queue_row_02`(キュー 02)が重なる
final class CoverReadOnScreenNoteTests: XCTestCase {
    override func tearDown() {
        RegionText.readRecognizeOverrideForTesting = nil
        RegionText.modelReadyOverrideForTesting = nil
        super.tearDown()
    }

    private let row = ElementInfo(ref: 1, type: "button", identifier: "row_main_10", label: "本文 10", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: 300, width: 300, height: 60), depth: 3)
    private let sheetRow = ElementInfo(ref: 2, type: "button", identifier: "queue_row_02", label: "キュー 02", value: nil,
                                       placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 320, width: 300, height: 60), depth: 3)

    private func exist(read: [String], ocr: RegionTextGateMode = .on, tree: [ElementInfo]? = nil) async -> StepOutcome {
        RegionText.readRecognizeOverrideForTesting = { _ in read }
        // 読みは近道と同じ門(コンパイル済み)を通る
        RegionText.modelReadyOverrideForTesting = true
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree ?? [row, sheetRow]],
                                   screenshots: [StepExecutorTests.inkedPNG])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: ocr, isAndroid: true, tunables: RunTunables(),
                                    uiFramework: .flutter)
        return await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_main_10"),
                                               timeout: 0, occlusionGuard: true))
    }

    func testOtherLabelDrawnInTheTargetFrameIsNoted() async {
        let outcome = await exist(read: ["キュー02"])
        guard case .passed = outcome.status else { return XCTFail("合否を変えた: \(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
        XCTAssertTrue(outcome.driverFallback?.contains("the text drawn where it is belongs to another element") == true,
                      "文言がステップの説明に出ない: \(outcome.driverFallback ?? "nil")")
    }

    /// 覆いの文字が行の中心を外れる形(実測: Flutter の貼り付く見出し・下部バーの左右のボタン)。同じ画素でも、木の子・結合ラベルの一部は覆いと言わない
    func testACoverWhoseTextMissesTheCentreIsNoted() async {
        func small(_ label: String, depth: Int = 3) -> ElementInfo {
            ElementInfo(ref: 2, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 16, y: 320, width: 60, height: 20), depth: depth)
        }
        let header = await exist(read: ["セクション E"], tree: [row, small("セクション E")])
        XCTAssertTrue(header.notes.contains(.coveredByFrontElementReadOnScreen), "\(header.notes)")
        let child = await exist(read: ["セクション E"], tree: [row, small("セクション E", depth: 4)])
        XCTAssertFalse(child.notes.contains(.coveredByFrontElementReadOnScreen), "行の子は覆いではない: \(child.notes)")
        let part = await exist(read: ["本文"], tree: [row, small("本文")])
        XCTAssertFalse(part.notes.contains(.coveredByFrontElementReadOnScreen), "自分のラベルの一部: \(part.notes)")
    }

    /// 塗り順が本物の木(RN・View)でも、幾何で言えない覆いは画素で読む。奥に描かれる要素は覆いと言わない
    func testRealPaintOrderReadsOnlyFrontElements() async {
        func noted(coverZ: Int) async -> Bool {
            var back = row; back.z = 1
            var cover = sheetRow; cover.z = coverZ; cover.type = "staticText"
            RegionText.readRecognizeOverrideForTesting = { _ in ["キュー02"] }
            RegionText.modelReadyOverrideForTesting = true
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[back, cover]],
                                       screenshots: [StepExecutorTests.inkedPNG])
            let executor = StepExecutor(driver: driver, occlusionOCRMode: .on, isAndroid: true, tunables: RunTunables(),
                                        uiFramework: .reactNative)
            return await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row_main_10"), timeout: 0,
                                                   occlusionGuard: true)).notes.contains(.coveredByFrontElementReadOnScreen)
        }
        let front = await noted(coverZ: 2)
        XCTAssertTrue(front)
        let behind = await noted(coverZ: 0)
        XCTAssertFalse(behind)
    }

    func testOwnTextDrawnIsNotNoted() async {
        let outcome = await exist(read: ["本文 10"])
        XCTAssertFalse(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
    }

    /// どちらのラベルも読めない(アイコン等)なら何も言わない
    func testNothingReadIsNotNoted() async {
        let outcome = await exist(read: [])
        XCTAssertFalse(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
    }

    func testOCROffDoesNotRead() async {
        let outcome = await exist(read: ["キュー02"], ocr: .off)
        XCTAssertFalse(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
    }

    /// 確かめの経路も、押し出されていく同じ要素の別の実体(同じ id・同じ大きさ・画面の左へはみ出し)を覆いと言わない
    func testOutgoingInstanceIsNotNotedOnVerification() async {
        var outgoing = row
        outgoing.ref = 4
        outgoing.label = "本文 09"
        outgoing.frame = FTRect(x: -150, y: 300, width: 300, height: 60)
        let outcome = await exist(read: ["本文 09"], tree: [row, outgoing])
        XCTAssertFalse(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
    }

    /// 実測の形: 対象に選ばれたのが押し出されていく古い実体(画面の左へはみ出し)で、新しい実体の文字が読める回も覆いと言わない
    func testOutgoingTargetWithItsIncomingTwinIsNotNoted() async {
        var outgoing = row
        outgoing.ref = 4
        outgoing.frame = FTRect(x: -150, y: 300, width: 300, height: 60)
        var incoming = row
        incoming.label = "本文 11"
        let outcome = await exist(read: ["本文 11"], tree: [outgoing, incoming])
        XCTAssertFalse(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
    }

    /// 対象を丸ごと含む要素(祖先・容器)は重なりに数えない
    func testContainerIsNotACover() async {
        let list = ElementInfo(ref: 3, type: "scrollView", identifier: "list", label: "一覧", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 500), depth: 2)
        let outcome = await exist(read: ["一覧"], tree: [list, row])
        XCTAssertFalse(outcome.notes.contains(.coveredByFrontElementReadOnScreen), "\(outcome.notes)")
    }
}

/// 撃つ前の確かめ: 塗り順の分からない木で、座標で撃った tap の対象の枠に重なる要素の文字(ラベル、無ければ値)が描かれていたら注記。
/// 実測の形: E2EX-Flutter の Android のオートコンプリートの候補 `#auto_opt_japan`(Japan)の木の中心に欄(値 "Ja")が描かれ、押すと欄に当たる
final class TapTargetDrawnOverTests: XCTestCase {
    override func tearDown() {
        RegionText.readRecognizeOverrideForTesting = nil
        RegionText.modelReadyOverrideForTesting = nil
        super.tearDown()
    }

    private let option = ElementInfo(ref: 1, type: "button", identifier: "auto_opt_japan", label: "Japan", value: nil,
                                     placeholder: nil, enabled: true, frame: FTRect(x: 10, y: 300, width: 200, height: 40), depth: 3)
    private let field = ElementInfo(ref: 2, type: "textField", identifier: nil, label: nil, value: "Ja",
                                    placeholder: nil, enabled: true, frame: FTRect(x: 10, y: 315, width: 300, height: 40), depth: 3)
    /// 外に押せる片を残さない覆い(上に 2pt の帯だけ = 床 8pt 未満)。片が残ると iOS は片を押して通る(DR-333)ので、断る経路はこの枠で見る。
    /// 対象を丸ごと包む枠は覆いの候補にならない(`coverDrawnOver` の encloses)ので包ませない
    private let fullCover = FTRect(x: 5, y: 302, width: 300, height: 40)

    private func tap(read: [String], delivery: TapDelivery? = nil, isAndroid: Bool = true,
                     framework: AppUIFramework = .flutter, inAppPrimary: Bool = false,
                     log: CallLog = CallLog(), coverID: String? = nil, coverFrame: FTRect? = nil,
                     neighbour: String? = nil) async -> StepOutcome {
        RegionText.readRecognizeOverrideForTesting = { _ in read }
        RegionText.modelReadyOverrideForTesting = true
        var cover = field
        cover.identifier = coverID
        if let coverFrame { cover.frame = coverFrame }
        var tree = [option, cover]
        if let neighbour {
            // 対象の枠の上の縁だけに重なる、覆いの隣の行
            tree.append(ElementInfo(ref: 90, type: "button", identifier: "neighbour", label: neighbour, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: option.frame.x, y: option.frame.y - 30, width: option.frame.width, height: 36), depth: option.depth))
        }
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [tree],
                                   screenshots: [StepExecutorTests.inkedPNG])
        driver.tapDeliveryAnswer = delivery
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inAppPrimary, occlusionOCRMode: .on,
                                    isAndroid: isAndroid, tunables: RunTunables(), uiFramework: framework)
        return await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "auto_opt_japan"), timeout: 0))
    }

    func testFieldTextDrawnInTheOptionFrameIsNoted() async {
        let outcome = await tap(read: ["Ja"])
        guard case .passed = outcome.status else { return XCTFail("合否を変えた: \(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.tapTargetDrawnOver), "\(outcome.notes)")
        XCTAssertTrue(outcome.driverFallback?.contains("(a textField, which reads \"Ja\")") == true, outcome.driverFallback ?? "nil")
    }

    func testOwnTextDrawnIsNotNoted() async {
        let outcome = await tap(read: ["Japan"])
        XCTAssertFalse(outcome.notes.contains(.tapTargetDrawnOver), "\(outcome.notes)")
    }

    /// inapp-boost の in-app も撃たずに断る(DR-240)。activate は覆いを素通りして要素へ届く = 押すと人には押せない物を押した緑になる。
    /// 自分の文字なら in-app でも撃つ
    func testInAppPrimaryIsAlsoRefusedBeforeTapping() async {
        let log = CallLog()
        let outcome = await tap(read: ["Ja"], delivery: .activate, isAndroid: false, framework: .swiftUI, inAppPrimary: true, log: log,
                                coverFrame: fullCover)
        guard case .failed(let message) = outcome.status else { return XCTFail("断らなかった: \(outcome.status)") }
        XCTAssertTrue(message.contains("did not touch") && message.contains("nothing was touched"), message)
        XCTAssertTrue(outcome.notes.contains(.tapTargetDrawnOver), "\(outcome.notes)")
        XCTAssertFalse(log.entries.contains { $0.contains(".tap(") }, "撃った: \(log.entries)")
        let ownLog = CallLog()
        let own = await tap(read: ["Japan"], delivery: .activate, isAndroid: false, framework: .swiftUI, inAppPrimary: true, log: ownLog)
        guard case .passed = own.status else { return XCTFail("自分の文字で断った: \(own.status)") }
        XCTAssertTrue(ownLog.entries.contains { $0.contains(".tap(") }, "\(ownLog.entries)")
    }

    /// Android は断らず、撃ったうえで注記(合否は変えない)
    func testAndroidStillTapsWithANote() async {
        let log = CallLog()
        let outcome = await tap(read: ["Ja"], log: log)
        guard case .passed = outcome.status else { return XCTFail("Android で合否を変えた: \(outcome.status)") }
        XCTAssertTrue(log.entries.contains { $0.contains(".tap(") }, "\(log.entries)")
    }

    /// XCUITest が座標で押す iOS(xcuitest モード)は、覆いの文字が読めたら撃たずに断る(DR-234)。自分の文字なら撃つ
    func testCoordinateTouchOnIOSIsRefusedBeforeTapping() async {
        let log = CallLog()
        let outcome = await tap(read: ["Ja"], isAndroid: false, framework: .swiftUI, log: log, coverFrame: fullCover)
        guard case .failed(let message) = outcome.status else { return XCTFail("断らなかった: \(outcome.status)") }
        XCTAssertTrue(message.contains("did not touch") && message.contains("shows the text of a textField (\"Ja\")"), message)
        XCTAssertTrue(message.contains("nothing was touched"), message)
        XCTAssertFalse(log.entries.contains { $0.contains(".tap(") }, "撃った: \(log.entries)")
        let ownLog = CallLog()
        let own = await tap(read: ["Japan"], isAndroid: false, framework: .swiftUI, log: ownLog)
        guard case .passed = own.status else { return XCTFail("自分の文字で断った: \(own.status)") }
        XCTAssertTrue(ownLog.entries.contains { $0.contains(".tap(") }, "\(ownLog.entries)")
    }

    /// 押し出されていく同じ要素の別の実体(同じ id・同じ大きさ・画面の左へはみ出し = 画面の遷移の途中)は覆いではない = 読まずに押す
    func testOutgoingInstanceOfTheSameElementIsNotACover() async {
        let log = CallLog()
        let outcome = await tap(read: ["Ja"], isAndroid: false, framework: .swiftUI, log: log, coverID: "auto_opt_japan",
                                coverFrame: FTRect(x: -80, y: 300, width: 200, height: 40))
        guard case .passed = outcome.status else { return XCTFail("押し出されていく実体で断った: \(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.tapTargetDrawnOver), "\(outcome.notes)")
        XCTAssertTrue(log.entries.contains { $0.contains(".tap(") }, "\(log.entries)")
    }

    /// 反例: 同じ id でも画面の中に収まった覆い(使い回しの id のシートの行・ピン)は今までどおり覆い = 撃たずに断る
    func testSameIdentifierCoverInsideTheScreenStillRefuses() async {
        let outcome = await tap(read: ["Ja"], isAndroid: false, framework: .swiftUI, coverID: "auto_opt_japan",
                                coverFrame: fullCover)
        guard case .failed(let message) = outcome.status else { return XCTFail("同じ id の本物の覆いを見逃した: \(outcome.status)") }
        XCTAssertTrue(message.contains("did not touch"), message)
    }

    /// 枠に重なるどの要素の文字とも合わない行(読み違い)が混じった読みでは手前を決めない = 撃つ。
    /// 破ると: iPad Pro の横の E2EY A13 で、覆うボタンの枠が「行 Q03 | 覆写¥ダン」(自分の文字の読み違い)と読め、押せるボタンを断った
    func testUnexplainedLineInTheReadingDoesNotRefuse() async {
        let log = CallLog()
        let outcome = await tap(read: ["Ja", "Jqpzn"], isAndroid: false, framework: .swiftUI, log: log)
        guard case .passed = outcome.status else { return XCTFail("読み違いの混じった読みで断った: \(outcome.status)") }
        XCTAssertTrue(log.entries.contains { $0.contains(".tap(") }, "\(log.entries)")
    }

    /// 覆いの隣の行を1字だけ読み違えた行(「キュー01」→「十ュー01」)は説明のつく行 = 確かめを捨てずに断る。隣の行が木に無ければ今までどおり撃つ
    func testNearMissOfANeighbourRowDoesNotDropTheCheck() async {
        let refused = await tap(read: ["十ュー01", "Ja"], isAndroid: false, framework: .swiftUI, coverFrame: fullCover, neighbour: "キュー 01")
        guard case .failed = refused.status else { return XCTFail("覆いを見逃した: \(refused.status)") }
        let kept = await tap(read: ["十ュー01", "Ja"], isAndroid: false, framework: .swiftUI, coverFrame: fullCover)
        guard case .passed = kept.status else { return XCTFail("説明のつかない行で断った: \(kept.status)") }
    }
}
