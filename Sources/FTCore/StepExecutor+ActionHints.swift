// StepExecutor+ActionHints.swift
// executeAction(+Actions)が失敗文・注記に添える案内と、その判定の小さな補助(行数の上限で +Actions から分けた)

import Foundation

extension StepExecutor {

    /// `frontAppIfSessionAppLeft` の答えに続ける対処。**前面がシステムのダイアログなら launch を勧めない**
    /// (launch はアプリを起こし直してダイアログを画面に残す = ループ)。覆い・ロック画面(「the …」)は閉じるのが先
    static func bringBackAdvice(front: String) -> String {
        if ForegroundState.systemDialogPackages.contains(front) {
            return "operate or dismiss that dialog first (launch restarts the app and leaves the dialog on screen), then search again"
        }
        if front.hasPrefix("the ") || front.hasPrefix("Control Center") || front.hasPrefix("a system surface") {
            return "dismiss it first (Android: back closes a shade, a locked screen needs unlocking; iOS: swipe up from the bottom edge"
                + " or press home), then search again"
        }
        return "bring the app back with launch and search again"
    }

    /// 失敗経路で「覆われた」と言う前に、アプリが前面を離れていた事実があれば添える。
    /// 緑の経路では呼ばない(読みを足さない)。前面を読めない・アプリのままなら空
    func leftForegroundSuffix(_ sessionBundleID: String?) async -> String {
        guard let front = await frontAppIfSessionAppLeft(sessionBundleID) else { return "" }
        return " (the app was not in the foreground when this failed — \(front) was in front, so the target was not"
            + " covered by the app's own UI)" + FailureTextLayout.remedyLineCapitalizing(Self.bringBackAdvice(front: front))
    }

    /// 既定の短い待ち(`waitSeconds:` 省略)のまま見つからなかったときだけ、延ばし方を添える。指定した待ちで見つからなかったなら待ちの長さが原因とは言えないので何も足さない
    /// 木にスクロール容器(`scrollable`)があるときは「画面に無ければ待っても送っても無駄」と言い切らない(横向き・狭い画面では対象が
    /// 容器の中の画面の外に居ることがあり、`scroll:` を足すと届く)。末尾の「the element list below shows what is on the screen」は MCP が切り取る目印(MCPServer+Batch の droppingDefaultWaitHint と片方だけ変えない)
    /// `suggestScroll` = 送る案内(`scrollOffHint`)が他に出ていない。木に送れる容器があり `scroll:` を書けるのに書いていない手では、
    /// 木の外(一覧の先)に居る対象は待っても出ない = `scroll:` の案内を待ちの案内より先に置く(横向きの入力欄)。
    /// 向きは木から決められないので両方を名指す。待ちの行の頭(「Without waitSeconds:」)は MCP の切り取りの目印なので動かさない
    /// `treeUnderreports` = `TreeCoverage.underreports` の答え。**呼び手(`waitHintAfterSearch` → StepExecutor+Actions)が木から渡す**
    static func defaultWaitHint(_ step: FlowStep, hasScrollContainer: Bool, suggestScroll: Bool, treeUnderreports: Bool) -> String {
        guard step.timeout == nil else { return "" }
        let scrollAdvice = hasScrollContainer && suggestScroll && step.direction == nil && StepActionTraits.acceptsScrollArgument(step.action)
            ? FailureTextLayout.remedyLine("If it is in the list but outside the part shown on screen (for example below the visible part"
                + " in landscape), waiting will not bring it: add scroll: to this step (for example scroll: .down, or .up if it is above)"
                + " so the list is scrolled until it appears")
            : ""
        let seconds = String(format: "%.1f", LocatorRetry.defaultSeconds)
        let notOnScreen = hasScrollContainer ? "" : "; if it is not on this screen at all, neither waiting nor scrolling helps"
        return underreportedTreeFact(treeUnderreports) + scrollAdvice + FailureTextLayout.remedyLine("Without waitSeconds: this command looks for the element for only about \(seconds) s;"
            + " if it appears later (for example right after a screen transition), add waitSeconds: to this step"
            + " (for example waitSeconds: 5)" + notOnScreen + " —"
            + " the element list below shows what is on the screen")
    }

