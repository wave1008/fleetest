// 払いの前後に共通の行が木に残っていても、一覧の窓を超えて動き、間に読んでいない行が入る空きがあれば飛び越しと数える。
// 破ると: 横向きの低い一覧(E2EY-CMP・inapp-boost)で、画面全体の払いが窓の約2倍を送って行を飛ばし、notExist が注記なしの緑になる

import XCTest
@testable import FTCore

/// 高さ 102 の一覧(画面の中央を含まない)。窓の外の行も、直前の払いの前に見えていた分だけ木に残る(Compose の iOS の形)
private final class LowList {
    private(set) var window = FTRect(x: 62, y: 280, width: 750, height: 102)
    /// 上へ戻すと開くヘッダの高さ(一覧の上端が下がる。払いの始点がヘッダに乗ると動かない)
    var headerOpensBy = 0.0
    let rows: Int, pitch: Double
    /// 窓の外の行を、読んでいない行も含めて、文字だけ消して木に残す
    var emptiesRowsOutside = false
    var listID = "list"
    /// 先頭に着いたとき、同じ一覧と言えなくなる
    var changesAtTop = false
    init(rows: Int = 30, pitch: Double = 45) { self.rows = rows; self.pitch = pitch }
    private(set) var offset = 0.0
    private var ghosts: Set<Int> = []

    private func y(_ row: Int) -> Double { window.y + Double(row) * pitch - offset }
    private var visible: Set<Int> {
        Set((0..<rows).filter { y($0) < window.y + window.height && y($0) + pitch - 1 > window.y })
    }
    func move(_ distance: Double, from startY: Double? = nil) {
        if let startY, startY < window.y { return }
        if distance < 0, headerOpensBy > 0 {
            window = FTRect(x: window.x, y: window.y + headerOpensBy, width: window.width, height: window.height - headerOpensBy)
            offset += headerOpensBy  // 開いた分だけ中身も下がらない(行の画面上の位置は送った分だけ動く)
            headerOpensBy = 0
        }
        ghosts = visible
        offset = min(max(offset + distance, 0), Double(rows) * pitch - window.height)
        if changesAtTop, offset == 0 { listID = "other" }
    }
    func snapshot() -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: "scrollView", identifier: listID, label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: window, depth: 0, scrollable: true)]
        let near = emptiesRowsOutside ? Set((0..<rows).filter { abs(y($0) - window.y) < 350 }) : []
        for row in visible.union(ghosts).union(near).sorted() {
            let label = emptiesRowsOutside && !visible.contains(row) ? nil : "項目 \(row)"
            elements.append(ElementInfo(ref: 10 + row, type: "button", identifier: "row_\(row)", label: label, value: nil,
                                        placeholder: nil, enabled: true, frame: FTRect(x: 62, y: y(row), width: 750, height: pitch - 1), depth: 1))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                                elements: elements, truncatedCount: 0)
    }
}

private final class LowListDriver: AppDriver {
    private let list: LowList
    private let finger: Bool
    private(set) var paths: [FTSwipePath?] = []
    /// 指を下ろす払いがこの本数だけ効いた後は動かない(戻る途中で開いたヘッダに始点が乗る形)
    var backSwipesThatMove = Int.max

    init(_ list: LowList, finger: Bool) { self.list = list; self.finger = finger }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .gesture, path: nil) }
    /// in-app は枠の有無に依らず断る。指は、枠なしなら画面で決まる長さ(180)・枠つきなら軌跡の長さだけ動かす
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        guard finger else { throw DriverError.badResponse(status: 501, body: "nothing on this screen scrolls via the in-app bridge") }
        paths.append(path)
        if direction == .down {
            guard backSwipesThatMove > 0 else { return }
            backSwipesThatMove -= 1
        }
        list.move(path.map { $0.fromY - $0.toY } ?? (direction == .up ? 180 : -180), from: path?.fromY)
    }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        list.move(fromY - toY)
    }
    func snapshot() async throws -> SnapshotResponse { list.snapshot() }
}

final class PassedUnreadRowsTests: XCTestCase {
    private let window = FTRect(x: 0, y: 200, width: 400, height: 100)

