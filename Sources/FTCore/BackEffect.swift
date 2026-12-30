// BackEffect.swift
// 「back の前後で木が同一 = システム back がこの画面に効かなかった」の判定。
// MCP(ft_navigate)と DSL の back() が**同じ判定を共有する**(2箇所に持つと同じ画面で
// 食い違う)。自前ナビの画面はシステム back を無視するので、黙って次のステップへ進ませない。

import Foundation

public enum BackEffect {
    /// MCP がポーリングする回数・間隔。**DSL は after を1回しか撮らない**(ポーリングしない) ——
    /// MCP は1回のツール応答で判定を確定させる必要があるためポーリングで取りこぼしを減らすが、
    /// DSL は back() のたびに払う経路なので after は1枚だけ読んで判定する。
    ///
    /// **DSL は before も毎回素直に撮る**: 「前回の back() の後の木を
    /// 使い回す」自己シード方式を試したが、back() が連続していない限り一度も発火しない ——
    /// 実際 E2E 全 SUT で back() は各シナリオ1回ずつしか呼ばれず、この検知は恒久的に沈黙していた
    /// (「常に false を返す検出器」と区別が付かない = CLAUDE.md が名指しで戒める失敗の型)。
    /// DSL 側には StepExecutor のような「直前の木」を持ち回る仕組みが無いので、
    /// 持たせて状態を増やすより素直に読む方を選んだ(before+after で back() 1回につき
    /// スナップショット2枚。back() は E2E 全体で8回だけなので、フル実行に足しても数秒)
    public static let pollCount = 4
    public static let pollIntervalSeconds: Double = 0.3

    /// **直前のステップが back() だったときだけ**、before を読む前に木の整定を待つか(`afterBackAtStepCount` =
    /// `StepExecutor.backFiredAtStepCount`、`stepsRecorded` = 記録済みのステップ数)。
    /// pop した直後は約 0.7 秒、抜けた画面の戻るボタンが木に残り、before が after より1要素多いせいで
    /// 「木が違う = 効いた」になり注記が欠ける。待ちは時間ではなく既存の整定(`settleBeforeBackObservation`)で、
    /// それ以外の back() には払わせない
    public static func shouldSettleBeforeRead(afterBackAtStepCount: Int?, stepsRecorded: Int) -> Bool {
        afterBackAtStepCount == stepsRecorded
    }

    /// 木が同一かどうかの唯一の判定。指紋は StaleFrameDetector.treeFingerprint を使う
    /// (2つ目の指紋実装を作らない)。**入力欄の値も比べる** —— 本文を木に出さないブラウザ(実機の Chrome)は戻っても
    /// URL 欄の値しか変わらず、指紋(型・id・ラベル・枠)だけでは「効かなかった」と誤った。値を比べるのは入力欄だけ
    /// (`TypeReadback.isTextInput`)= 時計・進み具合のように効かない back の間にも動く値で、注記を黙らせない
    public static func treesAreIdentical(before: [ElementInfo], after: [ElementInfo]) -> Bool {
        StaleFrameDetector.treeFingerprint(of: before) == StaleFrameDetector.treeFingerprint(of: after)
            && before.filter(TypeReadback.isTextInput).map(\.value) == after.filter(TypeReadback.isTextInput).map(\.value)
    }

    /// back が何も変えなかったか。**キーボードの出入りも「効いた」と数える**(`KeyboardWait.isShown`)——
    /// Android の back は最初にキーボードだけを閉じ、キーボードはアプリの木の外なので、窓が縮まない画面では
    /// 木が同一のまま。数えないと「効かなかった・もう一度 back を」と言い、従うと2回目で画面まで戻る
    public static func hadNoEffect(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        treesAreIdentical(before: before.elements, after: after.elements)
            && KeyboardWait.isShown(before) == KeyboardWait.isShown(after)
    }

