// 古い ref を撃たずに断る判定(StaleRefGuard)と、断りのワイヤ形式・ホスト側の引き直しを固定する。
// 実例: 検索バーを押して全画面の検索に切り替わった後、切り替わる前の欄の ref の座標を撃って、
// 同じ座標に来ていた候補の行を押した(E2EX-Flutter)。

import XCTest
@testable import FTCore

private func element(ref: Int = 1, type: String = "textField", id: String? = "field_search",
                     label: String? = nil, frame: FTRect = FTRect(x: 16, y: 162, width: 370, height: 56))
    -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                enabled: true, frame: frame, depth: 1)
}

final class StaleRefGuardTests: XCTestCase {

    // MARK: A: 控えた要素がまだ同じ枠に居るか

    func testPresentWhenSameIdentifierAndFrame() {
        XCTAssertTrue(StaleRefGuard.isStillPresent(element(), snapshot: [element()], in: [element(ref: 9)]))
    }

    func testPresentWithinOnePointTolerance() {
        let near = element(ref: 9, frame: FTRect(x: 16.9, y: 162.9, width: 370.9, height: 56.9))
        XCTAssertTrue(StaleRefGuard.isStillPresent(element(), snapshot: [element()], in: [near]))
    }

    func testMovedElementIsNotPresent() {
        let moved = element(ref: 9, frame: FTRect(x: 16, y: 65, width: 370, height: 72))
        XCTAssertFalse(StaleRefGuard.isStillPresent(element(), snapshot: [element()], in: [moved]))
    }

    func testGoneElementIsNotPresent() {
        let other = element(ref: 9, type: "button", id: "suggestion_apple")
        XCTAssertFalse(StaleRefGuard.isStillPresent(element(), snapshot: [element()], in: [other]))
        XCTAssertFalse(StaleRefGuard.isStillPresent(element(), snapshot: [element()], in: []))
    }

    func testSameFrameButDifferentIdentifierIsNotPresent() {
        XCTAssertFalse(StaleRefGuard.isStillPresent(element(), snapshot: [element()], in: [element(ref: 9, id: "suggestion_apple")]))
    }

    func testWithoutIdentifierMatchesByTypeAndLabel() {
        let stored = element(id: nil, label: "Search")
        XCTAssertTrue(StaleRefGuard.isStillPresent(stored, snapshot: [stored], in: [element(ref: 9, id: nil, label: "Search")]))
        XCTAssertFalse(StaleRefGuard.isStillPresent(stored, snapshot: [stored], in: [element(ref: 9, id: nil, label: "Other")]))
        XCTAssertFalse(StaleRefGuard.isStillPresent(stored, snapshot: [stored], in: [element(ref: 9, type: "button", id: nil, label: "Search")]))
    }

    // MARK: B: ホストの期待との矛盾

    func testNoExpectationNeverContradicts() {
        XCTAssertFalse(StaleRefGuard.contradicts(nil, stored: element()))
    }

    func testMatchingExpectationDoesNotContradict() {
        XCTAssertFalse(StaleRefGuard.contradicts(RefExpectation(element()), stored: element()))
    }

    func testIdentifierMismatchContradicts() {
        let expect = RefExpectation(identifier: "field_search", type: "textField")
        XCTAssertTrue(StaleRefGuard.contradicts(expect, stored: element(id: "suggestion_apple")))
    }

    func testTypeMismatchContradicts() {
        let expect = RefExpectation(identifier: "field_search", type: "button")
        XCTAssertTrue(StaleRefGuard.contradicts(expect, stored: element()))
    }

    func testMissingIdentifierOnEitherSideIsAllowed() {
        XCTAssertFalse(StaleRefGuard.contradicts(RefExpectation(identifier: nil, type: "textField"), stored: element()))
        XCTAssertFalse(StaleRefGuard.contradicts(RefExpectation(identifier: "field_search", type: "textField"),
                                                 stored: element(id: nil)))
    }

    // MARK: ワイヤ

