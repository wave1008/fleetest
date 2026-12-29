// CommandsStub.swift
// サーバーの応答の差し替え `stub` / `clearStubs` と、届いたリクエストの検証 `recordRequests` / `receivedRequests`。fleetest 独自(Shirates に無い)。
// 判定・宣言の検査は FTCore(StubRule)、中継との通信は `FTDriveCore.stubs`(StubScenarioState)。状態を持つ代役は CommandsFake.swift。
// 宣言はこのシナリオの間・このデバイスだけに効き、プロセスが終わると中継の側で消える。

import Foundation
import FTCore

extension FTDriveCore {
    /// 代役のコマンドの共通の骨組み。`checked` = 宣言の検査(書き方の誤りは dry-run でも失敗にする)。`apply` は dry-run では呼ばない
    func standInCommand(_ description: String, command: String, file: String, line: Int,
                        checked error: StubDeclarationError? = nil, waitSeconds: Double = 0, apply: () -> String?) {
        if scenarioAborted {
            recordStep(description: description, status: .skipped(skipReason), file: file, line: line, command: command)
            return
        }
        let started = ContinuousClock().now
        let reason = error?.message ?? (dryRun ? nil : IdleAllowance.during(seconds: waitSeconds + StubScenarioState.replySeconds) { apply() })
        let durationMs = dryRun ? nil : DurationConversion.milliseconds(ContinuousClock().now - started)
        guard let reason else {
            recordStep(description: description, status: .passed, file: file, line: line, durationMs: durationMs, command: command)
            return
        }
        let message = "\(command): \(reason)"
        // 素性は書き方の誤りだけ言える(中継の側の失敗は型が無いので省く)
        let failureKind: StepFailureKind? = error == nil ? nil : .argumentRejected
        recordStep(description: description, status: .failed(message), file: file, line: line, durationMs: durationMs,
                   command: command, failureKind: failureKind)
        handleFailure(stepDescription: description, reason: message, failureKind: failureKind)
    }

    func stub(_ request: String, _ made: Result<StubRule, StubDeclarationError>, file: String, line: Int, apply: (StubRule) -> String?) {
        switch made {
        case .success(let rule):
            standInCommand("stub " + rule.summary, command: "stub", file: file, line: line) { apply(rule) }
        case .failure(let error):
            standInCommand("stub \(request)", command: "stub", file: file, line: line, checked: error) { nil }
        }
    }

    // MARK: 起きた事をステップの下に出す

    /// 前のステップの後に代役が応えた事実を出し、代役の中の誤りをシナリオの失敗にする。`callerHandlesFailure` = そのステップ自身が失敗で、
    /// 呼び手が続けて `handleFailure` を呼ぶ(証跡を2重に採らない)
    public func settleServerStandIns(callerHandlesFailure: Bool = false) {
        guard stubs.isOpen || stubs.isWatching else { return }
        let (exchanges, problems) = stubs.takeEvents()
        let what = stubs.isOpen ? "answer by stub / fake" : "request to the external server (forwardTo)"
        if !exchanges.isEmpty {
            var counted: [(line: String, count: Int)] = []
            for line in exchanges.map(\.line) {
                if let index = counted.firstIndex(where: { $0.line == line }) { counted[index].count += 1 } else { counted.append((line, 1)) }
            }
            let lines = counted.map { SecretRedactor.shared.redact($0.count > 1 ? "\($0.line) ×\($0.count)" : $0.line) }
            for line in lines { emit(.log("      ↳ " + line)) }
            noteServerReplies(lines)
        }
        var reported: Set<String> = []
        let aborted = scenarioAborted
        for problem in problems where reported.insert(problem).inserted {
            // 記録の中からもう1度ここへ来るが、控えは取り出し済み
            recordStep(description: what, status: .failed(problem), file: "", line: 0, command: "serverStandIn")
        }
        if let first = problems.first, !callerHandlesFailure, !aborted { handleFailure(stepDescription: what, reason: first) }
    }

