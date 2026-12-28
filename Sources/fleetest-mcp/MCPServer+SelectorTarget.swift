// MCPServer+SelectorTarget.swift
// ft_tap / ft_type / ft_long_press / ft_double_tap / ft_clear_input の `selector`(ref・座標の代わりの指し方)

import Foundation
import FTAndroid
import FTCore

extension MCPServer {
    /// `selector` を取る単発操作。**ref の経路へ畳むだけ**(門・撮り直し・付け替え・被覆の拒否・記録は ref の経路が全部持つ。
    /// 2つ目の門を書かない)。排他は `exclusiveArgumentGroups`
    static let selectorTargetTools: Set<String> = ["ft_tap", "ft_type", "ft_long_press", "ft_double_tap", "ft_clear_input", "ft_set_picker_value", "ft_set_slider_value"]

    /// 撮り直した木で selector を DSL と同じ解決(`LocatorResolver.resolveDetailed`)にかけ、当たった要素と複数一致の注記を返す。
    /// 一致なしは何も撃たずに断る。**複数一致は DSL の tap と同じ要素(ツリー順で `[n]` 番目・既定は先頭)を採る**
    /// `inferring`: 容器推定(`containerInferenceEnabled(args)` = プロファイルの値。ステップに載せないと解決が環境変数だけを見る)
    static func resolveSelectorTarget(_ text: String, in snapshot: SnapshotResponse, isAndroid: Bool,
                                      inferring: Bool, framework: AppUIFramework? = nil,
                                      act: SelectorAct = .tap) throws -> (element: ElementInfo, note: String) {
        let parsed = try parseSelectorArgument(text, argument: "selector")
        var step = selectorStep(parsed, act)
        step.containerInference = inferring
        guard let resolved = LocatorResolver.resolveDetailed(step: step, in: snapshot) else {
            throw MCPError(noMatchMessage(text, parsed: parsed, in: snapshot, isAndroid: isAndroid, framework: framework,
                                          offscreenListHint: true, snapshotAdvice: true))
        }
        // 序数 `[n]` と相対セレクタは「複数のうちの1つ」を自分で選んだ書き方なので数えない
        let used = resolved.usedFallback ?? parsed.primary
        guard used.index == nil, used.relative?.isEmpty ?? true else { return (resolved.element, "") }
        let total = separateMatchCount(used, acted: resolved.element, in: snapshot)
        guard total > 1 else { return (resolved.element, "") }
        return (resolved.element, "note: selector \(text) matched \(total) separate elements; acted on [\(resolved.element.ref)]"
            + " — the same one a scenario line would pick. To name one, write its #id, a longer label, or a"
            + " scoped/indexed form (ft_snapshot's \"write one of these instead\" notes list writable ones).\n")
    }

    /// 一致なしの本文。`offscreenListHint`: 「一覧の外なら ft_scroll_to」を添えるか(前面のダイアログを名指す経路が、関所の断る形でだけ外す =
    /// `ownDialogMissMessage(windows:snapshot:miss:)`)。`snapshotAdvice`: 「ft_snapshot を撮れ」を添えるか(今の画面を添える形 = `frontAppChangedMiss` は外す)
    static func noMatchMessage(_ text: String, parsed: FTSelector, in snapshot: SnapshotResponse, isAndroid: Bool,
                               framework: AppUIFramework?, offscreenListHint: Bool, snapshotAdvice: Bool) -> String {
        "no element matches \(text) on the current screen — nothing was sent."
            + notationHint(text, in: snapshot) + similarLabelsHint(text, in: snapshot)
            + childlessScopeHint(parsed.primary, in: snapshot, isAndroid: isAndroid, framework: framework)
            + hiddenOrOffscreenHint(in: snapshot, isAndroid: isAndroid, offscreenListHint: offscreenListHint)
            + (snapshotAdvice ? " Take an ft_snapshot to read the current labels/ids." : "")
    }

