// OS のシステム UI(SpringBoard の権限アラート等)がアプリに被さっている間、
// **背面のアプリを操作・検証させない**ための判定。判定は1箇所(この型)に置く。
//
// なぜ要るか(受け手報告):
// in-app ブリッジのタップは `accessibilityActivate`(要素への直接のメソッド呼び出し)か
// 自プロセスの窓への合成タッチで、**OS のイベント経路を通らない**。だから SpringBoard が
// 出すアラート(ATT・写真・位置情報)が画面を覆っていても届いてしまう —— 人手では不可能な
// 操作が通り、しかも in-app の木は自プロセスしか見えないのでレポートに痕跡が残らない。
//
// **Android は影響を受けない**: 木の根が `getRootInActiveWindow()` なので、権限ダイアログが
// 出るとアプリの要素が木から丸ごと消え、既存の「どちらでも解決できない → 閉じる」経路が働く。
//
// **`UIApplication.applicationState` は使えない**(実測。再提案しない)。
// 同じ写真の権限アラートで **-01 は inactive・-02 は active** と端末で割れた
// (0.3 秒刻み 42 サンプルで1つの例外もなく active)。**見逃し**に倒れるので、
// 事前フィルタとしても使えない。判定は SpringBoard に直接聞くしかない。
//
// 聞く口は XCUITest ランナーの `GET /systemalert`(`SystemAlertProbeResponse`)。
// 木を全部撮ると約 185ms のところ、**アラート無しで約 73ms**(実測)。
//
// **毎ステップ働くのは `iosAlertHandler` の登録が残っている間だけ**。アラートが出る操作は
// 書き手が知っているので直前に登録でき、登録の無い実行・発火し終えた後には
// 毎ステップの往復を負わせない。
// **登録が無いときは安い契機で1回だけ聞く**(受け手報告: 登録漏れのまま
// 背面の操作が緑になった): launch 系の直後の最初の触る操作と、ステップの失敗時。
// 止めない・閉じない。注記 `system-alert-present` と文言(題名・ボタン)だけ
// (`StepExecutor.unregisteredSystemAlert` / `annotatedWithSystemAlert`)。
// 呼び出し側(StepExecutor)が台帳(`SystemAlertWatchlist`)の空で門を閉じるので、
// この型自体は登録を見ない(判定と方針を混ぜない)。

import Foundation

public enum SystemUIGate {

    /// 覆われているか。**申告が無い(nil)なら判定しない** —— XCUITest ランナーが居ない構成
    /// (XCUITest ブリッジが無いとき・Android・旧ランナー)で操作を止めてはいけない
    public static func isCovered(_ probe: SystemAlertProbeResponse?) -> Bool {
        probe?.present == true
    }

    /// 何が載っているかの名指し。題名 → ボタンの並び、の順に採る。
    /// **読めなければ nil**(「システム UI が載っている」以上のことを推測で書かない)
    public static func describeCovering(_ probe: SystemAlertProbeResponse?) -> String? {
        guard let probe, probe.present else { return nil }
        if let title = probe.title, !title.isEmpty { return title }
        let buttons = probe.buttons.filter { !$0.isEmpty }
        guard !buttons.isEmpty else { return nil }
        return "buttons: " + buttons.prefix(4).joined(separator: " / ")
    }

    /// **登録が無いとき**の名指し(題名とボタンを1つの短い句に)。受け手がそのまま
    /// `iosAlertHandler(alert:button:)` に写せる形で出す。読めなければ nil
    public static func describeUnregistered(_ probe: SystemAlertProbeResponse?) -> String? {
        guard let probe, probe.present else { return nil }
        let title = (probe.title?.isEmpty == false) ? "\"\(probe.title!)\"" : nil
        let buttons = probe.buttons.filter { !$0.isEmpty }
        let buttonText = buttons.isEmpty ? nil
            : "buttons: " + buttons.prefix(4).map { "\"\($0)\"" }.joined(separator: " / ")
        switch (title, buttonText) {
        case (nil, nil): return nil
        case (let t?, nil): return t
        case (nil, let b?): return b
        case (let t?, let b?): return "\(t), \(b)"
        }
    }

