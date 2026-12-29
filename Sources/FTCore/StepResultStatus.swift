import Foundation

extension StepResult.Status {
    /// 代替のロケータで解決したなら passedViaFallback、主のロケータなら passed
    static func passed(fallback: FlowLocator?) -> Self {
        fallback.map { .passedViaFallback($0) } ?? .passed
    }

    /// 「掴めた」と言い切れる状態か(StepOutcome.resolvedElement を載せてよいかの判定)。
    /// **public**: MCP(fleetest-mcp)の ft_scroll_to も同じ判定を使う(2つ目の実装を作らない)
    public var isSuccess: Bool {
        switch self {
        case .passed, .passedViaFallback, .healed: return true
        case .failed, .skipped, .inconclusive: return false
        }
    }

    public var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}