    /// 一致なしで、読んだ木が起こしたアプリのものでない(Android の権限ダイアログ等 = 窓ごと別のアプリ。アラートの判定には掛からない)なら、
    /// そう言って今の画面を添える文の頭。初見の評価(Google マップ)で、この断りの次に必ず ft_snapshot を撮っていた —— その1回を省く。
    /// **探したのは前面の木**(起こしたアプリの木ではない)なので「その木では」と言う(「裏に無い」と読ませない)。一覧の外の案内も添えない(前面の画面を送らせない)。
    /// どちらかのアプリが不明・同じ・シェード(systemui。閉じ方は木の注記が言う)なら nil(従来の文)
    static func frontAppChangedMiss(_ selector: String, parsed: FTSelector, launched: String?, snapshot: SnapshotResponse,
                                    isAndroid: Bool, framework: AppUIFramework?) -> String? {
        guard let launched, let now = snapshot.sessionBundleID, now != launched,
              now != SystemUITreeKind.systemUIPackage else { return nil }
        let miss = noMatchMessage(selector, parsed: parsed, in: snapshot, isAndroid: isAndroid, framework: framework,
                                  offscreenListHint: false, snapshotAdvice: false)
        return "refusing: the tree in front belongs to \(now), not \(launched), and the selector was looked up in that tree"
            + " (shown below — act on it from there). In that tree, " + miss
    }

    /// 一致なしの断りに今の画面を添えるときの一言(「ft_snapshot を撮れ」の代わり)
    static let currentScreenShownBelow = " The current screen is shown below."

    /// 一致なしの断りに添える「木に無い理由の候補」。キーボードが出ていれば、窓が縮んで下の要素が木から消えている
    /// (Android と、iOS の Compose Multiplatform = 窓をキーボードの上へ詰める。iOS の他の作りは覆われても木に残るので「消えうる」と言う)。
    /// MCP の ft_tap / ft_type はキーボードを閉じない(シナリオの tap / type は閉じる)ので、閉じる手を先に言う。判定は共有の `KeyboardWait.isShown`
    static func hiddenOrOffscreenHint(in snapshot: SnapshotResponse, isAndroid: Bool, offscreenListHint: Bool = true) -> String {
        if KeypadPopover.hidesApp(snapshot) {
            return " \(KeypadPopover.fact): close it with ft_hide_keyboard and look again."
        }
        if KeyboardWait.fullScreenKeyboardHidingTree(snapshot) != nil {
            return " A full-screen soft keyboard (such as the landscape extract view) is up and hides the app's whole window"
                + " from the tree: close it with ft_hide_keyboard and look again."
        }
        if KeyboardWait.isShown(snapshot) {
            if isAndroid {
                return " The soft keyboard is up — on Android, what sits below it leaves the tree: close it with"
                    + " ft_hide_keyboard and look again."
            }
            return " The soft keyboard is up. If this app shrinks its window above it (Compose Multiplatform does), what sat"
                + " below it drops out of the tree (a screen the keyboard pushes up can also lose rows off its top edge): close it with ft_hide_keyboard and look again (still missing = not on this screen)."
        }
        return offscreenListHint ? " If it is outside the visible part of a list, ft_scroll_to it first, then act on it." : ""
    }

