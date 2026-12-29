// コンテナランタイム(Docker / Apple Container)の解決と、ランタイムの CLI を撃つ共通部品(RR-17)。
// 選び方・接続先の制約・最低版の門はここだけが持つ。ランタイムの argv は FTServices の RuntimeCommands が作る。

import FTCore
import FTServices
import Foundation

/// サービス(compose.yaml)の失敗。**記録するのはフェーズと事実だけ**(原因の分類は置かない。
/// アプリの初期化の不具合による healthcheck の失敗も同じ顔をする)。
struct ServicesError: Error, LocalizedError, Equatable {
    enum Phase: String, Sendable {
        case check, lock, pull, build, network, start, wait, teardown
    }

    let phase: Phase
    let detail: String
    /// コンテナのログの末尾(あれば)。
    var logTail: String? = nil

    /// run の外(`services status` 等)で見せる形 = 「シナリオは走らなかった」を付けない
    var shortDescription: String {
        var text = "services: \(detail) (phase: \(phase.rawValue))"
        if let logTail, !logTail.isEmpty {
            text += "; last log lines: " + logTail.split(separator: "\n").joined(separator: " | ")
        }
        return text
    }

    /// run の中の失敗 = `RunHookError` と同じく「シナリオは1本も走らなかった」を添える
    var errorDescription: String? { shortDescription + " — no scenario was run" }
}

struct LocatedRuntime: Sendable, Equatable {
    let kind: ServiceRuntime
    /// 絶対パス。
    let executable: String
    /// docker: unix ソケットの実体パス / apple: "apple"。
    let endpoint: String
}

/// ランタイムの CLI の1回ぶんの結果。`Shell.run` は非ゼロで投げないので、成功は `succeeded` で見る。
struct RuntimeCLIResult: Sendable {
    let status: Int32
    let output: String
    let timedOut: Bool
    var succeeded: Bool { status == 0 && !timedOut }
    var trimmed: String { output.trimmingCharacters(in: .whitespacesAndNewlines) }
    func tail(lines: Int) -> String {
        output.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines).joined(separator: "\n")
    }
}

/// 解決したランタイムの CLI を撃つ口。**子の環境は制御変数だけを足す**(`/usr/bin/env` 経由なので先頭に NAME=VALUE。
/// サービスへ渡す環境は親専用の env-file だけで、ここには載せない)。
struct RuntimeCLI: Sendable {
    let runtime: LocatedRuntime
    /// "NAME=VALUE" の並び。
    let controlEnvironment: [String]

    /// 短い CLI(inspect / ps / network 等)の上限(秒)。実測はミリ秒〜1秒台で、刺さるのはデーモンの凍結だけ。
    /// 尽きたとき = 子を落として失敗として扱う(`LocalDispatchLock.commandTimeoutSeconds` と同じ規律)。
    static let shortCommandTimeoutSeconds: Double = 60

    /// `dockerConfigDirectory` は fleetest 専有の `DOCKER_CONFIG`(Docker だけ)。
    init(runtime: LocatedRuntime, dockerConfigDirectory: URL? = nil,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.runtime = runtime
        var env: [String] = []
        if runtime.kind == .docker {
            // 接続先を解決時の実体に固定する(DOCKER_HOST / context が後から変わっても同じデーモンに撃つ)
            env.append("DOCKER_HOST=unix://" + runtime.endpoint)
            if let dockerConfigDirectory { env.append("DOCKER_CONFIG=" + dockerConfigDirectory.path) }
            // docker CLI は config.json の credsStore(`docker-credential-osxkeychain` 等)を **PATH から** 起こす。
            // ヘルパーは docker と同じ置き場(Rancher = ~/.rd/bin・Docker Desktop = /usr/local/bin)に居るが、ssh 越しの
            // 非対話 PATH には無い → 公開イメージの pull まで "executable file not found" で落ちた(M1Ultra の実測)。
            // docker の置き場を PATH の先頭に足す(子プロセスの非対話 PATH の補正 = CLAUDE.md の規律)
            env.append("PATH=" + Self.pathWithExecutableDirectory(runtime.executable, environment: environment))
        }
        self.controlEnvironment = env
    }

