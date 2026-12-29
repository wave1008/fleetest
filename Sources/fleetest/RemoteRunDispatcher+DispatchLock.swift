// RemoteRunDispatcher+DispatchLock.swift
// 同一ホストへの二重ディスパッチ防止(dispatch.lock の取得・解放・待機列・古いロックの自動解放。RR-5)。本体は RemoteRunDispatcher.swift

import FTAndroid
import FTBridgeClient
import FTCore
import FTRemote
import Foundation

/// 1つの親(`DispatchPrelock.live`)か単発のディスパッチが各宛先に置いたロックの控えと、**外せたか分からないもの**(解放の ssh が届かなかった・
/// 取得の ssh が途中で切れた)。控えないと、向こうに残った自分の生きた pid のロックに自分の取り直しが断られ続け、
/// run の終わりにも外れない。外し直しは控えと同じ中身のときだけ(`releaseIfUnchangedCommand`)—— 届かなかったと見えた解放が
/// 実は効いていて、別の run が取った後かもしれない
final class DispatchLockLeftovers: Sendable {
    struct Entry: Equatable, Sendable {
        let machine: String
        let home: String
        let info: RemoteDispatchLockInfo
        var uncertain: Bool
    }
    private let entries = LockedValue<[String: Entry]>([:])

    func note(target: String, _ entry: Entry) { entries.withLock { $0[target] = entry } }
    /// 握っていると控えたロックの解放が届かなかった
    func markUncertain(target: String) { entries.withLock { $0[target]?.uncertain = true } }
    func forget(target: String) { entries.withLock { $0[target] = nil } }
    func entry(target: String) -> Entry? { entries.withLock { $0[target] } }
    func uncertain(target: String) -> Entry? { entries.withLock { $0[target].flatMap { $0.uncertain ? $0 : nil } } }
    var uncertainMachines: [String] {
        entries.withLock { $0.values.filter(\.uncertain).map(\.machine).sorted() }
    }
}

extension RemoteRunDispatcher {
    // MARK: - 2. 同一ホストへの二重ディスパッチ防止(RR-5)

    /// **この宛先の**ロックを親(fan-out)が先に取っているか(`FT_DISPATCH_LOCK_HELD`)。
    /// 印が無ければ自分で取る —— 単発 `run --runner`(親が居ない)はこの縮退で
    /// そのまま動くので、モードの分岐を持たない
    var parentHoldsThisLock: Bool {
        DispatchLockHandoff.isHeldByParent(
            environment: ProcessInfo.processInfo.environment, sshTarget: host.sshTarget)
    }

    /// **親(fan-out)が子より先にこのホストのロックを取る口**(`DispatchPrelock` が唯一の呼び手)。
    /// 取得は子とまったく同じ `acquireDispatchLock`(待機列 FIFO 経由)を通す ——
    /// 2つ目の取得実装を作らない。ついでに接続で採れたハードウェア UUID を控える
    /// (**順序の鍵**。キャッシュに無い機械はこれより前に `probeHardwareUUIDAsParent` が採る)。
    ///
    /// **info.json に載る pid はこの親の pid** になる —— 親が死んでロックが残った場合の
    /// 自動回収(`autoReleaseOurStaleLock` → `RemoteDispatchUnlock.decideAutomaticSweep`)は
    /// 「自分の発行者・この機械・死んだ pid」で判定するので、**子が取っていたときと同じに効く**。
    ///
    /// **この呼び出し専用の中断観測を張る** —— `dispatch()`/`dispatchApi()` と違い、ここは
    /// `DispatchPrelock` から直接呼ばれるので囲む観測が無い。待機列で待っている間の Ctrl-C を
    /// 待ち続けさせない(1と同じ理由)。`InterruptRelay` は多重登録を許すので、呼び出し元
    /// (`DispatchPrelock`)が自分の中断観測を別に持っていても共存する
    func acquireDispatchLockAsParent(project: TestProject, runGroup: String?) throws -> RemoteLayout {
        let (layout, session) = try resolveLayout()
        cacheHardwareUUID(project: project, session: session)
        let interruptFlag = DispatchInterruptFlag()
        // catchUp: 登録より前(上の resolveLayout の ssh の間)に来た中断も見て、待機列で待たずに抜ける
        let relay = InterruptRelay.observing(catchUp: true) { interruptFlag.mark() }
        defer { relay.stop() }
        try acquireDispatchLockReclaimingOnCut(layout: layout, runGroup: runGroup, interruptFlag: interruptFlag)
        return layout
    }

    /// 取得の ssh が切れて残ったかもしれないロックを、その場で1回だけ外してから投げ直す。残すと、印の無い子が
    /// 生きた親の pid のロックに断られ、終了 1(シナリオの失敗)で終わり続ける。前からの控えで断られた回は撃ち直さない(二度待つだけ)
    func acquireDispatchLockReclaimingOnCut(layout: RemoteLayout, runGroup: String?,
                                            interruptFlag: DispatchInterruptFlag) throws {
        let hadLeftover = lockLeftovers.uncertain(target: host.sshTarget) != nil
        do {
            try acquireDispatchLock(layout: layout, runGroup: runGroup, interruptFlag: interruptFlag)
        } catch {
            if !hadLeftover { try? reclaimLeftoverLock() }
            throw error
        }
    }