    private func row(_ id: String, _ y: Double, height: Double = 40) -> ElementInfo {
        ElementInfo(ref: 0, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 400, height: height), depth: 1)
    }
    private func tree(_ rows: [ElementInfo]) -> SnapshotResponse {
        var elements = rows
        for i in elements.indices { elements[i].ref = i + 1 }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0)
    }
    private func passed(_ before: [ElementInfo], _ after: [ElementInfo]) -> Bool {
        ScrollTravel.passedUnreadRows(before: tree(before), after: tree(after), window: window, vertical: true)
    }

    func testARowSizedHoleInThePassedBandCounts() {
        // 200 動いた = 前の座標で 300〜400 を窓に入れずに通り過ぎた
        XCTAssertTrue(passed([row("a", 210), row("b", 255)], [row("a", 10), row("b", 55), row("f", 210)]))
        XCTAssertTrue(passed([row("e", 210), row("f", 255)], [row("e", 410), row("f", 455), row("a", 210)]), "逆向きの払い")
    }

    /// 間の行がどちらかの木に居れば読めている(窓の外の行も出す一覧を飛び越しにしない)
    func testRowsReadOutsideTheWindowFillTheBand() {
        let before = [row("a", 210), row("b", 255), row("c", 300)]
        let after = [row("a", 10), row("b", 55), row("c", 100), row("d", 145), row("e", 190)]
        XCTAssertFalse(passed(before, after))
        XCTAssertTrue(passed(before, after.filter { $0.identifier != "d" }))
    }

    /// 窓の長さに届かない動きは飛び越しではない・動かない帯(一覧の下のバー)は間の行を読んだ証拠にならない
    func testTravelWithinTheWindowAndFixedBars() {
        XCTAssertFalse(passed([row("a", 210), row("b", 255)], [row("a", 110), row("b", 155)]))
        let bar = row("bar", 300, height: 100)
        XCTAssertTrue(passed([row("a", 210), row("b", 255), bar], [row("a", 10), row("b", 55), row("f", 210), bar]))
    }

    /// 文字だけが木に出る行間の広い一覧: 文字の間の空き(40)は文字(20)より広いが、行を飛ばしたのではない。1行抜ければ数える
    func testWideSpacingBetweenRowsIsNotAMissingRow() {
        let before = (0..<3).map { row("r\($0)", 200 + Double($0) * 60, height: 20) }
        let after = (0..<6).map { row("r\($0)", 20 + Double($0) * 60, height: 20) }
        XCTAssertFalse(passed(before, after))
        XCTAssertTrue(passed(before.filter { $0.identifier != "r2" }, after.filter { $0.identifier != "r2" }))
    }

    /// 横向きの「選択モード」(E2EY-CMP・inapp-boost)の失敗時の木: 窓の外の行は id と枠だけが残り、文字が消える
    private func selectRow(_ n: Int, _ y: Double, text: Bool, type: String = "button") -> [ElementInfo] {
        let label = text ? "項目 \(n)" : nil
        let row = ElementInfo(ref: 0, type: type, identifier: "sel_row_\(n)", label: label, value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 62, y: y, width: 750, height: 56), depth: 1)
        guard text else { return [row] }
        return [row, ElementInfo(ref: 0, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 98, y: y + 16, width: 54, height: 24), depth: 2)]
    }
    private func passedRows(needsText: Bool, type: String = "button", read: (Int, Bool) -> Bool) -> Bool {
        // 窓 280..382。1本で 224 = 4行ぶん動く。前は 9〜10、後は 13〜14 が窓の中・11 と 12 は窓に入らない
        func rows(_ first: Double, after: Bool) -> [ElementInfo] {
            (8...15).flatMap { selectRow($0, first + Double($0 - 9) * 56, text: read($0, after), type: type) }
        }
        return ScrollTravel.passedUnreadRows(before: tree(rows(275, after: false)), after: tree(rows(51, after: true)),
                                             window: FTRect(x: 62, y: 280, width: 750, height: 102), vertical: true, needsText: needsText)
    }

    func testRowsLeftWithoutTheirTextAreUnreadForATextSearch() {
        let inWindow: (Int, Bool) -> Bool = { n, after in after ? (13...14).contains(n) : (9...10).contains(n) }
        XCTAssertTrue(passedRows(needsText: true, read: inWindow))
        XCTAssertFalse(passedRows(needsText: false, read: inWindow), "#id は文字の消えた行にも一致する")
        XCTAssertFalse(passedRows(needsText: true) { _, _ in true }, "窓の外の行も文字つきで出す一覧")
        XCTAssertFalse(passedRows(needsText: true, type: "image") { _, _ in false }, "元から文字の無いアイコン列")
    }

    /// 文字を子に持つ行(行自身は文字なし)は読めた行
    func testARowWhoseTextIsInAChildIsRead() {
        func rows(_ first: Double) -> [ElementInfo] {
            (8...15).flatMap { n -> [ElementInfo] in
                var parts = selectRow(n, first + Double(n - 9) * 56, text: true)
                parts[0].label = nil
                return parts
            }
        }
        XCTAssertFalse(ScrollTravel.passedUnreadRows(before: tree(rows(275)), after: tree(rows(51)),
                                                     window: FTRect(x: 62, y: 280, width: 750, height: 102), vertical: true, needsText: true))
    }

    /// E2EY-CMP の横向き「選択モード」の失敗時の木(払い1本ごと): 共通に動いた行が、窓 280〜382 を丸ごと飛び越した #sel_row_08(中心 419 → 129)だけ。
    /// 09・10 は文字の消えた行としてしか読めていない
    private func selectionTrees() -> (SnapshotResponse, SnapshotResponse) {
        func el(_ type: String, _ id: String?, _ label: String?, _ f: (Double, Double, Double, Double)) -> ElementInfo {
            ElementInfo(ref: 0, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: f.0, y: f.1, width: f.2, height: f.3), depth: 1)
        }
        func rowEl(_ n: Int, _ y: Double, _ h: Double = 56) -> ElementInfo { el("button", String(format: "sel_row_%02d", n), nil, (62, y, 750, h)) }
        func text(_ n: Int, _ y: Double) -> ElementInfo { el("staticText", nil, String(format: "項目 %02d", n), (98, y, 54, 24)) }
        func read(_ n: Int, _ y: Double, _ h: Double = 56) -> [ElementInfo] {
            var r = rowEl(n, y, h); r.label = String(format: "項目 %02d", n)
            return [r, text(n, y + 16)]
        }
        var list = el("scrollView", nil, nil, (62, 280, 750, 102)); list.scrollable = true
        let fixed = [el("button", "btn_back", nil, (66, 26, 48, 48)), el("staticText", "txt_select_count", "1件選択中", (78, 116, 89, 24)),
                     el("button", "btn_edit", nil, (78, 168, 74, 48)), el("staticText", nil, "完了", (102, 182, 26, 20))]
        func buttons(_ h: Double) -> [ElementInfo] {
            [el("button", "btn_sel_all", nil, (70, 228, 114, h)), el("button", "btn_sel_cancel", nil, (274, 228, 48, h))]
        }
        let before = fixed + buttons(43) + [list, rowEl(3, 111), rowEl(4, 167), rowEl(5, 223)] + read(6, 271) + read(7, 327, 55) + [rowEl(8, 391)]
        let after = fixed + buttons(29) + [list, rowEl(8, 101), rowEl(9, 157), rowEl(10, 213, 55)] + read(11, 257) + read(12, 313) + read(13, 369, 33)
        func numbered(_ rows: [ElementInfo]) -> SnapshotResponse {
            var rows = rows
            for i in rows.indices { rows[i].ref = i + 1 }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402), elements: rows, truncatedCount: 0)
        }
        return (numbered(before), numbered(after))
    }

    func testARowThatJumpedOverTheWholeListProvesTheSkip() throws {
        let (before, after) = selectionTrees()
        let window = try XCTUnwrap(ScrollTravel.movedRowsWindow(before: before, after: after, vertical: true))
        XCTAssertEqual(window, FTRect(x: 62, y: 280, width: 750, height: 102))
        XCTAssertTrue(ScrollTravel.passedUnreadRows(before: before, after: after, window: window, vertical: true, needsText: true))
        XCTAssertFalse(ScrollTravel.passedUnreadRows(before: before, after: after, window: window, vertical: true, needsText: false),
                       "#id は文字の消えた行にも一致する = 09・10 は読めている")
    }

    /// 反例: 同じ側の外から外へ動いた行だけでは、一覧の中身が動いた証拠にならない
    func testARowMovingOnOneSideOfTheListProvesNothing() {
        XCTAssertFalse(passed([row("a", 700)], [row("a", 420)]))
        XCTAssertTrue(passed([row("a", 420)], [row("a", 100)]), "対照: 窓 200〜300 を飛び越した")
    }

    func testWhichSelectorsNeedText() {
        func needs(_ l: FlowLocator, _ fallbacks: [FlowLocator]? = nil) -> Bool {
            var step = FlowStep(action: "tap", locator: l)
            step.fallbacks = fallbacks
            return ScrollTravel.needsText(step)
        }
        XCTAssertTrue(needs(FlowLocator(label: "項目 12")))
        XCTAssertTrue(needs(FlowLocator(label: "項目", labelMatch: .startsWith)))
        XCTAssertTrue(needs(FlowLocator(value: "1")))
        XCTAssertTrue(needs(FlowLocator(id: "row", label: "項目 12")))
        XCTAssertTrue(needs(FlowLocator(id: "row"), [FlowLocator(label: "項目 12")]))
        XCTAssertTrue(needs(FlowLocator(label: "項目 12", relative: [FlowRelativeStep(direction: .right)])))
        XCTAssertTrue(needs(FlowLocator(id: "row", relative: [FlowRelativeStep(direction: .right, filter: [FlowLocator(label: "削除")])])))
        XCTAssertFalse(needs(FlowLocator(id: "row_12")))
        XCTAssertFalse(needs(FlowLocator(type: "button", index: 3)))
        XCTAssertFalse(needs(FlowLocator(id: "row"), [FlowLocator(id: "other")]))
        XCTAssertFalse(needs(FlowLocator(type: "button", scope: [FlowLocator(id: "list")])))
    }

    /// 探索を通す: 窓の外の行が文字だけ消えて残る一覧では、文字の指定だけが2本目から縮めた払いへ移る
    func testATextSearchSwitchesWhereRowsLoseTheirText() async {
        for (locator, switches) in [(FlowLocator(label: "無い行"), true), (FlowLocator(id: "row_none"), false)] {
            let list = LowList()
            list.emptiesRowsOutside = true
            let finger = LowListDriver(list, finger: true)
            let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true, typeDriver: finger,
                                        isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
            _ = await executor.execute(FlowStep(action: "scrollTo", locator: locator, direction: "up", maxSwipes: 8))
            guard finger.paths.count > 1 else { return XCTFail("払いが足りない: \(finger.paths)") }
            XCTAssertNil(finger.paths[0], "前提: 1本目は枠なし")
            XCTAssertEqual((finger.paths[1]?.distance ?? .infinity) < 102, switches, "\(locator.summary): \(finger.paths)")
        }
    }

    private func search(_ target: String, action: String = "scrollTo", list: LowList = LowList())
        async -> (outcome: StepOutcome, finger: LowListDriver) {
        let inApp = LowListDriver(list, finger: false), finger = LowListDriver(list, finger: true)
        let executor = StepExecutor(driver: inApp, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        let step = FlowStep(action: action, locator: FlowLocator(id: target), direction: "up", maxSwipes: 8)
        return (await executor.execute(step), finger)
    }

    /// 1本目で飛び越したら、以後は一覧の高さより短い軌跡で払い、続く行(7 行目は画面全体の払いを続けると木に出ない)を通り過ぎない
    func testTheSearchSwitchesToTheListAfterTheFirstSkip() async {
        let (outcome, finger) = await search("row_7")
        XCTAssertTrue(outcome.status.isSuccess, outcome.status.failureMessage ?? "")
        XCTAssertNil(finger.paths.first ?? nil, "前提: 1本目は枠なし")
        let framed = finger.paths.dropFirst()
        XCTAssertFalse(framed.isEmpty)
        XCTAssertTrue(framed.allSatisfy { ($0?.distance ?? .infinity) < 102 }, "\(framed)")
    }

    /// 縮めた払いでも、画面全体の払いで届いた距離までは同じ maxSwipes で届く(行 56 × 20 の末尾。E2EY-CMP の横向き)
    func testTheLastRowIsStillReachedWithTheDefaultMaxSwipes() async {
        let (outcome, finger) = await search("row_19", list: LowList(rows: 20, pitch: 56))
        XCTAssertTrue(outcome.status.isSuccess, outcome.status.failureMessage ?? "")
        XCTAssertNil(outcome.reverseSweep, "前向きの払いで届く")
        XCTAssertGreaterThan(finger.paths.count, 16, "前提: 刻みの比 0.5 の下限(16 本)では届かない長さ")
    }

    /// 縮めた後の重み: 縮める前と同じ距離で同じだけ使う。揺れだけの払いは送った長さの 2/3 進んだと数える = 本数に上限が残る
    func testTheWeightAfterTheSwitchKeepsTheReach() {
        let cost = 0.5 / 180
        XCTAssertEqual(ScrollSearchBudget.weight(moved: 45, costPerPoint: cost, stroke: 45), 0.125, accuracy: 1e-9)
        XCTAssertEqual(ScrollSearchBudget.weight(moved: 2, costPerPoint: cost, stroke: 45), 30 * cost, accuracy: 1e-9)
        XCTAssertEqual(ScrollSearchBudget.weight(moved: 900, costPerPoint: cost, stroke: 45), 1)
    }

    /// 飛び越したまま終わった不在の検証は、払った範囲だけで確かめたと言う
    func testAbsenceAfterASkipCarriesTheCaveat() async {
        let list = LowList()
        let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                    typeDriver: LowListDriver(list, finger: true), isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        var phase = StepExecutor.PhaseAccumulator()
        let step = FlowStep(action: "notExist", locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 8)
        do {
            let result = try await executor.runScrollSearch(step: step, recoverOnMiss: false, phase: &phase)
            XCTAssertFalse(result.found)
            XCTAssertTrue(ScrollSearchVerdict.absenceCaveats(result, hasScrollFrame: false).contains(.contentSkipped))
        } catch { XCTFail("\(error)") }
    }

    private func absence(_ locator: FlowLocator, emptied: Bool) async -> StepOutcome {
        let list = LowList()
        list.emptiesRowsOutside = emptied
        let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                    typeDriver: LowListDriver(list, finger: true), isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        return await executor.execute(FlowStep(assert: "notExists", locator: locator, direction: "up", timeout: 0, maxSwipes: 8))
    }

    /// 文字を読めないまま通り過ぎた行は、一覧の枠の中を逆向きに読み直してから結論する: 在る文字は「在る」の赤・無い文字は緑
    func testAbsenceByTextReadsThePassedRowsAgain() async {
        let present = await absence(FlowLocator(label: "項目 3"), emptied: true)
        let text = present.status.failureMessage ?? ""
        XCTAssertFalse(present.status.isSuccess)
        XCTAssertFalse(text.contains("absence not verified"), "見つけたのに「確かめていない」と言った: \(text)")
        let missing = await absence(FlowLocator(label: "無い行"), emptied: true)
        XCTAssertTrue(missing.status.isSuccess, missing.status.failureMessage ?? "")
        XCTAssertTrue((missing.driverFallback ?? "").contains("read again in the other direction"), missing.driverFallback ?? "nil")
        let byID = await absence(FlowLocator(id: "row_none"), emptied: true)
        XCTAssertTrue(byID.status.isSuccess, "#id は文字の消えた行も読める: \(byID.status.failureMessage ?? "")")
        XCTAssertFalse((byID.driverFallback ?? "").contains("read again"), byID.driverFallback ?? "")
        let gone = await absence(FlowLocator(label: "無い行"), emptied: false)
        XCTAssertTrue(gone.status.isSuccess, "行を名指せない回は注記のまま: \(gone.status.failureMessage ?? "")")
        XCTAssertFalse((gone.driverFallback ?? "").contains("read again"), gone.driverFallback ?? "")
    }

    /// 読み直しが途中で動かなくなった回は、通り過ぎた行を全部読めていない = 「無い」を緑にしない
    func testAbsenceStaysUnverifiedWhenTheReadingBackStopsHalfway() async {
        let list = LowList()
        list.emptiesRowsOutside = true
        let finger = LowListDriver(list, finger: true)
        finger.backSwipesThatMove = 1
        let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                    typeDriver: finger, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(label: "無い行"), direction: "up", timeout: 0, maxSwipes: 8))
        XCTAssertEqual(finger.backSwipesThatMove, 0, "読み直していない")
        XCTAssertTrue((outcome.status.failureMessage ?? "").contains("absence not verified"), outcome.status.failureMessage ?? "緑")
        XCTAssertEqual(outcome.scrollSwipes, finger.paths.count, "前向きと読み直しの本数の合計")
    }

    /// 読み直しの途中でヘッダが開いて一覧が縮んでも、今の枠で読む: 在る文字は「在る」の赤(古い枠で裏の行を読めたと数えると緑になる)
    func testReadingBackFollowsAListThatShrinksUnderAnOpeningHeader() async {
        for (label, isAbsent) in [("項目 3", false), ("項目 12", false), ("無い行", true)] {
            let list = LowList()
            list.emptiesRowsOutside = true
            list.headerOpensBy = 45
            let finger = LowListDriver(list, finger: true)
            let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                        typeDriver: finger, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
            let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(label: label), direction: "up", timeout: 0, maxSwipes: 8))
            XCTAssertEqual(outcome.status.isSuccess, isAbsent, "\(label): \(outcome.status.failureMessage ?? "緑")")
            XCTAssertFalse((outcome.status.failureMessage ?? "").contains("absence not verified"), outcome.status.failureMessage ?? "")
            if isAbsent { XCTAssertEqual(list.headerOpensBy, 0); XCTAssertEqual(list.offset, 0, "先頭まで読む") }
        }
    }

    /// 前向きの最後の読みの後に一覧が縮んでいても今の枠で払う。途中で同じ一覧と言えなくなれば結論しない
    func testReadingBackStartsFromTheListAsItIsNow() async throws {
        for (staysTheSame, changesAtTop) in [(true, false), (false, false), (false, true)] {
            let list = LowList()
            list.emptiesRowsOutside = true
            list.move(10_000)
            let area = try XCTUnwrap(list.snapshot().elements.first)
            list.headerOpensBy = 45
            list.move(-1)
            list.changesAtTop = changesAtTop
            if !staysTheSame, !changesAtTop { list.listID = "other" }
            let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                        typeDriver: LowListDriver(list, finger: true), isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
            var forward = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0)
            forward.passedRowsArea = area; forward.swipes = 8
            var phase = StepExecutor.PhaseAccumulator()
            let step = FlowStep(assert: "notExists", locator: FlowLocator(label: "無い行"), direction: "up", timeout: 0, maxSwipes: 8)
            let reread = try await executor.rereadPassedRows(step: step, result: forward, rows: ["row_3", "row_20"], phase: &phase)
            XCTAssertEqual(reread?.found, staysTheSame ? false : nil, "\(staysTheSame) \(changesAtTop)")
        }
    }

    /// 窓の外で文字が枠に入った行(開くヘッダの文字)は、窓の中で見た行に数えない
    func testTextOutsideTheWindowIsNotSeenInTheWindow() {
        var rows = PassedTextlessRows()
        rows.read(column([(1, 100, "header"), (2, 210, "b")]), window: window, finger: .down)
        XCTAssertEqual(rows.seenInWindow, ["r2"])
    }

    /// 読み直しても結論できない回(払っていた一覧の枠が決まっていない)は「確かめていない」の赤。対処は notExist で書ける形で言う
    func testAbsenceStaysUnverifiedWhenThePassedRowsCannotBeReadAgain() async {
        let list = LowList()
        let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                    typeDriver: LowListDriver(list, finger: true), isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        let step = FlowStep(assert: "notExists", locator: FlowLocator(label: "無い行"), direction: "up", timeout: 0, maxSwipes: 8)
        var forward = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: true, hintJumps: 0)
        forward.passedTextlessRows = ["row_3"]
        var phase = StepExecutor.PhaseAccumulator()
        let reread = try? await executor.rereadPassedRows(step: step, result: forward, rows: ["row_3"], phase: &phase)
        XCTAssertNil(reread ?? nil)
        let text = await executor.absenceUnverifiedMessage(step, forward, .textlessRowsPassed(["row_3"]))
        XCTAssertTrue(text.contains("the search did not cover the content"), text)
        XCTAssertTrue(text.contains("#row_3"), text)
        XCTAssertTrue(text.contains("withScrollDown(scrollFrame: …) { }"), text)
    }

    /// 逆向きの読み直しは探索の始めより手前まで読む。そこで当たった物(`scroll:` の範囲の外)を「在る」にしない
    func testAHitBeforeTheStartIsNotTakenAsPresent() async throws {
        let list = LowList()
        list.emptiesRowsOutside = true
        list.move(450)
        let executor = StepExecutor(driver: LowListDriver(list, finger: false), primaryCaptureOmitsSystemUI: true,
                                    typeDriver: LowListDriver(list, finger: true), isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(label: "項目 2"), direction: "up", timeout: 0, maxSwipes: 8))
        XCTAssertTrue((outcome.status.failureMessage ?? "").contains("absence not verified"), outcome.status.failureMessage ?? "緑")
    }

    private func column(_ rows: [(Int, Double, String?)]) -> SnapshotResponse {
        tree(rows.map { n, y, label in
            var e = row("r\(n)", y)
            e.label = label
            return e
        })
    }

    func testOnlyRowsNeverReadInOrOutsideTheWindowCount() {
        var rows = PassedTextlessRows()
        // 始めから窓(200〜300)の手前に居た r0 は、この向きの探索の範囲の外
        rows.read(column([(0, 100, nil), (1, 210, "a"), (2, 255, nil), (3, 320, nil), (4, 365, nil)]), window: window, finger: .up)
        XCTAssertEqual(rows.unread, [])
        rows.read(column([(0, -100, nil), (1, 10, nil), (2, 55, nil), (3, 120, nil), (4, 165, "d"), (5, 210, "e")]), window: window, finger: .up)
        XCTAssertEqual(rows.unread, ["r3"], "窓の中で見た r2(元から文字なし)・文字つきで居た r4 は読めている")
        rows.read(column([(3, 210, "c"), (4, 255, "d")]), window: window, finger: .up)
        XCTAssertEqual(rows.unread, [], "後から窓で読めた")
    }

    func testRowsAheadOfTheWindowAreNotPassed() {
        var rows = PassedTextlessRows()
        rows.read(column([(1, 210, "a")]), window: window, finger: .up)
        rows.read(column([(1, 200, "a"), (2, 400, nil)]), window: window, finger: .up)
        XCTAssertEqual(rows.unread, [])
        rows.read(column([(1, 200, "a"), (2, 400, nil)]), window: window, finger: .down)
        XCTAssertEqual(rows.unread, ["r2"])
    }

    /// 固定の見出しの文字(「完了」等)が裏を通り過ぎた行の枠に入っても、その行の文字を読んだことにしない
    func testFixedTextInFrontOfAPassedRowIsNotTheTextOfTheRow() {
        let (before, after) = selectionTrees()
        var rows = PassedTextlessRows()
        rows.read(after, after: before, finger: .up, window: FTRect(x: 62, y: 280, width: 750, height: 102))
        XCTAssertEqual(rows.unread, ["sel_row_08", "sel_row_09", "sel_row_10"])
        for window in [nil, FTRect(x: 62, y: 280, width: 750, height: 102)] {
            rows.read(after, after: after, finger: .up, window: window)
            XCTAssertEqual(rows.unread, ["sel_row_08", "sel_row_09", "sel_row_10"], "端の確かめの動かない読みで消えない")
        }
    }

    /// 何も動かなかった読みでは、行の中の文字を「固定の文字」として外さない
    func testTextInsideARowStillCountsWhenNothingMoved() {
        func text(_ y: Double) -> ElementInfo {
            ElementInfo(ref: 90, type: "staticText", identifier: nil, label: "文字", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: row("r1", y).frame.x + 5, y: y + 5, width: 20, height: 10), depth: 3)
        }
        let still = tree([row("r1", 150), text(150), column([(2, 210, "b")]).elements[0]])
        var rows = PassedTextlessRows()
        rows.read(column([(2, 210, "b")]), after: nil, finger: .up, window: window)
        rows.read(still, after: still, finger: .up, window: window)
        XCTAssertEqual(rows.unread, [])
    }
}
