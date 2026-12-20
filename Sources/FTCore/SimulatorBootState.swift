// 接続拒否・到達不能の失敗で、対象の Simulator が起動中かを `simctl list devices -j` で1回だけ読む(失敗の経路だけ)。
// 判定(state → 言えるか)はここ1箇所・文言は呼び手(DSL の `driverFailureText` / MCP の接続喪失の案内)が持つ

import Foundation

public enum SimulatorBootState {
    public struct Reading: Sendable, Equatable {
        public let name: String
        public let state: String
        public init(name: String, state: String) { self.name = name; self.state = state }
    }

    /// `simctl list devices -j` の1回の締切(秒)。失敗の経路だけで撃つ。尽きたら読めなかった扱い(nil)で今の文のまま
    public static let readTimeoutSeconds: Double = 10

    /// 「起動していない」と言ってよい state か。**Booted は言わない**(起動しているのに接続できないのは別の原因)。
    /// 空の state は読めていない扱い
    public static func isNotBooted(state: String) -> Bool {
        !state.isEmpty && state != "Booted"
    }

    /// 読めた state が起動していないときだけ事実の1文(読めない・起動中は nil = 何も足さない)
    public static func notBootedFact(_ reading: Reading?) -> String? {
        guard let reading, isNotBooted(state: reading.state) else { return nil }
        return "The Simulator \(reading.name) is not booted (state: \(reading.state))"
    }

    /// `simctl list devices -j` の本文から対象 udid の名前と state を引く(純粋関数。居ない・読めなければ nil)
    public static func parse(simctlJSON: Data, udid: String) -> Reading? {
        guard let json = try? JSONSerialization.jsonObject(with: simctlJSON) as? [String: Any],
              let runtimes = json["devices"] as? [String: [[String: Any]]] else { return nil }
        for list in runtimes.values {
            for device in list {
                guard let id = device["udid"] as? String, id.caseInsensitiveCompare(udid) == .orderedSame,
                      let state = device["state"] as? String else { continue }
                return Reading(name: (device["name"] as? String) ?? udid, state: state)
            }
        }
        return nil
    }

    /// 同期の外部コマンドを1本撃つ(協調スレッドプールの外で呼ぶ)。失敗・時間切れ・対象なしは nil
    public static func read(udid: String) -> Reading? {
        guard udid != "booted",
              let result = try? Shell.run(["xcrun", "simctl", "list", "devices", "-j"], timeout: readTimeoutSeconds),
              let output = result.outputIfSucceeded, let data = output.data(using: .utf8) else { return nil }
        return parse(simctlJSON: data, udid: udid)
    }
}