    /// 向こうの run が**始まっていない・正常に終わった**と終了コードから確定するか(生死を確かめずに外してよい)。
    /// 0/1 = 正常終了。125 = 適合の不一致・122 = 適合を確かめられなかった: どちらも run を始める前の断りで、向こうに run は居ない
    /// (届かないホストへ生死の照会を撃っても失敗し、ロックが残り続ける)
    static func subRunNeverStartedOrEndedNormally(exitCode: Int32?) -> Bool {
        guard let exitCode else { return false }
        return exitCode == 0 || exitCode == 1
            || exitCode == RemoteDispatchExit.incompatible || exitCode == RemoteDispatchExit.unreachable
    }

    /// 上で取ったロックを外す(親の defer から。成功・失敗・中断のいずれでも1回)。
    /// **`exitCode` が 0/1(正常終了)なら無条件に外す**。それ以外(timeout・ssh 断・
    /// SIGKILL 等。**不明(nil)も含む** —— 不明を正常と混同しない)は、親はこの子が使った
    /// `reportDir`(ディスパッチ単位の stamp)を知らないので `releaseLockIfRunEnded` は使えない ——
    /// 代わりに `liveDispatchedRunPIDs`(このホストに生きているディスパッチが。base は問わない
    /// **どれか**あるか)で確かめてから外す。`autoReleaseOurStaleLock` と同じ生死判定を共有する
    /// (2つ目の判定を作らない)
    func releaseDispatchLockAsParent(layout: RemoteLayout, exitCode: Int32?) {
        guard Self.subRunNeverStartedOrEndedNormally(exitCode: exitCode) else {
            guard let livePIDs = liveDispatchedRunPIDs(layout: layout), livePIDs.isEmpty else {
                log("==> \(host.sshTarget): keeping the dispatch lock (the sub-run did not exit"
                    + " normally and a dispatched run may still be alive there — the next dispatch"
                    + " reclaims it once it has ended)")
                return
            }
            releaseDispatchLock(layout: layout)
            return
        }
        releaseDispatchLock(layout: layout)
    }

    /// **親が順序を決める前に、ハードウェア UUID だけを先に採る口**(`DispatchPrelock` が唯一の呼び手)。
    /// ロックには触らない —— 順序は取得より前に決まっている必要があるので、この1往復だけが先に走る。
    ///
    /// 採取は接続の1往復(`resolveLayout`)に相乗りし、控えるのも既存の `cacheHardwareUUID` ——
    /// **2つ目の採取実装(ssh コマンドの組み立て・facts への書き込み)を作らない**。
    /// **呼ぶのはキャッシュに無い機械だけ**(呼び手の責任。ここは無条件に1往復する)。
    /// 戻り値 nil = 接続はできたが読めなかった(不明のまま最後尾)
    func probeHardwareUUIDAsParent(project: TestProject) throws -> String? {
        let (_, session) = try resolveLayout()
        return cacheHardwareUUID(project: project, session: session)
    }

