import Foundation

/// シナリオの終端の向きの復元で、実際に撃った戻しの事実を集める箱(結果 JSON の `orientationRestoreFacts`)。包むドライバを通さずに運ぶ。
/// 束ねていない呼び手では何もしない
public enum OrientationRestoreFacts {
    @TaskLocal public static var current: LockedValue<[String]>?

    /// `original` = 最初の回転の前に控えた向き(= 戻す先)・`answered` = ブリッジが答えた向き(nil = 失敗した)
    public static func record(port: UInt16, original: FTOrientation, answered: FTOrientation?) {
        current?.withLock {
            $0.append("bridge port \(port): asked for \(original.rawValue) (the orientation read before the first rotation), "
                + (answered.map { "answered \($0.rawValue)" } ?? "failed"))
        }
    }
}

/// シナリオの終端で向きを戻せなかった iOS デバイスの、次のシナリオの前に縦へ戻す要求(udid 単位)。
/// 入れるのは `ScenarioHost`(子の `scenarioFinished.orientationRestoreFailure` を見た所)・取り出すのは
/// `ProfileWorkerFactory.restoreOrientationBeforeScenario`(次のシナリオの前)と `restoreOrientationAtRunEnd`(ワーカーが
/// レーンを離れるとき。残った要求があれば最後に1回)。戻す先は縦向き(子は元の向きを運ばない。戻せなかった回の
/// 「元」は縦向きで始めた台が大半で、横向きで始めた台は run の開始時の警告が先に言う)
public final class OrientationRestoreRequests: Sendable {
    public static let shared = OrientationRestoreRequests()
    /// 要求の理由。文が測っていない事実を言わないために持つ: 子が scenarioFinished を出さずに終わった台は、
    /// 向きの復元が失敗したと分かっているのではなく、戻したか分からないので戻す側に倒しているだけ
    public enum Cause: Sendable { case restoreFailed, endedWithoutReporting, keptForClass }
    private let udids = LockedValue<[String: Cause]>([:])
    private let failures = LockedValue<[String: Int]>([:])
    public init() {}

    /// 同じ台で戻すのに続けて失敗してよい回数(これに達したら要求を戻さず諦める)。根拠: 失敗の主因は「前面がアプリでなくブリッジが 422 で断る」
    /// ような一時的な状態で、次のシナリオの前(アラートの片付けの後)にもう1回で通ることがある。2回続けて失敗したなら同じ空振りの繰り返しで、
    /// シナリオごとに回転の往復を足すだけ(CLAUDE.md「回復の操作は効いたかを測る・効かなければ繰り返さない」)。尽きたときは失敗の行が「諦めた」と言う
    public static let maxConsecutiveRestoreFailures = 2

    /// 戻せた: 連続の失敗の数を捨てる
    public func restoreSucceeded(udid: String) { failures.withLock { _ = $0.removeValue(forKey: udid) } }

    /// 戻せなかった: 数え、上限に達していなければ要求を戻す(次のシナリオの前にまた試す)。戻り値 = また試すか
    public func restoreFailed(udid: String, cause: Cause = .restoreFailed) -> Bool {
        let count = failures.withLock { (map: inout [String: Int]) -> Int in
            let next = (map[udid] ?? 0) + 1
            map[udid] = next
            return next
        }
        guard count < Self.maxConsecutiveRestoreFailures else { return false }
        request(udid: udid, cause: cause)
        return true
    }
    public func request(udid: String, cause: Cause = .restoreFailed) { udids.withLock { $0[udid] = cause } }
    public func take(udid: String) -> Bool { takeCause(udid: udid) != nil }
    public func takeCause(udid: String) -> Cause? { udids.withLock { $0.removeValue(forKey: udid) } }

    /// run の終わりの最後の1回が失敗したとき: 次のシナリオは無いので要求を戻さず、数も捨てる
    public func endOfRunFailed(udid: String) { failures.withLock { _ = $0.removeValue(forKey: udid) } }