    /// `receivedRequests` の値などを、ブロックの外(シナリオの行)で読んだときの失敗。dry-run は値が無いので黙る
    func failServerValue(_ message: String) {
        guard !dryRun, !scenarioAborted else { return }
        // どのコマンドのどの行かは言えない(値の読み取りは行を記録しない)ので、欄ごと省く
        let description = "value from the server side (JSON / fake / receivedRequests)"
        recordStep(description: description, status: .failed(message), file: "", line: 0)
        handleFailure(stepDescription: description, reason: message)
    }

    // MARK: シナリオの終わり

    /// 使われた回数をログに残し、1度も使われなかった宣言を警告する(差し替えたつもりで本物を検証した緑を見えるようにする)。
    /// シナリオ終了時に1回だけ呼ぶ
    public func reportStubs() {
        guard let outcome = stubs.report() else { return settleRefusedWrites() }
        // 中継が送った誤りは、報告の返事より前にもう届いている(1本の接続の順)。ブロックの誤りはこのプロセスの別のスレッドが積むので待つ
        let unfinished = stubs.waitForBlocks()
        settleServerStandIns()
        if unfinished > 0 {
            warnAboutStubs("\(unfinished) block(s) of stub / fake were still running when the scenario ended, so mistakes in them are not reported",
                           japanese: ScenarioReportText.standInBlocksUnfinished(count: unfinished))
        }
        let report: StubReport
        switch outcome {
        case .success(let value): report = value
        case .failure(let error):
            warnAboutStubs("cannot tell whether the stubs were used: \(error.message)",
                           japanese: ScenarioReportText.stubReportMissing(reason: error.message))
            return
        }
        for entry in report.entries where entry.used > 0 {
            emit(.log("\(StubUsage.stubMark) stub \(entry.rule.summary): used \(entry.used) time(s)"))
        }
        stubUsage = report.usage
        if let stubUsage { emit(.log(stubUsage.summary)) }
        let seen = report.seen.isEmpty ? "none" : report.seen.joined(separator: ", ")
        for entry in report.entries where entry.used == 0 {
            warnAboutStubs("stub \"\(entry.rule.text)\" was never used, so the app got the server's real responses."
                           + " Requests seen from this device after the first stub: \(seen)",
                           japanese: ScenarioReportText.stubNeverUsed(request: entry.rule.text, seen: report.seen))
        }
        for entry in report.fakes where entry.replies + entry.consulted == 0 {
            warnAboutStubs("fake \"\(entry.fake.name)\" (\(entry.fake.paths.joined(separator: ", "))) never received a request."
                           + " Requests seen from this device: \(seen)",
                           japanese: ScenarioReportText.fakeNeverUsed(name: entry.fake.name, paths: entry.fake.paths, seen: report.seen))
        }
        if !report.unserved.isEmpty {
            warnAboutStubs("no stub or fake answered these requests to an address without a real server, so the app got 502: "
                           + report.unserved.joined(separator: ", "),
                           japanese: ScenarioReportText.standInUnserved(requests: report.unserved))
        }
        if !report.unreachable.isEmpty {
            warnAboutStubs("the external server (forwardTo) could not be reached or did not answer these requests"
                           + " (the app got 502, unless it had already closed the connection): "
                           + report.unreachable.joined(separator: ", "),
                           japanese: ScenarioReportText.standInUnreachable(requests: report.unreachable))
        }
        if report.dropped > 0 {
            warnAboutStubs("\(report.dropped) request(s) were cut off by the stub relay because it could not tell which device sent them",
                           japanese: ScenarioReportText.stubDropped(count: report.dropped))
        }
    }

