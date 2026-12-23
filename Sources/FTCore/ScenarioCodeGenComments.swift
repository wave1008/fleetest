// ScenarioCodeGen の「コマンド行の前に1行コメントを付ける」部分(DR-269 の規約を下書きで先に満たす = DR-271)。
// 文面は決定的に組む(FM を使わない)。**既定では何も出さない**(`render(comments: nil)` は従来と1バイトも変わらない)。
// 生成する文面は利用者のシナリオに入るコード側の文字列で、CLI の出力ではない(`CLIEnglishStringsScanTests` の対象外)。

import Foundation

/// 下書きに付けるコメントの言語(`ft_draft_scenario` の `commentLanguage`)
public enum ScenarioCommentLanguage: String, Sendable, CaseIterable {
    case ja, en
}

extension ScenarioCodeGen {

    /// 最初の scene の condition にある `launchApp()` 用
    static func launchComment(_ language: ScenarioCommentLanguage) -> String {
        "// " + (language == .ja ? "アプリを起動する" : "Launch the app")
    }

    /// 1手の前に置くコメント行(`//` 付き・インデント無し)。命令が書けない手は空
    /// (`// (unsupported step …)` を二重にコメントしない)。
    /// 並び: 説明 → 番号入り id の TODO(あれば)→ コマンド行
    static func commentLines(for step: FlowStep, language: ScenarioCommentLanguage) -> [String] {
        guard command(for: step) != nil, let text = describe(step, language) else { return [] }
        var lines = ["// " + singleLine(text)]
        if let id = numberedID(of: step) {
            lines.append(language == .ja
                ? "// TODO: #\(id) は番号入りの id。番号がデータで変わるなら、画面の文字で指す"
                : "// TODO: #\(id) carries a number; if the number changes with the data, point at the text on screen instead")
        }
        return lines
    }

    /// 行がそのまま使う `#id`(主ロケータの完全一致)が番号入りならその id
    static func numberedID(of step: FlowStep) -> String? {
        guard let locator = step.locator, let id = locator.id,
              locator.idMatch == nil || locator.idMatch == .exact,
              SelectorNaming.looksNumbered(id) else { return nil }
        return id
    }

    /// ラベルだけの裸のセレクタ(`"Sign in"`)ならそのラベル。型・id・祖先・添字などが付いていれば nil
    static func bareLabel(_ locator: FlowLocator) -> String? {
        guard let label = locator.label, locator.labelMatch == nil || locator.labelMatch == .exact,
              locator.id == nil, locator.value == nil, locator.placeholder == nil, locator.type == nil,
              locator.checked == nil, locator.enabled == nil, locator.index == nil, locator.raw == nil,
              (locator.scope ?? []).isEmpty, (locator.relative ?? []).isEmpty, (locator.not ?? []).isEmpty,
              !label.isEmpty else { return nil }
        return label
    }

    /// 対象の画面上の名前: 裸のラベル → 記録した要素の短いラベル → セレクタそのもの(最後の手段)
    static func targetName(of step: FlowStep) -> String? {
        guard let locator = step.locator else { return nil }
        if (step.fallbacks ?? []).isEmpty, let label = bareLabel(locator) { return label }
        if let name = step.targetName.map(singleLine), !TextNormalization.isBlank(name),
           name.count <= SnapshotRenderer.labelDisplayLimit {
            return name
        }
        return selectorText(for: step)
    }

    private static func endName(of step: FlowStep) -> String {
        guard let end = step.endLocator else { return "" }
        return bareLabel(end) ?? FTSelector.serialize(primary: end, fallbacks: [])
    }

    /// `searchScrollArgs` と同じ写像(`scroll:` が出る手だけ non-nil)
    private static func searchScrollDirection(_ step: FlowStep) -> FTScrollDirection? {
        guard let swipe = step.direction.flatMap(FTSwipeDirection.init(rawValue:)) else { return nil }
        return FTScrollDirection.allCases.first { $0.swipe == swipe }
    }

    private static func directionWord(_ direction: FTScrollDirection, _ language: ScenarioCommentLanguage) -> String {
        switch (direction, language) {
        case (.down, .ja): return "下"
        case (.up, .ja): return "上"
        case (.right, .ja): return "右"
        case (.left, .ja): return "左"
        default: return direction.rawValue
        }
    }

    private static func fingerWord(_ raw: String?, _ language: ScenarioCommentLanguage) -> String {
        let value = raw ?? "up"
        guard language == .ja else { return value }
        return ["up": "上", "down": "下", "left": "左", "right": "右"][value] ?? value
    }