    /// SpringBoard が `SBSwitcherWindow` の中にアプリを覆う画面(シート)を出しているときの、その画面の文と押せる項目。
    /// iOS 27 の連絡先の限定共有の画面(連絡先の権限のアラートで「続ける」を押すと続けて出る)はアラートではないので
    /// `/systemalert` は「無い」、`/systemui/covering` は「覆っていない」と答える(アプリスイッチャーの窓はカードがあるときだけ覆いと見る)。
    /// 判定: アプリのカード(`BridgeAPI.appSwitcherCardPrefix`)が無い `SBSwitcherWindow` の部分木に、アプリの上端の帯(`statusBandBottom`)
    /// より下のラベル付きの button が1つ以上ある。帯より上はステータスバーの部品(時刻・breadcrumb・Wi-Fi・電池)で、前面のアプリ・横向き・
    /// ホームボタン機(SE3 の実機)では部分木はそれだけだった(コントロールセンターの間は窓自体が木に出ない)。nil = その形ではない
    public struct SpringBoardSheet: Equatable, Sendable {
        public let texts: [String]
        public let buttons: [String]
        public init(texts: [String], buttons: [String]) {
            self.texts = texts
            self.buttons = buttons
        }
    }

    public static func springBoardSheet(in springBoard: SnapshotResponse, statusBandBottom: Double) -> SpringBoardSheet? {
        let elements = springBoard.elements
        guard let start = elements.firstIndex(where: {
            $0.type == "window" && ($0.identifier ?? "").hasPrefix(BridgeAPI.appSwitcherMarkerPrefix)
        }) else { return nil }
        let depth = elements[start].depth
        let subtree = elements[(start + 1)...].prefix { $0.depth > depth }
        guard !subtree.contains(where: { ($0.identifier ?? "").hasPrefix(BridgeAPI.appSwitcherCardPrefix) }) else { return nil }
        func labelled(_ type: String) -> [ElementInfo] {
            subtree.filter { $0.type == type && $0.frame.y >= statusBandBottom && !($0.label ?? "").isEmpty }
        }
        func unique(_ labels: [String]) -> [String] {
            var seen = Set<String>()
            return labels.filter { seen.insert($0).inserted }
        }
        // 項目は幅の広い順(画面の操作のボタンは横いっぱい・写真などの小さな項目は後ろ)。同じラベルは1つに
        let buttons = unique(labelled("button").sorted { $0.frame.width > $1.frame.width }.compactMap(\.label))
        guard !buttons.isEmpty else { return nil }
        return SpringBoardSheet(texts: unique(labelled("staticText").compactMap(\.label)), buttons: buttons)
    }

    /// シートの名指し(「a SpringBoard sheet ("題", buttons: "A" / "B")」)。文と項目は先頭から数個だけ
    public static func sheetPhrase(_ sheet: SpringBoardSheet) -> String {
        let title = sheet.texts.first { $0.count >= 2 }.map { "\"\($0)\", " } ?? ""
        let buttons = sheet.buttons.prefix(3).map { "\"\($0)\"" }.joined(separator: " / ")
        return "a SpringBoard sheet (\(title)buttons: \(buttons))"
    }

    /// 前面のシステムアラートの名指し(「a system alert (…)」)。**出ていない・答えが無いなら nil**。
    /// MCP の `systemAlertNote` と DSL の tapAppIcon が共有する判定(文言の続きは呼び手が持つ)
    public static func frontAlertPhrase(_ probe: SystemAlertProbeResponse?) -> String? {
        guard isCovered(probe) else { return nil }
        return describeUnregistered(probe).map { "a system alert (\($0))" } ?? "a system alert"
    }