    /// 実行ファイルの置き場を PATH の先頭に(重複は除く)。
    static func pathWithExecutableDirectory(_ executable: String, environment: [String: String]) -> String {
        let directory = (executable as NSString).deletingLastPathComponent
        let current = (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { !$0.isEmpty }
        guard !directory.isEmpty else { return current.joined(separator: ":") }
        return ([directory] + current.filter { $0 != directory }).joined(separator: ":")
    }

    var isDocker: Bool { runtime.kind == .docker }
    var commands: RuntimeCmds { RuntimeCmds(isDocker: isDocker) }

    func argv(_ args: [String]) -> [String] { controlEnvironment + [runtime.executable] + args }

    func run(_ args: [String], timeout: Double? = RuntimeCLI.shortCommandTimeoutSeconds) -> RuntimeCLIResult {
        do {
            let result = try Shell.run(argv(args), timeout: timeout)
            return RuntimeCLIResult(status: result.status, output: result.output, timedOut: false)
        } catch let ShellError.timedOut(_, seconds) {
            return RuntimeCLIResult(status: -1, output: "timed out after \(Int(seconds))s", timedOut: true)
        } catch {
            return RuntimeCLIResult(status: -1, output: "\(error)", timedOut: false)
        }
    }
}

/// 同名の関数を2つのランタイムから選ぶ。argv の中身は FTServices(純粋)。
struct RuntimeCmds: Sendable {
    let isDocker: Bool

    func networkCreate(_ name: String) -> [String] {
        isDocker ? DockerCommands.networkCreate(name: name) : AppleContainerCommands.networkCreate(name: name)
    }
    /// Docker だけ(中継の外側)。
    func networkCreateEgress(_ name: String) -> [String] { DockerCommands.networkCreateEgress(name: name) }
    func networkRemove(_ name: String) -> [String] {
        isDocker ? DockerCommands.networkRemove(name: name) : AppleContainerCommands.networkRemove(name: name)
    }
    func networkConnect(name: String, container: String, alias: String?) -> [String] {
        DockerCommands.networkConnect(name: name, container: container, alias: alias)
    }
    func volumeCreate(_ name: String) -> [String] {
        isDocker ? DockerCommands.volumeCreate(name: name) : AppleContainerCommands.volumeCreate(name: name)
    }
    func volumeRemove(_ name: String) -> [String] {
        isDocker ? DockerCommands.volumeRemove(name: name) : AppleContainerCommands.volumeRemove(name: name)
    }
    func volumeInspect(_ name: String) -> [String] { ["volume", "inspect", name] }
    /// JSON が返る(Docker は `IPAM.Config[]`、Apple は `status`)。読み方は `RuntimeListing.networkAddresses`
    func networkInspect(_ name: String) -> [String] { ["network", "inspect", name] }
    /// UDP の経路の確認用のエコー(Docker は中継が転送するので公開しない・Apple は自分で 127.0.0.1 へ公開する)
    func echoRun(_ plan: UDPCheckPlan, network: String) -> [String] {
        isDocker ? DockerCommands.echoRun(plan: plan, network: network) : AppleContainerCommands.echoRun(plan: plan, network: network)
    }
    func imageInspectID(_ ref: String) -> [String] {
        isDocker ? DockerCommands.imageInspectID(ref: ref) : AppleContainerCommands.imageInspectID(ref: ref)
    }
    /// ラベルの読み取り用(JSON 全体。ラベルは再帰探索で拾う)。
    func imageInspectJSON(_ ref: String) -> [String] { ["image", "inspect", ref] }
    func imageLoad(_ file: String) -> [String] {
        isDocker ? DockerCommands.imageLoad(file: file) : AppleContainerCommands.imageLoad(file: file)
    }
    func imagePull(_ ref: String, platform: String?) -> [String] {
        isDocker ? DockerCommands.imagePull(ref: ref, platform: platform)
            : AppleContainerCommands.imagePull(ref: ref, platform: platform)
    }
    func imageBuild(context: String, dockerfile: String, tag: String, args: [String: String] = [:],
                    target: String? = nil, platform: String? = nil, labels: [String: String] = [:],
                    network: String? = nil) -> [String] {
        isDocker
            ? DockerCommands.imageBuild(context: context, dockerfile: dockerfile, tag: tag, args: args,
                                        target: target, platform: platform, labels: labels, network: network)
            // Apple Container の `network` は検査が先に断る(切るオプションが無い)
            : AppleContainerCommands.imageBuild(context: context, dockerfile: dockerfile, tag: tag, args: args,
                                                target: target, platform: platform, labels: labels)
    }
    func containerRun(launch: ContainerLaunch, image: String, envFile: String, hostsFile: String?, detached: Bool) -> [String] {
        isDocker
            ? DockerCommands.containerRun(launch: launch, image: image, envFile: envFile, hostsFile: hostsFile, detached: detached)
            : AppleContainerCommands.containerRun(launch: launch, image: image, envFile: envFile, hostsFile: hostsFile, detached: detached)
    }
    /// Docker だけ(Apple は1ネットワークなのでつなぐ段が無く `run -d`)。
    func containerCreate(launch: ContainerLaunch, image: String, envFile: String) -> [String] {
        DockerCommands.containerCreate(launch: launch, image: image, envFile: envFile)
    }
    func relayCreate(_ plan: RelayPlan) -> [String] { DockerCommands.relayCreate(plan: plan) }
    func containerStart(_ name: String) -> [String] {
        isDocker ? DockerCommands.containerStart(name: name) : AppleContainerCommands.containerStart(name: name)
    }
    func containerStop(_ name: String, timeoutSeconds: Int) -> [String] {
        isDocker
            ? DockerCommands.containerStop(name: name, timeoutSeconds: timeoutSeconds)
            : AppleContainerCommands.containerStop(name: name, timeoutSeconds: timeoutSeconds)
    }
    func containerRemove(_ name: String) -> [String] {
        isDocker ? DockerCommands.containerRemove(name: name) : AppleContainerCommands.containerRemove(name: name)
    }
    func containerExec(_ name: String, argv: [String], clearing: [String] = []) -> [String] {
        isDocker ? DockerCommands.containerExec(name: name, argv: argv, clearing: clearing)
            : AppleContainerCommands.containerExec(name: name, argv: argv, clearing: clearing)
    }
    func containerLogs(_ name: String, tail: Int) -> [String] {
        isDocker ? DockerCommands.containerLogs(name: name, tail: tail) : AppleContainerCommands.containerLogs(name: name, tail: tail)
    }
    func containerInspect(_ name: String) -> [String] {
        isDocker ? DockerCommands.containerInspect(name: name) : AppleContainerCommands.containerInspect(name: name)
    }

