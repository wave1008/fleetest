// `fleetest remote lock <runner|local> --holder-pid <pid> [--release]`: run の外で重い処理を撃つスクリプト(変異テストの
// 作業場の swift build / test・SUT のビルド)が、その間その機械の dispatch.lock を握る口(DR-280。1マシンで重い処理は1本 = DR-97)。
// - `local` = この Mac(`LocalDispatchLock` と同じシェル片を /bin/sh で撃つ)。親がその宛先のロックを握っている印
//   (`FT_DISPATCH_LOCK_HELD`。`regress.py` の段1がスクリプトへ渡す)があれば取りも外しもしない(親を待って詰まない)
// - 取得は待機列を1回だけ通す(待たない取得も列を通す = RR-18.9)。取れなければ待たずに断る(呼び手はその機械を使わない)
// - 持ち主は `--holder-pid`(この Mac の生きているプロセス = 呼び手のスクリプト)。生きている間は自分の run も他人の run も
//   回収しない(`RemoteDispatchUnlock.decide` は同じ発行者・同じ機械で pid が生きていれば断る)。持ち主が死んで残ったロックは
//   次の自分の run・`remote unlock` が回収する
// - 解放は控えがその持ち主のものと確かめてから、読んだ控えと同じときだけ消す(`releaseIfUnchangedCommand`)

import ArgumentParser
import FTCore
import FTRemote
import Foundation

