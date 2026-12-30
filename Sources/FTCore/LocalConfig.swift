// LocalConfig.swift
// マシンローカル設定(~/.config/fleetest/config.json)。
// デフォルトプロジェクト・実機署名・リモートホスト登録簿・保持容量ポリシーを保持する。
// **「このマシンの名前」は持たない**(名前と機械の身元を1つの値に載せると、
// 名前を変えただけでこの Mac の身元まで変わる)。
// UserDefaults ではなくファイルにするのは、CLI / MCP の複数プロセスで
// ドメインを揃えて共有するため。リポジトリ内 .fleetest/(実行時状態)とも役割を分離する。

import Foundation

public struct LocalConfig: Codable, Sendable, Equatable {
    /// --project 省略時に使うプロジェクト名
    public var defaultProject: String?
    /// 呼び出し側が最後に選択した実行プロファイル名(プロジェクト毎)
    public var lastRunProfile: [String: String]?
    /// iOS 実機用の Apple Developer Team ID(Xcode の自動署名に渡す)。
    /// 実機ブリッジ(Runner/)のビルドにのみ使う。シミュレータでは不要
    public var developmentTeam: String?
    /// iOS 実機ブリッジの bundle id プレフィックス(既定 "com.example")。
    /// 既定のままだと他チームが登録済みの App ID と衝突して自動署名が失敗することがある
    public var bundleIDPrefix: String?
    /// `--host` の論理名 → ssh 実体の登録簿(RR-13)。VSCode 設定
    /// (`fleetest.remote.hosts`)ではなくここに置くのは、①CLI が解決の主体になるため
    /// ②ワークスペース設定でディスパッチ先を差し替えられる余地を消すため(RR-15.2)
    public var remoteHosts: [RemoteHostEntry]?
    /// 自己申告の帰属(認証ではない)。run.json/dispatch.lock に「誰が起動したか」を記す。
    /// 空文字列は未設定と同じ扱い(resolveIssuerId が既定値へフォールバックする)
    public var issuerId: String?
    /// **この機械**の FM 同時実行枠。nil なら `FMCallSlots.defaultConcurrency`。
    /// リモート機のぶんは `remoteHosts[].fmConcurrency` —— **"local" は登録簿の予約名**
    /// (RemoteHostRegistry.validateName)なので、手元だけはここに置く。
    /// 既定と壊れる機械の扱いは FMCallSlots 冒頭
    public var fmConcurrency: Int?
    /// **この機械**の「マシン有効」(設定タブの固定行)。false だけを保存する(nil = 有効)。
    /// リモート機のぶんは `remoteHosts[].enabled`(fmConcurrency と同じ理由でここに置く)
    public var localMachineEnabled: Bool?
    /// ログ・録画・レポート・デバイス添付の保持容量(`fleetest clean` / run 完了時の掃除)。
    /// **既定値はここに持たない** —— 唯一の定義元は `RetentionPolicy` の static。
    /// nil(欄ごと無い)は「全部既定」であって「掃除しない」ではない
    public var retention: RetentionPolicy?
    /// シナリオ実行バイナリのサンドボックス(`ScenarioSandbox`)。**読むのは `ScenarioSandbox.machineSettings` だけ**
    /// —— `XDG_CONFIG_HOME` を無視して実ホームの固定パスから読む(環境変数で別の設定へ向けて枠を緩めさせない)
    public var sandbox: ScenarioSandbox.MachineSettings?
    /// true で `account()` の値をレポート・実行ログ・結果 JSON で `***` に伏せる(`SecretRedactor`)。
    /// nil・false = 伏せない(既定)。**読むのは親の `ScenarioHost.run` だけ**で、子へは `--redact-account-values` で渡す
    public var redactAccountValues: Bool?
    /// ホストの CPU 負荷に応じたステップの減速(`HostLoadPacing`)。nil(欄ごと無い)= 既定で有効・既定の段。
    /// **読むのは親の `ScenarioHost.run` だけ**で、子へは `--host-load-pacing` で渡す
    public var hostLoadPacing: HostLoadPacing?
    /// サービス(compose.yaml)のランタイム設定。**検めて読むのは `ServicesSettings.load` だけ**(未知のキーは誤り)
    public var services: ServicesSettings?
    /// setup/teardown スクリプトの枠(`hooks.writablePaths`)。**検めて読むのは `HooksSettings.load` だけ**(未知のキーは誤り)
    public var hooks: HooksSettings?
    /// false で実機(物理端末)をテストに使わない: 実行から外し(`PhysicalDeviceUse`)、デバイスモニターの一覧からも外す
    /// (`ApiMonitorCommand`)。nil・true = 使う(既定)。保存するのは false だけ(`localMachineEnabled` と同じ)。書くのは `api device-settings`(設定タブ「デバイスモニター」)
    public var usePhysicalDevices: Bool?

