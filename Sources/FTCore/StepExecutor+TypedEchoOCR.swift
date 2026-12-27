// StepExecutor+TypedEchoOCR.swift
// 読み返しの後に画面の欄を OCR で確かめ、打った文字列が描かれていなければ警告の注記を付ける(赤にしない)

import Foundation

extension StepExecutor {
    /// 打った後に描画を確かめる入口(typeDriver 経路と主経路が共有)。戻りが非 nil = 赤(Android の Flutter で1文字も描かれていない)。
    /// 2つの門: 従来の注記(数字系の名前・置き換え・Flutter → `typedTextNotDrawn`)と、Android の Flutter の赤(名前・replace を問わない)。
    /// `fieldValue` は欄が持つはずの全文(追記は打つ前の値 + 打った文字列)
    func typedTextDrawnFailure(driver: AppDriver, element: ElementInfo, elements: [ElementInfo], step: FlowStep,
                               text: String, fieldValue: String, phase: inout PhaseAccumulator) async -> String? {
        let judged = TypedEchoOCRCheck.judgedElement(element, in: elements)
        let notes = TypedEchoOCRCheck.shouldCheck(framework: uiFramework, ocrMode: occlusionOCRMode,
                                                  replace: step.replace == true, text: text,
                                                  element: judged, locator: step.locator)
        let judges = TypedEchoOCRCheck.shouldJudgeNothingDrawn(framework: uiFramework, isAndroid: isAndroid,
                                                               text: text, element: judged)
        guard notes || judges else { return nil }
        // 赤にするのは OCR の段が on のときだけ。off・非対応は確かめなかった事実を注記し、measure(保守者のコーパス採取)は黙る
        if judges, occlusionOCRMode != .on || !OCRSupport.isSupported {
            if occlusionOCRMode == .off || !OCRSupport.isSupported {
                switch await untakenText(driver: driver, before: elements, after: nil, text: text, fieldValue: fieldValue, phase: &phase) {
                case .untaken: return TypedEchoOCRCheck.nothingTakenFailure
                case .taken: break
                case .emptyButAppReacted, .unknown: noteCodesThisStep.insert(.typedTextDrawnNotChecked)
                }
            }
            if !notes { return nil }
        }
        return await noteIfTypedTextNotDrawn(driver: driver, before: elements, text: text, fieldValue: fieldValue, notes: notes,
                                             failsWhenNothingDrawn: judges && occlusionOCRMode == .on, phase: &phase)
    }

