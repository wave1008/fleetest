import Foundation

/// **呼び手が同期で終わりを待つ仕事(子のパイプの読み取り等)を、共有のスレッドの列に載せない**ための専用スレッド。
/// `DispatchQueue.global(...)` の非 overcommit の列は、Swift Concurrency の協調スレッドがコア数ぶん同期の待ちで塞がっていると
/// スレッドを出さず、載せた仕事が永久に始まらない(実測: 24 コアで協調スレッドを 24 本塞ぐと global(.utility) の仕事が走らない。
/// 協調スレッドの上の `Shell.run` が読み取りの終わりを待つと、読み取りが始まらず永久に返らない)。
/// 専用スレッドはこの枠に数えられないので必ず始まる。`DedicatedThreadTests` が塞いだ状態で走ることを固定する
public enum DedicatedThread {
    public static func start(name: String, _ body: @escaping @Sendable () -> Void) {
        let thread = Thread(block: body)
        thread.name = name
        thread.qualityOfService = .utility
        thread.start()
    }
}
