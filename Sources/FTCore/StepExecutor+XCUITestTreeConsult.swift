import Foundation

// inapp-boost の肯定の存在のアサーション・テキスト比較が見つからずに締め切りへ来たとき、赤にする前にアプリ自身の XCUITest の木を1回照会する(DR-199)
extension StepExecutor {
    /// 見えていると確かめられなかったときに立つ注記(XCUITest の木で見つかっても採らない)
    static let unverifiedVisibilityNotes: Set<StepNote> = [
        .visualTextCheckUnsupported, .visibilityGuardSkipped, .blankScreenshot, .screenshotUnreadable, .webViewCaptureBlank,
        .underSoftKeyboardNotChecked, .frameTooShortForTextNotChecked,
    ]

    /// 見つかって、テキストの可視性検証を通り、読めたときだけ要素を返す。in-app の木からアプリの中の材料で読めない描き方
    /// (iOS 27.2 の連絡先の空状態の文字は UIView にも読み上げ用の要素にも無く、OS の読み上げの仕組みにだけ出る)を拾う。
    /// **XCUITest の木はモーダルの裏の要素も残す**ので、見つかっただけで採らない = 可視性検証が無効・読めなかった回は採らない
    /// `matchedText`: テキスト比較(textIs 等)から呼ぶときの「その要素の値が期待に合えば、画面で確かめる文字」。nil を返す要素は
    /// 期待に合わない = 採らない(`xcuitestTreeNoMatch`)。存在のアサーションは渡さない(ラベルで確かめる)
    /// `page` = 呼び手が最後に読んだ in-app の木(覆いの確かめ。読み直すと、DOM を読めない WebView で XCUITest の木をもう1回読み、照会した木の ref が古くなる)
    func appXCUITestTreeMatch(step: FlowStep, page: SnapshotResponse?, phase: inout PhaseAccumulator,
                              matchedText: ((ElementInfo, SnapshotResponse) -> String?)? = nil) async throws -> ElementInfo? {
        // 可視性検証が無効なら下の「文字を読めた」でも落ちる。ここは XCUITest の木を読む手間を省くだけ
        guard !isAndroid, let xcuitest = typeDriver, let bundleID = consultBundleID() else { return nil }
        guard visibilityGuardActive(perStepGuard: step.occlusionGuard) else {
            noteCodesThisStep.insert(.xcuitestTreeNotConsulted)
            return nil
        }
        guard let tree = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &phase) else { return nil }
        guard let (element, _) = LocatorResolver.resolve(step: step, in: tree, strictForAssert: true) else {
            noteCodesThisStep.insert(.xcuitestTreeNoMatch)
            return nil
        }
        let textToVerify: String
        if let matchedText {
            guard let text = matchedText(element, tree) else {
                noteCodesThisStep.insert(.xcuitestTreeNoMatch)
                return nil
            }
            textToVerify = text
        } else {
            textToVerify = element.label ?? step.locator?.label ?? ""
        }
        guard !isCoveredByPage(element, in: tree, page: page, usesReport: false) else { return nil }
        let notesBefore = noteCodesThisStep
        let pixelsBefore = pixelsShowedTextThisStep
        pixelsShowedTextThisStep = false
        defer { pixelsShowedTextThisStep = pixelsShowedTextThisStep || pixelsBefore }
        // 照会の可視性の赤はステップの結論ではない(呼び手は「無い」等で落とす)= 失敗の絵に照会の切り抜きを添えない(DR-283 の C)
        let cropBefore = visibilityFailureThisStep
        defer { visibilityFailureThisStep = cropBefore }
        let flip = try await occlusionFlip(
            element: element, expectedText: textToVerify,
            elements: tree.elements, treeSource: .xcuitest, screen: tree.screen,
            keyboardShown: KeyboardWait.isShown(tree), keyboard: tree.keyboardFrame,
            looseMatch: false, perStepGuard: step.occlusionGuard, app: tree.sessionBundleID, phase: &phase)
        // 素通りの段(対象外の型・段が未設定・絵が古い 等)は文字を読まずに nil を返すので、画素に文字を読めた回だけ採る
        // 検証が素通りの段(対象外の型)で降りて画素を読まなかった行は、その枠を OCR で1回読む。XCUITest の木の行は
        // 入力欄の子(標準アプリのリマインダーの題名 = `textField "タイトル"`)を持つので行の確かめ(V4)に乗らず、見えていても採れなかった。
        // 結合ラベル(「題名、未実行」)は先頭の区切りで比べる(読み上げ用の文は描かれない = OCROnlyVisibility.rowLabelNotRead と同じ)。
        // モーダルの裏の行は枠で別の文字を読むので採らない
        let ocrText: String?
        if matchedText == nil {
            ocrText = element.label.flatMap { label in label.isEmpty ? nil : (OCROnlyVisibility.mergedLabelHead(label) ?? label) }
        } else {
            ocrText = textToVerify.isEmpty ? nil : textToVerify
        }
        if flip == nil, !pixelsShowedTextThisStep, occlusionOCRMode == .on,
           noteCodesThisStep.subtracting(notesBefore).isDisjoint(with: Self.unverifiedVisibilityNotes),
           let ocrText,
           let raw = try? await xcuitest.screenshot(),
           // 横向きの XCUITest の絵は画素が縦のまま向きだけを持つ = 回さないと木の画面と縦横が合わず読めない(judgmentCapture と同じ)
           case let shot = ImageDownscale.displayOrientedPNG(png: raw) ?? raw,
           case .read(let readable, _) = await RegionText.resolveWithinBudget(
               expected: ocrText,
               pngData: shot,
               frame: element.frame, screen: tree.screen), readable {
            pixelsShowedTextThisStep = true
        }
        guard flip == nil, pixelsShowedTextThisStep, noteCodesThisStep.subtracting(notesBefore).isDisjoint(with: Self.unverifiedVisibilityNotes) else {
            // 「通った」と言う注記なので、採らなかった(ステップは赤へ進む)照会の評価が立てた分は残さない
            for note in [StepNote.underSoftKeyboardNotChecked, .frameTooShortForTextNotChecked, .edgeCutLabelNotChecked] where !notesBefore.contains(note) {
                noteCodesThisStep.remove(note)
            }
            noteCodesThisStep.insert(.xcuitestTreeUnverified)
            return nil
        }
        return element
    }

    /// 見つけた物の場所に、ページの別の部品が見えている(`WebPageCover`)か、手前の別ウィンドウがタッチを受ける(`FrontWindowCoverMatch`)。
    /// `usesReport: false`(検証)は申告では決めない = どちらも画素で決める
    private func isCoveredByPage(_ element: ElementInfo, in tree: SnapshotResponse, page: SnapshotResponse?, usesReport: Bool = true) -> Bool {
        guard let page, WebPageCover.cover(of: element, in: tree.elements, page: page, usesReport: usesReport) != nil
                || (usesReport && FrontWindowCoverMatch.isCovered(element, page: page)) else { return false }
        noteCodesThisStep.insert(.xcuitestTreeUnverified)
        return true
    }

    /// XCUITest の木を照会する相手。無い(起こしていない・home / アプリ切替 / 別のアプリ / 終了の後)ときは照会せずに降りるので注記する。
    /// 呼ぶのは他の条件を通った後だけ(照会するはずだった所にだけ注記が付く)
    func consultBundleID() -> String? {
        if launchedBundleID == nil { noteCodesThisStep.insert(.xcuitestTreeNotConsulted) }
        return launchedBundleID
    }

    /// アプリの XCUITest の木を1回読む(DR-199・DR-202 の照会が共有する読み口)。
    /// XCUITest の snapshot は対象を activate する = 前面を離れたアプリを引き戻すので、activate しない /appstate で前面を確かめてから読む。
    /// 前面に無い → 注記なしの nil / 確認が答えない・木を読めない → `xcuitestTreeUnread` を立てた nil
    func readAppXCUITestTree(xcuitest: AppDriver, bundleID: String, phase: inout PhaseAccumulator) async -> SnapshotResponse? {
        let foreground: Bool
        do { foreground = try await xcuitest.isAppForeground(bundleID: bundleID) } catch {
            noteCodesThisStep.insert(.xcuitestTreeUnread)
            return nil
        }
        guard foreground else { return nil }
        let clock = ContinuousClock()
        let start = clock.now
        guard let tree = try? await xcuitest.snapshot() else {
            noteCodesThisStep.insert(.xcuitestTreeUnread)
            return nil
        }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        return tree
    }

    /// in-app の木が空で終わった失敗の文のために、アプリの XCUITest の木を1回読み、要素があれば返す(`SystemUIOverEmptyTree.xcuitestReadsInFront`)。
    /// 失敗の経路だけ(費用: /appstate 1回 + snapshot 1回)。システムの UI を待った注記がある回は既存の文が言うので読まない・
    /// 全画面のキーボードが隠した木は別の文が言うので読まない。所要は失敗の文のためだけなのでステップの集計に入れない。
    /// 2つの読みは同時でない(期限の時点で組み上がり途中だった画面が、照会の間に XCUITest の木に載る)ので、XCUITest を読んだ後に
    /// in-app をもう1回読み、まだ空のときだけ返す(組み上がっていたら「何かが覆っている」と言わない = 従来の文のまま)
    func xcuitestTreeInFrontOfEmptyTree(_ last: SnapshotResponse?) async -> SnapshotResponse? {
        guard !isAndroid, let xcuitest = typeDriver, let bundleID = launchedBundleID,
              let last, EmptyTreeAbsence.isEmpty(last), KeyboardWait.fullScreenKeyboardHidingTree(last) == nil,
              !noteCodesThisStep.contains(.waitedForSystemUI) else { return nil }
        var scratch = PhaseAccumulator()
        // 読めなかったときに読み口が立てる `xcuitestTreeUnread` は DR-199 の照会の率を数える注記 = この照会の分は残さない
        let unreadBefore = noteCodesThisStep.contains(.xcuitestTreeUnread)
        let read = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &scratch)
        if !unreadBefore { noteCodesThisStep.remove(.xcuitestTreeUnread) }
        guard let tree = read,
              SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: last, xcuitest: tree),
              let again = try? await driver.snapshot(), EmptyTreeAbsence.isEmpty(again) else { return nil }
        return tree
    }

    /// 否定形(notExist / waitForClose)が in-app の木で「無い」と結論する直前の照会の答え(DR-199)
    enum ScopedAbsenceVerdict: Equatable {
        /// 照会の条件に当たらない(スコープの容器が子を持つ・スコープ無し・Android・xcuitest モード)
        case notApplicable
        /// 条件には当たったが答えられなかった(前面に無い・木を読めない)= 従来どおり「無い」を結論する(注記 `xcuitest-tree-unread` が残るのは前面を確かめられない・木を読めない回だけ)
        case unanswered
        case absent
        case stillThere
        /// XCUITest の木がテンキーの吹き出しだけ(`KeypadPopover`)= どちらの木も対象の有無を言えない
        case hiddenByKeypad
    }

    /// 否定形が in-app の木で不在と見たとき、スコープの容器が空の形だけアプリの XCUITest の木を1回照会し、居れば `.stillThere`。
    /// 費用: 前面の確認 `/appstate` 1回 + XCUITest の snapshot 1回(数百 ms〜1 秒台)を、条件に当たる notExist が不在を結論する周ごとに払う。
    /// 見えているかは見ない(notExist は「木に無い」を確かめる = 可視性検証を掛けない。DR-199 の肯定側とは判定軸が逆)
    func scopedAbsenceConsult(step: FlowStep, snapshot: SnapshotResponse,
                              phase: inout PhaseAccumulator) async -> ScopedAbsenceVerdict {
        guard !isAndroid, let xcuitest = typeDriver,
              LocatorResolver.scopeContainerIsChildless(step, in: snapshot),
              let bundleID = consultBundleID() else { return .notApplicable }
        guard let tree = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &phase) else { return .unanswered }
        guard !KeypadPopover.hidesApp(tree) else { return .hiddenByKeypad }
        guard LocatorResolver.resolve(step: step, in: tree, strictForAssert: true) != nil else {
            noteCodesThisStep.insert(.xcuitestTreeNoMatch)
            return .absent
        }
        noteCodesThisStep.insert(.absenceContradictedByXCUITestTree)
        return .stillThere
    }

    /// 肯定形(countIs・select・送りの探索の各周)の解決用に、スコープの容器が in-app の木で空の形だけアプリの XCUITest の木を1回読んで返す(DR-199)。
    /// 否定形(`scopedAbsenceConsult`)と同じ条件・同じ読み口。**ref はその木を撮った XCUITest ドライバでだけ有効**なので、
    /// 撃つ操作に使うなら `appXCUITestTreeActionTarget` のようにドライバごと渡す。前面に無い・読めない = nil(従来どおり in-app の木で決める)
    /// 吹き出しだけの木は `keypadPopoverTreeThisStep` に控える(呼び手は「解けなかった」としか見ない = 控えないと「無い」と結論する)
    func scopedPresenceTree(step: FlowStep, snapshot: SnapshotResponse, phase: inout PhaseAccumulator) async -> SnapshotResponse? {
        keypadPopoverTreeThisStep = nil
        guard !isAndroid, let xcuitest = typeDriver,
              LocatorResolver.scopeContainerIsChildless(step, in: snapshot),
              let bundleID = consultBundleID() else { return nil }
        let tree = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &phase)
        keypadPopoverTreeThisStep = tree.flatMap { KeypadPopover.hidesApp($0) ? $0 : nil }
        return tree
    }

    /// 肯定形の検証(exist・テキスト比較・enabled・checked)の各周で in-app の木では解けなかったとき、`scopedPresenceTree` の条件の形だけ
    /// XCUITest の木で解く。解けたら `snapshot` をその木に差し替える(以後の読み・遮蔽の検証・失敗時の木はその木 = 要素と同じ木)。
    /// 可視性検証を掛ける呼び手は、解けた回の `treeSource` を `.xcuitest` にする
    func resolveScopedViaXCUITestTree(step: FlowStep, snapshot: inout SnapshotResponse, phase: inout PhaseAccumulator) async
        -> (element: ElementInfo, usedFallback: FlowLocator?, quality: LocatorResolver.MatchQuality)? {
        guard let tree = await scopedPresenceTree(step: step, snapshot: snapshot, phase: &phase),
              let found = LocatorResolver.resolveDetailed(step: step, in: tree, strictForAssert: true) else { return nil }
        snapshot = tree
        noteCodesThisStep.insert(.scopeResolvedViaXCUITestTree)
        return found
    }

    /// 明示 scrollFrame が in-app の木で解けず払わずに赤にする直前、アプリの XCUITest の木を1回照会し、解けて **XCUITest が押せる
    /// (`isHittable`)と答えた**容器なら、その枠(画面の pt = in-app の木と同じ座標)を `scrollFrameRect` にした step を返す(DR-241)。
    /// 型の出方が両ブリッジで割れる(`TabView(.page)` = XCUITest `collectionView` / in-app `other`)ので、MCP の木で書いた
    /// `.collectionView#pager_main` が本番だけ「matched nothing」になった。押せるかを聞くのは XCUITest の木がモーダルの裏も残すため
    /// (裏の容器の枠を払うと手前の物を撃つ)。**払う前(最初の読み)だけ呼ぶ**。払った後は `scrollFrameGone` が毎回引き直す
    /// `vertical` = 払う軸(探索は step.direction を持たず探索の向きで払うので、呼び手が渡す)。nil = 軸を見ない(先頭の一致の規則のまま)
    func scrollFrameFromXCUITestTree(_ step: FlowStep, inApp snapshot: SnapshotResponse, vertical: Bool?,
                                     phase: inout PhaseAccumulator) async -> FlowStep {
        guard !isAndroid, ScrollFrameResolution.scrollFrameUnresolved(step, in: snapshot), let locator = step.scrollFrame,
              let frame = await hittableScrollFrameInXCUITestTree(locator, vertical: vertical, inApp: snapshot, phase: &phase) else { return step }
        noteCodesThisStep.insert(.scrollFrameResolvedViaXCUITestTree)
        // 払った後の引き直しも同じ軸で選ぶ
        scrollFrameViaXCUITestTreeThisStep = (locator, vertical)
        var resolved = step
        resolved.scrollFrame = nil
        resolved.scrollFrameRect = frame
        return resolved
    }

    /// 払うたびの「明示 scrollFrame が消えたか」(払わずに赤にする判定)。in-app の木の判定(`scrollFrameUnresolved`)に加え、
    /// XCUITest の木で解いた容器(DR-241)は払った後に引き直し、無い・押せないなら消えたとする(rect は解決済み扱いなので、
    /// 引き直さないとシート・モーダルが置き換えた後も古い枠を払い続けて指の下の物を押す)。消えたときは元のセレクタを `step` へ戻す
    /// (呼び手の失敗文がセレクタを名指す)。引き直せたら枠を今の位置へ更新する。`swipesSent == 0` は解いた直後の読み = 引き直さない
    func scrollFrameGone(_ step: inout FlowStep, in snapshot: SnapshotResponse, swipesSent: Int,
                         phase: inout PhaseAccumulator) async -> Bool {
        if ScrollFrameResolution.scrollFrameUnresolved(step, in: snapshot) { return true }
        guard swipesSent > 0, let (locator, vertical) = scrollFrameViaXCUITestTreeThisStep else { return false }
        guard let frame = await hittableScrollFrameInXCUITestTree(locator, vertical: vertical,
                                                                  inApp: snapshot, phase: &phase) else {
            step.scrollFrame = locator
            step.scrollFrameRect = nil
            return true
        }
        step.scrollFrameRect = frame
        return false
    }

    /// XCUITest の木で解け、XCUITest が押せると答えた容器の枠。注記は言える事実だけ: 一致なし = `xcuitest-tree-no-match` /
    /// 読めない = `xcuitest-tree-unread`(`readAppXCUITestTree`)/ 一致したが押せない・押せるかを答えない = 付けない(セレクタは正しい)
    /// 払う軸が決まっている(`vertical` が nil でない)ときは、in-app の木の広さを借りて払う軸に送れる一致を選ぶ(XCUITest の木は向きも広さも持たない)
    private func hittableScrollFrameInXCUITestTree(_ locator: FlowLocator, vertical: Bool?, inApp snapshot: SnapshotResponse,
                                                   phase: inout PhaseAccumulator) async -> FTRect? {
        guard let xcuitest = typeDriver, let bundleID = consultBundleID(),
              let tree = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &phase) else { return nil }
        guard let found = vertical.map({ ScrollFrameResolution.resolve(locator, in: tree, vertical: $0, extentsFrom: snapshot) })
                ?? ScrollFrameResolution.resolve(locator, in: tree) else {
            noteCodesThisStep.insert(.xcuitestTreeNoMatch)
            return nil
        }
        // アプリの中で動く容器か(in-app の同じ枠の scrollable)を、押せるかより先に見る(聞かずに済む)。違えば解けなかった扱い = 払わずに赤
        guard ScrollFrameResolution.xcuitestFrameIsAppScroller(found.frame, inApp: snapshot) else { return nil }
        guard (try? await xcuitest.hitTest(ref: found.ref)) == .hittable(true) else { return nil }
        // XCUITest の木で解いた容器は rect になり `scrollContainer` の注記の段を通らないので、複数一致の申告はここで積む
        if pendingScrollFrameNote == nil {
            pendingScrollFrameNote = Self.ambiguousScrollFrameNote(locator, picked: found, in: tree)
        }
        return found.frame
    }

    /// 操作(tap・type 等)の対象が in-app の木で解けなかったとき、キーボードを閉じる・赤にする前にアプリの XCUITest の木を1回照会する。
    /// 見つかって **XCUITest が押せる(`isHittable`)と答えた**ときだけ、その木とドライバで撃つ(XCUITest の木はモーダルの裏の要素も残す =
    /// 見つかっただけでは採らない。押せるかの判定はデバイスの答えに任せる)。標準アプリのリマインダーの新規行の入力欄は in-app の木に
    /// 出ず、XCUITest の木にだけ出た。前面の確かめは `appXCUITestTreeMatch` と同じ(XCUITest の木の読みは activate する)
    func appXCUITestTreeActionTarget(step: FlowStep, action: String, page: SnapshotResponse?,
                                     phase: inout PhaseAccumulator) async -> (element: ElementInfo, usedFallback: FlowLocator?,
                                                                             snapshot: SnapshotResponse, driver: AppDriver)? {
        guard !isAndroid, let xcuitest = typeDriver, PreFireGuard.keyboardSensitiveActions.contains(action),
              let bundleID = consultBundleID() else { return nil }
        guard let tree = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &phase) else { return nil }
        guard let (element, usedFallback) = LocatorResolver.resolve(step: step, in: tree),
              (try? await xcuitest.hitTest(ref: element.ref)) == .hittable(true),
              !isCoveredByPage(element, in: tree, page: page) else { return nil }
        noteCodesThisStep.insert(.actedViaXCUITestTree)
        return (element, usedFallback, tree, xcuitest)
    }
}