    public init(defaultProject: String? = nil,
                lastRunProfile: [String: String]? = nil,
                developmentTeam: String? = nil, bundleIDPrefix: String? = nil,
                remoteHosts: [RemoteHostEntry]? = nil, issuerId: String? = nil,
                fmConcurrency: Int? = nil, localMachineEnabled: Bool? = nil,
                retention: RetentionPolicy? = nil, sandbox: ScenarioSandbox.MachineSettings? = nil,
                redactAccountValues: Bool? = nil, hostLoadPacing: HostLoadPacing? = nil,
                services: ServicesSettings? = nil, hooks: HooksSettings? = nil,
                usePhysicalDevices: Bool? = nil) {
        self.defaultProject = defaultProject
        self.lastRunProfile = lastRunProfile
        self.developmentTeam = developmentTeam
        self.bundleIDPrefix = bundleIDPrefix
        self.remoteHosts = remoteHosts
        self.issuerId = issuerId
        self.fmConcurrency = fmConcurrency
        self.localMachineEnabled = localMachineEnabled
        self.retention = retention
        self.sandbox = sandbox
        self.redactAccountValues = redactAccountValues
        self.hostLoadPacing = hostLoadPacing
        self.services = services
        self.hooks = hooks
        self.usePhysicalDevices = usePhysicalDevices
    }

    /// 実機署名の設定。優先順位: 環境変数 > 設定ファイル。
    /// team が nil なら実機ビルドはできない(呼び出し側が案内を出す)
    public static func codeSigning(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        configURL: URL? = nil
    ) -> (team: String?, bundleIDPrefix: String) {
        let config = load(from: configURL ?? Self.url(environment: environment))
        let team = environment["FT_DEVELOPMENT_TEAM"].flatMap { $0.isEmpty ? nil : $0 }
            ?? config.developmentTeam.flatMap { $0.isEmpty ? nil : $0 }
        let prefix = environment["FT_BUNDLE_ID_PREFIX"].flatMap { $0.isEmpty ? nil : $0 }
            ?? config.bundleIDPrefix.flatMap { $0.isEmpty ? nil : $0 }
            ?? "com.example"
        return (team, prefix)
    }

    /// 自己申告の帰属(認証ではない。RR-15.1 の適合チェックと同じ規律)。
    /// 優先順位: 環境変数 FT_ISSUER > 設定ファイル > USER@hostname(codeSigning と同じ規律)。
    /// FT_ISSUER はリモートディスパッチが子へ発行者を運ぶ口(RemoteShell.remoteRunCommand が
    /// export する)—— ランナー機側で解決すると全員が共有アカウントの同じ値になり、帰属が消える
    public static func resolveIssuerId(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        configURL: URL? = nil
    ) -> String {
        resolveIssuer(environment: environment, configURL: configURL).id
    }

    /// resolveIssuerId と同じ優先順位だが、値が明示設定(FT_ISSUER/config の issuerId)由来か
    /// USER@hostname フォールバックかを併せて返す。RR-18.2: フォールバックはネットワークで
    /// 変わり得るホスト名を含むため、リモートのネームスペース鍵として使うときは
    /// 呼び出し側(resolveLayoutIssuer)が explicit==false のときだけ1回警告する
    public static func resolveIssuer(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        configURL: URL? = nil
    ) -> (id: String, explicit: Bool) {
        if let env = environment["FT_ISSUER"], !env.isEmpty { return (env, true) }
        let config = load(from: configURL ?? Self.url(environment: environment))
        if let issuer = config.issuerId, !issuer.isEmpty { return (issuer, true) }
        return ("\(NSUserName())@\(LocalHostName.current)", false)
    }