    /// `scroll:` で探す理由(括弧つき)。探す手(tap / type / clearInput / select)と、無いことを確かめる notExist
    private static func scrollReason(_ step: FlowStep, _ language: ScenarioCommentLanguage, check: Bool = false) -> String {
        guard let direction = searchScrollDirection(step) else { return "" }
        let word = directionWord(direction, language)
        switch language {
        case .ja: return "(\(word)にスクロール\(check ? "して確かめる" : "して探す"))"
        case .en: return " (scroll \(word) \(check ? "to check" : "to find it"))"
        }
    }

    private static func describe(_ step: FlowStep, _ language: ScenarioCommentLanguage) -> String? {
        let ja = language == .ja
        func quote(_ text: String) -> String { ja ? "「\(text)」" : "\"\(text)\"" }
        let name = targetName(of: step).map(quote)
        let typed = step.text.map { quote(singleLine($0)) } ?? quote("")
        let reason = scrollReason(step, language)
        func point(_ x: Double?, _ y: Double?) -> String { "(\(FTSeconds.format(x ?? 0)), \(FTSeconds.format(y ?? 0)))" }

        if let action = step.action {
            switch action {
            case "select":
                guard let name else { return nil }
                return (ja ? "\(name)の要素を選択する" : "Select the \(name) element") + reason
            case "tap", "press":
                let isLongPress = action == "press" || (step.duration ?? 0) > 0
                guard let name else {
                    let at = point(step.x, step.y)
                    return ja ? "座標\(at)を\(isLongPress ? "長押し" : "タップ")する"
                              : "\(isLongPress ? "Press and hold" : "Tap") at \(at)"
                }
                let body = ja ? "\(name)を\(isLongPress ? "長押し" : "タップ")する"
                              : "\(isLongPress ? "Press and hold" : "Tap") \(name)"
                return body + (action == "tap" ? reason : "")
            case "doubleTap":
                if let name { return ja ? "\(name)をダブルタップする" : "Double-tap \(name)" }
                if step.x != nil, step.y != nil {
                    let at = point(step.x, step.y)
                    return ja ? "座標\(at)をダブルタップする" : "Double-tap at \(at)"
                }
                // DSL の `doubleTap()` はセレクタ無しで画面中心を押す
                return ja ? "画面の中央をダブルタップする" : "Double-tap the centre of the screen"
            case "type":
                let replace = step.replace == true
                guard let name else {
                    return ja ? (replace ? "入力欄の内容を\(typed)に置き換える" : "入力欄に\(typed)を入力する")
                              : (replace ? "Replace the content of the focused field with \(typed)"
                                         : "Type \(typed) into the focused field")
                }
                let body = ja ? (replace ? "\(name)の内容を\(typed)に置き換える" : "\(name)に\(typed)を入力する")
                              : (replace ? "Replace the content of \(name) with \(typed)" : "Type \(typed) into \(name)")
                return body + reason
            case "clearInput":
                guard let name else { return ja ? "入力欄の内容を消す" : "Clear the focused field" }
                return (ja ? "\(name)の入力内容を消す" : "Clear \(name)") + reason
            case "swipe":
                let word = fingerWord(step.direction, language)
                return ja ? "画面を\(word)にスワイプする" : "Swipe \(word) on the screen"
            case "rotateTo":
                let landscape = (step.direction ?? "landscape") == "landscape"
                return ja ? "画面を\(landscape ? "横" : "縦")向きにする"
                          : "Rotate the screen to \(landscape ? "landscape" : "portrait")"
            case "home": return ja ? "ホーム画面に戻る" : "Go to the home screen"
            case "back": return ja ? "前の画面に戻る" : "Go back"
            case "hideKeyboard": return ja ? "キーボードを閉じる" : "Hide the keyboard"
            case "appSwitcher": return ja ? "アプリスイッチャーを開く" : "Open the app switcher"
            case "terminate": return ja ? "アプリを終了する" : "Quit the app"
            case "restartApp": return ja ? "アプリを再起動する" : "Restart the app"
            case "clearAppData": return ja ? "アプリのデータを消去する" : "Clear the app data"
            case "pressEnter": return ja ? "Enter キーを押す" : "Press Enter"
            case "openURL": return ja ? "\(typed)を開く" : "Open \(typed)"
            case "fold": return ja ? "端末を折りたたむ" : "Fold the device"
            case "unfold": return ja ? "端末を開く" : "Unfold the device"
            case "hinge":
                let degrees = FTSeconds.format(step.degrees ?? 0)
                return ja ? "ヒンジを\(degrees)度にする" : "Set the hinge to \(degrees) degrees"
            case "setPickerValue":
                guard let name else { return nil }
                return ja ? "\(name)のピッカーを\(typed)に合わせる" : "Set the picker \(name) to \(typed)"
            case "setSliderValue":
                guard let name else { return nil }
                let value = step.text ?? ""
                return ja ? "\(name)のスライダーを\(value)にする" : "Set the slider \(name) to \(value)"
            case "gesture":
                guard let name else { return ja ? "画面上でカスタムジェスチャーを行う" : "Perform a custom gesture on the screen" }
                return ja ? "\(name)の上でカスタムジェスチャーを行う" : "Perform a custom gesture on \(name)"
            case "pinchOut", "pinchIn":
                let out = action == "pinchOut"
                guard let name else {
                    return ja ? "画面を\(out ? "ピンチアウト" : "ピンチイン")する" : "Pinch \(out ? "out" : "in") on the screen"
                }
                return ja ? "\(name)を\(out ? "ピンチアウト" : "ピンチイン")する" : "Pinch \(out ? "out" : "in") on \(name)"
            case "swipeBy":
                guard let name else { return ja ? "画面をスワイプする" : "Swipe the screen" }
                return ja ? "\(name)をスワイプする" : "Swipe \(name)"
            case "irregularHandler":
                guard let name else { return nil }
                return ja ? "\(name)が出たら閉じるように登録する" : "Register a handler that dismisses \(name)"
            case "iosAlertHandler":
                guard let button = step.text else { return nil }
                return ja ? "システムアラートが出たら\(quote(button))を押すように登録する"
                    : "Register a handler that presses \(quote(button)) on the system alert"
            case "swipeElementToElement":
                guard let name else { return nil }
                let end = quote(endName(of: step))
                return ja ? "\(name)から\(end)までスワイプする" : "Swipe from \(name) to \(end)"
            case "waitForSettle":
                guard let name else { return ja ? "画面が落ち着くまで待つ" : "Wait for the screen to settle" }
                return ja ? "\(name)が落ち着くまで待つ" : "Wait for \(name) to settle"
            case "swipePointToPoint":
                let from = point(step.x, step.y), to = point(step.toX, step.toY)
                return ja ? "座標\(from)から\(to)までスワイプする" : "Swipe from \(from) to \(to)"
            case "scroll":
                let direction = searchScrollDirection(step) ?? .down
                let word = directionWord(direction, language)
                return ja ? "画面を\(word)にスクロールする" : "Scroll \(word)"
            case "scrollToEdge":
                let direction = searchScrollDirection(step) ?? .down
                let edge: [FTScrollDirection: (ja: String, en: String)] = [
                    .down: ("一番下", "the bottom"), .up: ("一番上", "the top"),
                    .right: ("右端", "the right edge"), .left: ("左端", "the left edge"),
                ]
                let word = edge[direction] ?? ("一番下", "the bottom")
                return ja ? "\(word.ja)までスクロールする" : "Scroll to \(word.en)"
            case "scrollTo":
                guard let name else { return nil }
                let direction = searchScrollDirection(step) ?? .down
                let word = directionWord(direction, language)
                return ja ? "\(name)が見つかるまで\(word)にスクロールする" : "Scroll \(word) until \(name) appears"
            default:
                return nil
            }
        }
        if let assert = step.assert {
            switch assert {
            case "exists":
                guard let name else { return nil }
                // `exist(...)` の行は scroll を出さない(ScenarioCodeGen)ので、探す理由も付けない
                return ja ? "\(name)が表示されていること" : "\(name) is shown"
            case "valueEquals":
                guard let name else { return nil }
                return ja ? "\(name)の値が\(quote(singleLine(step.expected ?? "")))であること"
                          : "The value of \(name) is \(quote(singleLine(step.expected ?? "")))"
            case "textEquals":
                guard let name else { return nil }
                return ja ? "\(name)の文字が\(quote(singleLine(step.expected ?? "")))であること"
                          : "The text of \(name) is \(quote(singleLine(step.expected ?? "")))"
            case "notExists":
                guard let name else { return nil }
                return (ja ? "\(name)が表示されていないこと" : "\(name) is not shown")
                    + scrollReason(step, language, check: true)
            case "enabled":
                guard let name else { return nil }
                return ja ? "\(name)が有効であること" : "\(name) is enabled"
            case "disabled":
                guard let name else { return nil }
                return ja ? "\(name)が無効であること" : "\(name) is disabled"
            case "count":
                guard let name else { return nil }
                let count = step.expectedCount ?? 0
                return ja ? "\(name)が\(count)件あること" : "There are \(count) of \(name)"
            case "screenMatches":
                return ja ? "画面が\(quote(singleLine(step.expected ?? "")))の状態であること"
                          : "The screen looks like \(quote(singleLine(step.expected ?? "")))"
            case "keyboardShown": return ja ? "キーボードが表示されていること" : "The keyboard is shown"
            case "keyboardNotShown": return ja ? "キーボードが表示されていないこと" : "The keyboard is not shown"
            default:
                return nil
            }
        }
        return nil
    }
}
