// StepExecutor+AppLeftRefusal.swift
// 対象アプリが前面を離れた(スイッチャー・背面)・このシナリオが止めたままのときの断りと帰属。入口は appLeftRefusal。
// 本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {
    /// **in-app ブリッジに届かなかったのが、アプリが背面にあるせいだと確かめられたら、その事実を付ける**(`AppFate.inBackground`)。
    /// iOS は背面のアプリを約 2 秒で一時停止し、アプリの中の in-app ブリッジは答えなくなる(11/6 に -01 で実測: home の 0.5 秒後は
    /// background で答え、2 秒後からは無応答)。付けないと「ブリッジに届かない・bridge up しろ」になり、run は不達として再キューした。
    /// 付けるのは2つの事実がそろったときだけ: in-app ドライバが「プロセスは生きているのに答えない」と確かめた(`.aliveButNotAnswering`。
    /// 前面に無い = 落ちた、と区別する。報告より先に落ちたアプリも前面には無い)と、XCUITest ブリッジの前面の照会(画面を動かさない読み)が
    /// 「前面に無い」と答えた。答えない・前面にいる(本当に固まった in-app ブリッジ)・生死が分からない(実機)ときは元のエラーのまま
    /// **XCUITest ブリッジへの要求の時間切れ(inapp-boost の back 等)も同じ2つで見る**。その不達は生死を持って来ないので `appAliveProbe` に聞く。
    /// 呼ぶのは失敗の経路だけ・撃ち直さない(要求が届いたかは分からないまま = case は変えない)
    public func attributingBackgroundedApp(_ error: Error) async -> Error {
        guard case .bridgeUnreachable(let context, let detail)? = error as? DriverError,
              let fallback = fallbackDriver, let bundleID = lastLaunchedAppBundleID,
              await knownAliveBehindUnreachable(context, bundleID: bundleID),
              case .value(false) = await ForegroundState.inForegroundProbe(fallback, bundleID: bundleID)
        else { return error }
        var foldedNote = ""
        if case .state(.folded)? = await observeFold() {
            foldedNote = "The device is folded, so tapAppIcon() does not run; use launchApp()."
        }
        return DriverError.bridgeUnreachable(context: context.with(appFate: .inBackground),
                                             detail: [detail, foldedNote].filter { !$0.isEmpty }.joined(separator: " "))
    }

    /// 届かなかった要求の相手のアプリが、プロセスとしては生きていると確かめられているか
    private func knownAliveBehindUnreachable(_ context: DriverErrorContext, bundleID: String) async -> Bool {
        switch context.bridge {
        case .iosInApp: return context.appFate == .aliveButNotAnswering
        case .iosXCUITest: return await appAliveProbe?(bundleID) == true
        case .android: return false
        }
    }

    /// **アプリスイッチャーが前面の間は、アプリを読む・触るステップを撃たずに断る**。スイッチャーを開いてもアプリは inactive のまま
    /// (11/6 に -01 で実測: applicationState = inactive・in-app の tap は 200)なので in-app ブリッジは断れず、カードの中のアプリに
    /// 打鍵・タップ・読みが届いて緑になった(17周目 ilocal F1・4 SUT で 18/18)。inactive は OS のアラートの間も同じなので、
    /// 見分けは XCUITest の覆いの照会(`SBSwitcherWindow` の目印)で取る。照会するのは `appSwitcher()` の後だけ
    /// (`appSwitcherMayCover`)。覆いが無いと答えたら印を落とす・答えない(照会の失敗)ときは断らない(推測で赤にしない)が印は残す。
    /// 撃たないのは端末側の操作(向き・折りたたみ)と `runsWithoutTheApp` の残り
    func appSwitcherRefusal(step: FlowStep) async -> String? {
        guard appSwitcherMayCover, let fallback = fallbackDriver else { return nil }
        if let action = step.action, Self.runsWithoutTheApp.contains(action) { return nil }
        switch await ForegroundState.coveringProbe(fallback) {
        case .value(.appSwitcher?):
            return "the app switcher is in front (opened by appSwitcher()), so this step was not run: steps read and"
                + " touch the app under test, which a person cannot use from the switcher"
                + FailureTextLayout.remedyLine("Bring the app back first (tapAppIcon() or launchApp())")
        case .value(_):
            appSwitcherMayCover = false
            return nil
        case .notAnswerable, .failed:
            // 断らないが印は残す(次のステップで聞き直す)。1回の照会の失敗で門を外すと、スイッチャーの間の操作が緑に戻る
            return nil
        }
    }

    /// 前面へ戻す手の案内。畳んだ折りたたみ機ではホーム画面のアイコンが押せず `tapAppIcon()` は毎回撃たずに赤になる(Duo の外側の画面)ので、
    /// 開閉を読めて畳んでいるときだけ `launchApp()` を勧める。読めない・開いている・折りたたみ機でないときは従来の文
    static func bringBackAdvice(fold: FoldObservation?) -> String {
        if case .state(.folded)? = fold {
            return "launchApp(); tapAppIcon() does not run while the device is folded, so unfold() first to use it"
        }
        return "tapAppIcon() or launchApp()"
    }

    func bringBackAdvice() async -> String {
        Self.bringBackAdvice(fold: await observeFold())
    }

    /// **前面を離れたかもしれない後だけ、撃つ前に前面かを聞き、前面に無ければ撃たずに断る**。背面のアプリは約 2 秒で一時停止され、
    /// in-app ブリッジへの最初の読みが待ちの上限(45 秒)まで返らない —— `attributingBackgroundedApp` は帰属を正すが、待ちは払った
    /// (17周目の陽性対照: home → wait(4) → tap が 49 秒)。照会は XCUITest の画面を動かさない読み(約 0.1 秒)。
    /// 前面と答えたら印を落とす(以後は聞かない)。答えない・失敗は断らない(推測で赤にしない)が印は残す
    func backgroundedAppRefusal(step: FlowStep) async -> String? {
        guard appMayHaveLeft, let fallback = foregroundProber, let bundleID = lastLaunchedAppBundleID else { return nil }
        if let action = step.action, Self.runsWithoutTheApp.contains(action) { return nil }
        // **Android は否定の検証と条件の判定だけを断る**: Android の木は前面の画面そのもの(iOS の in-app のように背面のアプリの木を
        // 読まない)なので、肯定の読み・操作は前面の画面に対して事実どおりに効く(ランチャーのアイコンを押す・読むのは人にもできる。
        // 全部を断ると「a person could not either」が事実と逆だった = 24周目 amax F1)。誤った成功になるのは「無い」で通る側だけ
        if fallbackDriver == nil, !AbsenceStep.passes(step), !(await scrollSendWouldHitOtherApp(step)) { return nil }
        // **Android でこのシナリオが止めたままなら、前面を離れた(home / back / appSwitcher)後も断らない**: 止めたアプリは元から前面に居ない。
        // 前面のランチャーの木で「無い」を通す側は `stoppedAppRefusal` が見る(否定の検証は通して注記・読みと操作の断りもそちら)。
        // ここで断ると、待ちの上限まで聞き直したうえ「背面」と事実と違う帰属で赤にした
        if isAndroid, appUnderTestStopped { return nil }
        // 前面へ戻る途中(openURL の直後等)を断らない: ステップの待ちの上限まで聞き直す(0.5 秒おき)
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        let candidates = [bundleID] + [appUnderTestBundleID].compactMap { $0 }.filter { $0 != bundleID }
        while true {
            switch await Self.anyInForeground(fallback, bundleIDs: candidates) {
            case .value(true):
                // openURL の後に inactive = 開いた先が立ち上がる途中(前面の照会はまだ前面と答える)。background = in-app が先に
                // 外れたと答え、前面の照会が追いついていない(撃つと in-app が 423 で断る = 門の失敗の種類にならない)。待ちの上限まで
                // 聞き直し、前面の照会が外れたと答えれば上の .value(false) で断る。上限まで外れきらなければここで断る
                // (人も開く途中の画面には触れない)。active に戻った・答えない(in-app でない)なら従来どおり撃つ
                if openedURLMayStillBeLeaving, let state = await driver.inAppApplicationState(),
                   state == "inactive" || state == "background" {
                    // 登録(iosAlertHandler)があり、アラートが覆っているのが inactive の理由なら、ここでは断らない: 続く登録の門
                    // (操作 = `waitOutSystemUI`・検証 = `executeAssert` の後段)が登録のボタンで閉じる(一致しなければ門が言う)。
                    // 待ちの上限まで聞き直さない = アラートが居る限り inactive は変わらない
                    if state == "inactive", systemAlertWatchlist.isWatching,
                       case .value(let probe) = await fallback.systemAlert(), SystemUIGate.isCovered(probe) {
                        return nil
                    }
                    // 範囲なしの waitForSettle は要素を読まず触らない(画面の静止を待つだけ)= アラートが inactive の理由なら通す。
                    // 断ると、続くアラートのボタンへの tap に届かず、アラートを閉じる前に静止を待つシナリオが xcuitest モードと割れる
                    if state == "inactive", step.action == "waitForSettle", step.locator == nil, step.fallbacks?.isEmpty ?? true,
                       case .value(let probe) = await fallback.systemAlert(), SystemUIGate.isCovered(probe) {
                        return nil
                    }
                    // ステップの対象がそのアラート自身のボタンなら断らない: アラートが居る限り inactive は変わらず、断ると
                    // 従えない手(ボタンを押せ)を勧めた。openURL の前と同じ経路(アラートのボタンへの解決)へ渡す
                    if state == "inactive", step.locator != nil, await alertWhoseButtonTheStepTargets(step) != nil {
                        return nil
                    }
                    if Date() < deadline {
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    if state == "background" {
                        return "The app under test is not in the foreground, so this step did not read or touch it"
                            + " — a person could not either"
                            + FailureTextLayout.remedyLine("Bring the app back first (\(await bringBackAdvice()))")
                    }
                    // 上限まで inactive のとき、理由が「別のアプリが開く途中」とは限らない: 前面のシステムアラートでも in-app は inactive のまま
                    // (URL は届いて遷移済みでも)。アラートが答えなら名指す。アラートが無いときだけ従来の文
                    if case .value(let probe) = await fallback.systemAlert(), SystemUIGate.isCovered(probe) {
                        backgroundedRefusalKind = .systemUICovered
                        return "The app under test is still inactive after openURL, and a system alert is in front of it"
                            + " (\(SystemUIGate.describeUnregistered(probe) ?? "title unreadable")) — that, not another app opening"
                            + " over it, is what keeps it inactive — so this step did not read or touch it (a person could not either)"
                            + FailureTextLayout.remedyLine("Close the alert first: press one of its buttons (tap(\"<button>\")), or register"
                                + " iosAlertHandler(alert: \"*…*\", button: \"…\") now — it also closes an alert that is already up")
                    }
                    return "The app under test is still inactive after openURL — another app is opening over it — so this step"
                        + " did not read or touch it"
                        + FailureTextLayout.remedyLine("Bring the app back first (\(await bringBackAdvice()))")
                }
                appMayHaveLeft = false
                openedURLMayStillBeLeaving = false
                return nil
            case .value(false):
                if Date() < deadline {
                    try? await Task.sleep(for: .milliseconds(500))
                    continue
                }
                // 落ちたアプリも前面には居ない。生死を答えられて「居ない」なら背面とは言わず、従来の経路(読みの不達 →
                // クラッシュの記録)へ渡す。答えられない(実機)ときは事実(前面に無い)だけを言って断る
                if let alive = appAliveProbe, await alive(bundleID) == false { return nil }
                return "The app under test is not in the foreground, so this step did not read or touch it"
                    + " — a person could not either"
                    + FailureTextLayout.remedyLine("Bring the app back first (\(await bringBackAdvice()))")
            case .notAnswerable, .failed:
                // 断らないが印は残す(次のステップで聞き直す)。外すと次からは読みの上限(45 秒)まで待つ従来の経路になる
                return nil
            }
        }
    }

    /// **このシナリオがまだ何も起こしていないとき、最初にアプリへ触れる前に前面かを聞く**。前のシナリオが背面に残したアプリは、
    /// 起動の手が無いシナリオだと帰属の材料がプロセスに1つも無く、読みの上限まで待って「ブリッジに届かない」になる。
    /// inapp-boost だけ(`primaryCaptureOmitsSystemUI`)。SpringBoard・別アプリを相手にする手は、そこへ移る手
    /// (`noteScenarioChoseScreen`)が先にあるので届かない。前面・答えない・失敗は以後聞かない。断ったときは残す(次の手も同じ)
    func unlaunchedAppRefusal(step: FlowStep) async -> String? {
        guard checksForegroundBeforeFirstContact, primaryCaptureOmitsSystemUI else { return nil }
        if let action = step.action, Self.runsWithoutTheApp.contains(action) { return nil }
        guard lastLaunchedAppBundleID == nil, let fallback = fallbackDriver, let bundleID = appUnderTestBundleID else {
            checksForegroundBeforeFirstContact = false
            return nil
        }
        // 前面へ出る途中を断らない: ステップの待ちの上限まで聞き直す(0.5 秒おき)
        let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
        while true {
            guard case .value(false) = await ForegroundState.inForegroundProbe(fallback, bundleID: bundleID) else {
                checksForegroundBeforeFirstContact = false
                refusedUnlaunchedApp = false
                return nil
            }
            if Date() < deadline {
                try? await Task.sleep(for: .milliseconds(500))
                continue
            }
            appMayHaveLeft = true
            refusedUnlaunchedApp = true
            return "The app under test (\(bundleID)) is not in the foreground and this scenario has not launched it,"
                + " so this step did not read or touch it — a person could not either"
                + FailureTextLayout.remedyLine("Call launchApp() before the first step that uses the app")
        }
    }

    /// 撃つ前の門が「前面を離れたかもしれない」印を残したまま(背面と断った後を含む)、今も前面に無いと答えたら true。
    /// **失敗の証跡で停止中のアプリへ木を読みに行かない**ための問い(in-app の /snapshot は約 2 秒で停止した背面のアプリから
    /// 上限 45 秒まで返らず、背面と断った赤のたびにシナリオの終わりが約 45 秒延びた = 19周目 phys F1・手元で 45.05 秒を記録)。
    /// 答えない・前面と答えたら false(証跡は従来どおり撮る)
    public func appStillInBackground() async -> Bool {
        guard appMayHaveLeft, let fallback = fallbackDriver,
              let bundleID = lastLaunchedAppBundleID ?? (refusedUnlaunchedApp ? appUnderTestBundleID : nil) else { return false }
        if case .value(false) = await ForegroundState.inForegroundProbe(fallback, bundleID: bundleID) { return true }
        return false
    }

    /// 撃つ前の門で前面を聞く相手。iOS は XCUITest(inapp-boost の副ドライバ。in-app は自分が背面かを答えられない)、
    /// Android は主ドライバ(前面のアプリを読んで答える・読めなければ投げる)。**Android を外すと**、`home()` の後の否定の検証
    /// (notExist・countIs 0・不成立の ifCanSelect)がランチャーの木の上で黙って通り、tap は従えない対処文で落ちた
    /// (23周目 amax F1・phys F1: 各 4/4・2/2)
    var foregroundProber: AppDriver? { fallbackDriver ?? (isAndroid ? driver : nil) }

    /// 候補のどれかが前面なら `.value(true)`。全部が「前面に無い」と答えたら `.value(false)`。答えない候補があれば
    /// (前面と答えた候補が無い限り)その答えを返す = 断らずに印を残す
    static func anyInForeground(_ driver: AppDriver, bundleIDs: [String]) async -> Probe<Bool> {
        var unanswered: Probe<Bool>?
        for bundleID in bundleIDs {
            switch await ForegroundState.inForegroundProbe(driver, bundleID: bundleID) {
            case .value(true): return .value(true)
            case .value(false): continue
            case let other: unanswered = unanswered ?? other
            }
        }
        return unanswered ?? .value(false)
    }

    /// 起こしたアプリのプロセスが居ないのに、いま読んだ木が別のアプリのものなら、断り文を返す(`AppProcessGone`)。
    /// `launchedBundleID` が nil(起こしていない・home / アプリ切替 / 終了の後)・照会が注入されていない・iOS では何も言わない。
    /// `sentSwipes`: このステップの探索が撃ち終えた送りの数(`scrollSwipesThisStep`)。0 より大きければ「何も送っていない」と言わない。
    /// 送る前・探索の中・ステップの外(`canSelect`)の呼び手は 0 のまま(`scrollSwipesThisStep` はステップの外では前のステップの値)
    /// `swipeKind`: 送りの呼び名(`AppProcessGone.messageAfterSwipes`)
    public func appGoneFailure(owner: String?, sentSwipes: Int = 0, swipeKind: String = "search") async -> String? {
        guard let launched = launchedBundleID, let probe = appProcessRunning, let owner else { return nil }
        guard await AppProcessGone.isGone(launched: launched, owner: owner, processRunning: { await probe(launched) })
        else { return nil }
        if sentSwipes > 0 { return AppProcessGone.messageAfterSwipes(launched: launched, owner: owner, sentSwipes: sentSwipes, swipeKind: swipeKind) }
        return AppProcessGone.message(launched: launched, owner: owner)
    }

    /// 空要素を返す skipped の理由。このシナリオが止めたままなら、無い理由は止めた事実(続く検証の失敗文と同じ事実)
    var selectEmptyReason: String {
        guard appUnderTestStopped else { return Self.selectNotFoundReason }
        return "the app under test is not running — this scenario stopped it"
            + (appUnderTestStoppedCommand.map { " with \($0)()" } ?? "") + "; select returned an empty element"
    }

    /// **アプリが前面を離れた後(スイッチャー・背面)の断りの入口**。ステップ(`execute`)と DSL の条件判定(`ifCanSelect` の
    /// `canSelect`)が共有する = 読みが in-app ブリッジを通る経路はどちらも通す
    /// kind nil = 失敗の種別を言わない(`appGoneOperationRefusal` = AppProcessGone は検証・操作の断りと同じく種別なし)
    public func appLeftRefusal(step: FlowStep) async -> (message: String, kind: StepFailureKind?)? {
        if let message = await appSwitcherRefusal(step: step) { return (message, .systemUICovered) }
        backgroundedRefusalKind = .appInBackground
        if let message = await unlaunchedAppRefusal(step: step) { return (message, .appInBackground) }
        if let message = await backgroundedAppRefusal(step: step) { return (message, backgroundedRefusalKind) }
        if let message = await stoppedAppRefusal(step: step) { return (message, .appStoppedBySession) }
        if let message = await appGoneOperationRefusal(step: step) { return (message, nil) }
        return nil
    }

    /// **Android で、止めていないのにアプリのプロセスが居ない(クラッシュ・外からの停止)とき、対象を持たない操作を送らずに断る**
    /// (`back()` / 送り / セレクタ無しの打鍵。DR-317)。送るとランチャー等の前面へ効いて ✅ になる。`stoppedAppRefusal` の
    /// 「このシナリオが止めた」を持たない版で、文は検証・セレクタ付きの操作と同じ AppProcessGone。
    /// 対象を持つ操作は解決で読んだ木の持ち主から同じ文で断られるので、ここでは扱わない。木の持ち主を聞く1往復を払うのは対象を持たない操作だけ
    func appGoneOperationRefusal(step: FlowStep) async -> String? {
        // セレクタ無しの waitForSettle も同じ(読む要素が無いので解決の門を通らず、前面に出た別のアプリの静止で ✅ になる)
        let settles = step.action == "waitForSettle"
        guard isAndroid, !appUnderTestStopped, step.locator == nil, step.fallbacks?.isEmpty ?? true,
              settles || step.action == "back" || FrontActingStep.sendsScrolls(step) || FrontActingStep.typesIntoFocus(step) else { return nil }
        guard let probe = appProcessRunning, let launched = launchedBundleID,
              let tree = try? await driver.snapshot(), let owner = tree.sessionBundleID,
              await AppProcessGone.isGone(launched: launched, owner: owner, processRunning: { await probe(launched) })
        else { return nil }
        return settles ? AppProcessGone.settleMessage(launched: launched, owner: owner)
            : AppProcessGone.operationMessage(launched: launched, owner: owner)
    }

    /// **Android で、このシナリオが止めたままのアプリの要素を読む・触るステップを、探さずに断る**(OI-181 ④: `terminateApp()` の後の
    /// `tap(scroll: .down)` がランチャーの一覧を 17 秒送り、ランチャーの部品で包めと従えない案内をした = 4/4)。iOS は撃つ前に
    /// 断る門が別にある(`notRunningAppBackRefusal`・`appStoppedBySession`)。
    /// 断るのは全部がそろったときだけ: 止めたまま・プロセスが居ないと答えた・対象が今の木に無い。**今の木にある対象は撃つ**
    /// (ランチャーのアイコンをラベルで押す等は人にもできる)・否定の検証は断らない(止めたアプリの要素が無いのは事実)
    func stoppedAppRefusal(step: FlowStep) async -> String? {
        guard isAndroid, appUnderTestStopped, let bundleID = appUnderTestBundleID,
              step.locator != nil || FrontActingStep.sendsScrolls(step) || FrontActingStep.typesIntoFocus(step),
              !AbsenceStep.passes(step) else { return nil }
        if let action = step.action, Self.runsWithoutTheApp.contains(action) { return nil }
        guard let running = appProcessRunning, await running(bundleID) == false,
              let tree = try? await driver.snapshot() else { return nil }
        settledTreeCarryThisStep = nil   // この読みがブリッジの ref の表を作り直した = 前のステップの木は使えない(settledTreeCarry の ①)
        guard step.locator == nil || LocatorResolver.resolve(step: step, in: tree) == nil else { return nil }
        let what = step.locator == nil
            ? (FrontActingStep.typesIntoFocus(step)
                ? (step.action == "clearInput"
                    ? "this step cleared nothing (without a selector it would clear whatever field has input focus in front)"
                    : "this step typed nothing (without a selector the text would go into whatever has input focus in front)")
                : "this step sent nothing (a scroll would only move whatever is in front)")
            : "this step did not look for its element (scrolling or waiting would only move whatever is in front)"
        return "The app under test (\(bundleID)) is not running — this scenario stopped it — so \(what)"
            + FailureTextLayout.remedyLine(StoppedAppAdvice.startAgain(afterStopping: appUnderTestAdviceCommand))
    }

    /// Android で、この送りが対象アプリでない面を動かすか。対象を持たない送り(scroll・scrollToEdge)は常に。`scrollTo` は
    /// 今の木に対象が無く送りが要るときだけ(あれば送らずに着く)。木が読めないときは false(推測で断らない)
    func scrollSendWouldHitOtherApp(_ step: FlowStep) async -> Bool {
        guard isAndroid, FrontActingStep.sendsScrolls(step) else { return false }
        if step.action != "scrollTo" || step.locator == nil { return true }
        guard let tree = try? await driver.snapshot() else { return false }
        return LocatorResolver.resolve(step: step, in: tree) == nil
    }

    /// iOS: 読みが app-stopped-by-session で落ちた否定の検証を、注記つきの ✅ で返す(`AbsenceStep.holdsOnStoppedApp`)。nil = 通常の失敗へ
    func absenceOnStoppedAppOutcome(step: FlowStep, error: Error, durationMs: Int, phase: PhaseAccumulator) -> StepOutcome? {
        guard AbsenceStep.holdsOnStoppedApp(step: step, thrownKind: StepFailureKind.of(thrown: error),
                                                stopped: appUnderTestStopped), appUnderTestBundleID != nil else { return nil }
        noteCodesThisStep.insert(.absenceOnStoppedApp)
        absenceReadWhileStoppedThisStep = (nil, appUnderTestStoppedCommand)
        return StepOutcome(status: .passed,
                           timing: StepTiming(durationMs: durationMs, snapshotMs: phase.snapshotMs,
                                              actionMs: phase.actionMs, waitMs: phase.waitMs,
                                              guardMs: phase.guardMs, ocrMs: phase.ocrMs),
                           driverFallback: readerNotesText(), notes: collectedNotes(), trace: finishedTrace(),
                           // 注記を載せる枝は分母も載せる。読みが投げた後の枝なので、欄は perform の catch の失敗の枝と同じ
                           // (observedChecked は載せない = 観測が終わっていない)
                           guardEntered: guardEnteredThisStep,
                           scrollSwipes: scrollSwipesThisStep, slowDrags: slowDragsThisStep, reverseSweep: reverseSweepSpentThisStep)
    }

    /// 止めたアプリへの「無い」の注記。owner あり = Android で前面の別のアプリの木を読んだ(対象については何も言えない)/
    /// owner nil = iOS で止めたアプリには読める画面が無い(止めたのはシナリオ自身なので「無い」は事実。DR-297)
    /// `command` = 止めた事実の名(removeApp 等)・`adviceCommand` = 再び動かす案内の名(removeApp の後に入れ直し済みなら nil。既定は `command`)
    static func absenceReadWhileStoppedText(appUnderTest: String, owner: String?, command: String?, adviceCommand: String?? = nil) -> String {
        let stopped = "the app under test (\(appUnderTest)) was stopped by this scenario (\(command ?? "terminateApp")()) and has not been started since"
        let advice = "\(StoppedAppAdvice.startAgain(afterStopping: adviceCommand ?? command)) if it was the one meant"
        guard let owner else {
            return stopped + ", so it shows no screen and the absence holds without reading one. " + advice + " to be checked on screen"
        }
        return stopped + ", so this absence check read the screen of \(owner) — it says nothing about the app under test. " + advice
    }

    /// アプリスイッチャーの間も・止まっている間も・背面にある間も撃つステップ(アプリを読まず触らない = 端末の操作)。
    /// **`waitForSettle` は入れない**: 画素の静止の後に対象アプリの木を読む(背面の in-app は上限 45 秒まで返らず、Android は前面の別のアプリで通る)。
    /// **`rotateTo` を入れる**: iOS の回転は、対象アプリが前面にいないと `AppAttachDriver.rotate` が付け直さずランナーの
    /// 端末の向きだけを変える口を撃つ(`home()` の後に付け直すと背面のアプリを黙って前面へ戻して ✅ だった = 34周目 ilocal F1)。
    /// アプリの窓で確かめていないことは応答の `unconfirmed` が注記に残す
    static let runsWithoutTheApp: Set<String> = ["holdEnd", "fold", "unfold", "hinge", "rotateTo"]
}
