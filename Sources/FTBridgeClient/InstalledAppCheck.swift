// autoInstall の差分スキップ判定(iOS シミュレータ)。利用側: BridgeProvisioner(inapp の
// 注入起動前)と ProfileWorkerFactory.installIfNeeded(xcuitest モードの実行前インストール)。

import CryptoKit
import Foundation
import FTCore

public enum InstalledAppCheck {
    /// インストールの照会の上限(秒)。`simulatorInstallVerdict(udid:)` では devicectl → simctl の2段で共有する1つの期限、
    /// 他の呼び手では `simctl get_app_container` 1回ごとの上限。根拠: simctl は正常で約 0.7s・devicectl は 0.16s(実測)。尽きたら simctl を止め、呼び手は「確かめられなかった」として扱う(要インストール・未インストール断定はしない)
    public static let containerQueryTimeoutSeconds: Double = 15

    /// インストール済みアプリがインストールファイル(.app)と同一内容か。simctl install はバンドルを
    /// バイト同一でコピーする(実測)ため、ディレクトリの深比較で「更新の有無」を判定できる。
    /// 深比較は約40MBのバンドルで0.8〜0.9s/ラン掛かるため、検証済みの指紋
    /// (相対パス+サイズ+mtime のハッシュ)を .fleetest/install-check/ にキャッシュし、
    /// ①コンテナ実在(erase 検知)+②ソース側と入っている側の両方の指紋一致 なら深比較をスキップする。
    /// 入っている側も見るのは、控えに触れない経路(ft_install・Xcode・別クローン)の差し替えを拾うため。
    /// 未インストール・比較不能は false(=要インストール)。
    public static func simulatorAppIsCurrent(udid: String, bundleID: String, appPath: String) -> Bool {
        guard let installedPath = installedAppPath(udid: udid, bundleID: bundleID) else { return false }
        return isCurrent(appPath: appPath, installedPath: installedPath,
                         cached: cachedRecord(udid: udid, bundleID: bundleID),
                         store: { storeRecord($0, udid: udid, bundleID: bundleID) })
    }

    static func isCurrent(appPath: String, installedPath: String, cached: String?,
                          store: (String) -> Void) -> Bool {
        let record = verifiedRecord(appPath: appPath, installedPath: installedPath)
        if let record, record == cached { return true }
        let equal = FileManager.default.contentsEqual(atPath: appPath, andPath: installedPath)
        if equal, let record { store(record) }
        return equal
    }

    /// 控えの中身: ソース側の指紋と入っている側の指紋の2行。どちらかが読めなければ nil
    static func verifiedRecord(appPath: String, installedPath: String) -> String? {
        guard let source = bundleFingerprint(appPath: appPath),
              let installed = bundleFingerprint(appPath: installedPath) else { return nil }
        return source + "\n" + installed
    }

