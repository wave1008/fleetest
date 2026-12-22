// XCUITest ランナーの起動待ちを「固定の締切」でなく「進み具合」で切る規則(純粋関数)と、周の間の待ち方。
//
// 再起動直後の xcodebuild(Xcode の初回ロード + 8 並列)は `Test Suite … started` まで実測 138 秒、
// HTTP が上がるのはさらに数十秒後で、固定 180 秒の締切だと**上がる直前に諦めて殺し、次の run が
// また冷えた状態から始める**(2 プロファイル連続で local 8 台全滅した実害)。
// 締切を伸ばすのではなく、ログが伸びている(xcodebuild が仕事をしている)間は待つ。

import FTCore
import Foundation

public enum BridgeStartupWait {
    /// 起動ログに現れる「テスト本体が始まった」印。ここから先は HTTP が数秒で上がるので、
    /// 以後は進み具合で延ばさず、この時刻から `budget` だけ待つ
    public static let suiteStartedMarker = "Test Suite 'All tests' started"

    /// 待ち続けてよいか。
    /// - 印の前: 直近の進み(ログが伸びた時刻。無ければ起動時刻)から `budget` 以内なら待つ
    ///   = 何も伸びないまま `budget` を跨いだら諦める(固定締切と同じ厳しさを「無音」に対して保つ)
    /// - 印の後: 印の時刻から `budget` 以内だけ待つ(動いているのに答えないランナーを永久に待たない)
    public static func shouldKeepWaiting(now: Date, launchedAt: Date, lastProgressAt: Date?,
                                         suiteStartedAt: Date?, budget: TimeInterval) -> Bool {
        let anchor = suiteStartedAt ?? lastProgressAt ?? launchedAt
        return now < anchor.addingTimeInterval(budget)
    }

    /// 待ちの1周の間隔。全プロセスの ps・ログの全文読み・実機の診断はこの周期より細かくしない
    /// (同時に起動する台数ぶん掛け算になる)
    static let cycleInterval: Duration = .seconds(2)
    /// 周の合間に待受の始まりを見る間隔。ランナーは待受の開始から 0.1 秒ほどで /status に答えるので、
    /// この間隔がそのまま検知の遅れになる。撃つのはループバックへの connect 1回だけ
    static let listenPollInterval: Duration = .milliseconds(200)

    /// 周の合間に待受の始まりを見張ってよいか。**直前の /status が接続拒否(誰も居ない)のときだけ** ——
    /// 別のデバイスのランナー・詰まったランナーが待ち受けているポートでは connect が常に通り、間を置かずに回り続ける。
    /// 実機は見張らない(iproxy はランナーが居なくても connect を受ける)
    static func awaitsListener(after statusError: Error?, physical: Bool) -> Bool {
        guard !physical, case DriverError.bridgeConnectionRefused? = statusError else { return false }
        return true
    }

    /// 次の周まで待つ。`isListening` があれば待受が始まった時点で戻る(ready かどうかは呼び手が /status で確かめる)
    static func pauseUntilNextCycle(cycle: Duration = cycleInterval, poll: Duration = listenPollInterval,
                                    isListening: (() -> Bool)?) async throws {
        guard let isListening else { return try await Task.sleep(for: cycle) }
        let clock = ContinuousClock()
        let end = clock.now + cycle
        while !isListening() {
            let left = end - clock.now
            guard left > .zero else { return }
            try await Task.sleep(for: min(poll, left))
        }
    }
}
