import Foundation

/// 焦点の欄への入力(ref なしの type / clearInput・pressEnter)が「欄へ何も送らずに断られた」と確定したかの受け皿。
/// 立てるのは `StepExecutor.sendingToFocusedField`、書くのは `BridgeClient`(`BridgeAPI.inputNotSentReason`)。
/// 1手が複数の要求(消去 → 本文 → Enter)になるので、**本文か Enter が一度でも届いた・届いたか分からないなら、以後は「送っていない」と
/// 言わない**(送り直すと二重に入る = DR-136)。消去は撃ち直しても同じ結果なので数えない
public final class FocusedInputProbe: Sendable {
    @TaskLocal public static var current: FocusedInputProbe?

    public enum Request: Sendable { case text, clear, enter }

    /// 焦点の欄が見つからないまま待つ上限(ms)。nil = ブリッジの期限まで
    public let focusWaitMs: Int?
    private struct State { var answered = false; var refused = false; var mayHaveLanded = false }
    private let state = LockedValue(State())

    public init(focusWaitMs: Int? = nil) { self.focusWaitMs = focusWaitMs }

    public var nothingWasSent: Bool { state.withLock { $0.refused && !$0.mayHaveLanded } }

    /// ブリッジが「送っていない」と答えた(`track` の中の要求の答えだけが数えられる)
    public func answeredNotSent() { state.withLock { $0.answered = true } }

    /// 要求1つを包む。`ref` つきの要求は欄を押すので、断られても「送っていない」に数えない
    public static func track<T>(_ request: Request, ref: Int?, _ send: () async throws -> T) async rethrows -> T {
        guard let probe = current else { return try await send() }
        probe.state.withLock { $0.answered = false }
        defer {
            probe.state.withLock {
                $0.refused = $0.answered && ref == nil
                if !$0.refused, request != .clear { $0.mayHaveLanded = true }
            }
        }
        return try await send()
    }
}