    /// フリート内の重複は FleetProfile.validate で防げるが、別フリート・別人・CLI/GUI 併走に
    /// よる同一ホストへの二重実行はここでしか防げない。**単発の `run --runner` でも常に取得する**
    /// (フリート専用の仕組みにしない ―― 競合はフリートかどうかと無関係にホスト単位で起きる)。
    ///
    /// 取得は **FIFO の待機列経由**(`RemoteDispatchQueue`)。1往復で「並ぶ → 失効チケットを掃く →
    /// 先頭なら mkdir でロックを取る」まで行い、`--wait-lock` の撃ち直しがそのままチケットの
    /// ハートビートを兼ねる(別に touch を撃たない)。**中断・クラッシュでチケットが残っても
    /// `RemoteDispatchQueue.staleSeconds`(30秒)で失効する**ので defer で消しに行かない
    /// (中断時に ssh を1本増やさない)。
    ///
    /// **待機ループは毎周 `interruptFlag` を見る**(`LocalDispatchLock.acquire` と同じ挙動へ揃える)。
    /// 見ないと、待機列で順番待ちの間に Ctrl-C を受けても止まらず、順番が来た瞬間にロックを取って
    /// 実際のリモート run(prepareWorkspace 以降)まで進んでしまう
    /// 戻り値 = 取るまでに待機列で待ったか(待った後は呼び手がランナーのツールを照合し直す)
    @discardableResult
    func acquireDispatchLock(layout: RemoteLayout, runGroup: String?,
                                     interruptFlag: DispatchInterruptFlag) throws -> Bool {
        if parentHoldsThisLock {
            // 親(fan-out)が全機械ぶんを順序どおりに取り切ってから起こした子。ここで取りに行くと
            // **自分の親が握っているロックを待って**進まない
            log("==> the dispatch lock on \(host.sshTarget) is already held by this run's parent")
            return false
        }
        log("==> acquiring dispatch lock on \(host.sshTarget)")
        let info = RemoteDispatchLockInfo.now(
            issuerHost: LocalHostName.current, pid: ProcessInfo.processInfo.processIdentifier,
            issuer: LocalConfig.resolveIssuerId())
        try reclaimLeftoverLock()
        func noteLock(uncertain: Bool) {
            lockLeftovers.note(target: host.sshTarget, .init(
                machine: hostLabel ?? host.sshTarget, home: layout.home, info: info, uncertain: uncertain))
        }
        let ticket = RemoteDispatchQueue.resolveTicket(
            environment: ProcessInfo.processInfo.environment, issuer: LocalConfig.resolveIssuerId(),
            runGroup: runGroup, pid: ProcessInfo.processInfo.processIdentifier, now: Date())
        if forceLock {
            log("warning: --force-lock is stealing the dispatch lock on \(host.sshTarget)"
                + " (any dispatch it was protecting may still be running)")
            // 奪う側が列に残り続けないよう、先に自分のチケットを消す
            dequeueTicket(layout: layout, ticket: ticket)
            do {
                _ = try sshCapture(RemoteDispatchLock.forceAcquireCommand(home: layout.home, info: info))
            } catch {
                guard Self.isTransportFailure(error) else { throw error }
                noteLock(uncertain: true)
                throw RemoteDispatchError.unreachable(["cannot reach \(host.sshTarget) over ssh (\(describe(error)))"])
            }
            noteLock(uncertain: false)
            return false
        }
        var announcedKeptLock = false
        var elapsed = 0
        while true {
            let result: Shell.Result
            do {
                result = try Shell.run(sshBase + [host.sshTarget,
                                                  RemoteDispatchQueue.enqueueAndTryAcquireCommand(
                                                    home: layout.home, ticket: ticket, info: info)],
                                       timeout: Self.sshCaptureTimeoutSeconds)
            } catch where Self.isTransportFailure(error) {
                noteLock(uncertain: true)
                throw RemoteDispatchError.unreachable(["cannot reach \(host.sshTarget) over ssh (\(describe(error)))"])
            }
            // 到達不能は待って直る種類の失敗ではない。**チケットを消しに行かない**(向こうへ届かない)
            guard result.status != Self.sshOwnFailureStatus else {
                noteLock(uncertain: true)
                throw RemoteDispatchError.unreachable([
                    "cannot reach \(host.sshTarget) over ssh (status \(result.status))\n\(result.tail)"])
            }
            guard let outcome = RemoteDispatchQueue.parseOutcome(result.output, ticket: ticket) else {
                // 並べなかった/シェルのエラーで判定語が読めない ―― 既存のエラー経路へ倒す
                dequeueTicket(layout: layout, ticket: ticket)
                let existing = try? sshCapture(RemoteDispatchLock.readCommand(home: layout.home))
                throw RemoteDispatchError.remoteSetupFailed(Self.dispatchLockFailureMessage(
                    status: result.status, lockRead: existing, tail: result.tail,
                    sshTarget: host.sshTarget))
            }
            let position: Int
            let total: Int
            let holder: RemoteDispatchLockInfo?
            switch outcome {
            case .acquired:
                // 向こうで自分のチケットは消えている(enqueueAndTryAcquireCommand が消す)
                noteLock(uncertain: false)
                return elapsed > 0
            case .waiting(let p, let t, let h), .held(let p, let t, let h):
                position = p
                total = t
                holder = h
            }
            // 取れなかった = 誰かが掴んでいる。**自分の死んだディスパッチなら回収する**(列の先頭でなくても試す ——
            // 先頭が他の利用者だと、こちらの死んだロックを回収できるのは自分だけ)
            // (毎周試す ―― 待ち始めた時点では保持者が生きているのが普通なので初回はほぼ必ず
            // 空振りし、待っている間に保持者が死ぬことがある。判定は pid の生死だけなので
            // 毎周撃っても安い。LocalDispatchLock.acquire と同じ規律)
            switch autoReleaseOurStaleLock(layout: layout) {
            case .released:
                continue // 待機列経由で撃ち直す
            case .keptBecauseRunIsAlive(let reason):
                // 向こうで run が生きているので、待てるなら待つ(待たないならそのまま落とす)。
                // 定型文(heldMessage)は unlock を勧めるので使わない(unlock も同じ理由で断る)
                guard waitLock != nil else {
                    dequeueTicket(layout: layout, ticket: ticket)
                    // 待機の状態を作らずに断る唯一の経路。記録は同じ形で書く(refused() と同じ意味 = 待たずに断った)
                    DispatchRefusalReport.write(.init(limitSeconds: nil, waitedSeconds: elapsed))
                    throw RemoteDispatchError.remoteSetupFailed(
                        "the dispatch lock on \(host.sshTarget) belongs to an earlier dispatch of yours"
                        + " from this Mac that is no longer running here, so it was not released:"
                        + " \(reason)")
                }
                // 待つ理由を1回だけ言う。待機行は控えの持ち主(= もう居ない手元の pid)しか名指さないので、
                // 言わないと「死んだ pid を待ち続けている」ようにしか読めない
                if !announcedKeptLock {
                    announcedKeptLock = true
                    log("==> the dispatch lock on \(host.sshTarget) was left by an earlier dispatch of yours"
                        + " whose run is still going there — waiting for it to end: \(reason)")
                }
            case .notOurs:
                break
            }
            let status = DispatchWaitStatus(
                target: host.sshTarget, position: position, total: total,
                holder: holder,
                elapsedSeconds: elapsed, limitSeconds: waitLock)
            guard let limitSeconds = waitLock else {
                dequeueTicket(layout: layout, ticket: ticket)
                throw RemoteDispatchError.remoteSetupFailed(
                    status.refused())
            }
            // **ログと NDJSON イベントは同じ式で出す**(判断を2つ持たない ―― 片方だけ刻みが
            // 変わると端末と拡張で見える回数が食い違う)。shouldLogProgress は elapsed == 0 でも
            // true を返すので、分岐は「初回の文言か経過の文言か」だけ
            if WaitLockPolling.shouldLogProgress(elapsedSeconds: elapsed) {
                log(elapsed == 0 ? status.queuedLine : status.stillQueuedLine)
                emitDispatchWaiting(status)
            }
            // **中断は待機列から抜けて throw する**(LocalDispatchLock.acquire と同じ挙動)。
            // ロックはまだ取れていないので外す物は無い ―― 消すのはチケットだけ
            guard !interruptFlag.interrupted else {
                dequeueTicket(layout: layout, ticket: ticket)
                throw RemoteDispatchError.remoteSetupFailed(
                    "interrupted while queued for the dispatch lock on \(host.sshTarget)"
                    + " (waited \(elapsed)s) — left the queue")
            }
            guard WaitLockPolling.decide(elapsedSeconds: elapsed,
                                         limitSeconds: limitSeconds) == .retry else {
                dequeueTicket(layout: layout, ticket: ticket)
                throw RemoteDispatchError.remoteSetupFailed(
                    status.refused())
            }
            let nap = WaitLockPolling.nextSleepSeconds(elapsedSeconds: elapsed, limitSeconds: limitSeconds)
            Thread.sleep(forTimeInterval: Double(nap))
            elapsed += nap
        }
    }

