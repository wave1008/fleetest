// 逆走査が打ち切られた事実(`StepExecutor.reverseSweepStop`。写すのは `adoptReverseSweepStop`)

enum ReverseSweepStop {
    case appGone(String)
    case coverClosed(ScrollSearchResult)
}
