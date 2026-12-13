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
    static func defaultWaitHint(_ step: FlowStep, hasScrollContainer: Bool, suggestScroll: Bool) -> String {
        guard step.timeout == nil else { return "" }
        let scrollAdvice = hasScrollContainer && suggestScroll && step.direction == nil && acceptsScrollArgument(step.action)
            ? FailureTextLayout.remedyLine("If it is in the list but outside the part shown on screen (for example below the visible part"
                + " in landscape), waiting will not bring it: add scroll: to this step (for example scroll: .down, or .up if it is above)"
                + " so the list is scrolled until it appears")
            : ""
        let seconds = String(format: "%.1f", defaultLocatorRetrySeconds)
        let notOnScreen = hasScrollContainer ? "" : "; if it is not on this screen at all, neither waiting nor scrolling helps"
        return scrollAdvice + FailureTextLayout.remedyLine("Without waitSeconds: this command looks for the element for only about \(seconds) s;"
            + " if it appears later (for example right after a screen transition), add waitSeconds: to this step"
            + " (for example waitSeconds: 5)" + notOnScreen + " —"
            + " the element list below shows what is on the screen")
    }

    /// DSL で `scroll:` を書ける操作(tap・hold・type)
    static func acceptsScrollArgument(_ action: String?) -> Bool {
        coveredTouchAcceptsScroll(action) || action == "type"
    }

    /// 最後の木まで要素が0個だったときの失敗文の節(事実だけ。待ちの案内は添えない = 既に上限まで読み直している。
    /// 空の画面なのか木が組み上がっていないのかは言わない)。要素があれば nil
    static func emptyTreeActionHint(_ snapshot: SnapshotResponse) -> String? {
        guard treeIsEmptyForAbsence(snapshot) else { return nil }
        return " — the screen tree had 0 elements at every read until the timeout, so nothing on the screen could be checked"
    }

    /// webView は scrollable の印を持たない(Android の CMP・Flutter・iOS の DOM 経路)が、ページの中身は `scroll:` で送れて、
    /// 画面の下に外れた要素へ届く。木からは「ページが送れるか」を言えないので、webView があれば「送っても無駄」と言い切らない
    static func hasScrollContainer(_ snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains { $0.scrollable == true || $0.type == "webView" }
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

    /// select の撮り直しで、撮り直した要素が最初に掴んだ要素と同じ状態か(押せるか・ラベル・値・チェック)。違えば画面が先へ進んだ
    static func sameStateForRetake(_ first: ElementInfo, _ again: ElementInfo) -> Bool {
        first.enabled == again.enabled && first.label == again.label && first.value == again.value && first.checked == again.checked
    }

    /// `AndroidForegroundWindows.ownDialogs` が窓の名前に付ける語尾(片方だけ変えない)
    public static let ownDialogWindowMarker = "(the app's own dialog window)"

    /// 窓の行に埋める矩形の印(`[frame l,t wxh] ` / 枠の外の触れを受けない窓は `[frame l,t wxh not-touch-modal] `)。矩形が読めない窓は空
    /// (= 位置は不明)。`ownDialogFrame(in:)` / `ownDialogIsNotTouchModal(in:)` が読む(片方だけ変えない)
    public static func ownDialogFrameText(_ frame: FTRect?, notTouchModal: Bool = false) -> String {
        guard let f = frame else { return "" }
        return "[frame \(Int(saturating: f.x)),\(Int(saturating: f.y)) \(Int(saturating: f.width))x\(Int(saturating: f.height))\(notTouchModal ? notTouchModalMarker : "")] "
    }

    static let notTouchModalMarker = " not-touch-modal"

    static func ownDialogIsNotTouchModal(in line: String) -> Bool { line.contains(notTouchModalMarker + "] ") }

    static func ownDialogFrame(in line: String) -> FTRect? {
        guard let open = line.range(of: "[frame "), let close = line.range(of: "] ", range: open.upperBound..<line.endIndex)
        else { return nil }
        let body = line[open.upperBound..<close.lowerBound].replacingOccurrences(of: notTouchModalMarker, with: "")
        let numbers = body.split(whereSeparator: { !($0.isNumber || $0 == "-") }).compactMap { Double($0) }
        guard numbers.count == 4 else { return nil }
        return FTRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    /// **失敗した操作の点が、自分の窓の矩形の外に落ちるなら、その窓は「操作を吸った」候補から外す**(カーソルのつまみのような小さな子の窓
    /// を、ダイアログと数えて警告していた)。**外すのは「点が矩形の外 かつ その窓が NOT_TOUCH_MODAL」のときだけ**:
    /// touch modal の窓(AlertDialog 等)は枠の外の触れも受けるので、点が外でも残す。**点が無い失敗(type の断り)では
    /// NOT_TOUCH_MODAL の窓を言わない**(矩形の中の触れしか受けない窓が吸ったとは言えない)。矩形・flags の読めない窓・自分の窓でない行は残す
    public static func windowLinesLandedOn(_ lines: [String], point: (x: Double, y: Double)?) -> [String] {
        lines.filter { line in
            // NOT_TOUCH_MODAL の窓(カーソルのつまみ・PopupWindow)は自分の矩形の中の触れしか受けない = 点が無い失敗(type の断り)では
            // 吸ったと言えないので言わない。touch modal の窓(AlertDialog 等)は枠の外の触れも受けるので、点に関わらず言う
            guard line.hasSuffix(ownDialogWindowMarker), ownDialogIsNotTouchModal(in: line) else { return true }
            guard let point else { return false }
            guard let frame = ownDialogFrame(in: line) else { return true }
            return point.x >= frame.x && point.x <= frame.x + frame.width && point.y >= frame.y && point.y <= frame.y + frame.height
        }
    }

    /// 直近のステップが照合した要素の中心(失敗した操作の点の近似。解決していなければ nil)。`resolvedElementThisStep` は次のステップの入口まで残る
    public var lastOperationPoint: (x: Double, y: Double)? {
        resolvedElementThisStep.map { (x: $0.frame.centerX, y: $0.frame.centerY) }
    }

    /// **対象アプリ自身のダイアログが手前にあるとき、見つからない失敗で待ちを勧めず、そのダイアログを名指す**(ダイアログの窓は
    /// 木に載らず、裏の要素が解決できない = 待っても出ない。8/8: `waitSeconds:` を勧めていた)。申告が無い・引けないときは nil(従来の文)。
    /// 「裏にある」とは言い切らない(木は窓を跨いで読まれるので、対象がダイアログの中にある場合もある)。
    /// `windows` は呼び手が絞った行(点の無い失敗は `ownDialogWindows`・操作を吸った窓は `windowLinesLandedOn(point:)`)
    static func ownDialogHint(windows: [String]) -> String? {
        let own = windows.filter { $0.hasSuffix(ownDialogWindowMarker) }
        guard !own.isEmpty else { return nil }
        return " — the app's own dialog window is in front of the screen (\(own.joined(separator: ", ")))"
            + FailureTextLayout.remedyLine("If the target is behind it, close the dialog first — waiting will not bring back what is behind it")
    }

    /// 前面の窓の申告(`AndroidForegroundWindows.query` の行)のうち、**点を持たない問いで名指してよい**対象アプリ自身のダイアログの窓
    /// (枠の外の触れも受ける窓だけ。NOT_TOUCH_MODAL のカーソルのつまみ・PopupWindow は外す = `windowLinesLandedOn(point: nil)`)。
    /// 探索の関所(`ownDialogSearchGate` の入口)と MCP の一致なしの断り(`MCPServer.ownDialogMissMessage`)が共有する(文言は呼び手ごと)
    public static func ownDialogWindows(_ windows: [String]) -> [String] {
        windowLinesLandedOn(windows, point: nil).filter { $0.hasSuffix(ownDialogWindowMarker) }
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
        return Self.ownDialogHint(windows: Self.ownDialogWindows(lines(lastLaunchedAppBundleID)))
    }

    /// `ownDialogHint()` の、関所の口(`dialogSearchGateWindowLines`)だけを持つ構成(MCP の ft_batch・ft_scroll_to)の版。協調プールの外で1回引く。
    /// **同期の口(`foregroundWindowLines` = DSL の実行)を持つ構成では何も撃たずに nil**(DSL は同期の版で言う = 遅延評価のまま)。
    /// 失敗・skip の文を組む経路だけで呼ぶ(adb の往復)。`app` = 起こしたアプリ、無ければ木の持ち主(関所と同じ問い)
    func ownDialogHintOffPool(treeOwner: String?) async -> String? {
        guard isAndroid, foregroundWindowLines == nil, dialogSearchGateWindowLines != nil,
              let lines = await ownWindowLinesOffPool(app: lastLaunchedAppBundleID ?? treeOwner) else { return nil }
        return Self.ownDialogHint(windows: Self.ownDialogWindows(lines))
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
            + FailureTextLayout.remedyLine("Answer such a prompt with its deny button (iosAlertHandler) or close the sheet"
                + " on the device before this step")
    }

    func leftForegroundHint() async -> String? {
        guard isAndroid, appMayHaveLeft, let prober = foregroundProber, let bundleID = lastLaunchedAppBundleID else { return nil }
        let candidates = [bundleID] + [appUnderTestBundleID].compactMap { $0 }.filter { $0 != bundleID }
        let foreground = await Self.anyInForeground(prober, bundleIDs: candidates)
        var gone = false
        if let alive = appAliveProbe, case .value(false) = foreground { gone = await alive(bundleID) == false }
        return Self.leftForegroundHint(isAndroid: isAndroid, mayHaveLeft: appMayHaveLeft, foreground: foreground, processGone: gone)
    }

    /// 見つからないときの `scroll:` の案内。向きを書いていない触る操作で、画面に送れる一覧があるときだけ足す(tap / hold は scroll: を、
    /// scroll: を持たない操作(doubleTap 等)は先に送る手を案内する)
    /// (スクロールで木から消えた部品 = 隠れるバーに `waitSeconds:` だけを案内すると、従っても直らない。10周目の探索 iultra F5)。
    /// `defaultWaitHint` とは別に持つ(MCP があちらの文言をそのまま取り除くので混ぜない)
    /// 探索がアプリの消失・前面を離れた・開いたモーダル(`modalStopped`)で止まった = 対象の有無を確かめていない
    /// (「見つからない」の記録・select の空要素・notExist の緑にしない)
    static func searchStoppedWithoutLooking(_ result: ScrollSearchResult) -> Bool {
        result.appGone != nil || result.appLeftForeground != nil || result.modalStopped || result.keyboardCloseChangedScreen
            || result.swipeClosedCover || result.stoppedBehindSheet || result.refusedOtherAxis || result.clipRecoveryChangedScreen
    }
}