    /// 待機の事実を `fleetest api run` の NDJSON へ出す(**apiRun のときだけ** ―― cliRun の
    /// stdout は人間向けなので普段どおりのログのまま)。押した人に無言で止まって見えるのを防ぐのが目的で、
    /// 数字・保持者はログと同じ1つの値(`DispatchWaitStatus`)から採る。
    /// **machine は拡張のモニタータイル・run レーンと同じ名前空間**にする ―― `hostLabel`
    /// (`--runner` の生値 = 登録簿の machine 名)があればそれ、無ければ ssh 宛先
    /// (エイリアスが無い経路。host をそのまま名乗るほうが、拡張に空欄を出すより読める)。
    /// 1行の組み立ては `ApiDispatchWaitingEvent.emit`(手元のロックと共有する1箇所)
    private func emitDispatchWaiting(_ status: DispatchWaitStatus) {
        guard mode == .apiRun else { return }
        ApiDispatchWaitingEvent.emit(machine: hostLabel ?? host.sshTarget, status: status)
    }

    /// 待つのをやめた/失敗したときに**自分のチケットだけ**消す(他人の待機には触らない)。
    /// 失敗は無視する ―― 消せなくても staleSeconds で失効するので、ここで run を落とす価値は無い
    private func dequeueTicket(layout: RemoteLayout, ticket: DispatchTicket) {
        _ = try? sshCapture(RemoteDispatchQueue.dequeueCommand(home: layout.home, ticket: ticket))
    }

    private enum StaleLockDecision {
        case released
        /// 自分の死んだディスパッチのロックだが、ランナー上でその run は生きていた/確かめられなかった
        case keptBecauseRunIsAlive(String)
        /// 他人・他機・自分の生きているディスパッチのロック(そのまま待たせる)
        case notOurs
    }

