import Foundation

/// Android の回転の2設定(`settings system user_rotation` / `accelerometer_rotation`)
public struct AndroidRotationSettings: Equatable, Sendable {
    public let userRotation: Int
    public let accelerometerRotation: Int
    public init(userRotation: Int, accelerometerRotation: Int) {
        self.userRotation = userRotation
        self.accelerometerRotation = accelerometerRotation
    }
}

/// 子が `scenarioFinished` を出さずに終わった(打ち切り・クラッシュ)Android の台へ、回転の設定を run の最初の値へ戻す要求(serial 単位)と、
/// その「最初の値」の控え。子は最初の `rotate(to:)` で控えを取りシナリオの終端で戻すが、横向きのまま打ち切られると戻らず、
/// 次の子が横向きの固定(acc=0)を「元の値」として控えて以後書き戻し続ける。控えはホストが run の最初のシナリオの前に1回だけ取る。
/// 入れるのは `ScenarioHost`(子の終わりを見た所)・取り出すのは `ProfileWorkerFactory.restoreOrientationBeforeScenario` と `restoreOrientationAtRunEnd`
public final class AndroidRotationRestoreRequests: Sendable {
    public static let shared = AndroidRotationRestoreRequests()
    private let baselines = LockedValue<[String: AndroidRotationSettings]>([:])
    private let seen = LockedValue<Set<String>>([])
    private let serials = LockedValue<Set<String>>([])
    private let afterClass = LockedValue<Set<String>>([])
    public init() {}

    /// この serial を初めて見たときだけ true(最初のシナリオの前 = 控えを取る機会)
    public func firstSighting(serial: String) -> Bool { seen.withLock { $0.insert(serial).inserted } }
    public func setBaseline(serial: String, _ settings: AndroidRotationSettings) { baselines.withLock { $0[serial] = settings } }
    public func baseline(serial: String) -> AndroidRotationSettings? { baselines.withLock { $0[serial] } }
    public func request(serial: String) { serials.withLock { _ = $0.insert(serial) } }
    public func take(serial: String) -> Bool { serials.withLock { $0.remove(serial) != nil } }

    /// `@RunInOrder` のクラスの間で向きを持ち越した後の要求(戻す動作は `request` と同じ・文だけ分ける)
    public func requestAfterClass(serial: String) {
        afterClass.withLock { _ = $0.insert(serial) }
        request(serial: serial)
    }
    public func takeAfterClass(serial: String) -> Bool { afterClass.withLock { $0.remove(serial) != nil } }

    public static func restoredMessage(label: String, baseline: AndroidRotationSettings) -> String {
        "🧹 \(label): the previous scenario ended before restoring the rotation settings; restored"
            + " auto-rotate=\(baseline.accelerometerRotation), user_rotation=\(baseline.userRotation)"
    }

    public static func restoredAfterClassMessage(label: String, baseline: AndroidRotationSettings) -> String {
        "🧹 \(label): a @RunInOrder class that kept the device rotated between its tests has ended; restored"
            + " auto-rotate=\(baseline.accelerometerRotation), user_rotation=\(baseline.userRotation)"
    }

    public static func restoredAtRunEndMessage(label: String, baseline: AndroidRotationSettings) -> String {
        "🧹 \(label): the rotation settings differed from the start of the run; restored"
            + " auto-rotate=\(baseline.accelerometerRotation), user_rotation=\(baseline.userRotation) at the end of the run"
    }

    public static func failedMessage(label: String, reason: String) -> String {
        "⚠️ \(label): could not restore the rotation settings the run started with: \(reason)"
    }
}