    // 一覧(接頭辞での絞り込みは呼び手が名前で行う。relay とエコーはラベルを持たないのでラベルの絞り込みは使わない)
    var listContainers: [String] {
        isDocker ? ["ps", "-a", "--format", "{{.ID}}\t{{.Names}}"] : AppleContainerCommands.listByPrefix(prefix: "")
    }
    var listNetworks: [String] {
        isDocker ? ["network", "ls", "--format", "{{.ID}}\t{{.Name}}"] : ["network", "list", "--format", "json"]
    }
    var listVolumes: [String] {
        isDocker ? ["volume", "ls", "--format", "{{.Name}}\t{{.Name}}"] : ["volume", "list", "--format", "json"]
    }
    /// 大きさ(`ServicesSizes`)。Docker は一覧に大きさが載る・Apple は inspect と同じ JSON の variants の size
    var imageListWithSizes: [String] { isDocker ? DockerCommands.imageListWithSizes : AppleContainerCommands.imageListJSON }
    /// Docker だけ(ボリュームの大きさは `system df -v` にしか無い)
    var systemDiskUsageJSON: [String] { DockerCommands.systemDiskUsageJSON }
}

/// 一覧の出力から (id, name) を取り出す。Docker は TSV。Apple は JSON で、`ls` / `network list` / `volume list` とも
/// `[{configuration: {…}, id}]`(コンテナは `configuration.id`、ネットワークとボリュームは `id` が名前。1.1.0 の実データ)。
enum RuntimeListing {
    /// nil = 読めない(Apple の JSON でない・名前の取れない項目がある)。空の一覧と混ぜると「資源は無い」になり控えを消す
    static func parse(_ output: String, isDocker: Bool) -> [(id: String, name: String)]? {
        if isDocker {
            return output.split(separator: "\n").compactMap { line in
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 2, !parts[1].isEmpty else { return nil }
                return (parts[0], parts[1])
            }
        }
        guard let data = output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let items = (json as? [Any]) ?? [json]
        let parsed: [(id: String, name: String)] = items.compactMap { item in
            guard let object = item as? [String: Any] else { return nil }
            let configuration = object["configuration"] as? [String: Any]
            let name = (configuration?["id"] as? String) ?? (object["id"] as? String)
                ?? (object["name"] as? String) ?? (configuration?["name"] as? String)
            guard let name, !name.isEmpty else { return nil }
            return (name, name)
        }
        return parsed.count == items.count ? parsed : nil
    }