    /// 呼び手の `args` が selector を持つなら、解決して `ref` を足した引数で `run` を撃つ(`selector` は残す = 下書きが読む)。
    /// 解決は撮り直した木で行う(ref の番号は撮り直しで消えるが selector は消えない、が使う理由)
    /// `act` = シナリオの行の動詞(同じセレクタでも、欄を操作する行と、文字の位置を押す行で相手が違う)
    func withSelectorTarget(_ args: [String: Any], _ act: SelectorAct = .tap,
                            run: ([String: Any]) async throws -> [[String: Any]]) async throws -> [[String: Any]] {
        guard let selector = args["selector"] as? String else { return try await run(args) }
        let d = try await driver(args)
        let isAndroid = bridges[Self.sessionKey(args)] == "android" || d is AndroidDriver
        SlowCallWatchdog.mark("reading the tree to resolve the selector")
        var snapshot = try await freshSnapshot(d, args: args)
        let target: (element: ElementInfo, note: String)
        // 一致なしは何も撃っていないので、シナリオの行と同じ回数・間隔(`LocatorRetry.defaultAttempts` と
        // `PollBackoff`。合計約 0.7 秒)だけ撮り直して探す(遷移の直後の1回で断ると、直後に現れる要素で外れた = Apple マップの実測)
        var backoff = PollBackoff()
        var attempt = 0
        while true {
            do {
                target = try Self.resolveSelectorTarget(selector, in: snapshot, isAndroid: isAndroid,
                                                        inferring: containerInferenceEnabled(args),
                                                        framework: knownUIFramework(args: args), act: act)
                break
            } catch let miss as MCPError {
                let parsed = try? Self.parseSelectorArgument(selector, argument: "selector")
                guard attempt < LocatorRetry.defaultAttempts, let parsed else {
                    // 文法の誤りはアラートを閉じても直らないので、アラートを名指さない(問い合わせも撃たない)
                    guard parsed != nil else { throw miss }
                    // 一致なしは ref の経路(アラートの門)へ届かないので、前面のアラートはここで名指す(読み手は木だけ見て探し続ける)
                    let alertClause = await Self.frontAlertClause(snapshot, driver: d)
                    if alertClause.isEmpty, isAndroid,
                       let dialog = await ownDialogMissMessage(selector, parsed: parsed!, snapshot: snapshot,
                                                               framework: knownUIFramework(args: args), driver: d, args: args) {
                        throw MCPError(dialog)
                    }
                    // アプリ自身のダイアログ(より具体的な名指し)の後。木が別のアプリのものなら今の画面を添える
                    if alertClause.isEmpty, let changed = Self.frontAppChangedMiss(
                        selector, parsed: parsed!, launched: launchedBundleIDs[Self.sessionKey(args)], snapshot: snapshot,
                        isAndroid: isAndroid, framework: knownUIFramework(args: args)) {
                        throw MCPError(changed + "\n"
                            + Self.dialogRetryHint(tool: Self.currentTool, args: args, selector: selector, snapshot: snapshot)
                            + (await attachedCurrentScreen(snapshot, driver: d, args: args)))
                    }
                    // snapshotAfter を頼んだ呼び出しには今の画面を添える(断りの次に必ず ft_snapshot を撮っていた = Apple マップの計測。
                    // ft_batch の失敗も木を添える)。頼んでいなければ従来の「ft_snapshot を撮れ」。
                    // 上のアプリ自身のダイアログの断りには添えない(ダイアログの窓は木に載らず、添えた木は裏の要素を押させる)
                    guard (args["snapshotAfter"] as? Bool) == true else {
                        throw MCPError(Self.selectorMissMessage(miss.message, alertClause: alertClause))
                    }
                    let shown = Self.noMatchMessage(selector, parsed: parsed!, in: snapshot, isAndroid: isAndroid,
                                                    framework: knownUIFramework(args: args), offscreenListHint: true,
                                                    snapshotAdvice: false) + Self.currentScreenShownBelow
                    throw MCPError(Self.selectorMissMessage(shown, alertClause: alertClause) + "\n"
                        + (await attachedCurrentScreen(snapshot, driver: d, args: args)))
                }
                attempt += 1
                try await Task.sleep(for: backoff.nextDelay())
                snapshot = try await freshSnapshot(d, args: args)
            }
        }
        // 複数のホイールに当たるセレクタは、シナリオの行と同じく撃たずに断る(判定は DSL と共有)
        if Self.currentTool == "ft_set_picker_value", let parsed = try? Self.parseSelectorArgument(selector, argument: "selector"),
           let count = PickerValueMatch.ambiguousWheelCount(parsed.primary, in: snapshot.elements) {
            throw MCPError("selector \(selector) matches \(count) picker wheels, so which one to turn is ambiguous — nothing was"
                + " sent (a scenario line refuses it too). Add an index ([1], [2], …) or name one wheel; ft_snapshot lists them as"
                + " pickerWheel, and ft_set_picker_value with ref prints a selector for the one it turned.")
        }
        var resolved = args
        resolved["ref"] = target.element.ref
        sessions[Self.sessionKey(args), default: DeviceSession()].selectorJustRead = snapshot
        defer { sessions[Self.sessionKey(args), default: DeviceSession()].selectorJustRead = nil }
        var out = try await run(resolved)
        guard !target.note.isEmpty, !out.isEmpty, let first = out[0]["text"] as? String else { return out }
        out[0]["text"] = target.note + first
        return out
    }

