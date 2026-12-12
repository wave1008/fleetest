// ライブ操作で撃った1コマンドを、同じ操作の Swift DSL の1行にする純粋関数(操作記録の右列に出す。
// actionResult の `dsl` 欄 = Sources/fleetest/ApiLiveCommand.swift 冒頭の契約)。
//
// 変換は MCP の下書き(ft_draft_scenario)と同じ道を通す: 撃ったコマンド → `FlowStep` →
// `ScenarioCodeGen.command(for:)`。セレクタの名付けは `SelectorNaming`、但し書きは `DraftNotes`。
// 写像表をここと MCP で別々に持たない(行の形が食い違う)ための置き場。
// 対向: vscode-fleetest/src/liveModel.ts(dsl を表示するだけ。TS 側に変換は持たない)。

import FTCore
import Foundation

enum LiveOperationDSL {

    // MARK: 長押し判定時間

    /// iOS の長押し判定時間[秒]。`UILongPressGestureRecognizer.minimumPressDuration` の既定 0.5 秒
    /// (アプリが変えていればこの値とずれる)。ドラッグの静止がこれ以上なら、OS は押し始めを長押しとして
    /// 扱い得るので `swipePointToPoint`(押してすぐ動く)では同じ操作にならず、`gesture` で書く
    static let iosLongPressSeconds: Double = 0.5
    /// Android の長押し判定時間[秒]。`ViewConfiguration.getLongPressTimeout()` の既定 400ms
    /// (OS の版・端末の「長押しの時間」設定で変わり得る)。使い方は `iosLongPressSeconds` と同じ
    static let androidLongPressSeconds: Double = 0.4

    static func longPressThresholdSeconds(platform: String?) -> Double {
        platform == "android" ? androidLongPressSeconds : iosLongPressSeconds
    }

    // MARK: 行

    /// 撃ったコマンドの DSL の1行(行末コメントつき)。組めない(観測だけ・DSL に対応する行が無い)ときは nil。
    /// - snapshot: 利用者が見ていた直近の観測の木(座標の写し先の解決用。操作の**前**のもの)
    static func line(for command: ApiLiveServeCommand, platform: String?,
                     snapshot: SnapshotResponse?, screen: FTRect?) -> String? {
        rendered(for: command, platform: platform, snapshot: snapshot, screen: screen)?.line
    }

    /// 行と、その行が対象に書いたセレクタ(座標の行・対象を取らない行は nil)。
    /// selector は操作記録の操作の列に添える(actionResult の `dslSelector`。拡張は行から切り出さない)
    static func rendered(for command: ApiLiveServeCommand, platform: String?,
                         snapshot: SnapshotResponse?, screen: FTRect?) -> LiveRenderedLine? {
        guard let built = built(for: command, platform: platform, snapshot: snapshot, screen: screen) else { return nil }
        var step = built.step
        var notes = built.notes
        // 「入力をマスクする」で打った回は**行からも値を消す**(行は操作記録の DSL の列・コピーに出る)
        if step.action == "type", command.masked == true {
            step.text = ""
            notes = [.typedValue]
        }
        step.note = LiveDSLNote.english(notes)
        guard let code = ScenarioCodeGen.command(for: step) else { return nil }
        var line = code
        if let comment = step.note, !comment.isEmpty {
            line += "  // \(comment.replacingOccurrences(of: "\n", with: " "))"
        }
        let selector = step.locator.map { FTSelector.serialize(primary: $0, fallbacks: []) }
        // line は上で確定済み。ここから先は永続する step だけを書き換える。**入力した文字は既定で伏せる** ——
        // パスワード欄は木の型で見分けられない(Flutter は iOS・Android とも textField、CMP の iOS は型にマスクが出ない)うえ、
        // 木は直近に観測が成功した回のもので、画面がパスワードの段へ進んだ後も古いままのことがある(DR-314)。
        // 平文で残すのは、操作の後の木でその欄に平文で載ったと確かめた回だけ(serve が `revealingTypedValue` で戻す = LiveTypedValueEcho)
        if step.action == "type" {
            step.text = ""
            step.note = typedValueNote
        }
        return LiveRenderedLine(line: line, selector: selector, step: step, code: code, notes: notes)
    }

    static let typedValueNote = "TODO: the typed value is not recorded (it may be a password) — fill it in"

    /// `rendered` が伏せた type の step に値を戻す(伏せる前の type の step は note を持たないので note も外す)。
    /// 呼ぶのは serve が `LiveTypedValueEcho` で平文と確かめたときだけ
    static func revealingTypedValue(_ masked: FlowStep, text: String) -> FlowStep {
        var step = masked
        step.text = text
        step.note = nil
        return step
    }

    /// 座標の表示は 0.1、秒は 0.001 に丸める(木の枠は 120.30000000000001 のような値で来る)
    private static func point(_ value: Double) -> Double { (value * 10).rounded() / 10 }
    private static func seconds(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }

