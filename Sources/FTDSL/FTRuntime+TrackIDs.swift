// FTRuntime+TrackIDs.swift
// dry-run / 実行中の id・画像だけのラベル・checked 観測の追跡(結果は IDWarnings が警告する)。状態は FTRuntime.swift の FTDriveCore が持つ
import Foundation
import FTCore

extension FTDriveCore {
    /// dry-run 中、**台帳に無い `#id`** を覚える(綴り誤り・でっち上げの検出。SelectorInventory)。
    /// 台帳が無い/そのプラットフォームの記録が無いなら何もしない = 「知らない」を「間違い」と言わない
    func trackUnknownIDs(step: FlowStep, description: String) {
        guard let knownIDs, !knownIDs.isEmpty else { return }
        let locators = ([step.locator] + (step.fallbacks ?? [])).compactMap { $0 }
        for id in locators.flatMap(SelectorInventory.exactIDs(in:)) {
            if knownIDs.contains(id) {
                seenKnownIDs.insert(id)
            } else if unknownIDs[id] == nil {
                unknownIDs[id] = description
            }
        }
    }

    /// dry-run 中、**型を書かない完全一致のラベルで、撮った画面では画像にしか付いていなかったもの**を覚える
    /// (DR-270 で画像に当たらなくなった。`.image&&ラベル` への書き直し漏れ)
    func trackImageOnlyLabels(step: FlowStep, description: String) {
        guard let imageOnlyLabels, !imageOnlyLabels.isEmpty else { return }
        for locator in ([step.locator] + (step.fallbacks ?? [])).compactMap({ $0 })
        where locator.type == nil && (locator.labelMatch ?? .exact) == .exact {
            guard let label = locator.label.map({ SnapshotRenderer.displayText($0) }),
                  imageOnlyLabels.contains(label), imageOnlyLabelHits[label] == nil else { continue }
            imageOnlyLabelHits[label] = (description, locator)
        }
    }

    /// `#id` が「解決できた」のか「否定側でしか使われていない」のかを覚える。
    /// notExist / countIs 0 は要素が**無い**ことで成功するので、解決の証拠にはならない
    func trackIDResolution(step: FlowStep, status: StepResult.Status, description: String, behindModal: Bool,
                           resolvedByFingerprint: Bool = false, absenceMatched: [FlowLocator] = []) {
        // スコープ付き(`#容器 >> #id`)の否定は「容器の外にあること」の検証であり、
        // id が実在しても解決しない。typo 検出の対象から外す(誤検知になるため)
        let locators = ([step.locator] + (step.fallbacks ?? [])).compactMap { $0 }
        let ids = locators.filter { $0.scope?.isEmpty ?? true }.compactMap { $0.id }
        let isNegative = step.assert == "notExists"
            || (step.assert == "count" && step.expectedCount == 0)
        let succeeded: Bool
        // 解決したと言えるのは**実際に一致した候補だけ**(`#ok || #okk` が #ok で通っても #okk は解決していない。
        // 指紋で掴んだ回は元のロケータが一致していない = 直した先だけ数える。書き戻せなかった回は .passed で来るので
        // `resolvedByFingerprint` で外す)。数えると後の notExist("#okk") の綴りの提案を黙って消す
        let matched: [FlowLocator]
        switch status {
        case .passed: succeeded = true; matched = resolvedByFingerprint ? [] : (step.locator.map { [$0] } ?? [])
        case .passedViaFallback(let fallback): succeeded = true; matched = [fallback]
        case .healed(let healed): succeeded = true; matched = [healed]
        case .failed, .skipped, .inconclusive: succeeded = false; matched = []
        }
        // **スコープの容器の id と、スコープ付きの対象の id も、肯定の手順が通った回に解決している**(容器が木に無ければスコープ付きの
        // ロケータは何にも一致しない)。数えないと `tap("#list_rows >> #row_03")` が通った後の `notExist("#list_rows")` に「一度も
        // 解決しなかった・綴りを確かめろ」と提案した。否定は容器が無くても通るので数えない
        // 否定でも、消えるのを待つ間に木で一致した候補(`absenceMatched`)は解決している
        for locator in (succeeded && !isNegative ? matched : []) + absenceMatched {
            for id in (locator.scope ?? []).compactMap(\.id) + [locator.id].compactMap({ $0 }) {
                resolvedIDs.insert(id)
                negativeOnlyIDs[id] = nil
            }
        }
        guard !ids.isEmpty else { return }
        for id in ids {
            if isNegative, succeeded, !behindModal, negativeOnlyIDs[id] == nil, !resolvedIDs.contains(id) {
                // 手前のダイアログが裏を隠した木で通った否定(注記 absence-behind-modal)は、綴りではなくダイアログが理由 = 積まない
                // **通った否定だけ**を積む(提案の前提は「綴り誤りでも通る」)。赤の否定(要素が在った・背面で読まなかった)に
                // 「綴りを確かめろ」と言うと事実と逆になった(16周目 im4 F2・22周目 iultra F1)
                negativeOnlyIDs[id] = description
            }
        }
    }

    /// `checkIsOFF` が「状態を持たない要素」を指していないかを覚える。
    /// notExist の id typo と同じ構造の穴(**何を指しても成功する**)なので、同じく run 終了時に警告する
    func trackCheckedObservation(step: FlowStep, status: StepResult.Status,
                                         outcome: StepOutcome?, selectorText: String?,
                                         description: String) {
        guard let assert = step.assert, assert == "checked" || assert == "notChecked",
              let key = selectorText else { return }
        if outcome?.observedChecked == true {
            checkedObservedSelectors.insert(key)
            notCheckedOnlySelectors[key] = nil
            return
        }
        guard assert == "notChecked", !checkedObservedSelectors.contains(key) else { return }
        switch status {
        case .passed, .passedViaFallback, .healed:
            if notCheckedOnlySelectors[key] == nil { notCheckedOnlySelectors[key] = description }
        case .failed, .skipped, .inconclusive:
            break
        }
    }
}
