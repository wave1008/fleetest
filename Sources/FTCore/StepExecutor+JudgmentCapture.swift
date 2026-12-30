// 画像判定の絵を撮る唯一の口(撮り分けの判定は FTCore.JudgmentCapture)。
// 使う側: テキストの可視性検証(guardScreenshot)・findImage / existImage / imageIs・分類器・screenLooksLike / screenIs。
// linkText の OCR も使う側(キーボードの下の位置を読んで撃たないよう、表示中は XCUITest の絵で読む)。
// **使わない側**: 打鍵の読み返し(入った文字を読むのが目的で、覆いの有無を問わない)・
// 描画崩壊の判定(アプリ自身の描画を見る)・凍結フレームの基準(Android だけ)。

import Foundation

extension StepExecutor {

    /// 判定の絵が撮れていないか。撮れていなければ注記を残す = 呼び手は判定せずに抜ける(赤の根拠にも緑の根拠にもしない)
    func shotIsMissing(_ shot: Data) -> Bool {
        guard shot.isEmpty else { return false }
        noteCodesThisStep.insert(.screenshotUnreadable)
        return true
    }

    /// 画像判定の絵。keyboardShown は判定に使う木の `KeyboardWait.isShown`。
    /// 呼び手が撮影を計時するなら、照会の時間を二重に数えないよう `judgmentUsesWholeScreen` → `judgmentCapture` に分けて呼ぶ
    func judgmentScreenshot(keyboardShown: Bool, alwaysWholeScreen: Bool = false,
                            phase: inout PhaseAccumulator) async throws -> Data {
        let wholeScreen = await judgmentUsesWholeScreen(keyboardShown: keyboardShown,
                                                        alwaysWholeScreen: alwaysWholeScreen, phase: &phase)
        return try await judgmentCapture(wholeScreen: wholeScreen).data
    }

    /// 画面全体の絵で撮るか。フェーズでまだ聞いていなければ、ここで1回だけ SpringBoard に聞く
    func judgmentUsesWholeScreen(keyboardShown: Bool, alwaysWholeScreen: Bool,
                                 phase: inout PhaseAccumulator) async -> Bool {
        var appInForeground: Bool?
        if primaryCaptureOmitsSystemUI, appMayHaveLeft, let fb = fallbackDriver {
            let candidates = [lastLaunchedAppBundleID, appUnderTestBundleID].compactMap { $0 }
            if !candidates.isEmpty, case .value(let front) = await Self.anyInForeground(fb, bundleIDs: candidates) {
                appInForeground = front
            }
        }
        var source = JudgmentCapture.source(
            primaryOmitsSystemUI: primaryCaptureOmitsSystemUI, hasWholeScreen: fallbackDriver != nil,
            alwaysWholeScreen: alwaysWholeScreen, keyboardShown: keyboardShown, alertCovering: judgmentAlertCovering,
            appInForeground: appInForeground)
        if source == .probeSystemAlert, let fb = fallbackDriver {
            let probe = await probeSystemAlert(fb, phase: &phase)
            // 照会が落ちたら「無い」とは言えないが、毎回聞き直すと判定のたびに往復を払う。
            // 落ちた事実は probeSystemAlert が注記に残すので、このフェーズは主ドライバの絵に倒す
            let covered = SystemUIGate.isCovered(probe)
            judgmentAlertCovering = covered
            if covered { noteCodesThisStep.insert(.systemAlertPresent) }
            source = covered ? .wholeScreen : .primary
        }
        return source == .wholeScreen
    }

    /// 画面全体の絵が撮れなければ主ドライバへ落ちる(`FTDriveCore.performScreenshot` と同じ順)。
    /// 戻り値の wholeScreen は実際に撮れた側。
    /// **画素は PNG が申告した向きへ回してから返す**(XCUITest の横向きの絵は画素が縦のまま向きだけを持ち、木の横長の画面と
    /// 縦横が合わないので可視性検証が毎回判定せずに通った。申告の無い in-app の絵はそのまま)
    func judgmentCapture(wholeScreen: Bool) async throws -> (data: Data, wholeScreen: Bool) {
        if wholeScreen, let fb = fallbackDriver {
            if let raw = try? await fb.screenshot() {
                let shot = ImageDownscale.displayOrientedPNG(png: raw) ?? raw
                lastJudgmentCapture = (shot, true)
                return (shot, true)
            }
            // 合否は変えない。in-app の絵にはキーボード・システムアラートが写らない事実だけ残す
            noteCodesThisStep.insert(.judgmentCaptureFellBack)
        }
        let raw: Data
        do {
            raw = try await driver.screenshot()
        } catch is UnreadableScreenshot {
            // 絵が無いことは赤の根拠にも緑の根拠にもならない = 空のまま返し、各判定の「読めない」の扱いに任せる(注記を残す)
            noteCodesThisStep.insert(.screenshotUnreadable)
            lastJudgmentCapture = nil
            return (Data(), false)
        }
        let shot = ImageDownscale.displayOrientedPNG(png: raw) ?? raw
        lastJudgmentCapture = (shot, !primaryCaptureOmitsSystemUI)
        return (shot, false)
    }
}