    /// 接頭辞の資源か。内部ネットワークは接頭辞そのもの・ほかは "<接頭辞>-" で始まる。
    static func belongs(_ name: String, prefix: String) -> Bool {
        name == prefix || name.hasPrefix(prefix + "-")
    }

    /// JSON 木の中から、キーが一致する文字列の値を最初に1つ返す(ラベル・アドレス・状態の取り出し)。
    static func firstString(forKey key: String, in json: Any) -> String? {
        if let object = json as? [String: Any] {
            if let value = object[key] as? String { return value }
            for (_, child) in object.sorted(by: { $0.key < $1.key }) {
                if let found = firstString(forKey: key, in: child) { return found }
            }
        } else if let array = json as? [Any] {
            for child in array {
                if let found = firstString(forKey: key, in: child) { return found }
            }
        }
        return nil
    }

    struct ContainerStateFact: Equatable {
        var exited: Bool
        /// 終了したときだけ。Apple Container の `inspect` は終了コードを持たない(1.1.0 の実データ)= nil
        var exitCode: Int32?
    }

    /// `inspect` の JSON(配列1件)。Docker: `State.Status`(exited / dead = 終了)と `State.ExitCode`。
    /// Apple: `status.state`(running / stopped)。形が違えば nil(呼び手は次の周で読み直す)。
    static func containerState(json: Any, isDocker: Bool) -> ContainerStateFact? {
        guard let object = (json as? [Any])?.first as? [String: Any] else { return nil }
        if isDocker {
            guard let state = object["State"] as? [String: Any], let status = state["Status"] as? String else { return nil }
            let exited = status == "exited" || status == "dead"
            return ContainerStateFact(exited: exited, exitCode: exited ? (state["ExitCode"] as? Int).map { Int32($0) } : nil)
        }
        guard let status = object["status"] as? [String: Any], let state = status["state"] as? String else { return nil }
        return ContainerStateFact(exited: state == "stopped", exitCode: nil)
    }

    struct NetworkAddresses: Equatable {
        /// 数値アドレス(接頭辞長なし)
        var gateway: String?
        /// CIDR(`192.168.64.0/24`)
        var subnet: String?
    }

    /// `network inspect` の JSON(配列1件)。Docker: `IPAM.Config[0].Gateway` / `.Subnet`。Apple: `status.ipv4Gateway` / `status.ipv4Subnet`
    /// (1.1.0 の `network list --format json` と同じ形)。形が違えば nil
    static func networkAddresses(json: Any, isDocker: Bool) -> NetworkAddresses? {
        guard let object = (json as? [Any])?.first as? [String: Any] else { return nil }
        if isDocker {
            guard let ipam = object["IPAM"] as? [String: Any],
                  let config = (ipam["Config"] as? [[String: Any]])?.first else { return nil }
            return NetworkAddresses(gateway: (config["Gateway"] as? String).map { String($0.split(separator: "/").first ?? Substring($0)) },
                                    subnet: config["Subnet"] as? String)
        }
        guard let status = object["status"] as? [String: Any] else { return nil }
        return NetworkAddresses(gateway: status["ipv4Gateway"] as? String, subnet: status["ipv4Subnet"] as? String)
    }

    /// Apple の `inspect`: `status.networks[].ipv4Address`(`192.168.64.4/24` の形。接頭辞長は落とす)。
    /// 未割り当て(`networks` が空)なら nil。
    static func appleAddress(json: Any) -> String? {
        guard let object = (json as? [Any])?.first as? [String: Any],
              let status = object["status"] as? [String: Any],
              let networks = status["networks"] as? [[String: Any]] else { return nil }
        for network in networks {
            if let raw = network["ipv4Address"] as? String, !raw.isEmpty {
                return String(raw.split(separator: "/").first ?? Substring(raw))
            }
        }
        return nil
    }