    /// スコープの容器は見つかったが木の上で中身を持たない(判定は `LocatorResolver.childlessScopeContainer` を DSL と共有・文言はここ)
    static func childlessScopeHint(_ locator: FlowLocator, in snapshot: SnapshotResponse, isAndroid: Bool,
                                   framework: AppUIFramework? = nil) -> String {
        guard let container = LocatorResolver.childlessScopeContainer(of: locator, in: snapshot.elements, screen: snapshot.screen) else { return "" }
        // 理由は DSL と同じ選び方(葉の型なら中身を持たない型・iOS の入れ物の型だけ CMP の平坦化)
        let reason: String
        if !LocatorResolver.childlessContainerIsGroup(container) {
            reason = " (it is \(EnglishArticle.indefinite(container.type)), which holds no other elements)"
        } else if LocatorResolver.childlessScopeMayBeComposeFlattening(isAndroid: isAndroid, framework: framework) {
            reason = " (on iOS, Compose Multiplatform lists the contents of a Row/Column that only has a testTag beside it)"
        } else {
            reason = ""
        }
        return " The scope's container \(RefGuard.describe(container)) has nothing under it in the tree\(reason), so a `>>` scope"
            + " on it never matches — drop the scope and use a unique #id, a label, or a relative selector (#neighbour:right)."
    }

    /// 一致なしの断り。**前面のアラートがあるならそれを先頭に置く**(末尾に置くと主文の「no element matches」だけ読まれ、
    /// 「要素が無い」と誤読された = Apple マップの計測で、アラートの陰の #TransitButton)
    static func selectorMissMessage(_ miss: String, alertClause: String) -> String {
        alertClause.isEmpty ? miss : "refusing: " + alertClause + " Behind it, " + miss
    }

    /// Android で一致なしのとき、前面の窓を1回聞き(adb。失敗の経路だけ)、アプリ自身のダイアログの窓があれば先頭で名指す
    /// (ダイアログの窓は木に載らず、裏の要素は待っても出ない = DSL の `ownDialogHint` と同じ趣旨。窓の絞りは関所と同じ `OwnDialogWindows.namedWithoutPoint`)。
    /// 対象は関所(`wireDialogSearchGate`)と同じ問い = 起こしたアプリ、無ければ木の持ち主。どちらも serial も分からなければ聞かない = nil(従来の文)
    func ownDialogMissMessage(_ selector: String, parsed: FTSelector, snapshot: SnapshotResponse, framework: AppUIFramework?,
                              driver: AppDriver, args: [String: Any]) async -> String? {
        let key = Self.sessionKey(args)
        let launched = launchedBundleIDs[key]
        guard let package = launched ?? snapshot.sessionBundleID,
              let serial = (driver as? AndroidDriver)?.serial ?? (args["serial"] as? String) ?? connectedAndroidSerials[key]
        else { return nil }
        let query = androidForegroundWindowLines
        let lines = await Self.runOffCooperativePool(name: "fleetest-mcp-own-dialog") {
            query(package, launched, serial)
        }
        return Self.ownDialogMissMessage(windows: lines, snapshot: snapshot) { listHint in
            Self.noMatchMessage(selector, parsed: parsed, in: snapshot, isAndroid: true, framework: framework, offscreenListHint: listHint,
                                snapshotAdvice: true)
        }
    }