    /// **自分の死んだディスパッチが残したロックは自動で回収する**。判定は `remote unlock`/
    /// モニター起動時の自動掃除(StaleLockSweep)と同じ `RemoteDispatchUnlock.decideAutomaticSweep`
    /// を共有する(同じ規則を2箇所に持たない)。他人・他機のロックは release を返さない(refuse)
    private func autoReleaseOurStaleLock(layout: RemoteLayout) -> StaleLockDecision {
        let existing = try? sshCapture(RemoteDispatchLock.readCommand(home: layout.home))
        let sweep = Self.staleLockAutoRelease(
            lockRead: existing, myIssuer: LocalConfig.resolveIssuerId(),
            myHost: LocalHostName.current, pidAlive: ProcessLiveness.isAlive,
            startTime: ProcessLiveness.startTime)
        guard case .release = sweep else { return .notOurs }
        switch RemoteDispatchUnlock.guardingLiveRemoteRun(
            sweep, livePIDs: liveDispatchedRunPIDs(layout: layout)) {
        case .release(let reason):
            // 読んだ控えと同じときだけ消す(RemoteDispatchLock.releaseIfUnchangedCommand)。入れ替わっていれば
            // 新しい持ち主のロックなので触らず、取得の待ちへ戻す
            guard let existing,
                  let released = try? sshCapture(RemoteDispatchLock.releaseIfUnchangedCommand(
                      home: layout.home, observedInfo: existing)),
                  RemoteDispatchLock.releasedIfUnchanged(released) else { return .notOurs }
            log("==> auto-releasing a stale dispatch lock on \(host.sshTarget) left by a dead process"
                + " of ours (\(reason))")
            return .released
        case .refuse(let reason):
            return .keptBecauseRunIsAlive(reason)
        case .nothingToDo:
            return .notOurs
        }
    }

    /// ランナー上でディスパッチの run が生きている pid。ssh に失敗したら nil(= 確かめられなかった。guardingLiveRemoteRun は外さない側に倒す)。
    /// **base で絞らない**(`liveDispatchedRunsAnyBaseCommand`): ロックは機械に1本(`~/.fleetest`)で、控えに base は残らない。
    /// 前のディスパッチが別の `--remote-dir` で走っていれば、今の base の pgrep は生きた run を「居ない」と答えてロックを外す
    private func liveDispatchedRunPIDs(layout: RemoteLayout) -> [Int32]? {
        guard let probe = try? Shell.run(sshBase + [host.sshTarget,
                                                    RemoteDispatchLock.liveDispatchedRunsAnyBaseCommand()]),
              probe.status == 0 else { return nil }
        return RemoteDispatchLock.parseLivePIDs(probe.output)
    }

    /// 取得失敗のあと、既存ロックの控え(生の JSON テキスト。読めなければ nil・空はロック不在)から
    /// 「自分のこの機械の死んだディスパッチなら自動回収してよいか」を判定する。純粋関数
    /// (I/O は呼び出し側)。空(誰も掴んでいない)・読めない(ssh 失敗)は `.nothingToDo` —— 回収する
    /// 対象が無い/判定できないので、通常のエラー文言(dispatchLockFailureMessage)に任せる
    static func staleLockAutoRelease(
        lockRead: String?, myIssuer: String, myHost: String, pidAlive: (Int32) -> Bool,
        startTime: (Int32) -> Date?
    ) -> RemoteDispatchUnlock.Decision {
        guard let lockRead, !lockRead.isEmpty else { return .nothingToDo }
        let probe = RemoteDispatchLock.Probe.held(RemoteDispatchLock.decode(lockRead))
        return RemoteDispatchUnlock.decideAutomaticSweep(
            probe: probe, myIssuer: myIssuer, myHost: myHost, pidAlive: pidAlive, startTime: startTime)
    }

    /// 取得失敗(status ≠ 0・≠ 255)の文言。読めた控えが**空**(readCommand は不在でも exit 0 で
    /// 空を返す)なら誰も掴んでいない = mkdir 自体が失敗した(権限・ディスク・base の誤り)ので
    /// 「held by …」ではなく stderr をそのまま出す。控えが読めない(nil)・壊れている(decode 不能)
    /// ときは holder unknown の held 文言のまま。
    /// **`scope` は文言だけ**を分ける(手元のロック = `LocalDispatchLock` もこの仕分けを共有する
    /// = 2つ目の実装を作らない)。既定はリモート
    static func dispatchLockFailureMessage(status: Int32, lockRead: String?, tail: String,
                                           sshTarget: String,
                                           scope: DispatchLockScope = .remoteHost) -> String {
        if let lockRead, lockRead.isEmpty {
            let detail = tail.isEmpty
                ? " — no error output; if another dispatch finished just now, retry"
                : ":\n\(tail)"
            let statusLabel = scope == .remoteHost ? "ssh status" : "shell status"
            return "could not create the dispatch lock on \(sshTarget) (\(statusLabel) \(status))\(detail)"
        }
        return RemoteDispatchLock.heldMessage(lockRead.flatMap(RemoteDispatchLock.decode), scope: scope)
    }

    /// 代行を待つ上限(秒)。終了スクリプトの所要は利用者しだいで上限を導けない。ロックを握ったまま待つので、他人の残骸の片付けに
    /// 自分の run と後ろの待機列を付き合わせないための値(5分)。尽きたら知らせて先へ進む。中断したときはロックを外して抜ける。
    /// どちらも向こうの代行は走り続けうる。**同じ発行者の孤児なら、続く run が `RunHookRunner.begin` でその終わりを上限なしに待つ**
    /// (同じ `data/` とポートを使うので重ねられない。待ちは 60 秒ごとに、止める相手の pid 付きで知らせる)
    static let reapOrphanedHooksTimeoutSeconds: Double = 300