    /// **back がソフトキーボードを閉じただけで、画面は戻らなかったか**(Android の back は最初にキーボードだけを閉じる)。
    /// 前にキーボードが出ていて(`KeyboardWait.isShown`)、後に閉じたと読め(`shownState == false`。nil = 分からないは言わない)、
    /// 木が同一のとき。`hadNoEffect` はキーボードの出入りを「効いた」と数えるので、この場合は `shouldWarn` が黙る
    /// **同じ画面かは枠を見ずに要素(型・id・ラベル)が全部残っているかで決める** —— View の画面はキーボードが閉じると窓が広がり、
    /// 枠が変わり隠れていた行も木に現れる(容器 1280x1332 → 1280x2268 = 43周目 amax が木で観測)。別の画面へ戻れば前の画面の要素は消える
    public static func closedKeyboardOnly(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        guard KeyboardWait.isShown(before), KeyboardWait.shownState(after) == false else { return false }
        if sameScreenIgnoringLayout(before: before.elements, after: after.elements) { return true }
        // 全画面の入力ビュー(横向き)は前の木が空で比べる要素が無い = 言えなかった。Android の back はキーボードが出ている間は
        // まずキーボードだけを閉じるので、前が「全画面キーボードが木を隠していた」(`fullScreenKeyboardHidingTree` = 空か中身の無い帯だけ)と
        // 読め、後に中身のある要素が戻ったなら、キーボードだけが閉じた
        return KeyboardWait.fullScreenKeyboardHidingTree(before) != nil && after.elements.contains(where: hasName)
    }

    private static func hasName(_ e: ElementInfo) -> Bool {
        SnapshotRenderer.isSubstantive(e, flagging: [:])
            && !(TextNormalization.isBlank(e.identifier ?? "") && TextNormalization.isBlank(e.label ?? ""))
    }

    /// 前の木の要素(型・id・ラベル)が後の木に全部残っているか。前が空なら言えない(false)
    /// **比べるのは中身のある要素だけ**(`SnapshotRenderer.isSubstantive` = interactiveOnly と同じ述語)—— id だけの
    /// レイアウト容器はキーボードが閉じると木から落ちる(E2EY-Android の編集画面: `#nav_host_fragment` ×2 が閉じた後の木に無く、
    /// 撮り直しても戻らない = MCP で観測 11/9)
    static func sameScreenIgnoringLayout(before: [ElementInfo], after: [ElementInfo]) -> Bool {
        let key: (ElementInfo) -> String = { "\($0.type)|\($0.identifier ?? "")|\($0.label ?? "")" }
        // 名乗る物(id かラベル)の無い要素も比べない: 窓が広がると中身が収まり、スクロール容器が木から落ちる
        // (E2EX-Android の入力の種類: id もラベルも無い scrollView が閉じた後の木に無い = MCP で観測 11/9・49周目 amax F1)
        let substantive = hasName
        let beforeKeys = Set(before.filter(substantive).map(key))
        guard !beforeKeys.isEmpty else { return false }
        return beforeKeys.isSubset(of: Set(after.map(key)))
    }

    /// `closedKeyboardOnly` の注記の文(DSL 向け。もう一度戻すなら back() をもう一度)
    public static let keyboardClosedFact = "the screen did not go back"
    public static let keyboardClosedAdvice = "(to go back as well, call back() again)"
    public static let keyboardClosedNote = "back closed the soft keyboard; \(keyboardClosedFact) \(keyboardClosedAdvice)"

