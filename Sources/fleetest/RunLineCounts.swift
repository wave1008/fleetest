// `api run --runner`(単発のリモート)が中継する NDJSON の runStarted / runFinished から、シナリオの本数をジョブの行へ写す。
// 書くのは claim している手元の run だけ(`JobMembership`。claim が無ければ何もしない)。機械分担の子の経路には付けない
// (子の total は「受け取った本数」で全体ではない)。

import FTCore
import Foundation

enum RunLineCounts {
    enum Counts: Equatable {
        case total(Int)
        case done(Int)
    }

    /// runStarted の total / runFinished の passed+failed+skipped。他の行・欠けた欄は nil(推測で埋めない)
    static func parse(_ line: String) -> Counts? {
        guard line.hasPrefix("{"), line.contains("\"kind\":\"runStarted\"") || line.contains("\"kind\":\"runFinished\""),
              let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let kind = object["kind"] as? String else { return nil }
        switch kind {
        case "runStarted":
            return (object["total"] as? Int).map(Counts.total)
        case "runFinished":
            guard let passed = object["passed"] as? Int, let failed = object["failed"] as? Int,
                  let skipped = object["skipped"] as? Int else { return nil }
            return .done(passed + failed + skipped)
        default:
            return nil
        }
    }

    static let observer: @Sendable (String) -> Void = { line in
        switch parse(line) {
        case .total(let total): JobMembership.noteScenarioTotal(total)
        case .done(let done): JobMembership.noteScenariosDone(done)
        case nil: break
        }
    }
}
