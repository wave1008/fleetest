// MCPServer+Draft.swift
// 探索の操作列からのシナリオ下書き生成と、操作の記録。本体は MCPServer.swift

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    /// 探索の操作列から Swift シナリオの**下書き**を組む(F)。
    ///
    /// **ファイルには書かない**(F-2): 置き場所と命名はスキルの仕事で、MCP は文字列を返すだけ。
    /// 生成そのものは `ScenarioCodeGen.render` に委ねる —— CAE の形も DSL の綴りも1箇所で決める
    /// (2つ目の実装を作らない)。
    ///
    /// **アサーションは推測で作らない**(F-5): expectation は空の骨格で出し、
    /// ft_dry_run の「アサーションの無い expectation ブロック」検出に埋めさせる。
    /// **セレクタを解決できなかった手は TODO で残す**(F-4) —— 消すと手順と食い違う
    func draftScenario(_ args: [String: Any]) throws -> String {
        // 入口の enum 検査が先に断るが、直呼びでも黙って mcp へ落とさない
        let source = (args["source"] as? String) ?? "mcp"
        guard source == "mcp" || source == "live" else { throw MCPError("source must be one of mcp, live") }
        if source == "live" { return try draftFromLiveLog(args) }
        return try renderDraft(args: args, log: interactions, generatedBy: Self.draftGeneratedBy, headerPrefix: "",
                               defaultTitle: "explored with ft_* (draft)")
    }

    /// 下書きの組み立て本体。**MCP の記録(`interactions`)とライブ操作の操作記録(`LiveOperationLogSource`)が共有する**
    /// (レンダリングを2つ持たない)
    func renderDraft(args: [String: Any], log interactions: InteractionLog, generatedBy: String,
                     headerPrefix: String, defaultTitle: String) throws -> String {
        // **下書きは1台分**: 1つのプロセスで2台を操作した記録は、最後に操作した台の手だけを使う
        // (混ぜると、別の台の画面にしか無いセレクタが1本のシナリオに並ぶ)。残りは header で言う
        // `device:` で台を選べる(表記は header の「left out」が名指す鍵そのもの。従えない案内にしない)
        // 入口の enum / required 検査(`enumValueRefusal` / `requiredArgumentRefusal`)が先に断るが、直呼びでも黙って落とさない
        guard let commentLanguage = (args["commentLanguage"] as? String).flatMap(ScenarioCommentLanguage.init(rawValue:)) else {
            throw MCPError("commentLanguage must be one of ja, en — the language of the comments written above each line of the draft")
        }
        let askedDevice = (args["device"] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        // 素の serial / udid(`ios:` `android:` を付けない綴り)は、記録の鍵に一意に当たるなら受け付ける
        var requestedDevice = askedDevice
        if let asked = requestedDevice, !interactions.deviceKeys.contains(asked) {
            let bare = interactions.deviceKeys.filter { $0.hasSuffix(":" + asked) }
            if bare.count == 1, let only = bare.first { requestedDevice = only }
        }
        if let requestedDevice, !interactions.deviceKeys.contains(requestedDevice) {
            let known = interactions.deviceKeys.sorted()
            return "No interactions recorded for device \"\(requestedDevice)\". "
                + (known.isEmpty ? "Nothing has been recorded yet."
                    : "Recorded devices: \(known.joined(separator: ", ")) (use the key exactly as listed, with its ios: / android: prefix).")
        }
        let draftDevice = requestedDevice ?? interactions.latestDevice
        let recorded = interactions.scope(all: args["all"] as? Bool == true, device: draftDevice)
        guard !recorded.isEmpty else {
            return "No interactions recorded yet. Drive the app with ft_launch / ft_tap / ft_type"
                + " / ft_scroll_to first — this tool turns that sequence into a scenario draft."
        }
        // **刈り込みは下書きの質そのもの**: 記録は「やったこと」であって
        // 「意図」ではないので、行き止まりのタップや試し打ちがそのまま載る。自動では
        // 本筋と回り道を見分けられない(どちらも成功した操作)ので、**番号を見せて選ばせる**
        // **範囲は intArgument が見る**(ArgumentBounds.numeric["lastN"] = 1以上。型だけ見て
        // 0 や負を通すと、黙って「全部」か「空」になる)
        let lastN = try Self.intArgument(args, "lastN")
        let (prunedScope, droppedCount, ignoredNumbers) = InteractionLog.prune(
            recorded, lastN: lastN,
            drop: try Self.intArrayArgument(args, "drop") ?? [])
        guard !prunedScope.isEmpty else {
            return "Every recorded step was pruned away (\(recorded.count) recorded,"
                + " \(droppedCount) dropped). Call ft_draft_scenario again with a smaller"
                + " drop list — the numbering is 1-based over the steps shown in the listing."
        }
        // drop の番号は lastN で絞った後の並びに振る(範囲の上限も絞った後の件数)
        let narrowedCount = lastN.map { $0 > 0 ? min($0, recorded.count) : recorded.count } ?? recorded.count
        let target = interactions.target(in: prunedScope, device: draftDevice)
        let scope = Self.failedStepsAsTodo(Self.springBoardTapsAsTodo(Self.terminatesOtherAppAsTodo(prunedScope, target: target.app)),
                                       origin: interactions.failureOrigin)
        let unresolved = scope.compactMap(\.unresolved)
        var steps: [FlowStep] = []
        // **解決できなかった手はその場に残す**。まとめて先頭へ出すと action の
        // 並びからその手が消え、生成コードが実際の手順と食い違う(33 手の下書きで実際に起きた:
        // チェックアウト→住所画面へ移る手が抜けたまま #btn_add_address を叩く形になった)
        var notesBeforeStep: [Int: [String]] = [:]
        // 一覧の番号(1 起点・刈り込み後)→ steps の位置。scenes: もこの対応で読む
        var stepIndexForListing: [Int] = []
        var resolved: Int { steps.count }
        // MCP が閉じたのに、シナリオではまだ閉じていない宣言。対象のある手は自分で閉じ、アプリを止める・起動し直すとダイアログごと消える
        var stillOpen: [FlowStep] = []
        // 範囲で最初の launch(condition の launchApp() に写る)。先に宣言(irregularHandler / iosAlertHandler)があっても位置 0 とは限らない
        let firstLaunch = Self.conditionLaunchIndex(in: scope)
        // 起動の前の clearAppData は condition の launchApp() の前に書く(後ろに書くと起動したアプリを止めて消す行になる)
        var beforeLaunch: [FlowStep] = []
        for (position, entry) in scope.enumerated() {
            stepIndexForListing.append(resolved)
            // launch を `drop:` で落としても、準備だった手は launchApp() の前のまま
            let isBeforeLaunch = entry.preparedTheLaunch || firstLaunch.map { position < $0 } ?? false
            if isBeforeLaunch, entry.summary.hasPrefix(Self.terminateSummaryPrefix) {
                continue  // launchApp() は止めてから起こす。別のアプリを止めた手も、起動の前なら手順に影響しない
            } else if let described = entry.unresolved {
                notesBeforeStep[resolved, default: []].append(
                    "TODO: no stable selector — \(described)"
                        + " (step \(position + 1) of the exploration)")
            } else if let step = entry.step, isBeforeLaunch, step.action == "clearAppData" {
                if step.text == target.app {
                    beforeLaunch.append(step)
                } else {
                    notesBeforeStep[resolved, default: []].append(
                        "TODO: the exploration cleared the data of another app (\(step.text ?? "?")) before the launch — add"
                            + " clearAppData(\"\(step.text ?? "?")\") before launchApp() only if this scenario needs it")
                }
            } else if var step = entry.step {
                // 範囲の無い waitForSettle は宣言も閉じず画面にも触らない = 閉じる行はその後ろ(待つ間に出た分も閉じる)
                let onlyWaits = step.action == "waitForSettle" && step.locator == nil
                if !Self.isBatchDeclaration(step), !onlyWaits {
                    if step.locator == nil, step.action != "terminate" { steps += Self.closingLines(for: stillOpen, declaredIn: steps) }
                    stillOpen = []
                }
                // ツール自身が「効かなかったはず」と警告した手は、印なしで残さない(再生すると DSL の tap は有効になるまで待って押す)
                if let warning = entry.noEffectWarning {
                    notesBeforeStep[resolved, default: []].append(
                        "TODO: the tool warned that this step probably did nothing during the exploration (\(warning));"
                            + " a scenario's action waits for the target and performs it — check the state before relying on this step")
                }
                if let note = entry.retargeted {
                    notesBeforeStep[resolved, default: []].append(Self.retargetedTodo(note))
                }
                if let bundleID = entry.openedWith, bundleID != target.app {
                    notesBeforeStep[resolved, default: []].append(
                        "TODO: the exploration delivered this URL to \(bundleID); openURL has no recipient argument and delivers it to the"
                            + " app under test (\(target.app.isEmpty ? "unknown" : target.app)) — check which app opens it")
                }
                if step.action == "irregularHandler", step.maxSwipes == nil {
                    step.note = DraftNotes.joined(step.note, DraftNotes.declarationOutlivesTheBatch)
                }
                steps.append(step)
            } else if let todo = entry.todoNote {
                notesBeforeStep[resolved, default: []].append(todo)
            } else if let note = Self.unrenderedStepNote(entry, position: position, isFirstLaunch: position == firstLaunch,
                                                         target: target.app) {
                // **DSL の行にならない手も黙って捨てない**(launch / activate / 将来の step なしの記録)。
                // 先頭の launch だけは condition の launchApp() に写る
                notesBeforeStep[resolved, default: []].append(note)
            }
            if entry.isLaunch { stillOpen = [] }
            stillOpen += entry.closedDeclarations.filter { closed in !stillOpen.contains { $0.isSameDetection(as: closed) } }
        }
        let requestedScenes = try Self.intArrayArgument(args, "scenes") ?? []
        var seenScenes = Set<Int>()
        var ignoredScenes: [Int] = []
        let sceneBreaks = requestedScenes.compactMap { number -> Int? in
            guard number >= 1, number <= stepIndexForListing.count, seenScenes.insert(number).inserted else {
                ignoredScenes.append(number)
                return nil
            }
            return stepIndexForListing[number - 1]
        }
        let flow = Flow(name: args["title"] as? String ?? defaultTitle,
                        app: target.app, platform: target.platform,
                        goal: nil, generatedBy: generatedBy, steps: steps)
        let className = (args["className"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? "DraftedScenario"
        // **書き出せない名前をそのまま生成しない**(判定は ScenarioCodeGen の1箇所・文言はここ)
        guard ScenarioCodeGen.isWritableClassName(className) else {
            throw MCPError("className \"\(className)\" cannot be a Swift class name — use letters,"
                + " digits and _ only, and do not start with a digit (Japanese names are fine)")
        }
        let code = ScenarioCodeGen.render(flow: flow, className: className,
                                          generatedBy: generatedBy,
                                          emptyExpectation: true,
                                          notesBeforeStep: notesBeforeStep,
                                          sceneBreaks: sceneBreaks,
                                          beforeLaunch: beforeLaunch,
                                          comments: commentLanguage)
        var header = headerPrefix + "Draft for \(target.app.isEmpty ? "(unknown app)" : target.app)"
            + " from \(scope.count) recorded interaction(s)"
            + (unresolved.isEmpty ? "" : ", \(unresolved.count) of which have no stable selector")
            + ".\nWrite it under TestProjects/<project>/scenarios/ and run ft_dry_run."
            + " **The expectation block is intentionally empty** — dry-run will report it,"
            + " and that is the signal to fill in what this scenario proves.\n"
        let others = interactions.otherDevices(than: draftDevice, all: args["all"] as? Bool == true)
        if others.count > 0 {
            header += "⚠️ this draft covers only \(requestedDevice != nil ? "the device you named" : "the device you drove last")"
                + " (\(draftDevice ?? "?")):"
                + " \(others.count) recorded interaction(s) on other device(s)"
                + " (\(others.keys.joined(separator: ", "))) were left out. A scenario runs on one device —"
                + " draft the other one separately with device: \"<key above>\".\n"
        }
        // SpringBoard への attach はアプリの起動ではない(target と同じ扱い)
        // ライブ操作の記録は手ごとに前面のアプリを持つ(起動ではない)ので、起動の手だけを数える
        let launchedApps = Set(scope.filter { !interactions.targetFromLastAppWithoutLaunch || $0.isLaunch }
            .compactMap(\.bundleID).filter { $0 != MCPServer.springboardBundleID })
        if launchedApps.count > 1 {
            header += "⚠️ the steps launch \(launchedApps.count) different apps"
                + " (\(launchedApps.sorted().joined(separator: ", "))) but the class is written for"
                + " \(target.app) — see the TODO comments where the app changes.\n"
        }
        if interactions.droppedFromFront > 0 {
            header += "note: the \(interactions.droppedFromFront) oldest interaction(s) were"
                + " dropped from the log (it keeps the most recent"
                + " \(InteractionLog.maximumEntries)).\n"
        }
        if droppedCount > 0 {
            header += "note: \(droppedCount) step(s) were pruned at your request.\n"
        }
        if !ignoredNumbers.isEmpty {
            // **黙って無視しない**: 番号を1つ外しただけで別の手が落ちるので、
            // 「効かなかった指定がある」ことに気付けないと誤った下書きを持ち帰る
            header += "⚠️ drop \(ignoredNumbers.map(String.init).joined(separator: ", "))"
                + " is out of range (1…\(narrowedCount)) and was ignored.\n"
        }
        if !ignoredScenes.isEmpty {
            header += "⚠️ scenes \(ignoredScenes.map(String.init).joined(separator: ", "))"
                + " is out of range (1…\(stepIndexForListing.count)) or repeated and was ignored.\n"
        }
        return header + Self.pruningListing(scope) + "\n" + code
    }

    /// 付け替えて撃った手の TODO。行は残す(手順の位置を保つ)が、探索で撃ったのは撮った時点と別の位置の要素
    static func retargetedTodo(_ note: String) -> String {
        "TODO: during the exploration the tool retargeted this step's ref to a different position of the screen \(note);"
            + " the line below targets by selector — check that it picks out the element you meant"
    }

    /// FAILED で終わった手(`failure` あり)を TODO に落とす。再生しても同じ所で止まる行を印なしで残さない
    /// (手は消さない = 手順の位置を保つ)。SpringBoard の変換より後に通す(その TODO は上書きしない)
    static func failedStepsAsTodo(_ scope: [InteractionLog.Entry], origin: String = "the exploration") -> [InteractionLog.Entry] {
        scope.map { entry in
            guard let failure = entry.failure, entry.step != nil else { return entry }
            var todo = entry
            todo.step = nil
            todo.todoNote = "TODO: this step FAILED during \(origin) (\(entry.summary): \(failure)) —"
                + " it is not written as a line; fix the selector or the preceding state, then add the step back"
            return todo
        }
    }

    static let terminateSummaryPrefix = "terminate "

    /// `terminate <bundleID>` の記録で、止めた先が下書きの対象アプリでない手を TODO に落とす。DSL の `terminateApp()` は
    /// 対象を取らず「いまのアプリ」を止めるので、そのまま書くと別のアプリを止めた手が対象アプリを止める行になる
    /// (Android の ft_terminate は指定と別のアプリを止めることがあった・何も止めなかった手も記録される)
    static func terminatesOtherAppAsTodo(_ scope: [InteractionLog.Entry], target: String) -> [InteractionLog.Entry] {
        let prefix = terminateSummaryPrefix
        return scope.map { entry in
            guard entry.step?.action == "terminate", entry.summary.hasPrefix(prefix) else { return entry }
            let named = String(entry.summary.dropFirst(prefix.count))
            guard named != target else { return entry }
            var todo = entry
            todo.step = nil
            return todo
        }
    }

    /// SpringBoard に向けている間の tap / doubleTap / 長押しを TODO に落とす。シナリオはアプリの木に対して解決するので、
    /// ホーム画面のアイコンの名前をセレクタにした行は必ず落ちる(アイコンは `tapAppIcon(name)`)。アラートのボタンの場合もあるので両方を言う。
    /// 向け先は SpringBoard への attach から、別のアプリの記録(launch / activate)までの間
    static func springBoardTapsAsTodo(_ scope: [InteractionLog.Entry]) -> [InteractionLog.Entry] {
        var onSpringBoard = false
        return scope.map { entry in
            if let bundleID = entry.bundleID { onSpringBoard = bundleID == springboardBundleID }
            guard onSpringBoard, let step = entry.step,
                  ["tap", "doubleTap", "press"].contains(step.action ?? "") else { return entry }
            let name = step.locator?.id ?? step.locator?.label
            var todo = entry
            todo.step = nil
            todo.todoNote = "TODO: the exploration pressed something on SpringBoard here (\(entry.summary)) — "
                + (name.map { "if it was the home-screen icon of an app, use tapAppIcon(\"\($0)\") " } ?? "if it was an app icon, use tapAppIcon(name) ")
                + "(a tap selector resolves against the app's tree, not the home screen); if it was a system alert button, declare the alert with iosAlertHandler"
            return todo
        }
    }

    /// 範囲で condition の `launchApp()` に写る launch の位置。**最初の launch でも、それより前に実際の手(宣言と起動の準備 `preparesLaunch` 以外)が
    /// あれば nil** —— 先頭へ持ち上げると launch が行にも TODO にもならず、「離脱 → 起動し直し → タップ」が
    /// 「起動 → … → 離脱 → タップ」に入れ替わる(`all: true` で踏む)。nil のときその launch は TODO(restartApp)で残る
    static func conditionLaunchIndex(in scope: [InteractionLog.Entry]) -> Int? {
        guard let index = scope.firstIndex(where: \.isLaunch) else { return nil }
        let actedBefore = scope[..<index].contains {
            $0.unresolved != nil || (!$0.preparesLaunch && ($0.step.map { !isBatchDeclaration($0) } ?? false))
        }
        return actedBefore ? nil : index
    }

    /// DSL の行を持たない記録(step も unresolved も無い)を、行の位置に残す TODO コメントへ直す。
    /// 範囲で最初の launch(`isFirstLaunch`)が対象アプリなら `launchApp()`(condition)が担うので nil
    /// (位置 0 で見ない = 先に宣言があると誤って「起動し直した」と言う)。
    /// **resume(activate)は DSL に対応が無い**ので、状態を保った前面化だったことを残す
    static func unrenderedStepNote(_ entry: InteractionLog.Entry, position: Int, isFirstLaunch: Bool,
                                   target: String) -> String? {
        let what = entry.summary.isEmpty ? "(unnamed step)" : entry.summary
        if entry.isLaunch {
            if isFirstLaunch, entry.bundleID == target { return nil }
            let app = entry.bundleID ?? target
            return "TODO: the exploration launched the app again here (\(what)); a scenario starts it only"
                + " once, in condition — if the restart is needed, add restartApp(\"\(app)\") here"
                + " (it also terminates first)"
        }
        if entry.summary.hasPrefix(Self.terminateSummaryPrefix) {
            return "TODO: the exploration stopped another app here (\(what)); terminateApp() stops the app under test"
                + " (\(target.isEmpty ? "unknown" : target)), not that one — drop this step or use terminateApp() only for the scenario's app"
        }
        if entry.bundleID == MCPServer.springboardBundleID {
            return "TODO: the exploration attached to SpringBoard here (\(what)) to act on the home screen or a"
                + " system alert, not the app — in a scenario, declare it with iosAlertHandler or drop these steps"
        }
        if let bundleID = entry.bundleID {
            return "TODO: the exploration brought \(bundleID) to the front without relaunching"
                + " (\(what)); the DSL has no activate — use appSwitcher() / home() or openURL(...) to get"
                + " back, or drop this step"
        }
        return "TODO: no DSL line for \(what) (step \(position + 1) of the exploration)"
    }

    /// 枠だけ残っていて描かれていない行(⚠️scroll-leftover)の ref。点の下がこれなら下書きはセレクタを書かない
    /// (再生すると送り戻して別の行を押す)。offscreen は画面内の点を含まないので除く
    static func leftoverRefs(_ snapshot: SnapshotResponse) -> Set<Int> {
        Set(ghostFlags(snapshot).filter { $0.value == leftoverMark }.keys)
    }

    /// 実体は `FTCore.SelectorNaming.asWritten`(needsEscaping/computeGraded が使うため
    /// SelectorNaming と一緒に FTCore に置く)。ここは呼び出し元の綴りを変えないための転送
    static func asWritten(_ selector: String) -> String {
        SelectorNaming.asWritten(selector)
    }

    /// 下書きの行末に残す但し書き。安定なセレクタには**付けない** ——
    /// 全行にコメントが付くと読み飛ばされ、本当に危ない行が埋もれる
    static func indexedSelectorNote(_ durability: Durability) -> String? {
        DraftNotes.selectorDurability(durability)
    }

    /// 下書きに入った手の番号付き一覧。**これを見て `drop:` を組む**ので、番号は
    /// 刈り込み後の並び(次の呼び出しで同じ番号が同じ手を指す)
    static func pruningListing(_ scope: [InteractionLog.Entry]) -> String {
        let rows = scope.enumerated().map { index, entry -> String in
            "  \(index + 1). \(entry.summary.isEmpty ? "(unnamed step)" : entry.summary)"
        }
        return "Steps in this draft — re-run with drop: [n, …] to remove the dead ends,"
            + " lastN: <k> to keep only the last k, or scenes: [n, …] to cut it into scenes"
            + " at those steps:\n" + rows.joined(separator: "\n") + "\n"
    }

    /// 宣言したダイアログを閉じさせる行。宣言の行が下書きに無いもの(`drop:` 等)は、閉じる相手が居ないので書かない
    static func closingLines(for declarations: [FlowStep], declaredIn steps: [FlowStep]) -> [FlowStep] {
        declarations.filter { closed in steps.contains { $0.action == "irregularHandler" && $0.isSameDetection(as: closed) } }
            .map { FlowStep(assert: "notExists", locator: $0.locator, fallbacks: $0.fallbacks, note: DraftNotes.closesDeclaredDialog) }
    }

    static let draftGeneratedBy = "fleetest MCP exploration (ft_draft_scenario)"

    /// 操作を1手ぶん記録する(F)。**E と同じ `SelectorNaming` でセレクタを決める** ——
    /// 戻り値に出したセレクタと、下書きに書かれるセレクタが食い違わないようにするため。
    ///
    /// セレクタを解決できなかった手も**捨てずに**残す(`unresolved`)。落とすと、
    /// 出来上がったシナリオが実際の手順と食い違う(F-4)
    /// 記録した手のセレクタを**どの木で名付けるか**。
    ///
    /// **`lastSnapshots` は「最後に読んだ木」であって「その ref が属する木」ではない。**
    /// 記録より先に撮り直す経路がある —— `ft_type` は入力の読み返しと `snapshotAfter` を
    /// 記録の前に通すので、そこでは ref は別世代の番号になっている。実機の観測:
    ///
    ///     REC action=tap  ref=14 refs=1,2,3,…    → 引ける
    ///     REC action=type ref=21 refs=26,27,28,… → 引けない(木が入力後の世代)
    ///
    /// 引けないと `// TODO: no stable selector — type` として下書きへ落ちる ——
    /// **`#id` を持つ欄でも**。Google メッセージの `#ContactSearchField` で 3/3 再現し、
    /// 修正後は 2/2 で `type("#ContactSearchField", …)` になった。
    ///
    /// **世代が無いときだけ最新の木へ落ちる**(座標タップ等、世代を持たない経路はこちら)。
    ///
    /// **配線(ここを呼ぶこと)も単体テストで守っている**(`DraftTypeSelectorTests`)。
    /// ただし台本には条件がある —— **操作後の木の顔ぶれを変えること**。`adoptSnapshot` は
    /// identity(ref/type/identifier/label)が同じなら世代を使い回すので、`value` だけが
    /// 変わる木では ref が進まず**欠陥そのものが起きない**(最初に書いたテストはこれで
    /// 空回りし、変異が生き残った)。詳細は FakeDriver.scriptedSnapshots の罠の項
    static func namingSnapshot(ref: Int, generation: SnapshotResponse?,
                               latest: SnapshotResponse?) -> SnapshotResponse? {
        if let generation, generation.elements.contains(where: { $0.ref == ref }) { return generation }
        return latest
    }

    /// 下書きを台ごとに分ける鍵 = **解決した実体**(iOS の udid・Android の serial)。sessionKey は同じ台でも profile: と
    /// udid:/port: で別の値になり、1台の探索が「別の台」に割れて launch や手が下書きから落ちる。実体が引けなければ sessionKey
    func draftDeviceKey(_ args: [String: Any]) -> String {
        let key = Self.sessionKey(args)
        if Self.platformName(args) == "android" {
            if let serial = (args["serial"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? connectedAndroidSerials[key] {
                return "android:\(serial)"
            }
            return key
        }
        return iosTargetUDID(key: key, args: args).map { "ios:\($0)" } ?? key
    }

    /// `interactions.record` の唯一の通し口: 記録と同時に、この sessionKey へ
    /// このセッションが何かを撃った回数(`sessionActionCounts`)も刻む。**素の
    /// `interactions.record` を直に呼ばない** —— そちらへ戻すと、その手だけ
    /// `screenChangedUnderRefNote` の出自判定から抜け、木の変化を誤って外部要因のせいにする
    /// `verifiedRef` が付け替えて撃った印を、同じ ref を撃った手の記録が1回だけ受け取る(番号が違えば残す = 別の手へ付けない)
    func takeRefRetarget(ref: Int?, args: [String: Any]) -> String? {
        let key = Self.sessionKey(args)
        guard let ref, let pending = sessions[key]?.refRetarget, pending.ref == ref else { return nil }
        sessions[key]?.refRetarget = nil
        return pending.note
    }

    /// `keepsTapMemory` = 手前のアラートを払うだけの手(叩いた欄へ入れる意図は続いている)
    func recordAction(_ entry: InteractionLog.Entry, args: [String: Any], keepsTapMemory: Bool = false) {
        // tap → type の間に別の操作が入ったら「叩いた欄へ入れる」意図ではない(DSL と同じ規律)。ft_tap は記録の後に自分の相手を入れ直す。
        // **記録の唯一の通し口で捨てる** = ft_batch・ft_scroll_to のように記録を直に書く経路も漏らさない
        if !keepsTapMemory, Self.endsTapThenType(entry) { lastTapTargets[Self.sessionKey(args)] = nil }
        // 送り終えた後の照合だけが失敗した手も「打った」(文字は届いている)。送れなかった失敗は数えない
        if entry.failure == nil || entry.failure == Self.typedButNotVerified, let step = entry.step, step.action == "type", step.locator == nil, step.text?.isEmpty == false {
            sessions[Self.sessionKey(args)]?.typedSinceLastTap = true
        }
        if !keepsTapMemory, !(entry.step.map {
            TypeClearFirstScope.keepsLeftover(action: $0.action ?? "", hasLocator: $0.locator != nil, replace: $0.replace)
        } ?? false) { sessions[Self.sessionKey(args)]?.typedOverLeftover = false }
        sessionActionCounts[Self.sessionKey(args), default: 0] += 1
        lastActionCallIDs[Self.sessionKey(args)] = Self.currentCallID
        var tagged = entry
        if tagged.deviceKey == nil { tagged.deviceKey = draftDeviceKey(args) }
        interactions.record(tagged)
    }

    /// この手の後の対象なしの ft_type が、数手前の ft_tap の続きではなくなるか。
    /// **対象を渡した type も捨てる**: 欄を名指しした後の対象なし type は、その欄の続きであって数手前のタップの続きではない
    /// (残すと、画面遷移のタップ → ref つき type → ref なし type が、遷移先の別の欄へ打った。Emulator の E2EX で 2/2)。
    /// 対象なしの type / clearInput / hideKeyboard と、画面に触らない手(宣言・select・waitForSettle は範囲の有無によらず)では残す = DSL の
    /// `StepExecutor` と同じ規則(キーボードを閉じても次の入れ先は同じ。捨てると、前に焦点のあった別の欄へ打つ)
    static func endsTapThenType(_ entry: InteractionLog.Entry) -> Bool {
        guard let step = entry.step else { return true }
        if isBatchDeclaration(step) { return false }
        let action = step.action ?? ""
        if ["select", "waitForSettle"].contains(action) { return false }
        // 改行(IME アクション)で焦点は次の欄へ移りうる。残すと、次の対象なし type が移る前の欄を消して打つ
        if action == "type", step.text?.contains("\n") == true { return true }
        return !(["type", "clearInput", "hideKeyboard"].contains(action) && step.locator == nil)
    }

    /// 端末へ送る1手。**届いたか分からない失敗は下書きに TODO で残す** —— 届いていた回は画面が進んでいるので、
    /// 黙って落とすと手順が1つ抜けた下書きになる。届いていないと確定した断りは残さない(`mayHaveArrived`)
    func sendingStep<T>(_ summary: @autoclosure () -> String, args: [String: Any], keepsTapMemory: Bool = false,
                        exitStatusIsARefusal: Bool = false, mayPrepareLaunch: Bool = false,
                        _ send: () async throws -> T) async throws -> T {
        do { return try await send() } catch {
            noteMayHaveArrived(error, summary(), args: args, keepsTapMemory: keepsTapMemory, exitStatusIsARefusal: exitStatusIsARefusal,
                               mayPrepareLaunch: mayPrepareLaunch)
            throw error
        }
    }

    /// 送信の失敗が「届いたかもしれない」なら TODO を記録して true。`keepsTapMemory` は `recordAction` と同じ。
    /// `mayPrepareLaunch` = 端末の向き・開閉を変える手(起動の前なら準備の並びを切らない)
    @discardableResult
    func noteMayHaveArrived(_ error: Error?, _ summary: @autoclosure () -> String, args: [String: Any],
                            keepsTapMemory: Bool = false, exitStatusIsARefusal: Bool = false,
                            mayPrepareLaunch: Bool = false) -> Bool {
        guard let error, Self.mayHaveArrived(error, isAndroid: Self.platformName(args) == "android",
                                             exitStatusIsARefusal: exitStatusIsARefusal) else { return false }
        let what = summary()
        var entry = InteractionLog.Entry(step: nil, unresolved: nil, summary: "\(what) (may not have arrived)")
        entry.todoNote = "TODO: sending this step failed during the exploration and it may or may not have reached the app"
            + " (\(what.split(whereSeparator: \.isNewline).joined(separator: " "))) — check whether the screen moved, then write the line if it is needed"
        entry.uncertainPreparation = mayPrepareLaunch
        if !keepsTapMemory { pendingTypeKeyboardChecks[Self.sessionKey(args)] = nil }
        recordAction(entry, args: args, keepsTapMemory: keepsTapMemory)
        return true
    }

    /// 送信の失敗が届いたかもしれないものか(下書きに残すかだけに使う。押し直しの判断には使わない)。
    /// 送る前に断ったと言えるのは、手元の検査と 400・ブリッジに口が無い 404 / 501・iOS のランナーの 409 / 503(送る前の門だけが返す)。
    /// Android の 409 は消去を試した後にも返る(`InputInjector.clearTextAt`)ので含めない。
    /// `exitStatusIsARefusal` = adb の終了コードがそのまま status に入る経路で、失敗がアプリへ渡していないことを意味する(`am start`)
    static func mayHaveArrived(_ error: Error, isAndroid: Bool, exitStatusIsARefusal: Bool = false) -> Bool {
        if error is PinchGesture.FrameTooNarrow || error is StoppedAppRefusal || DriverError.isBridgeIncapable(error) { return false }
        if case DriverError.badResponse(let status, _)? = error as? DriverError {
            if status == 400 || (!isAndroid && (status == 409 || status == 503)) { return false }
            if exitStatusIsARefusal, status < 100 { return false }
        }
        return DriverError.tapMayHaveLanded(error)
    }

    /// `sendingStep` の一覧と TODO に出す相手の名前(手元の木だけから引く = 読みを足さない)
    func sentTargetName(ref: Int, args: [String: Any]) -> String {
        lastSnapshots[Self.sessionKey(args)]?.elements.first { $0.ref == ref }.map(RefGuard.describe) ?? "ref \(ref)"
    }

    /// 文字は送ったが、送った後の照合で失敗にした ft_type の印(下書きでは TODO。詳しい理由は ft_type の応答が言う)
    static let typedButNotVerified = "the text was sent, but the check of the field afterwards failed"

    func recordInteraction(action: String, resolvedRef: Int?, args: [String: Any],
                           text: String? = nil, direction: String? = nil,
                           coordinate: (x: Double, y: Double)? = nil,
                           duration: Double? = nil, maxGestureSeconds: Double? = nil,
                           scale: Double? = nil, degrees: Double? = nil,
                           replace: Bool? = nil, fastReplace: Bool? = nil, noEffectWarning: String? = nil, linkText: String? = nil,
                           failure: String? = nil) {
        // type の後のキーボードの出現待ち(pendingTypeKeyboardCheck)は、間に別の操作を挟んだら捨てる —— 打つ前の木が古くなり、
        // Android では「出ていない → 出るはず」と読んで、閉じた後の ref 操作でも上限(1.5 秒)まで待つ
        if action != "type" { pendingTypeKeyboardChecks[Self.sessionKey(args)] = nil }
        var selector: String?
        var targetName: String?
        var durability: Durability = .stable
        var described = "\(action)"
        // **ref が属する世代の木で名付ける**。`lastSnapshots` は「最後に読んだ木」で、
        // **記録より先に撮り直す経路がある**(ft_type は入力の読み返し・snapshotAfter を
        // 記録の前に通す)。そこを見ると ref は別世代の番号なので引けず、**#id を持つ欄でも
        // 下書きが `// TODO: no stable selector — type` になる**。実機の観測:
        //   REC action=tap  ref=14 refs=1,2,3,…   → 引ける
        //   REC action=type ref=21 refs=26,27,28,… → 引けない(木が入力後の世代)
        // 世代を先に見て、無ければ最新の木へ落ちる
        if let resolvedRef,
           let snapshot = Self.namingSnapshot(
               ref: resolvedRef, generation: generationSnapshot(containing: resolvedRef, args: args),
               latest: lastSnapshots[Self.sessionKey(args)]),
           let element = snapshot.elements.first(where: { $0.ref == resolvedRef }) {
            let naming = Self.SelectorNaming(snapshot)
            // タップ系だけ、番号入りの #id なら中の文字へ置き換える(DR-271。自己修復の書き戻しは使わない)。
            // linkText のタップはリンク位置を押すので対象外
            let graded = ["tap", "doubleTap", "press"].contains(action) && linkText == nil
                ? naming.gradedPreferringInnerText(for: element, in: snapshot)
                : naming.graded(for: element, in: snapshot)
            selector = graded?.selector
            durability = graded?.durability ?? .stable
            // 呼び手が selector で指した手は、その selector を下書きに書く(1:1 でシナリオの行になることが使う理由)。
            if let given = args["selector"] as? String, Self.selectorTargetTools.contains(Self.currentTool) {
                selector = given
                durability = Self.givenSelectorDurability(given, acted: element, in: snapshot) ?? durability
            }
            targetName = Self.draftTargetName(element)
            described = "\(action) ref \(resolvedRef) — \(RefGuard.describe(element))"
        } else if let coordinate {
            described = "\(action) at (\(coordinate.x), \(coordinate.y))"
        }
        // ロケータ不要の手(swipe / フォーカス任せの type・clearInput / 全画面ピンチ)はセレクタが無くても行にできる
        let needsLocator = !["swipe", "type", "clearInput", "pressEnter", "back", "home", "appSwitcher",
                             "pinchOut", "pinchIn", "hideKeyboard", "fold", "unfold", "hinge"]
            .contains(action) || (resolvedRef != nil || coordinate != nil)
        // **座標タップは行にできる**(DSL の `tap(x:y:)` へ 1:1 で書き出せる)。
        // **ただし用途で重みが違う**(ユーザー方針): 対話中の探索では座標のほうが速いことがあるが、
        // **シナリオに残す目的ならセレクタが最優先**。下書きは実行できる行を出したうえで、
        // 置き換えるべきであることを行末コメントに残す(ScenarioCodeGen が `step.note` を出す)
        // 座標の長押し(`ft_long_press {x,y}` = action "press")は `tap(x:y:holdSeconds:)`、座標の doubleTap は
        // `doubleTap(x:y:)` へ落とす(どちらも TODO に落とさない)。**点に写る要素に書けるセレクタがあればその行**
        // (`PointTarget`。ライブ操作の操作記録と同じ判定)。木は撃つ前に読んだ最後の木(記録は撃った直後・snapshotAfter より前)
        if ["tap", "press", "doubleTap"].contains(action), selector == nil, let coordinate {
            let isDoubleTap = action == "doubleTap"
            var step: FlowStep
            if let tree = lastSnapshots[Self.sessionKey(args)],
               let graded = PointTarget.writableSelector(atX: coordinate.x, y: coordinate.y, in: tree,
                                                         notDrawn: Self.leftoverRefs(tree)) {
                step = FlowStep(action: isDoubleTap ? "doubleTap" : "tap",
                                locator: FTSelector.parse(graded.selector).primary)
                step.note = DraftNotes.joined(
                    DraftNotes.selectorDurability(graded.durability),
                    graded.pressesThePoint ? nil : DraftNotes.pressedPoint(x: coordinate.x, y: coordinate.y))
            } else {
                step = FlowStep(action: isDoubleTap ? "doubleTap" : "tap", x: coordinate.x, y: coordinate.y)
                step.note = DraftNotes.coordinates
            }
            if !isDoubleTap {
                step.duration = duration
                step.maxGestureSeconds = maxGestureSeconds
            }
            recordAction(InteractionLog.Entry(step: step, unresolved: nil,
                                              summary: described), args: args)
            return
        }
        if selector == nil, needsLocator, action != "swipe" {
            recordAction(InteractionLog.Entry(step: nil, unresolved: described,
                                              summary: "\(described) [no selector]"), args: args)
            return
        }
        var step = FlowStep(action: action)
        if let selector {
            let parsed = FTSelector.parse(selector)
            step.locator = parsed.primary
            // `||` の後ろで当たった手を、先頭だけの行にしない
            step.fallbacks = parsed.fallbacks.isEmpty ? nil : parsed.fallbacks
        }
        step.targetName = targetName
        step.text = text
        step.direction = direction
        // 実際に撃った値を残す(落とすと draft が既定値で再生成され、3秒の長押しが
        // 1秒に化けたシナリオが黙って出る)。maxGestureSeconds も同じ理由 —— 落とすと
        // 既定10秒を超える長押し/ピンチが再生成後に再現不能な(検査で断られる)シナリオになる
        step.duration = duration
        step.maxGestureSeconds = maxGestureSeconds
        step.scale = scale
        step.degrees = degrees
        step.replace = replace
        step.fastReplace = fastReplace
        step.linkText = linkText
        // **下書きの本文にも格付けを残す**(掃討で判明): 注記と ft_tap の戻り値だけに
        // 印を出しても、その場で読まれなければ意味が無い —— 添字付きのセレクタは
        // シナリオに書かれた後で静かに壊れるので、コードの側に理由を残す。
        // **セッション内2回目以降は短縮形**(once)にする — 同じ探索で添字セレクタが何度も
        // 出る画面(一覧行の連打など)では、同じ長文がそのぶん下書きに繰り返される
        step.note = selector == nil ? nil : Self.indexedSelectorNote(durability).map { full in
            // 鍵は耐久性ごと: 相対が先に出ても、索引形の初出は完全形で言う
            once("selectorNote-\(durability)", full: full,
                 short: DraftNotes.selectorDurabilityShort(durability) ?? full)
        }
        let detail = [selector.map { "\"\($0)\"" }, text.map { "\"\($0)\"" }, direction]
            .compactMap { $0 }.joined(separator: " ")
        var entry = InteractionLog.Entry(step: step, unresolved: nil,
                                         summary: detail.isEmpty ? action : "\(action) \(detail)")
        entry.noEffectWarning = noEffectWarning
        entry.failure = failure?.split(whereSeparator: \.isNewline).first.map(String.init)
        entry.retargeted = takeRefRetarget(ref: resolvedRef, args: args)
        recordAction(entry, args: args)
    }

    /// 撮ったスナップショットの `#id` をプロジェクトの台帳へ足す(ft_dry_run が綴り誤りの照合に使う。
    /// SelectorInventory 参照)。**best-effort** —— プロジェクトを特定できない・書けないなら黙って諦める
    /// (探索の邪魔をしない。台帳が薄いと dry-run が黙るだけで、誤検知にはならない)
    /// 下書きのコメント用の名前(行の前の説明に使う。ラベルが長い・無い要素は nil = コメントはセレクタそのものを使う)。
    /// 1手ずつの記録(`recordInteraction`)と ft_batch の記録が共有する
    static func draftTargetName(_ element: ElementInfo?) -> String? {
        guard let element else { return nil }
        let shown = SnapshotRenderer.displayText(element.label ?? "")
        return TextNormalization.isBlank(shown) || shown.count > SnapshotRenderer.labelDisplayLimit ? nil : shown
    }

    static func recordSelectors(_ snapshot: SnapshotResponse, _ platform: String,
                                _ args: [String: Any]) {
        guard let project = try? ScenarioHost.project(named: args["project"] as? String) else { return }
        SelectorInventory.record(snapshot: snapshot, platform: platform,
                                 at: SelectorInventory.url(projectRoot: project.rootURL))
    }
}
