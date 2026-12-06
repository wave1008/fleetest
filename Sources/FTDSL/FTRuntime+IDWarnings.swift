// FTRuntime+IDWarnings.swift
// シナリオ終了時の id の警告(台帳に無い `#id`・一度も解決できなかった id)。状態(unknownIDs 等)は FTRuntime.swift の FTDriveCore が持つ

import FTCore
import Foundation

extension FTDriveCore {
    /// **台帳(ft_snapshot が貯めた実在 id)に無い `#id`** を dry-run で警告する。
    /// 綴り誤り・でっち上げは構文検証を通ってしまうため、この警告が無いと実機で初めて分かる。
    /// **失敗にはしない** —— 台帳は「撮った画面ぶんだけ」なので、新しい画面の id は当然載っていない。
    /// シナリオ終了時に1回だけ呼ぶ(dry-run 以外では unknownIDs が空なので no-op)。
    ///
    /// **薄い台帳では黙る**: 台帳の有無だけで判定すると、1画面しか撮っていない状態で
    /// 既存シナリオを回したときに**他画面の id を全部「綴り誤り」と言う**(実測 44/47 シナリオが
    /// 誤警告。ドッグフーディングで判明)。**そのシナリオが触る id の 2/3 以上が
    /// 台帳に在るときだけ**警告する = 台帳がこの範囲をカバーしている証拠がある場合に限る。
    /// 綴り誤りは「多数の正しい id に少数の誤り」という形で出るので、この比で拾える
    public func warnAboutUnknownIDs() {
        guard !unknownIDs.isEmpty else { return }
        guard unknownIDs.count * 3 <= unknownIDs.count + seenKnownIDs.count else { return }
        let listed = unknownIDs.keys.sorted().map { "`#\($0)`" }.joined(separator: ", ")
        let labelLike = unknownIDs.keys.contains { $0.first?.isWhitespace == true }  // id は空白で始まらない = `# 1` はラベルのつもり
        let message = "\(listed): no snapshot taken for this project contains this id "
            + "(it may be misspelled). If it belongs to a screen that has not been captured yet, "
            + "take a fresh ft_snapshot of that screen"
            + (labelLike ? ". A selector that starts with `#` is read as an id; to match a label that starts with `#`, write it with a leading `=` (for example `=# 1`)" : "")
        emit(.log("⚠️ " + message))
        addSuggestion(FixSuggestion(isStrong: false, message: message,
                                    japanese: ScenarioReportText.unknownIDs(listed: listed, labelLike: labelLike)),
                      emitEvent: false, file: "", line: 0)
    }

    /// 型を書かないラベルが、撮った画面では画像にしか付いていなかった(DR-270 で画像に当たらない)ことを dry-run で警告する。
    /// シナリオ終了時に1回だけ呼ぶ(dry-run 以外では imageOnlyLabelHits が空なので no-op)
    public func warnAboutImageOnlyLabels() {
        for (label, hit) in imageOnlyLabelHits.sorted(by: { $0.key < $1.key }) {
            let advice = LocatorResolver.imageTypeAdvice(for: hit.locator, label: label)
            let message = "\"\(label)\" (\(hit.description)): in the snapshots taken for this project only an image has this label,"
                + " and a label without a type does not match images — " + advice
            emit(.log("⚠️ " + message))
            addSuggestion(FixSuggestion(isStrong: false, message: message,
                                        japanese: ScenarioReportText.imageOnlyLabel(label: label, description: hit.description,
                                                                                    advice: advice)),
                          emitEvent: false, file: "", line: 0)
        }
    }

    /// 否定側でしか現れず、一度も解決できなかった `#id` を弱い提案として残す。
    /// シナリオ終了時に1回だけ呼ぶ(ftRunAfterEach 後)
    public func warnAboutNeverResolvedIDs() {
        for (id, description) in negativeOnlyIDs.sorted(by: { $0.key < $1.key })
        where !resolvedIDs.contains(id) {
            addSuggestion(FixSuggestion(
                isStrong: false,
                message: "`#\(id)` never resolved during this scenario"
                    + " (\(description)). Negative assertions also pass when the id is misspelled, "
                    + "so make sure the id really exists",
                japanese: ScenarioReportText.neverResolvedID(id: id, description: description)),
                emitEvent: false, file: "", line: 0)
        }
        for (selector, description) in notCheckedOnlySelectors.sorted(by: { $0.key < $1.key })
        where !checkedObservedSelectors.contains(selector) {
            let message = "`\(selector)` passed checkIsOFF, but the element never reported a check state "
                + "(on or off) during this scenario (\(description)). If it points at an element with no "
                + "check state (a plain button) or at an implementation that reports only \"on\" or nothing "
                + "(custom-drawn SwiftUI buttons; Compose checkboxes on iOS), **any assertion passes**. "
                + "Turn it on and verify checkIsON as well"
            emit(.log("⚠️ " + message))  // 提案だけだとレポートにしか残らず、run と ft_run_scenario の出力に出ない
            addSuggestion(FixSuggestion(isStrong: false, message: message,
                                        japanese: ScenarioReportText.checkIsOFFUnobserved(selector: selector,
                                                                                          description: description)),
                          emitEvent: false, file: "", line: 0)
        }
        // 見本はあるのに分類器を学習・読み込みできなかった = checkIsON/OFF は黙って a11y へ倒れている(注記
        // vision-classifier-unavailable)。理由は分類器の言ったことをそのまま出す(原因を推測して書き足さない)
        for (name, error) in executor.visionClassifierErrors.sorted(by: { $0.key < $1.key }) {
            let message = "\(name) has sample images but could not be trained or loaded during this scenario: \(error)"
                + (name == CheckStateClassifier.name ? " — checkIsON / checkIsOFF used accessibility only" : "")
            emit(.log("⚠️ " + message))
            addSuggestion(FixSuggestion(isStrong: false, message: message,
                                        japanese: ScenarioReportText.classifierUnavailable(
                                            name: name, error: "\(error)", isCheckState: name == CheckStateClassifier.name)),
                          emitEvent: false, file: "", line: 0)
        }
        // 画像分類器が自分の見本を取り違えている = 本番の画像でも取り違えうる(学習の点検。VisionClassifier.selfCheck)
        for (name, mismatches) in executor.visionClassifierMismatches.sorted(by: { $0.key < $1.key }) {
            let shown = mismatches.prefix(5).map(VisionClassifier.describe).joined(separator: "; ")
            let more = mismatches.count > 5 ? " and \(mismatches.count - 5) more" : ""
            addSuggestion(FixSuggestion(
                isStrong: false,
                message: "\(name) cannot tell its own sample images apart: \(shown)\(more)."
                    + " Add samples that separate these labels or remove the misleading ones"
                    + " (check with `fleetest vision check`)",
                japanese: ScenarioReportText.classifierMismatches(name: name, shown: shown, more: max(0, mismatches.count - 5))),
                emitEvent: false, file: "", line: 0)
        }
        for (selector, met) in branchOutcomes.sorted(by: { $0.key < $1.key }) where !met {
            addSuggestion(FixSuggestion(
                isStrong: false,
                message: "ifCanSelect \"\(selector)\" never matched during this scenario"
                    + " (the selector may be stale; a non-match is not a failure, so it goes unnoticed)",
                japanese: ScenarioReportText.ifCanSelectNeverMatched(selector: selector)),
                emitEvent: false, file: "", line: 0)
        }
    }
}