    /// 画面から読めない回(OCR が off・1行も読めない・欄がキーボードの下)に、アプリの VM サービスへ欄の中身を聞く。
    /// 前の値がある追記は聞かない(空かどうかしか言えない)。`after` nil = ここで木を撮る
    private func untakenText(driver: AppDriver, before: [ElementInfo], after: SnapshotResponse?, text: String, fieldValue: String,
                             phase: inout PhaseAccumulator) async -> FlutterUntakenText.Verdict {
        guard fieldValue == text else { return .unknown(reason: "appended") }
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.guardMs += DurationConversion.milliseconds(clock.now - start) }
        var read = after
        if read == nil { read = try? await driver.snapshot(bypassingCache: true) }
        guard let read else { return .unknown(reason: "no-tree") }
        // VM サービスが無いと答えたアプリへは聞かない(`askSemanticsOrder` と同じ控え)
        if let app = read.sessionBundleID, app == semanticsOrderUnavailableApp { return .unknown(reason: SemanticsOrderReason.noVMService) }
        let verdict = await FlutterUntakenText.judge(driver: driver, before: before, after: read, value: fieldValue)
        if verdict == .unknown(reason: SemanticsOrderReason.noVMService) { semanticsOrderUnavailableApp = read.sessionBundleID }
        let said: String
        switch verdict {
        case .untaken: said = "untaken"
        case .taken: said = "taken"
        case .emptyButAppReacted: said = "empty-but-app-reacted"
        case .unknown(let reason): said = reason
        }
        trace(.typedEchoOCR, ["appValue": said])
        return verdict
    }

    /// 対象は `TypedEchoOCRCheck.shouldCheck` / `shouldJudgeNothingDrawn` を通った入力だけ。読めなかった(`.unreadable`・予算切れ)ときは何も言わない
    /// (言えるのは「読めたが打った文字列が無かった」ときだけ)。
    /// **切り出しの枠は打った後に読み直した木から取る** —— 打鍵で欄が動く(キーボードの押し上げ・Flutter のスクロール)ので、
    /// 打つ前の枠では別の所を読んで誤検知する。見つからなければ確認をしない(黙る)
    /// `notes` = 注記の門(`shouldCheck`)を通った入力か。通っていない入力(赤の門だけ)には注記を付けない
    func noteIfTypedTextNotDrawn(driver: AppDriver, before: [ElementInfo], text: String, fieldValue: String, notes: Bool, failsWhenNothingDrawn: Bool,
                                 phase: inout PhaseAccumulator) async -> String? {
        // 非対応(macOS 26)は確かめない(警告の注記なので黙る。読めなかったことを「描かれていない」にしない)
        guard OCRSupport.isSupported else { return nil }
        let clock = ContinuousClock()
        let start = clock.now
        guard let after = try? await driver.snapshot(bypassingCache: true),
              let frame = TypedEchoOCRCheck.typedFieldFrame(in: after, text: text, value: fieldValue) else { return nil }
        func askedApp(_ phase: inout PhaseAccumulator) async -> String? {
            guard failsWhenNothingDrawn else { return nil }
            let verdict = await untakenText(driver: driver, before: before, after: after, text: text, fieldValue: fieldValue, phase: &phase)
            if verdict == .emptyButAppReacted { noteCodesThisStep.insert(.typedTextNotDrawn) }
            return verdict == .untaken ? TypedEchoOCRCheck.nothingTakenFailure : nil
        }
        // 欄がキーボードに掛かっていると、切り出しはキーを読み、欄の隠れた側の文字は読めない = 絵からは赤にも注記にもしない
        if KeyboardWait.overlaps(frame, in: after) {
            trace(.typedEchoOCR, ["frame": StepTraceFormat.rect(frame), "verdict": "under-keyboard"])
            return await askedApp(&phase)
        }
        guard let shot = try? await judgmentScreenshot(keyboardShown: true, phase: &phase) else { return nil }
        // 期待は欄の全文(追記の "12"+"34" を打った分の "34" で探すと、語境界つきの一致が "1234" の中に見つけられず誤って注記した)
        let reading = await RegionText.resolveWithinBudget(expected: fieldValue, pngData: shot,
                                                           frame: frame, screen: after.screen)
        let elapsed = DurationConversion.milliseconds(clock.now - start)
        phase.guardMs += elapsed
        phase.ocrMs += elapsed
        func traceReading(_ lines: [String], _ verdict: String) {
            trace(.typedEchoOCR, ["lines": String(lines.joined(separator: " | ").prefix(80)),
                                  "frame": StepTraceFormat.rect(frame),
                                  "verdict": verdict])
        }
        if case .read(readable: true, let read) = reading { traceReading(read.lines, "drawn") }
        guard case .read(readable: false, let read) = reading else {
            if case .read = reading { return nil }
            return await askedApp(&phase)
        }
        // 英語モデルの同形異字(`ap` → `ар`)は畳んでから見直す(OCRHomoglyphs。読み返しの OCR と同じ = 期待値が ASCII のときだけ)
        if TypedEchoOCRCheck.readableAfterFoldingHomoglyphs(expected: fieldValue, lines: read.lines) {
            traceReading(read.lines, "drawn")
            return nil
        }
        if failsWhenNothingDrawn, TypedEchoOCRCheck.nothingDrawn(typed: text, fieldValue: fieldValue, lines: read.lines) {
            traceReading(read.lines, "nothing-drawn")
            return TypedEchoOCRCheck.nothingDrawnFailure
        }
        traceReading(read.lines, "not-drawn")
        // 1行も読めなかった回は、絵からは「描かれていない」と言えない(空の欄・小さい文字・OCR の不調と区別できない)
        if read.lines.isEmpty { return await askedApp(&phase) }
        if notes { noteCodesThisStep.insert(.typedTextNotDrawn) }
        return nil
    }
}