    func testExpectationRidesOnRefRequestsAndIsOptional() throws {
        let encoded = try JSONEncoder().encode(TapRequest(ref: 3, expect: RefExpectation(identifier: "a", type: "button")))
        let decoded = try JSONDecoder().decode(TapRequest.self, from: encoded)
        XCTAssertEqual(decoded.expect, RefExpectation(identifier: "a", type: "button"))
        let bare = try JSONDecoder().decode(TypeRequest.self, from: Data(#"{"ref":3,"text":"x"}"#.utf8))
        XCTAssertNil(bare.expect)
    }

    func testErrorReasonRoundTripsAndIsOmittedWhenAbsent() throws {
        let stale = try JSONEncoder().encode(ErrorResponse(error: "x", reason: BridgeAPI.staleRefReason))
        XCTAssertEqual(try JSONDecoder().decode(ErrorResponse.self, from: stale).reason, BridgeAPI.staleRefReason)
        let plain = try JSONEncoder().encode(ErrorResponse(error: "x"))
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("reason"))
    }

    // MARK: 撃つ直前の木で相手が動いていたか(movedSinceSnapshot)

    /// Apple マップの経路のシート: 2行が同じ id。ホストが読んだ後にシートが上がり、控えた「出発地を選択」の枠(y 731.7)には
    /// もう何も無い(出発地 664・目的地 713)= 古い点は目的地の行に当たる
    func testMovedWhenTheSheetRoseUnderTheStoredFrame() {
        let stored = element(type: "button", id: "IconImage-WaypointNameText", label: "出発地を選択",
                             frame: FTRect(x: 23, y: 731.7, width: 355, height: 49))
        let fresh = [
            element(ref: 284, type: "button", id: "IconImage-WaypointNameText", label: "出発地を選択",
                    frame: FTRect(x: 23, y: 664, width: 355, height: 49)),
            element(ref: 291, type: "button", id: "IconImage-WaypointNameText", label: "立川駅",
                    frame: FTRect(x: 23, y: 713, width: 355, height: 49)),
        ]
        XCTAssertTrue(StaleRefGuard.movedSinceSnapshot(stored, snapshot: [stored], in: fresh))
    }

    func testNotMovedWhenStillInTheStoredFrame() {
        XCTAssertFalse(StaleRefGuard.movedSinceSnapshot(element(), snapshot: [element()], in: [element(ref: 9)]))
    }

    /// 木が読めない・控えが無いときは断らない = 従来どおり撃つ
    func testNoVerdictWithoutAFreshTreeOrAStoredElement() {
        XCTAssertFalse(StaleRefGuard.movedSinceSnapshot(element(), snapshot: [element()], in: nil))
        XCTAssertFalse(StaleRefGuard.movedSinceSnapshot(nil, snapshot: [], in: []))
    }

    // MARK: 同じ見た目の要素が並ぶ一覧(行ごとの「削除」)

    /// 行 = 文字 + 「削除」。`titles` を上から並べる(行の間隔 60)
    private func list(_ titles: [String], clock: String? = nil) -> [ElementInfo] {
        var elements: [ElementInfo] = []
        for (row, title) in titles.enumerated() {
            let y = 100 + Double(row) * 60
            elements.append(element(ref: elements.count + 1, type: "staticText", id: nil, label: title,
                                    frame: FTRect(x: 16, y: y + 10, width: 120, height: 20)))
            if let clock {
                elements.append(element(ref: elements.count + 1, type: "staticText", id: nil, label: "\(clock)-\(row)",
                                        frame: FTRect(x: 160, y: y + 10, width: 80, height: 20)))
            }
            elements.append(element(ref: elements.count + 1, type: "button", id: nil, label: "削除",
                                    frame: FTRect(x: 300, y: y, width: 80, height: 44)))
        }
        return elements
    }

    private func deleteButton(_ row: Int, in tree: [ElementInfo]) -> ElementInfo {
        tree.filter { $0.type == "button" }[row]
    }

    /// 先頭に1行差し込まれると、控えた枠には隣の行の「削除」が来る(型・文字・枠は同じ)
    func testRefusesWhenTheListShiftedUnderATwinButton() {
        let before = list(["品目 1", "品目 2", "品目 3", "品目 4"])
        let after = list(["品目 0", "品目 1", "品目 2", "品目 3", "品目 4"])
        XCTAssertFalse(StaleRefGuard.isStillPresent(deleteButton(2, in: before), snapshot: before, in: after))
        // 消えて繰り上がる向き・末尾が画面の外へ出る形
        let removed = list(["品目 2", "品目 3", "品目 4"])
        XCTAssertTrue(StaleRefGuard.movedSinceSnapshot(deleteButton(1, in: before), snapshot: before, in: removed))
        let pushed = list(["品目 0", "品目 1", "品目 2", "品目 3"])
        XCTAssertTrue(StaleRefGuard.movedSinceSnapshot(deleteButton(3, in: before), snapshot: before, in: pushed))
    }

    func testPassesAStillListOfTwinButtons() {
        let tree = list(["品目 1", "品目 2", "品目 3"])
        XCTAssertTrue(StaleRefGuard.isStillPresent(deleteButton(2, in: tree), snapshot: tree, in: tree))
    }

    /// 隣の時計・カウンタだけが変わり続ける行は断らない(断ると撃ち直しのたびに断って赤になる)
    func testPassesWhenOnlyTheNeighbouringTextKeepsChanging() {
        let before = list(["品目 1", "品目 2"], clock: "12:00:01")
        let after = list(["品目 1", "品目 2"], clock: "12:00:02")
        XCTAssertTrue(StaleRefGuard.isStillPresent(deleteButton(0, in: before), snapshot: before, in: after))
    }

    /// 対象の行の外に行が増えただけなら、控えた行は同じ
    func testPassesWhenARowIsAppendedBelow() {
        let before = list(["品目 1", "品目 2"])
        let after = list(["品目 1", "品目 2", "品目 3"])
        XCTAssertTrue(StaleRefGuard.isStillPresent(deleteButton(0, in: before), snapshot: before, in: after))
    }

    /// 見た目が唯一の要素は、周りが動いても枠と見た目だけで判定する
    func testAUniqueTargetIgnoresItsNeighbours() {
        let before = list(["品目 1"])
        let after = [before[1], element(ref: 9, type: "staticText", id: nil, label: "品目 1",
                                        frame: FTRect(x: 16, y: 400, width: 120, height: 20))]
        XCTAssertTrue(StaleRefGuard.isStillPresent(before[1], snapshot: before, in: after))
    }
}

/// 断りを受けたときの引き直し。撃たずに断られたものだけ撃ち直し、他の 422 は撃ち直さない
private final class RefusingDriver: AppDriver {
    private(set) var tapAttempts = 0
    private(set) var snapshots = 0
    var onTap: (() -> Void)?
    let refusal: Error?
    /// 最初の何回を断るか
    let refusals: Int

