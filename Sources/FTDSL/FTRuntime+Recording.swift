// FTRuntime+Recording.swift
// スレッド違反の記録と recordStep 以降の記録の書き込み(stateLock の下)。状態は FTRuntime.swift の FTDriveCore が持つ
import Foundation
import FTCore

extension FTDriveCore {
    // MARK: - スレッド安全性(DSL スレッド外からの誤呼び出し対策)

    /// DSL スレッド外(Task/別スレッド)から呼ばれたことを FTRuntime.requireCore が検知したときに呼ぶ。
    /// 1 run につき1回だけ失敗ステップを記録してシナリオを中断する(2回目以降は静かに
    /// 中断状態を維持するだけ = ループ内の誤用で記録が溢れない)。
    /// handleFailure は呼ばない(スクリーンショット・FM トリアージを別スレッドから走らせないため)。
    /// stateLock は再入しない(recordStep が別途取得するので、ここでは _scenarioAborted を直接触る)
    func recordThreadViolation(command: String) {
        let firstViolation: Bool = {
            stateLock.lock()
            defer { stateLock.unlock() }
            if threadViolationRecorded { return false }
            threadViolationRecorded = true
            _scenarioAborted = true
            return true
        }()
        guard firstViolation else { return }
        let reason = "the DSL command \"\(command)\" was called from outside the DSL thread "
            + "(inside a Task or another thread). Call DSL commands directly from the scenario, not from asynchronous code"
        recordStep(description: "thread violation: \(command)", status: .failed(reason), file: "", line: 0)
    }

    // MARK: - 記録

