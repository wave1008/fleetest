// XCUITest ランナーが劣化したまま run をまたいで放置される問題への対処 —— run の**プロセスを跨いで**
// 「起動し直しても直らなかった」デバイスを配る共有ストア。DeviceFrozenStore.swift の姉妹型(同じ棚 `.fleetest/`・
// 同じキー体系 = シミュレータ UDID)だが、鮮度(pid 生存・mtime)は持たない。DeviceFrozenStore の鮮度は
// 「観測者(run)が生きている間だけ有効」という事象を表すためのものだが、こちらの印は特定の観測者に
// 紐付かない「そのデバイスで実測した事実」なので、書いたプロセスが死んでも意味を失わない(時間の定数も
// 置かない。印は古いことがあるので、次に読むプロセスは再起動して 1 問測り直してから答えを更新する。印だけでは初期化しない)。
//
// 書き手・読み手: FTBridgeClient.BridgeProvisioner(供給の入口)。段階は3つ:
//   .runnerRestartDidNotHelp    ランナーだけ起動し直しても直らなかった(FTBridgeClient の
//                               RunnerRestartFutility と同じ事象をプロセスを跨いで持ち越す)。
//                               次の供給ではシミュレータの再起動を試し、直らなければ同じ供給の中で初期化(erase)する
//   .simulatorRestartDidNotHelp シミュレータを再起動しても直らず、初期化はできなかった(リース・アプリを入れ直さない
//                               プロファイル等)。初期化ができる状態になった次の供給で、もう一度再起動して測り、直らなければ初期化する
//   .wipeDidNotHelp             初期化しても直らなかった。以後は何も自動で撃たない

import Foundation

public enum RunnerSlowness: String, Codable, Sendable {
    case runnerRestartDidNotHelp
    case simulatorRestartDidNotHelp
    case wipeDidNotHelp

    /// 試し終えた回復の段(大きいほど先)
    var stage: Int {
        switch self {
        case .runnerRestartDidNotHelp: return 1
        case .simulatorRestartDidNotHelp: return 2
        case .wipeDidNotHelp: return 3
        }
    }
}

public enum RunnerSlownessStore {
    /// key: シミュレータ UDID(RunLease/DeviceFrozenStore と同じ体系)
    public static func entryURL(stateDir: URL, key: String) -> URL {
        stateDir.appendingPathComponent("slow-runner-\(key).json")
    }

    private struct Entry: Codable {
        let state: RunnerSlowness
    }

    /// **段階を戻さない**(戻すのは健全と測れたときの `clear` だけ)。ランナーだけの起動し直しの失敗で
    /// `wipeDidNotHelp` を上書きすると、次の run がまた再起動と初期化を撃ち、消去を繰り返す
    public static func mark(stateDir: URL, key: String, state: RunnerSlowness) {
        if let recorded = current(stateDir: stateDir, key: key), recorded.stage > state.stage { return }
        try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(Entry(state: state)) else { return }
        try? data.write(to: entryURL(stateDir: stateDir, key: key), options: .atomic)
    }

    public static func clear(stateDir: URL, key: String) {
        try? FileManager.default.removeItem(at: entryURL(stateDir: stateDir, key: key))
    }

    public static func current(stateDir: URL, key: String) -> RunnerSlowness? {
        guard let data = try? Data(contentsOf: entryURL(stateDir: stateDir, key: key)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        return entry.state
    }
}
