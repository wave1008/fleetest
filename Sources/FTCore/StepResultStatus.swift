import Foundation

extension StepResult.Status {
    /// 代替のロケータで解決したなら passedViaFallback、主のロケータなら passed
    static func passed(fallback: FlowLocator?) -> Self {
        fallback.map { .passedViaFallback($0) } ?? .passed
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}
