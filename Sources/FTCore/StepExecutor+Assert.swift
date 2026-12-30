// StepExecutor+Assert.swift
// executeAssert とその補助(occlusion-guard・失敗メッセージ整形)。checkIsON/OFF・画像分類・count・screenLooksLike は
// +AssertState。挙動上の契約は StepExecutor.swift 冒頭のセマンティクス注記を参照。

import Foundation

/// キャッシュを捨てた snapshot でもう1周だけ確かめる仕掛け。撃つ場面が**2つ**ある。
/// Android の a11y ツリーは IME 等が前面のとき数秒古い値を返し続ける
/// (docs/verification/triage.md「ブリッジの『誤った赤』を疑う手順」)。
/// 対応しないドライバ(iOS 系。鮮度問題を持たない)ではどちらも行わず周回を増やさない。
///
/// - `arm`: **失敗と決める前**(期限切れ)。アプリは正しいのに検証だけが落ちるのを防ぐ。
///   誤った**失敗**を潰す側で、通るアサーションは1円も払わない
/// - `confirmPass`: **否定形を通す前**。古い木は「まだ現れていない」姿を返すので、
///   不在・不一致での pass は**誤った成功**になりうる(掃討で発見)。
///   肯定形が同じ穴を持たないのは、古い木が期待値に一致せずポーリングが続くから ——
///   つまり肯定形は運で守られているだけで、**否定形だけが通る側にも払う必要がある**
///
/// **予算は別々に持つ**(片方を使っても他方は残る)。共有にすると、pass の確認で使い切った
/// アサーションが期限切れ時に取り直せず、塞いだ穴の隣に誤った失敗を作る
struct AssertFreshRetry {
    private var failUsed = false
    private var passUsed = false
    private var armed = false
    /// アプリが自前描画と答えた(CacheBypass.repollBypassesCache)ので 2 回目以降の読みを常に迂回する。**既定値を置かない** ——
    /// 新しい待ちループが渡し忘れると、Compose の Android で出現の検出が 1 周期遅れたまま黙って緑になる
    private let bypassOnRepoll: Bool
    /// 読んだ木に Compose の要素があれば迂回してよい土台か(StepExecutor.repollMayBypassOnComposeTree)。**既定値を置かない**
    private let bypassOnComposeTree: Bool
    /// この待ちで読んだ木のどれかに Compose の要素があった(ラッチ。待ちを越えて持たない)
    private var seenCompose = false
    private var reads = 0

    init(bypassOnRepoll: Bool, bypassOnComposeTree: Bool) {
        self.bypassOnRepoll = bypassOnRepoll
        self.bypassOnComposeTree = bypassOnComposeTree
    }

    /// 読んだ木を教える。**読みは `StepExecutor.assertionSnapshot` だけが通す**(ここへの呼び出しもそこの1箇所 =
    /// `RepollCacheBypassTests`)
    mutating func observe(_ elements: [ElementInfo]) {
        if bypassOnComposeTree, !seenCompose, ElementRenderer.containsCompose(elements) { seenCompose = true }
    }

    /// 期限到達時に呼ぶ。true なら「取り直してもう1周」
    mutating func arm(ifSupported supported: Bool) -> Bool {
        guard supported, !failUsed else { return false }
        failUsed = true
        armed = true
        return true
    }

    /// `arm` が true を返す状態か(状態は変えない)。延長の判定(`GuardDeadlineExtension`)が使う
    func canArm(ifSupported supported: Bool) -> Bool { supported && !failUsed }

    /// **否定形が pass を返す直前**に呼ぶ。true なら「取り直して確かめ直す」。
    /// 1アサーションにつき1回だけなので、確認の周で再び pass に達したらそのまま通る。**食い違って待ちが続くなら、以後の読みも全部
    /// 迂回する**(`takeArmed`)—— 迂回した読みはキャッシュを更新しないので、素の読みへ戻すと古い木の「無い」を確認なしで通す
    mutating func confirmPass(ifSupported supported: Bool) -> Bool {
        guard supported, !passUsed else { return false }
        passUsed = true
        armed = true
        return true
    }

    /// 直前の takeArmed が「読み直しの周の迂回」だったか(arm/confirmPass による迂回は含めない)
    private(set) var lastTakeWasRepollBypass = false

    /// 直前の `assertionSnapshot` がキャッシュを迂回したか。同じ周の撮り直し(`retakenAtElementLimitCeiling`)を同じ鮮度で撮るため
    fileprivate(set) var lastReadBypassed = false

    /// snapshot 取得時に呼ぶ(1 周 1 回)。arm した直後の1周、confirmPass 以後の全周、または bypassOnRepoll の 2 周目以降で true
    mutating func takeArmed() -> Bool {
        defer { armed = false; reads += 1 }
        lastTakeWasRepollBypass = (bypassOnRepoll || seenCompose || (passUsed && !armed)) && reads > 0
        return armed || lastTakeWasRepollBypass
    }
}

extension StepExecutor {
    // MARK: - アサーション

    /// アサーションの待ちループの1周の読み。**直呼びしない**(読み直しの迂回で nextResolveBypassesCache を
    /// 立てる所がここだけ)
    /// **条件の判定(canSelect = ifCanSelect / repeatWhileCanSelect)の読み**。アサーションの最初の読みと同じく、画面を動かした
    /// 直後の1読みだけ迂回する(印を消費する)。素取得のままだと、本文の tap が行を消した直後の判定が Android のキャッシュの
    /// 前の木で成立し、本文の tap(迂回して読む)が見つけられずに落ちた(Compose の Android の repeatWhileCanSelect)
    /// 打ち切られた木で `step` が解決できない回だけ天井で撮り直す(見つかった回は払わない)。撮り直した後の周は
    /// 最初から天井で読む(`conditionReadNeedsCeiling`。毎周2回読まない)
    public func conditionSnapshot(for step: FlowStep? = nil) async throws -> SnapshotResponse {
        let afterOwnMove = assertionReadAfterOwnMove && driver.supportsCacheBypass
        assertionReadAfterOwnMove = false
        if afterOwnMove { markRepollBypassed() }
        if conditionReadNeedsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
        var snapshot = try await driver.snapshot(bypassingCache: afterOwnMove)
        if step.map({ LocatorResolver.resolve(step: $0, in: snapshot, strictForAssert: true) == nil }) ?? true {
            // 撮り直しに失敗しても読めた木は捨てない(「無い」の確定は branchAbsenceReading が打ち切りを見て断る)
            let needsRetake = !conditionReadNeedsCeiling && snapshot.truncatedCount > 0
            if let again = try? await untruncated(snapshot, bypassingCache: afterOwnMove) {
                snapshot = again
                conditionReadNeedsCeiling = conditionReadNeedsCeiling || needsRetake
            }
        }
        observeTreeAfterLastInteraction(snapshot.elements)
        return snapshot
    }

    /// 打ち切られた木なら天井で撮り直す(分岐の条件と select の「無い」用)。`retakenAtElementLimitCeiling` は中で割り込みを閉じるので、
    /// 閉じる側を呼び手が持つ経路はこちら
    func untruncated(_ snapshot: SnapshotResponse, bypassingCache: Bool) async throws -> SnapshotResponse {
        guard snapshot.truncatedCount > 0, !SnapshotTruncation.isAtCeiling(snapshot) else { return snapshot }
        driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
        return try await driver.snapshot(bypassingCache: bypassingCache)
    }

    func assertionSnapshot(_ retry: inout AssertFreshRetry) async throws -> SnapshotResponse {
        // **画面を動かす操作の直後の最初の読みは迂回する**(Android の素取得は tap の直後に前の値を返しうる: 8 回中 6 回
        // 「前の値」を読んだ = OI-161 ⑥。その木は「画面が変わらなかった = 飲まれたかも」の根拠にも使われる)。
        // 印はここで消費する。`nextResolveBypassesCache` は立てたまま(迂回した読みはキャッシュを更新しないので、
        // 次のロケータ操作の解決の1枚も迂回する = markRepollBypassed)
        let afterOwnMove = assertionReadAfterOwnMove && driver.supportsCacheBypass
        assertionReadAfterOwnMove = false
        let bypass = retry.takeArmed() || afterOwnMove
        if retry.lastTakeWasRepollBypass || afterOwnMove { markRepollBypassed() }
        retry.lastReadBypassed = bypass
        let snapshot = try await driver.snapshot(bypassingCache: bypass)
        retry.observe(snapshot.elements)
        lastTreeThisStep = snapshot
        observeTreeAfterLastInteraction(snapshot.elements)
        return snapshot
    }

    /// 失敗メッセージに「対象を覆っているアプリ内要素」を添える(あれば)。
    /// **アプリ内メッセージ・モーダルの検出はこれが唯一の手段**(同一プロセスなので
    /// AndroidForegroundWindows では捕まらない)。FM が落ちていても効く幾何判定。
    /// 過検出寄りなので**判定は変えず、文言を足すだけ**にする(ステップの成否には触らない)
    /// **名指さない組(`OccluderNaming`)は括弧書き全体を出さない**(疑いの判定は変えない)
    static func coveringHint(element: ElementInfo?, elements: [ElementInfo], screen: FTRect,
                             isAndroid: Bool, framework: AppUIFramework?) -> String {
        CoveringHint.coveringHintResult(element: element, elements: elements, screen: screen,
                           isAndroid: isAndroid, framework: framework).hint
    }