    /// FlowStep(note は空)と、その行に付ける但し書き。**但し書きはここで組んだ notes だけから書く**(note を直接書かない =
    /// 拡張が但し書きを訳す種類の一覧 `dslNotes` と行のコメントが割れない)
    private static func built(for command: ApiLiveServeCommand, platform: String?,
                              snapshot: SnapshotResponse?, screen: FTRect?) -> (step: FlowStep, notes: [LiveDSLNote])? {
        switch command.cmd {
        case "tap":
            guard let x = command.x, let y = command.y else { return nil }
            return pointStep(action: "tap", x: x, y: y, snapshot: snapshot)
        case "press":
            guard let x = command.x, let y = command.y, let hold = command.duration else { return nil }
            var built = pointStep(action: "tap", x: x, y: y, snapshot: snapshot)
            built.step.duration = seconds(hold)
            built.step.maxGestureSeconds = command.maxGestureSeconds
            return built
        case "doubleTap":
            guard let x = command.x, let y = command.y else { return nil }
            return pointStep(action: "doubleTap", x: x, y: y, snapshot: snapshot)
        case "type":
            guard let text = command.text else { return nil }
            return (FlowStep(action: "type", text: text), [])
        case "drag":
            return dragStep(command, platform: platform, screen: screen)
        case "gesture":
            guard let fingers = command.fingers, !fingers.isEmpty, let screen else { return nil }
            var step = FlowStep(action: "gesture")
            step.gesture = TouchGesture.ratioFingers(TouchGesture.fingers(fromPoints: fingers), screen: screen)
            guard !(step.gesture ?? []).isEmpty else { return nil }
            step.maxGestureSeconds = command.maxGestureSeconds
            return (step, [])
        case "pinch":
            let scale = command.scale ?? 2.0
            guard scale > 0, scale != 1, scale.isFinite else { return nil }
            var step = FlowStep(action: scale > 1 ? "pinchOut" : "pinchIn")
            step.scale = scale
            let duration = command.duration ?? ApiLiveGestureDefaults.pinchDurationSeconds
            // 既定の所要時間は書かない(DSL の pinchStep と同じ判定)
            step.duration = duration == FlowStep.defaultPinchDurationSeconds ? nil : seconds(duration)
            step.maxGestureSeconds = command.maxGestureSeconds
            return (step, [])
        case "scroll":
            guard let step = scrollStep(command.direction) else { return nil }
            return (step, [])
        case "home": return (FlowStep(action: "home"), [])
        case "appSwitcher": return (FlowStep(action: "appSwitcher"), [])
        case "fold":
            guard command.state == "fold" || command.state == "unfold" else { return nil }
            return (FlowStep(action: command.state), [])
        default:
            // refresh = 観測だけ
            return nil
        }
    }

    // MARK: 部品

    /// scroll の向き(中身の向き "up" / "down")→ 指の向き(DSL の scrollDown は指を上へ = FTScrollDirection.swipe)。それ以外は nil
    /// serve の scroll が撃つ FlowStep = 操作記録の行の元(同じ1つを使う = 撃ったものと再生が割れない)
    static func scrollStep(_ direction: String?) -> FlowStep? {
        guard let finger = scrollFinger(direction) else { return nil }
        var step = FlowStep(action: "scroll")
        step.direction = finger.rawValue
        return step
    }

    static func scrollFinger(_ direction: String?) -> FTSwipeDirection? {
        switch direction {
        case "up": return FTScrollDirection.up.swipe
        case "down": return FTScrollDirection.down.swipe
        default: return nil
        }
    }

    /// 座標で撃った tap / press / doubleTap: 点に写る要素に書けるセレクタがあればその行(`PointTarget`)、
    /// 無ければ座標の行(+ 座標の但し書き)
    private static func pointStep(action: String, x: Double, y: Double,
                                  snapshot: SnapshotResponse?) -> (step: FlowStep, notes: [LiveDSLNote]) {
        guard let snapshot, let graded = PointTarget.writableSelector(atX: x, y: y, in: snapshot) else {
            return coordinateStep(action: action, x: x, y: y)
        }
        let step = FlowStep(action: action, locator: FTSelector.parse(graded.selector).primary)
        let notes = [LiveDSLNote(durability: graded.durability),
                     graded.pressesThePoint ? nil : LiveDSLNote.pressedPoint(x: x, y: y)].compactMap { $0 }
        return (step, notes)
    }

    private static func coordinateStep(action: String, x: Double, y: Double) -> (step: FlowStep, notes: [LiveDSLNote]) {
        (FlowStep(action: action, x: point(x), y: point(y)), [.coordinates])
    }