    /// 木が画面を代表していない疑い(`TreeCoverage.underreports`)のときの事実の節(否定側の `treeUnderreported` の注記と同じ言い方)。
    /// 幾何からの疑いなので断定しない。待ち・スクロールの案内より前に置く(従っても出ない形がある)。疑いが無ければ空
    static func underreportedTreeFact(_ underreports: Bool) -> String {
        guard underreports else { return "" }
        return " — the tree does not appear to cover the whole screen (a menu, dialog or sheet in front of the app can replace it),"
            + " so the target may be behind it"
            + FailureTextLayout.remedyLine("If something is open in front, close it first before searching for what is behind it")
    }

    /// 最後の木まで要素が0個だったときの失敗文の節(事実だけ。待ちの案内は添えない = 既に上限まで読み直している。
    /// 空の画面なのか木が組み上がっていないのかは言わない)。要素があれば nil
    static func emptyTreeActionHint(_ snapshot: SnapshotResponse) -> String? {
        if KeypadPopover.hidesApp(snapshot) { return " — \(KeypadPopover.fact)" + FailureTextLayout.remedyLine(KeypadPopover.remedy) }
        guard snapshot.elements.isEmpty else { return nil }
        return " — the screen tree had 0 elements at every read until the timeout, so nothing on the screen could be checked"
    }

    /// **Android で前面を離れたかもしれない後(`home()`・`back()`・別アプリ向けの `openURL` 等)に見つからなかった失敗文**。
    /// Android の肯定の操作は撃つ前の門を通らない(人もランチャーを押せる)ので撃って見つからず、`waitSeconds:` / `scroll:` という
    /// 従えない対処を勧めていた。前面を聞いて、対象アプリが前面に無いと答えたときだけ、その事実と戻し方を言う。
    /// 前面と答えた・答えなかった・プロセスが居ない(落ちた = 別の経路が扱う)ときは nil(従来の文)
    static func leftForegroundHint(isAndroid: Bool, mayHaveLeft: Bool, foreground: Probe<Bool>, processGone: Bool) -> String? {
        guard isAndroid, mayHaveLeft, !processGone, case .value(false) = foreground else { return nil }
        return " — the app under test is not in the foreground (a person could not tap it either)"
            + FailureTextLayout.remedyLine("Waiting or scrolling will not find it. Bring the app back first (tapAppIcon() or launchApp())")
    }

    /// 対象が、宣言に従って閉じた割り込みと一緒に画面から消えた回の案内。待っても送っても出ないので、待ち・スクロールの案内の代わりに言う
    /// (`interruptTookStepTarget` が無ければ nil)
    func closedWithInterruptionHint() -> String? {
        guard let key = interruptTookStepTarget else { return nil }
        return " — the target was on screen together with the declared interruption \(key), and was gone after this step closed that interruption"
            + FailureTextLayout.remedyLine("Waiting or scrolling will not find it. If this step is meant to use the interruption itself,"
                + " wrap the step in suppressHandler { } so the interruption is not closed first,"
                + " or limit how many times irregularHandler closes it with times:")
    }

    /// 直近のステップが照合した要素の中心(失敗した操作の点の近似。解決していなければ nil)。`resolvedElementThisStep` は次のステップの入口まで残る
    public var lastOperationPoint: (x: Double, y: Double)? {
        resolvedElementThisStep.map { (x: $0.frame.centerX, y: $0.frame.centerY) }
    }

    /// **iOS でアプリ自身のアラートが木に描かれているとき、見つからない失敗で待ちを勧めず、そのアラートを名指す**
    /// (XCUITest の木はアラートの部分木だけになり、裏の要素は解決できない = 待っても出ない。xcuitest モードは in-app の
    /// `modalScope` の申告が無く、`waitSeconds:` を勧めていた)。前面のアラートの判定は MCP の断りと同じ `AlertTreeScope.frontInAppAlert`。
    /// Android は窓の申告(`ownDialogHint`)で言う。アラートが無ければ nil
    static func inAppAlertHint(_ snapshot: SnapshotResponse) -> String? {
        guard let alert = AlertTreeScope.frontInAppAlert(in: snapshot) else { return nil }
        let buttons = AlertTreeScope.buttonLabels(of: alert, in: snapshot)
        return " — \(TapTargetGeometry.describe(alert)) (the app's own alert) is in front of the screen"
            + (buttons.isEmpty ? "" : " (buttons: " + buttons.map { "\"\($0)\"" }.joined(separator: " / ") + ")")
            + FailureTextLayout.remedyLine("If the target is behind it, close the alert first (tap one of its buttons)"
                + " — waiting will not bring back what is behind it")
    }