    /// 設定ファイルの場所: $XDG_CONFIG_HOME/fleetest/config.json(既定 ~/.config/fleetest/config.json)
    public static func url(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        let base: URL
        if let xdg = environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
            base = URL(fileURLWithPath: xdg)
        } else {
            base = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".config")
        }
        return base.appendingPathComponent("fleetest/config.json")
    }

    /// 読み込み(無い・壊れている場合は空設定)
    public static func load(from url: URL = Self.url()) -> LocalConfig {
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(LocalConfig.self, from: data) else {
            return LocalConfig()
        }
        return config
    }

    /// 設定ファイルが読めない・decode できない(内容が壊れている・型違い)ときのエラー。書き手が空設定で上書きして全設定を失うのを止める
    public struct UnreadableError: Error, LocalizedError, Equatable {
        public let path: String
        public let reason: String
        public var errorDescription: String? {
            "cannot update \(path): the file exists but cannot be read (\(reason)); fix or remove it first (nothing was changed)"
        }
    }

    /// 更新用の読み込み(load → 1欄変更 → save の書き手はこちら)。ファイルが無い・空 → 空設定。
    /// **読めるが decode できない → 投げる**(`load` の空設定で保存すると全設定が消える)。読むだけの呼び手は `load`
    public static func loadForUpdate(from url: URL = Self.url()) throws -> LocalConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return LocalConfig() }
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw UnreadableError(path: url.path, reason: error.localizedDescription)
        }
        if data.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) { return LocalConfig() }
        do { return try JSONDecoder().decode(LocalConfig.self, from: data) } catch {
            throw UnreadableError(path: url.path, reason: String(describing: error))
        }
    }

    /// 書き手の read-modify-write(`loadForUpdate` → 変更 → `save`)を機械全体で直列化する flock(`<config>.lock`)。
    /// 2プロセスが同時に書くと後勝ちで片方の変更が消える。**`body` の中で load から save まで済ませること**
    /// (外で読むと意味が無い)。`enabled: false` は排他なしで素通し(読むだけの経路を同じ関数で書くため)。
    /// ロックを開けない・取れないときは排他なしで続ける(従来どおり。設定の書き込みを止めない)。
    /// ロックファイルは消さない(消すと別の待ち手が別の inode を握って排他が崩れる)
    public static func withUpdateLock<T>(url: URL = Self.url(), enabled: Bool = true,
                                         _ body: () throws -> T) throws -> T {
        guard enabled else { return try body() }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return try body() }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            if errno == EINTR { continue }
            return try body()
        }
        return try body()
    }

    public func save(to url: URL = Self.url()) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // **atomic 必須**: 読み手(FMCallSlots.concurrency → load)は別プロセスから随時読む。
        // 素の write は truncate → 書込の2段なので、途中を読むと decode 失敗 = 空設定へ倒れる
        try Self.keepingUnknownKeys(of: url, in: encoder.encode(self)).write(to: url, options: .atomic)
    }

    /// 型が知らないキー(`sandbox` / `services` / `hooks` の中の書き損じも)は、書き直しても残す。
    /// 落とすと、読む側の「未知のキーは拒否」(`ScenarioSandbox.machineSettings` 等)が次の run で効かなくなる
    private static func keepingUnknownKeys(of url: URL, in encoded: Data) throws -> Data {
        guard let existing = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: existing) as? [String: Any],
              let decoded = try? JSONDecoder().decode(LocalConfig.self, from: existing),
              let known = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? [String: Any],
              case let unknown = unknownKeys(raw, known: known), case let hostExtras = unknownHostKeys(raw, known: known),
              !unknown.isEmpty || !hostExtras.isEmpty,
              let output = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] else { return encoded }
        return try JSONSerialization.data(withJSONObject: addingHostKeys(hostExtras, to: adding(unknown, to: output)),
                                          options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// `raw` にあって、型を通した `known` に無いもの(オブジェクトの中も辿る。配列の中は `unknownHostKeys`)
    private static func unknownKeys(_ raw: [String: Any], known: [String: Any]) -> [String: Any] {
        var unknown: [String: Any] = [:]
        for (key, value) in raw {
            if let knownValue = known[key] {
                if let object = value as? [String: Any], let knownObject = knownValue as? [String: Any] {
                    let inner = unknownKeys(object, known: knownObject)
                    if !inner.isEmpty { unknown[key] = inner }
                }
            } else {
                unknown[key] = value
            }
        }
        return unknown
    }

    /// `remoteHosts` の要素の未知のキー(マシン名ごと)。並びは書き直しで変わるので、位置でなく登録簿の一意の鍵 `machine` で対にする
    /// = 消したマシンの分は残さない
    private static func unknownHostKeys(_ raw: [String: Any], known: [String: Any]) -> [String: [String: Any]] {
        func byMachine(_ object: [String: Any]) -> [String: [String: Any]] {
            let hosts = (object["remoteHosts"] as? [[String: Any]] ?? []).compactMap { host in
                (host["machine"] as? String).map { ($0, host) }
            }
            return Dictionary(hosts, uniquingKeysWith: { first, _ in first })
        }
        let knownHosts = byMachine(known)
        return byMachine(raw).reduce(into: [:]) { result, entry in
            guard let knownHost = knownHosts[entry.key] else { return }
            let extra = unknownKeys(entry.value, known: knownHost)
            if !extra.isEmpty { result[entry.key] = extra }
        }
    }

    private static func addingHostKeys(_ extras: [String: [String: Any]], to output: [String: Any]) -> [String: Any] {
        guard !extras.isEmpty, let hosts = output["remoteHosts"] as? [[String: Any]] else { return output }
        var result = output
        result["remoteHosts"] = hosts.map { host in
            (host["machine"] as? String).flatMap { extras[$0] }.map { adding($0, to: host) } ?? host
        }
        return result
    }

    private static func adding(_ unknown: [String: Any], to output: [String: Any]) -> [String: Any] {
        var result = output
        for (key, value) in unknown {
            if let object = result[key] as? [String: Any], let inner = value as? [String: Any] {
                result[key] = adding(inner, to: object)
            } else if result[key] == nil {
                result[key] = value
            }
        }
        return result
    }

}