    /// 要素が前面のアラートのボタンか(照会が申告したボタンのラベルと一致する button)
    public static func isButtonOnAlert(_ element: ElementInfo, probe: SystemAlertProbeResponse?) -> Bool {
        guard isCovered(probe), element.type == "button", let label = element.label, !label.isEmpty else { return false }
        return probe?.buttons.contains(label) == true
    }

    /// tapAppIcon が「アイコンが見つからない」と言う代わりに言う文。アラートが出ている間、SpringBoard の木には
    /// アラートの中の要素しか載らずアイコンが1つも無い(実測 iOS 27.2・権限アラート)
    public static func appIconBlockedMessage(iconName: String, alertPhrase: String) -> String {
        "App icon not found.(\(iconName)) — \(alertPhrase) is in front of the home screen, so the icons are not in the"
            + " element list and the search was not run. Close the alert first (answer it in the scenario, or register"
            + " iosAlertHandler(alert: \"*…*\", button: \"…\") before the step that triggers it)"
    }

    /// 未登録のアラートが「前のシナリオ/run の残り」かもしれないという判断材料。
    /// **断定はしない** —— true でも確実な証拠ではなく、false は「今のアプリ由来」の証明でもない
    /// (単に言う根拠が無いだけ)。判断材料は1つだけ: アラートの題名に**今のアプリの表示名**が
    /// 引用符付きで含まれているか(iOS の許可アラートの定型句 `“アプリ名”`。
    /// `OpenURLConsent.confirmButtonRef` と同じ照合形)。含まれていれば今のアプリ由来と見てよいので
    /// 言わない。**題名・今のアプリ名のどちらかが分からなければ黙る**(言えないことは断定しない)
    public static func mayBeLeftover(title: String?, currentAppDisplayName: String?) -> Bool {
        guard let title, !title.isEmpty else { return false }
        guard let name = currentAppDisplayName, !name.isEmpty else { return false }
        return !(title.contains("“\(name)”") || title.contains("\"\(name)\""))
    }

    /// ブリッジの断りの文言が末尾に付けるシナリオ向けの案内(使い方は `StepExecutor.bridgeAlertHandlerAdvice`)
    public static let bridgeAlertHandlerAdvice = "; in a scenario, iosAlertHandler closes it automatically"

    /// ボタンの名前を読めなかったときの対処(同上)
    public static let unreadableButtonsAdvice = "Dismiss it in the scenario instead."

    /// 登録がどれも一致しなかったときの対処(シナリオ向け。ft_batch は書ける形に差し替える)
    public static let registerMatchingAdvice = "Register the one you want pressed with iosAlertHandler(...), or dismiss it in the scenario."

    /// 当たる登録があるのに、待ちの上限で押せずに終わったときの対処
    public static let longerWaitAdvice = "Give the step a longer waitSeconds."

    /// 自動で閉じるのを止めている区間で覆われたときの対処(シナリオだけ。ft_batch には抑止の手が無い)
    public static let suppressedAdvice = "Close the alert in the scenario, or narrow the suppressed range (suppressHandler / disableHandler)."

    /// SpringBoard のシートを出さないための答え方(シナリオ向け。ft_batch は `alertButton` に差し替える)
    public static let denyButtonAdvice = "with its deny button (iosAlertHandler)"

    /// 横向きで出たアラートのボタンを押せなかったときの対処の結び(シナリオ向け。宣言を書けない ft_batch は「縦向きで出す」だけに差し替える)
    /// DSL の書き方(ft_batch は括弧の無い形に差し替える)
    public static let rotateToPortraitCall = "rotateTo(.portrait)"
    public static let raiseInPortrait = "raise it in portrait"
    public static let registerOrRaiseInPortrait = "register iosAlertHandler before the step that raises the alert, or " + raiseInPortrait