    func ownDialogHint() -> String? {
        guard isAndroid, let lines = foregroundWindowLines else { return nil }
        // 点の無い失敗なので NOT_TOUCH_MODAL の窓(入力中のカーソルのつまみ 120x120)は名指さない(関所・MCP と同じ境界)
        return OwnDialogWindows.hint(windows: OwnDialogWindows.namedWithoutPoint(lines(lastLaunchedAppBundleID)))
    }

    /// `ownDialogHint()` の、関所の口(`dialogSearchGateWindowLines`)だけを持つ構成(MCP の ft_batch・ft_scroll_to)の版。協調プールの外で1回引く。
    /// **同期の口(`foregroundWindowLines` = DSL の実行)を持つ構成では何も撃たずに nil**(DSL は同期の版で言う = 遅延評価のまま)。
    /// 失敗・skip の文を組む経路だけで呼ぶ(adb の往復)。`app` = 起こしたアプリ、無ければ木の持ち主(関所と同じ問い)
    func ownDialogHintOffPool(treeOwner: String?) async -> String? {
        guard isAndroid, foregroundWindowLines == nil, dialogSearchGateWindowLines != nil,
              let lines = await ownWindowLinesOffPool(app: lastLaunchedAppBundleID ?? treeOwner) else { return nil }
        return OwnDialogWindows.hint(windows: OwnDialogWindows.namedWithoutPoint(lines))
    }

    /// アプリを覆う SpringBoard のシート(`SystemUIGate.springBoardSheet`)の名指し。iOS で SpringBoard を読む口(`fallbackDriver`)が居て、
    /// アプリの木の上端の帯が測れているときだけ読む(測れなければ帯の境が決まらない = 言わない)。失敗の経路だけで撃つ(SpringBoard の読み1回)
    func springBoardSheetHint(_ app: SnapshotResponse?) async -> String? {
        guard !isAndroid, let fb = fallbackDriver, let app, case .measured(let top) = app.safeAreaTop,
              let tree = try? await fb.snapshot(),
              let sheet = SystemUIGate.springBoardSheet(in: tree, statusBandBottom: top) else { return nil }
        return " — \(SystemUIGate.sheetPhrase(sheet)) is in front of the app: it is not a system alert and not in the app's"
            + " element list, and touches land on it. iOS shows sheets like this after some permission prompts are answered with"
            + " their continue button (contacts)"
            + FailureTextLayout.remedyLine("Answer such a prompt \(SystemUIGate.denyButtonAdvice) or close the sheet"
                + " on the device before this step")
    }

    /// 木がロック画面・常時表示(AOD)なら、その事実を最初の理由として言う(判定は `SystemUITreeKind.isLockScreenOrAlwaysOn`)。
    /// 待ち・送りの案内は添えない(アプリが映っていないので待っても出ない)
    static func lockScreenHint(_ snapshot: SnapshotResponse?) -> String? {
        guard let snapshot, SystemUITreeKind.isLockScreenOrAlwaysOn(
            sessionBundleID: snapshot.sessionBundleID, identifiers: snapshot.elements.map(\.identifier)) else { return nil }
        return " — the lock screen / always-on display is in front (the device screen went dark or is locked), so the app is not being shown"
            + FailureTextLayout.remedyLine("Waiting or scrolling will not find it. Wake and unlock the screen, then bring the app back")
    }

    /// 失敗文の「理由」の先頭: ロック画面 → シナリオの移動で前面を離れた → 読んだ木が別の画面のもの。どれも無ければ nil
    func lockOrLeftForegroundHint(_ snapshot: SnapshotResponse?) async -> String? {
        if let lock = Self.lockScreenHint(snapshot) { return lock }
        return await leftForegroundHint() ?? otherAppInFrontHint(snapshot)
    }

    func leftForegroundHint() async -> String? {
        guard isAndroid, appMayHaveLeft, let prober = foregroundProber, let bundleID = lastLaunchedAppBundleID else { return nil }
        let candidates = [bundleID] + [appUnderTestBundleID].compactMap { $0 }.filter { $0 != bundleID }
        let foreground = await Self.anyInForeground(prober, bundleIDs: candidates)
        var gone = false
        if let alive = appAliveProbe, case .value(false) = foreground { gone = await alive(bundleID) == false }
        return Self.leftForegroundHint(isAndroid: isAndroid, mayHaveLeft: appMayHaveLeft, foreground: foreground, processGone: gone)
    }

}
