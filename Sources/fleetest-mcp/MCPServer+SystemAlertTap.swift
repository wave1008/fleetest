// ft_tap alertButton: — 前面のシステムアラート(SpringBoard)か、無ければアプリ内のアラートのボタンを、アプリへのセッションを保ったまま押す。
// 以前は ft_launch(springboard)→ ft_tap(ref)→ ft_launch(resume)の3回が要った。

import Foundation
import FTCore

extension MCPServer {

    /// **押すのはエージェントが名指ししたボタンだけ**(自動では押さない。ツールが自分で閉じる範囲 =
    /// 何も決めないボタンと権限の拒否側は広げない)。XCUITest は SpringBoard を掴める。
    /// 順序: 照会(`/systemalert`)でボタンの実在を確かめる →
    /// SpringBoard へ向ける(ft_launch の springboard と同じ非破壊の経路)→ 同じラベルの button を押す →
    /// **元のアプリへ attach で向け直す**(activate は使わない = 前面確認だけ。CLAUDE.md の attach の規律)
    /// alertButton を撃ったが押せるボタンが無いときの断り。アプリ内のアラートが前面なら(名指したボタンが無かった)そのボタンを並べる
    static func noSystemAlertRefusal(_ label: String,
                                     inApp: (alert: ElementInfo, buttons: [String], buttonRefs: [Int])?) -> String {
        guard let inApp else { return "alertButton: no alert is in front of the app — nothing was tapped" }
        return "alertButton: the alert in front is the app's own \(RefGuard.describe(inApp.alert)), and it has no button"
            + " \"\(label)\"" + inAppAlertButtonsClause(buttons: inApp.buttons, refs: inApp.buttonRefs)
            + " — nothing was tapped. Pass one of its buttons as alertButton"
    }

    func tapSystemAlertButton(_ label: String, driver d: AppDriver,
                              args: [String: Any]) async throws -> [[String: Any]] {
        let pressed = try await pressSystemAlertButton(label, driver: d, args: args, restFollows: false)
        return text(pressed.sentence + waitForWithoutSnapshotAfterNote(args)
            + (await snapshotAfterBody(args, outsideTheAppTree: pressed.outsideTheAppTree)))
    }

    /// `alertButton` を本来の操作(selector / ref / text 等)と一緒に渡された呼び出しの前段: ボタンを押してアプリへ向け直し、
    /// その1文を返す(呼び手が操作の結果の前に付ける)。押せなければ投げる = 本来の操作も撃たない。
    /// 実測(Apple マップの計測): 許可のアラートが操作のたびに後から出て、断られる → 押す → 撃ち直す で1周あたり4〜6回の呼び出しを使っていた
    func pressingSystemAlertFirst(_ args: [String: Any], driver d: AppDriver) async throws -> String {
        guard let button = try Self.stringArgument(args, "alertButton") else { return "" }
        return try await pressSystemAlertButton(button, driver: d, args: args, restFollows: true).sentence + " Then: "
    }

    /// `alertButton` と本来の操作を1回の呼び出しで: 先にボタンを押し(押せなければ何も撃たずに投げる)、
    /// `alertButton` を外した引数で本来の操作を撃つ。応答の先頭に押した1文を付ける。操作が失敗したら、押したことを添えて投げる
    /// (アラートはもう閉じている = 撃ち直すなら alertButton を外す)
    func withSystemAlertPressedFirst(_ args: [String: Any],
                                     _ body: ([String: Any]) async throws -> [[String: Any]]) async throws -> [[String: Any]] {
        guard args["alertButton"] != nil else { return try await body(args) }
        let prefix = try await pressingSystemAlertFirst(args, driver: try await driver(args))
        var rest = args
        rest.removeValue(forKey: "alertButton")
        var content: [[String: Any]]
        do {
            content = try await body(rest)
        } catch {
            throw MCPError(prefix + error.localizedDescription
                + " (alertButton was already pressed — do not pass it again for that alert)")
        }
        if let i = content.firstIndex(where: { $0["type"] as? String == "text" }), let first = content[i]["text"] as? String {
            content[i]["text"] = prefix + first
        } else {
            content.insert(["type": "text", "text": prefix], at: 0)
        }
        return content
    }