    init(refusal: Error?, refusals: Int = 1) {
        self.refusal = refusal
        self.refusals = refusals
    }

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
    func tap(ref: Int) async throws {
        tapAttempts += 1
        onTap?()
        if tapAttempts <= refusals, let refusal { throw refusal }
    }
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        snapshots += 1
        return SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [ElementInfo(ref: snapshots, type: "button", identifier: "go", label: "Go", value: nil,
                                   placeholder: nil, enabled: true,
                                   frame: FTRect(x: 16, y: 300, width: 200, height: 44), depth: 1)],
            truncatedCount: 0)
    }
}

final class StaleRefRetryTests: XCTestCase {

    private func run(_ driver: RefusingDriver, timeout: Double = 5) async -> StepOutcome {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "go"), timeout: timeout)
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
    }

    /// 撃たずに断られたら、木を撮り直して引き直し、撃ち直す
    func testStaleRefRefusalReResolvesAndRetries() async {
        let driver = RefusingDriver(refusal: DriverError.staleRef(detail: "moved"))
        let outcome = await run(driver)
        XCTAssertEqual(driver.tapAttempts, 2, "断られたのに撃ち直していない")
        XCTAssertTrue(outcome.status.isSuccess, "引き直した2回目で成功するはず: \(outcome.status)")
    }

    /// 予算が尽きるまで断られ続けたら失敗にする(無限に撃ち直さない)
    func testStaleRefRefusalStopsWhenBudgetRunsOut() async {
        let driver = RefusingDriver(refusal: DriverError.staleRef(detail: "moved"), refusals: .max)
        let outcome = await run(driver, timeout: 0.5)
        XCTAssertFalse(outcome.status.isSuccess)
        XCTAssertGreaterThan(driver.tapAttempts, 1)
        XCTAssertEqual(outcome.failureKind, .staleRef, "届けずに断られた失敗を driver-error に丸めた")
    }

    /// 他の 422 は撃っていないことの保証が無いので撃ち直さない
    func testOtherBadResponsesAreNotRetried() async {
        let driver = RefusingDriver(refusal: DriverError.badResponse(status: 422, body: "did not end up holding"))
        let outcome = await run(driver)
        XCTAssertEqual(driver.tapAttempts, 1, "届いたかもしれない失敗を撃ち直している")
        XCTAssertFalse(outcome.status.isSuccess)
    }

    /// 引き直した事実は注記で残る(緑の run でこの経路が働いた回を数える唯一の印)
    func testRetriedNoteIsRecordedWhenRefused() async {
        let outcome = await run(RefusingDriver(refusal: DriverError.staleRef(detail: "moved")))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.staleRefRetried), "引き直した事実が記録に残らない: \(outcome.notes)")
    }

    /// 手ごとの行を返す呼び手(ft_batch)が読む事実: 理由・回数・断られた試行に費やした時間。次のステップへは持ち越さない
    func testUndeliveredRetryIsExposedForTheStepOnly() async {
        let executor = StepExecutor(driver: RefusingDriver(refusal: DriverError.staleRef(detail: "moved"), refusals: 2),
                                    isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "go"), timeout: 5)
        _ = await executor.execute(step)
        XCTAssertEqual(executor.undeliveredRetryThisStep?.count, 2)
        XCTAssertEqual(executor.undeliveredRetryThisStep?.reason, .staleRefRetried)
        XCTAssertGreaterThan(executor.undeliveredRetryThisStep?.milliseconds ?? 0, 0)
        _ = await executor.execute(step)
        XCTAssertNil(executor.undeliveredRetryThisStep)
    }

    /// 操作の間にブリッジのクライアントが残した足跡は、成功でも失敗でもステップに載る
    func testActionTraceReachesTheOutcome() async {
        for failing in [false, true] {
            let driver = RefusingDriver(refusal: failing ? DriverError.badResponse(status: 422, body: "x") : nil)
            driver.onTap = { StepTraceSink.record(.touchSettleWait, ["ms": "1200"]) }
            let outcome = await run(driver)
            XCTAssertEqual(outcome.trace.first { $0.stage == "touch-settle-wait" }?.facts["ms"], "1200", "failing=\(failing)")
        }
    }

    /// 注記は断られた回だけ(1回目で通ったステップ・他の 422 で落ちたステップには立てない)
    func testRetriedNoteOnlyOnStepsThatWereRefused() async {
        let clean = await run(RefusingDriver(refusal: nil, refusals: 0))
        XCTAssertTrue(clean.status.isSuccess, "\(clean.status)")
        XCTAssertFalse(clean.notes.contains(.staleRefRetried), "断られていないのに注記が立っている")
        let other = await run(RefusingDriver(refusal: DriverError.badResponse(status: 422, body: "x")))
        XCTAssertFalse(other.notes.contains(.staleRefRetried), "引き直していないのに注記が立っている")
    }

    /// 切り取りの断りで引き直した回は `clipped-out-retried` で、`stale-ref-retried` は立てない(木が古かったのではない)
    func testClippedOutRetryRecordsItsOwnNote() async {
        let outcome = await run(RefusingDriver(refusal: DriverError.clippedOut(detail: "cut off")))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.clippedOutRetried), "\(outcome.notes)")
        XCTAssertFalse(outcome.notes.contains(.staleRefRetried), "切り取りを stale-ref の引き直しに数えた: \(outcome.notes)")
    }

    func testRetriedNoteFollowsTheRefusalReason() {
        XCTAssertEqual(DriverError.retriedNote(for: DriverError.staleRef(detail: "")), .staleRefRetried)
        XCTAssertEqual(DriverError.retriedNote(for: DriverError.clippedOut(detail: "")), .clippedOutRetried)
        XCTAssertNil(DriverError.retriedNote(for: DriverError.badResponse(status: 422, body: "")))
    }

    func testOnlyStaleRefIsRetryable() {
        XCTAssertTrue(DriverError.isRetryableStaleRef(DriverError.staleRef(detail: "")))
        XCTAssertFalse(DriverError.isRetryableStaleRef(DriverError.badResponse(status: 422, body: "stale-ref")))
        XCTAssertFalse(DriverError.isRetryableStaleRef(DriverError.badResponse(status: 409, body: "")))
    }
}