    /// scheduleDelayMs: このステップの async タスクが走り出すまでの順番待ち /
    /// cpuMs: その間にプロセスが貰えた CPU 時間 / ioBlockedMs: 出力経路でブロックされた時間
    /// (いずれも締め切りの妥当性を測るための計器。
    /// ScenarioEvent の同名欄の doc)。**打ち切られた回でも scheduleDelayMs は残る**
    /// (タスクは走り出していたが結果を返せなかった、が区別できる)。
    /// durationMs/snapshotMs/actionMs/waitMs: ステップの時間内訳(単位ミリ秒)。
    /// StepExecutor 経由のステップ(tap/exist 等)は 4 つとも渡され、performCustom 経由は
    /// durationMs のみ(launchApp/restartApp は launchTiming 経由で actionMs/waitMs も持つ。
    /// 他の wait/procedure 等は durationMs のみ)、それ以外(skip・dry-run 等)は
    /// 全て nil のまま(=計測なし)になる。
    /// **DSL スレッドと違反スレッドが同時に呼び得るため stateLock で直列化する**(stepCounter/
    /// record 追記/emit を含む一体の操作。emit は呼び出し側が print 等で組んでおり FTDriveCore へ
    /// 再入しないことを確認済み = デッドロックしない)
    /// command: DSL のコマンド名(`tap` / `exist` …)。**説明文から切り出さない**ために運ぶ。
    /// failureKind: 失敗の素性(`StepFailureKind`)。failed 以外では常に nil
    func recordStep(description: String, status: StepResult.Status, file: String, line: Int,
                    directSelector: String? = nil,
                    launchedBundleID: String? = nil, stoppedBundleID: String? = nil,
                    durationMs: Int? = nil, snapshotMs: Int? = nil,
                    actionMs: Int? = nil, waitMs: Int? = nil,
                    scheduleDelayMs: Int? = nil, cpuMs: Int? = nil, ioBlockedMs: Int? = nil,
                    stallMs: Int? = nil, poolStallMs: Int? = nil, guardMs: Int? = nil,
                    ocrMs: Int? = nil, pacingMs: Int? = nil, at: String? = nil,
                    notes: [StepNote] = [], guarded: Bool = false, trace: [StepTraceEntry] = [],
                    command: String? = nil, failureKind: StepFailureKind? = nil,
                    response: ResponseMeasurementRecord? = nil,
                    readyUpdateForPreviousStep: ResponseReadyUpdate? = nil,
                    opensReadyObservation: Bool = false,
                    shownNote: String? = nil, branchTaken: Bool? = nil,
                    screenshotData: Data? = nil, screenshotLabel: String? = nil) {
        if !Self.isDisplayOnly(command), line != 0, !insideProcedureGroup { closeRangesFinished(before: file, line: line) }  // このステップより前に終わった範囲(表示の行が走らなかったもの)の説明を前に出す。ロックの外で呼ぶ(中で recordStep を使う)
        if !Self.isDisplayOnly(command) { recordBranchHeadings(file: file, line: line, command: command) }  // if 文の見出し(DR-284)。同じくロックの外
        // `account()` が返した値を、レコード(レポート)と NDJSON の両方へ入る前の1箇所で伏せる(説明・失敗の detail に引数の値が入る = `type(account(...))`)。全コマンドがここを通る
        let secrets = SecretRedactor.shared
        let description = secrets.redact(description)
        let status = status.mappingReasons(secrets.redact)
        // 行を出し終え、ロックを放した後(defer は逆順): 代役の応答を行の下に出し、代役の中の誤りをシナリオの失敗にする
        defer { if !Self.isDisplayOnly(command) { settleServerStandIns(callerHandlesFailure: status.isFailed) } }
        stateLock.lock()
        defer { stateLock.unlock() }
        stepCounter += 1
        if !Self.isDisplayOnly(command) {  // 表示だけの1行(DR-273・275・284)は直前の操作の控えを動かさない
            _stepBeforeLastWasBackLeftApp = _lastStepWasBackLeftApp
            _lastStepWasBackLeftApp = command == "back" && notes.contains(.backLeftApp)
            _stepBeforeLastWasBackClosedKeyboard = _lastStepWasBackClosedKeyboard
            _lastStepWasBackClosedKeyboard = command == "back" && notes.contains(.backClosedKeyboard)
            _stepBeforeLastBackStayNote = _lastStepBackStayNote
            _lastStepBackStayNote = command == "back" ? [StepNote.backNoGesture, .backIneffective].first(where: notes.contains) : nil
        } else if executor.backFiredAtStepCount == stepCounter - 1 { executor.backFiredAtStepCount = stepCounter }  // back の直後のまま
        if let command, stopsAppUnderTest(command: command, stoppedBundleID: stoppedBundleID) {
            // 失敗しても止める段は先に走る(clearAppData は止めてから消す)= 立てないと失敗の診断が「落ちたかも」と言う
            switch status { case .passed, .failed: _appStoppedByScenario = true; _appStoppedCommand = command; _launchFailedAfterStop = false
            case .passedViaFallback, .healed, .skipped, .inconclusive: break }
        } else if case .failed = status {
            // 起こす側が失敗しても印は下ろさない(下の doc)が、起動は試みた = 失敗の証跡は「どのステップも起動していない」と言わない
            if let command, _appStoppedByScenario, ["launchApp", "restartApp", "tapAppIcon", "openURL"].contains(command),
               wakesStoppedApp(command: command, launchedBundleID: launchedBundleID) {
                _launchFailedAfterStop = true
            }
        } else if let command, wakesStoppedApp(command: command, launchedBundleID: launchedBundleID) {
            _appStoppedByScenario = false
            _launchFailedAfterStop = false
        }
        // まとまりの名前はここでだけ前置する(修正提案の description は素のまま)。procedure の締めは自分のまとまりの中で記録する = 自分の名前は除く
        let prefixStack = command == "procedure" ? Array(groupStack.dropLast()) : groupStack
        let groupPrefix = prefixStack.isEmpty ? "" : "[\(prefixStack.joined(separator: "/"))] "
        let displayed = groupPrefix + description
        let stepFile = relativePath(file)
        let note = shownNote.map(secrets.redact)
        let (outerGroup, ownComment, comment, continuesLine, depth) = stepDisplay(stepFile: stepFile, line: line, command: command,
            status: status, measured: response != nil, note: note, hasImage: screenshotData != nil, branchTaken: branchTaken, redact: secrets.redact)
        let record = DSLStepRecord(index: stepCounter, section: currentSection,
                                   description: displayed, comment: comment, continuesLine: continuesLine, depth: depth, note: note,
                                   status: status,
                                   file: relativePath(file), line: line, durationMs: durationMs,
                                   screenshotData: screenshotData, screenshotLabel: screenshotLabel,
                                   response: response, command: command)
        appendToCurrentScene(record)

        // 前の計測ステップの t2 の確定は、そのステップの添字宛てに流す(結果 JSON の timeline へ当てる。ScenarioEvent の冒頭)
        if let update = readyUpdateForPreviousStep, let target = pendingReadyStepIndex {
            self.record.scenes.applyReadyUpdate(update, toStepIndex: target)
            var ready = ScenarioEvent(kind: "responseReady")
            ready.scenario = scenarioID
            ready.index = target
            ready.readyUpdate = update
            emit(ready)
        }
        if opensReadyObservation { pendingReadyStepIndex = record.index }

        var event = ScenarioEvent(kind: "step")
        event.scenario = scenarioID
        event.scene = currentScene?.number
        event.section = currentSection
        event.index = record.index
        event.description = displayed
        event.comment = comment
        // group の中だけ: comment は表示用に group の名前へ置き換わるので、ステップ自身のコメントを別に運ぶ(api steps の一覧が読む)
        event.group = outerGroup
        event.ownComment = outerGroup == nil ? nil : ownComment
        event.continuesLine = continuesLine ? true : nil
        event.depth = depth == 0 ? nil : depth
        event.note = note
        // 画面で畳まれるステップは見出しを持たせず控えも進めない(持たせると見出しごと消え、次の行にも付かない)
        if !StepLineFolding.folds(continuesLine: event.continuesLine, status: status.eventStatus.status),
           !StepLogLayout.hiddenOutsideSections(section: currentSection, status: status.eventStatus.status, note: note) {
            let sectionKey = "\(currentSceneIndex.map(String.init) ?? "-"):\(currentSection ?? "")"
            event.startsSection = sectionKey != _lastSectionKey ? true : nil
            _lastSectionKey = sectionKey
        }
        let (statusText, detail) = status.eventStatus
        event.status = statusText
        event.detail = detail
        event.file = record.file.isEmpty ? nil : record.file
        event.line = line == 0 ? nil : line
        event.durationMs = durationMs
        event.snapshotMs = snapshotMs
        event.scheduleDelayMs = scheduleDelayMs
        event.cpuMs = cpuMs
        event.ioBlockedMs = ioBlockedMs
        event.stallMs = stallMs
        event.poolStallMs = poolStallMs
        event.guardMs = guardMs
        event.ocrMs = ocrMs
        event.pacingMs = pacingMs
        event.actionMs = actionMs
        event.waitMs = waitMs
        event.at = at
        event.notes = notes.isEmpty ? nil : notes.map(\.rawValue)
        event.trace = trace.isEmpty ? nil : trace
        // false は載せない(notes と同じ流儀)—— 毎ステップ流れる NDJSON で大多数の「入らなかった」を書くと帯域だけ食う
        event.guarded = guarded ? true : nil
        event.command = command
        event.directSelector = directSelector
        event.response = response
        if let taken = actionCounter?.take(), taken > 0 { event.actions = taken }
        // 素性は失敗にだけ付ける(呼び出し側が誤って渡しても落とす)
        if case .failed = status { event.failureKind = failureKind?.rawValue }
        emit(event)
    }

