import Foundation

/// run の終わりの停止(OI-429)を次に出たとき分けるための測る口。**判定には使わない** —— 進みが止まった事実を1行出すだけで、
/// 何も止めない・撃ち直さない。配線は `RunOrchestrator`(進み・レーンの状態・段の記録と60秒ごとの見張り)。
enum RunStallWatch {
    /// 進みが無いまま経ったら1行出す秒数。測る口だけで判定に使わない / 起こし直しの枠(90s+60s)や長いシナリオより長く、
    /// 通常の待ちで出ない / 尽きたら1行出すだけ(止めない。同じ停止の間は閾値ごとに1回)
    static let stallThreshold: TimeInterval = 600
    /// 見張りの周期。待たせるのは背後のタスクだけ(run の経路を待たせない)
    static let pollInterval: Duration = .seconds(60)

    enum Phase: Sendable, Equatable {
        case lanes, lateJoin, afterAll, recording

        var text: String {
            switch self {
            case .lanes: return "waiting for lanes"
            case .lateJoin: return "waiting for late-joining devices"
            case .afterAll: return "running afterAll"
            case .recording: return "finishing video recording"
            }
        }
    }

    enum LaneState: Sendable, Equatable {
        case running(scenario: String, since: Date)
        case waitingForNext
        case reviving
        case ended
    }

    static func report(now: Date, lastProgress: Date, phase: Phase, lanes: [String: LaneState],
                       queueWaits: [String: String], threshold: TimeInterval) -> String? {
        let idle = now.timeIntervalSince(lastProgress)
        guard idle >= threshold else { return nil }
        let parts = lanes.keys.sorted().map { key -> String in
            switch lanes[key]! {
            case .running(let scenario, let since):
                return "\(key) running \(scenario) for \(Int(max(0, now.timeIntervalSince(since))))s"
            case .waitingForNext:
                let wait = queueWaits[key].map { " (queue: \($0))" } ?? ""
                return "\(key) waiting for the next scenario\(wait)"
            case .reviving: return "\(key) reviving"
            case .ended: return "\(key) ended"
            }
        }
        return "⏳ run has made no progress for \(Int(idle))s — phase: \(phase.text); lanes: "
            + (parts.isEmpty ? "none" : parts.joined(separator: ", "))
    }

    /// 進み・レーン・段の控え(スレッド安全)。読み手は背後の見張りだけ
    final class State: Sendable {
        private struct Book {
            var lastProgress: Date
            var phase: Phase = .lanes
            var lanes: [String: LaneState] = [:]
            var lastReported: Date?
        }
        private let book: LockedValue<Book>

        init(now: Date = Date()) { book = LockedValue(Book(lastProgress: now)) }

        func progress(at now: Date = Date()) {
            book.withLock { $0.lastProgress = now; $0.lastReported = nil }
        }

        func setLane(_ key: String, _ state: LaneState, at now: Date = Date()) {
            book.withLock { $0.lanes[key] = state; $0.lastProgress = now; $0.lastReported = nil }
        }

        func setPhase(_ phase: Phase, at now: Date = Date()) {
            book.withLock { $0.phase = phase; $0.lastProgress = now; $0.lastReported = nil }
        }

        /// 出す1行(出さないときは nil)。同じ停止の間は閾値ごとに1回(進みが入ると数え直す)
        func reportIfDue(now: Date = Date(), queueWaits: [String: String],
                         threshold: TimeInterval = RunStallWatch.stallThreshold) -> String? {
            book.withLock { b in
                if let last = b.lastReported, now.timeIntervalSince(last) < threshold { return nil }
                guard let line = RunStallWatch.report(now: now, lastProgress: b.lastProgress, phase: b.phase,
                                                      lanes: b.lanes, queueWaits: queueWaits, threshold: threshold) else { return nil }
                b.lastReported = now
                return line
            }
        }
    }
}
