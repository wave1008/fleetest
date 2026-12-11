// RunOrchestrator を通らない直指定の経路(`fleetest run --serial/--port` の逐次・`api run` の runDirect)で、
// @RequiresDevice / @ExcludesDevice(DR-237)を適用する入口。呼び手は結果を写すだけにする。
// RunOrchestrator との違い(どちらも台を利用者が名指ししているため):
// - 外れると確定した条件が1つでもあれば、他の条件が読めなくても対象外(fit は「読めない」を先に返す)
// - 読めない条件しか残らなければ赤にせず走らせる(`.unchecked`)= 接続から読めない性質(model 等)で、これまで走っていた組を赤にしない
// dry-run は通さない(台に触らないので全件を構文検査する。`api run` の同じ方針・MCP の ft_dry_run とも揃える)

import Foundation

public enum DirectRunDeviceGate {
    public enum Verdict: Equatable, Sendable {
        case run
        /// 台に合わない(緑・対象外として数える)。reason = `DeviceRequirementGate.conclusion` の文言
        case notApplicable(reason: String)
        /// 台の性質が読めず判定できない。名指しの台なので走らせ、確かめられなかった事実を1行言う。reason = 事実だけ
        case unchecked(reason: String)
    }

    /// 接続から分かる性質だけ(platform・physical)。他は読めなかった = nil。
    /// Android の接続は physical を持たない(`DriverConnection.physical` は iOS の記録だけ)ので、呼び手が
    /// `AndroidPhysicalness.resolve(serial:)`(FTAndroid。serial の形 + TCP なら端末の申告)で決めた値を `androidPhysical` で渡す
    /// `observed` = 呼び手がプロファイルの経路と同じ観測関数で読んだ台の性質(foldable・homeButton・OS・機種)。nil = 読めなかった。
    /// platform・physical が接続から言える値と食い違う観測は採らない(別の台の観測を混ぜない)
    public static func traits(for connection: DriverConnection, androidPhysical: Bool?, observed: DeviceTraits?) -> DeviceTraits {
        let physical = connection.platform == "android" ? (androidPhysical ?? false) : connection.physical
        var result = DeviceTraits(platform: connection.platform, physical: physical)
        if let observed, observed.platform == result.platform, observed.physical == result.physical {
            result.foldable = observed.foldable
            result.homeButton = observed.homeButton
            result.osVersion = observed.osVersion
            result.model = observed.model
        }
        // iOS のモードは載せない(読めなかった)。直指定の接続はプロファイルを通らず mode が常に nil で、
        // `recordedMode` の既定 xcuitest を当てると in-app ブリッジのポートで `.iosMode` を「合わない」と確定してしまう
        return result
    }

    /// 実機かどうかを接続から言えるか。iOS の `--port` は実機の記録(`bridge-<port>.device`)が無いと
    /// physical=false になるが、Simulator の UDID も引けていなければ「Simulator だ」と確定していない。
    /// Android は `androidPhysical` が読めたときだけ(TCP の adb で申告が読めなければ確定していない)
    public static func physicalIsKnown(_ connection: DriverConnection, androidPhysical: Bool?) -> Bool {
        switch connection.platform {
        case "ios": return connection.physical || !(connection.udid ?? "").isEmpty
        case "android": return androidPhysical != nil
        default: return true
        }
    }

    /// 宣言なし・空は常に `.run`(性質を見ない)。`label` は結論の文言に出る台の名前
    public static func verdict(_ requirements: DeviceRequirementSet?, traits: DeviceTraits, label: String,
                               physicalKnown: Bool = true) -> Verdict {
        guard let requirements, !requirements.isEmpty else { return .run }
        func readable(_ c: DeviceCondition) -> Bool {
            physicalKnown || !(c == .physical || c == .virtual)
        }
        // 条件ごとに確かめ、外れると確定したものだけで結論を作る(他の条件の読めなさに引きずられない)
        let unfit = DeviceRequirementSet(
            required: requirements.required.filter { readable($0) && isUnfit(DeviceRequirementSet(required: [$0]), traits) },
            excluded: requirements.excluded.filter { readable($0) && isUnfit(DeviceRequirementSet(excluded: [$0]), traits) })
        if !unfit.isEmpty, case .skipped(let reason)? = DeviceRequirementGate.conclusion(unfit, lanes: [(id: label, traits: traits)]) {
            return .notApplicable(reason: reason)
        }
        var unreadable: [String] = []
        for c in requirements.required + requirements.excluded {
            if !readable(c) {
                if !unreadable.contains("physical") { unreadable.append("physical") }
                continue
            }
            let single = requirements.required.contains(c) ? DeviceRequirementSet(required: [c]) : DeviceRequirementSet(excluded: [c])
            if case .unreadable(let names) = DeviceRequirementMatch.fit(single, traits) {
                for n in names where !unreadable.contains(n) { unreadable.append(n) }
            }
        }
        guard !unreadable.isEmpty else { return .run }
        return .unchecked(reason: "\(label): unreadable (\(unreadable.joined(separator: ", "))) for the declared device conditions")
    }

    /// `androidPhysical` = Android の接続で実機か(`AndroidPhysicalness.resolve`。読めない・iOS は nil)。既定値を置かない = 渡し忘れをコンパイルで止める
    public static func verdict(_ requirements: DeviceRequirementSet?, connection: DriverConnection, androidPhysical: Bool?,
                               observed: DeviceTraits?, label: String) -> Verdict {
        verdict(requirements, traits: traits(for: connection, androidPhysical: androidPhysical, observed: observed), label: label,
                physicalKnown: physicalIsKnown(connection, androidPhysical: androidPhysical))
    }

    private static func isUnfit(_ single: DeviceRequirementSet, _ traits: DeviceTraits) -> Bool {
        if case .unfit = DeviceRequirementMatch.fit(single, traits) { return true }
        return false
    }
}