    /// **ロックを取った直後に、全発行者ぶんの孤児 hooks を代行実行する**(RR-18.1 #6)。
    /// 孤児が掴んでいるのはポート = ホスト全体の資源なので、他人の死んだ run の残骸でも自分の
    /// run が詰まる。ロック保持中に撃つので、**生きている run の hooks を触ることはない**
    /// (加えて `hooks reap` 自身が pid の生死で判定する)。
    /// 失敗も出力も run の成否には効かせない —— 片付けの失敗でディスパッチを止めない
    func reapOrphanedHooksAcrossIssuers(layout: RemoteLayout) {
        let command = RemoteHooksReap.commandAcrossIssuers(layout: layout, quiet: true)
        // 非ゼロ(ssh 断など・中断で ssh を止めた回)の出力を「代行した」と言わない。掃除は次のディスパッチでも走るので黙って抜ける
        let result: (status: Int32, output: String)
        do {
            result = try Self.runRelayingInterrupt(sshBase + [host.sshTarget, command],
                                                   timeoutSeconds: Self.reapOrphanedHooksTimeoutSeconds)
        } catch {
            // 時限切れを無言にしない(向こうの終了スクリプトは走り続けていることがある)
            log("⚠️ gave up waiting for the teardown scripts left behind on \(host.sshTarget)"
                + " (\(error.localizedDescription)); continuing with this run")
            return
        }
        guard result.status == 0 else { return }
        let trimmed = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            log("==> reaped teardown scripts left behind on \(host.sshTarget)\n\(trimmed)")
        }
    }

    /// 中断をその子へ中継しながら出力を集める(`Shell.run` は中継できない)。期限切れは `ShellError.timedOut`。
    /// 呼び手は戻った直後に中断を判定すること(中断で止めた子も非ゼロの終了として戻る)
    static func runRelayingInterrupt(_ argv: [String],
                                     timeoutSeconds: Double) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = argv
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let waitExit = ProcessExitWait.prepareTimed(process)  // 契約: run() より前に設定
        try process.run()
        // catchUp: 起こすまでの間に来た中断も届ける
        let relay = InterruptRelay.forwarding(to: process, catchUp: true)
        defer { relay.stop() }
        let collected = LockedValue(Data())
        let readDone = DispatchSemaphore(value: 0)
        let handle = pipe.fileHandleForReading
        DedicatedThread.start(name: "fleetest.remote.reap") {
            while autoreleasepool(invoking: { () -> Bool in
                let chunk = handle.availableData
                if chunk.isEmpty { return false }
                collected.withLock { $0.append(chunk) }
                return true
            }) {}
            readDone.signal()
        }
        if waitExit(.now() + timeoutSeconds) == .timedOut {
            process.terminate()
            if waitExit(.now() + Shell.killGraceSeconds) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = waitExit(.distantFuture)
            }
            throw ShellError.timedOut(args: argv, seconds: timeoutSeconds)
        }
        _ = readDone.wait(timeout: .now() + Shell.outputDrainGraceSeconds)
        return (process.terminationStatus, String(decoding: collected.withLock { $0 }, as: UTF8.self))
    }

    /// **正常終了(exit 0/1)以外(中断・timeout・ssh 断)は、回収へ入る前にこの判定を通してから
    /// ロックを外す**(正常終了は呼び出し側の末尾の defer が run の生死を見ずに外す)。
    /// 中断の場合は回収(録画の rsync)が数十秒かかり、その間に中断の猶予が尽きて SIGKILL されると
    /// defer に届かずロックが残る(実測: 3 機とも `collecting recordings` の最中に刺されて
    /// 残った)。timeout・ssh 断の場合は向こうの run がまだ後始末中かもしれず、無条件に外すと
    /// 次の run が同じ機械に重なる。外すのはこのディスパッチの run がランナーに居ないと
    /// 確かめられたときだけ(`releaseIfRunEndedCommand`)。回収は日時付きの dispatch
    /// ディレクトリと results/ しか読まないのでロックは要らない。外せなかったら呼び出し側が
    /// ロックを残したまま進む(次のディスパッチの自動回収 = `autoReleaseOurStaleLock` に任せる)
    func releaseLockIfRunEnded(layout: RemoteLayout, reportDir: String) -> Bool {
        // 親が握っているロックはここでは外さない(解放の持ち主は親の1箇所だけ)
        guard !parentHoldsThisLock else { return false }
        guard let info = lockLeftovers.entry(target: host.sshTarget)?.info,
              let observed = RemoteDispatchLock.encode(info),
              let output = try? sshCapture(RemoteDispatchLock.releaseIfRunEndedCommand(
                home: layout.home, reportDir: reportDir, observedInfo: observed)) else { return false }
        if RemoteDispatchLock.releasedEarly(output) {
            log("==> released the dispatch lock before collecting"
                + " (the run had already ended on \(host.sshTarget))")
        } else if RemoteDispatchLock.lockChanged(output) {
            // 自分のロックはもう無い = 末尾の解放にも残す理由が無い
            log(lockChangedHandsMessage)
        } else {
            return false
        }
        lockLeftovers.forget(target: host.sshTarget)
        return true
    }

    /// ssh が終わった直後の、run 全体のロック(RR-8.5)の後始末。手元の発行元へ「この dispatch の ssh が終わった」と知らせ、
    /// その dispatch の持ち分が持ち主不明になったときだけ、向こうの run の終わりを確かめ直して知らせる(`RunLockRecheck`)。
    /// **中断されたら確かめ直さない**(中断の後は誰もそのキーを待てない。Ctrl-C が上限 + 猶予まで戻らなくなる)。
    /// `exitCode` が 0/1 で中断でないなら向こうの run は正常に終わっている(ssh を撃たずに「終わった」とする)。
    /// 向こうに作らせた転送のソケットのファイルは、最後に best effort で消す
    func finishLockLink(_ link: RemoteLockLink?, reportDir: String, exitCode: Int32?, interruptFlag: DispatchInterruptFlag) {
        guard let link else { return }
        defer { _ = try? sshCapture("rm -f \(RemoteShell.quote(link.remotePath))") }
        guard let control = try? RunLockControl.connect(path: link.controlSocket) else {
            log("==> cannot reach the run lock server of the issuer; locks held on \(hostLabel ?? host.sshTarget) stay unavailable until the run ends")
            return
        }
        let knownEnded = exitCode.map { !Self.shouldAwaitRemoteRunEnd(exitCode: $0, interrupted: interruptFlag.interrupted) } ?? false
        let outcome = RunLockRecheck.run(
            listener: link.machineSocket, control: control,
            runEnded: { knownEnded || remoteRunHasEnded(reportDir: reportDir) },
            interrupted: { interruptFlag.interrupted },
            sleep: { duration in
                // 中断に気付けるよう細かく眠る(根拠: 中断から確かめ直しを止めるまでの遅れを 0.2 秒に収める)
                var remaining = Double(DurationConversion.milliseconds(duration)) / 1000
                while remaining > 0, !interruptFlag.interrupted {
                    Thread.sleep(forTimeInterval: min(0.2, remaining))
                    remaining -= 0.2
                }
            })
        switch outcome {
        case .released: log("==> the run on \(hostLabel ?? host.sshTarget) has ended; its lost lock owners were released")
        case .gaveUp:
            log("==> could not confirm that the run on \(hostLabel ?? host.sshTarget) has ended; keys its scenarios held stay unavailable until the run ends")
        case .noUnknownKeys, .unreachable, .issuerClosed, .interrupted, .noOneElse: break
        }
    }

    /// 向こうの run が終わったか(この dispatch の `--report-dir` を引数に持つプロセスが居ない)。ssh が通らなければ false(終わったと言わない)
    private func remoteRunHasEnded(reportDir: String) -> Bool {
        guard let output = try? sshCapture(RemoteDispatchLock.runEndedCommand(reportDir: reportDir)) else { return false }
        return RemoteDispatchLock.runHasEnded(output)
    }

    /// 自分から中断したとき、または exit 0/1 でない(ssh の断・kill = 255/137 等)ときは、
    /// 回収(collectReports)の前に「このディスパッチの run がランナー上でもう終わったか」を待つ
    /// (**中断も待つ** —— ssh は SIGHUP で即座に閉じるが、向こうの run はそこから後始末して run.json を
    /// 書き終えるので、待たないと手元は開始欄だけの写しを回収し「クラッシュ」に見える(実測: 約 2 秒差)。
    /// 終わっていれば待ちは1周で抜ける。
    /// **待った後、外せるなら外す**(`releaseLockIfRunEnded` と同じ「run が終わっていたら外す」
    /// 判定を通す ―― 生きているかもしれない run に、次の run を無条件で重ねない(呼び出し側の
    /// defer は `.undecided` のとき `rm -rf` するので、その前にここで判定を通す)。戻り値 = ロックの行き先
    /// (待たない正常終了は `.undecided` = defer が外す。呼び出し側が `lockDisposition` へそのまま渡す)。
    /// 待たずに回収へ進むと、リモートの後始末(run.json への interrupted/finishedAt の書き込み)
    /// より先に手元が途中版を回収し、結果 DB でその run が走り続けているように見える
    /// (実測: M1Max へのディスパッチの ssh を SIGKILL してネットワーク断を模した)。
    /// ssh 自体が通らない(sshCapture が throw)なら待たずに下の条件付き解放へ進む
    /// (そちらも同じ ssh 失敗で false を返すので安全側に倒れる)
    /// 回収の前に向こうの run の終わりを待つか(中断・exit 0/1 以外 = 待つ)
    static func shouldAwaitRemoteRunEnd(exitCode: Int32, interrupted: Bool) -> Bool {
        interrupted || (exitCode != 0 && exitCode != 1)
    }

    func awaitRemoteRunEnd(exitCode: Int32, interrupted: Bool, layout: RemoteLayout,
                                   reportDir: String) -> LockDisposition {
        guard Self.shouldAwaitRemoteRunEnd(exitCode: exitCode, interrupted: interrupted) else { return .undecided }
        let deadline = Date().addingTimeInterval(Self.remoteRunEndWaitLimitSeconds)
        var ended = false
        waitLoop: while Date() < deadline {
            guard let output = try? sshCapture(RemoteDispatchLock.runEndedCommand(reportDir: reportDir))
            else { break waitLoop }  // ssh 自体が通らない ―― 下の条件付き解放も同じ理由で失敗し kept 側に倒れる
            ended = RemoteDispatchLock.runHasEnded(output)
            if ended { break waitLoop }
            sleep(Self.remoteRunEndPollIntervalSeconds)
        }
        guard releaseLockIfRunEnded(layout: layout, reportDir: reportDir) else {
            if ended, parentHoldsThisLock { return .endedUnderParentLock }
            logKeptDispatchLock(afterCollecting: true)
            return .kept
        }
        return .releasedEarly
    }

    /// **`releaseLockIfRunEnded` が外せなかったときに、この不確実な注記を出してよいか**
    /// (純粋関数)。親(fan-out)がこのホストのロックを先取りしている(`parentHoldsThisLock`)
    /// ときは `releaseLockIfRunEnded` が run の生死に関わらず無条件で false を返す(解放の
    /// 持ち主は親の1箇所だけ)ので、この子が「まだ終わっていないかも」と言うのは誤り
    static func shouldLogKeptDispatchLock(parentHoldsLock: Bool) -> Bool {
        !parentHoldsLock
    }

    func logKeptDispatchLock(afterCollecting: Bool) {
        guard Self.shouldLogKeptDispatchLock(parentHoldsLock: parentHoldsThisLock) else { return }
        let suffix = afterCollecting
            ? " (the next dispatch on \(host.sshTarget) reclaims it once the run has ended;"
              + " collecting what is there now)"
            : " (the next dispatch on \(host.sshTarget) reclaims it once the run has ended)"
        log("==> the remote run may still be finishing — keeping the dispatch lock" + suffix)
    }

    /// 成功・失敗・タイムアウト・例外いずれでも defer から呼ばれる。解放の失敗は run の成否を
    /// 変えない(warn のみ。他の回収処理と同じ規律)が、ロックが残るのは事故なので隠さず言う
    func releaseDispatchLock(layout: RemoteLayout) {
        // 取っていないロックは外さない(外すと親のロックが消え、後続の run が割り込む)
        guard !parentHoldsThisLock else { return }
        // 控えと中身が同じときだけ消す(--force-lock / unlock の後や、届かなかったと見えた解放が遅れて効いた後に、別の run が
        // 取ったロックを消さない)。控えが無い = 取っていないか、もう外した
        guard let info = lockLeftovers.entry(target: host.sshTarget)?.info else { return }
        guard let observed = RemoteDispatchLock.encode(info) else {
            log("warning: left the dispatch lock on \(host.sshTarget) in place (its lock info could not be encoded)")
            return
        }
        do {
            let output = try sshCapture(RemoteDispatchLock.releaseIfUnchangedCommand(home: layout.home, observedInfo: observed))
            lockLeftovers.forget(target: host.sshTarget)
            if !RemoteDispatchLock.releasedIfUnchanged(output) { log(lockChangedHandsMessage) }
        } catch {
            lockLeftovers.markUncertain(target: host.sshTarget)
            log("warning: failed to release the dispatch lock on \(host.sshTarget)"
                + " (\(error.localizedDescription)) — "
                + "this run or the next dispatch releases it later; "
                + "clear it manually if the next dispatch is refused")
        }
    }

    private var lockChangedHandsMessage: String {
        "warning: did not remove the dispatch lock on \(host.sshTarget): it is no longer the one this run took"
            + " (already removed, or another run holds it now)"
    }

    /// 外せたか分からない自分のロックを、控えと同じ中身のときだけ外す。控えが無ければ何もしない。届かなければ控えを残して投げる
    func reclaimLeftoverLock() throws {
        guard let left = lockLeftovers.uncertain(target: host.sshTarget),
              let observed = RemoteDispatchLock.encode(left.info) else { return }
        do {
            let output = try sshCapture(RemoteDispatchLock.releaseIfUnchangedCommand(home: left.home, observedInfo: observed))
            lockLeftovers.forget(target: host.sshTarget)
            if RemoteDispatchLock.releasedIfUnchanged(output) {
                log("==> released the dispatch lock this run had left on \(host.sshTarget)")
            }
        } catch where Self.isTransportFailure(error) {
            throw RemoteDispatchError.unreachable(["cannot reach \(host.sshTarget) over ssh (\(describe(error)))"])
        }
    }
}
