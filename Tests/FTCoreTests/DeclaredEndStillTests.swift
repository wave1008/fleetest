// 端と申告した一覧で、行の文字だけが毎秒変わる(動いているタイマー)読みを「中身が動いた」と数えない。
// 破ると: 無い行の探索が maxSwipes と逆走査を使い切って約 70 秒かかり、端に居るのに「まだ動いていた」と言う。
// 逆に緩めると: 行の高さの揃った再利用の一覧(送っても位置と id が同じ)を途中で端と読み、在る行を「無い」と言う(notExist の誤った緑)

import XCTest
@testable import FTCore

private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2800)
private let listFrame = FTRect(x: 0, y: 400, width: 1280, height: 2000)

private func el(_ ref: Int, _ type: String, _ id: String?, _ label: String?, _ f: FTRect, depth: Int) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true, frame: f, depth: depth)
}

/// 行ごとに「題・動く文字・ボタン」。`offset` は px、`rows` の全部のうち枠に掛かる行だけを出す
private func tree(titles: [String], tick: String, offset: Double = 0, pitch: Double = 900, actions: [String]?,
                  type: String = "collectionView", outside: String = "見出し") -> SnapshotResponse {
    var list = el(1, type, "timer_view", nil, listFrame, depth: 1)
    list.scrollable = true; list.scrollActions = actions
    var elements = [el(2, "staticText", "title", outside, FTRect(x: 0, y: 100, width: 1280, height: 100), depth: 1), list]
    for (i, title) in titles.enumerated() {
        let y = listFrame.y + Double(i) * pitch - offset
        guard ScrollGeometry.intersection(FTRect(x: 0, y: y, width: 1280, height: pitch), listFrame) != nil else { continue }
        let r = 10 + i * 3
        elements += [el(r, "staticText", "label", title, FTRect(x: 60, y: y + 20, width: 600, height: 80), depth: 2),
                     el(r + 1, "staticText", "timer_text", "\(tick)-\(i)", FTRect(x: 60, y: y + 120, width: 800, height: 80), depth: 2),
                     el(r + 2, "button", "pause", "一時停止", FTRect(x: 900, y: y + 120, width: 200, height: 80), depth: 2)]
    }
    return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
}

/// 文字が読むたびに変わる一覧。`paged` = 1本で1画面ぶん送り、位置は毎回同じに揃う
private final class TickingListDriver: AppDriver {
    let titles: [String], pitch: Double, paged: Bool, declares: Bool
    private var offset = 0.0
    private var reads = 0
    private let born = ContinuousClock.now
    private(set) var swipes = 0
    private(set) var drags = 0
    init(titles: [String], pitch: Double = 900, paged: Bool = false, declares: Bool = true) {
        self.titles = titles; self.pitch = pitch; self.paged = paged; self.declares = declares
    }
    private var range: Double { max(0, Double(titles.count) * pitch - listFrame.height) }
    private func move(_ by: Double) { offset = min(range, max(0, offset + by)) }

    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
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
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .search, path: nil) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        swipes += 1
        let length = paged ? listFrame.height : path.map { abs($0.toY - $0.fromY) } ?? 1400
        move(direction == .up ? length : -length)
    }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        move(fromY - toY)
    }
    func snapshot() async throws -> SnapshotResponse {
        reads += 1
        var actions: [String] = []
        if offset > 0 { actions += ["backward", "up"] }
        if offset < range { actions += ["forward", "down"] }
        return tree(titles: titles, tick: "\(Int((ContinuousClock.now - born) / .milliseconds(200)))", offset: offset, pitch: pitch,
                    actions: declares ? actions : nil)
    }
}