    private static func installedAppPath(udid: String, bundleID: String) -> String? {
        guard let container = try? Shell.run(
            ["xcrun", "simctl", "get_app_container", udid, bundleID],
            timeout: containerQueryTimeoutSeconds),
            container.status == 0 else { return nil }
        let path = container.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    /// 判定できなかった理由を持つ(**沈黙させないため**。理由が出ないと、ガードが
    /// 素通ししていることに誰も気付けない —— 受け手側で実際に起きた)
    public enum InstallVerdict: Sendable, Equatable {
        case installed
        case notInstalled
        case unknown(String)
    }

    /// 起動中シミュレータにそのアプリが入っているか。ブリッジ側は未インストールと未起動を
    /// 区別できない(XCUIApplication はどちらも notRunning のまま)ため、ホストが udid で確かめる。
    /// 相関がデバイス**名**なのは `/status` が名前しか返さないため(XCUIBridgeResolver と同じ制約)
    public static func simulatorInstallVerdict(deviceName: String, bundleID: String) -> InstallVerdict {
        let booted = ((try? SimulatorCatalog.devices()) ?? [])
            .filter { $0.booted && !$0.physical && $0.name == deviceName }
        var installedFlags: [Bool] = []
        for device in booted {
            guard let result = try? Shell.run(
                ["xcrun", "simctl", "get_app_container", device.udid, bundleID],
                timeout: containerQueryTimeoutSeconds) else {
                return .unknown("simctl get_app_container failed for \(device.udid)")
            }
            installedFlags.append(result.status == 0)
        }
        return verdict(deviceName: deviceName, installedFlags: installedFlags)
    }

    /// udid が分かっているときの判定(`deviceName:` 版と違い名前の曖昧さが無いので即断定できる)。
    /// run の起動前の検査(`LaunchPreflightDriver.ensureInstalled`)もこれを呼ぶ(判定は1箇所)。順序: CoreSimulator 直叩き(ほぼ0ms)→
    /// devicectl `info apps`(サンドボックスの子は直叩きできない。simctl 0.57 → 0.16 秒・7台同時の中央値 = PT-13)→
    /// devicectl が答えを出せなかったら**種類を問わず** simctl get_app_container(読むだけで副作用が無いので撃ち直してよい)。
    /// **simctl の非ゼロを「入っていない」と読むのは devicectl が「デバイスを知らない」と答えたときだけ**(従来の経路)。
    /// それ以外の devicectl の失敗の後の simctl の非ゼロは `.unknown` —— 落ちかけの Simulator では両方が失敗し、失敗の出力から
    /// 「無い」を作ると入っているアプリを未インストールと断る。**期限は2段で共有する1つ**(段ごとだと最悪2倍待つ)
    public static func simulatorInstallVerdict(udid: String, bundleID: String) -> InstallVerdict {
        simulatorInstallVerdict(udid: udid, bundleID: bundleID, timeout: containerQueryTimeoutSeconds)
    }

    /// `timeout` は2段で共有する期限(テストが短い値で時間切れの経路を通す口)
    static func simulatorInstallVerdict(udid: String, bundleID: String, timeout: Double) -> InstallVerdict {
        let deadline = Date().addingTimeInterval(timeout)
        if let installed = CoreSimAppControl.isInstalled(udid: udid, bundleID: bundleID, timeout: timeout) {
            return installed ? .installed : .notInstalled
        }
        guard deadline.timeIntervalSinceNow > 0 else {
            return .unknown("CoreSimulator did not answer within \(Int(timeout))s whether \(bundleID) is installed on \(udid)")
        }
        // **コマンド形は固定**(`DevicectlPolicy` の許可表と1対1)。`--include-all-apps` を外さない ——
        // 無いと開発者が入れたアプリしか返さず、設定(com.apple.Preferences)等のシステムアプリが0件 = 「入っていない」になる(Xcode 27.2 で実測)
        let devicectlFailure: String
        var unknownDevice = false
        var devicectlTimedOut = false
        do {
            let apps = try Shell.run([
                "xcrun", "devicectl", "device", "info", "apps", "--device", udid, "-q", "--include-all-apps",
                "--bundle-id", bundleID, "--json-output", "-",
            ], timeout: max(0, deadline.timeIntervalSinceNow))
            // 0件と1件はどちらも exit 0。読めなければ入っていないと決めない(simctl へ倒す)
            if apps.status == 0,
               let installed = DevicectlErrorDomains.installedAppCount(fromInfoAppsJSON: apps.output, bundleID: bundleID) {
                return installed ? .installed : .notInstalled
            }
            unknownDevice = apps.status != 0 && DevicectlErrorDomains.indicatesUnknownDevice(apps.output)
            devicectlFailure = apps.status == 0 ? "could not read the app list: \(apps.tail)" : apps.tail
        } catch ShellError.timedOut {
            devicectlTimedOut = true
            devicectlFailure = "timed out"
        } catch {
            devicectlFailure = "\(error)"
        }
        // devicectl の時間切れはここで期限が尽きている(kill の猶予の分だけ過ぎる)ので simctl へ倒れない
        let left = deadline.timeIntervalSinceNow
        guard left > 0 else {
            return .unknown(devicectlTimedOut
                ? "devicectl device info apps did not answer within \(timeout)s for \(udid)"
                : "devicectl device info apps failed (\(devicectlFailure)) and used up the \(timeout)s budget before"
                    + " simctl get_app_container could run for \(udid)")
        }
        guard let result = try? Shell.run(
            ["xcrun", "simctl", "get_app_container", udid, bundleID], timeout: left) else {
            return .unknown("devicectl device info apps failed (\(devicectlFailure)) and simctl get_app_container failed for \(udid)")
        }
        if result.status == 0 { return .installed }
        return unknownDevice ? .notInstalled
            : .unknown("devicectl device info apps failed (\(devicectlFailure)) and simctl get_app_container failed: \(result.tail)")
    }

    /// **同名が複数でも「どれにも入っていない」なら断定できる**(どれが宛先でも未インストール)。
    /// 既定名のシミュレータを2台起動している受け手は珍しくないので、
    /// 「一意に引けたときだけ判定する」では素通りする
    static func verdict(deviceName: String, installedFlags: [Bool]) -> InstallVerdict {
        guard !installedFlags.isEmpty else {
            return .unknown("no booted simulator is named \"\(deviceName)\"")
        }
        if installedFlags.allSatisfy({ $0 == false }) { return .notInstalled }
        if installedFlags.count == 1 { return .installed }
        return .unknown("\(installedFlags.count) booted simulators are named \"\(deviceName)\""
            + " and the app is installed on some of them")
    }

    /// **launch/activate する前に確かめる門(純粋関数)**。MCP(ft_launch)と CLI(`fleetest launch`)の
    /// 2経路が共有する唯一の判定元 ——
    /// **共有するのは判定だけで文言は呼び手ごとに持つ**(CLAUDE.md「判定は1箇所」)。
    ///
    /// `.unknown` を撃ってよいのは Android(未インストールの launch はランナーを道連れにしない)と
    /// iOS の in-app ブリッジ(`XCUIApplication.launch()` を経由しない)だけ —— それ以外
    /// (XCUITest ブリッジ・不明)は危険側として断つ: 未インストールのまま
    /// `XCUIApplication.launch()` を撃つと XCUI が issue を main queue で記録してランナーごと
    /// 落とし、ハンドラは 60 秒でタイムアウトしてブリッジが自壊する(実測)。
    /// springboard は呼び出し元が launch せず参照するだけなので門の外
    public enum LaunchGuardVerdict: Equatable {
        case allow
        case refuse(LaunchRefusalReason)
    }

    public enum LaunchRefusalReason: Equatable {
        case notInstalled
        case unknown(String)
    }

    public static func launchGuard(
        verdict: InstallVerdict, isAndroid: Bool, bridge: String?, bundleID: String
    ) -> LaunchGuardVerdict {
        guard bundleID != "com.apple.springboard" else { return .allow }
        switch verdict {
        case .installed: return .allow
        case .notInstalled: return .refuse(.notInstalled)
        case .unknown(let reason):
            guard !isAndroid, bridge != "inapp" else { return .allow }
            return .refuse(.unknown(reason))
        }
    }

    /// インストール直後に呼ぶと次回以降の深比較をスキップできる(呼ばなくても初回深比較で自己回復)
    public static func recordInstalled(udid: String, bundleID: String, appPath: String) {
        guard let installedPath = installedAppPath(udid: udid, bundleID: bundleID),
              let record = verifiedRecord(appPath: appPath, installedPath: installedPath) else { return }
        storeRecord(record, udid: udid, bundleID: bundleID)
    }

    /// .app の指紋: 全ファイルの(相対パス, サイズ, mtime)を列挙してハッシュ。
    /// バイト読み出しをしないため 40MB バンドルでも数十ms。ビルドし直しは mtime が変わるため検知できる
    private static func bundleFingerprint(appPath: String) -> String? {
        let root = URL(fileURLWithPath: appPath)
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: []) else { return nil }
        var lines: [String] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(
                forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            let rel = url.path.dropFirst(root.path.count)
            let size = values.fileSize ?? 0
            let mtime = values.contentModificationDate?.timeIntervalSince1970 ?? 0
            lines.append("\(rel)\t\(size)\t\(mtime)")
        }
        lines.sort()  // enumerator の順序は保証されないため安定化
        let digest = SHA256.hash(data: Data(lines.joined(separator: "\n").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func cacheURL(udid: String, bundleID: String) -> URL? {
        guard let root = try? RepoRoot.find() else { return nil }
        return root.appendingPathComponent(".fleetest/install-check/\(udid)-\(bundleID).txt")
    }

    private static func cachedRecord(udid: String, bundleID: String) -> String? {
        guard let url = cacheURL(udid: udid, bundleID: bundleID) else { return nil }
        return (try? String(contentsOf: url, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func storeRecord(_ record: String, udid: String, bundleID: String) {
        guard let url = cacheURL(udid: udid, bundleID: bundleID) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? record.write(to: url, atomically: true, encoding: .utf8)
    }
}