    /// 代役を宣言しなかったシナリオの終わり
    private func settleRefusedWrites() {
        guard stubs.isWatching else { return }
        defer { stubs.close() }  // 合否を決めた後に止めた分は、シナリオの外(中継の警告だけ)
        let reason = stubs.watchRefusedWrites()
        settleServerStandIns()
        if let reason {
            warnAboutStubs("cannot tell whether a write was kept from the external server (forwardTo): \(reason)",
                           japanese: ScenarioReportText.refusedWritesUnknown(reason: reason))
        }
    }

    private func warnAboutStubs(_ message: String, japanese: String) {
        emit(.log("⚠️ " + message))
        addSuggestion(FixSuggestion(isStrong: false, message: message, japanese: japanese), emitEvent: false, file: "", line: 0)
    }

    /// 代役を使ったシナリオの後始末。アプリを止めてから中継との接続を終える = 遅れて届く通信を次のシナリオへ持ち込まない。
    /// `keepsApp` = 次のテストが画面を引き継ぐ(`@RunInOrder`)。止めるのは `stopAppByName`(iOS のドライバの terminate は
    /// bundle ID を見ず、最後に起動した別のアプリを止める)。nil ならドライバに頼む(Android は名指しで止める)
    public func endServerStandIns(keepsApp: Bool) async {
        defer { stubs.close() }
        guard stubs.isOpen else { return }
        // launchApp を書かないシナリオでも、前から動いているアプリが通信する = 止めたと分かっているときだけ省く
        if stubUsage != nil, !keepsApp, !stoppedByUser, !deviceFrozen, appUnderTestLife != .stoppedByScenario {
            do {
                if let stopAppByName { try stopAppByName(appBundleID) } else { try await driver.terminate(bundleID: appBundleID) }
            } catch {
                emit(.log("⚠️ could not close the app after a scenario that used stub / fake;"
                          + " its late requests may reach the next scenario: \(ErrorText.user(error))"))
            }
        }
    }
}

/// サーバーの応答を差し替える(このデバイスの、このシナリオの間だけ)。compose.yaml のサービスに `x-fleetest-stub: true` が要る。
/// `request` = `"GET /api/v1/orders"`(メソッドは `*` 可・パスの末尾の `*` は前方一致・`?` を書かなければクエリは見ない)。
/// `status` と `body` を省くと本物の応答を `delaySeconds` だけ遅らせる。`disconnect` = 応答を返さずに接続を切る(サーバーへは届かない)。
/// `times` = 最初の何回だけ差し替えるか(省略 = ずっと)。
/// 同じリクエストに当たるものが複数あれば後から書いたものが先。次に出すリクエストから効く = 画面を開く操作より前に書く
public func stub(_ request: String, status: Int? = nil, body: String? = nil, delaySeconds: Double = 0, times: Int? = nil,
                 disconnect: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "stub")
    core.stub(request, StubRule.make(request, status: status, body: body, delaySeconds: delaySeconds, times: times, disconnect: disconnect),
              file: "\(file)", line: Int(line)) { core.stubs.add($0) }
}

/// サーバーの応答をブロックで作る。`request.forward()` が本物のサーバーの応答を返すので、一部だけ書き換えて返せる。
/// ブロックは状態を持たない(持たせるなら `fake`)。中で `tap` 等の DSL のコマンドは使えない。中の誤りはシナリオの失敗になる
public func stub(_ request: String, delaySeconds: Double = 0, times: Int? = nil, file: StaticString = #filePath, line: UInt = #line,
                 _ respond: @escaping (_ request: StubbedRequest) throws -> ServerResponse) {
    let core = FTRuntime.requireCore(command: "stub")
    let stubs = core.stubs
    let place = "\(StubUsage.stubMark) stub \"\(request)\" (\(URL(fileURLWithPath: "\(file)").lastPathComponent):\(line))"
    let respond = UncheckedTransfer(respond)
    func make(_ handler: Int) -> Result<StubRule, StubDeclarationError> {
        StubRule.make(request, status: nil, body: nil, delaySeconds: delaySeconds, times: times, handler: handler)
    }
    core.stub(request, make(0), file: "\(file)", line: Int(line)) { _ in
        stubs.add(handler: { [weak stubs] raw, fetch in
            ServerStandInRun.reply(place, scope: .init(), problems: { stubs?.addProblem($0) }) {
                try respond.value(StubbedRequest(app: AppRequest(raw: raw), fetch: fetch))
            }
        }, make: make)
    }
}