    /// 向きの復元が失敗した理由の文。**接続断の「ブリッジが止まったらしい」の帰属は付けない** —— 復元は home / terminate で
    /// 前面がアプリでなくなった後に撃つので、断りの原因は止まったブリッジとは限らない(XCUITest ブリッジが生きたまま in-app の口が
    /// 閉じていた実測)。アプリの運命が測れている接続断(`appFate`)の文と、その他の失敗(422 など)はそのまま
    public static func reason(for error: Error) -> String {
        if let driverError = error as? DriverError,
           case .bridgeConnectionRefused(let context, let detail) = driverError, context.appFate == nil {
            return "Connection to the driver was refused (nothing listening on the port). Detail: \(detail)"
        }
        return ErrorText.user(error)
    }

    /// シナリオの終端の復元の失敗(子の `scenarioFinished`)の文。`reason` はドライバの対処文(「launchApp で戻せ」等)を含みうるが、
    /// 向きの復元はツールが次のシナリオの前か run の終わりに引き受けるので、従う必要が無いことを添える(失敗の原因は推測しない)
    public static func scenarioEndFailureMessage(reason: String) -> String {
        "failed to restore original orientation: \(reason) — no change to the scenario is needed: the tool rotates the device"
            + " back before the next scenario or at the end of the run, so any advice above to launch or bring back the app does not apply"
    }

    /// 文の主語。`.endedWithoutReporting` は測った事実(報告なしに終わった)だけを言う
    static func subject(_ cause: Cause, previous: Bool) -> String {
        switch cause {
        case .restoreFailed:
            return (previous ? "the previous scenario" : "a scenario") + " could not restore the device's orientation"
        case .endedWithoutReporting:
            return (previous ? "the previous scenario" : "a scenario")
                + " ended without reporting (timeout / crash / interruption), so its orientation is not known"
        case .keptForClass:
            return "a @RunInOrder class that kept the device rotated between its tests has ended"
        }
    }

    public static func restoredMessage(label: String, cause: Cause = .restoreFailed) -> String {
        "🧹 \(label): \(subject(cause, previous: true)) — rotated it back to portrait before this scenario"
    }

    public static func failedMessage(label: String, reason: String, retrying: Bool, cause: Cause = .restoreFailed) -> String {
        "⚠️ \(label): \(subject(cause, previous: true)), and rotating it back to portrait"
            + " before this scenario failed: \(reason)"
            + (retrying ? " (will try again before the next scenario on this device, or when the run ends)"
                : " (failed \(maxConsecutiveRestoreFailures) times in a row — not trying again until a scenario ends without restoring it)")
    }
}

extension OrientationRestoreRequests {
    public static func restoredAtRunEndMessage(label: String, cause: Cause = .restoreFailed) -> String {
        "🧹 \(label): \(subject(cause, previous: false)) — rotated it back to portrait at the end of the run"
    }

    public static func failedAtRunEndMessage(label: String, reason: String, cause: Cause = .restoreFailed) -> String {
        "⚠️ \(label): \(subject(cause, previous: false)), and rotating it back to portrait at the end of"
            + " the run failed: \(reason) (the device may still be in landscape orientation)"
    }

    /// アプリへの `rotate` が失敗したので、XCUITest ブリッジでデバイスの向きだけを戻せた(失敗の理由は言わない = 前面に無い・届かないを分けて測っていない)
    public static func restoredDeviceOrientationMessage(label: String, atRunEnd: Bool, cause: Cause = .restoreFailed) -> String {
        "🧹 \(label): \(subject(cause, previous: !atRunEnd)), and rotating the app back failed, so only the"
            + " device's orientation was rotated back to portrait" + (atRunEnd ? " at the end of the run" : " before this scenario")
    }

    /// 2つ目の理由(デバイスの向きだけを戻す口の失敗)を添える
    public static func withDeviceRotateFailure(_ message: String, reason: String) -> String {
        message + " (rotating only the device's orientation also failed: \(reason))"
    }
}