    /// **戻るボタンの無い画面で(= 左端のスワイプに落ちて)、前後で同じ画面に留まったか**。木が変わっても(スワイプが中身に届いた)
    /// 識別子の組が同じなら同じ画面。識別子が少ない画面(3 未満)は言えないので false(黙る)。戻るボタンがあれば押すので対象外
    public static func stayedOnSameScreen(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        guard !before.elements.contains(where: { $0.identifier == "BackButton" && $0.type == "button" }) else { return false }
        let ids: (SnapshotResponse) -> Set<String> = { Set($0.elements.compactMap { $0.identifier }.filter { !$0.isEmpty }) }
        let beforeIDs = ids(before)
        guard beforeIDs.count >= minimumIdentifiers else { return false }
        // 前後は同じ経路の木で比べる前提(DSL の back() は `AppDriver.observationSnapshot()` で両方読む)
        return beforeIDs == ids(after)
    }
    /// **back の後の木の持ち主が、対象アプリ(`expected`)でなくなったか**(Android の最初の画面での back = ランチャー等へ抜ける)。
    /// 持ち主が読めなければ false(黙る)。権限・インストーラ等のシステムのダイアログ(`ForegroundState.systemDialogPackages`)は
    /// アプリを抜けたのではなく手前に出ただけなので数えない
    public static func leftTheApp(afterOwner: String?, expected: [String]) -> Bool {
        guard let owner = afterOwner, !owner.isEmpty, !expected.contains(owner),
              !ForegroundState.systemDialogPackages.contains(owner) else { return false }
        return true
    }

    /// **back を撃つ前から、木の持ち主が対象アプリでなかったか**(`terminateApp()` / `clearAppData()` / `home()` の後はランチャー等が前面)。
    /// そうなら back がアプリを抜けたのではなく、back の注記(back-left-app・木が同一・同じ画面)はどれも事実と合わない。
    /// 持ち主が読めない・システムのダイアログは false(従来どおり注記の判定へ進む)
    public static func startedOutsideTheApp(beforeOwner: String?, expected: [String]) -> Bool {
        guard let owner = beforeOwner, !owner.isEmpty, !expected.contains(owner),
              !ForegroundState.systemDialogPackages.contains(owner) else { return false }
        return true
    }

    /// **back が前面の層(メニュー・ポップアップの候補)を閉じただけで、画面は戻っていないか**(iOS)。前の木の識別子のうち、後の木に残らなかったものが
    /// あり(層の分)、後の木の識別子は全部前の木にあった(新しい画面へ進んでいない)・後が `minimumIdentifiers` 個以上(同じ画面と言える)、
    /// 消えた要素に押せる型(`BridgeSnapshotThinning.operableTypes`。メニューの項目)がある。戻るボタンの有無は問わない
    /// (メニューが前面だとタッチが戻るボタンへ届かず層だけが閉じる)。ただし前の木に層があったとは**型からは言えない**ので言い切らない
    /// (親の画面へ戻っても、親の識別子が子の識別子の部分集合なら同じ形になる)
    public static func closedLayerOnly(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        func ids(_ s: SnapshotResponse) -> Set<String> { Set(s.elements.compactMap { $0.identifier }.filter { !$0.isEmpty }) }
        let beforeIDs = ids(before), afterIDs = ids(after)
        guard afterIDs.count >= minimumIdentifiers, afterIDs.isStrictSubset(of: beforeIDs) else { return false }
        let gone = before.elements.filter { e in
            guard let id = e.identifier, !id.isEmpty else { return false }
            return !afterIDs.contains(id) && BridgeSnapshotThinning.operableTypes.contains(e.type)
        }
        guard !gone.isEmpty else { return false }
        return looksLikeALayer(gone, screen: before.screen)
    }

