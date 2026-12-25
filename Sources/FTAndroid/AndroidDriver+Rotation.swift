// AndroidDriver+Rotation.swift
// 回転・折りたたみ(ヒンジ)・自動回転の復元(host 側 adb)。
import CryptoKit
import Foundation
import FTBridgeClient
import FTCore
import FTEmulatorGrpc

extension AndroidDriver {
    /// **終了コードを見る**(失敗の出力を既定の 0/1 へ畳むと、`restoreOrientationIfNeeded` が
    /// その偽の値をデバイスへ書き戻す)。"null"(未設定)は成功の出力なので既定へ倒してよい
    private func currentRotationSettings() throws -> (userRotation: Int, accelerometerRotation: Int) {
        let userResult = try adbAnswering(["shell", "settings", "get", "system", "user_rotation"])
        guard userResult.status == 0 else {
            throw DriverError.badResponse(status: Int(userResult.status),
                body: "failed to read user_rotation: \(userResult.tail)")
        }
        let accelResult = try adbAnswering(["shell", "settings", "get", "system", "accelerometer_rotation"])
        guard accelResult.status == 0 else {
            throw DriverError.badResponse(status: Int(accelResult.status),
                body: "failed to read accelerometer_rotation: \(accelResult.tail)")
        }
        let userRotation = Int(userResult.output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let accel = Int(accelResult.output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1
        return (userRotation, accel)
    }

    /// ホスト側の回転の設定の読み書き。読みは終了コードを見る(`currentRotationSettings`)
    public func readRotationSettings() throws -> AndroidRotationSettings {
        let value = try currentRotationSettings()
        return AndroidRotationSettings(userRotation: value.userRotation, accelerometerRotation: value.accelerometerRotation)
    }

    /// **user_rotation を先に**(accelerometer を先に auto へ戻すと傾きが角度を上書きする)。終了コードが非ゼロなら投げる
    public func writeRotationSettings(_ settings: AndroidRotationSettings) throws {
        for (key, value) in [("user_rotation", settings.userRotation), ("accelerometer_rotation", settings.accelerometerRotation)] {
            let result = try adbAnswering(["shell", "settings", "put", "system", key, String(value)])
            guard result.status == 0 else {
                throw DriverError.badResponse(status: Int(result.status), body: "failed to write \(key): \(result.tail)")
            }
        }
    }

    /// 起動に使う `monkey` は終わりに回転の設定を書き換える(固定を解く 1/0→1/1・auto を切る 0/1→0/0・縦へ落とす 1/0→0/0。実測)ので、
    /// 起動の前の両設定を**固定か auto かに関わらず**控える。読めなければ nil(何もしない)
    func rotationSettingsBeforeLaunch() -> (userRotation: Int, accelerometerRotation: Int)? {
        try? currentRotationSettings()
    }

    /// 起動の後に設定が起動前と違っていたら書き戻す(書く値は `rotationRestoreWrites`)。**user_rotation を先に**(rotate(to:) と同じ順)
    func restoreRotationSettings(_ before: (userRotation: Int, accelerometerRotation: Int)?) {
        guard let before, let after = try? currentRotationSettings() else { return }
        for write in Self.rotationRestoreWrites(before: before, after: after) {
            _ = try? adbAnswering(["shell", "settings", "put", "system", write.key, String(write.value)])
        }
    }

    /// 起動の前後の回転設定から、書き戻す値(純粋)。固定(accelerometer_rotation=0)だった端末は**両方の値**を比べる
    /// (accelerometer だけ見ると 1/0→0/0 = 縦へ落ちた形を「解けていない」と読む)。auto だった端末は accelerometer だけ戻す
    /// (auto の user_rotation は OS が決めるので触らない)。同じなら空
    static func rotationRestoreWrites(before: (userRotation: Int, accelerometerRotation: Int),
                                      after: (userRotation: Int, accelerometerRotation: Int)) -> [(key: String, value: Int)] {
        if before.accelerometerRotation == 0 {
            guard after.userRotation != before.userRotation || after.accelerometerRotation != 0 else { return [] }
            return [("user_rotation", before.userRotation), ("accelerometer_rotation", 0)]
        }
        guard after.accelerometerRotation != before.accelerometerRotation else { return [] }
        return [("accelerometer_rotation", before.accelerometerRotation)]
    }

    /// 回転の待ちの安全上限[秒]。**判定には使わない** —— 回れない形(縦専用・ランチャー等の宣言)は
    /// `AndroidDisplayRotation.refusal` で即座に断るので、これを払うのは宣言が回れるのに画面が追いつかない
    /// ときだけ(負荷下の emulator で 5 秒を超えて回り切った実測あり。以前の 5 秒の判定期限はそれを赤にしていた)。
    /// 値は1操作の HTTP 予算(`BridgeClient.Timeout.interaction`)と同じ —— それより長く占有すると、
    /// MCP / ライブ操作の外側の期限(command watchdog 等)に掛かる。尽きたら「宣言は回れる・画面はまだ」と言う
    static let rotationStallCapSeconds: Double = BridgeClient.Timeout.interaction
    /// 宣言による拒否を確定する連続観測回数。前面が切り替わる瞬間の `mLastOrientation` は直前のアプリの
    /// 値が残りうるので、1回の観測では断らない
    static let rotationRefusalConfirmations = 2

    public func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        beginAction()
        if originalRotationSettings == nil {
            originalRotationSettings = try currentRotationSettings()
        }
        let wantsLandscape = orientation != .portrait
        // 書く値は本来の向きで決める(タブレットは本来が横 = 回転 1 が縦。`AndroidDisplayRotation.userRotation`)
        let natural = (try? adbAnswering(["shell", "dumpsys", "window", "displays"]).outputIfSucceeded)
            .flatMap { AndroidDisplayRotation.parse($0).naturalSize }
        _ = try adbAnswering(["shell", "settings", "put", "system", "user_rotation",
                              String(AndroidDisplayRotation.userRotation(wantsLandscape: wantsLandscape, naturalSize: natural))])
        _ = try adbAnswering(["shell", "settings", "put", "system", "accelerometer_rotation", "0"])
        let deadline = Date().addingTimeInterval(Self.rotationStallCapSeconds)
        var refusals = 0
        var lastDisplay = AndroidDisplayRotation.State(requestedOrientation: nil, rotation: nil)
        while Date() < deadline {
            let screen = try await snapshot(bypassingCache: true).screen
            if (screen.width > screen.height) == wantsLandscape { return orientation }
            // 読めなければ判定しない(不明を「回れない」に畳まず待つ側)
            if let dump = try? adbAnswering(["shell", "dumpsys", "window", "displays"]).outputIfSucceeded {
                lastDisplay = AndroidDisplayRotation.parse(dump)
            }
            if let requested = lastDisplay.requestedOrientation,
               let reason = AndroidDisplayRotation.refusal(requestedOrientation: requested,
                                                           rotation: lastDisplay.rotation,
                                                           naturalSize: lastDisplay.naturalSize ?? natural,
                                                           wantsLandscape: wantsLandscape) {
                refusals += 1
                if refusals >= Self.rotationRefusalConfirmations {
                    throw DriverError.badResponse(status: 422, body: "cannot rotate to \(orientation.rawValue): "
                        + reason + ". The rotation fleetest set stays in effect; bring an app that can rotate"
                        + " to the front first")
                }
            } else {
                refusals = 0
            }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        let requested = lastDisplay.requestedOrientation.map(AndroidDisplayRotation.orientationName) ?? "unknown"
        let rotation = lastDisplay.rotation.map(String.init) ?? "unknown"
        let cap = Int(Self.rotationStallCapSeconds)
        throw DriverError.badResponse(status: 422, body: "orientation did not settle to \(orientation.rawValue)"
            + " within \(cap)s although the app in front does not refuse it (requested orientation: \(requested),"
            + " display rotation: \(rotation)). The rotation fleetest set stays in effect, so the screen may still turn")
    }

    /// Emulator のヒンジ角(`emu sensor set hinge-angle0`。折りたたみの AVD だけが持つセンサー)。
    /// 0〜30° = 閉 / 30〜150° = 半開き / 150〜180° = 開(Pixel 9 Pro Fold の AVD の定義)
    static func hingeArguments(degrees: Double) -> [String] {
        let value = degrees == degrees.rounded() ? String(Int(degrees)) : String(format: "%.1f", degrees)
        return ["emu", "sensor", "set", "hinge-angle0", value]
    }

    public func setHingeAngle(degrees: Double) async throws {
        // `adb emu` はローカルのコンソール(`emulator-<port>`)にしか届かないので形で決める(TCP の Emulator も折れない)
        guard serial?.hasPrefix("emulator-") == true else {
            throw DriverError.badResponse(status: 501, body: "folding a physical Android device is not supported"
                + " (fold it by hand); it works on a foldable Android Emulator")
        }
        let result = try adbAnswering(Self.hingeArguments(degrees: degrees))
        // emulator のコンソールは失敗を "KO: …" で返す(adb の終了コードは 0 のまま)
        let answer = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, !answer.hasPrefix("KO") else {
            throw DriverError.badResponse(status: 422, body: "the emulator refused the hinge angle"
                + (answer.isEmpty ? "" : ": \(answer)") + " (is this AVD foldable?)")
        }
    }

    public func foldObservation() async -> FoldObservation? {
        guard let output = try? adbAnswering(["shell", AdbPolicy.foldStateCommand]).outputIfSucceeded else {
            return .unknown("adb did not answer the device_state query")
        }
        return FoldControl.observe(androidDeviceState: output)
    }

    /// 閉じた瞬間に出るロック画面(上にスワイプで続行)を外す。閉じた状態が読めた時点で既に出ている
    /// (Pixel 9 Pro Fold の Emulator で 3/3。`fold_lock_behavior_setting` を変えても出た)。消灯・ロックの判定と解除は
    /// シナリオの前と同じ `wakeIfAsleep`(ロックの信号は topResumedActivity の有無だけ)
    public func continueAfterFold() async {
        guard let serial else { return }
        await AndroidPhysicalDevice.wakeIfAsleep(serial: serial)
    }

    /// 戻した後に読み直し、OS に書き戻されていたら書き直す(回転の途中に書いた auto-rotate=1 を system_server が 0 へ戻すことがある。
    /// 回復の操作は効いたかを直後に測る)。尽きたら戻せなかった事実を投げる(呼び手はシナリオの終端の警告にする)
    public func restoreOrientationIfNeeded() async throws {
        guard let original = originalRotationSettings else { return }
        originalRotationSettings = nil
        try await Self.writeVerifyingRotation(
            AndroidRotationSettings(userRotation: original.userRotation, accelerometerRotation: original.accelerometerRotation),
            write: { try self.writeRotationSettings($0) }, read: { try? self.readRotationSettings() },
            sleep: { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) })
    }

    /// 書く → 待つ → 読み直す、を最大 `rotationRestoreVerifyRetries + 1` 回。読みが `want` と一致すれば終わる
    static func writeVerifyingRotation(_ want: AndroidRotationSettings, write: (AndroidRotationSettings) throws -> Void,
                                       read: () -> AndroidRotationSettings?, sleep: (Double) async throws -> Void) async throws {
        for attempt in 0...rotationRestoreVerifyRetries {
            try write(want)
            try await sleep(rotationRestoreSettleSeconds)
            let now = read()
            if now == want { return }
            if attempt == rotationRestoreVerifyRetries {
                let reads = now.map { "user_rotation=\($0.userRotation), accelerometer_rotation=\($0.accelerometerRotation)" } ?? "unreadable"
                throw DriverError.badResponse(status: 0,
                    body: "the rotation settings could not be restored after \(attempt + 1) writes: wanted"
                        + " user_rotation=\(want.userRotation), accelerometer_rotation=\(want.accelerometerRotation); the device reads \(reads)")
            }
        }
    }

    /// 書いてから読み直すまでの待ち(秒)と書き直しの上限。OS の書き戻しは書いた直後〜数秒の間に起きる(実測 3 秒後の読みで 8/20 が 0/0)ので
    /// 読み直しは 3 秒後。2 回の書き直しは、回転が落ち着いた後の書き込みは戻されなかった(2 秒待ってから書いた 16/16)観測に基づく見込み
    static let rotationRestoreSettleSeconds = 3.0
    static let rotationRestoreVerifyRetries = 2

    /// `restoreAutoRotateIfItWasOn` の判定(純粋。`originalRotationSettings` から決める)
    public enum AutoRotateRestore: Equatable {
        /// 元は auto-rotate(accelerometer_rotation=1)= 控えを書き戻して端末の設定へ返した
        case restored
        /// 元から向きが固定されていた(accelerometer_rotation=0)= 控えを捨て、要求された向きの固定を残した
        case keptExplicitLock
        /// 元は auto-rotate だが、今の向きは端末の本来の向きではない = 戻すと OS がその場で本来の向きへ回すので、
        /// 固定と控えを残した(本来の向きへ回したときに戻す)
        case keptAwayFromNatural
        /// このインスタンスで rotate(to:) を呼んでいない(控えが無い)
        case nothingToRestore
    }

    /// **元が auto-rotate のときだけ戻す**。元から固定されていた端末(前の MCP セッションが横のまま
    /// 切れた後など)で元の `user_rotation` を書き戻すと、**明示された portrait をその場で横へ
    /// 取り消し**ながら「Rotated to portrait」と答える(Pixel 3a で実測 = R1)。
    /// **本来の向きへ回したときだけ戻す**: auto-rotate を戻すと OS は本来の向きへ回す。本来が横のタブレットで portrait の後に戻すと、
    /// 縦の木を返した直後に端末が横へ戻り、返した座標へのタップが画面の外に落ちた(Pixel Tablet 3/3)。
    /// 使うのは MCP の `ft_rotate`(明示の向き = 端末の元の固定より優先)。
    /// シナリオの終わりに端末の状態を丸ごと返す `restoreOrientationIfNeeded` とは意味が違う
    static func autoRotateRestorePlan(
        original: (userRotation: Int, accelerometerRotation: Int)?, settled: FTOrientation,
        naturalSize: AndroidTouchRotation.Size?) -> AutoRotateRestore {
        guard let original else { return .nothingToRestore }
        guard original.accelerometerRotation == 1 else { return .keptExplicitLock }
        // 読めなければ縦が本来の端末とみなす(`AndroidDisplayRotation.userRotation` と同じ既定)
        let naturalIsLandscape = naturalSize.map { $0.width > $0.height } ?? false
        guard (settled != .portrait) == naturalIsLandscape else { return .keptAwayFromNatural }
        return .restored
    }

    public func restoreAutoRotateIfItWasOn(settled: FTOrientation) async throws -> AutoRotateRestore {
        guard originalRotationSettings != nil else { return .nothingToRestore }
        let natural = (try? adbAnswering(["shell", "dumpsys", "window", "displays"]).outputIfSucceeded)
            .flatMap { AndroidDisplayRotation.parse($0).naturalSize }
        let plan = Self.autoRotateRestorePlan(original: originalRotationSettings, settled: settled, naturalSize: natural)
        if plan == .keptAwayFromNatural { return plan }
        guard plan == .restored else {
            originalRotationSettings = nil
            return plan
        }
        try await restoreOrientationIfNeeded()
        return plan
    }
}