    /// drag: 押してから動かすまでの静止が OS の長押し判定時間に届かなければ `swipePointToPoint`
    /// (座標 + 但し書き)、届いていれば `gesture { FTFinger.hold.move }`(画面に対する比率)
    private static func dragStep(_ command: ApiLiveServeCommand, platform: String?,
                                 screen: FTRect?) -> (step: FlowStep, notes: [LiveDSLNote])? {
        guard let fromX = command.fromX, let fromY = command.fromY,
              let toX = command.toX, let toY = command.toY else { return nil }
        let press = command.press ?? ApiLiveGestureDefaults.dragPressSeconds
        let duration = command.duration ?? ApiLiveGestureDefaults.dragDurationSeconds
        if press < longPressThresholdSeconds(platform: platform) {
            var step = FlowStep(action: "swipePointToPoint",
                                duration: duration == FlowStep.defaultSwipeDurationSeconds ? nil : seconds(duration),
                                maxGestureSeconds: command.maxGestureSeconds,
                                x: point(fromX), y: point(fromY), toX: point(toX), toY: point(toY))
            return (step, [.coordinates])
        }
        guard let screen else { return nil }
        let finger = FTFinger(x: fromX, y: fromY)
            .hold(seconds: press)
            .move(x: toX, y: toY, durationSeconds: duration)
        var step = FlowStep(action: "gesture")
        step.gesture = TouchGesture.ratioFingers([finger], screen: screen)
        guard !(step.gesture ?? []).isEmpty else { return nil }
        // 静止 + 移動の合計が既定の上限を超えたら、その秒数を上書きとして書く(書かないと貼った先の DSL が断る。
        // 拡張は静止を 3 秒・移動を 8 秒で切るので合計は 11 秒まで = 上書きの天井には届かない)
        let total = press + duration
        step.maxGestureSeconds = command.maxGestureSeconds
            ?? (total > BridgeAPI.defaultMaxGestureSeconds ? total.rounded(.up) : nil)
        return (step, [])
    }
}

/// actionResult の dsl の行と、その行を組んだ材料(`dslCode` = コメントの無い行・`dslNotes` = 行末コメントの但し書きの種類)
struct LiveRenderedLine {
    /// 表示の行(行末に英語の但し書き)。actionResult の `dsl`
    let line: String
    let selector: String?
    /// 永続する step(type は既定で値を伏せる)
    let step: FlowStep
    /// 行のうちコメントを除いた DSL(actionResult の `dslCode`。拡張が訳した但し書きを足して出す)
    let code: String
    /// 行末コメントの但し書き(順序どおり。actionResult の `dslNotes`)
    let notes: [LiveDSLNote]
}

/// 操作記録の行末コメントの但し書き。**英語の文は `DraftNotes` / `typedValueNote`(MCP の下書きと同じ文)、
/// 他の言語の文は拡張が kind から組む**(vscode-fleetest/src/i18n/strings/live.ts の live.dslNote.*。
/// kind を足したら拡張の訳も足す = 無い kind は拡張が英語の行のまま出す)
enum LiveDSLNote: Equatable, Encodable {
    case coordinates
    case pressedPoint(x: Double, y: Double)
    case indexedSelector
    case relativeSelector
    case typedValue

    init?(durability: Durability) {
        switch durability {
        case .stable: return nil
        case .indexed: self = .indexedSelector
        case .relative: self = .relativeSelector
        }
    }

    var english: String {
        switch self {
        case .coordinates: return DraftNotes.coordinates
        case .pressedPoint(let x, let y): return DraftNotes.pressedPoint(x: x, y: y)
        case .indexedSelector: return DraftNotes.selectorDurability(.indexed) ?? ""
        case .relativeSelector: return DraftNotes.selectorDurability(.relative) ?? ""
        case .typedValue: return LiveOperationDSL.typedValueNote
        }
    }

    static func english(_ notes: [LiveDSLNote]) -> String? {
        DraftNotes.joined(notes.map { Optional($0.english) })
    }

    private enum CodingKeys: String, CodingKey { case kind, x, y }

    /// ワイヤ形: {"kind": "coordinates"|"pressedPoint"|"indexedSelector"|"relativeSelector"|"typedValue", "x"?, "y"?}。
    /// pressedPoint の x / y は英語の文と同じく 0.1 に丸めた値(木の座標系)
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .coordinates: try container.encode("coordinates", forKey: .kind)
        case .pressedPoint(let x, let y):
            try container.encode("pressedPoint", forKey: .kind)
            try container.encode((x * 10).rounded() / 10, forKey: .x)
            try container.encode((y * 10).rounded() / 10, forKey: .y)
        case .indexedSelector: try container.encode("indexedSelector", forKey: .kind)
        case .relativeSelector: try container.encode("relativeSelector", forKey: .kind)
        case .typedValue: try container.encode("typedValue", forKey: .kind)
        }
    }
}