    /// **back が前面のモーダル(in-app の `modalScope` の申告)を閉じただけで、ナビゲーションの段は減っていないか**(iOS inapp-boost)。
    /// 前の木にモーダルの申告があり後の木で消えた(後の木に要素がある)・前後の `/backgesture` の積みの数と段数の合計が同じ・
    /// 前に段数 2 以上の積みがある(= back を UIKit の積みが受け持てる画面。段数 1 の積みで包んだ CMP・RN の JS だけのスタックは
    /// 中で戻っても段が動かない)・Flutter の面が無い、のとき。`closedLayerOnly` が立たない形(モーダルの間は裏の画面が木から
    /// 外れる = 後の識別子が前の部分集合にならない)の材料。木の識別子・見本のラベルでは戻った回と見分けられない(戻り先に親の題名と
    /// 行のラベルが両方ある)。黙る形: 積みの無い画面(CMP・Flutter = 1回の back でメニューを閉じて画面も戻った反例の側)・答えの無い
    /// ブリッジ(xcuitest モード)・全画面の覆いで裏の積みが窓から外れる形(段数が食い違う)・**閉じるアニメの間に読んだ後の木**
    /// (SwiftUI のメニューは閉じ始めてから約 1.2 秒、申告が残ったまま要素 0 個 = 待たずに黙る)。
    /// 残る誤りの形: ネイティブの積みから CMP・RN の JS スタックの画面を push し、ナビゲーションバーを隠して左端の身振りも中の画面が裁くアプリでは、
    /// 中で戻っても UIKit の段は 2 のまま = 注記が付きうる(言い切らない注記なので据え置き。消すならモーダルの申告に Compose 層の合成かの種類が要る)
    public static func closedModalOnly(before: SnapshotResponse, after: SnapshotResponse,
                                       stacksBefore: BackGestureFactsResponse?, stacksAfter: BackGestureFactsResponse?) -> Bool {
        guard (before.modalScope?.droppedCount ?? 0) > 0, (after.modalScope?.droppedCount ?? 0) == 0,
              !after.elements.isEmpty,
              let stacksBefore, let stacksAfter, !stacksBefore.flutterSurface, !stacksAfter.flutterSurface,
              stacksBefore.stacks.contains(where: { $0.depth >= 2 }), stacksBefore.stacks.count == stacksAfter.stacks.count,
              stacksBefore.stacks.map(\.depth).reduce(0, +) == stacksAfter.stacks.map(\.depth).reduce(0, +)
        else { return false }
        return true
    }

    /// 消えた要素が層(メニュー・ポップアップ)の形か。層は画面の一部の塊で、全幅の行は持たない。**画面ごと入れ替わる遷移**
    /// (タブバーのあるアプリで詳細 → 一覧へ戻る = 後の識別子が前の真部分集合)は、消えた要素が全幅の行を含むか画面の半分を超えて散らばる。
    /// 幅・面積が読めない(画面が空)ときは言えないので false
    static let layerMaxAreaFraction = 0.5   // 消えた要素の外接矩形が画面の半分以下 = 一部の塊(根拠: 層は画面の半分を超えない形が通常。超えるなら全画面の入れ替わり)
    static let layerFullWidthFraction = 0.9 // 画面幅のこの割合以上の要素は全幅(行・バー)で、層の項目ではない
    static func looksLikeALayer(_ gone: [ElementInfo], screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0 else { return false }
        if gone.contains(where: { $0.frame.width >= screen.width * layerFullWidthFraction }) { return false }
        let minX = gone.map { $0.frame.x }.min()!, minY = gone.map { $0.frame.y }.min()!
        let maxX = gone.map { $0.frame.x + $0.frame.width }.max()!, maxY = gone.map { $0.frame.y + $0.frame.height }.max()!
        return (maxX - minX) * (maxY - minY) <= screen.width * screen.height * layerMaxAreaFraction
    }

    /// `closedLayerOnly` の注記の文
    public static let layerClosedNote = "back may have closed a layer in front of the screen (a menu or popup); the screen itself may not have gone back"
        + " — check the screen before calling back() again"  // 注記は1行(実行ログの注記の行は2行目を字下げしない)

    /// 同じ画面と言うのに要る識別子の数(1〜2 個では、別の画面でも同じ組になりうる)
    static let minimumIdentifiers = 3

    /// 注記を出すべきか。observations が空(=1度も撮り直せなかった)なら「変わっていない」と
    /// 断言する材料が無いので false(黙る)。1件でも back が効いた観測があれば false。
    /// 1件以上あり**すべてで何も変わっていない**なら true
    public static func shouldWarn(before: SnapshotResponse, afterObservations: [SnapshotResponse]) -> Bool {
        guard !afterObservations.isEmpty else { return false }
        return afterObservations.allSatisfy { hadNoEffect(before: before, after: $0) }
    }

