// CommandsStub.swift
// サーバーの応答の差し替え `stub` / `clearStubs`。fleetest 独自(Shirates に無い)。判定・宣言の検査は FTCore(StubRule)、
// 中継との通信は `FTDriveCore.stubs`(StubScenarioState)。ここは記録・失敗の扱い・終わりの報告だけ。
// 宣言はこのシナリオの間・このデバイスだけに効き、プロセスが終わると中継の側で消える。

import Foundation
import FTCore

extension FTDriveCore {
    func stub(_ request: String, status: Int?, body: String?, delaySeconds: Double, times: Int?,
              file: String, line: Int) {
        let made = StubRule.make(request, status: status, body: body, delaySeconds: delaySeconds, times: times)
        let description: String
        switch made {
        case .success(let rule): description = "stub " + rule.summary
        case .failure: description = "stub \(request)"
        }
        if scenarioAborted {
            recordStep(description: description, status: .skipped(skipReason), file: file, line: line, command: "stub")
            return
        }
        let started = ContinuousClock().now
        var reason: String?
        switch made {
        case .failure(let error): reason = error.message   // 書き方の誤りは dry-run でも失敗にする
        case .success(let rule):
            if !dryRun { reason = IdleAllowance.during(seconds: StubScenarioState.replySeconds) { stubs.add(rule) } }
        }
        finishStub(description, reason: reason, started: started, command: "stub", file: file, line: line)
    }

    func clearStubs(file: String, line: Int) {
        let description = "clearStubs"
        if scenarioAborted {
            recordStep(description: description, status: .skipped(skipReason), file: file, line: line, command: "clearStubs")
            return
        }
        let started = ContinuousClock().now
        finishStub(description, reason: dryRun ? nil : stubs.clear(), started: started, command: "clearStubs", file: file, line: line)
    }

    private func finishStub(_ description: String, reason: String?, started: ContinuousClock.Instant,
                            command: String, file: String, line: Int) {
        let durationMs = dryRun ? nil : DurationConversion.milliseconds(ContinuousClock().now - started)
        guard let reason else {
            recordStep(description: description, status: .passed, file: file, line: line, durationMs: durationMs, command: command)
            return
        }
        let message = "\(command): \(reason)"
        recordStep(description: description, status: .failed(message), file: file, line: line, durationMs: durationMs, command: command)
        handleFailure(stepDescription: description, reason: message)
    }

    /// 使われた回数をログに残し、1度も使われなかった宣言を警告する(差し替えたつもりで本物を検証した緑を見えるようにする)。
    /// シナリオ終了時に1回だけ呼ぶ
    public func reportStubs() {
        guard let outcome = stubs.report() else { return }
        let report: StubReport
        switch outcome {
        case .success(let value): report = value
        case .failure(let error):
            warnAboutStubs("cannot tell whether the stubs were used: \(error.message)",
                           japanese: ScenarioReportText.stubReportMissing(reason: error.message))
            return
        }
        for entry in report.entries where entry.used > 0 {
            emit(.log("stub \(entry.rule.summary): used \(entry.used) time(s)"))
        }
        let seen = report.seen.isEmpty ? "none" : report.seen.joined(separator: ", ")
        for entry in report.entries where entry.used == 0 {
            warnAboutStubs("stub \"\(entry.rule.text)\" was never used, so the app got the server's real responses."
                           + " Requests seen from this device after the first stub: \(seen)",
                           japanese: ScenarioReportText.stubNeverUsed(request: entry.rule.text, seen: report.seen))
        }
        if report.dropped > 0 {
            warnAboutStubs("\(report.dropped) request(s) were cut off by the stub relay because it could not tell which device sent them",
                           japanese: ScenarioReportText.stubDropped(count: report.dropped))
        }
    }

    private func warnAboutStubs(_ message: String, japanese: String) {
        emit(.log("⚠️ " + message))
        addSuggestion(FixSuggestion(isStrong: false, message: message, japanese: japanese), emitEvent: false, file: "", line: 0)
    }
}

/// サーバーの応答を差し替える(このデバイスの、このシナリオの間だけ)。compose.yaml のサービスに `x-fleetest-stub: true` が要る。
/// `request` = `"GET /api/v1/orders"`(メソッドは `*` 可・パスの末尾の `*` は前方一致・`?` を書かなければクエリは見ない)。
/// `status` と `body` を省くと本物の応答を `delaySeconds` だけ遅らせる。`times` = 最初の何回だけ差し替えるか(省略 = ずっと)。
/// 同じリクエストに当たるものが複数あれば後から書いたものが先。次に出すリクエストから効く = 画面を開く操作より前に書く
public func stub(_ request: String, status: Int? = nil, body: String? = nil, delaySeconds: Double = 0, times: Int? = nil,
                 file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "stub")
        .stub(request, status: status, body: body, delaySeconds: delaySeconds, times: times, file: "\(file)", line: Int(line))
}

/// それまでの `stub` を全部やめ、以後のリクエストを本物のサーバーへ流す(シナリオの終わりには自動で消えるので、途中で戻すときだけ書く)
public func clearStubs(file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "clearStubs").clearStubs(file: "\(file)", line: Int(line))
}
