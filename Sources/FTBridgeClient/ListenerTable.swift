// 採番の窓の待受を lsof 1回 + ps 1回で読んだ表。供給の入口の掃除・採番は「このポートの持ち主」をポートごとに
// lsof + ps(1組 約 0.16 秒)で引いていて、8台の切り替えで同じポートを3〜4回ずつ = 約 5 秒払っていた(PT-17)。
// **表は判定(読み取り)にだけ使う** —— 止める操作(`stopOrphanedTunnelHolder` 等)は撃つ直前に生の照会で確かめ直す。

import Foundation
import FTCore

extension PortHolder {
    /// ポート → 待受しているプロセス。**読めなかったら nil**(呼び手はポートごとの照会へ戻る)
    public struct ListenerTable: Sendable {
        let holders: [UInt16: Holder]

        struct Holder: Sendable, Equatable {
            let pid: Int32
            let command: String
        }

        /// 1回の判定の間だけ持つ表を読む。lsof は待受が1つも無いと出力なしの 1 で終わる(= 空の表)。
        /// それ以外の非ゼロと、ps が1行も返さない(pid は見えたのに)は読めなかった扱い
        static func read(ports: ClosedRange<UInt16>) -> ListenerTable? {
            // -w: 警告を抑える(Shell.run は stderr を混ぜる。応答しないマウントの警告が出ると「出力なしの 1」に見えず毎回読めなかった扱いになる)
            guard let lsof = try? Shell.run(["lsof", "-w", "-nP", "-iTCP:\(ports.lowerBound)-\(ports.upperBound)",
                                             "-sTCP:LISTEN", "-F", "pn"]) else { return nil }
            let pidsByPort: [UInt16: Int32]
            if lsof.status == 0 {
                pidsByPort = parseLsofFields(lsof.output).filter { ports.contains($0.key) }
            } else if lsof.status == 1, lsof.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pidsByPort = [:]
            } else {
                return nil
            }
            guard !pidsByPort.isEmpty else { return ListenerTable(holders: [:]) }
            let pids = Set(pidsByPort.values).sorted().map(String.init).joined(separator: ",")
            // 照会の合間に死んだ pid があると ps は 1 で終わる(残りは出す)ので、終了コードではなく行の有無で見る
            guard let ps = try? Shell.run(["ps", "-ww", "-p", pids, "-o", "pid=,command="]) else { return nil }
            let commands = parsePSCommands(ps.output)
            guard !commands.isEmpty else { return nil }
            return ListenerTable(holders: pidsByPort.compactMapValues { pid in
                commands[pid].map { Holder(pid: pid, command: $0) }
            })
        }

        /// `lsof -F pn` の出力 → ポートごとの最初の pid(純粋関数)。`p<pid>` の後に続く `n<addr>:<port>` が
        /// その pid の待受。**最初の pid を採る**のは `lsof -t` の1行目を採るポートごとの照会(`lookup`)と同じ
        static func parseLsofFields(_ output: String) -> [UInt16: Int32] {
            var result: [UInt16: Int32] = [:]
            var current: Int32?
            for line in output.split(separator: "\n") {
                if line.hasPrefix("p") {
                    current = Int32(line.dropFirst())
                } else if line.hasPrefix("n"), let pid = current,
                          let colon = line.lastIndex(of: ":"),
                          let port = UInt16(line[line.index(after: colon)...]) {
                    if result[port] == nil { result[port] = pid }
                }
            }
            return result
        }

        /// `ps -o pid=,command=` の出力 → pid ごとのコマンド行(純粋関数。pid は右寄せで前に空白が入る)
        static func parsePSCommands(_ output: String) -> [Int32: String] {
            var result: [Int32: String] = [:]
            for line in output.split(separator: "\n") {
                let trimmed = line.drop(while: { $0 == " " })
                guard let space = trimmed.firstIndex(of: " "), let pid = Int32(trimmed[..<space]) else { continue }
                result[pid] = trimmed[space...].trimmingCharacters(in: .whitespaces)
            }
            return result
        }
    }

    /// 最初に要ったときに1回だけ表を読む箱。**1回の判定(掃除の1周・採番の1回)の間だけ**使う —— 長く持つと、
    /// 掃除で止めたトンネル・起動したブリッジが表に映らない
    public final class LazyListenerTable: @unchecked Sendable {
        // 不変条件: state は lock の内側でだけ読み書きする
        private let ports: ClosedRange<UInt16>
        private let lock = NSLock()
        private var state: ListenerTable??
        private let reader: @Sendable (ClosedRange<UInt16>) -> ListenerTable?

        public convenience init(ports: ClosedRange<UInt16>) {
            self.init(ports: ports, reader: { ListenerTable.read(ports: $0) })
        }

        init(ports: ClosedRange<UInt16>, reader: @escaping @Sendable (ClosedRange<UInt16>) -> ListenerTable?) {
            self.ports = ports
            self.reader = reader
        }

        /// 表(読めなかったら nil)。窓の外のポートを問われたら nil = ポートごとの照会へ戻る
        func table(covering port: UInt16) -> ListenerTable? {
            guard ports.contains(port) else { return nil }
            lock.lock(); defer { lock.unlock() }
            if let state { return state }
            let read = reader(ports)
            state = .some(read)
            return read
        }
    }

    /// 表があれば表から、無ければ(読めなかった・渡されなかった)ポートごとの照会で持ち主を引く
    static func lookup(port: UInt16, in listeners: LazyListenerTable?) -> (pid: Int32, command: String)? {
        guard let table = listeners?.table(covering: port) else { return lookup(port: port) }
        return table.holders[port].map { ($0.pid, $0.command) }
    }

    /// `describe(port:)` の表を引く版
    static func describe(port: UInt16, in listeners: LazyListenerTable?) -> String? {
        lookup(port: port, in: listeners).map { "pid \($0.pid): \($0.command)" }
    }

    /// `isHeldByTunnelOnly(port:)` の表を引く版
    static func isHeldByTunnelOnly(port: UInt16, in listeners: LazyListenerTable?) -> Bool {
        guard let (_, command) = lookup(port: port, in: listeners) else { return false }
        return commandIsIproxyForPort(command, port: port)
    }

    /// `isHeldByAnotherDevice(port:udid:)` の表を引く版
    static func isHeldByAnotherDevice(port: UInt16, udid: String, in listeners: LazyListenerTable?) -> Bool {
        guard let listener = describe(port: port, in: listeners) else { return false }
        let tokens = RunnerDestination.udidTokens(inCommand: listener)
        guard !tokens.isEmpty else { return false }
        return !tokens.contains { $0.caseInsensitiveCompare(udid) == .orderedSame }
    }
}
