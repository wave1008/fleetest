// MCPServer+Batch.swift
// ft_batch(DSL 行のパースと逐次実行)。本体は MCPServer.swift(instance 状態はそちらに置く)

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    // MARK: - ft_batch

    /// ステップ数の上限。理由は爆風半径と出力量(実行前に弾く。CLAUDE.md)
    static let batchStepLimit = 20

    /// ft_batch が実行を許すカテゴリ(操作系・スクロール系だけ。ユーザー決定)。
    /// **DSLCommandIndex から導出する** —— 索引にカテゴリが増減しても、この集合を手で
    /// 追随させる必要はない(名前の一覧をここへハードコードしない)
    private static let batchAllowedCategories: Set<String> = ["operation", "scroll"]
    /// 区分は structure だが**デバイスに触らない宣言**なので通すもの。実行器へ登録するだけで
    /// `StepExecutor.execute` には渡さない(効くのはその呼び出しの後続の手だけ = 呼び出しを跨がない)
    static let batchDeclarationCommands: Set<String> = ["irregularHandler", "iosAlertHandler"]

    /// 掴めず空の要素を返した select(失敗ではない = DSL の select と同じ)
    static func isEmptySelect(_ step: FlowStep, _ outcome: StepOutcome) -> Bool {
        guard step.action == "select", outcome.selectNotFound, case .skipped = outcome.status else { return false }
        return true
    }

    static func isBatchDeclaration(_ step: FlowStep) -> Bool {
        step.action.map(batchDeclarationCommands.contains) ?? false
    }

    /// app カテゴリ(ライフサイクル・破壊的)を弾いたときの具体的な代替。
    /// 「なぜ弾いたか + 代わりに何を呼ぶか」(CLAUDE.md の例: launchApp → ft_launch)
    private static let batchAppCommandAlternatives: [String: String] = [
        "launchApp": "pass launch: <bundle ID> to ft_batch instead (it runs ft_launch before the steps)",
        "openURL": "call ft_open_url instead",
        "restartApp": "call ft_terminate then ft_launch instead — there is no restart tool",
        "terminateApp": "call ft_terminate instead",
        "installApp": "call ft_install instead",
        "removeApp": "not available over MCP (there is no uninstall tool)",
        "clearAppData": "call ft_clear_app_data instead",
        "home": "call ft_navigate target: home instead",
        "back": "call ft_navigate target: back instead",
        "appSwitcher": "call ft_navigate target: appSwitcher instead",
        "tapAppIcon": "not available over MCP — ft_navigate target: home, then ft_snapshot + ft_tap",
        "screenshot": "call ft_screenshot instead",
    ]

    /// 1手ぶんの実行計画への変換。コマンド名 → FlowStep の組み立て。**ここに無い名前は、
    /// カテゴリは operation/scroll でも1ステップとして表現できないもの**
    /// (`batchUnsupportedGuidance` が理由を返す)。
    ///
    /// `keys` は「このクロージャが実際に読む raw[...] キー」の**手での宣言**(signature からの
    /// 自動導出ではない — signature には出てこないのに読むキーもある。例: `type`/`clearInput`/
    /// `doubleTap`/`pinchOut`/`pinchIn`/`swipeBy` の `waitSeconds`)。`BatchLineParser`(ft_batch の
    /// 行パーサ)がラベルの許否をここと突き合わせ、未対応ラベルを黙って捨てずに拒否する
    /// (`BatchKeyTypeCoverageTests` が「signature から導出できるか keys に載っているか」を
    /// 全ビルダに対して確認する)。順序は「サポートしている引数」のメッセージにそのまま出る
    struct BatchStepBuilder: Sendable {
        let keys: [String]
        let build: @Sendable ([String: Any]) throws -> (step: FlowStep, summary: String)
    }

    /// 手の間でアプリのプロセスを聞いてから撃つべき手か。**セレクタを持つ手は聞かない**: 守っているのは読みの失敗ではなく
    /// ランナーの門(`BridgeRouter.requireLiveApp` = 木の読みも操作も XCUI に触る前に state が notRunning/unknown なら 503)。
    /// 落ちた直後は state が追いつかず読みが 200 で通ることがあるが、続く要求が同じ門で止まる(落とす手の直後のセレクタの手で
    /// Simulator 3/3 が読み 200 → 次の要求 503、以前の観測は Simulator 5/5・実機 4/4 が 503 / 500。実機の1回は 500「Error getting
    /// main window」)。**門を緩めるとセレクタの手が守られなくなる**。セレクタを持たない手
    /// (座標・セレクタ無しの type / pressEnter / swipe / scroll 等)は前面の別の物(ホーム画面)に効くので聞く
    static func batchStepNeedsProcessCheck(_ step: FlowStep) -> Bool {
        step.locator == nil
    }

    /// 残りの手の前でプロセスを聞くか。**相手は次に撃つ手**(宣言はループの先頭で continue して
    /// 確認まで届かないので飛ばす。宣言を「次の手」と読むと、その後の座標の手を聞かずに撃つ)。撃つ手が残っていなければ聞かない
    static func batchProcessCheckNeeded(beforeRemaining remaining: some Collection<FlowStep>) -> Bool {
        remaining.first { !isBatchDeclaration($0) }.map(batchStepNeedsProcessCheck) ?? false
    }

    static let batchStepBuilders: [String: BatchStepBuilder] = [
        "tap": BatchStepBuilder(
            keys: ["selector", "holdSeconds", "maxGestureSeconds", "settle", "waitSeconds", "scroll", "maxSwipes",
                   "x", "y", "linkText", "containerInference", "fastSwipe"]
        ) { raw in
            let hold = raw["holdSeconds"] as? Double ?? FlowStep.defaultTapHoldSeconds
            let duration = hold == FlowStep.defaultTapHoldSeconds ? nil : hold
            let maxGestureSeconds = raw["maxGestureSeconds"] as? Double
            // **座標タップは受ける**。DSL の `tap(x:y:)` があり `ScenarioCodeGen` が 1:1 で
            // 書き出せるので、「通ったバッチはシナリオ行になる」契約は保たれる。
            // **セレクタと併記されたら拒否する**(黙ってどちらかを選ぶと、読み手は自分が何を
            // 撃ったのか分からない)
            if let x = raw["x"] as? Double, let y = raw["y"] as? Double {
                guard raw["scroll"] == nil, raw["maxSwipes"] == nil else {
                    throw MCPError("tap x: y: does not search — scroll:/maxSwipes: only apply to a selector")
                }
                guard raw["linkText"] == nil else {
                    throw MCPError("tap linkText: applies to a selector — it locates text inside the resolved element")
                }
                guard raw["selector"] == nil else {
                    throw MCPError("tap takes either a selector or x/y, not both —"
                        + " drop one (a selector survives a layout change, coordinates do not)")
                }
                let step = FlowStep(action: "tap", duration: duration,
                                    maxGestureSeconds: maxGestureSeconds, settle: batchSettle(raw), x: x, y: y)
                return (step, "tap (\(FTSeconds.format(x)), \(FTSeconds.format(y)))")
            }
            if raw["x"] != nil || raw["y"] != nil {
                throw MCPError("tap needs both x and y for a coordinate tap")
            }
            let selector = try requiredBatchSelector(raw, command: "tap")
            let search = try batchSearch(raw, command: "tap")
            var step = FlowStep(action: "tap", locator: selector.primary,
                                fallbacks: batchFallbacks(selector),
                                direction: search.direction,
                                timeout: raw["waitSeconds"] as? Double, maxSwipes: search.maxSwipes,
                                duration: duration, maxGestureSeconds: maxGestureSeconds,
                                settle: batchSettle(raw),
                                // nil = 実行器の既定(プロファイルの containerInference)。DSL の明示 > 既定と同じ順
                                containerInference: raw["containerInference"] as? Bool,
                                fastSwipe: raw["fastSwipe"] as? Bool,
                                linkText: raw["linkText"] as? String)
            step.noScroll = batchNoScroll(raw)
            return (step, "tap \"\(selector.text)\"")
        },
        "select": BatchStepBuilder(keys: ["selector", "visibility", "waitSeconds", "scroll", "maxSwipes"]) { raw in
            let selector = try requiredBatchSelector(raw, command: "select")
            let search = try batchSearch(raw, command: "select")
            // DSL の visibility:(nil = 実行器の既定)。値は `.visible` / `.any` / `.hidden`(先頭の . は省ける)
            let visibility = try (raw["visibility"] as? String).map { text -> Visibility in
                let name = text.hasPrefix(".") ? String(text.dropFirst()) : text
                guard let value = Visibility(rawValue: name) else {
                    throw MCPError("select's \"visibility\" takes .visible, .any or .hidden (got \"\(text)\").")
                }
                return value
            }
            let step = FlowStep(action: "select", locator: selector.primary,
                                fallbacks: batchFallbacks(selector), direction: search.direction,
                                timeout: raw["waitSeconds"] as? Double, maxSwipes: search.maxSwipes,
                                visibility: visibility)
            return (step, "select \"\(selector.text)\"")
        },
        "type": BatchStepBuilder(keys: ["selector", "text", "replace", "fastReplace", "settle", "waitSeconds", "scroll", "maxSwipes"]) { raw in
            let replace = raw["replace"] as? Bool ?? true
            // **空文字は replace: false のときだけ断る**: 既定の置き換えなら欄を空にする形で、DSL の
            // `type(_:_:replace:)` と `ft_type` が同じことをする(断ると「シナリオに書ける行が
            // batch を通らない」になる)。replace: false の空文字は何も起きないので断る
            guard let text = raw["text"] as? String, !text.isEmpty || replace else {
                throw MCPError("type requires text — to empty a field use clearInput,"
                    + " or type an empty string without replace: false")
            }
            let selector = try optionalBatchSelector(raw)
            let search = try batchSearch(raw, command: "type", hasSelector: selector != nil)
            var step = FlowStep(action: "type", locator: selector?.primary,
                                fallbacks: selector.flatMap(batchFallbacks), text: text,
                                direction: search.direction,
                                timeout: raw["waitSeconds"] as? Double, maxSwipes: search.maxSwipes,
                                settle: batchSettle(raw))
            step.replace = replace
            // DSL の `fastReplace: Bool = true` と同じく、省略は true(実効値は ReplaceClearSkip.effective でプロファイルと畳む)
            step.fastReplace = raw["fastReplace"] as? Bool ?? true
            step.noScroll = batchNoScroll(raw)
            let target = selector.map { " \"\($0.text)\"" } ?? ""
            let suffix = replace ? "" : " (append)"
            return (step, "type\(target) \"\(text)\"\(suffix)")
        },
        "setPickerValue": BatchStepBuilder(keys: ["selector", "value", "waitSeconds"]) { raw in
            let selector = try requiredBatchSelector(raw, command: "setPickerValue")
            guard let value = raw["value"] as? String, !TextNormalization.isBlank(value) else {
                throw MCPError("setPickerValue requires a non-empty value (the text or number to set the wheel to)")
            }
            let step = FlowStep(action: "setPickerValue", locator: selector.primary,
                                fallbacks: batchFallbacks(selector), text: value,
                                timeout: raw["waitSeconds"] as? Double)
            return (step, "setPickerValue \"\(selector.text)\" \"\(value)\"")
        },
        "setSliderValue": BatchStepBuilder(keys: ["selector", "number", "waitSeconds"]) { raw in
            let selector = try requiredBatchSelector(raw, command: "setSliderValue")
            guard let number = raw["number"] as? Double else {
                throw MCPError("setSliderValue requires a number (the value to set the slider to)")
            }
            let text = SliderValueLoop.format(number)
            let step = FlowStep(action: "setSliderValue", locator: selector.primary,
                                fallbacks: batchFallbacks(selector), text: text,
                                timeout: raw["waitSeconds"] as? Double)
            return (step, "setSliderValue \"\(selector.text)\" \(text)")
        },
        "pressEnter": BatchStepBuilder(keys: ["settle"]) { raw in
            (FlowStep(action: "pressEnter", settle: batchSettle(raw)), "pressEnter")
        },
        "rotateTo": BatchStepBuilder(keys: ["orientation", "settle"]) { raw in
            guard let text = raw["orientation"] as? String,
                  let orientation = FTOrientation.parse(text) else {
                throw MCPError("rotateTo takes .portrait or .landscape")
            }
            var step = FlowStep(action: "rotateTo", settle: batchSettle(raw))
            step.direction = orientation.rawValue
            return (step, "rotateTo .\(orientation.rawValue)")
        },
        "hideKeyboard": BatchStepBuilder(keys: ["settle"]) { raw in
            (FlowStep(action: "hideKeyboard", settle: batchSettle(raw)), "hideKeyboard")
        },
        "clearInput": BatchStepBuilder(keys: ["selector", "settle", "waitSeconds", "scroll", "maxSwipes"]) { raw in
            let selector = try optionalBatchSelector(raw)
            let search = try batchSearch(raw, command: "clearInput", hasSelector: selector != nil)
            var step = FlowStep(action: "clearInput", locator: selector?.primary,
                                fallbacks: selector.flatMap(batchFallbacks),
                                direction: search.direction,
                                timeout: raw["waitSeconds"] as? Double, maxSwipes: search.maxSwipes,
                                settle: batchSettle(raw))
            step.noScroll = batchNoScroll(raw)
            return (step, selector.map { "clearInput \"\($0.text)\"" } ?? "clearInput")
        },
        "swipe": BatchStepBuilder(keys: ["direction", "settle"]) { raw in
            guard let text = raw["direction"] as? String, let direction = FTSwipeDirection(rawValue: text)
            else {
                throw MCPError("swipe requires direction (one of up/down/left/right — finger direction)")
            }
            return (FlowStep(action: "swipe", direction: direction.rawValue,
                             settle: batchSettle(raw)), "swipe \(direction.rawValue)")
        },
        "doubleTap": BatchStepBuilder(keys: ["selector", "settle", "waitSeconds", "x", "y"]) { raw in
            // 座標形(`doubleTap(x:y:)`)。tap と同じく、セレクタとの併記・片方だけの指定は拒否する
            if let x = raw["x"] as? Double, let y = raw["y"] as? Double {
                guard raw["selector"] == nil else {
                    throw MCPError("doubleTap takes either a selector or x/y, not both —"
                        + " drop one (a selector survives a layout change, coordinates do not)")
                }
                let step = FlowStep(action: "doubleTap", settle: batchSettle(raw), x: x, y: y)
                return (step, "doubleTap (\(FTSeconds.format(x)), \(FTSeconds.format(y)))")
            }
            if raw["x"] != nil || raw["y"] != nil {
                throw MCPError("doubleTap needs both x and y for a coordinate double tap")
            }
            let selector = try optionalBatchSelector(raw)
            let step = FlowStep(action: "doubleTap", locator: selector?.primary,
                                fallbacks: selector.flatMap(batchFallbacks),
                                timeout: raw["waitSeconds"] as? Double,
                                settle: batchSettle(raw))
            return (step, selector.map { "doubleTap \"\($0.text)\"" } ?? "doubleTap")
        },
        "pinchOut": BatchStepBuilder(
            keys: ["selector", "scale", "durationSeconds", "maxGestureSeconds", "settle", "waitSeconds"]
        ) {
            try batchPinchStep("pinchOut", defaultScale: FlowStep.defaultPinchOutScale, raw: $0)
        },
        "pinchIn": BatchStepBuilder(
            keys: ["selector", "scale", "durationSeconds", "maxGestureSeconds", "settle", "waitSeconds"]
        ) {
            try batchPinchStep("pinchIn", defaultScale: FlowStep.defaultPinchInScale, raw: $0)
        },
        "swipeBy": BatchStepBuilder(
            keys: ["selector", "dxRatio", "dyRatio", "durationSeconds", "maxGestureSeconds", "settle", "waitSeconds"]
        ) { raw in
            guard let dxRatio = raw["dxRatio"] as? Double, let dyRatio = raw["dyRatio"] as? Double else {
                throw MCPError("swipeBy requires dxRatio and dyRatio")
            }
            let selector = try optionalBatchSelector(raw)
            let duration = raw["durationSeconds"] as? Double ?? FlowStep.defaultSwipeDurationSeconds
            let step = FlowStep(action: "swipeBy", locator: selector?.primary,
                                fallbacks: selector.flatMap(batchFallbacks),
                                timeout: raw["waitSeconds"] as? Double,
                                duration: duration == FlowStep.defaultSwipeDurationSeconds ? nil : duration,
                                maxGestureSeconds: raw["maxGestureSeconds"] as? Double,
                                settle: batchSettle(raw),
                                dxRatio: dxRatio, dyRatio: dyRatio)
            let target = selector.map { " \"\($0.text)\"" } ?? ""
            return (step, "swipeBy\(target) (\(dxRatio), \(dyRatio))")
        },
        // 割り込みの宣言(DSL の `irregularHandler`)。dismiss のセレクタは**書いたまま** `text` に持つ
        // (`OK||閉じる` の代替を下書きと実行の両方で落とさないため。locator は detect)。
        // `times:` は書いたときだけ `maxSwipes` に載せる(書かなければ外れない。意味は iosAlertHandler と同じ合計回数)
        "irregularHandler": BatchStepBuilder(keys: ["detect", "dismiss", "times"]) { raw in
            guard let detectText = raw["detect"] as? String, !detectText.isEmpty else {
                throw MCPError("irregularHandler requires the selector of the interruption to watch for")
            }
            let detect = try MCPServer.parseSelectorArgument(detectText, argument: "detect")
            // dismiss の省略 = 検出したものをそのまま閉じる。明示の `''` は省略と読まず断る(DSL の `dismiss: ""` と同じ)
            let dismissText = (raw["dismiss"] as? String) ?? detectText
            let dismiss = try MCPServer.parseSelectorArgument(dismissText, argument: "dismiss")
            let step = FlowStep(action: "irregularHandler", locator: detect.primary,
                                fallbacks: batchFallbacks(detect), text: dismiss.text, maxSwipes: raw["times"] as? Int)
            return (step, "irregularHandler \"\(detect.text)\" → dismiss \"\(dismiss.text)\""
                        + (step.maxSwipes.map { " (times: \($0))" } ?? ""))
        },
        // iOS のシステムアラートの宣言(DSL の `iosAlertHandler`)。題名のパターンは `expected`・ボタンのパターンは `text` に
        // **書いたまま**持つ(下書きの `ScenarioCodeGen` が同じ欄を読む)。検査は DSL と同じ `ValuePattern.patternError`
        // `times:` は `maxSwipes` に載せる(scrollXxx の `repeat` と同じ流儀 = FlowStep に欄を足さない。値域は `ArgumentBounds`)
        "iosAlertHandler": BatchStepBuilder(keys: ["alert", "button", "times"]) { raw in
            guard let alert = raw["alert"] as? String, let button = raw["button"] as? String else {
                throw MCPError("iosAlertHandler requires both alert: (which alert, matched against its title — usually '*part of the"
                    + " title*') and button: (the button to press on it)")
            }
            if let error = ValuePattern.patternError(alert, argument: "alert")
                ?? ValuePattern.patternError(button, argument: "button") {
                throw MCPError("iosAlertHandler: \(error)")
            }
            let limit = raw["times"] as? Int ?? SystemAlertRule.defaultTimes
            return (FlowStep(action: "iosAlertHandler", text: button, expected: alert, maxSwipes: limit),
                    "iosAlertHandler \"\(alert)\" → press \"\(button)\""
                        + (limit == SystemAlertRule.defaultTimes ? "" : " (times: \(limit))"))
        },
        "swipeElementToElement": BatchStepBuilder(
            keys: ["selector", "to", "durationSeconds", "maxGestureSeconds", "settle", "waitSeconds"]
        ) { raw in
            let from = try requiredBatchSelector(raw, command: "swipeElementToElement")
            guard let toText = raw["to"] as? String, !toText.isEmpty else {
                throw MCPError("swipeElementToElement requires to (the end selector)")
            }
            let to = try MCPServer.parseSelectorArgument(toText, argument: "to")
            let duration = raw["durationSeconds"] as? Double ?? FlowStep.defaultSwipeDurationSeconds
            let step = FlowStep(action: "swipeElementToElement", locator: from.primary,
                                fallbacks: batchFallbacks(from), endLocator: to.primary,
                                timeout: raw["waitSeconds"] as? Double,
                                duration: duration == FlowStep.defaultSwipeDurationSeconds ? nil : duration,
                                maxGestureSeconds: raw["maxGestureSeconds"] as? Double,
                                settle: batchSettle(raw))
            return (step, "swipeElementToElement \"\(from.text)\" → \"\(to.text)\"")
        },
        // 座標どうしのドラッグ。DSL と同じ StepExecutor の1アクション(`tap x: y:` と同じ扱い =
        // シナリオ行へ 1:1 で書き出せるので「通ったバッチはシナリオ行になる」は保たれる)
        "swipePointToPoint": BatchStepBuilder(
            keys: ["startX", "startY", "endX", "endY", "durationSeconds", "maxGestureSeconds", "settle"]
        ) { raw in
            guard let startX = raw["startX"] as? Double, let startY = raw["startY"] as? Double,
                  let endX = raw["endX"] as? Double, let endY = raw["endY"] as? Double else {
                throw MCPError("swipePointToPoint requires startX, startY, endX and endY")
            }
            let duration = raw["durationSeconds"] as? Double ?? FlowStep.defaultSwipeDurationSeconds
            let step = FlowStep(action: "swipePointToPoint",
                                duration: duration == FlowStep.defaultSwipeDurationSeconds ? nil : duration,
                                maxGestureSeconds: raw["maxGestureSeconds"] as? Double,
                                settle: batchSettle(raw),
                                x: startX, y: startY, toX: endX, toY: endY)
            return (step, "swipePointToPoint (\(FTSeconds.format(startX)), \(FTSeconds.format(startY)))"
                + " → (\(FTSeconds.format(endX)), \(FTSeconds.format(endY)))")
        },
        // DSL の waitForSettle と同じ1アクション。waitSeconds の既定はステップに載せず executor が解く(tunables)。
        // 範囲の要素が解決できない失敗は throwsException に関わらず失敗(DSL と同じ)
        "waitForSettle": BatchStepBuilder(keys: ["selector", "quietSeconds", "throwsException", "waitSeconds"]) { raw in
            let selector = try optionalBatchSelector(raw)
            let step = FlowStep(action: "waitForSettle", locator: selector?.primary,
                                fallbacks: selector.flatMap(batchFallbacks),
                                timeout: raw["waitSeconds"] as? Double,
                                quietSeconds: raw["quietSeconds"] as? Double,
                                throwsException: raw["throwsException"] as? Bool == false ? false : nil)
            return (step, selector.map { "waitForSettle \"\($0.text)\"" } ?? "waitForSettle")
        },
        "scrollTo": BatchStepBuilder(
            keys: ["selector", "direction", "settle", "waitSeconds", "maxSwipes", "scrollFrame",
                   "startMarginRatio", "endMarginRatio", "containerInference", "fastSwipe"]
        ) { raw in
            let selector = try requiredBatchSelector(raw, command: "scrollTo")
            guard let direction = FTScrollDirection(rawValue: raw["direction"] as? String ?? "down") else {
                throw MCPError("direction must be one of down/up/right/left (content direction)")
            }
            let step = FlowStep(action: "scrollTo", locator: selector.primary,
                                fallbacks: batchFallbacks(selector), direction: direction.swipe.rawValue,
                                timeout: raw["waitSeconds"] as? Double,
                                maxSwipes: raw["maxSwipes"] as? Int ?? FlowStep.defaultMaxSwipes,
                                settle: batchSettle(raw),
                                containerInference: raw["containerInference"] as? Bool,
                                fastSwipe: raw["fastSwipe"] as? Bool,
                                scrollFrame: try batchScrollFrame(raw),
                                startMarginRatio: raw["startMarginRatio"] as? Double,
                                endMarginRatio: raw["endMarginRatio"] as? Double)
            return (step, "scrollTo \"\(selector.text)\"")
        },
        "scrollDown": BatchStepBuilder(keys: ["repeat", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollStep(.down, raw: $0)
        },
        "scrollUp": BatchStepBuilder(keys: ["repeat", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollStep(.up, raw: $0)
        },
        "scrollRight": BatchStepBuilder(keys: ["repeat", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollStep(.right, raw: $0)
        },
        "scrollLeft": BatchStepBuilder(keys: ["repeat", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollStep(.left, raw: $0)
        },
        "scrollToBottom": BatchStepBuilder(keys: ["maxSwipes", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollEdgeStep(.down, name: "scrollToBottom", raw: $0)
        },
        "scrollToTop": BatchStepBuilder(keys: ["maxSwipes", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollEdgeStep(.up, name: "scrollToTop", raw: $0)
        },
        "scrollToRightEdge": BatchStepBuilder(keys: ["maxSwipes", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollEdgeStep(.right, name: "scrollToRightEdge", raw: $0)
        },
        "scrollToLeftEdge": BatchStepBuilder(keys: ["maxSwipes", "settle", "scrollFrame", "startMarginRatio", "endMarginRatio"]) {
            try batchScrollEdgeStep(.left, name: "scrollToLeftEdge", raw: $0)
        },
    ]

    /// `settle: false` だけを FlowStep へ運ぶ(true は既定 = nil)
    private static func batchSettle(_ raw: [String: Any]) -> Bool? {
        raw["settle"] as? Bool == false ? false : nil
    }

    private static func requiredBatchSelector(_ raw: [String: Any], command: String) throws -> FTSelector {
        guard let text = raw["selector"] as? String, !text.isEmpty else {
            throw MCPError("\(command) requires selector (same syntax as the DSL: #id, a label, .type, a||b)")
        }
        return try Self.parseSelectorArgument(text, argument: "selector")
    }

    /// `scroll:`(DSL の `FTScrollOption`)と `maxSwipes:` を FlowStep の探索欄へ写す(DSL の tapImpl 等と同じ規則:
    /// direction は**指の向き**・maxSwipes は探索するときだけ載せる)。バッチに `withScroll*` の文脈は無いので
    /// `.noScroll` は探索の欄では省略と同じ(明示の印は `batchNoScroll`)。**`maxSwipes:` だけ・セレクタ無しの `scroll:` は断る**(指定したのに効かない形)
    private static func batchSearch(_ raw: [String: Any], command: String,
                                    hasSelector: Bool = true) throws -> (direction: String?, maxSwipes: Int?) {
        guard let text = raw["scroll"] as? String, text != "noScroll" else {
            if raw["maxSwipes"] != nil {
                throw MCPError("\(command): maxSwipes: only applies with scroll: .down/.up/.right/.left")
            }
            return (nil, nil)
        }
        guard let direction = FTScrollDirection(rawValue: text) else {
            throw MCPError("\(command): scroll: takes .down, .up, .right, .left or .noScroll (content direction)")
        }
        guard hasSelector else {
            throw MCPError("\(command): scroll: searches for the target, so it needs a selector")
        }
        return (direction.swipe.rawValue, raw["maxSwipes"] as? Int ?? FlowStep.defaultMaxSwipes)
    }

    /// `scroll: .noScroll` の明示(DSL の tapImpl 等と同じ写し = `FlowStep.noScroll`。探索の欄は省略と同じだが、救済の払いも送らない)
    private static func batchNoScroll(_ raw: [String: Any]) -> Bool? {
        (raw["scroll"] as? String) == "noScroll" ? true : nil
    }

    private static func optionalBatchSelector(_ raw: [String: Any]) throws -> FTSelector? {
        // 省略は引数を書かないこと。明示の `''`(空・空白・見えない文字だけ)は「省略」と読まず `parseSelectorArgument` が断る
        guard let text = raw["selector"] as? String else { return nil }
        return try Self.parseSelectorArgument(text, argument: "selector")
    }

    private static func batchFallbacks(_ selector: FTSelector) -> [FlowLocator]? {
        selector.fallbacks.isEmpty ? nil : selector.fallbacks
    }

    private static func batchScrollFrame(_ raw: [String: Any]) throws -> FlowLocator? {
        guard let text = raw["scrollFrame"] as? String else { return nil }   // 明示の空は断る(optionalBatchSelector と同じ)
        let resolved = FTSelector.scrollFrameLocator(text)
        if let error = resolved.error { throw MCPError("scrollFrame: \(error)") }
        return resolved.locator
    }

    private static func batchPinchStep(_ action: String, defaultScale: Double, raw: [String: Any])
        throws -> (step: FlowStep, summary: String) {
        let selector = try optionalBatchSelector(raw)
        let scale = raw["scale"] as? Double ?? defaultScale
        let duration = raw["durationSeconds"] as? Double ?? FlowStep.defaultPinchDurationSeconds
        let step = FlowStep(action: action, locator: selector?.primary,
                            fallbacks: selector.flatMap(batchFallbacks),
                            timeout: raw["waitSeconds"] as? Double,
                            duration: duration == FlowStep.defaultPinchDurationSeconds ? nil : duration,
                            maxGestureSeconds: raw["maxGestureSeconds"] as? Double,
                            settle: batchSettle(raw),
                            scale: scale)
        let target = selector.map { " \"\($0.text)\"" } ?? ""
        return (step, "\(action)\(target) x\(scale)")
    }

    private static func batchScrollStep(_ direction: FTScrollDirection, raw: [String: Any])
        throws -> (step: FlowStep, summary: String) {
        let times = raw["repeat"] as? Int ?? 1
        let step = FlowStep(action: "scroll", direction: direction.swipe.rawValue,
                            maxSwipes: max(1, times), settle: batchSettle(raw),
                            scrollFrame: try batchScrollFrame(raw),
                            startMarginRatio: raw["startMarginRatio"] as? Double,
                            endMarginRatio: raw["endMarginRatio"] as? Double)
        let name = "scroll\(direction.rawValue.capitalized)"
        return (step, times > 1 ? "\(name) ×\(times)" : name)
    }

    private static func batchScrollEdgeStep(_ direction: FTScrollDirection, name: String,
                                            raw: [String: Any]) throws -> (step: FlowStep, summary: String) {
        let step = FlowStep(action: "scrollToEdge", direction: direction.swipe.rawValue,
                            maxSwipes: raw["maxSwipes"] as? Int ?? FlowStep.defaultMaxEdgeSwipes,
                            settle: batchSettle(raw),
                            scrollFrame: try batchScrollFrame(raw),
                            startMarginRatio: raw["startMarginRatio"] as? Double,
                            endMarginRatio: raw["endMarginRatio"] as? Double)
        return (step, name)
    }

    /// category が operation/scroll 以外の DSL コマンドを弾いたときの一般案内(app 以外)。
    /// カテゴリ名は列挙せずメッセージだけ変える —— 索引にカテゴリが増えても分岐を足さずに済む
    /// よう、既知カテゴリだけ具体化し、それ以外は ft_dsl_commands へ誘導する
    private static func batchCategoryGuidance(_ category: String) -> String {
        switch category {
        case "existence", "id", "text", "value", "this":
            return "It is an assertion — run ft_snapshot after the batch and check it yourself, or"
                + " write the assertion when you save the scenario."
        case "control":
            return "It is DSL control flow (loop/conditional), which only makes sense inside a"
                + " written scenario."
        case "memo":
            return "The memo (and the run memo) lives inside a scenario run, which a live ft_batch call does not have —"
                + " it works only in a written scenario (fleetest run / ft_run_scenario)."
        case "structure":
            return "It is a structural DSL keyword (scene/action/expectation/…), not a runnable step."
        case "flick":
            return "flick gestures are out of scope for ft_batch — write it into the scenario, or"
                + " use ft_drag for a similar swipe."
        default:
            return "See ft_dsl_commands category: \(category)."
        }
    }

    /// operation/scroll カテゴリの中で、まだ1ステップに翻訳できていない名前の案内
    /// (block を包むコマンド・座標直指定・値アクセサ)
    private static func batchUnsupportedGuidance(_ command: String) -> String {
        if command == "lastElement" {
            return "lastElement reads the element the previous select/exist grabbed — it runs nothing."
        }
        if command == "gesture" {
            return "gesture takes a trailing closure of multi-finger, timed paths that does not fit a"
                + " single DSL line — call ft_gesture directly instead."
        }
        if ["fold", "unfold", "hinge"].contains(command) {
            return "folding changes the device's screen and has no single-step translation — call ft_fold"
                + " (state: fold|unfold, or degrees: 0-180) directly instead."
        }
        if command.hasPrefix("with") {
            return "it wraps a block of other commands — ft_batch steps are flat; give the wrapped"
                + " commands as their own steps instead."
        }
        return "call ft_dsl_commands name: \(command) to see what it does."
    }

    /// 1手ぶんの計画。**1手目に限り ref を持てる**(`pendingRef` が非 nil)。ref をセレクタへ
    /// 解決するには生きたスナップショットが要る(RefGuard の再照合 + SelectorNaming の一意性検査)
    /// ので、その解決だけは実行ループの直前(driver 取得後)まで持ち越す —— `step`/`summary` は
    /// その間ダミー(実行はされない。`resolvePendingRef` が上書きしてから使う)
    struct BatchPlannedStep {
        var step: FlowStep
        var summary: String
        var pendingRef: PendingBatchRef?
    }

    /// 1手目の ref を解決するのに要る材料。`raw` は selector 抜き(解決後にそこへ差し込んで
    /// 同じ builder へ通す —— セレクタが書ける手なら builder の組み立てロジックを2つ持たない)
    struct PendingBatchRef {
        let ref: Int
        let raw: [String: Any]
        let builder: BatchStepBuilder
        /// 警告の文言の操作名(バッチの手のコマンド名)
        let command: String
    }

    /// ft_batch が走らない種類のコマンドへの断り(構文の検査より先に使う。走れるコマンドは nil)
    private static func batchCategoryRefusal(command: String, info: DSLCommandInfo) -> MCPError? {
        guard !(batchAllowedCategories.contains(info.category) || batchDeclarationCommands.contains(command)) else { return nil }
        if info.category == "app", let alternative = batchAppCommandAlternatives[command] {
            return MCPError("\"\(command)\" changes the app's lifecycle or its data, which ft_batch"
                + " does not run (one approval should not be able to reach data-wiping commands)"
                + " — \(alternative)")
        }
        return MCPError("\"\(command)\" is a DSL command in the \(info.category) category — ft_batch only runs"
            + " operation/scroll commands. " + batchCategoryGuidance(info.category))
    }

    /// 1手(DSL の呼び出し1行)の検証(**デバイスに触らない**。実行前に全行へ通す)。
    /// 構文は `BatchLineParser`(純粋関数)、引数の妥当性は `BatchStepResolver` に委ね、ここは
    /// 「コマンド名は実在するか」「カテゴリは operation/scroll か」「1ステップへ翻訳できるか」の
    /// 3段だけを見る(既存の拒否経路。名前・カテゴリのメッセージは変えない)。
    ///
    /// **ref はステップ0(1手目)でだけ、セレクタを取るコマンドでだけ書ける**
    /// (`BatchStepResolver.resolve` が stepIndex とセレクタの有無で判定する)。通った場合、
    /// `raw["ref"]` に整数が入り、`builder.build` はまだ呼ばない(セレクタが無いので呼べない)
    /// —— `pendingRef` に包んで返し、解決は `batch(_:)` 側(driver 取得後)に委ねる
    static func planBatchStep(_ line: String, stepIndex: Int) throws -> BatchPlannedStep {
        let parsed: BatchParsedLine
        do {
            parsed = try BatchLineParser.parse(line)
        } catch let error as BatchLineSyntaxError {
            // 実行できない種類のコマンドは、引数の構文より先に「なぜ断るか」を言う(`launch com.x` が構文エラーに化けない)
            if let name = error.commandName {
                if name == "launch", let alternative = batchAppCommandAlternatives["launchApp"] {
                    // ツール名の `launch` は DSL に無い(正しい名前は launchApp)
                    throw MCPError("\"launch\" is not a DSL command and ft_batch does not run app launches — \(alternative)")
                }
                if let info = DSLCommandIndex.all.first(where: { $0.name == name }),
                   let refusal = batchCategoryRefusal(command: name, info: info) {
                    throw refusal
                }
            }
            var message = error.baseMessage
            if let name = error.commandName,
               let info = DSLCommandIndex.all.first(where: { $0.name == name }) {
                // シグネチャは正形(括弧+カンマ)で書かれている —— そのまま写すと今度は
                // 括弧の拒否を踏むので、バッチでの書き方を毎回添える
                message += " Signature: \(info.signature) — in ft_batch, write it without"
                    + " parentheses/commas (single-quoted, space-separated)."
            }
            message += " See ft_dsl_commands."
            throw MCPError(message)
        }
        let command = parsed.name
        guard let info = DSLCommandIndex.all.first(where: { $0.name == command }) else {
            throw MCPError("\"\(command)\" is not a DSL command — call ft_dsl_commands to see the"
                + " valid names (a name not in that index does not exist)")
        }
        if let refusal = batchCategoryRefusal(command: command, info: info) { throw refusal }
        guard let builder = batchStepBuilders[command] else {
            throw MCPError("\"\(command)\" is recognized (category: \(info.category)) but ft_batch"
                + " has no single-step translation for it — \(batchUnsupportedGuidance(command))")
        }
        let raw: [String: Any]
        do {
            raw = try BatchStepResolver.resolve(command: command, signature: info.signature,
                                                args: parsed.args, declaredKeys: builder.keys,
                                                stepIndex: stepIndex)
        } catch let error as BatchStepResolver.ResolveError {
            throw MCPError(error.message)
        }
        // **値域は resolve の戻り値をここ1箇所で舐める**(22個の BatchStepBuilder それぞれに
        // 足さない)—— DSL 行は MCPServer.intArgument/doubleArgument を経由しないので、
        // 型が合っていても 0/負のような無意味な値(`holdSeconds: -1` 等)がそのまま通っていた
        try Self.checkBatchArgumentBounds(raw, command: command)
        // 秒数の相互検査(seconds ≤ maxGestureSeconds(省略時は既定10秒))は値域の隣。
        // checkBatchArgumentBounds は型/絶対上限(60秒)のスキーマ検査しかできない
        if let violation = ArgumentBounds.gestureCapViolation(raw) {
            throw MCPError("\(command): \(violation)")
        }
        if let ref = raw["ref"] as? Int {
            var withoutRef = raw
            withoutRef["ref"] = nil
            // 引数の誤りは、宣言がダイアログを押す前に断る(本番の組み立ては ref が解決した後)
            var probe = withoutRef
            probe["selector"] = "#ref"
            _ = try builder.build(probe)
            return BatchPlannedStep(step: FlowStep(action: command), summary: "\(command) ref \(ref)",
                                    pendingRef: PendingBatchRef(ref: ref, raw: withoutRef, builder: builder, command: command))
        }
        let (step, summary) = try builder.build(raw)
        return BatchPlannedStep(step: step, summary: summary, pendingRef: nil)
    }

    /// `BatchStepResolver.resolve` が返した `raw` の Int/Double 値を `ArgumentBounds` に掛ける。
    /// **ここが唯一の呼び口**(各 BatchStepBuilder には足さない)—— `BatchStepResolver.intKeys`/
    /// `doubleKeys` の鍵名はどのコマンドでも共通なので、戻り値を1回舐めれば全コマンドに効く。
    /// 座標・ref のような `.unbounded` 登録の鍵は `ArgumentBounds.violation` が常に nil を返すので
    /// 素通しされる
    static func checkBatchArgumentBounds(_ raw: [String: Any], command: String) throws {
        for (key, value) in raw {
            let numeric: Double?
            switch value {
            case let intValue as Int: numeric = Double(intValue)
            case let doubleValue as Double: numeric = doubleValue
            default: numeric = nil
            }
            guard let numeric else { continue }
            // `holdSeconds: 0` は DSL の既定(通常のタップ = `FlowStep.defaultTapHoldSeconds`)。ft_tap / ft_long_press の
            // 値域(0 を含まない)をそのまま当てると、シナリオから写した正当な行が断られる(通ったバッチは 1:1 で写せる、の逆向き)
            if key == "holdSeconds", numeric == FlowStep.defaultTapHoldSeconds { continue }
            guard let violation = ArgumentBounds.violation(key, numeric) else { continue }
            throw MCPError("\(command): \(violation)")
        }
    }

    /// 1手目の ref をセレクタへ解決する。**ft_tap と同じ経路を通す**(2つ目の実装を作らない):
    /// `verifiedRef` が RefGuard で再照合する(gone は throw・ghost/moved は警告付きで進む —
    /// ft_tap の扱いと食い違わせない)。掴めた要素からステップを組む純粋な部分は
    /// `buildResolvedRefStep` に切り出してある(デバイスへ触れないのでテストしやすい)
    /// `closeDeclared` = 照合が断ったときに宣言のダイアログを閉じる(true = 閉じたので1度だけ照合し直す)。**断られる前には閉じない** ——
    /// 対象とダイアログが同じ木に載っている画面では、閉じた後の木と採った木を比べると、動いていない対象まで「別の行」と断る
    private func resolvePendingBatchRef(_ pending: PendingBatchRef, driver: AppDriver, args: [String: Any],
                                        closeDeclared: () async throws -> Bool) async throws
        -> (step: FlowStep, summary: String, note: String) {
        let alerts = Self.leadingAlertRules(args)
        // 1回目の照合が木を撮って世代を進めるので、番号が古いかは渡された時点で決める(閉じた後の照合が、最新の ref を「古い」と言わない)
        let staleAsGiven = resolveSessionRef(pending.ref, args: args)?.isStale
        let resolvedRef: Int, refNote: String
        do {
            (resolvedRef, refNote) = try await verifiedRef(pending.ref, driver: driver, args: args, operation: pending.command,
                                                           declaredAlerts: alerts, defersScreen: true)
        } catch let refusal where refusal is MCPError || refusal is RefRefusalWithScreen {
            guard try await closeDeclared() else { throw await attachingScreen(refusal, driver: driver, args: args) }
            (resolvedRef, refNote) = try await verifiedRef(pending.ref, driver: driver, args: args, operation: pending.command,
                                                           declaredAlerts: alerts, staleAsGiven: staleAsGiven)
        }
        guard let snapshot = lastSnapshots[Self.sessionKey(args)],
              let element = snapshot.elements.first(where: { $0.ref == resolvedRef }) else {
            // verifiedRef が撮り直した木に無いことは実際には起きない(見つからなければ .gone で
            // 既に throw している)が、将来ここが緩んでも黙って落ちないよう明示する
            throw MCPError("ref [\(pending.ref)] could not be re-read after resolving —"
                + " take a fresh ft_snapshot and try again")
        }
        return try Self.buildResolvedRefStep(pending, element: element, snapshot: snapshot,
                                             refNote: refNote)
    }

    /// **純粋な部分**: 掴めた要素(`element`)から、ft_batch がそのまま実行できるステップを組む。
    /// `SelectorNaming.graded` が「そのまま書けるセレクタ」を作る(ft_tap の推奨セレクタと同じ
    /// 実装)。**graded が nil(セレクタが作れない)のときだけここで拒否する** —— RefGuard は
    /// 「叩けるか」しか見ないので、「シナリオへ書けるセレクタがあるか」は別の関門
    static func buildResolvedRefStep(_ pending: PendingBatchRef, element: ElementInfo,
                                     snapshot: SnapshotResponse, refNote: String) throws
        -> (step: FlowStep, summary: String, note: String) {
        // 押す手(tap・doubleTap。tap の長押しを含む)は ft_tap の推奨・下書きと同じく、番号入りの #id なら中の文字で書く
        // (DR-271)。linkText はリンクの位置を押すので対象外
        let naming = Self.SelectorNaming(snapshot)
        let presses = ["tap", "doubleTap"].contains(pending.command) && pending.raw["linkText"] == nil
        guard let graded = presses ? naming.gradedPreferringInnerText(for: element, in: snapshot)
            : naming.graded(for: element, in: snapshot) else {
            throw MCPError("[\(pending.ref)] \(RefGuard.describe(element)) has no selector that"
                + " picks it out uniquely on this screen, so ft_batch cannot target it (a batch"
                + " step must be reproducible as a selector). Call ft_tap ref: \(pending.ref)"
                + " instead, then run the rest as a separate ft_batch.")
        }
        var raw = pending.raw
        raw["selector"] = graded.selector
        let (step, summary) = try pending.builder.build(raw)
        let caution = graded.durability.caution
        let note = " (ref \(pending.ref) resolved to this selector\(caution))" + refNote
        return (step, summary, note)
    }

    /// steps の文字列を手に分割する(`;` と改行が区切り。引用符の中は区切らない ——
    /// 規則は `BatchLineParser.splitSteps`)。前後の空白は `BatchLineParser.normalize` と同じ規則で
    /// 落とし、空行は無視する。**上限は分割後の手数で数える**(CLAUDE.md)
    static let batchStepsUsage = "steps is required — DSL lines in one string, e.g."
        + " \"tap '#id'; swipe .up\""

    static func flattenBatchLines(_ raw: String) -> [String] {
        BatchLineParser.splitSteps(raw)
            .map(BatchLineParser.normalize)
            .filter { !$0.isEmpty }
    }

    /// run up to `batchStepLimit` operation/scroll DSL steps in one approval, stopping at the
    /// first failure. Execution is delegated to `StepExecutor` (same driver/hint resolution as
    /// `scrollTo` — `resolveExecutorHints`); the final tree goes through the shared render path
    /// (`snapshotBody`) so it carries the same MCP-only notes (ghost/occlusion/offscreen) that
    /// ft_snapshot does. Per-step output is folded to one line each — only the last screen gets a tree
    func batch(_ args: [String: Any]) async throws -> [[String: Any]] {
        // steps は文字列1本だけ(ユーザー決定・表記は1つ。配列形は廃止)。
        // MCP の arguments はオブジェクト必須なのでキー自体は消せず、これが最小の形
        guard let joined = args["steps"] as? String else {
            if args["steps"] is [Any] {
                throw MCPError("steps is one string, not an array — separate steps with ';':"
                    + " \"tap '#id'; swipe .up\"")
            }
            throw MCPError(Self.batchStepsUsage)
        }
        let dslLines = Self.flattenBatchLines(joined)
        guard !dslLines.isEmpty else {
            throw MCPError(Self.batchStepsUsage)
        }
        guard dslLines.count <= Self.batchStepLimit else {
            throw MCPError("steps has \(dslLines.count) entries — ft_batch allows at most"
                + " \(Self.batchStepLimit) per call (blast radius and output size)")
        }
        // **全手を実行前に検証する**: 途中の手が弾かれると分かっているのに、それより前の手を
        // デバイスへ通すと、失敗前提の状態変化だけを残すことになる
        var plans: [BatchPlannedStep] = []
        for (index, line) in dslLines.enumerated() {
            do {
                // ref を書けるのは最初に撃つ手。その前の宣言は木を変えないので数えない
                plans.append(try Self.planBatchStep(line, stepIndex: plans.filter { !Self.isBatchDeclaration($0.step) }.count))
            } catch {
                var message = "step \(index + 1): \(error.localizedDescription)"
                // 閉じ忘れの引用符は後続の手をこの手に呑み込む(splitSteps は引用符の中の `;` で
                // 区切らないため)。呑み込んだ行を黙って見せると、書いた覚えのない step 1 を
                // 延々と直すことになる —— 実際の誤りは引用符のほう
                if line.contains(";") || line.contains("\n") {
                    message += " (this step contains a ';' or a newline — if you did not write"
                        + " them in one step, an unbalanced quote merged the following steps"
                        + " into this one; escape apostrophes as \\' inside '…', or use \"…\")"
                }
                throw MCPError(message)
            }
        }

        if Self.platformName(args) == "android", let refusal = Self.tapOnHandledButtonRefusal(plans.map(\.step)) {
            throw MCPError(refusal + (args["launch"] == nil ? "" : ", the app was not launched"))
        }

        if Self.platformName(args) == "android",
           let index = plans.firstIndex(where: { $0.step.action == "iosAlertHandler" }) {
            throw MCPError("step \(index + 1): iosAlertHandler is for iOS (on Android a system dialog is in the element list — write"
                + " tap '<button>', or irregularHandler '<text on the dialog>' dismiss: '<button>') — nothing was sent"
                + (args["launch"] == nil ? "" : ", the app was not launched"))
        }

        // **launch: は ft_launch の本体をそのまま通す**(門・起動の記憶・下書きの起点を2つ持たない)。
        // 起動し直した後の画面に、起動前に読んだ ref は残らないので、1手目の ref は断る
        var lines: [String] = []
        let clock = ContinuousClock()
        if let launchBundle = args["launch"] as? String {
            let alertButton = try Self.stringArgument(args, "alertButton")
            if alertButton != nil, Self.platformName(args) == "android" {
                throw MCPError("alertButton is for iOS (on Android a system dialog is in the element list — write tap '<button>'"
                    + " as the first step) — nothing was sent, the app was not launched")
            }
            if let index = plans.firstIndex(where: { $0.pendingRef != nil }) {
                throw MCPError("step \(index + 1): a ref comes from the screen before the relaunch, which launch:"
                    + " replaces — write the first step with a selector (give it waitSeconds: if the"
                    + " first screen takes a while)")
            }
            var launchArgs = args
            for key in ["steps", "launch", "alertButton", "waitFor", "waitSeconds", "snapshotAfter", "resume"] {
                launchArgs[key] = nil
            }
            launchArgs["bundleId"] = launchBundle
            let start = clock.now
            do {
                // 段を戻す: ftLaunch は自分の段(launching the app)を立てたまま返すので、包まないと
                // 後の手順の時間まで起動に積まれる(実機 SE3: 起動 3.2 秒の batch が「launching the app 31.2s」)
                _ = try await SlowCallWatchdog.marking("launch:") { try await ftLaunch(launchArgs) }
            } catch {
                // 元のエラーを抱えたまま投げる(MCPError に畳むと、接続断の案内と配達の注記が出ない)
                throw MCPAnnotatedError(underlying: error, suffix: "",
                                        prefix: "launch \(launchBundle) failed — no step was run: ")
            }
            lines.append("0. launch \(launchBundle) — ok (\(Int((clock.now - start) / .milliseconds(1)))ms)")
            if let alertButton {
                do {
                    lines.append("0. " + (try await pressAlertAfterLaunch(alertButton, driver: try await driver(args), args: args)))
                } catch {
                    throw MCPAnnotatedError(underlying: error, suffix: "", prefix: lines.joined(separator: "\n")
                        + "\nNo step was run; the app stays launched, so send the steps again without launch:. ")
                }
            }
        }

        let batchDriver = try await driver(args)
        // **手が動く前の起点**(settle-lite の beforeAction と同じ役目)。ループ中は recordSnapshot
        // を呼ばない(呼ぶのは失敗時の throw 直前と成功時の末尾だけ)ので、ここで捕まえておけば
        // 上書きより先に取れる
        let beforeBatch = beforeActionTree(args)
        let (isAndroid, uiFrameworkHint) = await resolveExecutorHints(batchDriver, args: args)
        let executor = StepExecutor(driver: batchDriver, fallbackDriver: systemUIFallbackDriver(args, isAndroid: isAndroid),
                                    occlusionOCRMode: .off, releasesScrollTouch: !isAndroid,
                                    isAndroid: isAndroid, tunables: executionDefaults(args).tunables, uiFramework: uiFrameworkHint,
                                    containerInference: executionDefaults(args).containerInference,
                                    fastSwipe: executionDefaults(args).fastSwipe,
                                    fastReplace: executionDefaults(args).fastReplace)
        executor.notesLandscapeWithoutRotate = false
        executor.declaredEdgeDeparture = sessions[Self.sessionKey(args)]?.declaredEdgeDeparture ?? DeclaredEdgeDeparture()
        executor.typedOverLeftover.value = sessions[Self.sessionKey(args)]?.typedOverLeftover ?? false
        executor.unregisteredAlertGuidance = Self.batchAlertGuidance
        // 手の間でこの関数が木を撮り直さない(座標の手の前の読みは、解決を使わない手の前だけ)ので持ち越せる(StepExecutor.carriesSettledTreeBetweenSteps)
        executor.carriesSettledTreeBetweenSteps = true
        executor.placeholderWaitCutoff = (Self.waitForQuietCutoffSeconds, { Self.placeholderStands($0, in: $1) })
        wireAppGoneGuard(executor, driver: batchDriver, isAndroid: isAndroid, args: args)
        wireDialogSearchGate(executor, driver: batchDriver, isAndroid: isAndroid, args: args)

        // **1手目の ref はここで初めて解決する**(driver が要る: RefGuard の再照合と
        // SelectorNaming の一意性検査)。それでも実行ループの前 —— 「全手を実行前に検証する」を
        // 崩さない。パーサが ref を最初に撃つ手にしか通さないので、pendingRef は多くて1つ
        var refResolutionNote: String?
        var firstStepRetargeted: String?
        let firstActing = plans.firstIndex { !Self.isBatchDeclaration($0.step) }
        // 宣言で閉じたダイアログ(システムアラートは権限の状態を変えるので、押したボタンと題名を必ず手の行で言う)
        let closedAlerts = LockedValue<[String]>([])
        let systemAlertPressed = LockedValue(false)
        executor.onSystemAlertDismissed = { message in
            systemAlertPressed.withLock { $0 = true }
            closedAlerts.withLock { $0.append(message) }
        }
        func takeClosedAlertsNote() -> String {
            let messages = closedAlerts.withLock { taken in
                defer { taken = [] }
                return taken
            }
            return messages.map { " (\($0))" }.joined()
        }
        // 宣言が押した枚数を下書きの記録へ写す(下書きの登録の行は、押した枚数 + まだ使える宣言のぶん要る)
        var alertSummaries: [String: String] = [:]   // 登録の表示形 → 宣言の手の要約
        var countedPresses = 0
        func noteAnsweredAlerts() {
            let pressed = executor.systemAlertWatchlist.pressedRules
            for summary in pressed.dropFirst(countedPresses).compactMap({ alertSummaries[$0] }) {
                interactions.markAlertAnswered(summary: summary, device: draftDeviceKey(args))
            }
            countedPresses = pressed.count
        }
        /// シナリオのその手では閉じないところで閉じた宣言を、下書きの記録へ残す
        func noteClosedDeclarations(_ keys: Set<String>) {
            let closed = plans.map(\.step).filter {
                $0.action == "irregularHandler" && (try? Self.interruptHandler(from: $0)).map { keys.contains($0.key) } == true
            }
            interactions.noteClosedDeclarations(closed, device: draftDeviceKey(args))
        }
        // ref の照合の前に閉じた宣言。1手目の実行が数え直すので、その手が失敗したときのために控える
        var closedBeforeFirstStep: Set<String> = []
        // この添字より前の宣言は、下の ref の照合の前に実行器へ登録済み(ループで二重に登録しない)
        var registeredDeclarations = 0
        /// 同じ宣言は記録を1つにする(1回ごとの宣言なので、呼び出しのたびに書かれる。
        /// 下書きでは冒頭に1回あれば足りる)。**recordAction を通さない** —— 画面を変えない宣言を操作回数に
        /// 数えると、古い ref の注記が「このセッション自身の操作が原因」と誤って言う
        /// **宛先の台の印を付け、重複もその台の範囲で見る**(印が無いと scope(all:device:) がどの台の下書きにも残し、
        /// 別の台の同じ宣言がこの台の宣言を落とす)
        func recordDeclaration(at index: Int) {
            let plan = plans[index], device = draftDeviceKey(args)
            let isSystemAlert = plan.step.action == "iosAlertHandler"
            var needed = 1
            if isSystemAlert, let rule = try? Self.systemAlertRule(from: plan.step) {
                alertSummaries[rule.described] = plan.summary
                // ref の確かめの前にまとめて登録した宣言は、ここまでに書いた数で数える(登録は全部済んでいて、使い切った物は外れている)
                needed = index < registeredDeclarations
                    ? plans[...index].filter { $0.step.action == plan.step.action && $0.summary == plan.summary }.count
                    : executor.systemAlertWatchlist.rules.filter { $0 == rule }.count
            }
            // `times:` を書いた irregularHandler はまとめない: 使い切ると外れるので、1行に減らすと下書きの閉じる回数が実際より足りなくなる
            if (!isSystemAlert && plan.step.maxSwipes != nil) || interactions.scope(all: false, device: device).filter({
                $0.step?.action == plan.step.action && $0.summary == plan.summary
                    && !(isSystemAlert && $0.alertAnswersAreFull) }).count < needed {
                interactions.record(InteractionLog.Entry(step: plan.step, unresolved: nil, summary: plan.summary,
                                                         deviceKey: device))
            }
        }
        if let refIndex = plans.firstIndex(where: { $0.pendingRef != nil }), let pending = plans[refIndex].pendingRef {
            for plan in plans[..<refIndex] { try Self.registerDeclaration(plan.step, on: executor) }
            registeredDeclarations = refIndex
            let resolved: (step: FlowStep, summary: String, note: String)
            // 閉じたことを、このセッション自身の操作として数える(数えないと、閉じた後の木の変化を外の要因と言い、付け替えの断りも効かない)
            func countingOwnAction(_ close: () async throws -> Void) async throws -> Bool {
                let before = closedAlerts.withLock { $0.count }
                func acted() -> Bool { closedAlerts.withLock { $0.count } > before }
                defer { if acted() { sessionActionCounts[Self.sessionKey(args), default: 0] += 1 } }
                try await close()
                return acted()
            }
            // 番号そのものが無効なら閉じない(送る前に断れる)。SpringBoard に向けたセッションの ref はダイアログのボタンそのものを
            // 名指しうるので、宣言が先に押さない。いま SpringBoard の木を読んでいるときも閉じない(アプリの ref は必ず断られるのに権限だけ答える)
            func mayClose() -> Bool {
                guard let taken = generationSnapshot(containing: pending.ref, args: args) else { return false }
                return ![taken, lastSnapshots[Self.sessionKey(args)] ?? taken].contains { pointsAtSpringBoard($0, args: args) }
            }
            do {
                // 先に閉じたアラートは**照合が終わってから数える**(アプリの木の外の操作。先に数えると、付け替えの断りが強まり対象を断る)
                var alertActed = false
                defer { if alertActed { sessionActionCounts[Self.sessionKey(args), default: 0] += 1 } }
                // システムアラートは照合の門を通り、手の入口が閉じる。**キーボードが出ている(出てくる)ときだけ先に閉じる**(前面のままではキーボードを閉じられない)
                if mayClose(), lastSnapshots[Self.sessionKey(args)].map(KeyboardWait.isShown) == true
                    || pendingTypeKeyboardChecks[Self.sessionKey(args)] != nil {
                    defer { alertActed = !closedAlerts.withLock { $0.isEmpty } }
                    try await closeDeclaredSystemAlert(executor, driver: batchDriver, command: pending.command)
                }
                resolved = try await resolvePendingBatchRef(pending, driver: batchDriver, args: args) {
                    guard mayClose() else { return false }
                    return try await countingOwnAction {
                        try await executor.closeDeclaredInterruptionsBeforeResolving { message in closedAlerts.withLock { $0.append(message) } }
                    }
                }
            } catch {
                if systemAlertPressed.withLock({ $0 }) { expectMoreSystemAlerts(args: args) }
                // 手は送っていないが、ダイアログは閉じている(権限の状態が変わる)ので黙らない
                let closed = takeClosedAlertsNote()
                guard !closed.isEmpty else { throw error }
                // 宣言の行も下書きに残す(送り直しでは宣言を書かないことがある)
                for index in 0..<refIndex { recordDeclaration(at: index) }
                noteAnsweredAlerts()
                noteClosedDeclarations(executor.goneInterruptionKeys)
                throw MCPAnnotatedError(underlying: error, suffix: "",
                                        prefix: "Before the ref was accepted, a declaration acted\(closed); no step was run. ")
            }
            closedBeforeFirstStep = executor.goneInterruptionKeys
            plans[refIndex].step = resolved.step
            plans[refIndex].summary = resolved.summary
            plans[refIndex].pendingRef = nil
            refResolutionNote = resolved.note
            // verifiedRef が今この呼び出しの中で立てた印(冒頭で消してから立てる)を1手目の記録へ渡す
            firstStepRetargeted = sessions[Self.sessionKey(args)]?.refRetarget?.note
            sessions[Self.sessionKey(args)]?.refRetarget = nil
        }
        // **木を返す他のツールと同じく interactiveOnly/expandBulk を継承する**(ft_batch だけ全行の木を返していた =
        // 計測で指摘。ft_batch はこの2つを引数に持たないので、継承だけ)。
        // ref の断りも自分で継承して名乗るので、その後に置く(先に呼ぶと、断りの木が絞られたことを誰も言わない)
        let (treeArgs, inheritedNote) = inheritingSnapshotFilters(args)

        // **直前の ft_type / ft_batch の type が立てた出現待ちの印を、この executor の最初の解決へ渡す**
        // (executor は呼び出しごとに作るので印を持たない。上がる途中の木で解決した欄を撃つと、上がってきたキーボードの上の別のボタンに当たる。
        // 1手目が ref なら verifiedRef が上で消費済みで、ここには残らない)
        if let pending = pendingTypeKeyboardChecks[Self.sessionKey(args)] {
            executor.carryPendingTypeKeyboardCheck(keyboardBefore: pending.before?.keyboardFrame,
                                                   typedNewline: pending.typedNewline)
            pendingTypeKeyboardChecks[Self.sessionKey(args)] = nil
        }
        executor.keyboardKnownAbsent = sessions[Self.sessionKey(args)]?.keyboardKnownAbsent ?? false

        // **iOS: 通知センター・スイッチャー等が覆っているなら、撃つ前に1回だけ言う**(覆いの下では木が操作の前と同じまま・
        // セレクタが解決して tap が ok を返すが、座標は覆いに当たる)。触る手があるバッチだけ・警告のみ(断らない)・バッチ1回の照会
        if !isAndroid, plans.contains(where: { TouchAction.interactsByTouch($0.step.action ?? "") }),
           case .value(let surface?) = await ForegroundState.coveringProbe(batchDriver) {
            lines.append("⚠️ \(Self.coveringSurfaceName(surface)) is drawn over the app right now: the steps below were sent"
                + " while it was up, so a touch lands on that surface (and may only close it) — an ok line is not evidence"
                + " that the app reacted. Dismiss it first (swipe up from the bottom edge, or ft_navigate home), then send"
                + " the batch again.")
        }

        // **ok でも何も起きていないかもしれない手**(行番号)。結論を「passed」と言わない材料
        // (実測: オプションのシートが出てくる途中の tap が飲まれ、disabled の「完了」も ok で "All 4 step(s) passed")
        var suspectSteps: [Int] = []
        // 直前の tap の撃つ前の木。次の tap の撃つ前の木・最後の木と比べて「画面が変わらなかった」を言う
        // (飲まれたタップの診断と同じ署名 = ContentSignature.same。tap 以外の手を挟んだら比べない)。
        // line は lines の添字(launch: の行がある分だけ手の番号とずれる)、step は手の番号
        var pendingTap: (line: Int, step: Int, before: [ElementInfo])?
        var unchangedTaps: [(line: Int, step: Int)] = []
        // 指で触った手(ok)と、そのうち次の読みで画面が変わったのを見た手。**最後に前面を離れていたら、変化を見ていない触る手は
        // 別アプリへ届いたのかもしれない**(前面が移る途中の読みは「変わらなかった」の比較が成り立たず、手の行は警告なしの ok になる)
        var touchedSteps: [Int] = []
        var changeObservedSteps: Set<Int> = []
        func flagUnchangedTap(now: [ElementInfo]) {
            guard let pending = pendingTap else { return }
            pendingTap = nil
            if rpcTraceEnabled,
               let line = Self.unchangedDefinitionDisagreement(step: pending.step, before: pending.before, after: now) {
                SlowCallWatchdog.traceUnchangedDefinitions(line)
            }
            guard ContentSignature.same(pending.before, now) else {
                changeObservedSteps.insert(pending.step)
                return
            }
            unchangedTaps.append((pending.line, pending.step))
        }
        func unobservedTouches() -> [Int] { touchedSteps.filter { !changeObservedSteps.contains($0) } }
        // 言うのは最後の木を見てから: **木が空同然の画面では「変化なし」が常に真**(batchUnchangedNote と同じ但し書きの閾値)
        // なので、そのときは手ごとに名指さない
        func applyUnchangedTaps(final: SnapshotResponse) {
            guard Self.unrepresentedScreenFraction(final) < Self.unrepresentedScreenCaveatThreshold else { return }
            for tap in unchangedTaps {
                lines[tap.line] += Self.batchUnchangedTapWarning(isAndroid: isAndroid)
                if !suspectSteps.contains(tap.step) { suspectSteps.append(tap.step) }
            }
        }
        // 最後の木が起動したアプリのものでなければ(落ちて下のアプリが出た・別アプリへ移った)、「通った」「変化なし」とは言わない。
        // 「前と同じ木」は落ちた後に現れた別アプリを起動前の木と比べた結果にすぎない(snapshotBody が同じ注記で名指す)
        // iOS の XCUITest はセッションのアプリの木(落ちた後は空・別アプリへ移った後は古い木)を返し続けるので sessionBundleID は
        // 食い違わない —— 前面かどうかは /appstate(backgroundedSessionNote)で聞く
        func appLeftFront(_ tree: SnapshotResponse) async -> Bool {
            let launched = launchedBundleIDs[Self.sessionKey(args)]
            if !Self.switchedAppNote(
                launched: launched, snapshot: tree,
                processEvidence: await androidProcessEvidenceForSwitch(
                    launched: launched, snapshot: tree, driver: batchDriver, args: args),
                stoppedByTool: toolStoppedBundleIDs[Self.sessionKey(args)],
                keyguardShowing: await keyguardFact(for: tree, driver: batchDriver, args: args)).isEmpty { return true }
            return !(await Self.backgroundedSessionNote(tree, driver: batchDriver)).isEmpty
        }
        for (index, plan) in plans.enumerated() {
            if Self.isBatchDeclaration(plan.step) {
                let isSystemAlert = plan.step.action == "iosAlertHandler"
                if index >= registeredDeclarations { try Self.registerDeclaration(plan.step, on: executor) }
                recordDeclaration(at: index)
                lines.append("\(index + 1). \(plan.summary) — declared " + (isSystemAlert
                    ? "(a later step of this call presses that button if this system alert is in front; up to"
                        + " \(plan.step.maxSwipes ?? SystemAlertRule.defaultTimes) alert(s); not carried over to the next call)"
                        + (executor.fallbackDriver == nil ? " (warning: system alerts cannot be read on this connection, so nothing"
                            + " will be pressed)" : "")
                    : "(a later step of this call closes it"
                    + " if it is showing before that step acts, or after the last step before the screen is read;"
                    + " not carried over to the next call)"))
                continue
            }
            // 手ごとに段を区切る(mcp-rpc.log の phases)。区切らないと、1手目の照合や alertButton が最後に付けた段の名前が
            // 残りの手の時間まで抱え込み、内訳が別の段の遅さに見える
            SlowCallWatchdog.mark("step \(index + 1)" + (plan.step.action.map { " \($0)" } ?? ""))
            let start = clock.now
            let treeBeforeStep = lastSnapshots[Self.sessionKey(args)]
            // キーボードの中の座標の手は撃つが警告する(断らない = キーを押す意図もありうる。撃つ前の木で見る)。
            // **画面の外の判定より先に呼ぶ**: 前の手がある回はここで読み直した木の大きさで判定する(前の手で画面の向きが変わりうる)
            let keyboardCoordinateWarning = await batchKeyboardCoordinateWarning(
                plan.step, driver: batchDriver, args: args, actedEarlierInBatch: index > 0 || args["launch"] != nil)
            // 画面の外の座標は撃たずに断る(ft_tap / ft_double_tap の座標形と同じ判定 `offscreenCoordinateError`)。
            // 画面外の座標が木に残る別画面の要素に当たると、緑のまま別の物を押す
            // swipePointToPoint は始点と終点の両方(ft_drag と同じ。終点が外のドラッグも前面のアプリを追い出す)
            if Self.hasCoordinateTarget(plan.step),
               let offscreen = Self.offscreenBatchCoordinateError(
                   plan.step, screen: await coordinateScreen(batchDriver, args: args),
                   bridge: bridges[Self.sessionKey(args)]) {
                lines.append("\(index + 1). \(plan.summary) — FAILED: \(offscreen.message)")
                throw MCPError(lines.joined(separator: "\n")
                    + "\n\nStopped at step \(index + 1) of \(plans.count) — later steps were not run.")
            }
            // 座標の手は前面のアプリも撃つ前に確かめて警告する(ft_tap の座標形と同じ `coordinateFrontAppWarning`。断らない)
            let frontAppWarning = Self.hasCoordinateTarget(plan.step)
                ? await coordinateFrontAppWarning(batchDriver, args: args) : ""
            // ref なしの type / clearInput / pressEnter は焦点の欄へ撃つ。別のアプリが前面なら撃つ前に断る(ft_type / ft_clear_input と同じ門)
            if let refusal = await refusalForRefLessBatchStep(plan.step, driver: batchDriver, args: args) {
                lines.append("\(index + 1). \(plan.summary) — REFUSED, nothing was sent: \(refusal)")
                throw MCPError(lines.joined(separator: "\n")
                    + "\n\nStopped at step \(index + 1) of \(plans.count) — later steps were not run.")
            }
            if let mistake = Self.typeTextLooksLikeSelector(plan.step, tree: treeBeforeStep?.elements) {
                throw MCPError(lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
                    + "\(index + 1). \(plan.summary) — REFUSED, nothing was sent: \(mistake)")
            }
            let nextStep = plans[(index + 1)...].first { !Self.isBatchDeclaration($0.step) }?.step
            executor.nextStepSetsPicker = nextStep?.action == "setPickerValue"
            // type の直後の pressEnter は ft_type の pressEnter と同じ扱い(前の中身が残り焦点が離れた回に、Enter を別の欄へ送らない)
            let returnFollows = plan.step.action == "type" && nextStep?.action == "pressEnter"
            // select の待ちは DSL と同じ既定(省略時は defaultTimeout)。下書きには書かれた行のまま(plan.step)を残す
            var performed = plan.step
            if performed.action == "select", performed.timeout == nil {
                performed.timeout = executionDefaults(args).tunables.defaultTimeout
            }
            if performed.action == "rotateTo" { forgetScreenSize(args: args) }
            let outcome = await TypeClearFirstScope.$returnFollows.withValue(returnFollows) { await executor.execute(performed) }
            Self.splitReverseSweepPhase("step \(index + 1)", outcome)
            noteAnsweredAlerts()
            let pressedSystemAlert = systemAlertPressed.withLock { pressed in
                defer { pressed = false }
                return pressed
            }
            if pressedSystemAlert || (!isAndroid && executor.actsOnFallbackTreeThisStep && outcome.status.isSuccess) { expectMoreSystemAlerts(args: args) }
            sessions[Self.sessionKey(args), default: DeviceSession()].declaredEdgeDeparture = executor.declaredEdgeDeparture
            sessions[Self.sessionKey(args), default: DeviceSession()].keyboardKnownAbsent = executor.keyboardKnownAbsent
            let ms = Int((clock.now - start) / .milliseconds(1))
            // **実行した手はそのまま記録する**(利用者が書いた式のまま — 解決後の要素ではない。
            // scrollTo の記録と同じ理由)。ただし ref だった1手目は上で既にセレクタへ差し替え済み
            // なので、記録されるのも解決後のセレクタを持つ step(ref は下書きに書けない)。
            // 失敗した手も記録する: draft には失敗が残っていたほうが「何を試して止まったか」が
            // 追える(失敗の印 `failure` を付けて記録 = 下書きでは TODO)
            // **キーボードが出ておらず何も送らなかった hideKeyboard は記録しない**(ft_hide_keyboard と同じ答え・同じ下書き)
            let sentNothing = plan.step.action == "hideKeyboard" && executor.hideKeyboardFoundNoKeyboard
            // **掴めなかった select は失敗でない**(DSL の select は空の要素を返して先へ進む)。下書きにも TODO にしない
            let selectedNothing = Self.isEmptySelect(plan.step, outcome)
            let succeeded = outcome.status.isSuccess || selectedNothing
            if !sentNothing {
                // 座標の手は ft_tap の座標形と同じ注意書きを下書きへ残す
                var recorded = plan.step
                if ["tap", "doubleTap"].contains(recorded.action ?? ""), recorded.locator == nil,
                   recorded.x != nil, recorded.y != nil, recorded.note == nil {
                    recorded.note = DraftNotes.coordinates
                }
                // コメント用の名前は実行で解決した要素から(ft_tap 等の1手ずつの記録と同じ。無いと #id の行のコメントがセレクタの言い直しになる)
                if recorded.locator != nil { recorded.targetName = Self.draftTargetName(outcome.resolvedElement) }
                var entry = InteractionLog.Entry(step: recorded, unresolved: nil, summary: plan.summary)
                if index == firstActing { entry.retargeted = firstStepRetargeted }
                if !succeeded {
                    entry.failure = Self.failureReason(outcome).split(whereSeparator: \.isNewline).first.map(String.init) ?? "failed"
                }
                recordAction(entry, args: args)
                if !succeeded {
                    noteClosedDeclarations(executor.goneInterruptionKeys.union(index == firstActing ? closedBeforeFirstStep : []))
                }
            }
            // 記録(`recordAction`)が捨てた後に書き戻す = この手が立てた印を残す
            sessions[Self.sessionKey(args), default: DeviceSession()].typedOverLeftover = executor.typedOverLeftover.value
            let refNote = index == firstActing ? (refResolutionNote ?? "") : ""
            guard succeeded else {
                let reason = Self.failureReason(outcome)
                var coveredNote = ""
                if let thrown = outcome.thrownDriverError { coveredNote = await coveredDriverErrorHint(thrown, args: args) }
                lines.append("\(index + 1). \(plan.summary) — FAILED (\(ms)ms\(Self.batchSweepTimeNote(totalMs: ms, outcome.reverseSweep))): \(Self.batchAlertAdvice(Self.batchWritableAdvice(reason), thrown: coveredNote.isEmpty ? outcome.thrownDriverError : nil))"
                    + takeClosedAlertsNote()
                    + (outcome.driverFallback.map { " (\($0))" } ?? "")
                    + Self.settleWaitNote(outcome.trace)
                    + Self.undeliveredRetryNote(executor.undeliveredRetryThisStep, delivered: false) + refNote
                    + Self.batchDeliveryUnknownNote(failureKind: outcome.failureKind, thrown: outcome.thrownDriverError)
                    + coveredNote)
                // **止まった位置と、そこで見えている画面を一緒に返す**(scrollTo の failure と
                // 同じ形: throw で isError にする — 呼び手が要求した手が最後まで実行されなかった
                // という点で、要素へ届かなかった scrollTo と同種の失敗)
                let stoppedNote = "\n\nStopped at step \(index + 1) of \(plans.count) — later steps were not run.\n\n"
                // **撮れなくても手ごとの結果は返す** —— 撃った手でアプリが落ちると、ランナーは以後の読み取りを
                // 422 で断る。ここで投げ直すと lines が届かず、何手目で何が起きたかが 422 の一文に置き換わる
                // **ドライバが手に答えなかった(時限切れ)なら、読み直さない**: 読みも同じ時限切れを払い、
                // 1手の失敗が手の分の何倍も返らなくなる(固まったランナーで 3 回分 = 162 秒)
                if case .bridgeUnreachable? = outcome.thrownDriverError {
                    throw MCPError(lines.joined(separator: "\n") + stoppedNote
                        + "No snapshot was taken after the failure: the driver did not answer this step, so another read"
                        + " would wait for its own timeout. Take an ft_snapshot once the driver answers again.")
                }
                let stopped: SnapshotResponse
                SlowCallWatchdog.mark("step \(index + 1) reading the screen after the failure")
                do {
                    stopped = try await freshSnapshot(batchDriver, args: args)
                } catch {
                    throw MCPError(lines.joined(separator: "\n") + stoppedNote
                        + "Could not take a snapshot after the failure: "
                        + ((error as? LocalizedError)?.errorDescription ?? "\(error)")
                        + (await coveredDriverErrorHint(error, args: args)))
                }
                recordSnapshot(stopped, batchDriver is AndroidDriver ? "android" : "ios", args)
                // **アプリが居ない・前面を離れた画面では「waitSeconds: を足せ」の対処文を外す**(待ちの長さは原因でなく、従えない。
                // 事実は下の木の注記が言う。Android で手の途中にアプリが落ちた回に出ていた)
                if !lines.isEmpty, await appLeftFront(stopped) {
                    lines[lines.count - 1] = Self.droppingDefaultWaitHint(lines[lines.count - 1])
                }
                throw MCPError(lines.joined(separator: "\n") + stoppedNote
                    + inheritedNote + (await snapshotBody(stopped, driver: batchDriver, args: treeArgs, foldsSelectorTables: true)))
            }
            // type の後のキーボードの出現待ちは次の ref 操作の撮り直しで払う(ft_type と同じ印。
            // 立てないと、バッチ直後の ft_hide_keyboard が出現前の木を読んで「出ていない」と答える)。type 以外の手は印を捨てる
            if plan.step.action == "type" {
                pendingTypeKeyboardChecks[Self.sessionKey(args)] = PendingTypeKeyboardCheck(
                    before: treeBeforeStep, typedNewline: plan.step.text?.hasSuffix("\n") == true)
            } else {
                pendingTypeKeyboardChecks[Self.sessionKey(args)] = nil
            }
            var okLine = "\(index + 1). \(plan.summary) — \(selectedNothing ? "not found (empty element, as select returns)" : "ok") (\(ms)ms\(Self.batchSweepTimeNote(totalMs: ms, outcome.reverseSweep)))" + takeClosedAlertsNote()
            if case .passedViaFallback(let locator) = outcome.status {
                okLine += " (matched via the fallback \(locator.summary))"
            }
            if let fallback = outcome.driverFallback { okLine += " (\(fallback))" }
            // **曖昧なセレクタは1件目を撃ったと言う**(警告なしだと、別の同名の要素を撃っても ok にしか見えない)
            // 同名なので名前だけでは区別できない —— どれを撃ったかは位置で言う(実測: 「先頭」がどれか読めなかった)
            if let count = outcome.ambiguousMatchCount {
                if outcome.ambiguousMatchReplaced {
                    // 先頭が覆われて別の候補を撃った回: 何を撃ったかは driverFallback の文が言う(ここは件数と対処だけ)
                    okLine += " (warning: the selector matched \(count) elements; narrow it with #id, a type, or [n])"
                } else {
                    let used = outcome.resolvedElement.map { element in
                        " (\(RefGuard.describe(element)) at \(Int(saturating: element.frame.x)),\(Int(saturating: element.frame.y))"
                            + " \(Int(saturating: element.frame.width))x\(Int(saturating: element.frame.height)))"
                    } ?? ""
                    okLine += " (warning: the selector matched \(count) elements — the first one was used\(used);"
                        + " narrow it with #id, a type, or [n])"
                }
            }
            if sentNothing { okLine += " (the keyboard was not shown; nothing was sent)" }
            if let pressed = Self.pressedPointNote(outcome.trace) { okLine += pressed }
            okLine += Self.settleWaitNote(outcome.trace) + Self.undeliveredRetryNote(executor.undeliveredRetryThisStep, delivered: true)
            // ft_double_tap と同じ但し書き(Compose は XCUITest ブリッジでダブルタップを受けない)。届かない確定した形は結論も passed にしない
            if plan.step.action == "doubleTap" {
                let hint = iosModeHint("Compose Multiplatform", frameworkKey: .compose, "double tap", args: args)
                if !hint.isEmpty {
                    okLine += " (warning:" + hint.replacingOccurrences(of: "\n", with: " ") + ")"
                    if hint.contains("apps do not receive"), !suspectSteps.contains(index + 1) { suspectSteps.append(index + 1) }
                }
            }
            okLine += keyboardCoordinateWarning + frontAppWarning + refNote
            lines.append(okLine)
            // 無効な要素への touch は撃った上で ok(DSL と同じ = 失敗にはしない)。結論で名指す
            if TouchAction.interactsByTouch(plan.step.action ?? "") { touchedSteps.append(index + 1) }
            if TouchAction.interactsByTouch(plan.step.action ?? ""), outcome.resolvedElement?.enabled == false {
                suspectSteps.append(index + 1)
            }
            // **比べるのは tap の手だけ**。select / waitForSettle のような掴むだけの手は executor が直前の tap の記録を残すので、
            // その手で比べると tap の前の木どうしを比べて「変わらなかった」と誤って言う(実測: tap → waitForSettle で毎回)。
            // 掴むだけの手は持ち越しも消さない(次の tap が比べる)。それ以外の手は記録が消えるので比べない
            if plan.step.action == "tap", let before = executor.lastTapTreeBefore {
                flagUnchangedTap(now: before)
                pendingTap = (lines.count - 1, index + 1, before)
            } else if executor.lastTapTreeBefore == nil {
                pendingTap = nil
            }
            // **アプリのプロセスが消えたと確定したら、続く手を撃たない**。前面の変化では止めない
            // (権限ダイアログ・別アプリへの遷移の batch は正しい)。判定できない(nil)・iOS 以外は止めない。
            // **聞くのは次に撃つ手がセレクタを持たないときだけ**(`batchProcessCheckNeeded`)。包み(SessionRecoveryDriver = `AppProcessAnswering`)は iOS の
            // 答えで、前面のアプリ名は答えない(`DriverAnswers.iosXCUITest`)ので前面で省けない。`simctl spawn … launchctl list`
            // は1回約 0.45 秒。速い読みに替えない(`SimulatorAppProcess.isRunning` の doc)。アプリを止める手は batch に無い
            // (`batchAppCommandAlternatives` が断る)
            if Self.batchProcessCheckNeeded(beforeRemaining: plans[(index + 1)...].map(\.step)),
               let bundleID = launchedBundleIDs[Self.sessionKey(args)],
               let recovery = batchDriver as? AppProcessAnswering,
               await SlowCallWatchdog.marking("step \(index + 1) checking the app process", {
                   await recovery.appProcessRunning(bundleID: bundleID)
               }) == false {
                let stoppedNote = Self.batchAppProcessGoneNote(
                    bundleID: bundleID, stoppedAfter: index + 1, total: plans.count)
                if let stopped = try? await freshSnapshot(batchDriver, args: args) {
                    recordSnapshot(stopped, batchDriver is AndroidDriver ? "android" : "ios", args)
                    throw MCPError(lines.joined(separator: "\n") + stoppedNote
                        + inheritedNote + (await snapshotBody(stopped, driver: batchDriver, args: treeArgs, foldsSelectorTables: true)))
                }
                throw MCPError(lines.joined(separator: "\n") + stoppedNote
                    + "No snapshot was taken: the app is not running. Take an ft_snapshot after relaunching it.")
            }
        }
        SlowCallWatchdog.mark("reading the screen after the last step")
        // 最後の手が tap なら、その撃つ前の木。最後の手の後に出たアラートはその手の結果でありうる(吸われたとは言えない)
        let treeBeforeLastTap = pendingTap.flatMap { $0.step == plans.count ? $0.before : nil }
        // 全手を撃った後の読みが失敗した(落ちた・前面を離れた)。手の一覧は捨てない —— 捨てると撃ち直しを誘う(届いた手の二重実行)
        // **投げられた case は抱える**(MCPError / text に畳むと、接続断の案内と記憶の破棄が出ない。executorFailure と同じ形)
        func unreadableAfterBatch(_ error: Error) -> Error {
            MCPAnnotatedError(underlying: error, suffix: "", fullMessage: Self.unreadableAfterBatchMessage(
                stepLines: lines, stepCount: plans.count, error: error, unobservedTouches: unobservedTouches()))
        }
        // 最後の手の後に出た宣言済みのダイアログも閉じる(手の前にしか見ないと、最後の手が出したものが残って往復が1つ増える)。
        // true = 押した(呼び手が読み直す)。押しても残る・届いたか分からない・押せない相手は繰り返さない(DR-136)
        var closingAfterLastStepEnded = false
        func closeDeclaredAfterLastStep(shownIn tree: SnapshotResponse) async -> Bool {
            guard !closingAfterLastStepEnded, executor.canCloseDeclaredInterruption(in: tree) else { return false }
            SlowCallWatchdog.mark("closing a declared dialog after the last step")
            do {
                try await executor.closeDeclaredInterruptionsBeforeResolving { message in closedAlerts.withLock { $0.append(message) } }
            } catch {
                closingAfterLastStepEnded = true
                if closedAlerts.withLock({ $0.isEmpty }) {
                    lines.append("after the last step: could not close the declared dialog (\(error.localizedDescription))")
                }
            }
            // 押さずに断られた回(出てくる途中で動いた等)も数えるが、上限までは次の読みで閉じ直す(届いていないと確定している)
            closingsAfterLastStep += 1
            noteClosedDeclarations(executor.goneInterruptionKeys)
            if closingsAfterLastStep >= Self.closingsAfterLastStepLimit { closingAfterLastStepEnded = true }
            let closed = takeClosedAlertsNote()
            guard !closed.isEmpty else { return false }
            sessionActionCounts[Self.sessionKey(args), default: 0] += 1
            // ダイアログが出た = 最後の tap は画面を変えている。閉じた後の木は tap の前と同じことがあるので比べない
            if let tapped = pendingTap { changeObservedSteps.insert(tapped.step) }
            pendingTap = nil
            lines.append("after the last step:\(closed)")
            return true
        }
        var closingsAfterLastStep = 0
        // **waitFor は「変化なし」の撮り直しの代わり**(snapshotAfter と同じ = 待つ理由が同じなので両方は二重に待つだけ)
        if let waitFor = args["waitFor"] as? String {
            let seconds = try Self.doubleArgument(args, "waitSeconds") ?? Self.defaultWaitSeconds
            let first: SnapshotResponse
            let waited: WaitForOutcome
            do {
                // 最後の手が type なら、キーボードが上がりきるのを払ってから読む(返す木にキーボードが無いと、
                // 直後の座標の手・ref の手が「キーボードは無い」前提で撃たれる)
                var read = try await consumePendingTypeKeyboardCheck(
                    try await freshSnapshot(batchDriver, args: args), driver: batchDriver, args: args)
                // 待つ相手がもう出ているなら、ダイアログを閉じて画面を動かさない
                if !Self.matches(waitFor, in: read), await closeDeclaredAfterLastStep(shownIn: read) {
                    read = try await freshSnapshot(batchDriver, args: args)
                }
                first = read
                waited = try await Self.waitFor(waitFor, driver: batchDriver, before: beforeBatch, first: first, seconds: seconds,
                                                elementLimit: try pollElementLimit(args), beforeLastStep: treeBeforeLastTap,
                                                closingDeclared: closeDeclaredAfterLastStep)
            } catch { throw unreadableAfterBatch(error) }
            let final = waited.refetched ? adoptSnapshot(waited.snapshot, args: args) : waited.snapshot
            recordSnapshot(final, batchDriver is AndroidDriver ? "android" : "ios", args)
            flagUnchangedTap(now: final.elements)
            applyUnchangedTaps(final: final)
            let waitFlatNote = await flatScreenNoteIfNothingChanged(
                driver: batchDriver, beforeBatch: beforeBatch, final: final, tapsUnchanged: !unchangedTaps.isEmpty,
            launchedInBatch: args["launch"] != nil)
            let framelessMiss = Self.framelessMiss(waitFor, in: final, found: waited.found, alertStopAfter: waited.alertStopAfter)
            let explainMiss = waited.found || framelessMiss ? false : firstTime("waitMissExplained")
            let waitNote = waited.found
                ? Self.waitForAppearedNote(waitFor, in: final,
                                           collapsingBulk: treeArgs["expandBulk"] as? Bool != true)
                    // ft_batch は waitForChange を持たない
                    + Self.waitMatchedBeforeNote(waitFor, before: beforeBatch, now: final, canWaitForChange: false)
                : Self.waitMissHeadline(waitFor, in: final, seconds: seconds, quietStopAfter: waited.quietStopAfter,
                                        alertStopAfter: waited.alertStopAfter,
                                        framelessStopAfter: waited.framelessStopAfter, placeholderStopAfter: waited.placeholderStopAfter, before: beforeBatch, explain: explainMiss)
                    // alert は batchAlertAppearedNote が先に言う(重ねない)
                    + (Self.batchAlertAppearedNote(beforeBatch: beforeBatch, final: final, beforeLastStep: treeBeforeLastTap).isEmpty
                       ? Self.appearedPromptNote(before: beforeBatch, now: final) : "")
                    + " — this is the screen as it is now"
                    + Self.truncationHint(final)
                    + (framelessMiss ? "" : Self.notationHint(waitFor, in: final) + Self.similarLabelsHint(waitFor, in: final)) + "\n"
            return text(lines.joined(separator: "\n") + Self.batchVerdict(stepCount: plans.count, suspects: suspectSteps,
                                                                       appLeftFront: await appLeftFront(final),
                                                                       unobservedTouches: unobservedTouches())
                + Self.batchAlertAppearedNote(beforeBatch: beforeBatch, final: final, beforeLastStep: treeBeforeLastTap)
                + waitNote + waitFlatNote + inheritedNote + (await snapshotBody(final, driver: batchDriver, args: treeArgs, foldsSelectorTables: true)))
        }
        var unchangedNote: String
        var final: SnapshotResponse
        do {
            (unchangedNote, final) = try await Self.batchUnchangedNote(
                beforeBatch: beforeBatch,
                final: try await consumePendingTypeKeyboardCheck(
                    try await freshSnapshot(batchDriver, args: args), driver: batchDriver, args: args),
                stepCount: plans.count, bridge: bridges[Self.sessionKey(args)],
                probeSystemAlert: {
                    // 「居ない」と言い切る前に、遅れて出るアラート(tap が権限を求める典型)を settle-lite と同じ間隔で1回だけ読み直す
                    let first = await batchDriver.systemAlert().value
                    guard first?.present == false else { return first }
                    try? await Task.sleep(nanoseconds: UInt64(max(0, self.settleWaitSeconds) * 1_000_000_000))
                    return await batchDriver.systemAlert().value ?? first
                },
                readSheet: { app in
                    guard case .measured(let top) = app.safeAreaTop,
                          let tree = await batchDriver.systemUITree().value else { return nil }
                    return SystemUIGate.springBoardSheet(in: tree, statusBandBottom: top)
                }) {
                SlowCallWatchdog.mark("re-reading: the tree looked unchanged after the steps")
                return try await self.rereadAfterGrace(batchDriver, args: args)
            }
            // 最後の手でキーボードが出た回は、画面がキーボードぶん詰め直すのを待つ(snapshotAfter と同じ判定)。
            // 無変化の読み直しの後でも見る(読み直した木がキーボードの出始めのことがある)
            if let beforeBatch,
               let settled = try await rereadWhileLayoutFollowsKeyboard(before: beforeBatch, first: final,
                                                                        driver: batchDriver, args: args) {
                (unchangedNote, final) = (unchangedNote + settled.note, settled.snapshot)
            }
            // 中身を横へ送る手順を含む回は前のページの残りを見ない(ページャ・カルーセルの送りの後の木は同じ形 = 区別できない)
            let lingerBaseline = Self.lingerBaseline(steps: plans.map(\.step), beforeLastTap: treeBeforeLastTap, beforeBatch: beforeBatch)
            (unchangedNote, final) = try await Self.batchFinalSettle(unchangedNote: unchangedNote, baseline: lingerBaseline, final: final) {
                SlowCallWatchdog.mark("re-reading: the tree was empty after the steps")
                return try await self.rereadAfterGrace(batchDriver, args: args)
            }
            if await closeDeclaredAfterLastStep(shownIn: final) {
                unchangedNote = ""
                final = try await freshSnapshot(batchDriver, args: args)
            }
        } catch { throw unreadableAfterBatch(error) }
        SlowCallWatchdog.mark("composing the tree and notes")
        recordSnapshot(final, batchDriver is AndroidDriver ? "android" : "ios", args)
        flagUnchangedTap(now: final.elements)
        applyUnchangedTaps(final: final)
        // **全面黒の注記は「どの手でも」画面が変わらなかったときに出す**(tap の無変化だけでなく、全手成功なのに木がバッチ前と同じ)
        let displayOffNote = await flatScreenNoteIfNothingChanged(
            driver: batchDriver, beforeBatch: beforeBatch, final: final, tapsUnchanged: !unchangedTaps.isEmpty,
            launchedInBatch: args["launch"] != nil)
        let leftFront = await appLeftFront(final)
        return text(lines.joined(separator: "\n") + Self.batchVerdict(stepCount: plans.count, suspects: suspectSteps,
                                                                   appLeftFront: leftFront,
                                                                   unobservedTouches: unobservedTouches())
            + Self.batchAlertAppearedNote(beforeBatch: beforeBatch, final: final, beforeLastStep: treeBeforeLastTap)
            + (leftFront ? "" : unchangedNote) + displayOffNote + inheritedNote + (await snapshotBody(final, driver: batchDriver, args: treeArgs, foldsSelectorTables: true)))
    }

    /// 最後の手の後の読みで、宣言したダイアログを閉じに行く回数の上限(1回で続けて出る分まで閉じる)。閉じるたびに出直す画面で
    /// 呼び出しが終わらなくなるのを防ぐ安全網。尽きたら閉じずにその画面を返す
    static let closingsAfterLastStepLimit = 3

    /// ft_batch の全面黒の注記の出口(全手が成功した後の1箇所)。出す条件は tap の無変化(`tapsUnchanged`)か、
    /// 木がバッチ前と同じ(`looksUnchanged`)。**絵を撮るのは条件を満たすときだけ**(`displayOffNoteAfterUnchangedAction`)。
    /// 失敗で止まった手の後は呼ばない(止まった理由が先に出る)
    /// `launchedInBatch`: launch: が起点の木を捨てる(`beforeBatch` が nil)ので「変わらなかった」を言えない。tap 以外の手でも
    /// 全面黒を拾えるよう、起動した回は無変化の条件なしで絵を1枚見る(警告だけ・一色の起動画面もありうる)
    func flatScreenNoteIfNothingChanged(driver: AppDriver, beforeBatch: SnapshotResponse?, final: SnapshotResponse,
                                        tapsUnchanged: Bool, launchedInBatch: Bool) async -> String {
        let treeUnchanged = beforeBatch.map { Self.looksUnchanged($0, final) } ?? false
        guard tapsUnchanged || treeUnchanged || launchedInBatch else { return "" }
        return await displayOffNoteAfterUnchangedAction(driver: driver, elementCount: final.elements.count) ?? ""
    }

    /// セレクタを書かず本文だけの `type` の本文が、直近の木にある id そのもの(`#field_x`)のとき、本文の書き忘れの疑いを返す。
    /// 木に無い `#語` は本物の本文(ハッシュタグ)かもしれないので撃つ。木が古ければ見逃すだけ(誤って断らない側)
    static func typeTextLooksLikeSelector(_ step: FlowStep, tree: [ElementInfo]?) -> String? {
        guard step.action == "type", step.locator == nil, let text = step.text, text.hasPrefix("#"),
              !text.contains(where: \.isWhitespace), let tree,
              tree.contains(where: { $0.identifier == String(text.dropFirst()) }) else { return nil }
        return "the only argument \"\(text)\" is an element id on the current screen — was the text left out?"
            + " type(\"\(text)\", \"…\") takes the selector first. To type this exact text into the focused field,"
            + " use ft_type with text instead."
    }

    /// プロセスの消失で止めたときの応答。残りの手を撃たなかった事実を言う(撃ち直しを誘わない: 止めた手までは届いている)
    static func batchAppProcessGoneNote(bundleID: String, stoppedAfter: Int, total: Int) -> String {
        "\n\nStopped after step \(stoppedAfter) of \(total): the app process (\(bundleID)) is no longer running,"
            + " so the remaining \(total - stoppedAfter) step(s) were NOT sent. Steps 1–\(stoppedAfter) were delivered;"
            + " relaunch the app (ft_launch) before sending the rest.\n\n"
    }

    /// 失敗の行から `StepExecutor.defaultWaitHint` の対処文(「waitSeconds: を足せ」)を外す。無ければそのまま
    static func droppingDefaultWaitHint(_ line: String) -> String {
        let opening = "\nWithout waitSeconds: this command looks for the element"
        let closing = "the element list below shows what is on the screen"   // defaultWaitHint の文の終わり(片方だけ変えない)
        guard let start = line.range(of: opening), let end = line.range(of: closing, range: start.upperBound..<line.endIndex)
        else { return line }
        return line.replacingCharacters(in: start.lowerBound..<end.upperBound, with: "")
    }

    /// ok の手の後で画面(木の内容)が1つも変わっていなかった tap の行に添える。iOS の木はアプリの外(システムのアラート)を
    /// 持たないので、そちらの可能性も言う(`StepExecutor.outOfAppCaveat` と同じ理由)
    static func batchUnchangedTapWarning(isAndroid: Bool) -> String {
        " (warning: the screen did not change after this tap — it may have been swallowed, e.g. it landed while a"
            + " sheet or transition was still animating in"
            + (isAndroid ? "" : ", or it raised a system alert, which is drawn outside the app's tree"
                // iOS の /appstate は別アプリの起動後 1〜2 秒は前面と答え続けるので、前面の移動は終わりの確認では拾えないことがある
                + ", or another app had already come to the front (the app's tree keeps its last state then — check ft_status and a screenshot)")
            + ")"
    }

    /// ft_batch はブロック(`withScroll*(scrollFrame:) { }`)を書けない。DSL の探索失敗の「withScroll* で包め」は、
    /// バッチで書ける `scrollTo … scrollFrame: … direction:`(その後に tap)へ言い換える
    /// 権限の答え方は、いま出ているアラートを押せる `alertButton` に替える。宣言が一致しなかった回の対処は括弧の無い形で書く
    static func batchWritableAdvice(_ original: String) -> String {
        let reason = original.replacingOccurrences(of: SystemUIGate.denyButtonAdvice, with: "with its deny button (alertButton)")
            .replacingOccurrences(of: SystemUIGate.registerMatchingAdvice, with: "In a new ft_batch call, declare iosAlertHandler with a"
                + " title and a button that match it, or press the button with alertButton.")
            .replacingOccurrences(of: SystemUIGate.unreadableButtonsAdvice, with: "Look at it with ft_screenshot before sending the rest.")
            .replacingOccurrences(of: SystemUIGate.rotateToPortraitCall, with: "rotateTo .portrait")
        guard let regex = try? NSRegularExpression(
            pattern: #"consider wrapping the step in withScroll(\w+)\(scrollFrame: ("[^"]*")\) \{ \}"#) else { return reason }
        let range = NSRange(reason.startIndex..., in: reason)
        guard let match = regex.firstMatch(in: reason, range: range),
              let full = Range(match.range, in: reason),
              let frame = Range(match.range(at: 2), in: reason) else { return reason }
        return reason.replacingCharacters(in: full, with: "putting a scrollTo '<target>' scrollFrame: \(reason[frame])"
            + " direction: <the direction you gave scroll:> step before it (ft_batch cannot write withScroll* blocks)")
    }

    /// **ドライバへ届かなかった失敗の手は「届いたか分からない」**。`driverUnreachable` は接続拒否(撃つ前に断られた = 届いていない)と
    /// 応答の途中の切断・時限切れ(端末で実行済みのことがある。実測: ランナーを処理中に落とすと FAILED の tap が +1 になっていた)を
    /// 区別せずに運ぶ(`StepFailureKind` は事実の経路だけ)ので、ここでは拒否の場合を除いて撃ち直しを勧めない側に倒す。
    /// 拒否だったかは直前の失敗の文が言う(文言の一致では決めない)。ft_batch は撃ち直しを勧めない
    /// `thrown` が分かれば case で決める(撃つ前に断られた手には言わない・ブリッジ以外の理由で不明な手にも言う)
    static func batchDeliveryUnknownNote(failureKind: StepFailureKind?, thrown: DriverError?) -> String {
        if thrown?.deliveryIsUnknown == true {
            // 投げられた case が「届いたか不明」と決めている: 「拒否なら送っていない」の留保は付けない
            // (本文の「nothing is listening」と語が重なり、届いた手を未送信と読ませた)
            return "\n   (the connection to the driver failed during this step, and whether it was delivered is unknown —"
                + " it may already have been performed. Check the screen before repeating it; do not simply run the step again)"
        }
        // 投げられた case があるならそれが決めている(上で言わなかった手は未送信か応答あり)
        guard thrown == nil, failureKind == .driverUnreachable else { return "" }
        return "\n   (the connection to the driver failed during this step: unless the error above says the connection was"
            + " refused — nothing listening, so the step was never sent — this step may already have been performed."
            + " Check the screen before repeating it; do not simply run the step again)"
    }

    /// 全手を撃った後の読みが失敗した回の文。手の一覧は捨てない(捨てると撃ち直しを誘う = 届いた手の二重実行)
    static func unreadableAfterBatchMessage(stepLines: [String], stepCount: Int, error: Error,
                                            unobservedTouches: [Int]) -> String {
        stepLines.joined(separator: "\n") + "\n\nAll \(stepCount) step(s) were sent, but reading the screen afterwards failed: "
            + ((error as? LocalizedError)?.errorDescription ?? "\(error)")
            + " — the app may have crashed or left the front. Do not re-send the steps; check ft_status / ft_logs."
            + unobservedTouchesNote(unobservedTouches) + "\n"
    }

    /// 前面を離れた(または読めなかった)バッチの終わりに、**画面が変わったのを見ていない触る手**を名指す。
    /// ok の行は警告なしでも、前面が移る途中の読みでは変化の有無を比べられないので、別アプリへ届いた手が混じりうる
    /// (どの手かは言えない。事実は「変化を見ていない」だけ)。空なら何も足さない
    static func unobservedTouchesNote(_ steps: [Int]) -> String {
        guard !steps.isEmpty else { return "" }
        return " Touch step(s) \(steps.map(String.init).joined(separator: ", ")) show no change on the app's own screen before"
            + " this point, so they may have reached whatever was in front instead of the app."
    }

    /// 結論の行。ok でも何も起きていないかもしれない手(`suspects` = 手の番号)があれば「passed」と言わない
    static func batchVerdict(stepCount: Int, suspects: [Int], appLeftFront: Bool = false,
                             unobservedTouches: [Int]) -> String {
        if appLeftFront {
            return "\n\nAll \(stepCount) step(s) ran, but the app is no longer in front after the last step — it may have"
                + " crashed or moved to another app, possibly during an EARLIER step (then the steps after it acted on"
                + " whatever was in front instead; see the note on the screen below)."
                + unobservedTouchesNote(unobservedTouches) + "\n\n"
        }
        guard !suspects.isEmpty else { return "\n\nAll \(stepCount) step(s) passed.\n\n" }
        let numbers = suspects.sorted().map(String.init).joined(separator: ", ")
        return "\n\nAll \(stepCount) step(s) ran, but step(s) \(numbers) may have done nothing (see the warning on"
            + " each) — check the screen below before relying on this sequence."
            + " As scenario lines they would pass the same way unless an assertion follows.\n\n"
    }

    /// `irregularHandler 'X' dismiss: 'X'` の後の `tap 'X'` を撃つ前に断る。宣言は X が見えるたびに手の前で押すので、
    /// tap が探す頃には無い(実測: 権限ダイアログの拒否ボタンで約4秒待って止まった)。
    /// **検出と閉じるボタンが同じ宣言だけ**を見る: 題名で検出する宣言なら、同じ文字のアプリのボタンを押す手が正しくありうる。
    /// `times:` を書いた宣言は使い切った後に tap が当たりうるので見ない。
    /// **Android だけ**(呼び手が絞る): iOS のシステムアラートは宣言が閉じず、同じ `tap` が SpringBoard の木で押せる
    static func tapOnHandledButtonRefusal(_ steps: [FlowStep]) -> String? {
        for (index, step) in steps.enumerated() where step.action == "tap" {
            guard let locator = step.locator else { continue }
            let chain = [locator] + (step.fallbacks ?? [])
            for (declared, handler) in steps[..<index].enumerated() where handler.action == "irregularHandler" && handler.maxSwipes == nil {
                guard let parsed = try? interruptHandler(from: handler),
                      parsed.detectChain == chain, parsed.dismissChain == chain else { continue }
                // 宣言は対象を指定した手の前で閉じる(座標・対象なしの swipe 等の前では閉じない)。最後の手の後の読みでも閉じるが、
                // `waitFor` の相手がもう出ていれば閉じないので、後ろに手が無い tap は消すよう勧めない
                let nextStepCloses = steps[(index + 1)...].first { !isBatchDeclaration($0) }?.locator != nil
                return "step \(index + 1): irregularHandler in step \(declared + 1) presses \(step.locatorSummary) whenever it shows"
                    + " before a step acts, so nothing is normally left for this tap — "
                    + (nextStepCloses ? "drop the tap and keep the handler (the dialog may not appear), or " : "")
                    + "drop the handler and keep the tap\(nextStepCloses ? " (it is certain to appear)" : "") — nothing was sent"
            }
        }
        return nil
    }

    /// 宣言の手(`irregularHandler`)から実行器の割り込みハンドラを作る。DSL の `FTRuntime.addInterruptHandler`
    /// と同じ写像(セレクタ丸ごと = `||` の代替も渡す)
    static func interruptHandler(from step: FlowStep) throws -> StepExecutor.InterruptHandler {
        guard let detect = step.locator, let dismissText = step.text else {
            throw MCPError("irregularHandler step is missing its detect/dismiss selectors")
        }
        let dismiss = try parseSelectorArgument(dismissText, argument: "dismiss")
        return StepExecutor.InterruptHandler(detect: detect, dismiss: dismiss.primary,
                                             detectFallbacks: step.fallbacks ?? [],
                                             dismissFallbacks: dismiss.fallbacks,
                                             times: step.maxSwipes)
    }

    /// `steps` の最初に撃つ手より前に宣言された `iosAlertHandler`(`alertButton` で1枚押した後の前面が、続きの宣言が閉じるアラートかの判断に使う)。
    /// ref の門が、宣言の閉じるアラートで断らないためにも使う)。**閉じるのは最初に撃つ手の開始時**なので、撃つ手が無い・`rotateTo`
    /// (アラートの門を通らない)なら空。構文の誤りはここでは言わない(本体の検証が言う)
    static func leadingAlertRules(_ args: [String: Any]) -> [SystemAlertRule] {
        guard let steps = args["steps"] as? String else { return [] }
        let plans = flattenBatchLines(steps).map { try? planBatchStep($0, stepIndex: 0) }
        guard let first = plans.firstIndex(where: { !($0.map { isBatchDeclaration($0.step) } ?? false) }),
              let acting = plans[first], acting.step.action != "rotateTo" else { return [] }
        return plans[..<first].compactMap { $0 }.filter { $0.step.action == "iosAlertHandler" }
            .compactMap { try? systemAlertRule(from: $0.step) }
    }

    /// 宣言の手を実行器へ登録する
    static func registerDeclaration(_ step: FlowStep, on executor: StepExecutor) throws {
        if step.action == "iosAlertHandler" {
            executor.systemAlertWatchlist.register(try systemAlertRule(from: step))
        } else {
            executor.interruptHandlers.append(try interruptHandler(from: step))
        }
    }

    /// 前面のシステムアラートが宣言に当たるときだけ、ステップの入口と同じ門で閉じる。閉じられなかった理由はここで言わない
    /// (照合の門か手の入口が、今の画面を添えて言う)
    private func closeDeclaredSystemAlert(_ executor: StepExecutor, driver: AppDriver, command: String) async throws {
        guard !executor.systemAlertWatchlist.rules.isEmpty, case .value(let front) = await driver.systemAlert(), front.present,
              executor.systemAlertWatchlist.rules.contains(where: { SystemAlertDismissal.ruleApplies($0, to: front) }) else { return }
        _ = try await executor.registeredAlertRefusalBeforeDirectOperation(action: command)
    }

    /// 宣言の手(`iosAlertHandler`)から台帳の登録を作る(DSL の `FTRuntime.addSystemAlertRule` と同じ写像)
    static func systemAlertRule(from step: FlowStep) throws -> SystemAlertRule {
        guard let alert = step.expected, let button = step.text else {
            throw MCPError("iosAlertHandler step is missing its alert/button patterns")
        }
        return SystemAlertRule(alert: alert, button: button,
                               times: step.maxSwipes ?? SystemAlertRule.defaultTimes)
    }

    /// **バッチの間にアプリ内の alert が出た**ことの注記(事実だけ。撃ち直さない = docs/commands.md
    /// §割り込みが「操作を吸った」ときの扱い と同じ方針)。実測(Apple マップ): 出発地を選んだ直後に
    /// 「安全に目的地に到達するために」が出て、次の手の「交通機関」のタップは ok と返ったまま吸われ、
    /// 後続の waitFor が上限まで空振りした。各手が ok でも alert が手を吸ったかは木から言えないので
    /// 「吸われたかもしれない」に留める。**開始前の木に同じ alert が居たら言わない**(元からあった)・
    /// 開始前の木が無ければ比べられないので言わない
    /// `beforeLastStep` = 最後の手(tap)を撃つ前の木。**そこに居なかったアラートは最後の手の結果**でありうる
    /// (それが先の手を吸うことは無い)ので言わない。最後の手が tap でなければ nil(比べられない = 従来どおり言う)
    static func batchAlertAppearedNote(beforeBatch: SnapshotResponse?,
                                       final: SnapshotResponse,
                                       beforeLastStep: [ElementInfo]? = nil) -> String {
        guard let before = beforeBatch else { return "" }
        func alerts(_ snapshot: SnapshotResponse) -> [ElementInfo] {
            AlertTreeScope.drawnAlerts(in: snapshot.elements, screen: snapshot.screen)
        }
        var earlier = Set(alerts(before).map { $0.label ?? "" })
        if let beforeLastStep {
            // 最後の手の前に居なかったアラートは「元からあった」と同じ扱いで外す
            let upBeforeLast = Set(AlertTreeScope.drawnAlerts(in: beforeLastStep, screen: final.screen).map { $0.label ?? "" })
            earlier.formUnion(alerts(final).map { $0.label ?? "" }.filter { !upBeforeLast.contains($0) })
        }
        guard let appeared = alerts(final).first(where: { !earlier.contains($0.label ?? "") })
        else { return "" }
        return "note: an alert (\(RefGuard.describe(appeared))) appeared during this batch — a step sent"
            + " just before it may have been swallowed by it even though it reported ok (nothing was"
            + " re-sent: repeating it could double-fire). Close the alert, check the screen, and repeat"
            + " that step only if it is safe to run twice.\n"
    }

    /// バッチ開始前の木(`beforeBatch`)と、全手が通った後の木(`final`)が見分けが付かないときの
    /// 注記。**同一性判定は `MCPServer.looksUnchanged` を再利用する**(2つ目を書かない)。
    /// 形は snapshotAfterBodyWithStatus の settle-lite 分岐と同じ: 1回だけ短く待って撮り直し、
    /// それでも同一なら「どの手も画面を変えなかったかもしれない」と言うだけで断定しない
    /// (縁で止まっているだけの正当なケースがあるため)。撮り直したら、以後の表示・記録は
    /// **撮り直したほうの木**を使う(snapshotAfterBodyWithStatus と同じ)。
    /// `beforeBatch` が nil(起点を知らない)なら比較対象が無いので何もしない。
    /// **木がほぼ空の画面には `unrepresentedScreenCaveat` を添える**(監査。
    /// MCPServer+Snapshot.swift 参照) —— 空の木は必ず「変化なし」に一致するため
    /// `bridge` は iOS のシステムダイアログの案内を出すかの判定にだけ使う
    /// (`systemDialogHint` 参照。既定 nil = bridge 不明として出す側)。`probeSystemAlert` は詰まったときだけ呼ぶ
    /// アラートが「無い」と答えたときだけ SpringBoard のシートを読む(`systemDialogHint(bridge:driver:app:)` と同じ順序)
    static func batchSystemDialogHint(bridge: String?, probe: SystemAlertProbeResponse?,
                                      readSheet: (SnapshotResponse) async -> SystemUIGate.SpringBoardSheet?,
                                      app: SnapshotResponse) async -> String {
        let sheet = probe?.present == false ? await readSheet(app) : nil
        return systemDialogHint(bridge: bridge, probe: probe, sheet: sheet)
    }

    static func batchUnchangedNote(beforeBatch: SnapshotResponse?, final: SnapshotResponse,
                                   stepCount: Int, bridge: String? = nil,
                                   probeSystemAlert: () async -> SystemAlertProbeResponse? = { nil },
                                   readSheet: (SnapshotResponse) async -> SystemUIGate.SpringBoardSheet? = { _ in nil },
                                   reread: () async throws -> SnapshotResponse) async rethrows
        -> (note: String, snapshot: SnapshotResponse) {
        guard let beforeBatch, Self.looksUnchanged(beforeBatch, final) else { return ("", final) }
        let rereadSnapshot = try await reread()
        if Self.looksUnchanged(final, rereadSnapshot) {
            return ("note: every one of the \(stepCount) step(s) reported success, but the tree is"
                + " still identical to the one before the batch started, even after a short"
                + " re-read wait — none of the steps may have actually changed the screen. It can"
                + " also be legitimate: the screen was already at the target state, or the steps"
                + " went somewhere and came back."
                + Self.unrepresentedScreenCaveat(rereadSnapshot)
                + (await Self.batchSystemDialogHint(bridge: bridge, probe: probeSystemAlert(), readSheet: readSheet,
                                                    app: rereadSnapshot)) + "\n", rereadSnapshot)
        }
        return ("note: the tree looked unchanged right after the last step, so it was re-read once"
            + " after a short wait — the tree below is the re-read, not the tree right after the"
            + " last step.\n", rereadSnapshot)
    }

    /// シートを広げたときにグラバーを運ぶ先(画面高に対する比)。**上端そのものにはしない** ——
    /// ステータスバーへ届かせても得は無く、行き過ぎたドラッグはシートを閉じる実装がある
    static let expandedSheetTopRatio = 0.12

    /// ft_batch の最後の読みの仕上げ。**無変化の撮り直し(unchangedNote)が無かった回だけ**、snapshotAfter と同じ
    /// 「空の一覧・何も読めない木」の1回撮り直し(`rereadIfEmptyOrBlank`)を払う(遷移中の空の木をそのまま返していた)
    /// 中身を送る手順か(送り・探索付きの操作)。`LingeringPageDetector` は横に送った正常な画面(ページャ・カルーセル)と
    /// push の終わり際の前のページを木の形で区別できないので、送った回は判定に掛けない
    static func movesContentSideways(_ step: FlowStep) -> Bool {
        ["swipe", "scrollTo", "scroll", "scrollToEdge", "flick", "drag", "pinch"].contains(step.action) || step.direction != nil
    }

    /// 前のページが残っているかを比べる基準の木。送った手を含む batch は掛けない(上)。最後の手が tap ならその撃つ前の木
    /// (push はその画面から起きる。起動直後の batch は前の木が古いとして `beforeBatch` を持たないので、これが無いと判定に掛からなかった)、
    /// 無ければ batch の前の木
    static func lingerBaseline(steps: [FlowStep], beforeLastTap: [ElementInfo]?, beforeBatch: SnapshotResponse?) -> [ElementInfo]? {
        steps.contains { movesContentSideways($0) } ? nil : (beforeLastTap ?? beforeBatch?.elements)
    }

    static func batchFinalSettle(unchangedNote: String, baseline: [ElementInfo]?, final: SnapshotResponse,
                                 reread: () async throws -> SnapshotResponse) async rethrows
        -> (note: String, snapshot: SnapshotResponse) {
        guard unchangedNote.isEmpty else { return (unchangedNote, final) }
        if let baseline,
           let lingered = try await rereadIfPreviousPageLingers(before: baseline, snapshot: final, reread: reread) {
            return lingered
        }
        guard let settled = try await rereadIfEmptyOrBlank(final, reread: reread) else { return (unchangedNote, final) }
        return settled
    }
}

extension MCPServer {
    /// **ft_batch の手がシステムアラート(SpringBoard)のボタンも文字で引けるようにする**: DSL の xcuitest モードと同じく
    /// SpringBoard 参照のドライバ(`SystemUIDriver` = セッションと ref を触らない `/systemui/*`)を fallbackDriver に渡す
    /// (ScenarioRunnerMain の xcuitest 分岐と同じ)。渡さないと `tap '許可しない'` がアプリの木だけを探して「見つからない」になり、
    /// シナリオでは通る同じ行が MCP では通らなかった(Apple マップの起動直後の位置情報のアラートで実地)。
    /// 差し替えドライバ(テスト)・Android では nil
    func systemUIFallbackDriver(_ args: [String: Any], isAndroid: Bool) -> AppDriver? {
        if let systemUIDriverForTesting { return isAndroid ? nil : systemUIDriverForTesting }
        guard makeDriver == nil, !isAndroid else { return nil }
        let key = Self.sessionKey(args)
        guard let port = Self.systemUIFallbackPort(bridge: bridges[key], connectedPort: connectedPorts[key]) else { return nil }
        let repoRoot = try? RepoRoot.find()
        let endpoint = repoRoot.map { BridgeEndpoint.load(port: port, repoRoot: $0) } ?? BridgeEndpoint(port: port)
        return SystemUIDriver(port: endpoint.port, host: endpoint.host,
                              physicalUDID: repoRoot.flatMap { BridgeDeviceRecord.load(port: port, repoRoot: $0) })
    }

    /// SpringBoard 参照のドライバを向けるポート(純粋)。**XCUITest のセッションのときだけ**繋いだポート(in-app のポートは
    /// SpringBoard を見られない = 409)
    static func systemUIFallbackPort(bridge: String?, connectedPort: UInt16?) -> UInt16? {
        bridge == "xcuitest" ? connectedPort : nil
    }
}

extension MCPServer {
    /// **測る口**: 押した手の行に、押した要素・押した点・その点にある木の順で最後の要素(`tap-point-stack` の足跡の `c1`)を添える。
    /// 判定には使わない。押し違えて ok になった手(覆いの下を押した・前の画面の同名の要素を押した)の原因を、行だけから見分けるため。
    /// 足跡を残さない押し方(activate・in-app の断りの後・システムアラート)では何も足さない
    static func pressedPointNote(_ trace: [StepTraceEntry]) -> String? {
        guard let facts = trace.last(where: { $0.stage == StepTraceStage.tapPointStack.rawValue })?.facts,
              let target = facts["target"], let point = facts["point"] else { return nil }
        let top = facts["c1"].map { "; topmost other element there: \($0)" } ?? ""
        return " (pressed \(target) at \(point)\(top))"
    }

    /// ft_batch で前面のシステムアラートに止まったときの案内。いま出ている1枚を押す手段と、
    /// 次からは止まらない書き方(`iosAlertHandler` の宣言)を言う。irregularHandler はアプリの中の表示しか閉じない(DSL と同じ)
    static let batchAlertGuidance = SystemUIGate.AlertGuidance(
        registration: "",
        remedy: "To go on, send the steps that are still to do in a new ft_batch call with alertButton: \"<button>\" (it presses the"
            + " alert's button first), or write tap '<button>' as a step right after the one that raises the alert"
            + " (irregularHandler does not close system alerts). When it is not certain that the alert appears, declare iosAlertHandler alert:"
            + " '*<part of its title>*' button: '<button>' before that step instead. In landscape its buttons cannot be pressed: send rotateTo .portrait in a call of its own first")

    /// 裏のアプリにも同じ名前がある回の対処(`SystemUIGate.sameNameInAppRemedy` の ft_batch 版)
    static let batchSameNameAlertRemedy = "To press the alert's button, send the steps that are still to do in a new ft_batch call"
        + " with alertButton: \"<button>\" in place of this tap (in landscape, send rotateTo .portrait in a call of its own first)"

    /// ブリッジがアラートで届けずに断った手の文(シナリオ向けに iosAlertHandler を言う)を、ft_batch の手段で言い直す。
    /// `batchAlertGuidance` が既に載った文には重ねない。`thrown` が nil(別の失敗・覆い = 通知センター等の説明がある回)なら案内は足さず、
    /// 書けない宣言の句だけ外す。断りの case は `/tap` だけが持つ(ほかの操作は素の 422)ので、案内の句が在るかでも拾う(整形だけ)
    static func batchAlertAdvice(_ reason: String, thrown: DriverError?) -> String {
        let trimmed = withoutScenarioAlertAdvice(reason)
        guard let thrown else { return trimmed }
        var undeliveredTap = false
        if case .systemAlertBlocked = thrown { undeliveredTap = true }
        guard undeliveredTap || trimmed != reason else { return reason }
        if trimmed.contains(SystemUIGate.sameNameInAppRemedy) {
            return trimmed.replacingOccurrences(of: SystemUIGate.sameNameInAppRemedy, with: batchSameNameAlertRemedy)
        }
        // 横向きで出たアラートのボタンは alertButton でも押せない: 効かない案内を足さず、ft_batch で書ける形に直すだけ
        if trimmed.contains(SystemUIGate.registerOrRaiseInPortrait) {
            return trimmed.replacingOccurrences(of: SystemUIGate.registerOrRaiseInPortrait, with: SystemUIGate.raiseInPortrait)
                .replacingOccurrences(of: SystemUIGate.rotateToPortraitCall, with: "rotateTo .portrait")
        }
        guard !trimmed.contains(batchAlertGuidance.remedy) else { return trimmed }
        return trimmed + "\n" + (undeliveredTap ? "This step was not performed, so include it. " : "") + batchAlertGuidance.remedy
    }

    /// 最後の操作が届かずに断られて引き直した事実(二重には届いていない)。**手の全体が「何も送っていない」とは言わない** ——
    /// 探索の払いなど、その前の準備は送られている。無ければ空
    static func undeliveredRetryNote(_ retry: UndeliveredRetry?, delivered: Bool) -> String {
        guard let retry else { return "" }
        let cause: String
        switch retry.reason {
        case .systemAlertRetried: cause = "a system alert was in front of the app, and a registered handler closed it"
        case .clippedOutRetried: cause = "the target was cut off by its container"
        default: cause = "the target had moved or changed after the screen was read"
        }
        return " (the touch or input was refused \(retry.count == 1 ? "once" : "\(retry.count) times") without being performed: \(cause); re-read the screen and "
            + (delivered ? "sent it" : "tried again") + "; the refused \(retry.count == 1 ? "try" : "tries") took \(seconds(retry.milliseconds)), including finding the target)"
    }

    /// 押す前に画面が止まるのを待った時間(XCUITest ランナーの申告。断られた試行の分は載らない = `undeliveredRetryNote` の時間に入る)
    static func settleWaitNote(_ trace: [StepTraceEntry]) -> String {
        let waited = trace.filter { $0.stage == StepTraceStage.touchSettleWait.rawValue }
            .compactMap { $0.facts["ms"].flatMap(Int.init) }.reduce(0, +)
        return waited > 0 ? " (of this step's time, \(seconds(waited)) was waiting for the screen to stop changing before the touch)" : ""
    }

    private static func seconds(_ milliseconds: Int) -> String { String(format: "%.1fs", Double(milliseconds) / 1000) }
}
