// 枠なしの払いの始点が前面の浮いた窓(ダイアログ・メニュー)の外に落ちるかの幾何判定(`ScrollStartCover.startsOutsideFloatingWindow`)
import XCTest
@testable import FTCore

final class FloatingWindowSwipeStartTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)

    private func el(_ ref: Int, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: ref)
    }

    private func snap(_ elements: [ElementInfo], window: FTRect?, keyboard: Bool = false) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                         keyboardShown: keyboard ? true : nil,
                         keyboardFrame: keyboard ? FTRect(x: 0, y: 1800, width: 1280, height: 1056) : nil,
                         activeWindowFrame: window)
    }

    private func fixture(_ name: String) throws -> SnapshotResponse {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/ActiveWindowTrees/\(name).json")
        return try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: url))
    }

    /// E2E-Android のダイアログの実測(ブリッジ 162 の申告 = 32,1226 1216x487)。上向きの払いの始点(0.7 = y 1999)は窓の外
    func testDialogInFrontWithTheStartBelowIt() {
        let window = FTRect(x: 32, y: 1226, width: 1216, height: 487)
        let dialog = [el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), el(2, FTRect(x: 140, y: 1334, width: 108, height: 79))]
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .up, intent: .gesture, screen: screen)
        XCTAssertTrue(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog, window: window), at: start))
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog, window: window), at: (x: 640, y: 1400)), "窓の中の始点")
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog, window: window, keyboard: true), at: start),
                       "キーボード表示中は言わない")
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog, window: nil), at: start),
                       "窓の申告が無ければ木の形から推さない")
        // ダイアログから開いたドロップダウン(窓の前の別の窓 = inOverlayWindow)が始点を覆うなら窓の外と言わない
        var dropdown = el(3, FTRect(x: 140, y: 1600, width: 900, height: 600)); dropdown.inOverlayWindow = true
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog + [dropdown], window: window), at: start))
    }

    /// 横向きの AlertDialog の実測(E2E-Android・emulator-5558): 窓の申告 578,438 1856x487(下端 925)は影の余白を含み、中身(木の根)は
    /// 626,486 1760x391(下端 877)。指が上の既定の始点 y=896 は窓の中・中身の外 = 窓の外と言う(言わないと払いがダイアログを閉じて裏を押した)
    func testShadowBandOfALandscapeDialogIsOutside() {
        let landscape = FTRect(x: 0, y: 0, width: 2856, height: 1280)
        let window = FTRect(x: 578, y: 438, width: 1856, height: 487)
        let tree = SnapshotResponse(sessionBundleID: nil, screen: landscape,
                                    elements: [el(1, FTRect(x: 626, y: 486, width: 1760, height: 391)),
                                               el(2, FTRect(x: 2100, y: 780, width: 200, height: 80))],
                                    truncatedCount: 0, activeWindowFrame: window)
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .up, intent: .search, screen: landscape)
        XCTAssertEqual(start.y, 896)
        XCTAssertTrue(ScrollStartCover.startsOutsideFloatingWindow(in: tree, at: start))
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: tree, at: (x: 1428, y: 700)), "中身の上")
        // 窓の中に丸ごと収まる要素が無ければ窓そのもので見る(従来どおり)
        let bare = SnapshotResponse(sessionBundleID: nil, screen: landscape, elements: [], truncatedCount: 0, activeWindowFrame: window)
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: bare, at: start))
    }

    /// 全幅の窓は、木の要素が狭く固まっていても言わない(E2EY-CMP の折りたたみヘッダの横向き。要素は左の 168〜1050px だけ)
    func testLandscapeTreeNarrowerThanItsFullScreenWindow() throws {
        let s = try fixture("android-cmp-collapsing-header-landscape")
        XCTAssertEqual(s.activeWindowFrame, s.screen)
        for finger in [FTSwipeDirection.up, .down, .left, .right] {
            let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .gesture, screen: s.screen)
            XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: s, at: start), "\(finger)")
        }
    }

    /// E2EX-Android の PopupMenu(申告 48,541 588x480)。どの向きの既定の始点も窓の外
    func testPopupMenuWindow() throws {
        let s = try fixture("android-view-popup-menu")
        for finger in [FTSwipeDirection.up, .down, .left, .right] {
            let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .gesture, screen: s.screen)
            XCTAssertTrue(ScrollStartCover.startsOutsideFloatingWindow(in: s, at: start), "\(finger)")
        }
    }

    /// 幅いっぱいの窓(普通の画面・キーボードで縮んだ窓)は、始点が窓の外でも言わない
    func testFullWidthWindowsNeverCount() {
        let shrunk = FTRect(x: 0, y: 63, width: 1280, height: 1478)
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap([el(1, shrunk)], window: shrunk), at: (x: 640, y: 1999)))
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap([], window: FTRect(x: 0, y: 0, width: 0, height: 0)),
                                                                    at: (x: 640, y: 1999)), "空の枠なら言わない")
        // 分割画面の左のアプリの窓(片側が画面の縁に付く)は、既定の始点が窓の外でも浮いた窓ではない
        let splitLeft = FTRect(x: 0, y: 0, width: 600, height: 2856)
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap([el(1, splitLeft)], window: splitLeft), at: (x: 640, y: 1999)))
        // 横向きの3ボタンナビ: 切り欠きとバーに左右を削られた上下いっぱいのアプリの窓は浮いた窓ではない
        let landscape = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2856, height: 1280), elements: [],
                                         truncatedCount: 0, activeWindowFrame: FTRect(x: 136, y: 0, width: 2552, height: 1280))
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: landscape, at: (x: 60, y: 640)))
    }

    /// 固定コーパス(Android)は窓の申告を持たない(ブリッジ 162 より前に撮った)= どれも言わない。申告の無い木で形から推す変更を落とす
    func testRealAppCorpusWithoutDeclarationNeverCounts() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("and-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThan(files.count, 20)
        var named: [String] = []
        for file in files {
            let s = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            XCTAssertNil(s.activeWindowFrame, file.lastPathComponent)
            for finger in [FTSwipeDirection.up, .down, .left, .right] {
                let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .gesture, screen: s.screen)
                if ScrollStartCover.startsOutsideFloatingWindow(in: s, at: start) {
                    named.append(file.lastPathComponent); break
                }
            }
        }
        XCTAssertEqual(named, [], named.joined(separator: "\n"))
    }

    /// 状態を変える操作を申告する要素(E2EX-CMP のシートの取っ手の実測 = 568,1428 144x144・[expand, dismiss])の上の始点。
    /// 画面中央(640,1428)は取っ手の上端に乗る。面の大きい要素より小さい方を名指す
    func testStateChangingElementUnderTheStart() {
        func info(_ ref: Int, _ frame: FTRect, _ actions: [String]?) -> ElementInfo {
            ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: frame, depth: ref, stateActions: actions)
        }
        let surface = info(1, FTRect(x: 0, y: 1488, width: 1280, height: 1368), ["dismiss"])
        let handle = info(2, FTRect(x: 568, y: 1428, width: 144, height: 144), ["expand", "dismiss"])
        let centre = (x: screen.centerX, y: screen.centerY)
        XCTAssertEqual(ScrollStartCover.stateChangingElement(in: snap([surface, handle], window: screen), at: centre)?.ref, 2)
        XCTAssertEqual(ScrollStartCover.stateChangingElement(in: snap([surface, handle], window: screen), at: (x: 640, y: 2000))?.ref, 1,
                       "取っ手の外は面")
        XCTAssertNil(ScrollStartCover.stateChangingElement(in: snap([surface, handle], window: screen, keyboard: true), at: centre))
        XCTAssertNil(ScrollStartCover.stateChangingElement(in: snap([info(3, handle.frame, []), info(4, handle.frame, nil)], window: screen),
                                                           at: centre), "申告の無い要素")
        // 送れる一覧の中の展開できる行はシートではない
        var list = info(5, FTRect(x: 0, y: 0, width: 1280, height: 2856), nil); list.scrollable = true; list.depth = 1
        var row = info(6, FTRect(x: 0, y: 1300, width: 1280, height: 300), ["expand"]); row.depth = 2
        XCTAssertNil(ScrollStartCover.stateChangingElement(in: snap([list, row], window: screen), at: centre))
        // シートの面の中の一覧の上の始点は一覧が引き取る(シートの中の一覧を払うのは普通の操作)
        var inner = info(7, FTRect(x: 0, y: 1600, width: 1280, height: 1200), nil); inner.scrollable = true; inner.depth = 2
        var sheet = surface; sheet.depth = 1
        XCTAssertNil(ScrollStartCover.stateChangingElement(in: snap([sheet, inner], window: screen), at: (x: 640, y: 2000)))
        XCTAssertEqual(ScrollStartCover.stateChangingElement(in: snap([sheet, inner], window: screen), at: (x: 640, y: 1500))?.ref, 1,
                       "一覧の外(シートの上の縁)は面")
        XCTAssertTrue(ScrollStartCover.stateChangeNote(name: "x", actions: ["expand", "dismiss"], hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("can expand / dismiss"))
        XCTAssertTrue(ScrollStartCover.stateChangeNote(name: "x", actions: ["dismiss"], hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
        // 一覧の無い木(一覧の無いドロワー)では名指す相手が無いので scrollFrame: を勧めない
        XCTAssertFalse(ScrollStartCover.stateChangeNote(name: "x", actions: ["dismiss"], hasList: false, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
    }
}

/// 探索の入口の関所の判定(`ScrollStartCover.ownDialogSearchGate`)
final class OwnDialogSearchGateTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)
    private let window = FTRect(x: 32, y: 1226, width: 1216, height: 487)
    private let start = (x: 640.0, y: 1999.0)

    private func el(_ ref: Int, _ frame: FTRect, scrollable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: ref)
        if scrollable { e.scrollable = true }
        return e
    }

    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, activeWindowFrame: window)
    }

    /// 探索の入口の関所(`StepExecutor.ownDialogSearchGate`)が判定へ渡す前に窓の行を絞るのと同じ絞り方
    private func own(_ lines: [String]) -> [String] {
        OwnDialogWindows.namedWithoutPoint(lines)
    }

    private func line(notTouchModal: Bool = false) -> String {
        "Window{x AlertDialog} " + OwnDialogWindows.frameText(window, notTouchModal: notTouchModal) + OwnDialogWindows.marker
    }

    func testDialogWithoutAListRefuses() {
        let s = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391))])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .refuse(windows: [line()]))
    }

    func testDialogWithOneListConfinesTheSearchToIt() {
        let list = FTRect(x: 80, y: 1300, width: 1120, height: 300)
        let s = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), el(2, list, scrollable: true)])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .confineTo(list))
    }

    /// 探索の軸の一覧だけを数え、入れ子の一覧は外側と1つに数える: 横のチップの列と縦の一覧が並ぶダイアログは縦の一覧へ固定する
    func testOnlyListsOnTheSearchAxisCountAndNestedListsCountOnce() {
        let vertical = FTRect(x: 80, y: 1400, width: 1120, height: 250)
        var chips = el(3, FTRect(x: 80, y: 1300, width: 1120, height: 80), scrollable: true)
        chips.scrollAxis = "horizontal"
        var list = el(4, vertical, scrollable: true)
        list.scrollAxis = "vertical"
        let nested = el(5, FTRect(x: 100, y: 1420, width: 1000, height: 100), scrollable: true)
        let s = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), chips, list, nested])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .confineTo(vertical))
    }

    /// 内側の一覧が外側の中心を覆う入れ子(中心が互いの中にある)も、外側の1つに数える
    func testNestedListsCoveringEachOthersCentreCountAsTheOuterOne() {
        let outer = FTRect(x: 80, y: 1300, width: 1120, height: 300)
        let s = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), el(2, outer, scrollable: true),
                      el(3, FTRect(x: 100, y: 1340, width: 1000, height: 200), scrollable: true)])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .confineTo(outer))
    }

    /// キーボードが出ていても(入力欄を持つダイアログ)窓の外の始点なら断る = 窓の行が浮いた窓の裏付け
    func testKeyboardShownDialogStillRefuses() {
        let s = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391))],
                                 truncatedCount: 0, keyboardShown: true, activeWindowFrame: window)
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .refuse(windows: [line()]))
    }

    /// 入れ物と中の一覧が同じ枠で2つの節に出ても1つに数える
    func testListsWithTheSameFrameCountOnce() {
        let list = FTRect(x: 80, y: 1300, width: 1120, height: 300)
        let s = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), el(2, list, scrollable: true), el(3, list, scrollable: true)])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .confineTo(list))
    }

    /// Android の木は窓をまたぐ: 背面の全画面の一覧(中心は窓の中)は数えない = 固定せず断る
    func testBackgroundListBehindTheDialogIsNotCounted() {
        let background = FTRect(x: 0, y: 200, width: 1280, height: 2400)
        let s = snap([el(1, background, scrollable: true), el(2, FTRect(x: 80, y: 1274, width: 1120, height: 391))])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true),
                       .refuse(windows: [line()]))
    }

    /// 時刻ピッカーの形: 始点が窓の中の文字盤の部品の上で、窓の中に一覧が無い → 払わずに断る(払いが文字盤を回して時刻を変えた)。
    /// 窓・部品の枠は E2EX-CMP の縦の時刻ピッカーの実測(窓 184,547 912x1846・「6 時間」568,1928 144x96・始点 640,1999)
    func testStartOnAControlInsideTheDialogRefuses() {
        let picker = FTRect(x: 184, y: 547, width: 912, height: 1846)
        func pickerSnap(_ elements: [ElementInfo], keyboard: Bool = false) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, keyboardShown: keyboard, activeWindowFrame: picker)
        }
        let controls = [el(1, FTRect(x: 256, y: 619, width: 360, height: 106)), el(2, FTRect(x: 568, y: 1928, width: 144, height: 96)),
                        el(3, FTRect(x: 822, y: 2177, width: 202, height: 144))]
        let s = pickerSnap(controls)
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line()]), at: start, vertical: true), .refuse(windows: [line()]))
        // 窓の中に一覧が1つあれば、始点が一覧の外の部品の上でもその一覧へ固定する
        let list = FTRect(x: 256, y: 760, width: 768, height: 800)
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: pickerSnap(controls + [el(4, list, scrollable: true)]), ownWindows: own([line()]),
                                                            at: start, vertical: true), .confineTo(list))
        // キーボード表示中は窓の中の判定を掛けない(実際の払いは別の帯へ移る)
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: pickerSnap(controls, keyboard: true), ownWindows: own([line()]), at: start, vertical: true), .clear)
    }

    func testClearWhenNoModalOwnDialogOrStartInsideTheWindow() {
        let s = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391))])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([]), at: start, vertical: true), .clear, "窓の行が無い")
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([line(notTouchModal: true)]), at: start, vertical: true), .clear, "触れを受けない窓")
        let list = FTRect(x: 80, y: 1300, width: 1120, height: 300)
        let withList = snap([el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), el(2, list, scrollable: true)])
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: withList, ownWindows: own([line()]), at: (x: 640, y: 1400), vertical: true), .clear,
                       "始点が窓の中の一覧の上")
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own(["com.other (overlay)"]), at: start, vertical: true), .clear, "自分の窓でない行")
    }

    /// 全幅でも上下に縁がある窓(Android の日付ピッカー `[0,618][1280,2322]`)は、始点が窓の中の部品の上でも関所が断る
    func testFullWidthDialogWithEdgesAboveAndBelowRefuses() {
        let picker = FTRect(x: 0, y: 618, width: 1280, height: 1704)
        let s = SnapshotResponse(sessionBundleID: nil, screen: screen,
                                 elements: [el(1, FTRect(x: 100, y: 1900, width: 1080, height: 200))],
                                 truncatedCount: 0, activeWindowFrame: picker)
        let ownLine = "Window{x DatePicker} " + OwnDialogWindows.frameText(picker, notTouchModal: false) + OwnDialogWindows.marker
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: s, ownWindows: own([ownLine]), at: start, vertical: true),
                       .refuse(windows: own([ownLine])))
        // 同じ窓に一覧があり始点がその上なら通す
        let withList = SnapshotResponse(sessionBundleID: nil, screen: screen,
                                        elements: [el(1, FTRect(x: 100, y: 1500, width: 1080, height: 700), scrollable: true)],
                                        truncatedCount: 0, activeWindowFrame: picker)
        XCTAssertEqual(ScrollStartCover.ownDialogSearchGate(in: withList, ownWindows: own([ownLine]), at: start, vertical: true), .clear)
    }

    /// 全画面の窓・ボトムシート・分割画面・キーボードで縮んだ窓は全幅の浮いた窓に数えない
    func testFullWidthWindowsWithAnEdgeAreNotFloating() {
        let windows = [FTRect(x: 0, y: 0, width: 1280, height: 2856), FTRect(x: 0, y: 63, width: 1280, height: 2700),
                       FTRect(x: 0, y: 1488, width: 1280, height: 1368), FTRect(x: 0, y: 0, width: 1280, height: 1478),
                       FTRect(x: 0, y: 1428, width: 1280, height: 1428)]
        for window in windows {
            let s = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0, activeWindowFrame: window)
            XCTAssertNil(ScrollStartCover.fullWidthFloatingWindow(in: s), "\(window)")
            XCTAssertFalse(ScrollStartCover.searchStartLeavesFloatingWindowLists(in: s, at: start, vertical: true), "\(window)")
        }
    }

    /// 固定コーパスの木に、全面・帯抜き・上下どちらかが縁の窓を当てても全幅の浮いた窓は出ない(基準 0 件。増えたら1件ずつ見てから変える)
    func testRealAppCorpusNeverGainsAFullWidthFloatingWindow() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThan(files.count, 40, "コーパスに届いていない")
        var fired: [String] = []
        for file in files {
            var snap = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            let sc = snap.screen
            XCTAssertNil(ScrollStartCover.fullWidthFloatingWindow(in: snap), file.lastPathComponent)
            let candidates = [sc, FTRect(x: sc.x, y: sc.y + sc.height * 0.03, width: sc.width, height: sc.height * 0.94),
                              FTRect(x: sc.x, y: sc.y + sc.height * 0.5, width: sc.width, height: sc.height * 0.5),
                              FTRect(x: sc.x, y: sc.y, width: sc.width, height: sc.height * 0.6)]
            for window in candidates {
                snap.activeWindowFrame = window
                if ScrollStartCover.fullWidthFloatingWindow(in: snap) != nil { fired.append("\(file.lastPathComponent) \(window)") }
            }
        }
        XCTAssertEqual(fired, [], fired.joined(separator: "\n"))
    }

    /// 端送りの始点は、実際に送るストロークの始点と同じ定義から採る(端の側ではなく画面中央)
    func testTheEdgeStartIsWhereTheStrokeBegins() throws {
        for finger in [FTSwipeDirection.up, .down, .left, .right] {
            let path = try XCTUnwrap(ScrollStartCover.androidDefaultSwipePath(finger: finger, intent: .edge, screen: screen))
            let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .edge, screen: screen)
            XCTAssertEqual(start.x, path.fromX)
            XCTAssertEqual(start.y, path.fromY)
        }
        XCTAssertEqual(ScrollStartCover.androidDefaultSwipeStart(finger: .up, intent: .edge, screen: screen).y, screen.centerY)
    }
}