/// ランナー(Runner/ は SPM ターゲットではなく単体テストできない)の配線をソース走査で固定する。
/// 判定そのものは StaleRefGuardTests が通す
final class StaleRefRunnerWiringTests: XCTestCase {

    private func runnerSource(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/\(name)"),
                                encoding: .utf8)
        XCTAssertFalse(source.isEmpty, "\(name) が読めていない")
        return source
    }

    /// 関数本体(宣言の行から次の `\n    }\n` まで)
    private func body(of signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), "\(signature) が見つからない")
        let rest = source[start.lowerBound...]
        let end = rest.range(of: "\n    }\n")?.upperBound ?? rest.endIndex
        return String(rest[..<end])
    }

    /// 断りは 422 + 構造化された理由。409 は requireApp() 専用
    func testRefusalIsA422WithTheStructuredReason() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let refuse = try body(of: "func refuseStaleRef(", in: router)
        XCTAssertTrue(refuse.contains("BridgeError(422,"))
        XCTAssertTrue(refuse.contains("reason: BridgeAPI.staleRefReason"))
        XCTAssertTrue(router.contains(": error.reason") && router.contains("status: error.status, reason: reason)"),
                      "BridgeError の理由が応答に載っていない")
    }

    /// /type と /clear は、打つ前のタップの**前に**木を撮り直して確かめる
    func testTypeAndClearCheckFreshTreeBeforeTapping() throws {
        let input = try runnerSource("BridgeRouter+TextInput.swift")
        for signature in ["private func typeAndReadBack(", "private func clearFocusedInput("] {
            let function = try body(of: signature, in: input)
            let guardAt = try XCTUnwrap(function.range(of: "requireRefStillOnScreen(")?.lowerBound,
                                        "\(signature) が撃つ前に確かめていない")
            let tapAt = try XCTUnwrap(function.range(of: "tapBeforeTyping(")?.lowerBound)
            XCTAssertLessThan(guardAt, tapAt, "\(signature): 確かめる前にタップしている")
            XCTAssertTrue(function.contains("requireExpectedRef("), "\(signature): ホストの期待を見ていない")
        }
    }

    /// **焦点のある欄を短い間隔で押し直さない**(iOS の編集メニュー Paste / Select All が出て画面に残り、次の操作が当たりうる。
    /// 実機 SE3・Simulator の CMP で再現 = E2E-CMP テキスト入力の notExist(".menuItem") が旧ランナーで赤)。
    /// ① /type・/clear は直前の読みで焦点があった欄を押さない
    func testTypeAndClearDoNotTapAFieldThatAlreadyHasFocus() throws {
        let input = try runnerSource("BridgeRouter+TextInput.swift")
        let type = try body(of: "private func typeAndReadBack(", in: input)
        let skipAt = try XCTUnwrap(type.range(of: "alreadyFocusedInput(app, ref) == nil")?.lowerBound,
                                   "/type が焦点の有無を見ていない")
        let typeTapAt = try XCTUnwrap(type.range(of: "tapBeforeTyping(")?.lowerBound)
        XCTAssertLessThan(skipAt, typeTapAt)
        let clear = try body(of: "private func clearFocusedInput(", in: input)
        XCTAssertTrue(clear.contains("if let live = alreadyFocusedInput(app, ref)"), "/clear が焦点の有無を見ていない")
        // 撮った後に焦点が移っていれば押す側へ倒す(読み返しの無い伏せ字・改行入りの欄では別の欄へ打って 200 になる)
        let check = try body(of: "func alreadyFocusedInput(", in: input)
        XCTAssertTrue(check.contains("Self.focusedInput(app)") && check.contains("live.frame.contains("),
                      "控えだけで押さずに済ませ、ライブの焦点を確かめていない")
    }

    /// 消した欄は焦点を持ったまま = 撮り直さずに続く /type(MCP の replace)が押し直さないよう、次の POST へ渡す
    func testClearHandsTheFocusedFieldToTheNextPost() throws {
        let clear = try body(of: "private func clearFocusedInput(", in: try runnerSource("BridgeRouter+TextInput.swift"))
        XCTAssertTrue(clear.contains("lastReadFocusedRef = ref"), "clear の後の /type が消した欄を押し直す")
        // 間に挟まる GET /snapshot がキーボードの出る前でも引き継ぐ
        XCTAssertTrue(clear.contains("clearedFieldWithFocus = refElements[ref]"))
        let snapshot = try body(of: "private func handleSnapshot(", in: try runnerSource("BridgeRouter.swift"))
        XCTAssertTrue(snapshot.contains("keyboardOnScreen: keyboardOnScreen, cleared: clearedFieldWithFocus)"))
    }

    /// ② 消去の右端の押下は2周目の1回だけ(1周目で空にならなかった = カーソルが末尾に無かったときだけ)。この要求で中心を
    /// 押していたら間隔を空けてから押す(中心 → 右端も同じ2回押し。同じ理由)
    func testClearTapsTheFieldEndOnlyOnceInTheSecondRound() throws {
        let clear = try body(of: "private func clearFocusedInput(", in: try runnerSource("BridgeRouter+TextInput.swift"))
        XCTAssertEqual(clear.components(separatedBy: "tapFieldEndIfHittable(").count - 1, 1,
                       "右端の押下が周回の外(1周目の前・空に見える欄の消去)にも残っている")
        let round = try XCTUnwrap(clear.range(of: "if rounds == 2 {"), "右端の押下が2周目の1回に限られていない")
        let tail = clear[round.upperBound...]
        let gapAt = try XCTUnwrap(tail.range(of: "editMenuRetapGapSeconds")?.lowerBound, "中心を押した直後の右端の押下が間隔を空けない")
        let tapAt = try XCTUnwrap(tail.range(of: "tapFieldEndIfHittable(")?.lowerBound)
        XCTAssertLessThan(gapAt, tapAt)
    }

    /// ③ 焦点の控えは読みの直後の POST の1回だけ使う(撮った後に操作が挟まった焦点は信じない。同じ理由)
    func testTheReadFocusIsUsedByOnlyTheNextPost() throws {
        let handle = try body(of: "func handle(_ request: BridgeHTTPServer.Request)", in: try runnerSource("BridgeRouter.swift"))
        XCTAssertTrue(handle.contains("focusedRefForThisRequest = lastReadFocusedRef"))
        XCTAssertTrue(handle.contains("lastReadFocusedRef = nil"), "焦点の控えを POST の後も使い回している")
        XCTAssertTrue(handle.contains("clearedFieldWithFocus = nil"), "消した欄の控えを次の POST の後も使い回している")
    }

    /// 測定用のプローブ: /tap は probeStaleRef のときだけ、整定の待ちの後・撃つ前に確かめ、**断らず**全部の返し口で結果を返す
    func testTapProbeChecksBeforeFiringWithoutRefusing() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let tap = try body(of: "private func handleTap(", in: router)
        let probeAt = try XCTUnwrap(tap.range(of: "req.probeStaleRef == true ? movedBeforeFire(")?.lowerBound,
                                    "handleTap がプローブを見ていない")
        let waitAt = try XCTUnwrap(tap.range(of: "waitUntilStableBeforeTouch(")?.lowerBound)
        XCTAssertLessThan(waitAt, probeAt, "整定の待ちの前に確かめている(撃つ瞬間から遠い)")
        for fire in ["CoordinatePinch.tap(at:", "CoordinatePinch.tapOnMainScreen(", "coordinate(app, point).tap()"] {
            let fireAt = try XCTUnwrap(tap.range(of: fire)?.lowerBound, fire)
            XCTAssertLessThan(probeAt, fireAt, "\(fire) の後に確かめている")
        }
        XCTAssertEqual(tap.components(separatedBy: "hitAreaMiss: moved").count - 1, 3, "返し口のどれかが結果を落としている")
        let probe = try body(of: "func movedBeforeFire(", in: router)
        XCTAssertTrue(probe.contains("StaleRefGuard.isStillPresent("))
        XCTAssertFalse(probe.contains("throw"), "プローブが断っている(測定は挙動を変えない)")
    }

    /// ref 無しの /type も、末尾の改行の有無に関わらず焦点の欄を読み返す(XCUITest はホストが読み返さない =
    /// ここで確かめないと打鍵が失われても緑。RN の検索欄で 240 回中 23 回)。改行は読み返しの後に送る
    func testRefLessTypeReadsBackWithoutATrailingNewline() throws {
        let input = try runnerSource("BridgeRouter+TextInput.swift")
        let function = try body(of: "private func typeAndReadBack(", in: input)
        let focusMatch = try XCTUnwrap(function.range(of: "matchFocusedElement(focusAfter")?.lowerBound,
                                       "ref 無しの経路が焦点の欄を特定していない")
        let branchStart = try XCTUnwrap(function[..<focusMatch].range(of: "if ", options: .backwards)?.lowerBound)
        let condition = function[branchStart..<focusMatch]
        XCTAssertFalse(condition.contains("hasTrailingNewline"), "読み返しが末尾の改行のある形に限られている: \(condition)")
        let readback = try XCTUnwrap(function[focusMatch...].range(of: "performTypeReadback(")?.lowerBound)
        let newline = try XCTUnwrap(function[readback...].range(of: "try sendReturn(app")?.lowerBound,
                                    "読み返しの後に改行を送っていない")
        XCTAssertFalse(function.contains("typeText(\"\\n\")"), "読み返しを通らずに改行を送っている")
        XCTAssertTrue(try body(of: "private func sendReturn(", in: input).contains("app.typeText(\"\\n\")"))
        XCTAssertLessThan(readback, newline)
    }

    /// 撮り直した木で ref の表を置き換えない(番号がずれて別の要素に撃つ)
    func testFreshCaptureDoesNotReplaceTheRefTables() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let check = try body(of: "func requireRefStillOnScreen(", in: router)
        XCTAssertTrue(check.contains("captureOnce("))
        XCTAssertFalse(check.contains("refFrames =") || check.contains("refElements =")
                       || check.contains("refIdentity ="), "確認の撮り直しが ref の表を置き換えている")
    }

    /// tap / doubleTap / press は ref の点解決にホストの期待を渡す
    func testRefFiringHandlersPassTheExpectation() throws {
        let router = try runnerSource("BridgeRouter.swift")
        let resolve = try body(of: "func resolvePoint(", in: router)
        XCTAssertTrue(resolve.contains("requireExpectedRef("))
        for signature in ["private func handleTap(", "private func handleDoubleTap(", "private func handlePress("] {
            XCTAssertTrue(try body(of: signature, in: router).contains("expect: req.expect"),
                          "\(signature) がホストの期待を渡していない")
        }
    }

    /// 3つの指で触る口が、待ちの後・撃つ前に動きを見ている(点は控えた枠から決めているので、外すと古い点を押す)。
    /// 待ちが木を読んで整定した回はその木を使い回し、それ以外は1回読む。`settle: false` では省く
    func testTouchHandlersRefuseWhenTheTargetMovedBeforeFire() throws {
        let router = try runnerSource("BridgeRouter.swift")
        for signature in ["private func handleTap(", "private func handleDoubleTap(", "private func handlePress("] {
            XCTAssertTrue(try body(of: signature, in: router)
                .contains("try refuseIfMovedBeforeFire(app, ref: req.ref, settled: waitUntilStableBeforeTouch(app, skip: skipSettle))"),
                          "\(signature) が撃つ前に動きを見ていない")
        }
        let wait = try body(of: "private func waitUntilStableBeforeTouch(", in: router)
        XCTAssertTrue(wait.contains("onCapture: { lastCapture = $0 }"), "整定した木を返していない")
        let refuse = try body(of: "private func refuseIfMovedBeforeFire(", in: router)
        XCTAssertTrue(refuse.contains("guard let ref, !skipSettle, let stored = refElements[ref] else { return }"))
        XCTAssertTrue(refuse.contains("let fresh = settled ?? (try? captureOnce(app))"), "整定した木が無い回に読んでいない")
        XCTAssertTrue(refuse.contains(
            "StaleRefGuard.movedSinceSnapshot(stored, snapshot: Array(refElements.values), in: fresh?.elements)"))
        XCTAssertTrue(refuse.contains("throw refuseStaleRef("))
    }
}
