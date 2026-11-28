import Foundation

/// シナリオの終端で向きを戻せなかった iOS デバイスの、次のシナリオの前に縦へ戻す要求(udid 単位)。
/// 入れるのは `ScenarioHost`(子の `scenarioFinished.orientationRestoreFailure` を見た所)・取り出すのは
/// `ProfileWorkerFactory.restoreOrientationBeforeScenario`。戻す先は縦向き(子は元の向きを運ばない。戻せなかった回の
/// 「元」は縦向きで始めた台が大半で、横向きで始めた台は run の開始時の警告が先に言う)
public final class OrientationRestoreRequests: Sendable {
    public static let shared = OrientationRestoreRequests()
    private let udids = LockedValue<Set<String>>([])
    private let failures = LockedValue<[String: Int]>([:])
    public init() {}

    /// 同じ台で戻すのに続けて失敗してよい回数(これに達したら要求を戻さず諦める)。根拠: 失敗の主因は「前面がアプリでなくブリッジが 422 で断る」
    /// ような一時的な状態で、次のシナリオの前(アラートの片付けの後)にもう1回で通ることがある。2回続けて失敗したなら同じ空振りの繰り返しで、
    /// シナリオごとに回転の往復を足すだけ(CLAUDE.md「回復の操作は効いたかを測る・効かなければ繰り返さない」)。尽きたときは失敗の行が「諦めた」と言う
    public static let maxConsecutiveRestoreFailures = 2

    /// 戻せた: 連続の失敗の数を捨てる
    public func restoreSucceeded(udid: String) { failures.withLock { _ = $0.removeValue(forKey: udid) } }

    /// 戻せなかった: 数え、上限に達していなければ要求を戻す(次のシナリオの前にまた試す)。戻り値 = また試すか
    public func restoreFailed(udid: String) -> Bool {
        let count = failures.withLock { (map: inout [String: Int]) -> Int in
            let next = (map[udid] ?? 0) + 1
            map[udid] = next
            return next
        }
        guard count < Self.maxConsecutiveRestoreFailures else { return false }
        request(udid: udid)
        return true
    }
    public func request(udid: String) { udids.withLock { _ = $0.insert(udid) } }
    public func take(udid: String) -> Bool { udids.withLock { $0.remove(udid) != nil } }

    public static func restoredMessage(label: String) -> String {
        "🧹 \(label): the previous scenario could not restore the device's orientation — rotated it back to portrait before this scenario"
    }

    public static func failedMessage(label: String, reason: String, retrying: Bool) -> String {
        "⚠️ \(label): the previous scenario could not restore the device's orientation, and rotating it back to portrait"
            + " before this scenario failed: \(reason)"
            + (retrying ? " (will try again before the next scenario)"
                : " (failed \(maxConsecutiveRestoreFailures) times in a row — not trying again until a scenario ends without restoring it)")
    }
}