    /// 「覆われている」と読めた後の照会の読み方。**聞けなかった回(nil)を「消えた」と読むのは、最後に読めた前面が押したアラートのときだけ**
    /// (題名が同じ・読めない)。押していない・別のアラートが前面だった回は最後に読めた答えを保つ(捨てると、覆われたまま緑・裏のアプリへのタップになる)
    static func frontAfter(_ read: SystemAlertProbeResponse?, last: SystemAlertProbeResponse?, pressedTitle: String?) -> SystemAlertProbeResponse? {
        guard read == nil, let last, isCovered(last) else { return read }
        guard let pressedTitle else { return last }
        return (last.title ?? "").isEmpty || last.title == pressedTitle ? nil : last
    }

    /// 登録の無いアラートへの対処の言い方。**呼び手の書ける手段で言う**(ft_batch はいま出ている1枚を alertButton で押せる)。
    /// `registration` = 事実の文の続き(登録の口を持たない呼び手は空)・`remedy` = 対処の行
    public struct AlertGuidance: Sendable, Equatable {
        public let registration: String
        public let remedy: String
        public init(registration: String, remedy: String) { self.registration = registration; self.remedy = remedy }

        public static let scenario = AlertGuidance(
            registration: " and no iosAlertHandler is registered for it",
            remedy: "Register iosAlertHandler(alert: \"*…*\", button: \"…\") before the step that triggers it, or dismiss it in the scenario")

        /// 前面のアラートに当たる登録があるのに押さなかった・押せなくなった回は「登録が無い」と言わない。
        /// 登録の口を持たない呼び手(`scenario` 以外)の言い方は変えない
        func describing(_ probe: SystemAlertProbeResponse, watchlist: SystemAlertWatchlist, suppressed: Bool) -> AlertGuidance {
            guard self == .scenario else { return self }
            if suppressed, watchlist.rules.contains(where: { SystemAlertDismissal.ruleApplies($0, to: probe) }) {
                return AlertGuidance(registration: " and automatic closing is suppressed here, so the iosAlertHandler registered for it was not used",
                                     remedy: SystemUIGate.suppressedAdvice)
            }
            if watchlist.usedUpRules.contains(where: { SystemAlertDismissal.ruleApplies($0, to: probe) }) {
                return AlertGuidance(registration: " and the iosAlertHandler registered for it has already pressed a button"
                                         + " as many times as its times allows",
                                     remedy: "Raise times: on that iosAlertHandler, or dismiss the alert in the scenario")
            }
            return afterPresses(watchlist.isWatching ? 0 : watchlist.pressedCount)
        }

        /// 登録が全部使い切られた後の、どの登録にも当たらないアラート
        func afterPresses(_ pressed: Int) -> AlertGuidance {
            guard pressed > 0, self == .scenario else { return self }
            return AlertGuidance(
                registration: " and every iosAlertHandler registered in this scenario has already pressed a button"
                    + " as many times as its times allows",
                remedy: remedy)
        }
    }

    /// 登録が無いのに前面に出ていたときの助言(操作を止めない側の文言。失敗文言にも足す)。
    /// `title`/`currentAppDisplayName` は 「前の run の残りかも」判断材料(`mayBeLeftover`)——
    /// 両方揃わなければ何も足さない
    /// `inAppBridge`: 主ドライバが in-app ブリッジ(inapp-boost モード)か。xcuitest モードの主ドライバは OS のイベント経路を通るので
    /// 「in-app ブリッジが背面に届く」は事実でなく、言わない(渡し忘れをコンパイルで止める = 既定値なし)
    public static func unregisteredAdvice(_ described: String?, title: String? = nil,
                                          currentAppDisplayName: String? = nil,
                                          inAppBridge: Bool, guidance: AlertGuidance) -> String {
        let what = described.map { "a system alert (\($0))" } ?? "a system alert"
        var message = "\(what) is in front of the app" + guidance.registration
        if inAppBridge {
            message += " — the in-app bridge still reaches the app behind it, but a person could not"
        }
        if mayBeLeftover(title: title, currentAppDisplayName: currentAppDisplayName) {
            message += ". Its title does not name the current app, so it may be left over from"
                + " a previous scenario or run — it will not go away just because the requesting"
                + " app is terminated, and stays until something answers it"
        }
        return message + FailureTextLayout.remedyLine(guidance.remedy)
    }

