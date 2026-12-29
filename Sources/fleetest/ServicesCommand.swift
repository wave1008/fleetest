// ServicesCommand.swift
// `fleetest services`: ワークスペースのサービス(scripts/compose.yaml)を人が起こす・止める・見る・一掃する
// (RR-17「人の入口」「調停」)。run の間の起動と終了は run が行う(ServicesSession)。
// `up` は常駐の所有者(`fleetest api services-owner`)を起こして上がるまで待つ。`down` は所有者へ SIGTERM を送り終了を待つ。
// run が握っているサービスは `down` も `reset`(--force 無し)も触らない。

import ArgumentParser
import Foundation
import FTBridgeClient
import FTCore
import FTServices

struct ServicesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "services",
        abstract: "Start, stop, inspect or reset the services a workspace declares in scripts/compose.yaml (docs/user-docs/reference/writing/services.md)",
        subcommands: [Up.self, Down.self, Status.self, Pull.self, Load.self, Reset.self])

    struct Target {
        let resolved: ResolvedProfile
        let workspace: ServicesWorkspace
        let prefix: String
        let stateDir: URL
        let project: String
    }

    /// `--project` は run と同じ解決(唯一・または既定)。`--profile` は作業フォルダを探すためだけに使う
    /// (サービスは作業フォルダの実体のパスごと = 接頭辞)ので、全プロファイルが同じ作業フォルダなら省略可(`defaultProfile`。DR-218)。
    static func resolveTarget(project: String?, profile: String?) throws -> Target {
        let testProject = try ScenarioHost.project(named: project)
        let names = ProfileResolver.runProfileNames(project: testProject)
        let resolved: ResolvedProfile
        if let profile {
            resolved = try ProfileResolver.resolve(project: testProject, runName: profile)
        } else if names.isEmpty {
            throw ValidationError("this project has no run profiles (profiles/runs/*.json); services need one to find the workspace")
        } else {
            // 作業フォルダの比較は軽い読み(デバイス・アプリを解かない = 無効のデバイスしか無いプロファイルでも答える)
            _ = try defaultProfile(names: names) { name in
                Result { try ProfileResolver.declaredWorkspaceRealpath(project: testProject, runName: name) }
            }
            // 同じ作業フォルダと確かめた後は、丸ごと解けるもの(名前順で最初)を使う。全部解けなければ最初の理由
            var picked: ResolvedProfile?
            var firstError: Error?
            for name in names where picked == nil {
                do { picked = try ProfileResolver.resolve(project: testProject, runName: name) } catch { firstError = firstError ?? error }
            }
            guard let picked else { throw firstError! }
            resolved = picked
        }
        let workspace = ServicesFacts.workspace(for: resolved)
        let prefix = ServicePlanner.prefix(forWorkspace: ServicesFacts.workspaceRealpath(workspace))
        let stateDir = try RepoRoot.find().appendingPathComponent(".fleetest")
        return Target(resolved: resolved, workspace: workspace, prefix: prefix, stateDir: stateDir, project: testProject.name)
    }

    /// `--profile` 省略時に使うプロファイル。全部が同じ作業フォルダを指すときだけ先頭(名前順)を返す。
    /// 1つでも解決できなければ同じと言えないので断る(どれを選んでも同じサービス、が成り立つときだけ省略を許す)。
    /// 拒否を投げる行は1つに保つ(`ServicesRefusalExitCodeTests` が ValidationError を投げる行数を等号で固定)
    static func defaultProfile(names: [String], workspaceOf: (String) -> Result<String, Error>) throws -> String {
        var workspaces: [(name: String, path: String)] = []
        var reason: String?
        for name in names {
            switch workspaceOf(name) {
            case .success(let path): workspaces.append((name, path))
            case .failure(let error):
                reason = "cannot resolve run profile \(name) to tell whether the profiles share one workspace: \(error.localizedDescription)"
            }
            if reason != nil { break }
        }
        if reason == nil, let first = workspaces.first {
            if workspaces.allSatisfy({ $0.path == first.path }) { return first.name }
            reason = "the run profiles use different workspaces ("
                + workspaces.map { "\($0.name): \($0.path)" }.joined(separator: ", ") + ")"
        }
        throw ValidationError("--profile is required (available: \(names.joined(separator: ", ")))"
            + (reason.map { " — \($0)" } ?? ""))
    }

    struct Listing {
        var containers: [(id: String, name: String)] = []
        var networks: [(id: String, name: String)] = []
        var volumes: [(id: String, name: String)] = []
        var failures: [String] = []
        /// 3種の一覧が全部読めなかった(= そのランタイムに繋がらない)
        var unreachable: Bool { failures.count == 3 }
    }

    /// ランタイム上の接頭辞の資源。ラベルを持たない中継・エコーも拾うため、名前で絞る。
    static func list(cli: RuntimeCLI, prefix: String) -> Listing {
        var listing = Listing()
        let commands = cli.commands
        func collect(_ label: String, _ argv: [String]) -> [(id: String, name: String)] {
            let result = cli.run(argv)
            guard result.succeeded else {
                listing.failures.append("listing \(label) failed (exit \(result.status)): \(result.tail(lines: 2))")
                return []
            }
            guard let parsed = RuntimeListing.parse(result.output, isDocker: cli.isDocker) else {
                listing.failures.append("the \(label) listing cannot be read: \(result.tail(lines: 2))")
                return []
            }
            return parsed
                .filter { RuntimeListing.belongs($0.name, prefix: prefix) }
        }
        listing.containers = collect("containers", commands.listContainers)
        listing.networks = collect("networks", commands.listNetworks)
        listing.volumes = collect("volumes", commands.listVolumes)
        return listing
    }

    /// 控えが指すランタイム → 無ければ今の設定(Apple の常駐サービスは起こさない)。
    static func runtime(for entries: [ServicesLeaseEntry]) throws -> RuntimeCLI {
        if let lease = entries.compactMap(\.lease).first, let kind = ServiceRuntime(rawValue: lease.runtime),
           let executable = ServicesRuntimeLocator.executable(for: kind) {
            return RuntimeCLI(runtime: LocatedRuntime(kind: kind, executable: executable, endpoint: lease.endpoint))
        }
        let located = try ServicesRuntimeLocator.locate(settings: try ServicesSettings.load(), allowStart: false) {
            ConsoleOut.out($0)
        }
        return RuntimeCLI(runtime: located)
    }

    /// 控えの containers のうち、ランタイムが「止まっている」と答えたもの(inspect の事実だけ。読めなければ入れない)。
    /// Docker で終了コード 0 のものは入れない(`service_completed_successfully` の一回きりのジョブは正しく終わっている)。
    /// Apple は終了コードを持たないので、そのジョブも止まった名前に載る = 警告の文言は「止まっている」だけを言う
    static func stoppedContainers(of lease: ServicesLease) -> [String] {
        guard let kind = ServiceRuntime(rawValue: lease.runtime),
              let executable = ServicesRuntimeLocator.executable(for: kind) else { return [] }
        let cli = RuntimeCLI(runtime: LocatedRuntime(kind: kind, executable: executable, endpoint: lease.endpoint))
        // inspect が失敗したとき「消された」と「ランタイムに問えなかった」を分ける: 一覧が読めて名前が無いときだけ消された(止まった扱い)。
        // 一覧が読めなければ従来どおり入れない
        let listing = cli.run(cli.commands.listContainers)
        let listed: Set<String>? = listing.succeeded
            ? RuntimeListing.parse(listing.output, isDocker: cli.isDocker).map { Set($0.map(\.name)) } : nil
        return lease.containers.keys.sorted().filter { name in
            let inspect = cli.run(cli.commands.containerInspect(name))
            if !inspect.succeeded { return isMissing(name, listed: listed) }
            guard let json = RuntimeListing.decodeJSON(inspect.output),
                  let fact = RuntimeListing.containerState(json: json, isDocker: cli.isDocker), fact.exited
            else { return false }
            return fact.exitCode != 0
        }
    }

    /// 控えにあるコンテナがランタイムの一覧に無い(= 消された)。一覧を読めていない(nil)ときは false
    static func isMissing(_ name: String, listed: Set<String>?) -> Bool {
        guard let listed else { return false }
        return !listed.contains(name)
    }

    /// `up` が「already up」と言う直前の警告(止まったコンテナが無ければ nil)。起こし直しはしない(所有者の健全性は起動時だけ見る)
    static func stoppedContainersWarning(_ lease: ServicesLease) -> String? {
        let stopped = stoppedContainers(of: lease)
        guard !stopped.isEmpty else { return nil }
        return "⚠️ services: container(s) [\(stopped.joined(separator: ", "))] are not running now; the owner does not restart them."
            + " Run `fleetest services down` and then `fleetest services up` to start them again"
    }

    /// 稼働中の控えより後に compose.yaml が書き換えられていれば警告する(無ければ nil)。控えは宣言の中身を持たないので、
    /// 差そのものは言えない —— 「編集された」という事実だけを言い、`down` → `up` を案内する(稼働中のサービスは古い宣言のまま)。
    /// 開始時刻は秒精度なので、同じ秒の編集は見逃す(誤って言うよりは言わない側)
    static func composeEditedAfterStartWarning(composeModified: Date?, lease: ServicesLease) -> String? {
        guard let composeModified,
              let started = ISO8601DateFormatter().date(from: lease.pidStartedAt),
              composeModified > started else { return nil }
        return "⚠️ services: scripts/compose.yaml was edited after these services started, so they still run the old declaration."
            + " Run `fleetest services down` and then `fleetest services up` to apply it"
    }

    /// 所有者(pid・開始時刻)の終了を待つ。上限はその控えの片付けの予算。尽きたら false(所有者は片付けを続けている)。
    static func waitForExit(pid: Int32, startedAt: String, budgetSeconds: Double) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + budgetSeconds
        while ServicesProcessIdentity.isAlive(pid: pid, startedAt: startedAt) {
            if ProcessInfo.processInfo.systemUptime >= deadline { return false }
            Thread.sleep(forTimeInterval: ServicesSession.pollIntervalSeconds)
        }
        return true
    }

    /// `up` を中断したときの所有者の終了待ち。true = 終わった。上限が尽きるか、もう一度中断されたら false
    /// (所有者は片付けを続けている。所有者は別プロセスなので、待つのをやめても片付けは止まらない)
    static func waitForOwnerExit(isRunning: () -> Bool, budgetSeconds: Double, stopWaiting: () -> Bool,
                                 pollSeconds: Double = ServicesSession.pollIntervalSeconds) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + budgetSeconds
        while isRunning() {
            if stopWaiting() || ProcessInfo.processInfo.systemUptime >= deadline { return false }
            Thread.sleep(forTimeInterval: pollSeconds)
        }
        return true
    }

    struct Up: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "up",
            abstract: "Start this workspace's services and keep them running until `services down`"
                + " (for exploration, live control and scenario writing; a run takes them over and starts them again)")

        @Option(name: .long, help: "Test project (defaults to the only one in TestProjects/, or the default project)")
        var project: String?

        @Option(name: .long, help: "Run profile (optional when every run profile uses the same workspace)")
        var profile: String?

        @Flag(help: "Also publish the ports on this Mac's LAN address (services.publishForPhysicalDevices) for physical devices")
        var physical = false

        @Option(name: .long, help: "Android physical device (adb serial) that receives `adb reverse` for each published TCP port; repeatable")
        var serial: [String] = []

        func run() async throws {
            let target = try ServicesCommand.resolveTarget(project: project, profile: profile)
            guard try ServicesFacts.composeDeclaresSomething(target.workspace, log: { ConsoleOut.out($0) }) else {
                ConsoleOut.out("→ services: scripts/compose.yaml is absent or declares nothing in \(target.workspace.root.path); nothing to start")
                return
            }
            // 既に上がっていれば何もしない(MCP から繰り返し呼べる)。起動中なら上がるまで・片付け中なら消えるまで待つ。
            // run が握っていれば断る
            if let existing = try await Self.settleExistingOwner(target: target) {
                ConsoleOut.out("→ services: already up (\(existing.holderDescription)); stop with `fleetest services down`")
                if let warning = ServicesCommand.stoppedContainersWarning(existing) { ConsoleOut.out(warning) }
                let composeModified = (try? FileManager.default.attributesOfItem(
                    atPath: target.workspace.composeFile.path))?[.modificationDate] as? Date
                if let warning = ServicesCommand.composeEditedAfterStartWarning(composeModified: composeModified, lease: existing) {
                    ConsoleOut.out(warning)
                }
                Self.printPublished(existing)
                return
            }
            guard let executable = ExecutablePath.current else {
                throw ServicesRefused("cannot locate the fleetest executable to start the services owner")
            }
            let stableLog = ServicesOwnerLaunch.logURL(stateDir: target.stateDir, prefix: target.prefix)
            let attemptLog = ServicesOwnerLaunch.attemptLogURL(stateDir: target.stateDir, prefix: target.prefix)
            let (owner, ownerExited, logReader) = try ServicesOwnerLaunch.spawn(
                executable: executable, project: target.project, profile: target.resolved.runName,
                physical: physical, serials: serial, attemptLog: attemptLog)
            ConsoleOut.out("→ services: starting (owner pid \(owner.processIdentifier), log \(attemptLog.path))")

            let interrupts = LockedValue(0)
            let relay = InterruptRelay.observing { interrupts.withLock { $0 += 1 } }
            defer { relay.stop() }
            while true {
                if interrupts.value > 0 {
                    _ = kill(owner.processIdentifier, SIGTERM)
                    let lease = ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix)
                        .compactMap(\.lease).first { $0.pid == owner.processIdentifier }
                    let budget = lease.map(ServicesTeardown.teardownBudgetSeconds(lease:)) ?? ServicesTeardown.defaultTeardownBudgetSeconds
                    ConsoleOut.err("⏹ stopping the services owner (up to \(Int(budget))s; interrupt again to stop waiting)")
                    guard ServicesCommand.waitForOwnerExit(isRunning: { owner.isRunning }, budgetSeconds: budget,
                                                           stopWaiting: { interrupts.value > 1 }) else {
                        ConsoleOut.err("⚠️ services up interrupted, but the owner (pid \(owner.processIdentifier)) is still stopping;"
                            + " log \(attemptLog.path). Check with `fleetest services status`, and run `fleetest services down` if it stays")
                        throw ExitCode(130)
                    }
                    ownerExited()
                    ConsoleOut.err("⏹ services up interrupted; the owner was stopped (exit \(owner.terminationStatus))")
                    throw ExitCode(130)
                }
                let entries = ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix)
                switch ServicesOwnerLaunch.readiness(entries: entries, ownerPid: owner.processIdentifier, ownerRunning: owner.isRunning) {
                case .running(let lease):
                    ConsoleOut.out("→ services: up (\(lease.holderDescription), log \(stableLog.path)); stop with `fleetest services down`")
                    Self.printPublished(lease)
                    return
                case .exited:
                    // 事前の確認と所有者の控えの書き込みの間に別の `up` が割り込むと、こちらの所有者は「already up」で負ける。
                    // そのときは相手の所有者が上がるのを待って「already up」として返す(失敗ではない)
                    if let other = try await Self.settleExistingOwner(target: target) {
                        // 負けた試みのログ(勝っていれば改名済みでパスに無い = 消すのは負けた試みのものだけ)
                        try? FileManager.default.removeItem(at: attemptLog)
                        ConsoleOut.out("→ services: already up (\(other.holderDescription)); stop with `fleetest services down`")
                        Self.printPublished(other)
                        return
                    }
                    // 控えを書いた後に落ちた所有者はログを改名済み(その場所は表示だけ。中身は開いている読み口から読む)
                    let shownLog = FileManager.default.fileExists(atPath: attemptLog.path) ? attemptLog : stableLog
                    ConsoleOut.err("✗ services up failed (owner exit \(owner.terminationStatus)); last log lines (\(shownLog.path)):")
                    for line in ServicesOwnerLaunch.logTail(logReader, lines: 20) { ConsoleOut.err("  " + line) }
                    throw ExitCode.failure
                case .waiting:
                    try await Task.sleep(nanoseconds: UInt64(ServicesSession.pollIntervalSeconds * 1_000_000_000))
                }
            }
        }

        private static func printPublished(_ lease: ServicesLease) {
            for line in lease.publishedSummary { ConsoleOut.out("  " + line) }
            for entry in lease.adbReverse { ConsoleOut.out("  adb reverse \(entry.serial) tcp:\(entry.hostPort)") }
        }

        enum ExistingDecision: Equatable {
            case refuse(String)
            case alreadyUp
            /// starting = 上がるまで / tearingDown = 消えるまで(その後は新しく起こす)
            case wait(String)
        }

        /// 生きている控え1つをどう扱うか(純粋)。phase を見ずに「already up」と言うと、healthcheck 待ちの最中や
        /// 片付けの最中のサービスを起動済みとして返してしまう
        static func decision(for lease: ServicesLease) -> ExistingDecision {
            switch (lease.kind, lease.phase) {
            case (.run, _):
                return .refuse("\(lease.holderDescription) holds these services; wait for that run to finish")
            case (.owner, .running):
                return .alreadyUp
            case (.owner, .starting):
                return .wait("→ services: \(lease.holderDescription) is still starting; waiting for it")
            case (.owner, .tearingDown):
                return .wait("→ services: \(lease.holderDescription) is stopping; waiting for it to finish before starting again")
            }
        }

        /// 生きている控えが無くなる(nil = 新しく起こす)か running の所有者が見つかるまで待つ。待ちに期限は置かない
        /// (所有者の起動の上限は healthcheck が決め、片付けの上限は所有者の側で尽きる)
        static func settleExistingOwner(target: Target) async throws -> ServicesLease? {
            var announced: Set<String> = []
            while true {
                let live = ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix).compactMap(\.lease)
                    .filter { !ServicesLeaseFile.isOrphan($0, isAlive: ServicesProcessIdentity.isAlive) }
                guard let lease = live.first else { return nil }
                switch decision(for: lease) {
                case .refuse(let reason): throw ServicesRefused(reason)
                case .alreadyUp: return lease
                case .wait(let notice):
                    if announced.insert(notice).inserted { ConsoleOut.out(notice) }
                    try await Task.sleep(nanoseconds: UInt64(ServicesSession.pollIntervalSeconds * 1_000_000_000))
                }
            }
        }
    }

    struct Down: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "down",
            abstract: "Stop the services started by `services up` (services held by a run are left to that run)")

        @Option(name: .long, help: "Test project (defaults to the only one in TestProjects/, or the default project)")
        var project: String?

        @Option(name: .long, help: "Run profile (optional when every run profile uses the same workspace)")
        var profile: String?

        @Option(name: .customLong("owner-pid"),
                help: "Stop the services whose `services up` owner has this pid, from any folder (the machine-wide lease index finds its workspace)")
        var ownerPid: Int32?

        func validate() throws {
            if ownerPid != nil && (project != nil || profile != nil) {
                throw ValidationError("--owner-pid cannot be combined with --project / --profile")
            }
        }

        /// 止める作業フォルダ(控えの置き場と接頭辞)。`--owner-pid` は機械共通の索引から引く = 打つフォルダに依らない
        /// (拡張の run ボードは別のクローンや他の発行者の work で上がった常駐も見せるので、プロジェクトの名前では引けない)
        private func resolveScope() throws -> (prefix: String, stateDir: URL) {
            guard let ownerPid else {
                let target = try ServicesCommand.resolveTarget(project: project, profile: profile)
                return (target.prefix, target.stateDir)
            }
            guard let owned = Self.ownerLease(pid: ownerPid, home: NSHomeDirectory()) else {
                throw ServicesRefused("no `services up` owner with pid \(ownerPid) on this machine")
            }
            return (owned.prefix, owned.stateDir)
        }

        /// 索引から、その pid の `services up` 所有者の控えを引く(run の控え・読めない控えは引かない)。
        /// 持ち主の生死はここで見ない —— 死んでいれば下の本体が孤児として回収する(pid の再利用は開始時刻の照合で弾く)
        static func ownerLease(pid: Int32, home: String) -> ServicesLeaseEntry? {
            ServicesLeaseIndex.leaseURLs(home: home)
                .compactMap { ServicesLeaseStore.entry(at: $0) }
                .first { $0.pid == pid && $0.lease?.kind == .owner }
        }

        func run() async throws {
            let target = try resolveScope()
            struct Owner { let pid: Int32; let startedAt: String; let budget: Double }
            var owners: [Owner] = []
            var reaped = 0
            let log: (String) -> Void = { ConsoleOut.out($0) }
            // 「確認 → 合図」は排他の中で。終了の待ちは排他の外で(所有者は同じ排他の中で片付ける)
            try ServicesLock.withLock(prefix: target.prefix, stateDir: target.stateDir) {
                for entry in ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix) {
                    switch entry.state {
                    case .unreadable(let reason):
                        ConsoleOut.out("⚠️ lease \(entry.url.lastPathComponent): unreadable (\(reason)); not removed —"
                            + " `fleetest services reset --force` clears it")
                    case .readable(let lease):
                        if ServicesLeaseFile.isOrphan(lease, isAlive: ServicesProcessIdentity.isAlive) {
                            if ServicesReaper.reapOne(entry: entry, lease: lease, home: NSHomeDirectory(),
                                                      remover: ServicesReaper.defaultRemover(log: log), log: log) {
                                reaped += 1
                            }
                        } else if lease.kind == .run {
                            throw ServicesRefused("\(lease.holderDescription) holds these services; they stop when that run finishes")
                        } else {
                            ConsoleOut.out("→ services: stopping \(lease.holderDescription)")
                            _ = kill(lease.pid, SIGTERM)
                            owners.append(Owner(pid: lease.pid, startedAt: lease.pidStartedAt,
                                                budget: ServicesTeardown.teardownBudgetSeconds(lease: lease)))
                        }
                    }
                }
            }
            for owner in owners {
                guard ServicesCommand.waitForExit(pid: owner.pid, startedAt: owner.startedAt, budgetSeconds: owner.budget) else {
                    ConsoleOut.err("⚠️ services: pid \(owner.pid) is still stopping after \(Int(owner.budget))s;"
                        + " check `fleetest services status` later")
                    throw ExitCode.failure
                }
            }
            // 所有者が片付けに失敗して残した控え(資源あり)は孤児 = 排他を取り直してもう一度試す
            if !owners.isEmpty {
                try ServicesLock.withLock(prefix: target.prefix, stateDir: target.stateDir) {
                    for entry in ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix) {
                        guard let lease = entry.lease, ServicesLeaseFile.isOrphan(lease, isAlive: ServicesProcessIdentity.isAlive) else { continue }
                        if ServicesReaper.reapOne(entry: entry, lease: lease, home: NSHomeDirectory(),
                                                  remover: ServicesReaper.defaultRemover(log: log), log: log) {
                            reaped += 1
                        }
                    }
                }
            }
            let remaining = Self.remainingLeases(
                ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix),
                isAlive: ServicesProcessIdentity.isAlive)
            let outcome = Self.outcome(owners: owners.count, reaped: reaped, remaining: remaining)
            guard !outcome.failed else {
                ConsoleOut.err(outcome.line)
                throw ExitCode.failure
            }
            ConsoleOut.out(outcome.line)
        }

        /// 片付かずに残った控え(読めないもの・持ち主が居ないのに資源が残ったもの)のファイル名
        static func remainingLeases(_ entries: [ServicesLeaseEntry],
                                    isAlive: (Int32, String) -> Bool) -> [String] {
            entries.filter { entry in
                guard let lease = entry.lease else { return true }
                return ServicesLeaseFile.isOrphan(lease, isAlive: isAlive)
            }.map(\.url.lastPathComponent)
        }

        /// 結びの1行と合否(拡張は終了コードと最後の行だけを通知する)
        static func outcome(owners: Int, reaped: Int, remaining: [String]) -> (line: String, failed: Bool) {
            if !remaining.isEmpty {
                return ("✗ services: not fully down — \(remaining.count) lease(s) remain (\(remaining.joined(separator: ", ")));"
                    + " see the warnings above, then run `fleetest services down` or `fleetest services reset --force`", true)
            }
            if owners == 0 && reaped == 0 { return ("→ services: nothing is up for this workspace", false) }
            return ("→ services: down (\(owners) owner(s) stopped, \(reaped) leftover(s) removed)", false)
        }
    }

    struct Pull: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "pull",
            abstract: "Pull the images compose.yaml declares ahead of a run (and build the relay image on first use);"
                + " --refresh pulls them again even when they are already present")

        @Option(name: .long, help: "Test project (defaults to the only one in TestProjects/, or the default project)")
        var project: String?

        @Option(name: .long, help: "Run profile (optional when every run profile uses the same workspace)")
        var profile: String?

        @Flag(help: "Pull every declared image again, replacing the local copy")
        var refresh = false

        func run() async throws {
            let target = try ServicesCommand.resolveTarget(project: project, profile: profile)
            // Ctrl-C / SIGTERM で pull を止める(ランタイムの子へ SIGTERM・終了待ち)
            let interruptState = RunInterruptState(recorder: nil, notice: "⏹ services pull: stop requested")
            let relay = InterruptRelay.observing { interruptState.requestStop() }
            defer { relay.stop() }
            do {
                let result = try ServicesSession.pull(
                    resolved: target.resolved, options: .forRun(target.resolved), refresh: refresh,
                    interrupt: interruptState) { ConsoleOut.out($0) }
                ConsoleOut.out("→ services pull: \(result.pulled) image(s) pulled, \(result.present) already present")
            } catch let error as ServicesError {
                ConsoleOut.err("✗ \(error.shortDescription)")  // run の外 = 「シナリオは走らなかった」を付けない
                throw ExitCode.failure
            }
        }
    }

    struct Load: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "load",
            abstract: "Load images from a tar archive (`docker save` / `container image save`) into this Mac's container runtime,"
                + " for machines without network access to the registry")

        @Argument(help: "Path of the image archive")
        var file: String

        func run() async throws {
            let path = (file as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else {
                throw ValidationError("\(path) does not exist")
            }
            let cli: RuntimeCLI
            do {
                let located = try ServicesRuntimeLocator.locate(settings: try ServicesSettings.load()) { ConsoleOut.out($0) }
                cli = RuntimeCLI(runtime: located)
            } catch let error as ServicesError {
                ConsoleOut.err("✗ \(error.shortDescription)")
                throw ExitCode.failure
            }
            let interruptState = RunInterruptState(recorder: nil, notice: "⏹ services load: stop requested")
            let relay = InterruptRelay.observing { interruptState.requestStop() }
            defer { relay.stop() }
            ConsoleOut.out("→ services load: \(path) into \(cli.runtime.kind.rawValue)")
            let result = cli.runLong(cli.commands.imageLoad(path), label: "the image load", interrupt: interruptState) { ConsoleOut.out($0) }
            guard result.status == 0 else {
                ConsoleOut.err("✗ services: loading \(path) failed (exit \(result.status)): \(result.tail.suffix(5).joined(separator: " | "))")
                throw ExitCode.failure
            }
            for line in result.tail.suffix(5) { ConsoleOut.out("  " + line) }
        }
    }

    struct Status: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "status",
            abstract: "Show the leases, the lock and the runtime resources of this workspace's services")

        @Option(name: .long, help: "Test project (defaults to the only one in TestProjects/, or the default project)")
        var project: String?

        @Option(name: .long, help: "Run profile (optional when every run profile uses the same workspace)")
        var profile: String?

        func run() async throws {
            let target = try ServicesCommand.resolveTarget(project: project, profile: profile)
            ConsoleOut.out("workspace: \(target.workspace.root.path)")
            ConsoleOut.out("compose.yaml: \(target.workspace.hasComposeFile ? "present" : "absent") (\(target.workspace.composeFile.path))")
            ConsoleOut.out("prefix: \(target.prefix)")

            if let holder = ServicesLock.currentHolder(prefix: target.prefix, stateDir: target.stateDir) {
                if holder.pid == 0 {
                    ConsoleOut.out("lock: held (the holder has not recorded itself yet)")
                } else {
                    let alive = ServicesProcessIdentity.isAlive(pid: holder.pid, startedAt: holder.startedAt)
                    ConsoleOut.out("lock: held by pid \(holder.pid) (\(alive ? "running" : "not running"))")
                }
            } else {
                ConsoleOut.out("lock: free")
            }

            let entries = ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix)
            if entries.isEmpty { ConsoleOut.out("leases: none") }
            for entry in entries {
                switch entry.state {
                case .unreadable(let reason):
                    ConsoleOut.out("lease \(entry.url.lastPathComponent): unreadable (\(reason)) — not removed;"
                        + " `fleetest services reset --force` clears it")
                case .readable(let lease):
                    let orphan = ServicesLeaseFile.isOrphan(lease, isAlive: ServicesProcessIdentity.isAlive)
                    ConsoleOut.out("lease \(entry.url.lastPathComponent): \(lease.holderDescription) \(orphan ? "not running (orphan)" : "running"),"
                        + " phase \(lease.phase.rawValue), \(lease.runtime), containers [\(lease.containers.keys.sorted().joined(separator: ", "))],"
                        + " networks [\(lease.networks.keys.sorted().joined(separator: ", "))]")
                    if !orphan, let warning = ServicesCommand.stoppedContainersWarning(lease) { ConsoleOut.out(warning) }
                    for line in lease.publishedSummary { ConsoleOut.out("  published \(line)") }
                    for reverse in lease.adbReverse { ConsoleOut.out("  adb reverse \(reverse.serial) tcp:\(reverse.hostPort)") }
                }
            }

            if ServicesFacts.declaresOnlyFakes(target.workspace),
               entries.compactMap(\.lease).allSatisfy({ $0.runtime == ServicesLease.noRuntime }) {
                ConsoleOut.out("runtime: none (stand-in relays only; no containers)")
                return
            }
            do {
                let cli = try ServicesCommand.runtime(for: entries)
                ConsoleOut.out("runtime: \(cli.runtime.kind.rawValue) (\(cli.runtime.executable))")
                let listing = ServicesCommand.list(cli: cli, prefix: target.prefix)
                for item in listing.containers { ConsoleOut.out("  container \(item.name) \(item.id)") }
                for item in listing.networks { ConsoleOut.out("  network \(item.name) \(item.id)") }
                // ボリュームと fleetest が作ったイメージは大きさつき(ボリュームは消さないので、人が見て `services reset` を決める口)
                let sizes = ServicesSizes.report(cli: cli, prefix: target.prefix, volumes: listing.volumes.map(\.name))
                for line in sizes.volumeLines { ConsoleOut.out("  " + line) }
                for line in sizes.imageLines { ConsoleOut.out("  " + line) }
                if listing.containers.isEmpty && listing.networks.isEmpty && listing.volumes.isEmpty && sizes.imageLines.isEmpty
                    && listing.failures.isEmpty {
                    ConsoleOut.out("  (no resources with this prefix)")
                }
                for failure in listing.failures + sizes.failures { ConsoleOut.out("⚠️ \(failure)") }
            } catch {
                ConsoleOut.out("runtime: unavailable (\((error as? ServicesError)?.shortDescription ?? error.localizedDescription))")
            }
        }
    }

    struct Reset: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "reset",
            abstract: "Remove this workspace's service containers, networks and volumes, and its leases")

        @Option(name: .long, help: "Test project (defaults to the only one in TestProjects/, or the default project)")
        var project: String?

        @Option(name: .long, help: "Run profile (optional when every run profile uses the same workspace)")
        var profile: String?

        @Flag(help: "Stop a resident `services up` first, then remove everything (a running run is never interrupted; a lease that cannot be read is removed only once its process has exited)")
        var force = false

        func run() async throws {
            let target = try ServicesCommand.resolveTarget(project: project, profile: profile)
            let log: (String) -> Void = { ConsoleOut.out($0) }
            // 「確認 → 削除」は排他の中で(確認の直後に起きた up / run の新しい世代を消さない)。排他が取れなければ消さない
            // (押し切ると、取り直した別の持ち主の資源を消す。生きていない持ち主のロックは取得が回収する)
            do {
                if force {
                    try forceReset(target: target, log: log)
                } else {
                    try ServicesLock.withLock(prefix: target.prefix, stateDir: target.stateDir) {
                        try refuseIfHeld(target: target)
                        try removeEverything(target: target, force: false)
                    }
                }
            } catch let error as ServicesError where error.phase == .lock {
                throw ServicesRefused("\(error.detail); nothing was removed — stop that process (or wait for it) and rerun")
            }
        }

        /// --force が控えから決めること(純粋関数。`ServicesResetDecisionTests`)
        enum ForceDecision {
            /// 生きている持ち主がいない → この排他の中で全部消す
            case removeNow
            /// 生きている所有者(`services up`)に合図して、排他の外で終わるのを待つ
            case stop([ServicesLease])
            /// 生きている run が握っている → 何も消さない(run は止めない)
            case blockedByRun(ServicesLease)
            /// 読めない控えのプロセスが生きている → 何も消さない(種別も所有も確かめられない)
            case blockedByUnreadable(ServicesLeaseEntry)
        }

        static func forceDecision(entries: [ServicesLeaseEntry], isAlive: (Int32, String) -> Bool) -> ForceDecision {
            var owners: [ServicesLease] = []
            for entry in entries {
                switch entry.state {
                case .readable(let lease):
                    guard !ServicesLeaseFile.isOrphan(lease, isAlive: isAlive) else { continue }
                    if lease.kind == .run { return .blockedByRun(lease) }
                    owners.append(lease)
                case .unreadable:
                    // 開始時刻が無いので pid だけで見る(不明を死にしない = `ServicesProcessIdentity.isAlive` の規律)
                    if isAlive(entry.pid, "") { return .blockedByUnreadable(entry) }
                }
            }
            return owners.isEmpty ? .removeNow : .stop(owners)
        }

        /// --force: ①排他の中で判定し、生きている所有者へ合図 ②排他の外で終了を待つ(待ち切れなければ何も消さずに止める = 作り続けている
        /// 相手の控えを消すと、消した後に資源が作られる)③取り直して判定し直し、持ち主がいなければその同じ排他の中で全部消す
        /// (待っている間に現れた新しい所有者は ① からやり直す)。合図は forcedStopRounds 回まで・最後の周は判定だけ
        private func forceReset(target: Target, log: (String) -> Void) throws {
            var stoppedOwners = false
            for round in 0...Self.forcedStopRounds {
                let lastRound = round == Self.forcedStopRounds
                let decision: ForceDecision = try ServicesLock.withLock(prefix: target.prefix, stateDir: target.stateDir) {
                    let entries = ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix)
                    let decision = Self.forceDecision(entries: entries, isAlive: ServicesProcessIdentity.isAlive)
                    switch decision {
                    case .removeNow:
                        try removeEverything(target: target, force: true, stoppedOwners: stoppedOwners)
                    case .stop(let owners) where !lastRound:
                        stoppedOwners = true
                        for lease in owners {
                            log("→ services: stopping \(lease.holderDescription) before the reset")
                            _ = kill(lease.pid, SIGTERM)
                        }
                    case .stop, .blockedByRun, .blockedByUnreadable:
                        break
                    }
                    return decision
                }
                switch decision {
                case .removeNow:
                    return
                case .blockedByRun(let lease):
                    throw ServicesRefused("\(lease.holderDescription) holds these services; --force does not interrupt a run — wait for it to finish (or stop it) and rerun")
                case .blockedByUnreadable(let entry):
                    throw ServicesRefused("the lease \(entry.url.lastPathComponent) cannot be read and its pid \(entry.pid) is still running;"
                        + " nothing was removed — stop it (or wait for it) and rerun")
                case .stop(let owners):
                    let who = owners.map(\.holderDescription).joined(separator: ", ")
                    if lastRound {
                        throw ServicesRefused("stopped the owners \(Self.forcedStopRounds) times and \(who) is still holding the services;"
                            + " nothing was removed — stop it first")
                    }
                    for lease in owners {
                        let budget = ServicesTeardown.teardownBudgetSeconds(lease: lease)
                        guard ServicesCommand.waitForExit(pid: lease.pid, startedAt: lease.pidStartedAt, budgetSeconds: budget) else {
                            throw ServicesRefused("pid \(lease.pid) is still running \(Int(budget))s after SIGTERM; nothing was removed —"
                                + " stop it (kill \(lease.pid)) and rerun `services reset --force`")
                        }
                    }
                }
            }
        }

        /// --force が所有者へ合図する回数の上限。根拠: 1 周で、合図した所有者が終わる間に現れた所有者を次の周で止める。
        /// 3 周で収まらないのは誰かが `up` を繰り返している状態で、黙って回り続けるより人に言う。尽きたとき = 最後の判定で
        /// 所有者がまだいれば何も消さずに止める(いなければ消す)
        private static let forcedStopRounds = 3

        private func refuseIfHeld(target: Target) throws {
            for entry in ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix) {
                switch entry.state {
                case .unreadable(let reason):
                    throw ServicesRefused("the lease \(entry.url.lastPathComponent) cannot be read (\(reason));"
                        + " rerun with --force to remove the services once its pid \(entry.pid) is no longer running")
                case .readable(let lease):
                    if !ServicesLeaseFile.isOrphan(lease, isAlive: ServicesProcessIdentity.isAlive) {
                        let how = lease.kind == .owner ? "`fleetest services down`" : "wait for the run"
                        throw ServicesRefused("\(lease.holderDescription) holds these services; stop it first (\(how)), or rerun with --force")
                    }
                }
            }
        }

        /// 控えの接続先に繋がらないとき、代わりに掃除する今の設定のランタイム。**今のランタイムが別の接続先で答えるときだけ**
        /// (答えない = 止まっているだけかもしれない。控えを捨てると、起動し直した後に資源が残る)。種別が違う回は、設定
        /// (`services.runtime`)が名指ししているときだけ —— 自動選択は、Docker が止まっているだけでも動いている Apple を返す
        static func movedRuntime(recorded: LocatedRuntime, current: LocatedRuntime?, runtimeIsSet: Bool) -> LocatedRuntime? {
            guard let current else { return nil }
            if current.kind != recorded.kind { return runtimeIsSet ? current : nil }
            return current.endpoint != recorded.endpoint ? current : nil
        }

        /// 控えの接続先に繋がらない回の判断と、利用者へ言う1行(純粋関数。`ServicesResetDecisionTests`)
        static func unreachableDecision(recorded: LocatedRuntime, force: Bool, runtimeIsSet: Bool, configPath: String,
                                        locate: () throws -> LocatedRuntime) -> (moved: LocatedRuntime?, message: String) {
            let what = "⚠️ the runtime these services were created on (\(recorded.endpoint)) does not answer"
            guard force else {
                return (nil, what + ". Start it and rerun; if you moved to another one, rerun with --force")
            }
            let why: String
            do {
                let current = try locate()
                if let moved = movedRuntime(recorded: recorded, current: current, runtimeIsSet: runtimeIsSet) {
                    return (moved, what + ", and the current one is \(moved.endpoint): anything left on the old one was not"
                        + " checked or removed; its records are cleared")
                }
                why = current.kind == recorded.kind ? "" : " (\(current.kind.rawValue) answers, but the settings do not name it)"
            } catch let error as ServicesError {
                why = " (\(error.detail))"
            } catch {
                why = " (\(error.localizedDescription))"
            }
            return (nil, what + why + ". Start it and rerun; if you moved to another runtime, set"
                + " \"services\": {\"runtime\": \"docker\" | \"apple\"} in \(configPath) and rerun with --force")
        }

        /// 控えを (種別, 接続先) の組に分ける(出た順)。読めない控えは接続先が分からないので組に入れない(全部の組が済んだ後に消す)。
        /// 読める控えが無ければ今の設定のランタイムを掃除する組が1つ
        static func runtimeGroups(_ entries: [ServicesLeaseEntry]) -> [[ServicesLeaseEntry]] {
            var groups: [[ServicesLeaseEntry]] = []
            for entry in entries {
                guard let lease = entry.lease else { continue }
                if let index = groups.firstIndex(where: {
                    $0[0].lease?.runtime == lease.runtime && $0[0].lease?.endpoint == lease.endpoint
                }) {
                    groups[index].append(entry)
                } else {
                    groups.append([entry])
                }
            }
            return groups.isEmpty ? [[]] : groups
        }

        /// 接頭辞の資源と控えを全部消す(排他の中で呼ぶ)。控えの接続先に繋がらない回は、force で接続先が変わったと分かるときだけ
        /// 今のランタイムを掃除して控えを消す(ここで抜けられないと、控えが残って run を始められないまま出口が無い)。
        /// 控えを消すのは、その控えの接続先を掃除し終えた組だけ
        private func removeEverything(target: Target, force: Bool, stoppedOwners: Bool = false) throws {
            let entries = ServicesLeaseStore.entries(stateDir: target.stateDir, prefix: target.prefix)
            // 控えの adb reverse も外す(資源ではないので失敗は警告だけ)
            ServicesAdbReverse.removeAll(entries.compactMap(\.lease).flatMap(\.adbReverse)) { ConsoleOut.out($0) }
            var removed = (containers: 0, networks: 0, volumes: 0, leases: 0)
            func clear(_ cleared: [ServicesLeaseEntry]) {
                for entry in cleared {
                    ServicesLeaseStore.remove(at: entry.url, home: NSHomeDirectory())
                    ServicesReaper.removePrivateDirectory(home: NSHomeDirectory(), pid: entry.pid)
                }
                removed.leases += cleared.count
            }
            var failed: [String] = []
            for group in Self.runtimeGroups(entries) {
                let result: (listing: Listing, failed: [String])
                do {
                    result = try sweepRuntime(of: group, target: target, force: force)
                } catch let error as ServicesError {
                    ConsoleOut.err("✗ \(error.shortDescription)")  // run の外 = 「シナリオは走らなかった」を付けない
                    throw ExitCode.failure
                }
                removed.containers += result.listing.containers.count
                removed.networks += result.listing.networks.count
                removed.volumes += result.listing.volumes.count
                failed += result.failed
                if result.failed.isEmpty { clear(group) }
            }
            guard failed.isEmpty else {
                // 消せなかったものがある組の控えとロックは残す(再試行できるように)
                for line in failed { ConsoleOut.out("⚠️ \(line)") }
                throw ExitCode.failure
            }
            clear(entries.filter { $0.lease == nil })
            ConsoleOut.out(Self.summaryLine(containers: removed.containers, networks: removed.networks, volumes: removed.volumes,
                                            leases: removed.leases, stoppedOwners: stoppedOwners))
        }

        /// 1組の控えの接続先にある接頭辞の資源を消す。failed が空なら消し終えた
        private func sweepRuntime(of group: [ServicesLeaseEntry], target: Target, force: Bool) throws
            -> (listing: Listing, failed: [String]) {
            let nothing = (listing: Listing(), failed: [String]())
            if !group.isEmpty, group.allSatisfy({ $0.lease?.runtime == ServicesLease.noRuntime }) { return nothing }
            var cli: RuntimeCLI
            do {
                cli = try ServicesCommand.runtime(for: group)
            } catch {
                // 控えが無く、宣言も代役だけなら、ランタイムが無い機械では消す資源が無い
                if group.isEmpty, ServicesFacts.declaresOnlyFakes(target.workspace) { return nothing }
                throw error
            }
            var listing = ServicesCommand.list(cli: cli, prefix: target.prefix)
            if listing.unreachable, !group.isEmpty {
                let settings = try ServicesSettings.load()
                let decision = Self.unreachableDecision(
                    recorded: cli.runtime, force: force, runtimeIsSet: settings?.runtime != nil,
                    configPath: LocalConfig.url().path) {
                    try ServicesRuntimeLocator.locate(settings: settings, allowStart: false) { ConsoleOut.out($0) }
                }
                ConsoleOut.out(decision.message)
                if let moved = decision.moved {
                    cli = RuntimeCLI(runtime: moved)
                    listing = ServicesCommand.list(cli: cli, prefix: target.prefix)
                }
            }
            let commands = cli.commands
            var failed = listing.failures
            for item in listing.containers {
                let result = cli.run(commands.containerRemove(item.id))
                report("container \(item.name)", result, item, cli: cli, listArgv: commands.listContainers, &failed)
            }
            for item in listing.networks {
                report("network \(item.name)", cli.run(commands.networkRemove(item.id)), item,
                       cli: cli, listArgv: commands.listNetworks, &failed)
            }
            for item in listing.volumes {
                report("volume \(item.name)", cli.run(commands.volumeRemove(item.name)), item,
                       cli: cli, listArgv: commands.listVolumes, &failed)
            }
            return (listing, failed)
        }

        /// 数えるのは所有者を止めた**後**なので、所有者が自分で片付けたぶんは 0 になる。止めた事実を添えて 0 を「何も無かった」と読ませない
        static func summaryLine(containers: Int, networks: Int, volumes: Int, leases: Int, stoppedOwners: Bool) -> String {
            "→ services reset: \(containers) container(s), \(networks) network(s), \(volumes) volume(s) removed; \(leases) lease(s) cleared"
                + (stoppedOwners ? " (counted after the stopped owner had removed its own resources)" : "")
        }

        private func report(_ what: String, _ result: RuntimeCLIResult, _ item: (id: String, name: String),
                            cli: RuntimeCLI, listArgv: [String], _ failed: inout [String]) {
            if ServicesTeardown.removedOrAbsent(result, name: item.name, reference: item.id, cli: cli, listArgv: listArgv) {
                ConsoleOut.out("  removed \(what)")
            } else {
                failed.append("could not remove \(what) (exit \(result.status)): \(result.tail(lines: 2))")
            }
        }
    }
}

/// 状態による拒否(run が握っている・所有者が生きている 等)。`ValidationError` は使い方の誤りとして終了コード 64 と
/// 「--help を見よ」を付けるので、引数の誤りでない拒否はこちらで投げる(終了コード 1・文言だけ。`UnlockRefused` と同じ形)。
/// ServicesRefusalExitCodeTests.swift(ServicesResetDecisionTests の拡張)が ValidationError の残りを等号で固定する
struct ServicesRefused: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