    /// `image inspect` の JSON が `platform`(`os/arch[/variant]`)の版を持つか。nil = 読めない(os と architecture の組が
    /// 1つも無い・`platform` に arch が無い)。Docker は `Os` / `Architecture`・Apple は `platform.os` / `.architecture` なので
    /// 大文字小文字を無視して拾う。variant は比べない
    static func hasPlatform(json: Any, platform: String) -> Bool? {
        // compose.yaml は `uname -m` の綴りも受け、inspect は Go の綴りで返す
        func arch(_ name: String) -> String { ["x86_64": "amd64", "aarch64": "arm64"][name] ?? name }
        let parts = platform.lowercased().split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        var found: [(os: String, arch: String)] = []
        func walk(_ value: Any) {
            if let object = value as? [String: Any] {
                var lowered: [String: Any] = [:]
                for (key, child) in object { lowered[key.lowercased()] = child }
                if let os = lowered["os"] as? String, let arch = lowered["architecture"] as? String {
                    found.append((os.lowercased(), arch.lowercased()))
                }
                for child in object.values { walk(child) }
            } else if let array = value as? [Any] {
                array.forEach(walk)
            }
        }
        walk(json)
        guard !found.isEmpty else { return nil }
        return found.contains { $0.os == parts[0] && arch($0.arch) == arch(parts[1]) }
    }

    static func decodeJSON(_ output: String) -> Any? {
        guard let data = output.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}

enum ServicesRuntimeLocator {
    /// 根拠: RR-17 の実測の版(container 1.1.0)。若い CLI で `inspect` の JSON の形が変わりうるので下を許さない。
    /// 落ちたらそこで上げる(`BridgeContractTests` と同じ運用)。
    static let minimumAppleContainerVersion = "1.1.0"

    /// `docker info` / `container ls` の上限(秒)。健全なデーモンは1秒未満で返る。
    /// 尽きたとき = そのランタイムは「使えない」(理由に「timed out」と出す)。
    static let probeTimeoutSeconds: Double = 20

    /// `container system start` の上限(秒)。CLI 側の `--timeout` を 60 にして、その外側に余裕を足す。
    static let appleStartTimeoutSeconds: Double = 60
    private static let appleStartShellTimeoutSeconds: Double = 90

    /// 自動(`runtime` 未設定)で Apple の常駐サービスを起こすのは **Docker が使えないときだけ**(起こした上で「両方使える」と
    /// 断るのは無駄で、探すためだけに機械の状態を変える)。明示なら設定どおり。`allowStart` false(`services status`)は常に起こさない。
    static func mayStartApple(explicit: Bool, dockerUsable: Bool, allowStart: Bool) -> Bool {
        allowStart && (explicit || !dockerUsable)
    }

    /// 探す順は Docker → Apple(`mayStartApple` が Docker の結果を見る)。
    static func locate(
        settings: ServicesSettings?,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        allowStart: Bool = true,
        log: (String) -> Void
    ) throws -> LocatedRuntime {
        let wanted: [ServiceRuntime]
        switch settings?.runtime {
        case .docker?: wanted = [.docker]
        case .apple?: wanted = [.apple]
        case nil: wanted = [.docker, .apple]
        }
        let explicit = settings?.runtime != nil

        var usable: [LocatedRuntime] = []
        var reasons: [(ServiceRuntime, String)] = []
        for kind in wanted {
            do {
                let found = try kind == .docker
                    ? probeDocker(environment: environment)
                    : probeApple(environment: environment,
                                 allowStart: mayStartApple(explicit: explicit, dockerUsable: !usable.isEmpty, allowStart: allowStart),
                                 log: log)
                usable.append(found)
            } catch let error as ServicesError {
                if explicit { throw error }
                reasons.append((kind, error.detail))
            }
        }
        if usable.count == 1, let only = usable.first {
            log("→ services: runtime \(only.kind.rawValue) (\(only.executable))")
            return only
        }
        let configPath = LocalConfig.url().path
        if usable.isEmpty {
            let lines = reasons.map { "\($0.0 == .docker ? "Docker" : "Apple Container"): \($0.1)" }
            throw ServicesError(
                phase: .check,
                detail: "no container runtime is usable — " + lines.joined(separator: "; ")
                    + ". Install and start Docker (or Rancher Desktop) or Apple Container;"
                    + " set \"services\": {\"runtime\": \"docker\" | \"apple\"} in \(configPath) to name one")
        }
        throw ServicesError(
            phase: .check,
            detail: "both Docker and Apple Container are usable; fleetest does not pick one silently."
                + " Set \"services\": {\"runtime\": \"docker\" | \"apple\"} in \(configPath)")
    }