    /// 登録が一致して押したが、押す手が失敗した事実(`StepExecutor.dismissSystemAlert` が控える)
    public struct PressFailure: Sendable, Equatable {
        public let label: String
        public let reason: String
        /// 押す要求が届いたか分からない(押し直していない)。false = 押していないと分かっている
        public let mayHaveLanded: Bool
        public init(label: String, reason: String, mayHaveLanded: Bool) {
            self.label = label; self.reason = reason; self.mayHaveLanded = mayHaveLanded
        }
    }

    /// 裏のアプリにもアラートのボタンと同じ指定に当たる要素がある回の事実と対処(ft_batch は対処を `alertButton` に差し替える)。
    /// このステップを残したまま登録しても、登録はステップ自身がアラートを名指す回は押さない = 対処は「このタップを外す」
    public static let sameNameInAppFact = "The app behind the alert also has an element matching this selector, and a selector is"
        + " looked up in the app's screen first, so the step tapped that one, not the alert's button"
    public static let sameNameInAppRemedy = "To press the alert's button, remove this tap and register iosAlertHandler for it before"
        + " the step that raises the alert; to press the app's element, close the alert first"

    /// 横向きの SpringBoard のアラートのボタンは押せない(`StepExecutor.landscapeAlertRemedy` が対処。登録の押しが失敗した回は `registeredLandscapeAlertRemedy`)
    public static let landscapeAlertFact = "The device is in landscape, where a system alert's buttons cannot be pressed"

    /// このステップで押したアラートと、いま前面のアラートの関係。同じ題名は「閉じなかった」のか「同じ題名の次の1枚」かを観測して
    /// いないので、「別のアラート」とも「一致しない」とも言わない
    public enum PressedAlertRelation: Sendable, Equatable {
        case notPressed, sameTitle, anotherTitle, titleUnreadable

        public init(pressedTitle: String?, frontTitle: String?) {
            guard let pressedTitle else { self = .notPressed; return }
            guard let frontTitle, !frontTitle.isEmpty else { self = .titleUnreadable; return }
            self = frontTitle == pressedTitle ? .sameTitle : .anotherTitle
        }
    }

