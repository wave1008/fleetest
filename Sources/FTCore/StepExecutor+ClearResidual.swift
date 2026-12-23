import Foundation

/// clearInput の事後検証が消え残りと読んだとき、欄の絵を OCR して 2 つ目の材料にする(読みは `ClearResidualCheck.read`・判定は `ClearResidualDrawn`。ここは OCR を切った回の門と 422 の救済)。
/// value が入力を映さない欄(M3 SearchBar の iOS)で、空になった欄を赤にしないための確かめ。
/// type の `typedTextIsOnScreen` の対。**判断できない理由は全部「今まで通り赤」**。見るのは「1行でも読めたか」だけなので macOS 26 でも撃つ(`OCRUse.presenceOnly`・DR-334)
extension StepExecutor {

    /// `residual` が nil なら欄の現在の value を残りとして使う(ブリッジの 422 の経路)
    func checkClearResidual(_ treeDriver: AppDriver, residual: String?,
                            locate: (SnapshotResponse) -> ElementInfo?) async -> ClearResidualCheck.Answer {
        // OCR を切った実行機(プロファイルの ocrTextVisibilityCheck: false・MCP の ft_batch は fmAndVision が無ければ切る)では画面を読まない
        // (オフでも OCR を使うのは惜しい転写の読み直しだけのユーザー決定 = 別の確かめへ広げない。48周目 duo F4: ft_batch で OCR が走った)
        // macOS 26 では occlusionOCRMode が off でも presenceOCRMode が立つ(FTRuntime)。両方 off = この run で切った
        guard occlusionOCRMode != .off || presenceOCRMode != .off else {
            return ClearResidualCheck.Answer(residual: residual, notDrawn: false,
                                       why: "OCR is off for this run (ocrTextVisibilityCheck is false, or MCP without fmAndVision)"
                                           + ", so the field's area on the screen was not read", snapshot: nil)
        }
        return await ClearResidualCheck.read(treeDriver, residual: residual, locate: locate)
    }

    /// 消え残りと読んだ値を OCR で確かめた結果の ClearOutcome。描かれていなければ緑(注記つき)・それ以外は今まで通り赤。
    /// `handsOverSnapshot` = `treeDriver` が呼び手の actingDriver のとき true(確かめの木から ref を引き直せる)
    func residualClearOutcome(_ treeDriver: AppDriver, residual: String,
                              locate: (SnapshotResponse) -> ElementInfo?, fallback: String?,
                              handsOverSnapshot: Bool) async -> ClearOutcome {
        let answer = await checkClearResidual(treeDriver, residual: residual, locate: locate)
        if answer.notDrawn { return clearedAsResidualNotDrawn(answer, fallback: fallback, handsOverSnapshot: handsOverSnapshot) }
        return .unemptied("clearInput reported success but the value remained: \"\(residual)\"" + ClearResidualCheck.screenFact(answer))
    }

    /// XCUITest ブリッジの 422「could not empty the field」を、絵の上で欄が空のとき緑にする。
    /// `cleared` が nil なら呼び手は `error` を使い続ける(422 でなければ元のまま。確かめた 422 は同じ case のまま本文に事実を足す)
    func recoveredEmptyRefusal(_ error: Error, _ treeDriver: AppDriver,
                               locate: (SnapshotResponse) -> ElementInfo?, fallback: String?,
                               handsOverSnapshot: Bool) async -> (cleared: ClearOutcome?, error: Error) {
        guard case DriverError.badResponse(422, let body) = error, body.hasPrefix(ClearResidualCheck.runnerEmptyRefusalPrefix) else {
            return (nil, error)
        }
        let answer = await checkClearResidual(treeDriver, residual: nil, locate: locate)
        if answer.residual != nil, answer.notDrawn {
            return (clearedAsResidualNotDrawn(answer, fallback: fallback, handsOverSnapshot: handsOverSnapshot), error)
        }
        return (nil, DriverError.badResponse(status: 422, body: body + ClearResidualCheck.screenFact(answer)))
    }

    private func clearedAsResidualNotDrawn(_ answer: ClearResidualCheck.Answer, fallback: String?,
                                           handsOverSnapshot: Bool) -> ClearOutcome {
        noteCodesThisStep.insert(.clearResidualNotDrawn)
        return .cleared(driverFallback: Self.joinNotes(fallback, StepNote.clearResidualNotDrawn.text),
                        actingDriverSnapshot: handsOverSnapshot ? answer.snapshot : nil)
    }
}