    /// 左端のドラッグが押せる要素を横切った回の注記。前後の木が同じ(戻っていない)と言えるなら、仮定形の
    /// 「押したかもしれない」(`backCrossedTappables`)より事実(`backIneffective` / iOS は `backStayedOnScreen`)を先に言う。
    /// Android でアプリを抜けた回は木が替わっているので crossed のまま
    public static func noteWhenCrossed(before: SnapshotResponse, after: SnapshotResponse, isAndroid: Bool,
                                       expectedOwners: [String]) -> StepNote {
        if isAndroid, leftTheApp(afterOwner: after.sessionBundleID, expected: expectedOwners) { return .backCrossedTappables }
        if shouldWarn(before: before, afterObservations: [after]) { return .backIneffective }
        if !isAndroid, stayedOnSameScreen(before: before, after: after) { return .backStayedOnScreen }
        return .backCrossedTappables
    }

    /// 注記の中核文。呼び手ごとに末尾(advice)だけ変える —— MCP はツール呼び出しとして
    /// 「send back again」と言えるが、DSL の読者はシナリオを書いている人なので
    /// 「call back() again」と DSL コマンドで言う
    public static let summary = "the tree is identical to the one before back — back appears to"
        + " have had no effect on this screen (apps drawing their own back button often ignore"
        + " the system back)"
    /// **繰り返しを勧めない・戻るボタンがあると決めつけない**: ルートの画面や戻るの無いダイアログの前では、どちらにも従えない
    /// (39周目 im4 F3・iultra F1)。キーボードだけ閉じた back は `hadNoEffect` が「効いた」と数えるので、もう一度で進む形は無い
    public static let mcpAdvice = "if this screen has its own back or close control, tap it instead (on the app's first screen,"
        + " or in front of a dialog that ignores back, there may be nothing for back to go back to)"
    public static let dslAdvice = "if this screen has its own back or close control, tap() it instead of back() (on the app's"
        + " first screen, or in front of a dialog that ignores back, there may be nothing for back() to go back to)"

    public static func note(advice: String) -> String { "\(summary); \(advice)" }

    /// 前面の覆いを名指してよい注記(= 画面が戻っていない形)。戻った・層を閉じた・アプリを抜けた形では言わない
    static let notesNamingFront: [StepNote] = [.backIneffective, .backStayedOnScreen, .backNoGesture, .backCrossedTappables]
}

extension StepExecutor {
    /// 画面が戻らなかった back() の注記に足す、前面の割り込み・モーダルの名指し(閉じない・合否は変えない)。
    /// 言うのは撃つ前と撃った後の**両方**の木に出ているものだけ(撃たなかった回は `after` = nil で前の木だけ)。宣言済みの割り込みが先
    public func frontNamedAfterBack(note: StepNote?, before: SnapshotResponse, after: SnapshotResponse?) -> String? {
        guard let note, BackEffect.notesNamingFront.contains(note) else { return nil }
        let trees = [before] + (after.map { [$0] } ?? [])
        if let handler = interruptHandlers.first(where: { handler in trees.allSatisfy { handler.matchDetect(in: $0) != nil } }) {
            return "the declared interruption \(handler.key) was on screen when back() was called"
                + " (back() does not close declared interruptions; close it before back())"
        }
        return FrontModalWatch.stillInFront(before: before, after: after, isAndroid: isAndroid).map {
            "\($0.describe) was in front when back() was called; close it before back()"
        }
    }

    /// 直前が back() のときの before の読みの前に、木が2回続けて同じになるまで待つ(`settledSignature` = 上限つきの既存の整定。
    /// 新しい待ちの定数は足さない)。読めなければ待たずに進む(判定材料が無いのに止めない)
    public func settleBeforeBackObservation() async {
        var phase = PhaseAccumulator()
        _ = try? await settledSignature(phase: &phase)
    }
}