/// ブロック・fake の処理を1回動かし、中の誤りをシナリオの失敗へ回す
enum ServerStandInRun {
    static func reply(_ place: String, scope: ServerStandInProblem.Scope, problems: (String) -> Void,
                      _ body: () throws -> ServerResponse) -> StubHTTPReply {
        let response = ServerStandInProblem.scoped(scope) { () -> ServerResponse? in
            do { return try body() } catch {
                scope.add("the block threw an error: \(ErrorText.user(error))")
                return nil
            }
        }
        if scope.isAbandoned {
            for problem in scope.problems { problems("\(place): \(problem)") }
            return ServerResponse.disconnect.raw
        }
        if let response, !response.raw.disconnect, !(200...599).contains(response.status) {
            scope.add("the response status must be 200-599 (got \(response.status))")
        }
        guard scope.problems.isEmpty, let response else {
            for problem in scope.problems { problems("\(place): \(problem)") }
            return StubHTTPReply(status: 500, headers: [StubHeader("Content-Type", "text/plain; charset=utf-8")],
                                 body: Data("fleetest: the scenario's block failed".utf8))
        }
        return response.raw
    }
}

/// それまでの `stub` を全部やめ、以後のリクエストを本物のサーバー(`fake` の範囲ならその fake)へ流す。`fake` とその状態は残る。
/// シナリオの終わりには自動で消えるので、途中で戻すときだけ書く
public func clearStubs(file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "clearStubs")
    core.standInCommand("clearStubs", command: "clearStubs", file: "\(file)", line: Int(line)) { core.stubs.clear() }
}

/// アプリが送ったリクエストの記録を始める。`stub` / `fake` を書いたシナリオでは最初の宣言から記録しているので要らない
public func recordRequests(file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "recordRequests")
    core.standInCommand("recordRequests", command: "recordRequests", file: "\(file)", line: Int(line)) { core.stubs.startRecording() }
}

/// 記録が始まった後にこのデバイスから届いたリクエストを、届いた順に返す(代役が応えた分も本物へ流した分も)。
/// 送った結果が画面に出たのを確かめてから呼ぶ(操作の直後はまだ届いていないことがある)
public func receivedRequests(_ request: String, file: StaticString = #filePath, line: UInt = #line) -> ReceivedRequests {
    let core = FTRuntime.requireCore(command: "receivedRequests")
    var received: [AppRequest] = []
    let parsed = StubEndpoint.parse(request)
    var failure: StubDeclarationError?
    var description = "receivedRequests \(request)"
    var reason: String?
    switch parsed {
    case .failure(let error): failure = error
    case .success(let endpoint):
        guard !core.dryRun, !core.scenarioAborted else { break }
        if !core.stubs.isOpen {
            reason = "nothing has been recorded: " + (core.stubs.recordingProblem
                ?? "call recordRequests() (or stub / fake) before the operation that sends the request")
        } else {
            switch core.stubs.received(endpoint) {
            case .failure(let error): reason = error.message
            case .success(let found):
                received = found.requests.map { AppRequest(raw: $0) }
                description += " → \(received.count)"
                if found.dropped > 0 { description += " (not counted: \(found.dropped) request(s) cut off because their sender is unknown)" }
            }
        }
    }
    core.standInCommand(description, command: "receivedRequests", file: "\(file)", line: Int(line), checked: failure) { reason }
    return ReceivedRequests(requests: received, endpoint: request)
}