    /// `exist` の可視性検証が最初の一致で赤になったとき、同じセレクタの**残りの一致**を木の順に同じ検証へ通し、
    /// 文字が見えていると確かめられた最初の要素を返す(無ければ nil)。序数(`[n]`)と相対ステップのあるセレクタは
    /// 「どの1つか」を書き手が決めているので見ない。代わりを探すのは主のロケータだけ(フォールバックは見ない)。
    /// `expectedText` = その要素で検証する文字(nil = その要素は検証の答えに合わないので見ない。文字の検証は実際の値の一致を先に見る)
    func visibleOtherMatch(of step: FlowStep, besides element: ElementInfo, in snapshot: SnapshotResponse,
                           treeSource: StaleFrameDetector.TreeSource,
                           expectedIsUserText: Bool,
                           expectedText: (ElementInfo) -> String?,
                           phase: inout PhaseAccumulator) async throws -> ElementInfo? {
        guard let locator = step.locator, locator.index == nil, locator.relative?.isEmpty ?? true,
              let matches = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen,
                                                           includingSentenceParts: step.assert == "exists") else { return nil }
        // 失敗の絵は呼び手の失敗文の要素(最初の一致)の切り抜き = 残りの一致の検証で上書きしない。見える代わりが見つかれば呼び手が通す
        let cropBefore = visibilityFailureThisStep
        defer { visibilityFailureThisStep = cropBefore }
        for other in matches where other.ref != element.ref {
            guard let text = expectedText(other) else { continue }
            let flip = try await occlusionFlip(
                element: other, expectedText: text,
                elements: snapshot.elements, treeSource: treeSource, screen: snapshot.screen,
                keyboardShown: KeyboardWait.isShown(snapshot), keyboard: snapshot.keyboardFrame,
                looseMatch: LocatorResolver.quality(of: other, for: locator) == .substring,
                perStepGuard: step.occlusionGuard,
                expectedIsUserText: expectedIsUserText, app: snapshot.sessionBundleID, phase: &phase)
            if flip == nil, !guardFrameStaleThisEval {
                noteCodesThisStep.insert(.visibleOtherMatchSelected)
                return other
            }
        }
        return nil
    }

    /// 待ちの途中で一度は見つかったが、**最後の読みでは木に無かった**ときの失敗。途中の値で「不一致」「違反」と
    /// 言うと、最後の観測(要素が無い)と食い違う文言になる(負荷テストの実例: expected "state=idle", actual
    /// "state=idle"・両方の比較が一致、なのに赤)。最後の観測を主に、途中で見えた値は事実として添える
    func vanishedAfterSeenFailure(_ step: FlowStep, subject: String, lastActual: String?,
                                  lastSnapshot: SnapshotResponse?) async -> StepResult.Status {
        if keypadPopoverTreeThisStep != nil || lastSnapshot.map(KeypadPopover.hidesApp) == true {
            return failed(.notFound, FailureTextLayout.composed(
                "element not found on the last read: \(step.locatorSummary)"
                    + " (it was in the tree earlier in the wait, with \(subject) \(Self.quotedActual(lastActual)); on the last read \(KeypadPopover.fact))"
                    + FailureTextLayout.remedyLine(KeypadPopover.remedy)))
        }
        if SystemUIOverEmptyTree.applies(lastSnapshot, waitedForSystemUI: noteCodesThisStep.contains(.waitedForSystemUI)) {
            return failed(.notFound, FailureTextLayout.composed(
                "element not found on the last read: \(step.locatorSummary)"
                    + " (it was in the tree earlier in the wait, with \(subject) \(Self.quotedActual(lastActual)); on the last read \(SystemUIOverEmptyTree.fact))"
                    + FailureTextLayout.remedyLine(SystemUIOverEmptyTree.remedy)))
        }
        if let front = await xcuitestTreeInFrontOfEmptyTree(lastSnapshot) {
            return failed(.notFound, FailureTextLayout.composed(
                "element not found on the last read: \(step.locatorSummary)"
                    + " (it was in the tree earlier in the wait, with \(subject) \(Self.quotedActual(lastActual)); on the last read \(SystemUIOverEmptyTree.xcuitestFact(front)))"
                    + FailureTextLayout.remedyLine(SystemUIOverEmptyTree.xcuitestRemedy)))
        }
        return failed(.notFound, FailureTextLayout.composed(
            "element not found on the last read: \(step.locatorSummary)"
                + " (it was in the tree earlier in the wait, with \(subject) \(Self.quotedActual(lastActual)),"
                + " and then left it)",
            Self.truncationAndKeyboardHint(lastSnapshot, step: step, keyboardFree: lastKeyboardFreeSnapshot),
            tapDiagnosisHint(lastSnapshot?.elements)))
    }

    /// スナップショットが上限で打ち切られていたときの注記。**要素数の上限に当たると
    /// 「見つかりません」と区別が付かない**(実在するのに送られていないだけ)ため、
    /// 失敗文言に必ず添える。WebView は1画面に要素が数百並ぶことがあり最も当たりやすい。
    ///
    /// **残っている手の判定は `SnapshotTruncation.remedy`(MCP と共有)** —— 打ち切りは配列からの
    /// 脱落なので「スクロールすれば戻る」とは勧めない(空振りの探索を読み手に撃たせる)。
    /// 文言(スコープの絞り方)は DSL の語彙で持つ
    static func truncationHint(_ snapshot: SnapshotResponse?) -> String {
        guard let snapshot, let remedy = SnapshotTruncation.remedy(for: snapshot) else { return "" }
        // **実行側が何をしたかは書かない**。「天井で撮り直してある」と書きたく
        // なるが、撮り直すのは**解決できなかったとき**だけで、要素は見つかったが覆われていた
        // 周回ではその文が嘘になる。書いてよいのは木から読み取れる事実と、読み手にできる手だけ
        let ceiling = remedy == .narrowTheScreen
            ? " even at the \(BridgeAPI.maxSnapshotElementsCeiling)-element ceiling" : ""
        // WebView は文脈として残す(この上限に最も当たりやすい画面がどれかは有用)。
        // **`.webView >> ...` でスコープを狭めることは勧めない** —— あれは照合の範囲であって
        // スナップショットの母数ではないので、打ち切りには1件も効かない
        let webView = snapshot.elements.contains { $0.type == "webView" }
            ? " WebView screens hold many elements and hit this limit easily." : ""
        // **スクロールを勧めない**: 落ちた要素は配列から抜けているので、スクロールしても戻らない
        // **`elements.count` を印字しない**(SnapshotTruncation.budgetedCount のレビュー参照):
        // bulk 群は予算の外で送られるので、生の件数は勧める上限より大きく見え、読み手には
        // 矛盾に映る。予算ぶんの件数(budgetedCount)を出し、bulk が居るときだけ内訳を添える
        let budgeted = SnapshotTruncation.budgetedCount(snapshot)
        let bulk = SnapshotTruncation.bulkExemptPresentCount(snapshot)
        let bulkClause = bulk > 0 ? " (plus \(bulk) bulk-exempt elements outside the budget)" : ""
        return " (the snapshot was truncated at \(budgeted) elements\(bulkClause);"
            + " \(snapshot.truncatedCount) more were omitted\(ceiling) — they are gone from the"
            + " tree, not just off screen, so scrolling will not bring them back.\(webView))"
            + FailureTextLayout.remedyLine("Narrow the screen before this step (close a sheet, collapse a long list) so fewer"
                + " elements compete for the limit")
    }

    /// キーボードで窓が縮んで要素が木から消えている疑い(判定は
    /// `KeyboardOcclusion.windowResizedAboveKeyboard`)。**「見つからない」失敗にだけ添える**
    /// —— 覆われているだけなら要素は木にあり resolve が拾うので、この文言の出番はここには来ない
    static func keyboardResizedHint(_ snapshot: SnapshotResponse?) -> String {
        guard let snapshot else { return "" }
        // 全画面のキーボード(Android の横向きの extract view)はアプリの窓ごと木から隠す = 縮みの文言は当たらない
        if KeyboardWait.fullScreenKeyboardHidingTree(snapshot) != nil {
            return " (a full-screen soft keyboard (such as the landscape extract view) is up and hides the app's whole window"
                + " from the tree, so no element can be found until it closes)"
                + FailureTextLayout.remedyLine("Close it first (hideKeyboard()) and retry")
        }
        let occlusion = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
        guard occlusion.windowResizedAboveKeyboard, let kb = occlusion.frame else {
            // 縮みと言い切れないがキーボードは出ている(XCUITest の木は CMP の全画面の容器が下端まで残るので幾何の判定が立たない。
            // in-app の木では立つ)。MCP の一致なしの断り(`hiddenOrOffscreenHint`)と同じ判定 `KeyboardWait.isShown` で「消えうる」と言う
            guard KeyboardWait.isShown(snapshot) else { return "" }
            return " (the soft keyboard is up. If this app shrinks its window above it (Compose Multiplatform does), what sat"
                + " below it drops out of the tree; a screen the keyboard pushes up can also lose rows off its top edge)"
                + FailureTextLayout.remedyLine("Close it first (hideKeyboard()) and retry. If the element is still missing"
                    + " with the keyboard closed, it is not on this screen")
        }
        return " (the soft keyboard is up at (\(Int(saturating: kb.x)),\(Int(saturating: kb.y))"
            + " \(Int(saturating: kb.width))x\(Int(saturating: kb.height))) and the window has shrunk to fit above it,"
            + " so elements that sat below the keyboard are gone from the tree, not just covered)"
            + FailureTextLayout.remedyLine("Close it first (hideKeyboard()) or scroll inside the container, then retry")
    }

    /// 検証の「見つからない」用: キーボードの縮みの案内は、対象がキーボードの出る前の木に居たときだけ添える
    /// (`KeyboardGeometry.targetWasInTreeBeforeKeyboard`。前の木が無い・そこにも居なかった対象には付けない)
    static func truncationAndKeyboardHint(_ snapshot: SnapshotResponse?, step: FlowStep, keyboardFree: SnapshotResponse?) -> String {
        guard KeyboardGeometry.mayExplainMissing(step, snapshot, keyboardFree: keyboardFree) else { return truncationHint(snapshot) }
        return truncationAndKeyboardHint(snapshot)
    }

    /// 切り詰めとキーボードの縮みの案内を続けて添えるときの連結(どちらも対処の行を持つので、後の事実を前の対処の行へ載せない)
    static func truncationAndKeyboardHint(_ snapshot: SnapshotResponse?) -> String {
        FailureTextLayout.appending(keyboardResizedHint(snapshot), to: truncationHint(snapshot))
    }

    /// **切り詰められた木で「不在」を結論にしない**ための撮り直し。
    ///
    /// 要素数の上限(`BridgeAPI.maxSnapshotElements`)は **LLM の読み手が読み切れる量**として
    /// 決めた値で、上限を引き上げるのは MCP だけ。**読み手の居ない DSL のシナリオ実行も同じ木を
    /// 受け取る**ので、密な画面(WebView・地図・長いリスト)では実在する要素が間引かれる。
    /// 間引かれた要素は木の上で「存在しない要素」と1文字も違わない = 否定判定
    /// (notExists / count)がそのまま**誤った成功**になる。
    ///
    /// 切り詰められていなければ**撮らない**(通る側の固定費はゼロ)。
    /// **呼び手は1回当たったら以後の周を最初から天井で撮ること**(`needsCeiling` の latch)——
    /// 毎周2枚払わずに済むうえ、判定に使う木が常に天井のものになるので
    /// 「天井でも足りなかった」という文言が嘘にならない(デバイス実行で
    /// 予算方式の文言が実際に嘘をついたことがある)
    /// - bypassingCache: `snapshot` をキャッシュを迂回して撮ったか。**既定値を置かない** —— 迂回して確かめた周の撮り直しが
    ///   素の読みだと、古い木で「無い」を答え直して通してしまう(`AssertFreshRetry.confirmPass` が効かない)。
    ///   操作と探索の呼び手は false 固定(見つからない側に倒れても赤か探索の続行で、誤った成功にならない)
    func retakenAtElementLimitCeiling(_ snapshot: SnapshotResponse, bypassingCache: Bool,
                                      phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        guard snapshot.truncatedCount > 0 else { return snapshot }
        // 既に天井で読まれた木なら、上げて撮り直しても同じ木が返るだけ(1枚ぶんのデバイス I/O)。
        // 呼び手のラッチはそのまま立ってよい(以後の arm は同じ上限なので無害)
        guard !SnapshotTruncation.isAtCeiling(snapshot) else { return snapshot }
        let clock = ContinuousClock()
        let start = clock.now
        driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
        var full = try await driver.snapshot(bypassingCache: bypassingCache)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        try await dismissInterruption(in: &full, phase: &phase)
        return full
    }

    /// **空の WebView で判定したことを黙らない**。委譲した WebView が中身を出さない
    /// まま待ちの上限に達した木では、「無い」と「まだ公開されていない」を区別できない。
    /// 判定は変えない(区別できないものを失敗にすると空ページの検証が書けなくなる)ので、
    /// **通った回にも残る機械可読な注記**にする —— 黙ると、空の木で成立した不在が後から見分けられない
    func noteEmptyWebView(_ snapshot: SnapshotResponse) {
        if snapshot.webViewPath == WebViewPath.delegatedEmpty {
            noteCodesThisStep.insert(.webViewNotRendered)
        }
        // **読めなかった木も同じ扱い**。委譲先が居ないデバイス(XCUITest ブリッジが無いとき)ではこちらしか立たない
        if snapshot.webViewPath == WebViewPath.domUnread {
            noteCodesThisStep.insert(.webViewUnread)
        }
    }

    /// **木が画面を代表していない疑いを黙らない**。`noteEmptyWebView` は
    /// ドライバ申告の「委譲した WebView が空」しか見ないので、**中身が部分的にしか公開されない**
    /// 形(Android の Chrome)と、**webView 容器すら出ない**形をどちらも取り逃がす。
    /// 判定は `FTCore.TreeCoverage`(MCP の webViewGapNote / missingPageContentNote と共有)。
    ///
    /// **注記だけで判定は変えない**: 打ち切りと違いブリッジの申告ではなく幾何からの疑いなので、
    /// 失敗にすると空のページに対する正当な `notExist` が書けなくなる。
    ///
    /// **呼ぶのは不在を結論する2経路(notExists / count)だけ**(デバイス実行で確定)。
    /// 隣の `noteEmptyWebView` は4経路すべてから呼ぶので揃えたくなるが、**あちらの条件
    /// (委譲 WebView が完全に空)は稀**なのに対し、こちらは a11y に出ない部分がある WebView
    /// なら**どの画面でも立つ**。4経路へ広げたところ、5 SUT の緑の run すべてで
    /// `exist "WebView 画面外テキスト"` に毎回付いた(真陽性 —— あのページは
    /// `aria-hidden` の見出しを持つ `webViewGapNote` の offline witness そのもの)。
    /// **毎回出る注記は率を見る役に立たない**(StepNote 冒頭の規律)うえ、通った `exist` に
    /// 「不在の証拠にならない」と書くのは文としても噛み合わない
    func noteUnderreportedTree(_ snapshot: SnapshotResponse) {
        if TreeCoverage.underreports(snapshot) {
            noteCodesThisStep.insert(.treeUnderreported)
        }
    }

    /// **手前のダイアログが裏を木から隠しているときの「無い」**(合否は変えない = 木に無ければ緑・39周目の決定)。
    /// 根拠はブリッジの申告だけ: iOS の in-app がモーダルの外を木から外した(`SnapshotResponse.modalScope`)・手前の別の窓に覆われた
    /// 要素を外した(`coveredByFrontWindow`。40周目 im4 F2)・Android のアプリ自身のダイアログの窓が手前(`ownDialogHint`)。
    /// そのときは WebView 向けの `treeUnderreported` を外す(理由が別で、案内が事実と違った)。
    /// **通る直前に1回だけ呼ぶ**(Android は窓の一覧を adb で引く = 周ごとに払わない)
    /// スコープの容器が手前のモーダル自身(の中)なら出さない: そこでの「無い」は裏を見ていない本物の不在で、閉じると `.alert` ごと消える
    /// Android の Flutter のダイアログは同じ窓の中のノードで申告も窓も無い(OI-200)ので、仮想の要素の木だけ、アプリの VM サービスの
    /// ダンプがダイアログの役割を申告しているかを聞く(DR-235。答えが無ければ今のまま)
    func noteAbsenceBehindModal(_ snapshot: SnapshotResponse, step: FlowStep? = nil) async {
        guard let note = await absenceBehindModalNote(snapshot, step: step) else { return }
        noteCodesThisStep.insert(note)
        noteCodesThisStep.remove(.treeUnderreported)
    }

    /// 上の判定そのもの(notExist・ifCanSelect・select が共有する)。層の裏なら立てる注記、そうでなければ nil。副作用なし
    func absenceBehindModalNote(_ snapshot: SnapshotResponse, step: FlowStep? = nil) async -> StepNote? {
        if let step, ModalCoverGeometry.scopeContainerIsInModal(step, snapshot) { return nil }
        if ModalCoverGeometry.hasModalScope(snapshot) || (snapshot.coveredByFrontWindow?.droppedCount ?? 0) > 0 || ownDialogHint() != nil {
            return .absenceBehindModal
        }
        if await flutterDialogPresented(snapshot, step: step) { return .absenceBehindFlutterDialog }
        return nil
    }

    /// Android の Flutter(仮想の要素の木)で、アプリの VM サービスのダンプがダイアログの役割(`role: dialog` / `alertDialog`。メニュー・シートは含まない)を
    /// 申告しているか。**聞くのは失敗・否定の検証の経路だけ**(`askSemanticsOrder` = ブリッジへ1回・控えあり)。ダンプが取れない(release・no-vm-service)・
    /// 答えが木と合わないは false(言わない)。判定の共有点: 否定の検証の注記と、失敗文の添え書き(文言は呼び手ごと)
    func flutterDialogPresented(_ snapshot: SnapshotResponse, step: FlowStep? = nil) async -> Bool {
        guard isAndroid, snapshot.elements.contains(where: { $0.renderer == "virtual" }),
              // スコープの容器が木に在る = Flutter のダイアログの間は裏が木から外れるので、容器はダイアログの中 = 本物の不在
              !(step.map { LocatorResolver.scopeContainerResolves($0, in: snapshot) } ?? false),
              let response = await askSemanticsOrder(elements: snapshot.elements, app: snapshot.sessionBundleID),
              // 答えがこの木のもの(中心が合う)ときだけダンプを信じる(後から開いたダイアログを、前の木に付けない)
              PaintRankAnswer.make(response: response, elements: snapshot.elements) != nil,
              let dump = response.dump else { return false }
        return FlutterSemanticsDump.presentsDialog(dump: dump)
    }

    /// 失敗文の添え書き(`flutterDialogPresented` が真のときだけ)。`modalScope` があるときは出さない(iOS 型の申告が先に言う)
    func flutterDialogHint(_ snapshot: SnapshotResponse?, step: FlowStep) async -> String? {
        guard let snapshot, !ModalCoverGeometry.hasModalScope(snapshot), await flutterDialogPresented(snapshot, step: step) else { return nil }
        return Self.flutterDialogClause
    }

    static let flutterDialogClause = " — the app is showing a dialog (its semantics report a dialog role) and the screen tree does not include what is"
        + " behind it" + FailureTextLayout.remedyLine("If the target is behind it, close the dialog first — waiting will not bring back what is behind it")

    /// 上の場合の失敗文: 閉じても直らない(`.alert` が消える)ので「閉じろ」と言わない
    static func scopeIsTheModalHint(_ step: FlowStep, _ snapshot: SnapshotResponse?) -> String? {
        guard ModalCoverGeometry.scopeContainerIsInModal(step, snapshot) else { return nil }
        return " (the scope's container is the modal in front of the screen itself (or inside it), and the target is not in it"
            + " now; an element behind the modal can never be inside it, and closing the modal removes the scope too —"
            + " if the target is behind the modal, drop the scope to look behind it)"
    }

    /// 上限まで木が空だったときの失敗文言(事実だけ。アプリが空の画面なのか木が組み上がっていないのかは言わない)
    /// `inFront`: in-app の木が空の間にアプリの XCUITest の木に要素があった(`xcuitestTreeInFrontOfEmptyTree`)。照会しない呼び手は nil
    static func emptyTreeAbsenceMessage(_ what: String, step: FlowStep, last: SnapshotResponse, systemUIWaited: Bool = false,
                                        inFront: SnapshotResponse?) -> String {
        if KeypadPopover.hidesApp(last) {
            return "cannot decide \(what): \(step.locatorSummary) — \(KeypadPopover.fact)."
                + FailureTextLayout.remedyLine(KeypadPopover.remedy)
        }
        if let keyboard = KeyboardWait.fullScreenKeyboardHidingTree(last) {
            return "cannot decide \(what): \(step.locatorSummary) — the screen tree had 0 elements at every read until the timeout,"
                + " and the soft keyboard covers most of the screen (\(Int(saturating: keyboard.width))x\(Int(saturating: keyboard.height))"
                + " of \(Int(saturating: last.screen.width))x\(Int(saturating: last.screen.height))): a full-screen keyboard (such as the"
                + " landscape extract view) hides the app from the tree."
                + FailureTextLayout.remedyLine("Close the keyboard first (hideKeyboard()), then check again.")
        }
        if SystemUIOverEmptyTree.applies(last, waitedForSystemUI: systemUIWaited) {
            return "cannot decide \(what): \(step.locatorSummary) — the screen tree had 0 elements at every read until the timeout: "
                + SystemUIOverEmptyTree.fact + "." + FailureTextLayout.remedyLine(SystemUIOverEmptyTree.remedy)
        }
        if let inFront, SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: last, xcuitest: inFront) {
            return "cannot decide \(what): \(step.locatorSummary) — the screen tree had 0 elements at every read until the timeout: "
                + SystemUIOverEmptyTree.xcuitestFact(inFront) + "." + FailureTextLayout.remedyLine(SystemUIOverEmptyTree.xcuitestRemedy)
        }
        return "cannot decide \(what): \(step.locatorSummary) — the screen tree had 0 elements at every read until the timeout,"
            + " so an absent element cannot be told apart from a tree that was not built yet."
    }

    /// 「不在(件数)を結論できない」ことの失敗文言。**「見つからない」と言わない**のが要点 ——
    /// 送られていないだけの要素を「無い」と報告するのがこの欠陥そのもので、同じ言葉で返すと
    /// 読み手は塞いだ穴と区別が付かない。`evidence` は何がどれだけ落ちたか(呼び手が組み立てる)
    static func undecidableTruncationMessage(_ what: String, step: FlowStep,
                                             evidence: String) -> String {
        // **truncationHint(165〜166行)と同じ助言に揃える**: 「.webView >> で絞る」「対象へ
        // スクロールする」は truncationHint が撤回した2助言そのもの(スコープは母数に効かず、
        // 落ちた要素はスクロールで戻らない)。天井かどうかは evidence 側の文言が言うので、
        // ここは remedy に依存しない中立な1文にする
        "cannot decide \(what): \(step.locatorSummary) — \(evidence), so an element that is absent"
            + " cannot be told apart from one the snapshot dropped."
            + " Narrow the screen before this step (close a sheet, collapse a long list) so fewer"
            + " elements compete for the limit."
    }

    /// 天井まで上げてもまだ上限に当たっている木の証拠文(undecidableTruncationMessage 用)。
    /// **予算ぶんの件数(budgetedCount)を印字する**(truncationHint と同じ理由 — `elements.count`
    /// は bulk 群を含み天井を超えて見えるが、天井そのものは予算ぶんに掛かる)
    static func ceilingTruncationEvidence(_ snapshot: SnapshotResponse) -> String {
        let budgeted = SnapshotTruncation.budgetedCount(snapshot)
        let bulk = SnapshotTruncation.bulkExemptPresentCount(snapshot)
        let bulkClause = bulk > 0 ? " (plus \(bulk) bulk-exempt elements outside the budget)" : ""
        return "the snapshot is still truncated at \(budgeted) elements\(bulkClause)"
            + " (\(snapshot.truncatedCount) more were omitted even at the"
            + " \(BridgeAPI.maxSnapshotElementsCeiling)-element ceiling)"
    }

    /// WebView 画面での失敗に「どの経路で読んだ画面か」を添える。
    ///
    /// **DOM 経路の未検出は無反応タップとして現れる**: 合成タッチが interop(Compose/Flutter 等)に
    /// 横取りされてもタップは成功として記録され、2ステップ先の検証が別の文言で落ちる。
    /// 原因が離れているので、失敗した側に経路を書いておかないと追跡コストが跳ね上がる。
    /// 目印(`WebViewDOM.isInteropHosted`)は React Native / Capacitor / Flutter のクラス名変更で
    /// いつでも取りこぼし得るため、この注記は「目印が正しい間も」必要。
    /// `precedingTapWasWeb` = 直前の tap が Web の要素(`ElementInfo.web`)を撃ったか。**無反応タップの疑いはそのときだけ言う**
    /// (直前が操作でない・ネイティブの要素を探しているときにも付けていた。既定値を置かない = 呼び手が決める)
    static func webViewPathHint(_ snapshot: SnapshotResponse?, precedingTapWasWeb: Bool) -> String {
        // **要素の形から推測しない**。Android は webView 型を出すが web フラグを持たないため、
        // 推測すると「XCUITest へ委譲」と名乗って Android のデバッグを誤誘導する(実害)。
        // 申告が無いドライバ(Android・xcuitest モード単独・旧ブリッジ)では何も足さない
        switch snapshot?.webViewPath {
        case WebViewPath.delegatedEmpty:
            return " (the WebView was delegated to XCUITest but produced no content before the wait"
                + " ran out, so this tree cannot tell \"the element is not there\" from \"the web"
                + " content had not been published to accessibility yet\". Give the screen more time"
                + " (a preceding exist() on a known element waits for it), or check the page loaded.)"
        case WebViewPath.domUnread:
            // **理由は申告した本人の note を引く**(iOS in-app は webview-loading 等の短い鍵、
            // Android は WebViewDOMFallback.snapshotNote の文)。無ければ iOS の鍵の読み方を出す
            let why = snapshot?.note.map { !$0.isEmpty ? " The bridge note says: \($0)." : "" } ?? ""
            let legend = why.isEmpty
                ? " The bridge note names why (webview-loading = still loading, webview-eval-timeout ="
                    + " the main thread did not run the DOM read in time, webview-not-readable,"
                    + " webview-dom-off)."
                : why
            return " (the WebView contents could not be read at all, so this tree holds only the native"
                + " elements — a web element that is really on screen cannot be found in it.\(legend))"
        case WebViewPath.dom:
            guard precedingTapWasWeb else { return "" }
            return " (WebView contents were read through the DOM path. Taps are synthesized onto DOM rects, so "
                + "a WebView embedded through interop **records success even when nothing responds**. "
                + "Suspect that the preceding interaction had no effect.)"
        case WebViewPath.domInterop:
            return " (WebView contents were read through the DOM path, and interactions were routed to real "
                + "XCUITest touches, so this does not have the DOM-tap blind spot that plain \"dom\" has.)"
        case WebViewPath.delegated:
            return " (WebView contents were read by delegating to XCUITest)"
        default:
            return ""
        }
    }

    /// assert ディスパッチャ。判定ロジックはグループ単位の executeAssert* へ切り出し、ここは
    /// 振り分けだけ行う。
    ///
    /// **OS のシステム UI に覆われていたら、登録があれば閉じて判定し直す**(SystemUIGate)。
    /// 2つの偽りを同時に断つ:
    ///   - 覆いの下で出した**緑**(見えていないものを「見えた」と言う誤った緑)
    ///   - 覆いの下で出した**赤**(アラートを答えていないから値が更新されない = 誤った不一致。
    ///     `tap(#request) → textIs(結果)` の自然な並びがこれ。閉じてから読み直せば通る)
    /// なので成功・失敗どちらの後でも門を通す。**登録が残っていて覆われているときだけ**
    /// 往復を払う(約 73ms)—— 登録の無い実行・覆われていない普通の合否は素通り。
    /// **`iosAlertHandler` の登録が残っているときだけ**(操作側と同じ。waitOutSystemUI の doc)
    func executeAssert(_ assert: String, step: FlowStep,
                       phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        resolvedViaSystemUIThisStep = false
        if let refusal = EmptyExpectation.refusal(assert, expected: step.expected) { return .failed(refusal) }
        let status = try await dispatchAssert(assert, step: step, phase: &phase)
        // シナリオ自身がアラートを検証しているなら奪わない(操作側の①と同じ規律)
        guard !resolvedViaSystemUIThisStep,
              systemAlertWatchlist.isWatching, let fb = fallbackDriver else { return status }
        let clock = ContinuousClock()
        var start = clock.now
        var probe = await probeSystemAlert(fb, phase: &phase)
        // 照会が失敗しただけの回は、押した相手が閉じたと言えるまで緑にも赤にも使わない。閉じていても別のアラートが前面かもしれないので聞き直す
        if !SystemUIGate.isCovered(probe), let uncertain = uncertainAlertPress {
            guard await uncertainAlertStillInFront(via: fb) == nil else { return await failedByUncertainAlertPress(uncertain.failure) }
            probe = await probeSystemAlert(fb, phase: &phase)
        }
        guard SystemUIGate.isCovered(probe) else {
            // 検証の本体が押したが応答を失い、もう閉じていた。押す要求の時間切れで期限が過ぎ、押す前の画面で出した赤なので判定し直す
            guard uncertainPressSettledThisStep, case .failed = status else { return status }
            noteCodesThisStep.insert(.waitedForSystemUI)
            return try await dispatchAssert(assert, step: step, phase: &phase)
        }

        // **登録があるなら、まず閉じてみる**。照合せずに失敗へ落とすと、失敗メッセージの
        // 「どの登録も一致しなかった」が**やっていないことをやったと書く**ことになる
        // (アラートにも登録にも「許可」があるのに一致しないと報告される)。
        // 重なりもあるので、閉じられる限り繰り返す(操作側②と同じ)
        var actualButtons = probe?.buttons ?? []
        var dismissedAny = false
        // 検証の本体のポーリング・直前の ifCanSelect が押したばかりのアラートも「押した」に数える(この門が押した回だけだと、
        // 閉じる途中の1枚を「登録のどれも一致しない」と言って落とす)
        var pressedTitle = pressedAlertStillClosing?.title
        // 押しても消えないアラートで、登録の枚数ぶん押し続けない(操作側の `waitOutSystemUI` と同じ予算)
        var budget = AlertGateBudget(deadline: clock.now.advanced(by: .seconds(step.timeout ?? tunables.defaultTimeout)),
                                     window: alertClosingWindow)
        budget.note(front: probe, afterPress: pressedTitle != nil, now: clock.now)
        var backoff = PollBackoff()
        while SystemUIGate.isCovered(probe) {
            if !dismissedAny || clock.now < budget.deadline {
                start = clock.now
                guard let fsnap = try? await fb.snapshot() else {
                    // 木が読めなかっただけなら、上限までは読み直す
                    guard clock.now < budget.deadline, (try? await Task.sleep(for: backoff.nextDelay())) != nil else { break }
                    continue
                }
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                if await dismissSystemAlert(in: fsnap, via: fb, until: budget.deadline) != nil {
                    dismissedAny = true
                    pressedTitle = lastPressedAlert?.title
                    noteCodesThisStep.insert(.waitedForSystemUI)
                    probe = SystemUIGate.frontAfter(await probeSystemAlert(fb, phase: &phase), last: probe, pressedTitle: pressedTitle)
                    if let read = probe?.buttons, !read.isEmpty { actualButtons = read }
                    budget.note(front: probe, afterPress: true, now: clock.now)
                    continue
                }
                if let uncertain = uncertainAlertPress { budget.noteUncertainPress(at: uncertain.at) }
                if uncertainPressSettledThisStep { pressedTitle = lastPressedAlert?.title }
            }
            // 押さなかった周は、いま前面の答えで決める(閉じ終わるのを待って戻った回は、手元の答えが古い)
            probe = SystemUIGate.frontAfter(await probeSystemAlert(fb, phase: &phase), last: probe, pressedTitle: pressedTitle)
            if let read = probe?.buttons, !read.isEmpty { actualButtons = read }
            guard let front = probe, SystemUIGate.isCovered(front) else { break }
            budget.note(front: front, afterPress: pressedTitle != nil || uncertainAlertPress != nil, now: clock.now)
            // 待つ値打ちがあるのは2つだけ: 登録が閉じられる次の1枚(予算まで。抑止中と、押すのに失敗した回は待っても閉じない)・
            // 押したアラートが閉じる途中(窓の終わりまで。使い切って登録が外れた後も・`waitSeconds: 0` でも待つ。題名が読めない瞬間を
            // 含む = 操作側と同じ)。どちらでもなければその場で落とす
            let closable = clock.now < budget.deadline && !handlersSuppressed && lastAlertPressFailure == nil
                && systemAlertWatchlist.rules.contains { SystemAlertDismissal.ruleApplies($0, to: front) }
            let closing = pressedAlertStillClosing.map { (front.title ?? "").isEmpty || $0.title == front.title } ?? false
                || (uncertainAlertPress != nil && clock.now < budget.deadline)
            guard closable || closing else { break }
            start = clock.now
            guard (try? await Task.sleep(for: backoff.nextDelay())) != nil else { break }
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
        }
        // ループは照会の失敗でも抜ける(`frontAfter`)。押した相手が閉じたと言えなければ、覆いが消えたと読まない
        if !SystemUIGate.isCovered(probe), let uncertain = uncertainAlertPress {
            guard await uncertainAlertStillInFront(via: fb) == nil else { return await failedByUncertainAlertPress(uncertain.failure) }
            probe = await probeSystemAlert(fb, phase: &phase)
        }
        // **覆いの下で出した答えは捨てて判定し直す**: 人手には見えていない画面で下した判定は
        // 根拠にならない。覆いが消えた画面で改めて答えを出す(検証は読み取りだけなので
        // 撃ち直しの危険は無い)。やり直しは1回だけ = ここから先は再入しない
        if !SystemUIGate.isCovered(probe) {
            resolvedViaSystemUIThisStep = false
            return try await dispatchAssert(assert, step: step, phase: &phase)
        }
        return failed(.systemUICovered,
                      await alertGateFailureMessage(covering: SystemUIGate.describeCovering(probe),
                                                    actualButtons: actualButtons, frontTitle: probe?.title, pressedTitle: pressedTitle))
    }

    private func dispatchAssert(_ assert: String, step: FlowStep,
                                phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        switch assert {
        case "exists":
            if step.requiresHidden == true { return try await executeAssertExistsHidden(step: step, phase: &phase) }
            return try await executeAssertExists(step: step, phase: &phase)
        case "valueEquals", "textEquals", "textContains", "textMatches",
             "textStartsWith", "textEndsWith", "textMatchesDateFormat",
             "valueContains", "valueMatches", "valueStartsWith", "valueEndsWith",
             "valueMatchesDateFormat", "idEquals":
            return try await executeAssertTextComparison(assert, step: step, phase: &phase)
        case "notExists":
            return try await executeAssertNotExists(step: step, phase: &phase)
        case "textNotEquals", "textIsEmpty", "textIsNotEmpty",
             "textStartsWithNot", "textContainsNot", "textEndsWithNot", "textMatchesNot",
             "valueNotEquals", "valueIsEmpty", "valueIsNotEmpty",
             "valueStartsWithNot", "valueContainsNot", "valueEndsWithNot", "valueMatchesNot":
            return try await executeAssertNegativeTextComparison(assert, step: step, phase: &phase)
        case "enabled", "disabled":
            return try await executeAssertEnabledDisabled(assert, step: step, phase: &phase)
        case "checked", "notChecked":
            return try await executeAssertChecked(assert, step: step, phase: &phase)
        case "imageIs":
            return try await executeAssertImageIs(step: step, phase: &phase)
        case "count":
            return try await executeAssertCount(step: step, phase: &phase)
        case "screenMatches":
            return try await executeAssertScreenMatches(step: step, phase: &phase)
        case "keyboardShown", "keyboardNotShown":
            return try await executeAssertKeyboardShown(assert, step: step, phase: &phase)
        default:
            // **スキップにしない** —— 分岐の足し忘れが「検証しないまま緑」になる。素性は言えないので立てない
            return failedWithoutKind(Self.unknownStepMessage(kind: "assertion", name: assert))
        }
    }

    private func executeAssertExists(step: FlowStep,
                                     phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        // `exist(scroll:)` の内蔵探索(アクション側と同じ理由で別ステップにしない)
        if step.direction != nil, step.locator != nil {
            let result = try await runScrollSearch(step: step, phase: &phase)
            scrollSearchNote = recordedScrollSearchNote(result)
            // アプリが落ちた・前面を離れたのは「見つからない」ではない(notFound を付けない = 言えない)
            if !result.found, ScrollSearchVerdict.searchStoppedWithoutLooking(result) {
                return failedWithoutKind(await scrollSearchFailureMessage(step, result))
            }
            guard result.found else {
                return failed(.notFound, leadingUnderreportedTree(await scrollSearchFailureMessage(step, result), result: result))
            }
        }
        var deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        var backoff = PollBackoff()
        var primaryMisses = 0
        // occlusion-guard: 要素が見つかっても覆われている場合、過渡的オーバーレイ(ローディング/
        // スナックバー等)が消えるのを timeout まで待ってから失敗にする(即失敗の脆さを回避)。
        // 最後に観測した occlusion 失敗を保持し、可視化されなければこれを返す。
        var lastOcclusion: StepResult.Status?
        /// 絵が古いまま待っている要素(締め切りまで古ければ素通りする。guardFrameStaleThisEval)
        var staleUntilDeadline: (element: ElementInfo, fallback: FlowLocator?)?
        var lastSnapshot: SnapshotResponse?
        // 一度でも上限に当たったら以後は最初から天井で撮る(notExists と同じ latch)
        var needsCeiling = false
        // launch storyboard 猶予(firstFrameBlankObserved)の deadline 延長は1ステップにつき1回だけ
        var firstFrameExtended = false
        // [F22] ガード自身の所要(FM の呼び出しの枠の待ち+推論、実測 6s 級)が単独でこのステップの
        // 待ち予算を食い潰し、1回もポーリングできないまま「1フレームだけの古い描画」で
        // 反転が確定するのを防ぐ猶予。**ガードの所要はアプリの応答ではなく FM の待ちなので
        // アサーションの待ち予算から引いてはいけない**。効くのは最初の判定だけ
        // (`GuardEvalTally.isFirstLook`。while の周回数ではない —— 最初の周で要素が未解決・枠だけで赤(画面の外)・
        // 古い絵の見送りだった形でも、次の周の絵の判定を「1回目」と数える)。
        // 延長幅は firstFrameExtended と同じ式(1予算ぶん)・延長は1ステップにつき1回だけ(ラッチ)。
        // timeout==0(初回1回だけの意味)は延長しない
        var guardCostExtended = false
        var guardEvals = GuardEvalTally()
        // timeout==0 でも初回照会は必ず1回行う(ループ後段の deadline チェックで離脱)。
        while true {
            var start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            noteEmptyWebView(snapshot)
            // **見つからないのは上限で間引かれたからかもしれない**。否定側だけ
            // 塞いであったが、肯定側は**実在する要素で赤くなる** = flake になる。
            // 誤った成功ではないので優先度は下だが、直す手段は同じファイルに既にある。
            // 撮り直しは切り詰められていて解決できなかったときだけ(通る側の固定費はゼロ)。
            // 解決は1周1回(撮り直した周だけ2回)—— ゲートと本判定で同じ木に2回払わない
            var resolvedDetail = LocatorResolver.resolveDetailed(step: step, in: snapshot, strictForAssert: true)
            if resolvedDetail == nil, snapshot.truncatedCount > 0, !needsCeiling {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
                resolvedDetail = LocatorResolver.resolveDetailed(step: step, in: snapshot, strictForAssert: true)
            }
            var treeSource = StaleFrameDetector.TreeSource(ofMainDriver: snapshot)
            if resolvedDetail == nil {
                resolvedDetail = await resolveScopedViaXCUITestTree(step: step, snapshot: &snapshot, phase: &phase)
                if resolvedDetail != nil { treeSource = .xcuitest }
            }
            lastSnapshot = snapshot
            // アサーションでは type+index のみのフォールバックを使わない。
            // 別画面の無関係な要素にマッチして誤った緑になる(実測済み)
            if let d = resolvedDetail {
                if let refusal = liftedUnderSheetRefusal(d.element, step: step, in: snapshot) { return failedWithoutKind(refusal) }
                guardEvals.begin()
                let guardStart = clock.now
                if let flip = try await occlusionFlip(
                    element: d.element, expectedText: d.element.label ?? step.locator?.label ?? "",
                    elements: snapshot.elements, treeSource: treeSource, screen: snapshot.screen,
                    keyboardShown: KeyboardWait.isShown(snapshot), keyboard: snapshot.keyboardFrame,
                    looseMatch: d.quality == .substring, perStepGuard: step.occlusionGuard,
                    // #4: label セレクタ一致はユーザー期待値。結合ラベル `, ` 規則を当てず
                    // exist("Hello, World") でガードがスキップされる欠陥を防ぐ(textEquals と同契約)。
                    expectedIsUserText: step.locator?.label != nil, app: snapshot.sessionBundleID, phase: &phase) {
                    guardEvals.recordRed(stage: visibilityEvalFacts.redStage.map { String(describing: $0) } ?? "none",
                                         ms: DurationConversion.milliseconds(clock.now - guardStart),
                                         judgedPicture: visibilityFailureThisStep != nil)
                    // 同じセレクタの別の一致の文字が見えていれば緑(画像の説明ラベルが文字の型で木に出て、木の順で先に掴まれる形)。
                    // 別の一致も同じ検証を通すので、見えていない文字の緑は増えない
                    if let other = try await visibleOtherMatch(of: step, besides: d.element, in: snapshot, treeSource: treeSource,
                                                               expectedIsUserText: step.locator?.label != nil,
                                                               expectedText: { $0.label ?? step.locator?.label ?? "" },
                                                               phase: &phase) {
                        resolvedElementThisStep = other
                        if guardCostExtended { noteCodesThisStep.insert(.guardRetaken) }
                        return .passed(fallback: d.usedFallback)
                    }
                    lastOcclusion = flip   // 覆われている: 可視化を待つ(下の sleep へ)
                    staleUntilDeadline = nil
                } else if guardFrameStaleThisEval, Date() < deadline {
                    // 絵が木に追いついていない = まだ整定していない。判定を見送らずに待って撮り直す
                    // (締め切りまで古いままなら、ループの後で素通りする)
                    lastOcclusion = nil; visibilityFailureThisStep = nil
                    staleUntilDeadline = (d.element, d.usedFallback)
                } else {
                    resolvedElementThisStep = d.element
                    if guardCostExtended { noteCodesThisStep.insert(.guardRetaken) }
                    return .passed(fallback: d.usedFallback)
                }
            } else {
                lastOcclusion = nil; visibilityFailureThisStep = nil   // #5: 直近は未発見 → 過去の occlusion 失敗を無効化(消失時に stale を返さない)
                primaryMisses += 1
                // fallback(SystemUIDriver)の snapshot は SpringBoard の木1枚ぶん(約185ms)。
                // inapp-boost モードはさらに springboard の再 session が乗る(xcuitest モードは
                // `/systemui/snapshot` なので乗らない)。primary(in-app ~0.05ms)ミス毎に払うと
                // 通常のアプリ内要素待ちを支配するため間引く: 2・4・6…回目のミスでのみ照会。
                // 実在するシステムUI要素の検知遅れは最大でバックオフ1段+1周期
                if primaryMisses >= 2, primaryMisses % 2 == 0, let fb = fallbackDriver {
                    start = clock.now
                    let fsnap = try await fb.snapshot()
                    phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                    if let (element, fallback) = LocatorResolver.resolve(step: step, in: fsnap, strictForAssert: true) {
                        resolvedElementThisStep = element
                        // **SpringBoard 側で解決した** = この検証はアラート自身が対象
                        resolvedViaSystemUIThisStep = true
                        return .passed(fallback: fallback)
                    }
                    // 待っている要素がどちらにも居ないなら、システム許可アラートが被さって
                    // いないかを見る(閉じたら次の周回で普通に解決される)。
                    // **解決できたときは通らない** = シナリオ自身のアラート操作を奪わない
                    await dismissSystemAlert(in: fsnap, via: fb)
                }
            }
            if Date() >= deadline {   // 初回照会後にここで離脱(timeout==0 も含む)
                // 失敗と決める前の延長の判定は `GuardDeadlineExtension.decide`(①撮り直し ②起動直後の門 ③ガード評価の所要。
                // 延ばす長さは deadline を作った式の再利用 = 新しい定数は置かない)
                let timeoutSeconds = step.timeout ?? tunables.defaultTimeout
                switch GuardDeadlineExtension.decide(
                    mayRetake: SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                            lastSnapshotMs: lastSnapshotMs,
                                                            commandTimeoutMs: commandTimeoutMs),
                    freshRetryArmable: freshRetry.canArm(ifSupported: driver.supportsCacheBypass),
                    firstFrameExtended: firstFrameExtended, firstFrameBlankObserved: firstFrameBlankObserved,
                    guardCostExtended: guardCostExtended, isFirstLook: guardEvals.isFirstLook,
                    hasLastOcclusion: lastOcclusion != nil, stepTimeoutSeconds: timeoutSeconds) {
                case .freshRetake:
                    _ = freshRetry.arm(ifSupported: driver.supportsCacheBypass)
                    continue
                case .firstFramePending:
                    firstFrameExtended = true
                    deadline = Date().addingTimeInterval(timeoutSeconds)
                    noteCodesThisStep.insert(.firstFramePending)
                    continue
                case .guardCost:
                    guardCostExtended = true
                    deadline = Date().addingTimeInterval(timeoutSeconds)
                    // 撮り直しが目的なので直近スクショの再利用を切る(sleep を経ないため下の
                    // `cachedScreenshot = nil` を通らない。切らないと同じ絵に同じ verdict が出る)
                    cachedScreenshot = nil
                    continue
                case .none:
                    break
                }
                break
            }
            start = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
            cachedScreenshot = nil   // 待機中に画面が変わり得る → 次周回は取り直す
        }
        // timeout: 覆われ続けた occlusion があればそれを、無ければ未発見を返す
        if let lastOcclusion {
            if firstFrameExtended, firstFrameBlankObserved { noteCodesThisStep.insert(.firstFrameTimeout) }
            trace(.visibilityRounds, facts: guardEvals.facts)
            publishScreenStateAfterNotRendered()
            return lastOcclusion
        }
        // 締め切りまで絵が古いままだった: 古い絵では判定できないので素通り(注記 stale-screenshot は立っている)
        if let stale = staleUntilDeadline {
            resolvedElementThisStep = stale.element
            return .passed(fallback: stale.fallback)
        }
        if let found = try await appXCUITestTreeMatch(step: step, page: lastSnapshot, phase: &phase) {
            resolvedElementThisStep = found
            noteCodesThisStep.insert(.foundInXCUITestTree)
            return .passed
        }
        // 前面を離れたかもしれない印があり前面の照会が「前面に無い」と答えたときだけ、その事実と戻し方を添える(操作側と同じ `leftForegroundHint`)
        // アプリ自身のダイアログの窓が手前なら名指す(操作側と同じ `ownDialogHint`。窓は木に載らず、裏の要素は待っても出ない)
        // スコープが原因なら自分のダイアログは名指さない(閉じても直らない。理由は notFoundCoverOrScopeHint が言う = 58周目 amax F3)
        // 閉じた割り込みと一緒に消えた対象も同じ(notFoundCoverOrScopeHint が言う)
        let scopeIsTheReason = !Self.scopeReasonHint(step, lastSnapshot?.elements, isAndroid: isAndroid, framework: uiFramework).isEmpty
            || interruptTookStepTarget != nil
        var reason = await lockOrLeftForegroundHint(lastSnapshot) ?? (scopeIsTheReason ? nil : ownDialogHint())
        if reason == nil, !scopeIsTheReason { reason = await ownDialogHintOffPool(treeOwner: lastSnapshot?.sessionBundleID) }
        // iOS のアプリ自身のアラート(`inAppAlertHint`)。覆いの申告(modalScope・手前の窓 = `coverReportHint`)は下の coverHint が言うので重ねない
        if reason == nil, !scopeIsTheReason, !isAndroid, Self.coverReportHint(lastSnapshot) == nil {
            reason = lastSnapshot.flatMap { Self.inAppAlertHint($0) }
        }
        // SpringBoard の読みは他の案内が無いときだけ撃つ(失敗の文に載る案内は1つ)
        if reason == nil, !scopeIsTheReason { reason = await springBoardSheetHint(lastSnapshot) }
        let leftHint = reason ?? ""
        let coverHint = await notFoundCoverOrScopeHint(step, lastSnapshot, askFlutterDialog: reason == nil)
        return failed(.notFound, FailureTextLayout.composed(
            "element not found: \(step.locatorSummary) (timeout \(FTSeconds.format(step.timeout ?? tunables.defaultTimeout))s)",
            step.unusedTypeOnlyAlternativeFact(in: lastSnapshot),
            Self.truncationAndKeyboardHint(lastSnapshot, step: step, keyboardFree: lastKeyboardFreeSnapshot),
            tapDiagnosisHint(lastSnapshot?.elements),
            Self.webViewPathHint(lastSnapshot, precedingTapWasWeb: lastTapTarget?.web == true),
            leftHint,
            coverHint,
            leftHint.isEmpty && coverHint.isEmpty && lastSnapshot.map(TreeCoverage.underreports) == true
                ? Self.underreportedTreeFact(true) : "",
            leftHint.isEmpty && coverHint.isEmpty ? Self.existenceScrollOffHint(step, in: lastSnapshot) : ""))
    }

    private func executeAssertTextComparison(
        _ assert: String, step: FlowStep,
        phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        guard let expected = step.expected else {
            return .skipped("expected was not specified")
        }
        var deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        var lastActual: String?
        var found = false
        // 最後の周回で要素が木に無かったか(一度見つかった値で「不一致」と言わないため。vanishedAfterSeenFailure)
        var missingOnLastRead = false
        // 直近に見つけたのがフォールバック(システム UI)の木だったか
        var lastFoundViaFallback = false
        var backoff = PollBackoff()
        var primaryMisses = 0
        var lastOcclusion: StepResult.Status?   // occlusion-guard: 可視化待ち(exists と同契約)
        /// 絵が古いまま待っている要素(締め切りまで古ければ素通りする。guardFrameStaleThisEval)
        var staleUntilDeadline: (element: ElementInfo, fallback: FlowLocator?)?
        // 失敗メッセージに「覆っている要素」を添えるための直近の観測(coveringHint 参照)
        var lastElement: ElementInfo?
        var lastElements: [ElementInfo] = []
        var lastScreen = FTRect(x: 0, y: 0, width: 0, height: 0)
        /// 失敗文言に WebView の経路を添えるために最後のスナップショットを保持する
        var lastSnapshot: SnapshotResponse?
        // 一度でも上限に当たったら以後は最初から天井で撮る(exists と同じ latch)
        var needsCeiling = false
        // launch storyboard 猶予(firstFrameBlankObserved)の deadline 延長は1ステップにつき1回だけ
        var firstFrameExtended = false
        // [F22] ガード自身の所要が単独でこのステップの待ち予算を食い潰すのを防ぐ猶予
        // (詳細は executeAssertExists の同名変数のコメント参照。exists と同契約)
        var guardCostExtended = false
        var guardEvals = GuardEvalTally()
        // timeout==0 でも初回照会は必ず1回行う(ループ後段の deadline チェックで離脱)。
        while true {
            var start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 見つからないのは上限で間引かれたからかもしれない(exists 側 331〜334行と同じ型)
            if snapshot.truncatedCount > 0, !needsCeiling,
               LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) == nil {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
            }
            var candidate = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            var treeSource = StaleFrameDetector.TreeSource(ofMainDriver: snapshot)
            if candidate == nil, let scoped = await resolveScopedViaXCUITestTree(step: step, snapshot: &snapshot, phase: &phase) {
                candidate = (scoped.element, scoped.usedFallback)
                treeSource = .xcuitest
            }
            lastSnapshot = snapshot
            var fromFallbackDriver = false
            // この周にフォールバックの木を見たか(下の間引きで見ない周は「消えた」の根拠にしない)
            var consultedFallback = false
            if candidate == nil { primaryMisses += 1 }
            // driver フォールバック(ハイブリッド): primary で見つからなければシステム UI を確認。
            // 間引きの契約は exists ケース参照
            if candidate == nil, primaryMisses >= 2, primaryMisses % 2 == 0,
               let fb = fallbackDriver {
                start = clock.now
                let fsnap = try await fb.snapshot()
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                candidate = LocatorResolver.resolve(step: step, in: fsnap, strictForAssert: true)
                consultedFallback = true
                fromFallbackDriver = candidate != nil
                // **SpringBoard 側で解決した** = この検証はアラート自身が対象(exists と同じ)。
                // 立てないと executeAssert の門が「覆われている」と読んで、いま検証した
                // アラートを閉じてから判定し直し `element not found` になる。
                // 不一致で落ちる回も同じ(閉じてしまうと理由が「不一致」から「不在」に化ける)
                if fromFallbackDriver { resolvedViaSystemUIThisStep = true }
            }
            // **見た木で無かったときだけ**消えたと数える: フォールバック(システム UI)で見つかっていた要素は、
            // 間引きでフォールバックを見ない周に主ドライバの木で見つからないだけなので、前の判断を持ち越す
            if candidate != nil || consultedFallback || fallbackDriver == nil || !lastFoundViaFallback {
                missingOnLastRead = candidate == nil
            }
            lastFoundViaFallback = candidate != nil ? fromFallbackDriver : lastFoundViaFallback
            if let (element, fallback) = candidate {
                found = true
                // id は画面に描かれないので occlusion-guard は掛からない(DSL 側が
                // occlusionGuard: false を立てる)
                let actual = assert == "idEquals" ? element.identifier
                    : (assert.hasPrefix("value") ? TypeReadback.assertedValue(of: element, in: snapshot.elements) : element.label)
                lastActual = actual
                lastElement = element
                lastElements = snapshot.elements
                lastScreen = snapshot.screen
                // 一致したテキスト。occlusion-guard には**実際に一致した文字列**を渡す
                // (textMatches の期待値は正規表現で、そのまま画面と照合しても意味がないため)
                let matched = LocatorResolver.matchedText(actual, expected: expected, assert: assert,
                                               normalization: step.textNormalization)
                if let expectedForGuard = matched {
                    // ロケータを label 指定していて実 label と不一致=部分一致で掴んだ疑い
                    let loose = step.locator?.label != nil && element.label != step.locator?.label
                    // フォールバックドライバ(システムUI/springboard)由来の要素は primary の座標系・
                    // スクショと食い違うためガードを掛けない(exist の fsnap 経路と同契約)。
                    if fromFallbackDriver {
                        resolvedElementThisStep = element
                        return .passed(fallback: fallback)
                    }
                    guardEvals.begin()
                    let guardStart = clock.now
                    if let flip = try await occlusionFlip(
                        element: element, expectedText: expectedForGuard,
                        elements: snapshot.elements, treeSource: treeSource, screen: snapshot.screen,
                        keyboardShown: KeyboardWait.isShown(snapshot), keyboard: snapshot.keyboardFrame,
                        looseMatch: loose, perStepGuard: step.occlusionGuard,
                        expectedIsUserText: true, app: snapshot.sessionBundleID, phase: &phase) {
                        guardEvals.recordRed(stage: visibilityEvalFacts.redStage.map { String(describing: $0) } ?? "none",
                                             ms: DurationConversion.milliseconds(clock.now - guardStart),
                                             judgedPicture: visibilityFailureThisStep != nil)
                        // 同じセレクタの別の一致で、値が同じ答えに合い文字が見えていれば緑(exist の `visibleOtherMatch` と同じ)
                        if let other = try await visibleOtherMatch(
                            of: step, besides: element, in: snapshot, treeSource: treeSource,
                            expectedIsUserText: true,
                            expectedText: { other in
                                let value = assert == "idEquals" ? other.identifier
                                    : (assert.hasPrefix("value") ? TypeReadback.assertedValue(of: other, in: snapshot.elements) : other.label)
                                return LocatorResolver.matchedText(value, expected: expected, assert: assert,
                                                                   normalization: step.textNormalization)
                            }, phase: &phase) {
                            resolvedElementThisStep = other
                            if guardCostExtended { noteCodesThisStep.insert(.guardRetaken) }
                            return .passed(fallback: fallback)
                        }
                        lastOcclusion = flip   // 覆われている: 可視化を待つ
                        staleUntilDeadline = nil
                    } else if guardFrameStaleThisEval, Date() < deadline {
                        // 絵が木に追いついていない = まだ整定していない(exists と同契約)
                        lastOcclusion = nil; visibilityFailureThisStep = nil
                        staleUntilDeadline = (element, fallback)
                    } else {
                        resolvedElementThisStep = element
                        if guardCostExtended { noteCodesThisStep.insert(.guardRetaken) }
                        return .passed(fallback: fallback)
                    }
                } else {
                    lastOcclusion = nil; visibilityFailureThisStep = nil   // 直近の観測はテキスト不一致 → 過去の occlusion 失敗は無効化
                }
            } else {
                lastOcclusion = nil; visibilityFailureThisStep = nil   // #5: 要素未発見 → 過去の occlusion 失敗を無効化(消失時に stale を返さない)
            }
            if Date() >= deadline {   // 初回照会後にここで離脱(timeout==0 も含む)
                // 失敗と決める前の延長の判定は `GuardDeadlineExtension.decide`(①撮り直し ②起動直後の門 ③ガード評価の所要。
                // 延ばす長さは deadline を作った式の再利用 = 新しい定数は置かない)
                let timeoutSeconds = step.timeout ?? tunables.defaultTimeout
                switch GuardDeadlineExtension.decide(
                    mayRetake: SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                            lastSnapshotMs: lastSnapshotMs,
                                                            commandTimeoutMs: commandTimeoutMs),
                    freshRetryArmable: freshRetry.canArm(ifSupported: driver.supportsCacheBypass),
                    firstFrameExtended: firstFrameExtended, firstFrameBlankObserved: firstFrameBlankObserved,
                    guardCostExtended: guardCostExtended, isFirstLook: guardEvals.isFirstLook,
                    hasLastOcclusion: lastOcclusion != nil, stepTimeoutSeconds: timeoutSeconds) {
                case .freshRetake:
                    _ = freshRetry.arm(ifSupported: driver.supportsCacheBypass)
                    continue
                case .firstFramePending:
                    firstFrameExtended = true
                    deadline = Date().addingTimeInterval(timeoutSeconds)
                    noteCodesThisStep.insert(.firstFramePending)
                    continue
                case .guardCost:
                    guardCostExtended = true
                    deadline = Date().addingTimeInterval(timeoutSeconds)
                    // 撮り直しが目的なので直近スクショの再利用を切る(sleep を経ないため下の
                    // `cachedScreenshot = nil` を通らない。切らないと同じ絵に同じ verdict が出る)
                    cachedScreenshot = nil
                    continue
                case .none:
                    break
                }
                break
            }
            start = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
            cachedScreenshot = nil   // 待機中に画面が変わり得る → 次周回は取り直す
        }
        if let lastOcclusion {   // 覆われ続けた
            if firstFrameExtended, firstFrameBlankObserved { noteCodesThisStep.insert(.firstFrameTimeout) }
            trace(.visibilityRounds, facts: guardEvals.facts)
            publishScreenStateAfterNotRendered()
            return lastOcclusion
        }
        // 締め切りまで絵が古いままだった: 素通り(exists と同契約)
        if let stale = staleUntilDeadline {
            resolvedElementThisStep = stale.element
            return .passed(fallback: stale.fallback)
        }
        let subject = assert == "idEquals" ? "id"
            : (assert.hasPrefix("value") ? "value" : "text")
        let relation = Self.textMismatchRelation(assert)
        if found, missingOnLastRead {
            return await vanishedAfterSeenFailure(step, subject: subject, lastActual: lastActual,
                                            lastSnapshot: lastSnapshot)
        }
        // 1度も見つからなかったときだけ、存在のアサーションと同じくアプリの XCUITest の木を1回照会する(DR-199)。in-app の木の id・
        // ラベルが XCUITest と違う形(マップの見出しの id = in-app `PlaceHeaderView` / XCUITest `PlaceHeaderTitle`)で、
        // 作成時(MCP = XCUITest)に書いた textIs が本番(inapp-boost)でだけ not found になった。値が期待に合い、見えていると
        // 確かめられたときだけ緑(見つかっただけ・値が違うだけでは結論を変えない = 失敗の文言は従来どおり)
        // idIs は照会しない: id は画面に描かれず可視性検証を切っている(DSL が occlusionGuard: false)ので採れないうえ、
        // 照会すると「可視性検証が無効なので照会しなかった」(xcuitest-tree-not-consulted)という誤った注記が付く
        if !found, assert != "idEquals", let consulted = try await appXCUITestTreeMatch(step: step, page: lastSnapshot, phase: &phase, matchedText: { element, tree in
            let value = assert.hasPrefix("value") ? TypeReadback.assertedValue(of: element, in: tree.elements) : element.label
            return LocatorResolver.matchedText(value, expected: expected, assert: assert,
                                               normalization: step.textNormalization)
        }) {
            resolvedElementThisStep = consulted
            noteCodesThisStep.insert(.foundInXCUITestTree)
            return .passed
        }
        let leftHint = found ? "" : (await lockOrLeftForegroundHint(lastSnapshot) ?? "")
        let coverHint = found ? "" : await notFoundCoverOrScopeHint(step, lastSnapshot, askFlutterDialog: leftHint.isEmpty)
        return found
            ? .failed(FailureTextLayout.composed(
                      "\(subject) \(relation): expected \"\(expected)\", actual \(Self.quotedActual(lastActual))"
                      // **どちらの規則なら一致したか**を必ず添える(ユーザー指示)。
                      // 「見えない差で落ちたのか、本当に違う文字列なのか」で次の一手が変わる
                      + LocatorResolver.normalizationVerdict(actual: lastActual, expected: expected,
                                                  assert: assert)
                      + LocatorResolver.dateFormatMismatchHint(actual: lastActual, expected: expected, assert: assert)
                      + Self.fieldValueHint(assert: assert, element: lastElement),
                      Self.maskedValueHint(assert: assert, element: lastElement.map { TypeReadback.assertedValueSource(of: $0, in: lastElements) }),
                      coveringHintNoted(element: lastElement, elements: lastElements, screen: lastScreen),
                      Self.webViewPathHint(lastSnapshot, precedingTapWasWeb: lastTapTarget?.web == true),
                      tapDiagnosisHint(lastSnapshot?.elements)))
            : failed(.notFound, FailureTextLayout.composed(
                "element not found: \(step.locatorSummary)",
                Self.truncationAndKeyboardHint(lastSnapshot, step: step, keyboardFree: lastKeyboardFreeSnapshot),
                tapDiagnosisHint(lastSnapshot?.elements),
                Self.webViewPathHint(lastSnapshot, precedingTapWasWeb: lastTapTarget?.web == true),
                leftHint,
                coverHint))
    }

    /// value 系の検証が secure の欄(型 `secureTextField`、または `TypeReadback.readsAsUndeclaredMask`)に当たったときの事実と対処。
    /// OS は secure の欄の値を伏せ字でしか返さない = 入力した文字列とは比べられない。該当しなければ空
    static func maskedValueHint(assert: String, element: ElementInfo?) -> String {
        guard assert.hasPrefix("value"), let element else { return "" }
        let fact: String
        if TypeReadback.isMaskedInput(element) {
            fact = "this is a secure field: its value can only be read masked"
        } else if TypeReadback.readsAsUndeclaredMask(element, value: element.value) {
            fact = "this field reads only as mask dots, as a password field does"
        } else {
            return ""
        }
        return " (\(fact), so it cannot be compared with the typed text)"
            + FailureTextLayout.remedyLine("Check the length with the masked value (for example valueIs(\"••••\")),"
                                           + " or check what the app shows for it (an echo label)")
    }

    /// secure の欄(`TypeReadback.isMaskedInput`)への否定の value* / text* の検証(`valueIsNot`・`valueContainsNot`・`textIsNot` 等。空判定は除く)を
    /// 比べられないとして断る文(DR-302)。該当の判定は `TypeReadback.maskedNegativeIncomparable`。該当しなければ nil
    static func maskedNegativeRefusal(assert: String, expected: String?, actual: String?, element: ElementInfo?) -> String? {
        guard let element, TypeReadback.maskedNegativeIncomparable(
            assert: assert, expected: expected, actual: actual, element: element) else { return nil }
        let subject = assert.hasPrefix("value") ? "value" : "text"
        let fact = TypeReadback.isMaskedInput(element)
            ? "this is a secure field, its value can only be read masked"
            : "this field reads only as mask dots, as a password field does"
        return "\(subject) cannot be compared (\(assert)): \(fact), so it cannot be compared with the typed text"
            + FailureTextLayout.remedyLine("Check the length with the masked value (for example valueIs(\"••••\")),"
                                           + " or check what the app shows for it (an echo label)")
    }

    /// text 系の検証が、ラベルを持たず値だけを持つ入力欄に当たったときの事実(Android の入力欄は
    /// `textField value="…"` で label が無く、text 系は label を・value 系は value を読む = 実値は「(no value)」になる)。
    /// 合否は変えない。secure 欄は値が伏せ字なので言わない。該当しなければ空
    static func fieldValueHint(assert: String, element: ElementInfo?) -> String {
        guard assert != "idEquals", !assert.hasPrefix("value"),
              let element, TypeReadback.isTextInput(element), !TypeReadback.isMaskedInput(element),
              element.label?.isEmpty ?? true,
              let value = element.value, !value.isEmpty else { return "" }
        return " (this field has no label; its value is \"\(value)\" — to check what the field holds, use valueIs/valueContains instead of the text assertions)"
    }

    /// 失敗文の実値。値の無い要素を `"nil"` と書くと欄に「nil」と入っているように読める
    static func quotedActual(_ actual: String?) -> String {
        actual.map { "\"\($0)\"" } ?? "(no value)"
    }

    /// executeAssertTextComparison の失敗文言用: 期待した関係のどれに反したかを表す語尾。
    /// 純粋関数(判定ロジックとは無関係。単体テストしやすいよう分離)。
    private static func textMismatchRelation(_ assert: String) -> String {
        switch assert {
        case "textContains": return "does not contain"
        case "textMatches": return "does not match (regex)"
        case "textStartsWith", "valueStartsWith": return "does not start with"
        case "textEndsWith", "valueEndsWith": return "does not end with"
        case "textMatchesDateFormat", "valueMatchesDateFormat":
            return "does not match the date format"
        case "valueContains": return "does not contain"
        case "valueMatches": return "does not match (regex)"
        default: return "does not equal"
        }
    }

    private func executeAssertNotExists(step: FlowStep,
                                        phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        // `notExist(scroll:)` の内蔵探索(exist(scroll:) と対だが判定は逆: 見つかったら即失敗)。
        // これは**空間**の判定(スクロールして探しても無いか)で、下のポーリングは**時間**の判定
        // (現在のビューポートから消えるのを待つ)。前者が「無い」で終わっても、消滅アニメーションの
        // 途中(ツリーにはまだ残っている)ことがあるため後者を差し替えず両方通す
        // **Android でこのシナリオが止めたままなら探索に入らない**: 始点の木はランチャーで、探索は1本も払わず「別のアプリの画面」と断った。
        // 止めたアプリの要素が無いのは事実なので、`scroll:` なしと同じく前面の木で判定して注記で通す(`AbsenceStep.readAnotherApp`)。ランチャーを払わないのも正しい
        let searchesBeforePolling = !(isAndroid && appUnderTestStopped)
        if searchesBeforePolling, step.direction != nil, step.locator != nil {
            // **拾い直しは掛けない**: 見つからないのが期待値なので、逆走査は丸損になる
            let result = try await runScrollSearch(step: step, recoverOnMiss: false, phase: &phase)
            scrollSearchNote = recordedScrollSearchNote(result)
            guard !result.found else { return .failed(Self.scrollFoundMessage(step)) }
            // 払う前の断り(素のラベルが無く同じ文字の id が在る)は探索していない。断りの文をそのまま返す(払いの上限の句を足さない)
            if let refusal = result.immediateRefusal, !ScrollSearchVerdict.searchStoppedWithoutLooking(result) {
                return failedWithoutKind(refusal)
            }
            // アプリが落ちた・前面を離れて止まった探索は「無い」を確かめていない(別アプリの木で無いと言うと誤った緑)
            if ScrollSearchVerdict.searchStoppedWithoutLooking(result) {
                return failedWithoutKind(await scrollSearchFailureMessage(step, result))
            }
            // **`!result.found` を成功材料にしない**: scrollFrame が解決できず1本も振らずに
            // 打ち切った場合も found=false になるが、それは「無いことを確認した」ではなく
            // 探索していない。exist 側(executeAssertExists)と同じく
            // scrollNotFoundMessage 経由の文言でその場に失敗させる
            if result.scrollFrameMissing {
                return failed(.notFound, await scrollSearchFailureMessage(step, result))
            }
            // **探索中に上限で切り詰められていたら「無い」を結論にしない**(同じ理由。
            // `truncatedDuringSearch` の注記だけでは**検証は通ってしまう**)。通り過ぎた
            // 画面の木はもう手元に無いので、ここは撮り直しでは救えない = その場で判定不能にする
            if result.maxTruncatedDuringSearch > 0 {
                return failedWithoutKind(Self.undecidableTruncationMessage(
                    "absence", step: step,
                    evidence: "the tree hit the element limit during the scroll search"
                        + " (\(result.maxTruncatedDuringSearch) element(s) were omitted in at"
                        + " least one round)"))
            }
            // **探索が「見ていない」と言える形は「無い」を結論にしない**(枠なしの払いが同じ軸の容器を動かせない・別の容器だけを送り切った・
            // 画面の大きさが変わった)。事実は文に書く(「環境のせい」等の帰属は置かない)。払いの上限・読み飛ばしの疑いは赤にせず注記だけ足す(量れない材料で赤にしない)
            let hasScrollFrame = step.scrollFrame != nil || step.scrollFrameRect != nil
            var judged = result
            if case .textlessRowsPassed(let rows)? = ScrollSearchVerdict.absenceUnverified(judged, hasScrollFrame: hasScrollFrame) {
                let message = await absenceUnverifiedMessage(step, result, .textlessRowsPassed(rows))
                guard let reread = try await rereadPassedRows(step: step, result: result, rows: rows, phase: &phase) else {
                    return failedWithoutKind(message)
                }
                if reread.found { return .failed(Self.scrollFoundMessage(step)) }
                // 読み直せたのは飛び越しだけ。上限切れ・別の容器・一覧を送れなかった形は、前向きの結果のまま下で見る
                judged.passedTextlessRows = []; judged.contentSkipped = false
                scrollSearchNote = [scrollSearchNote, reread.note].compactMap { $0 }.joined(separator: " / ")
            }
            if let unverified = ScrollSearchVerdict.absenceUnverified(judged, hasScrollFrame: hasScrollFrame) {
                return failedWithoutKind(await absenceUnverifiedMessage(step, judged, unverified))
            }
            if let caveat = Self.absenceCaveatNote(ScrollSearchVerdict.absenceCaveats(judged, hasScrollFrame: hasScrollFrame),
                                                   remedy: ScrollFrameRemedy(searching: step)) {
                scrollSearchNote = [scrollSearchNote, caveat].compactMap { $0 }.joined(separator: " / ")
            }
        }
        // 「消えるまで待つ」。初回で不在なら即 pass、在るならタイムアウトまで消滅を待つ。
        // 可視性(occlusion)は見ない: ツリーから消えたことが唯一の判定。
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        // 否定形を通す前の確認は1周だけ(上の continue が deadline 検査を飛ばすため)
        var passConfirmed = false
        var backoff = PollBackoff()
        var lastElements: [ElementInfo] = []   // 失敗文言の tapDiagnosisHint 用
        var lastResolved: ElementInfo?         // 失敗文言の覆いの名指し用(最後の読みで在った要素)
        var lastScreen = FTRect(x: 0, y: 0, width: 0, height: 0)
        // 一度でも上限に当たったら、この検証の残りは**最初から天井で撮る**(needsCeiling)
        var needsCeiling = false
        while true {
            let start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            noteEmptyWebView(snapshot)
            var resolved = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            // **見つからないのは上限で間引かれたからかもしれない**。切り詰められた木で
            // 不在に見えたときだけ天井まで上げて撮り直す(retakenAtElementLimitCeiling)
            if resolved == nil, snapshot.truncatedCount > 0, !needsCeiling {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
                resolved = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            }
            lastElements = snapshot.elements
            lastResolved = resolved?.0
            if let resolved { noteAbsenceMatch(resolved.1 ?? step.locator) }
            lastScreen = snapshot.screen
            if resolved == nil, EmptyTreeAbsence.isEmpty(snapshot) {
                if Date() >= deadline {
                    if SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                    lastSnapshotMs: lastSnapshotMs,
                                                    commandTimeoutMs: commandTimeoutMs),
                       freshRetry.arm(ifSupported: driver.supportsCacheBypass) {
                        continue
                    }
                    return failedWithoutKind(Self.emptyTreeAbsenceMessage("absence", step: step, last: snapshot,
                                                                           systemUIWaited: noteCodesThisStep.contains(.waitedForSystemUI),
                                                                           inFront: await xcuitestTreeInFrontOfEmptyTree(snapshot)))
                }
                let waitStart = clock.now
                try await Task.sleep(for: backoff.nextDelay())
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                continue
            }
            if resolved == nil {
                // **不在を見た周でだけ評価する**(実測)。毎周だと 400 要素の
                // ブラウザ画面で 11.9ms/回(debug)を全ポーリングぶん払う —— 見えている
                // 要素があった周の木は結論に使われないので、測る意味が無い
                noteUnderreportedTree(snapshot)
                // 天井でも切り詰められている = 「無い」と「送られていない」を分けられない。
                // ここで pass を返すのが掃討した誤った成功そのもの
                if snapshot.truncatedCount > 0 {
                    return failedWithoutKind(Self.undecidableTruncationMessage(
                        "absence", step: step,
                        evidence: Self.ceilingTruncationEvidence(snapshot)))
                }
                // **不在は古い木でも成立する**(要素が現れた直後はキャッシュが追いつかない)ので、
                // 通す前にキャッシュを捨てて1周だけ確かめる。ここを省くと誤った成功になる。
                // `continue` は deadline 検査を飛ばすため、**確認は1周だけ**が無限ループを
                // 防ぐ不変条件になっている。AssertFreshRetry の予算だけに頼らず局所でも止める
                // (予算側が壊れたときの症状が「失敗」でなく「ハング」になるのを避ける)
                if !passConfirmed,
                   freshRetry.confirmPass(ifSupported: driver.supportsCacheBypass) {
                    passConfirmed = true
                    continue
                }
                // primary で不在 = pass だが、inapp-boost モードではシステム UI(別プロセスのダイアログ)が
                // primary の snapshot に映らない。不在を確定する側でだけ fallbackDriver を1回照会する
                // (pass 経路の固定費 1 回のみ。miss 毎に払う exists 側の間引きとは事情が逆)
                if let inSystemUI = try await systemUIMatch(step: step, typeOnlyInAlertsOnly: false, phase: &phase) {
                    noteAbsenceMatch(inSystemUI.usedFallback ?? step.locator)
                    if Date() >= deadline {
                        return .failed("element still exists (system UI): \(step.locatorSummary)")
                    }
                    let waitStart = clock.now
                    try await Task.sleep(for: backoff.nextDelay())
                    phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                    continue
                }
                // スコープの容器が in-app の木で空の形だけ、XCUITest の木にも居ないことを確かめる(DR-199)。
                // 居れば不在を結論せず、他の「まだ在る」と同じく締め切りまで待つ。答えられなければ従来どおり(注記だけ残る)
                let consulted = await scopedAbsenceConsult(step: step, snapshot: snapshot, phase: &phase)
                if consulted == .stillThere || consulted == .hiddenByKeypad {
                    if Date() >= deadline {
                        if consulted == .hiddenByKeypad {
                            return failedWithoutKind("cannot decide absence: \(step.locatorSummary) — the in-app tree shows nothing under"
                                + " its scope container, and in XCUITest \(KeypadPopover.fact)."
                                + FailureTextLayout.remedyLine(KeypadPopover.remedy))
                        }
                        return .failed("element still exists (in the app's XCUITest tree; the in-app tree shows nothing under its scope container): "
                                       + "\(step.locatorSummary) (timeout \(FTSeconds.format(step.timeout ?? tunables.defaultTimeout))s)")
                    }
                    let waitStart = clock.now
                    try await Task.sleep(for: backoff.nextDelay())
                    phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                    continue
                }
                await noteAbsenceBehindModal(snapshot, step: step)
                return .passed
            }
            if Date() >= deadline {
                // 失敗と決める前に、キャッシュを捨てた1周だけ確かめる(AssertFreshRetry)
                if SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                lastSnapshotMs: lastSnapshotMs,
                                                commandTimeoutMs: commandTimeoutMs),
                   freshRetry.arm(ifSupported: driver.supportsCacheBypass) {
                    continue
                }
                break
            }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        return .failed("element still exists: \(step.locatorSummary) (timeout \(FTSeconds.format(step.timeout ?? tunables.defaultTimeout))s)"
                       + coveredStillExistsHint(lastResolved, in: lastElements, screen: lastScreen)
                       + tapDiagnosisHint(lastElements))
    }

    /// 在り続けた要素が、塗り順の本物の木で手前の要素に覆われているなら名指す(`exist` に注記 `covered-by-front-element` が付くのと
    /// 同じ判定。人には見えないが木には在る = notExist は「木に無い」を確かめる)。塗り順の無い木では言わない(推測しない)
    func coveredStillExistsHint(_ element: ElementInfo?, in elements: [ElementInfo], screen: FTRect) -> String {
        guard let element, paintOrderIsReal(elements),
              case .tooThin(_, _, let cover)? = TapTargetGeometry.coveredTouch(
                for: element, in: elements, screen: screen, inferring: true, scale: driver.pointScale, zIsPaintOrder: true)
        else { return "" }
        let label = cover.identifier.map { "#\($0)" } ?? cover.label.map { "\"\($0)\"" } ?? cover.type
        return " (it is still in the tree although \(label) covers it, so a person cannot see it; notExist checks the tree,"
            + " not what is drawn)"
    }

    private func executeAssertNegativeTextComparison(
        _ assert: String, step: FlowStep,
        phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        // 否定・空判定は occlusion-guard を掛けない(「見えていないこと」は画面照合できない)。
        // 要素自体は在ることが前提で、タイムアウトまでテキストの変化を待つ
        // Empty 系だけが期待値を取らない(それ以外で未指定なら空文字と比べて必ず落ちる)
        if !assert.hasSuffix("IsEmpty"), !assert.hasSuffix("IsNotEmpty"),
           step.expected == nil {
            return .skipped("expected was not specified")
        }
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        // 否定形を通す前の確認は1周だけ(上の continue が deadline 検査を飛ばすため)
        var passConfirmed = false
        var backoff = PollBackoff()
        var found = false
        var lastActual: String?
        // 最後の周回で要素が木に無かったか(vanishedAfterSeenFailure)
        var missingOnLastRead = false
        var lastElement: ElementInfo?
        var lastElements: [ElementInfo] = []
        var lastScreen = FTRect(x: 0, y: 0, width: 0, height: 0)
        // **lastElements とは別に持つ**: あちらは lastElement と対で coveringHint が ref を引くため、
        // 見つかった周のものでなければならない。こちらは木の同一性だけを見るので毎周更新する
        var lastSeenElements: [ElementInfo] = []
        /// 失敗文言に切り詰めを添えるための直近の観測
        var lastSnapshot: SnapshotResponse?
        // 一度でも上限に当たったら以後は最初から天井で撮る(exists と同じ latch)
        var needsCeiling = false
        while true {
            let start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            noteEmptyWebView(snapshot)
            // **要素は在ることが前提の経路**: 未発見のときだけ撮り直す(exists 側 331〜334行と同じ型)。
            // 発見済みで値の変化を待っている周には不要
            if snapshot.truncatedCount > 0, !needsCeiling,
               LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) == nil {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
            }
            var resolvedNow = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            if resolvedNow == nil, let scoped = await resolveScopedViaXCUITestTree(step: step, snapshot: &snapshot, phase: &phase) {
                resolvedNow = (scoped.element, scoped.usedFallback)
            }
            lastSeenElements = snapshot.elements
            lastSnapshot = snapshot
            missingOnLastRead = resolvedNow == nil
            if let (element, fallback) = resolvedNow {
                found = true
                let actual = assert.hasPrefix("value") ? TypeReadback.assertedValue(of: element, in: snapshot.elements) : element.label
                lastActual = actual
                lastElement = element
                lastElements = snapshot.elements
                lastScreen = snapshot.screen
                if let refusal = Self.maskedNegativeRefusal(assert: assert, expected: step.expected, actual: actual,
                                                            element: assert.hasPrefix("value") ? TypeReadback.assertedValueSource(of: element, in: snapshot.elements) : element) {
                    return .failed(refusal)
                }
                let satisfied = LocatorResolver.negativeAssertSatisfied(
                    assert, actual: actual, expected: step.expected,
                    normalization: step.textNormalization)
                if satisfied {
                    // 否定形の成立は古い値でも起きる(変わる前の値が条件を満たす)。
                    // 通す前にキャッシュを捨てて1周だけ確かめる(局所ガードの理由も notExists と同じ)
                    if !passConfirmed,
                       freshRetry.confirmPass(ifSupported: driver.supportsCacheBypass) {
                        passConfirmed = true
                        continue
                    }
                    resolvedElementThisStep = element
                    if TypeReadback.negativeTextAssertIgnoresValue(assert: assert, element: element,
                                                                   value: TypeReadback.assertedValue(of: element, in: snapshot.elements)) {
                        noteCodesThisStep.insert(.textAssertIgnoredValue)
                    }
                    return .passed(fallback: fallback)
                }
            }
            if Date() >= deadline {
                // 失敗と決める前に、キャッシュを捨てた1周だけ確かめる(AssertFreshRetry)
                if SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                lastSnapshotMs: lastSnapshotMs,
                                                commandTimeoutMs: commandTimeoutMs),
                   freshRetry.arm(ifSupported: driver.supportsCacheBypass) {
                    continue
                }
                break
            }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        guard found else {
            let coverHint = await notFoundCoverOrScopeHint(step, lastSnapshot, askFlutterDialog: true)
            return failed(.notFound, FailureTextLayout.composed(
                "element not found: \(step.locatorSummary)",
                Self.truncationAndKeyboardHint(lastSnapshot, step: step, keyboardFree: lastKeyboardFreeSnapshot),
                tapDiagnosisHint(lastSeenElements),
                coverHint))
        }
        let subject = assert.hasPrefix("value") ? "value" : "text"
        if missingOnLastRead {
            return await vanishedAfterSeenFailure(step, subject: subject, lastActual: lastActual,
                                            lastSnapshot: lastSnapshot)
        }
        let coverHint = coveringHintNoted(element: lastElement, elements: lastElements, screen: lastScreen)
        let diagnosis = tapDiagnosisHint(lastSeenElements)
        switch assert {
        case "textIsEmpty", "valueIsEmpty":
            return .failed(FailureTextLayout.composed("\(subject) is not empty: actual \(Self.quotedActual(lastActual))",
                                                      coverHint, diagnosis))
        case "textIsNotEmpty", "valueIsNotEmpty":
            return .failed(FailureTextLayout.composed("\(subject) is empty: \(step.locatorSummary)", coverHint, diagnosis))
        default:
            // 否定の種類ごとに何が成立してしまったのかを書く(「条件不成立」だけだと
            // 期待値のどの関係で引っかかったのか読めない)
            let expected = step.expected ?? ""
            let relation = Self.negativeAssertViolationRelation(assert, expected: expected)
            return .failed(FailureTextLayout.composed("\(subject) \(relation): actual \(Self.quotedActual(lastActual))",
                                                      coverHint, diagnosis))
        }
    }

    /// executeAssertNegativeTextComparison の失敗文言用: `*Not` 系のどの関係が成立してしまったか。
    /// 純粋関数(判定ロジックとは無関係。単体テストしやすいよう分離)。
    private static func negativeAssertViolationRelation(_ assert: String, expected: String) -> String {
        switch assert {
        case "textContainsNot", "valueContainsNot": return "contains \"\(expected)\""
        case "textStartsWithNot", "valueStartsWithNot":
            return "starts with \"\(expected)\""
        case "textEndsWithNot", "valueEndsWithNot": return "ends with \"\(expected)\""
        case "textMatchesNot", "valueMatchesNot":
            return "matches the regex \"\(expected)\""
        default: return "equals it"
        }
    }

    private func executeAssertEnabledDisabled(
        _ assert: String, step: FlowStep,
        phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        let wantEnabled = assert == "enabled"
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        var backoff = PollBackoff()
        var found = false
        /// 失敗文言に切り詰めを添えるための直近の観測
        var lastSnapshot: SnapshotResponse?
        // 一度でも上限に当たったら以後は最初から天井で撮る(exists と同じ latch)
        var needsCeiling = false
        while true {
            let start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 見つからないのは上限で間引かれたからかもしれない(exists 側 331〜334行と同じ型)
            if snapshot.truncatedCount > 0, !needsCeiling,
               LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) == nil {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
            }
            var resolvedHere = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            if resolvedHere == nil, let scoped = await resolveScopedViaXCUITestTree(step: step, snapshot: &snapshot, phase: &phase) {
                resolvedHere = (scoped.element, scoped.usedFallback)
            }
            lastSnapshot = snapshot
            if let (element, fallback) = resolvedHere {
                found = true
                if element.enabled == wantEnabled {
                    resolvedElementThisStep = element
                    return .passed(fallback: fallback)
                }
            }
            if Date() >= deadline {
                // 失敗と決める前に、キャッシュを捨てた1周だけ確かめる(AssertFreshRetry)
                if SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                lastSnapshotMs: lastSnapshotMs,
                                                commandTimeoutMs: commandTimeoutMs),
                   freshRetry.arm(ifSupported: driver.supportsCacheBypass) {
                    continue
                }
                break
            }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        let coverHint = found ? "" : await notFoundCoverOrScopeHint(step, lastSnapshot, askFlutterDialog: true)
        return found
            ? .failed("the element is \(wantEnabled ? "disabled" : "enabled"): \(step.locatorSummary)")
            : failed(.notFound, FailureTextLayout.composed(
                "element not found: \(step.locatorSummary)",
                Self.truncationAndKeyboardHint(lastSnapshot, step: step, keyboardFree: lastKeyboardFreeSnapshot),
                coverHint))
    }

    /// キーボード開閉はアニメーションを伴うため単発チェックはフレークする → notExists と同じ
    /// 「状態が変わるまで待つ」ポーリング。ロケータは無いので resolve は挟まず、
    /// snapshot.keyboardShown を直接見る。captureKeyboardStateOnNextSnapshot() は毎周回立て直す
    /// (Android は1回の snapshot でしか有効でないフラグのため。iOS は no-op)。
    /// **nil(不明)を非表示と解釈しない** — Android の旧ブリッジ/フラグ未着火を「非表示」の
    /// 偽成功にすり替えると、キーボードが実際は開いたままでも keyboardIsNotShown が通ってしまう
    private func executeAssertKeyboardShown(
        _ assert: String, step: FlowStep,
        phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        let wantShown = assert == "keyboardShown"
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        // 否定形を通す前の確認は1周だけ(上の continue が deadline 検査を飛ばすため)
        var passConfirmed = false
        var backoff = PollBackoff()
        var lastShown: Bool?
        while true {
            driver.captureKeyboardStateOnNextSnapshot()
            let start = clock.now
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 画面の外の矩形(隠れた・最小化したキーボード)を「出ている」と読まない(KeyboardWait.shownState)
            // テンキーの吹き出しは `.keyboard` を申告しないが、キーは画面に出ている(`KeypadPopover`)
            lastShown = KeypadPopover.hidesApp(snapshot) ? true : KeyboardWait.shownState(snapshot)
            if lastShown == wantShown {
                // **否定側(keyboardIsNotShown)だけ**通す前に確かめる。閉じたと読めた木が
                // 古いと、開いたままのキーボードを「閉じている」と通す。肯定側は
                // 「開くのを待つ」用途なので古い木では一致せずポーリングが続く
                if !wantShown, !passConfirmed,
                   freshRetry.confirmPass(ifSupported: driver.supportsCacheBypass) {
                    passConfirmed = true
                    continue
                }
                return .passed
            }
            if Date() >= deadline {
                // 失敗と決める前に、キャッシュを捨てた1周だけ確かめる(AssertFreshRetry)
                if SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                lastSnapshotMs: lastSnapshotMs,
                                                commandTimeoutMs: commandTimeoutMs),
                   freshRetry.arm(ifSupported: driver.supportsCacheBypass) {
                    continue
                }
                break
            }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        guard lastShown != nil else {
            return failedWithoutKind("cannot determine the keyboard state (the snapshot carried no keyboard report)")
        }
        return .failed(wantShown
            ? "keyboard is not shown (timeout \(FTSeconds.format(step.timeout ?? tunables.defaultTimeout))s)"
            : "keyboard is still shown (timeout \(FTSeconds.format(step.timeout ?? tunables.defaultTimeout))s)")
    }

    private func executeAssertChecked(
        _ assert: String, step: FlowStep,
        phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let clock = ContinuousClock()
        // 状態の読み方は CheckStateReading(value からオフも確定させる)。
        // 「状態が違う」と「見つからない」を別メッセージにするのは enabled と同じ規律
        let wantChecked = assert == "checked"
        var lastState: CheckState = .unknown
        var lastClassification: VisionClassifier.Classification?
        /// 直近の読みで絵を分類器へ渡さなかった理由(`CheckStateImageEligibility`)
        var lastImageRefusal: CheckStateImageEligibility.Refusal?
        // 学習の待ちは DeadlineExclusion で締め切りから引かれる。ステップの待ち予算はその後から数える
        let classifier = await loadedVisionClassifier(CheckStateClassifier.name)
        // 優先はステップ指定(DSL の `prefer:`)> 実行プロファイル
        let prefersClassifier = step.preferCheckStateClassifier ?? preferCheckStateClassifier
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let stepStart = clock.now
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var lastSnapshotMs = 0
        var backoff = PollBackoff()
        var found = false
        /// 失敗文言に切り詰めを添えるための直近の観測
        var lastSnapshot: SnapshotResponse?
        // 一度でも上限に当たったら以後は最初から天井で撮る(exists と同じ latch)
        var needsCeiling = false
        var retakeDelays = checkStateRetakeDelays[...]
        /// 直近の読みで、撮り直しても分類器と割れたままだったときの a11y の答え
        var disagreeingAccessibility: CheckState?
        while true {
            let start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            if let injectedDelay = SlowSnapshotInjection.delay() { try await Task.sleep(for: injectedDelay) }
            let snapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += snapshotMs
            lastSnapshotMs = snapshotMs
            if Double(snapshotMs) / 1000 > (step.timeout ?? tunables.defaultTimeout) {
                noteCodesThisStep.insert(.slowSnapshot)
            }
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 見つからないのは上限で間引かれたからかもしれない(exists 側 331〜334行と同じ型)
            if snapshot.truncatedCount > 0, !needsCeiling,
               LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) == nil {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
            }
            var resolvedHere = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            if resolvedHere == nil, let scoped = await resolveScopedViaXCUITestTree(step: step, snapshot: &snapshot, phase: &phase) {
                resolvedHere = (scoped.element, scoped.usedFallback)
            }
            lastSnapshot = snapshot
            if let (matched, fallback) = resolvedHere {
                found = true
                // 状態を持たない行は中の部品で、状態を持たない文字は包む部品で判定する(`RowStatePart`)。掴んだ要素は一致した行のまま
                let element = RowStatePart.inner(of: matched, in: snapshot.elements, isAndroid: isAndroid)
                    ?? RowStatePart.outer(of: matched, in: snapshot.elements, isAndroid: isAndroid) ?? matched
                let accessibilityState = checkState(of: element, step: step)
                var state = accessibilityState
                lastClassification = nil
                lastImageRefusal = nil
                disagreeingAccessibility = nil
                if classifier != nil, prefersClassifier || state == .unknown {
                    lastImageRefusal = CheckStateImageEligibility.refusal(
                        for: element, in: snapshot.elements, screen: snapshot.screen,
                        explicitClassifier: step.preferCheckStateClassifier == true)
                }
                if let classifier, prefersClassifier || state == .unknown, lastImageRefusal == nil {
                    if let result = await classifyCheckState(element, in: snapshot.elements, screen: snapshot.screen,
                                                                keyboardShown: KeyboardWait.isShown(snapshot),
                                                                with: classifier, phase: &phase) {
                        state = result.state
                        lastClassification = result.classification
                        noteCodesThisStep.insert(.checkStateClassified)
                        // **割れたら緑でも赤でも決めない**: 絵は木より遅れる(前のシナリオの画面が返ることがある)ので、撮り直して読み直す。
                        // 待ちは締め切りの判定より先 = 古い絵の答えで緑にも赤にもしない。尽きたら分類器の答えを採るが、
                        // **割れたままの緑はステップに `prefer: .classifier` が書いてあるときだけ**(a11y が信用できない部品のための指定。DR-369)
                        if accessibilityState != .unknown, state != .unknown, state != accessibilityState {
                            if let delay = retakeDelays.popFirst() {
                                let waitStart = clock.now
                                try await Task.sleep(for: .milliseconds(Int(delay * 1000)))
                                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                                continue
                            }
                            noteCodesThisStep.insert(.checkStateDisagreed)
                            if step.preferCheckStateClassifier != true { disagreeingAccessibility = accessibilityState }
                        }
                    } else if classifierFailureThisStep != nil {
                        // 答えを使わなかった = a11y の読みのまま判定する
                        noteCodesThisStep.insert(.checkStateClassifierFailed)
                    }
                }
                lastState = state
                if state != .unknown { observedCheckedThisStep = true }
                // 状態を報告しない要素への checkIsOFF は通す(Shirates と同じ。run 終了時の警告が拾う)
                // 絵に写っていない要素の「報告なし」は OFF と言えない(分類器が見ていれば答えが出ていた)
                let unseen = state == .unknown && lastImageRefusal?.isHidden == true
                let satisfied = wantChecked ? state == .on : (state == .off || (state == .unknown && !unseen))
                if satisfied, disagreeingAccessibility == nil {
                    resolvedElementThisStep = matched
                    return .passed(fallback: fallback)
                }
            }
            if Date() >= deadline {
                // 失敗と決める前に、キャッシュを捨てた1周だけ確かめる(AssertFreshRetry)
                if SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart),
                                                lastSnapshotMs: lastSnapshotMs,
                                                commandTimeoutMs: commandTimeoutMs),
                   freshRetry.arm(ifSupported: driver.supportsCacheBypass) {
                    continue
                }
                break
            }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        let classifierError = visionClassifierErrors[CheckStateClassifier.name] ?? classifierFailureThisStep
        let coverHint = found ? "" : await notFoundCoverOrScopeHint(step, lastSnapshot, askFlutterDialog: true)
        let refusalWhileUnknown = lastState == .unknown ? lastImageRefusal : nil
        return found
            ? .failed((refusalWhileUnknown.map {
                          Self.checkStateFailureWithoutImage($0, locator: step.locatorSummary, isAndroid: isAndroid)
                      } ?? Self.checkStateFailure(lastState, locator: step.locatorSummary,
                                                 classification: lastClassification, classifierError: classifierError,
                                                 disagreeingAccessibility: disagreeingAccessibility, isAndroid: isAndroid))
                      + tapDiagnosisHint(lastSnapshot?.elements))
            : failed(.notFound, FailureTextLayout.composed(
                "element not found: \(step.locatorSummary)",
                Self.truncationAndKeyboardHint(lastSnapshot, step: step, keyboardFree: lastKeyboardFreeSnapshot),
                coverHint))
    }

    /// imageIs(Shirates Vision の DefaultClassifier): 掴んだ要素の枠で切った画像の1位のラベル
    /// (短いラベル)が期待値を含むか。**見本が無い・期待値のラベルの見本が無いときはポーリングせず落とす**
    /// (待っても答えが変わらない)
    private func executeAssertImageIs(step: FlowStep,
                                      phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        let expected = step.expected ?? ""
        if FindImage.isBlankName(expected) {
            markFailure(.argumentRejected)
            return .failed(FindImage.blankNameRefusal(command: "imageIs", name: expected))
        }
        let classifier = await loadedVisionClassifier(DefaultClassifier.name)
        guard let classifier else {
            let folder = "vision/classifiers/\(DefaultClassifier.name)"
            if let error = visionClassifierErrors[DefaultClassifier.name] {
                return .failed("imageIs could not use \(DefaultClassifier.name): \(error)")
            }
            return .failed("imageIs needs sample images in \(folder)/<label folder>/ (at least two labels); none were found")
        }
        guard classifier.labels.contains(where: { DefaultClassifier.matches(label: $0, expected: expected) }) else {
            return .failed("no sample images in \(DefaultClassifier.name) are labeled \"\(expected)\""
                + " (labels: \(classifier.labels.map(VisionClassifier.shortLabel).sorted().joined(separator: ", ")))")
        }
        let clock = ContinuousClock()
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        var backoff = PollBackoff()
        var found = false
        var lastClassification: VisionClassifier.Classification?
        var lastSnapshot: SnapshotResponse?
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        var needsCeiling = false
        while true {
            let start = clock.now
            if needsCeiling { driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling) }
            var snapshot = try await assertionSnapshot(&freshRetry)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            try await dismissInterruption(in: &snapshot, phase: &phase)
            var resolved = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            if resolved == nil, snapshot.truncatedCount > 0, !needsCeiling {
                needsCeiling = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: freshRetry.lastReadBypassed, phase: &phase)
                resolved = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            }
            lastSnapshot = snapshot
            if let (element, fallback) = resolved {
                found = true
                lastClassification = await classifyElementImage(element, screen: snapshot.screen,
                                                                keyboardShown: KeyboardWait.isShown(snapshot),
                                                                with: classifier, phase: &phase)
                if let label = lastClassification?.label, DefaultClassifier.matches(label: label, expected: expected) {
                    resolvedElementThisStep = element
                    return .passed(fallback: fallback)
                }
            }
            if Date() >= deadline {
                // 失敗と決める前に、キャッシュを捨てた1周だけ確かめる(AssertFreshRetry)
                if freshRetry.arm(ifSupported: driver.supportsCacheBypass) { continue }
                break
            }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        guard found else {
            let coverHint = await notFoundCoverOrScopeHint(step, lastSnapshot, askFlutterDialog: true)
            return failed(.notFound, FailureTextLayout.composed(
                "element not found: \(step.locatorSummary)", Self.truncationHint(lastSnapshot), coverHint))
        }
        guard let lastClassification else {
            if let classifierFailureThisStep {
                return .failed("imageIs could not use \(DefaultClassifier.name): \(classifierFailureThisStep): \(step.locatorSummary)")
            }
            return .failed("the element image could not be classified (screenshot or crop failed): \(step.locatorSummary)")
        }
        var variantHint = ""
        if let variantName, let root = visionClassifierProjectRoot,
           let hint = FindImage.variantTemplateHint(
               variant: variantName, label: expected,
               hasVariantTemplate: FindImage.hasVariantTemplate(
                   variant: variantName, label: expected,
                   classifierDirectory: VisionClassifier.directory(projectRoot: root, name: DefaultClassifier.name))) {
            variantHint = "; " + hint
        }
        return .failed("the element image is classified as \"\(VisionClassifier.shortLabel(lastClassification.label))\""
            + " (label \"\(lastClassification.label)\", confidence \(String(format: "%.2f", lastClassification.confidence))),"
            + " not \"\(expected)\": \(step.locatorSummary)\(variantHint) (the screenshot it judged is attached to the report)")
    }
}