extension RemoteCommand {
    struct Lock: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "lock",
            abstract: "Take a remote runner's dispatch lock for a process on this Mac without waiting (for scripts that"
                + " build or test on a runner outside a run), or release it with --release")

        @Argument(help: "Remote runner: a registered machine (fleetest remote machines), a raw user@host/host, or `local` for this Mac")
        var runner: String

        @Option(name: .customLong("holder-pid"),
                help: "The process on this Mac that holds the lock while it is alive (usually the calling script)")
        var holderPid: Int32

        @Option(name: .customLong("remote-dir"),
                help: "Runner-only base directory on the remote host (default: the machine registry's entry, or ~/fleetest-runner)")
        var remoteDir: String?

        @Flag(name: .customLong("release"), help: "Release the lock if this holder still holds it")
        var release = false

        func validate() throws {
            guard holderPid > 0 else { throw ValidationError("--holder-pid must be a positive pid") }
            if remoteDir != nil, MachineDispatch.isExplicitLocal(runner) {
                throw ValidationError("--remote-dir does not apply to local: this Mac's dispatch lock lives in ~/.fleetest")
            }
        }

        func run() async throws {
            let isLocal = MachineDispatch.isExplicitLocal(runner)
            let target: String
            let home: String
            let shell: (String) throws -> Shell.Result
            if isLocal {
                target = DispatchLockHandoff.localTarget
                home = NSHomeDirectory()
                shell = { try Shell.run(["/bin/sh", "-c", $0], timeout: LocalDispatchLock.commandTimeoutSeconds) }
            } else {
                let resolved = try RemoteHostResolver.resolve(rawHost: runner, remoteDirOverride: remoteDir)
                target = resolved.hostSpec.sshTarget
                home = try Clean.resolveLayout(target: target, remoteDirRaw: resolved.remoteDirRaw).home
                shell = { try Shell.run(setupSSHBase + [target, $0]) }
            }
            if DispatchLockHandoff.isHeldByParent(environment: ProcessInfo.processInfo.environment, sshTarget: target) {
                ConsoleOut.out("held by parent: the dispatch lock on \(target) is already held by the caller's parent; nothing to do")
                return
            }
            if release {
                try releaseLock(target: target, home: home, shell: shell)
            } else {
                try acquireLock(target: target, home: home, shell: shell, isLocal: isLocal)
            }
        }

        private func acquireLock(target: String, home: String, shell: (String) throws -> Shell.Result,
                                 isLocal: Bool) throws {
            guard ProcessLiveness.isAlive(holderPid) else {
                throw ValidationError("--holder-pid \(holderPid) is not running on this Mac")
            }
            let issuer = LocalConfig.resolveIssuerId()
            let info = RemoteDispatchLockInfo.now(
                issuerHost: ProcessInfo.processInfo.hostName, pid: holderPid, issuer: issuer)
            let ticket = RemoteDispatchQueue.resolveTicket(
                environment: ProcessInfo.processInfo.environment, issuer: issuer,
                runGroup: nil, pid: holderPid, now: Date())
            let result = try shell(RemoteDispatchQueue.enqueueAndTryAcquireCommand(home: home, ticket: ticket, info: info))
            guard isLocal || result.status != 255 else {
                throw RemoteDispatchError.remoteSetupFailed("cannot reach \(target) over ssh (status 255)\n\(result.tail)")
            }
            let outcome = RemoteDispatchQueue.parseOutcome(result.output, ticket: ticket)
            if outcome != .acquired {
                _ = try? shell(RemoteDispatchQueue.dequeueCommand(home: home, ticket: ticket))
            }
            guard let outcome else {
                throw RemoteDispatchError.remoteSetupFailed(
                    "could not read the dispatch queue on \(target) (status \(result.status))\n\(result.tail)")
            }
            // 同じ持ち主が既に握っている(呼び手のサブシェルが取った等)= 取れている
            if case .held(_, _, let holder?) = outcome, Self.isSameHolder(holder, holderPid: holderPid, myIssuer: issuer,
                                                                           myHost: ProcessInfo.processInfo.hostName) {
                ConsoleOut.out("taken: the dispatch lock on \(target) is already held for pid \(holderPid)")
                return
            }
            if let refusal = Self.refusal(outcome) {
                ConsoleOut.out("not taken: \(refusal)")
                throw ExitCode(3)
            }
            ConsoleOut.out("taken: the dispatch lock on \(target) is held for pid \(holderPid)")
        }

        private func releaseLock(target: String, home: String, shell: (String) throws -> Shell.Result) throws {
            let probe = try shell(RemoteDispatchLock.probeCommand(home: home))
            guard probe.status == 0, let parsed = RemoteDispatchLock.parseProbe(probe.output) else {
                throw RemoteDispatchError.remoteSetupFailed(
                    "could not read the dispatch lock on \(target) (status \(probe.status))\n\(probe.tail)")
            }
            guard let observed = Self.releasableInfoText(
                probe: parsed, infoText: RemoteDispatchLock.probeInfoText(probe.output), holderPid: holderPid,
                myIssuer: LocalConfig.resolveIssuerId(), myHost: ProcessInfo.processInfo.hostName) else {
                ConsoleOut.out("not released: the dispatch lock on \(target) is not held for pid \(holderPid)")
                return
            }
            let result = try shell(RemoteDispatchLock.releaseIfUnchangedCommand(home: home, observedInfo: observed))
            guard result.status == 0, RemoteDispatchLock.releasedIfUnchanged(result.output) else {
                ConsoleOut.out("not released: the dispatch lock on \(target) changed hands while it was being checked")
                return
            }
            ConsoleOut.out("released: the dispatch lock on \(target)")
        }

        /// 取れなかった理由(nil = 取れた)
        static func refusal(_ outcome: RemoteDispatchQueue.Outcome) -> String? {
            switch outcome {
            case .acquired:
                return nil
            case .held(_, _, let holder):
                return "another dispatch holds this runner (\(RemoteDispatchLock.holderSummary(holder)))"
            case .waiting(let position, _, _):
                return "\(position - 1) dispatch(es) are waiting for this runner ahead of this lock"
            }
        }

        /// 解放してよい控えの生テキスト。**この Mac・同じ発行者・同じ pid が取ったものだけ**(他人・別の持ち主のロックは消さない)
        static func releasableInfoText(probe: RemoteDispatchLock.Probe, infoText: String?, holderPid: Int32,
                                       myIssuer: String, myHost: String) -> String? {
            guard case .held(let info?) = probe, let infoText,
                  isSameHolder(info, holderPid: holderPid, myIssuer: myIssuer, myHost: myHost) else { return nil }
            return infoText
        }

        static func isSameHolder(_ info: RemoteDispatchLockInfo, holderPid: Int32, myIssuer: String, myHost: String) -> Bool {
            info.pid == holderPid && info.issuer == myIssuer
                && info.issuerHost.caseInsensitiveCompare(myHost) == .orderedSame
        }
    }
}