    /// 前面のシステムアラートのボタンを押し、セッションをアプリへ戻す(無ければアプリ内のアラート)。戻り値は「押した・どこへ戻ったか」の1文と、
    /// 押した相手がアプリの木の外(SpringBoard)だったか(snapshotAfter の前後比較に渡す)
    /// `restFollows` = 押した後に本来の操作が続く(アプリ内のアラートを押した後にまたアラートが前面なら、続きを撃たずに投げる)
    func pressSystemAlertButton(_ label: String, driver d: AppDriver, args: [String: Any],
                                restFollows: Bool) async throws -> (sentence: String, outsideTheAppTree: Bool) {
        let key = Self.sessionKey(args)
        let probe: SystemAlertProbeResponse?
        SlowCallWatchdog.mark(Self.askingSystemAlertPhase)
        switch await d.systemAlert() {
        case .value(let answer): probe = answer
        case .notAnswerable:
            throw MCPError("alertButton: this driver cannot check for a system alert (on Android a system dialog is in the"
                + " element list — tap its button by ref) — nothing was tapped")
        case .failed(let reason):
            throw MCPError("alertButton: could not check for a system alert"
                + " (\(reason)) — nothing was tapped")
        }
        guard let alert = probe, alert.present else {
            // システムのアラートが無く、アプリ内のアラートに名指したボタンがあればそれを押す(計測: アプリ内のお知らせで断られ →
            // OK を押す → 撃ち直す、の2往復を払っていた。システムのアラートと同じく押すのは名指したボタンだけ)
            SlowCallWatchdog.mark(Self.pressingInAppAlertPhase)
            if let pressed = try await pressInAppAlertButton(label, driver: d, args: args, restFollows: restFollows) { return (pressed, false) }
            // **前面がアプリ内のアラートなら、それとボタンの ref を名指す**(計測: アプリ内アラートへ alertButton を撃ち、
            // この断りだけでは何で押すのか分からなかった)。撮り直すのは断る経路だけ
            let inApp = (try? await freshSnapshot(d, args: args)).flatMap { Self.frontInAppAlertWithButtons($0) }
            // 名指した ref を返した世代として印す(印さないと後の撮影で世代ごと捨てられ、案内した ref が失効する)
            if inApp != nil { markLastGenerationDelivered(args: args) }
            throw MCPError(Self.noSystemAlertRefusal(label, inApp: inApp))
        }
        let title = alert.title.map { "\"\($0)\"" } ?? "(untitled)"
        guard alert.buttons.contains(where: { Self.alertButtonMatches($0, label) }) else {
            throw MCPError("alertButton: the system alert \(title) has no button \"\(label)\" — its"
                + " buttons are \(alert.buttons.map { "\"\($0)\"" }.joined(separator: " / ")). Nothing was tapped")
        }
        let returnTo = launchedBundleIDs[key].flatMap { $0 == Self.springboardBundleID ? nil : $0 }
            ?? lastSnapshots[key]?.sessionBundleID.flatMap { $0 == Self.springboardBundleID ? nil : $0 }
        // **SpringBoard へ向けた後の失敗(木が読めない・ref が古い・横向きで 422)でも元のアプリへ向け直して抜ける**
        // (向けたまま抜けると、以後の ft_snapshot は「ホーム画面の木」・ft_status は springboard と言い続ける)
        func reattachOnFailure() async { if let app = returnTo { try? await d.attach(bundleID: app) } }
        SlowCallWatchdog.mark(Self.pointingAtSpringBoardPhase)
        try await d.launch(bundleID: Self.springboardBundleID)
        SlowCallWatchdog.mark(Self.readingSpringBoardPhase)
        let board: SnapshotResponse
        do { board = try await d.snapshot() } catch { await reattachOnFailure(); throw error }
        // **アラートの中の button だけ**を見る(ホーム画面にも同じ文字のアイコンがありうる)
        let inAlert = Self.systemAlertButtons(in: board)
        let named = inAlert.filter { Self.alertButtonMatches($0.button.label, label) }
        func pressable(_ hit: (alert: ElementInfo, button: ElementInfo)) -> FTRect? {
            SystemAlertDismissal.pressableFrame(of: hit.button, inAlert: hit.alert, isDescendant: true, screen: board.screen)
        }
        guard let button = named.first(where: { pressable($0) != nil }), let frame = pressable(button) else {
            await reattachOnFailure()
            if let outside = named.first {
                throw MCPError("alertButton: the button \"\(label)\" of the alert \(title) extends beyond the alert's frame"
                    + " (button \(Self.frameText(outside.button.frame)), alert \(Self.frameText(outside.alert.frame))"
                    + (board.screen.height > board.screen.width
                        ? ") and too little of it is visible inside to press — nothing was tapped"
                        : " — typically the device is in landscape and SpringBoard reports portrait coordinates), so a tap would miss"
                            + " — nothing was tapped. Rotate to portrait (ft_rotate) and retry"))
            }
            throw MCPError("alertButton: the alert \(title) listed \"\(label)\" but SpringBoard's tree has"
                + " no such button inside an alert (it may have just closed) — nothing was tapped")
        }
        SlowCallWatchdog.mark(Self.tappingAlertButtonPhase)
        do {
            try await sendingStep("tap system alert button \"\(label)\"", args: args, keepsTapMemory: true) {
                // はみ出すボタンは見えている部分の中心を押す。`/tap` の ref は枠全体の中心を押す(直すのは `/systemui/tap` だけ)
                if frame == button.button.frame { try await d.tap(ref: button.button.ref) } else { try await d.tap(x: frame.centerX, y: frame.centerY) }
            }
        } catch { await reattachOnFailure(); throw error }
        expectMoreSystemAlerts(args: args)
        recordAction(InteractionLog.Entry(
            step: nil,
            unresolved: "pressed \"\(label)\" on the system alert \(title) — in a scenario, declare it with"
                + " iosAlertHandler instead",
            summary: "tap system alert button \"\(label)\""), args: args, keepsTapMemory: true)
        var back = " The session is still pointed at SpringBoard (the app to return to is not known) —"
            + " ft_launch your app with resume: true to go back to it with its state kept."
        if let app = returnTo {
            SlowCallWatchdog.mark(Self.reattachingPhase)
            do {
                try await d.attach(bundleID: app)
                back = " The session is back on \(app)."
            } catch {
                // **向け直せないことを伝えて止める**(activate へ倒さない: 前面でないアプリを前面化すると
                // 画面を動かす。押した結果、別のアラートや別のアプリが前に出ていることがある)
                back = " Could not re-attach to \(app) (\(error.localizedDescription)) — something other"
                    + " than the app may be in front (another alert?). Check with ft_snapshot."
            }
        }
        // 押した後も同じ題名のアラートが前面なら「Pressed」と言わない(閉じなかった・同題の次のアラート。撃ち直さない)
        SlowCallWatchdog.mark(Self.askingSystemAlertPhase)
        let afterPress = await d.systemAlert().value
        // 続きがあるのに押した後の前面を照会で言えない(失敗・答えられない)なら、続きは送らない(別のアラートが開いていれば座標がそこへ届く)
        if restFollows, afterPress == nil {
            throw MCPError("Pressed \"\(label)\" on the system alert \(title), but what is in front afterwards could not be read."
                + "\(back) The rest of this call was not sent — check with ft_snapshot, then send it again")
        }
        // 続きが宣言(iosAlertHandler)で閉じるアラートなら送ってよい(手の開始時に実行器が閉じてから撃つ)
        if restFollows, let after = afterPress, after.present, after.title != alert.title,
           Self.leadingAlertRules(args).contains(where: { SystemAlertDismissal.ruleApplies($0, to: after) }) {
            return ("Pressed \"\(label)\" on the system alert \(title); another one declared in steps came up.\(back)", true)
        }
        // 押した後に別の(題の違う)アラートが前面なら、続きの操作は送らない(座標の続きはそのアラートへ黙って届く。撃ち直しもしない)
        if restFollows, let after = afterPress, after.present, after.title != alert.title {
            let next = after.title.map { "\"\($0)\"" } ?? "(untitled)"
            throw MCPError("Pressed \"\(label)\" on the system alert \(title), and then another system alert \(next) was in front."
                + "\(back) The rest of this call was not sent — answer that alert first (ft_tap alertButton:)")
        }
        if let after = afterPress, after.present, after.title == alert.title {
            let still = "Pressed \"\(label)\" on the system alert \(title), but an alert with the same title is still in front"
                + " (it did not close, or another one with that title opened).\(back) Check with ft_snapshot — the press was not repeated."
            if restFollows { throw MCPError(still + " The rest of this call was not sent.") }
            return (still, true)
        }
        return ("Pressed \"\(label)\" on the system alert \(title).\(back)", true)
    }

    /// ft_batch の `launch:` と一緒の `alertButton`: 起動の後に出るアラートを待ってから押す(起動直後はまだ出ていないのが普通)。
    /// 待つ上限はセレクタの手の既定の待ち(`tap '<ボタン>'` を1手目に書いたのと同じ)。出なければ押す側の断りで落ちる
    func pressAlertAfterLaunch(_ label: String, driver d: AppDriver, args: [String: Any]) async throws -> String {
        let clock = ContinuousClock()
        let start = clock.now
        waiting: while clock.now - start < .seconds(FlowStep.defaultWaitSeconds) {
            switch await d.systemAlert() {
            case .value(let alert) where alert.present: break waiting
            case .value: break
            case .notAnswerable, .failed: break waiting  // 押す側が理由を言って断る
            }
            // アプリ自身のアラートは、名指したボタンを持つものだけ待つのをやめる理由になる
            if let tree = try? await d.snapshot(bypassingCache: d.supportsCacheBypass),
               let alert = AlertTreeScope.frontInAppAlert(in: tree),
               AlertTreeScope.buttonLabels(of: alert, in: tree).contains(where: { Self.alertButtonMatches($0, label) }) { break waiting }
            try await Task.sleep(for: .seconds(FocusWait.pollSeconds))
        }
        let waited = String(format: "%.1f", Double((clock.now - start) / .milliseconds(1)) / 1000)
        do {
            return try await pressSystemAlertButton(label, driver: d, args: args, restFollows: true).sentence
        } catch {
            throw MCPAnnotatedError(underlying: error, suffix: "", prefix: "waited \(waited)s for the alert after the launch: ")
        }
    }

    static let springboardBundleID = "com.apple.springboard"

    /// 前面のアプリ内アラート(木の中の alert)の、名指したボタンを押す。そのアラートが無い・ボタンが無ければ nil(呼び手が断る)。
    /// 撮るのは素の木(世代に入れない = 呼び手の ref の世代を動かさない)で、**撮ってすぐその木の ref で押す**(ref は最後に撮った木でだけ有効)。
    /// 押した後に1回撮り直し、**どれかの**アラートがまだ前面なら(閉じなかった・次のアラートが開いた。題名では見分けない = 無題・同じ題名の
    /// 連鎖を取り違える)名指し、続きがあれば撃たずに投げる(座標の続きはアラートへ黙って届く)。
    /// 待たない: XCUITest のタップは画面が落ち着くまで返らないので、閉じるアラートはこの1回の読みで消えている
    func pressInAppAlertButton(_ label: String, driver d: AppDriver, args: [String: Any],
                               restFollows: Bool) async throws -> String? {
        let tree = try await d.snapshot(bypassingCache: d.supportsCacheBypass)
        guard let alert = AlertTreeScope.frontInAppAlert(in: tree),
              let button = AlertTreeScope.buttonElements(of: alert, in: tree)
                .first(where: { Self.alertButtonMatches($0.label, label) }) else { return nil }
        let title = RefGuard.describe(alert)
        SlowCallWatchdog.mark(Self.tappingAlertButtonPhase)
        try await sendingStep("tap in-app alert button \"\(label)\"", args: args, keepsTapMemory: true) { try await d.tap(ref: button.ref) }
        recordAction(InteractionLog.Entry(
            step: nil,
            unresolved: "pressed \"\(label)\" on the app's \(title) — in a scenario, tap that button where the alert appears",
            summary: "tap in-app alert button \"\(label)\""), args: args, keepsTapMemory: true)
        let pressed = "Pressed \"\(label)\" on the app's \(title)."
        SlowCallWatchdog.mark(Self.readingInAppAlertAfterPhase)
        let after = try await d.snapshot(bypassingCache: d.supportsCacheBypass)
        guard let front = AlertTreeScope.frontInAppAlert(in: after) else { return pressed }
        let named = " After the press, \(RefGuard.describe(front)) is in front of the app"
            + Self.inAppAlertButtonsClause(buttons: AlertTreeScope.buttonLabels(of: front, in: after), refs: [])
            + " (the same alert did not close, or another one opened)"
        guard restFollows else { return pressed + named + "." }
        throw MCPError(pressed + named + ", so the rest of this call was not sent — check it with ft_snapshot")
    }

    /// システムアラートの扱い方の案内(断り・注記が共有する)。**SpringBoard を開いて ref で押す3手を案内しない** ——
    /// 計測で ft_type の失敗がその古い手順を返し、ft_tap の断り(alertButton)と食い違った
    static let pressSystemAlertAdvice = "press its button with `ft_tap alertButton: \"<button>\"` (it returns to your"
        + " app; ft_tap / ft_type / ft_batch also take alertButton with their target to press it and then act, in one call)"

    /// SpringBoard の木のうち、alert の部分木にある button を、属する alert と対で返す(preorder + depth で alert の子孫を取る)。
    /// 押せるかは呼び手が `SystemAlertDismissal.pressableFrame` で見る
    static func systemAlertButtons(in board: SnapshotResponse) -> [(alert: ElementInfo, button: ElementInfo)] {
        var result: [(alert: ElementInfo, button: ElementInfo)] = []
        var current: (depth: Int, alert: ElementInfo)?
        for element in board.elements {
            if let c = current, element.depth <= c.depth { current = nil }
            if ElementInfo.normalizedType(element.type) == "alert" {
                current = (element.depth, element)
                continue
            }
            if let c = current, ElementInfo.normalizedType(element.type) == "button" {
                result.append((c.alert, element))
            }
        }
        return result
    }

    static func frameText(_ f: FTRect) -> String {
        "(\(Int(saturating: f.x)),\(Int(saturating: f.y)) \(Int(saturating: f.width))x\(Int(saturating: f.height)))"
    }
}

extension MCPServer {
    /// `iosAlertHandler(button:)` の完全一致の分岐と同じ照合(`FlowMatchMode.exact` + 画面の文字の正規化)
    static func alertButtonMatches(_ buttonLabel: String?, _ wanted: String) -> Bool {
        FlowMatchMode.exact.matches(buttonLabel, wanted, normalization: .text)
    }
}