    /// 待ち切れなかったときの失敗の言い分。
    ///
    /// ここに来る時点で登録は必ずある(門が登録の有無で閉じる)。一致しなかったのだから、
    /// 次の一手に要るのは **「登録した名前」と「実際にそのアラートに在る名前」の両方**。
    /// ボタンは `GET /systemalert` が題名と同じ1往復で返しているので出せる。
    /// **読めなかったときは黙らずにそう言う** —— 「出していない」のか「読めなかった」のかで
    /// 受け手の次の一手が変わる
    /// `pressFailure`: 一致して押そうとして失敗した事実。あるときは「一致しない」と言わず、そのとおり言う(横向きで押せない
    /// アラートが「一致しない」と読めた)。`landscapeRemedy`: 横向きのときの対処(呼び手が渡す = 既定を置かない)
    public static func failureMessage(covering: String?, actualButtons: [String],
                                      declaredButtons: [String], pressFailure: PressFailure?, suppressed: Bool, matchesFront: Bool,
                                      pressed: PressedAlertRelation,
                                      landscapeRemedy: String?, inAppBridge: Bool) -> String {
        var message = "system UI is covering the app"
        if let covering { message += " (\(covering))" }
        message += inAppBridge ? ". The in-app bridge could still reach the app, but a person could not, so the step was not performed."
            : ", so the step was not performed."
        if let pressFailure, pressFailure.mayHaveLanded {
            return message + " A registered iosAlertHandler entry (\(declaredButtons.joined(separator: " / "))) matched the button"
                + " \"\(pressFailure.label)\" on it, and a press was sent, but whether it reached the alert is unknown"
                + " (\(pressFailure.reason)). It was not pressed again, and no later reading showed that this alert had closed."
        }
        if let pressFailure {
            message += " A registered iosAlertHandler entry (\(declaredButtons.joined(separator: " / "))) matched the button"
                + " \"\(pressFailure.label)\" on it, but pressing it failed (\(pressFailure.reason)), so the alert stayed."
            if let landscapeRemedy {
                message += " " + landscapeAlertFact + "." + FailureTextLayout.remedyLine(landscapeRemedy)
            }
            return message
        }
        if suppressed {
            // 押さなかったのは抑止のせい。「一致しない」とも「登録せよ」とも言わない
            let labels = actualButtons.filter { !$0.isEmpty }.map { "\"\($0)\"" }.joined(separator: " / ")
            return message + " Automatic closing is suppressed here, so the registered iosAlertHandler entries were not used."
                + (labels.isEmpty ? "" : " Buttons on this alert: \(labels).") + FailureTextLayout.remedyLine(suppressedAdvice)
        }
        // 前面のアラートに当たる登録が残っているのに押さずに終わった(待ちの上限)。「一致しない」と言わない
        if matchesFront, pressed != .sameTitle {
            return message + " A registered iosAlertHandler entry (\(declaredButtons.joined(separator: " / "))) matches it,"
                + " but the step's wait ended before its button was pressed." + FailureTextLayout.remedyLine(longerWaitAdvice)
        }
        // 登録を押し切って外れた後の、次のアラート(登録が無いまま門に来ることは無い)
        let usedUp = "Every registered iosAlertHandler entry has already been used up (times)"
        if pressed == .sameTitle {
            message += " iosAlertHandler has just pressed a button on an alert with this title, but one is still in front"
                + " (it did not close, or another one with that title opened)." + (declaredButtons.isEmpty ? " \(usedUp)." : "")
        } else {
            message += declaredButtons.isEmpty ? " \(usedUp)" + (pressed == .anotherTitle ? ", and this is another alert." : ".")
                : " None of the registered iosAlertHandler entries (\(declaredButtons.joined(separator: " / "))) matched a button on it."
        }
        let actual = actualButtons.filter { !$0.isEmpty }
        if actual.isEmpty {
            message += " This alert reported no button labels, so there is nothing to match"
                + FailureTextLayout.remedyLine(unreadableButtonsAdvice)
        } else {
            message += " Buttons on this alert: "
                + actual.map { "\"\($0)\"" }.joined(separator: " / ") + "."
                + FailureTextLayout.remedyLine(matchesFront ? longerWaitAdvice : registerMatchingAdvice)
        }
        return message
    }
}

/// アラートの門(操作・検証)の予算。ステップの待ちの上限は「閉じても消えないアラートを押し続けない」ためのものなので、1枚押した後に
/// **初めて前面に来た題名**には、閉じて確かめるぶん(`window`)だけ延ばす(`waitSeconds: 0` の検証で、重なった2枚目を照合もせずに落とさない)。
/// 同じ題名では延びないので、延びるのは題名の数まで
struct AlertGateBudget {
    private(set) var deadline: ContinuousClock.Instant
    let window: Duration
    private var seen: Set<String> = []

    init(deadline: ContinuousClock.Instant, window: Duration) {
        self.deadline = deadline
        self.window = window
    }

    mutating func note(front: SystemAlertProbeResponse?, afterPress: Bool, now: ContinuousClock.Instant) {
        guard let front, front.present, let title = front.title, !title.isEmpty, seen.insert(title).inserted, afterPress else { return }
        deadline = max(deadline, now.advanced(by: window))
    }

    /// 届いたか分からない押しの後は、閉じ終わるのを見るぶんだけ延ばす(応答の時間切れだけで予算を使い切り、閉じたアラートを赤にしない)
    mutating func noteUncertainPress(at pressed: ContinuousClock.Instant) {
        deadline = max(deadline, pressed.advanced(by: window))
    }
}