    /// 直前に記録したステップの下に代役の応答を付ける(レポート用。1つも無ければ捨てる = ログには出ている)
    func noteServerReplies(_ lines: [String]) {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let scene = record.scenes.lastIndex(where: { scene in scene.steps.contains { $0.index == stepCounter } }),
              let step = record.scenes[scene].steps.lastIndex(where: { $0.index == stepCounter }) else { return }
        record.scenes[scene].steps[step].serverReplies += lines
    }

    private func appendToCurrentScene(_ step: DSLStepRecord) {
        record.scenes[sceneIndexForWriting()].steps.append(step)
    }

    /// 書き込む scene の添字。scene の外で受け皿(暗黙 scene 0)がまだ無ければ末尾に作る。stateLock の内側から呼ぶ
    func sceneIndexForWriting() -> Int {
        if let index = currentSceneIndex { return index }
        record.scenes.append(SceneRecordData(number: 0, title: ""))
        outsideSceneIndex = record.scenes.count - 1
        return record.scenes.count - 1
    }

    /// executor のコールバック(FTSync の detached Task 上)からも呼ばれるので状態は withState 経由
    func markDeviceFrozen() {
        let first = withState { () -> Bool in
            guard !deviceFrozen else { return false }
            deviceFrozen = true
            scenarioAborted = true
            return true
        }
        guard first else { return }
        var event = ScenarioEvent(kind: "deviceFrozen")
        event.scenario = scenarioID
        emit(event)
    }

    func relativePath(_ path: String) -> String {
        let cwd = FileManager.default.currentDirectoryPath + "/"
        return path.hasPrefix(cwd) ? String(path.dropFirst(cwd.count))
            : PrebuiltScenarios.stripOriginRoot(path, originRoot: ProcessInfo.processInfo.environment[ProcessEnvironmentKey.scenarioOriginRoot])
    }
}