    /// 文言(純粋関数)。「裏にある」とは言い切らない(木は窓を跨いで読まれる = 対象がダイアログの中にある形もある)。
    /// 「一覧の外なら ft_scroll_to」は、ft_scroll_to の既定(縦・枠なし)の探索を関所 `ScrollStartCover.ownDialogSearchGate` が断る形
    /// (窓の中の送れる一覧が0個・複数)では添えない。一覧が1つ(払いをその一覧へ固定して通す)・関所に掛からない形では添える
    static func ownDialogMissMessage(windows: [String], snapshot: SnapshotResponse, miss: (_ offscreenListHint: Bool) -> String) -> String? {
        let own = OwnDialogWindows.namedWithoutPoint(windows)
        guard !own.isEmpty else { return nil }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .up, intent: .search, screen: snapshot.screen)
        let scrollRefused: Bool
        if case .refuse = ScrollStartCover.ownDialogSearchGate(in: snapshot, ownWindows: own, at: start, vertical: true) {
            scrollRefused = true
        } else {
            scrollRefused = false
        }
        return "refusing: the app's own dialog window is in front of the app (\(own.joined(separator: ", ")))"
            + " — if the target is behind it, close the dialog first; waiting or retrying will not bring it back. "
            + { $0.prefix(1).uppercased() + $0.dropFirst() }(miss(!scrollRefused))
    }

    /// 一致なしの断りに添える前面のアラート(アプリ内はボタンの ref つき・無ければシステムのアラートを1問だけ聞く)。無ければ空
    static func frontAlertClause(_ snapshot: SnapshotResponse, driver: AppDriver) async -> String {
        if let (alert, buttons, refs) = frontInAppAlertWithButtons(snapshot) {
            return "\(RefGuard.describe(alert)) is in front of the app"
                + inAppAlertButtonsClause(buttons: buttons, refs: refs)
                + " — handle it first (ft_tap alertButton: \"<button>\" presses it; ft_tap / ft_type / ft_batch also take alertButton with their target to press it and then act, in one call)."
        }
        guard let system = await frontSystemAlert(driver: driver) else { return "" }
        return "\(system) — handle it first (ft_tap alertButton:)."
    }

    /// アプリ内アラートのボタンの列挙(ref つき = そのまま ft_tap に渡せる)。ボタンが無ければ空。
    /// 一致なしの断り・ft_scroll_to の断り・alertButton の断りが共有する
    static func inAppAlertButtonsClause(buttons: [String], refs: [Int]) -> String {
        guard !buttons.isEmpty else { return "" }
        let named = buttons.enumerated().map { index, label in
            refs.count == buttons.count ? "[\(refs[index])] \"\(label)\"" : "\"\(label)\""
        }.joined(separator: " / ")
        return " (buttons: \(named))"
    }

    /// ロケータに当たる**別々の**要素の数(撃った要素を含む)。撃った要素と入れ子(包む・包まれる)の一致は同じ部品
    /// (ボタンとその中の文字が同じラベルを持つ形)なので数えない。複数一致の注記と下書きの耐久性が共有する
    static func separateMatchCount(_ locator: FlowLocator, acted: ElementInfo, in snapshot: SnapshotResponse) -> Int {
        AmbiguousMatch.separateCount(locator, acted: acted, in: snapshot.elements)
    }

    /// selector を取るツールに当たるシナリオの行(`FlowStep.action` と `linkText:` の有無)。長押しは DSL でも `tap`
    enum SelectorAct: String {
        case tap, doubleTap, type, clearInput, setSliderValue, setPickerValue
        case linkText
    }

    static func selectorStep(_ parsed: FTSelector, _ act: SelectorAct = .tap) -> FlowStep {
        var step = FlowStep(action: act == .linkText ? "tap" : act.rawValue, locator: parsed.primary,
                            fallbacks: parsed.fallbacks.isEmpty ? nil : parsed.fallbacks)
        if act == .linkText { step.linkText = "" }   // 値は選び方に使わない(在るかだけを見る)
        return step
    }

    /// 呼び手が渡した selector の耐久性(下書き用)。**撃つときと同じ解決で、実際に当たった書き方**(`a||b` の後ろ側を含む)を見る:
    /// 相対 = 相対・序数か別々の複数に当たった = 位置依存・それ以外 = 安定。解決できなければ nil(呼び手の推奨の格付けのまま)
    static func givenSelectorDurability(_ text: String, acted: ElementInfo, in snapshot: SnapshotResponse) -> Durability? {
        guard let parsed = try? parseSelectorArgument(text, argument: "selector") else { return nil }
        let used = LocatorResolver.resolveDetailed(step: selectorStep(parsed), in: snapshot)?.usedFallback ?? parsed.primary
        if used.relative?.isEmpty == false { return .relative }
        return used.index != nil || separateMatchCount(used, acted: acted, in: snapshot) > 1 ? .indexed : .stable
    }
}