    // MARK: - 候補の探索

    static func dockerCandidates(environment: [String: String], home: String = NSHomeDirectory()) -> [String] {
        let fixed = [
            home + "/.rd/bin/docker", "/usr/local/bin/docker", "/opt/homebrew/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
        ]
        return existingExecutables(named: "docker", fixed: fixed, environment: environment)
    }

    static func appleCandidates(environment: [String: String]) -> [String] {
        existingExecutables(named: "container", fixed: ["/opt/homebrew/bin/container", "/usr/local/bin/container"],
                            environment: environment)
    }

    /// PATH の順 → 固定の置き場の順。重複は除く。
    static func existingExecutables(named name: String, fixed: [String], environment: [String: String]) -> [String] {
        let pathDirs = (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { !$0.isEmpty }
        var seen = Set<String>()
        var result: [String] = []
        for path in pathDirs.map({ $0 + "/" + name }) + fixed
        where FileManager.default.isExecutableFile(atPath: path) && seen.insert(path).inserted {
            result.append(path)
        }
        return result
    }

    /// 解決済みの控え(ランタイム名)から実行ファイルだけを引く(デーモンには触らない)。
    static func executable(for kind: ServiceRuntime, environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        (kind == .docker ? dockerCandidates(environment: environment) : appleCandidates(environment: environment)).first
    }

    // MARK: - Docker

    private static func probeDocker(environment: [String: String]) throws -> LocatedRuntime {
        let candidates = dockerCandidates(environment: environment)
        guard !candidates.isEmpty else {
            throw ServicesError(phase: .check, detail: "the docker CLI was not found (looked in PATH, ~/.rd/bin, /usr/local/bin, /opt/homebrew/bin, Docker.app)")
        }
        var lastFailure = "the docker daemon did not answer"
        for exe in candidates {
            let info = run([exe, "info", "--format", "{{.ServerVersion}}"], timeout: probeTimeoutSeconds)
            guard info.succeeded, !info.trimmed.isEmpty else {
                lastFailure = info.timedOut ? "`docker info` timed out after \(Int(probeTimeoutSeconds))s"
                    : "`docker info` failed (exit \(info.status)): \(info.tail(lines: 3))"
                continue
            }
            let host = try dockerHost(executable: exe, environment: environment)
            return LocatedRuntime(kind: .docker, executable: exe, endpoint: try unixSocketPath(host))
        }
        throw ServicesError(phase: .check, detail: lastFailure)
    }

    /// `DOCKER_HOST` があればそれ・無ければ現在の context の接続先。
    private static func dockerHost(executable: String, environment: [String: String]) throws -> String {
        if let host = environment["DOCKER_HOST"], !host.isEmpty { return host }
        let context = run([executable, "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"],
                          timeout: probeTimeoutSeconds)
        guard context.succeeded, !context.trimmed.isEmpty else {
            throw ServicesError(phase: .check, detail: "cannot read the docker context endpoint (`docker context inspect` exit \(context.status)): \(context.tail(lines: 3))")
        }
        return context.trimmed
    }

    /// **この Mac の unix ソケットだけ**: bind の元のパスも公開ポートもそのホストのものになるので、
    /// tcp:// や ssh:// では実体パスの検査と 127.0.0.1 への到達の判断が成り立たない。
    static func unixSocketPath(_ host: String) throws -> String {
        guard host.hasPrefix("unix://") else {
            throw ServicesError(phase: .check, detail: "the docker endpoint is \(host), but only a unix socket on this Mac is supported (a remote or TCP daemon would make bind mounts and published ports refer to another host)")
        }
        let raw = String(host.dropFirst("unix://".count))
        guard raw.hasPrefix("/") else {
            throw ServicesError(phase: .check, detail: "the docker endpoint \(host) is not an absolute unix socket path")
        }
        return ServicesFacts.realPath(raw) ?? raw
    }

    // MARK: - Apple Container

    private static func probeApple(environment: [String: String], allowStart: Bool, log: (String) -> Void) throws -> LocatedRuntime {
        guard let exe = appleCandidates(environment: environment).first else {
            throw ServicesError(phase: .check, detail: "the container CLI was not found (looked in PATH, /opt/homebrew/bin, /usr/local/bin)")
        }
        let version = run([exe, "--version"], timeout: probeTimeoutSeconds)
        guard version.succeeded, let parsed = parseVersion(version.output) else {
            throw ServicesError(phase: .check, detail: "cannot read the container CLI version (`container --version` exit \(version.status)): \(version.tail(lines: 2))")
        }
        guard let minimum = parseVersion(minimumAppleContainerVersion), isVersion(parsed, atLeast: minimum) else {
            throw ServicesError(phase: .check, detail: "container CLI \(parsed.map(String.init).joined(separator: ".")) is older than the supported \(minimumAppleContainerVersion); update Apple Container")
        }
        let firstProbe = appleAPIProbe(executable: exe)
        if firstProbe.succeeded {
            noteStatusDisagreement(executable: exe, log: log)
            return LocatedRuntime(kind: .apple, executable: exe, endpoint: "apple")
        }
        guard allowStart else {
            throw ServicesError(phase: .check, detail: "the container system service is not running"
                + " (\(outputFact("container ls", firstProbe)))"
                + (appleDomainNote(appleAPIServerRegistration()).map { "; \($0)" } ?? ""))
        }
        // カーネルが導入済みなら起動する。未導入だと `--disable-kernel-install` は対話に入らず失敗する
        log("→ services: starting the container system service")
        let start = run([exe, "system", "start", "--disable-kernel-install", "--timeout", String(Int(appleStartTimeoutSeconds))],
                        timeout: appleStartShellTimeoutSeconds)
        let probe = start.succeeded ? appleAPIProbe(executable: exe) : nil
        guard let probe, probe.succeeded else {
            // start が 0 でも API が答えないことがある(launchd の登録先の食い違い等)ので、問い合わせの答えも事実として載せる
            let probeFact = probe.map { "; after starting, \(outputFact("container ls", $0))" } ?? ""
            let domainNote = appleDomainNote(appleAPIServerRegistration()).map { "; \($0)" } ?? ""
            throw ServicesError(phase: .check, detail: "the container system service is not running and could not be started"
                + " (\(outputFact("container system start", start, lines: 3)))\(probeFact)\(domainNote); if the Linux kernel is not installed yet,"
                + " run `container system start --enable-kernel-install` once")
        }
        noteStatusDisagreement(executable: exe, log: log)
        return LocatedRuntime(kind: .apple, executable: exe, endpoint: "apple")
    }

    /// Apple の常駐サービスが使えるか = **API が答えるか**(`services` が実際に撃つ一覧の問い合わせ)。
    /// `container system status` の終了コードで判定しない: start が apiserver を launchd の user ドメインへ登録すると、
    /// status / stop は gui ドメインだけを見て「unregistered」(exit 1)と答えるが API は答える(container 1.7.1 の受け手の報告)。
    /// 常駐サービスが居ないときこの一覧は exit 1(XPC の接続エラー)で、自分で起こさない(1.1.0 で実測)
    static func appleAPIAnswers(executable: String) -> Bool { appleAPIProbe(executable: executable).succeeded }

    private static func appleAPIProbe(executable: String) -> RuntimeCLIResult {
        run([executable] + AppleContainerCommands.listByPrefix(prefix: ""), timeout: probeTimeoutSeconds)
    }

    /// 1行の detail に載せる CLI の出力。`container ls` の失敗は「Error: ...(原因)」+「Ensure ... `container system start`」の
    /// 2行(1.1.0 で実測)なので末尾2行を取る(1行だと原因が落ちる)。空なら括弧ごと省く
    static func outputFact(_ command: String, _ result: RuntimeCLIResult, lines: Int = 2) -> String {
        let text = result.tail(lines: lines).replacingOccurrences(of: "\n", with: " ")
        return "`\(command)` exit \(result.status)" + (text.isEmpty ? "" : ": \(text)")
    }

    /// API は答えるのに status が「動いていない」と言うときだけ、事実を1行出す(使う判断は変えない)。
    /// 食い違いが続く限り services の各コマンドで毎回出る(事実なので抑えない)
    private static func noteStatusDisagreement(executable: String, log: (String) -> Void) {
        let status = run([executable, "system", "status"], timeout: probeTimeoutSeconds)
        guard !status.succeeded else { return }
        log("⚠️ services: \(outputFact("container system status", status, lines: 1)) says the service is not running,"
            + " but the container API answers, so it is used"
            + (appleDomainNote(appleAPIServerRegistration()).map { "; \($0)" } ?? ""))
    }

    static let appleAPIServerLabel = "com.apple.container.apiserver"

    /// `launchctl print` の上限(秒)。手元の launchd への問い合わせで実測はミリ秒。尽きたら「分からない」(案内を出さない)
    static let launchctlTimeoutSeconds: Double = 5

    /// apiserver の launchd の登録。各欄は `launchctl print` の終了コードから(0 = 登録あり / 113 = そのドメインに無い /
    /// 112 = ドメイン自体が無い。macOS 27 で実測)。
    struct AppleAPIServerRegistration: Equatable {
        let inUserDomain: Bool
        let inGUIDomain: Bool
        /// gui/<uid> が無い = GUI のログインセッションが無い(ssh だけのランナー機等)。そこへは bootstrap できない
        let guiDomainExists: Bool
    }

    /// 上の3値以外の終了コード・時間切れが1つでもあれば nil(言えないときは言わない)
    static func appleAPIServerRegistration(uid: uid_t = getuid()) -> AppleAPIServerRegistration? {
        func code(_ domain: String) -> Int32? {
            let result = run(["/bin/launchctl", "print", "\(domain)/\(uid)/\(appleAPIServerLabel)"], timeout: launchctlTimeoutSeconds)
            return result.timedOut ? nil : result.status
        }
        guard let user = code("user"), let gui = code("gui") else { return nil }
        return appleAPIServerRegistration(userStatus: user, guiStatus: gui)
    }

    static func appleAPIServerRegistration(userStatus: Int32, guiStatus: Int32) -> AppleAPIServerRegistration? {
        guard [0, 113].contains(userStatus), [0, 112, 113].contains(guiStatus) else { return nil }
        return AppleAPIServerRegistration(inUserDomain: userStatus == 0, inGUIDomain: guiStatus == 0, guiDomainExists: guiStatus != 112)
    }

    /// **user ドメインだけに登録されているときだけ**言う(`container system status` / `stop` は gui ドメインしか見ないので、
    /// stop でも外れない)。移し替えの手順(受け手が通した bootout → gui へ bootstrap → start)は **gui ドメインがあるときだけ**添える
    static func appleDomainNote(_ registration: AppleAPIServerRegistration?, uid: uid_t = getuid()) -> String? {
        guard let registration, registration.inUserDomain, !registration.inGUIDomain else { return nil }
        let fact = "the container apiserver is registered in the launchd user domain (user/\(uid)) instead of gui/\(uid),"
            + " where `container system status` and `container system stop` do not look"
        guard registration.guiDomainExists else {
            return fact + " (there is no gui/\(uid) domain: no GUI login session on this Mac)"
        }
        return fact + ". To move it: `launchctl bootout` the com.apple.container.* services in user/\(uid),"
            + " `launchctl bootstrap gui/\(uid) ~/Library/Application\\ Support/com.apple.container/apiserver/apiserver.plist`,"
            + " then `container system start`"
    }

    /// 出力の最初の `X.Y.Z`。
    static func parseVersion(_ text: String) -> [Int]? {
        guard let regex = try? NSRegularExpression(pattern: "(\\d+)\\.(\\d+)\\.(\\d+)"),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let ns = text as NSString
        let parts = (1...3).compactMap { Int(ns.substring(with: match.range(at: $0))) }
        return parts.count == 3 ? parts : nil
    }

    static func isVersion(_ version: [Int], atLeast minimum: [Int]) -> Bool {
        for (a, b) in zip(version, minimum) where a != b { return a > b }
        return true
    }

    private static func run(_ argv: [String], timeout: Double) -> RuntimeCLIResult {
        do {
            let result = try Shell.run(argv, timeout: timeout)
            return RuntimeCLIResult(status: result.status, output: result.output, timedOut: false)
        } catch let ShellError.timedOut(_, seconds) {
            return RuntimeCLIResult(status: -1, output: "timed out after \(Int(seconds))s", timedOut: true)
        } catch {
            return RuntimeCLIResult(status: -1, output: "\(error)", timedOut: false)
        }
    }
}