final class DeclaredEndStillTests: XCTestCase {
    private func search(_ driver: TickingListDriver, _ label: String, maxSwipes: Int = 8) async -> StepOutcome {
        await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(label: label), direction: "up", maxSwipes: maxSwipes))
    }

    func testATickingListAtItsEndStopsTheSearchAndSaysSo() async {
        let driver = TickingListDriver(titles: ["30分", "20分", "10分"])
        let message = await search(driver, "無い行").status.failureMessage ?? ""
        XCTAssertFalse(message.isEmpty, "見つかるはずがない")
        XCTAssertFalse(message.contains("still moving"), message)
        XCTAssertLessThanOrEqual(driver.swipes, 6, "端に着いた後も払い続けた")
        XCTAssertLessThanOrEqual(driver.drags, 4, "逆走査が先頭で止まらない")
    }

    /// 最大の反例: 1本で1画面ぶん送り、位置と id が毎回同じ。申告が途中なので、文字の変化を動きと読んで末尾まで探す
    func testAPagedListWithTheSamePositionsIsSearchedToTheEnd() async {
        let titles = (0..<12).map { "行\($0)" }
        let driver = TickingListDriver(titles: titles, pitch: 1000, paged: true)
        let outcome = await search(driver, "行11")
        XCTAssertTrue(outcome.status.isSuccess, outcome.status.failureMessage ?? "")
    }

    private func still(_ a: SnapshotResponse, _ b: SnapshotResponse, finger: FTSwipeDirection = .up, isAndroid: Bool = true) -> Bool {
        DeclaredEndStill.onlyTextChanged(a, b, step: FlowStep(action: "scrollTo", direction: finger.rawValue), finger: finger, isAndroid: isAndroid)
    }

    func testBothReadsMustDeclareTheEndAndTheRowsMustStay() {
        let end = ["backward", "up"], middle = ["backward", "up", "forward", "down"]
        let base = tree(titles: ["a", "b", "c"], tick: "1", actions: end)
        XCTAssertTrue(still(base, tree(titles: ["a", "b", "c"], tick: "2", actions: end)))
        XCTAssertFalse(still(tree(titles: ["a", "b", "c"], tick: "1", actions: middle), tree(titles: ["a", "b", "c"], tick: "2", actions: end)),
                       "払う前はまだ送れた = 端に着いた1本")
        XCTAssertFalse(still(base, tree(titles: ["a", "b", "c"], tick: "2", actions: middle)), "続きが読み込まれて送れるようになった")
        XCTAssertFalse(still(base, tree(titles: ["a", "b", "c"], tick: "2", actions: nil)), "申告が無い")
        XCTAssertFalse(still(base, tree(titles: ["b", "c", "d"], tick: "2", actions: end)), "1行ぶん送られて同じ位置へ並んだ")
        XCTAssertFalse(still(base, tree(titles: ["d", "e", "f"], tick: "2", actions: end)), "1画面ぶん入れ替わった")
        XCTAssertFalse(still(base, tree(titles: ["a", "b", "c"], tick: "2", offset: 5, actions: end)), "行がずれた")
        XCTAssertFalse(still(base, tree(titles: ["a", "b", "c"], tick: "2", actions: end), finger: .down), "先頭側へはまだ送れる")
        XCTAssertFalse(still(base, tree(titles: ["a", "b", "c"], tick: "2", actions: end), isAndroid: false))
    }

    /// Web の申告は送りに遅れる / 中に端を申告しない一覧がある / 同じ枠に掛かる外の部品の文字が変わった
    func testUnreliableOrForeignChangesStayMovement() {
        let end = ["backward", "up"]
        func web(_ tick: String) -> SnapshotResponse { tree(titles: ["a", "b"], tick: tick, actions: end, type: "webView") }
        XCTAssertFalse(still(web("1"), web("2")))
        func nested(_ tick: String) -> SnapshotResponse {
            var t = tree(titles: ["a", "b"], tick: tick, actions: end)
            var inner = el(90, "scrollView", "inner", nil, FTRect(x: 0, y: 500, width: 400, height: 300), depth: 2)
            inner.scrollable = true
            t.elements.append(inner)
            return t
        }
        XCTAssertFalse(still(nested("1"), nested("2")))
        func floating(_ text: String) -> SnapshotResponse {
            var t = tree(titles: ["a", "b"], tick: "1", actions: end)
            t.elements.append(el(91, "staticText", "float", text, FTRect(x: 300, y: 1500, width: 400, height: 100), depth: 1))
            return t
        }
        XCTAssertFalse(still(floating("x"), floating("y")))
    }

    /// 固定コーパス: 端の申告を入れた実アプリの木で、1つの文字の変化は「動いていない」、行の名前が1段ずれた・全部入れ替わった形は1件も当たらない
    func testRealAppCorpusTellsATickFromRecycledRows() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 40, "コーパスに届いていない")
        let step = FlowStep(action: "scrollTo", direction: "up")
        var held: [String] = [], wrong: [String] = []
        for file in files {
            var base = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            guard !base.elements.contains(where: { $0.type.lowercased() == "webview" || $0.web == true }) else { continue }
            for i in base.elements.indices where base.elements[i].scrollable == true { base.elements[i].scrollActions = ["backward", "up"] }
            guard let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: base, vertical: true) else { continue }
            let refs = Set(LocatorResolver.scopeDescendants(of: area, in: base.elements).map(\.ref)).subtracting([area.ref])
            let rows = base.elements.indices.filter {
                refs.contains(base.elements[$0].ref) && !(base.elements[$0].label ?? "").isEmpty
                    && area.frame.containsClosed(x: base.elements[$0].frame.centerX, y: base.elements[$0].frame.centerY)
            }
            guard rows.count >= 3, let first = rows.first else { continue }
            func holds(_ after: SnapshotResponse) -> Bool {
                DeclaredEndStill.onlyTextChanged(base, after, step: step, finger: .up, isAndroid: true)
            }
            var ticked = base
            ticked.elements[first].label = "0:59"
            if holds(ticked) { held.append(file.lastPathComponent) }
            // 1段上の行の名前へ(同じ位置に次の段の名前が来る)
            let bands = Dictionary(grouping: rows) { base.elements[$0].frame.y }
            let ys = bands.keys.sorted()
            var shifted = base, replaced = base
            for (n, y) in ys.enumerated() {
                let next = n + 1 < ys.count ? bands[ys[n + 1]] ?? [] : []
                for (k, i) in (bands[y] ?? []).enumerated() {
                    shifted.elements[i].label = k < next.count ? base.elements[next[k]].label : "新 \(n)-\(k)"
                    replaced.elements[i].label = "新 \(n)-\(k)"
                }
            }
            if holds(shifted) { wrong.append("shifted \(file.lastPathComponent)") }
            if holds(replaced) { wrong.append("replaced \(file.lastPathComponent)") }
            var canMove = base
            for i in canMove.elements.indices where canMove.elements[i].scrollable == true { canMove.elements[i].scrollActions = ["forward", "down"] }
            if DeclaredEndStill.onlyTextChanged(canMove, ticked, step: step, finger: .up, isAndroid: true) { wrong.append("could move \(file.lastPathComponent)") }
        }
        XCTAssertEqual(wrong, [])
        XCTAssertGreaterThanOrEqual(held.count, 3, "判定が働く木が足りない(陰性の確認が空になる): \(held)")
    }
}
