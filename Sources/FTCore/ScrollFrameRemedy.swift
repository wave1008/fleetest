/// 「スクロール領域を名指せ」の対処文の核。**書き方は action で割れる**ので、固定文を埋め込まず呼び手がこれを渡す
/// (既定値を置かない = 渡し忘れをコンパイルで止める)。scrollFrame: を引数に取るのは scrollTo・scroll・scrollToEdge・flick だけで、
/// tap / exist / swipe 等の `scroll:` を書く操作は取らない(書くと「has no scrollFrame: parameter」で落ちる)=
/// `withScroll*(scrollFrame:) { }` で包む。MCP の ft_scroll_to / ft_swipe の引数名も `scrollFrame` で、scrollTo と同じ側に入る
public struct ScrollFrameRemedy: Equatable {
    let takesArgument: Bool
    /// swipe は `withScroll*` の枠を読まない(`Commands.swift` の swipe は文脈の scrollFrame を見ない)= 包んでも効かない。
    /// 枠を取る送りのコマンド(`scrollDown(scrollFrame:)` 等)への書き換えを勧める
    let isSwipe: Bool
    let scrollCommand: String
    /// 貼ってそのまま書けるブロック名。`finger` は指の向き = スクロールの向きはその逆
    let block: String

    public init(action: String?, finger: FTSwipeDirection) {
        takesArgument = Self.actionsTakingScrollFrame.contains(action ?? "")
        block = Self.withScrollBlock(finger: finger)
        isSwipe = action == "swipe"
        scrollCommand = "scroll" + String(block.dropFirst("withScroll".count))
    }

    /// `step` が `scroll:` で探す向きの対処(向きの無いステップは既定の探索 = 指が上)
    init(searching step: FlowStep) {
        self.init(action: step.action, finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up)
    }

    static let actionsTakingScrollFrame: Set<String> = ["scrollTo", "scroll", "scrollToEdge", "flick"]

    static func withScrollBlock(finger: FTSwipeDirection) -> String {
        switch finger {
        case .up: "withScrollDown"
        case .down: "withScrollUp"
        case .left: "withScrollRight"
        case .right: "withScrollLeft"
        }
    }

    /// 文中の「`what` を名指せ」。例: `naming("it")` → "name it with scrollFrame:" / "name it by wrapping the step in withScrollRight(scrollFrame: …) { }"
    public func naming(_ what: String) -> String {
        if takesArgument { return "name \(what) with scrollFrame:" }
        // MCP の ft_swipe は scrollFrame を取る・DSL の swipe は取らない = 両方に従える形で言う
        if isSwipe { return "name \(what) with scrollFrame: (in a scenario swipe() takes none — use \(scrollCommand)(scrollFrame: …) instead)" }
        return "name \(what) by wrapping the step in \(block)(scrollFrame: …) { }"
    }
}
