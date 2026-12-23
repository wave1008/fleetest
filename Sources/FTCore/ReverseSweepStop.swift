// 逆走査が打ち切られた事実(`StepExecutor.reverseSweepStop`。写すのは `adoptReverseSweepStop`)

enum ReverseSweepStop {
    case appGone(String)
    case coverClosed(ScrollSearchResult)
}

/// 逆走査に使ったドラッグの本数と所要(`StepOutcome.reverseSweep`)
public struct ReverseSweepSpent: Sendable, Equatable {
    public var drags: Int
    public var ms: Int
    public init(drags: Int, ms: Int) { self.drags = drags; self.ms = ms }
}
