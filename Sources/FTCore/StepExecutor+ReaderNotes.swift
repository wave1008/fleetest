import Foundation

extension StepExecutor {
    /// コードだけでなく文言もステップの説明(括弧書き)に出す注記。書き手が読んで書き方を変えるためのもので、結果 JSON のコードだけでは
    /// レポート・コンソールに出ない(`note(_:into:)` を通らない経路で立てる注記)
    /// **書き手への警告として足した注記(合否を変えない)はここに載せる** —— 載せ忘れると結果 JSON のコードにしか出ず、レポートでは
    /// 注記の無い ✅ に見える(40周目 iultra F1・im4 F1: absence-behind-modal / covered-by-front-element)
    static let readerFacingNotes: [StepNote] = [.ordinalWithoutScope, .absenceCheckedOnAnotherApp, .absenceOnStoppedApp,
                                                .openedURLLandedOnAnotherApp, .absenceBehindModal,
                                                .absenceBehindFlutterDialog,
                                                .coveredByFrontElement, .coveredByFrontElementReadOnScreen,
                                                .coveredByFrontElementFromSemantics, .typeFocusNotReported,
                                                .countInScrollingList, .ordinalShiftedByScroll, .relativeLeftTheList, .underSoftKeyboardNotChecked,
                                                .frameTooShortForTextNotChecked, .edgeCutLabelNotChecked,
                                                .selectorTextOnScreen, .absenceReferenceMissing, .frontPressableNotRefused, .scrolledOnOtherApp, .actedOnOtherApp,
                                                .textAssertIgnoredValue, .judgmentCaptureFellBack, .staleScreenshot, .screenshotUnreadable]
    func readerNotesText() -> String? {
        Self.joinNotes(Self.readerFacingNotes.filter { noteCodesThisStep.contains($0) }.map { note in
            if note == .absenceCheckedOnAnotherApp || note == .absenceOnStoppedApp,
               let stopped = absenceReadWhileStoppedThisStep, let app = appUnderTestBundleID {
                return Self.absenceReadWhileStoppedText(appUnderTest: app, owner: stopped.owner, command: stopped.command,
                                                        adviceCommand: appUnderTestAdviceCommand)
            }
            if note == .frontPressableNotRefused, let names = frontPressableNotRefusedThisStep {
                return "the app reports \(names.cover) is drawn in front of the center of \(names.target),"
                    + " so this may have hit \(names.cover) instead"
            }
            if note == .openedURLLandedOnAnotherApp, let owner = landedOnForeignAppThisStep {
                return OpenURLLanding.landedText(owner: owner, appUnderTest: appUnderTestBundleID)
            }
            return note.text
        }.joined(separator: " / "))
    }
}
