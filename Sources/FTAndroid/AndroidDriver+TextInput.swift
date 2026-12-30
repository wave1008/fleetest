// AndroidDriver+TextInput.swift
// clearInput・キーボード・type・Enter(テキスト注入まわり)。
import CryptoKit
import Foundation
import FTBridgeClient
import FTCore
import FTEmulatorGrpc

extension AndroidDriver {
    public func clearInput(ref: Int?) async throws {
        beginAction()
        restoreStateIfNeeded()
        try refuseIfStepExpectationContradicts(ref)
        let ref = try await confirmedFieldRef(ref)
        let target = bridgeRef(ref)
        // ref 無し = 焦点の欄を消す。解除画面(PIN)が焦点を持つと、その欄(空の PIN)を「消した」と読み返して成功を返し、
        // アプリの欄は残っていた。覆いが焦点を持つなら撃たない(ft_type と同じ理由・同じ文言)
        if ref == nil, shadeHoldsInputFocus() { throw Self.coveredFieldError() }
        if try await typedIntoBrowserPage(ref: ref, text: nil) { return }
        if try await typedIntoNumberField(ref: ref, bridgeRef: target, text: nil) { return }
        do {
            pendingTypeNote = try await withoutStepExpectation { try await withBridge {
                try await $0.clearInput(ref: target)
                return $0.lastActionNote
            } }
        } catch let error as DriverError {
            throw Self.noFocusFrontAdvice(after: error, front: noInputFocusFront(after: error),
                                          lastTreePackage: noFocusTreePackage) ?? error
        }
    }

    /// 入力フォーカス不在で落ちた直後の前面。**シェードはアプリ窓を覆うだけで最前面のアプリは下のまま**なので
    /// 窓の並びから覆いを見る(`topmostAppPackage` だけではシェードの下のアプリが返る)。照会は「フォーカス不在」の回だけ・不明は nil
    /// **`noFocusTreePackage` を読む前に呼ぶ**(離れたアプリの控えからランチャーを落とす)
    private func noInputFocusFront(after error: DriverError) -> String? {
        guard case .badResponse(let status, _) = error, status != 422,
              let result = try? adbAnswering(["shell", "dumpsys", "window", "windows"]), result.status == 0 else { return nil }
        departedTreePackage = Self.departedForAdvice(departedTreePackage, last: lastTreeForegroundPackage) {
            if case .value(let home) = homePackage() { return home }
            return nil
        }
        return shadeHoldsInputFocus(windows: result.output)
            ? "com.android.systemui" : AndroidForegroundWindows.topmostAppPackage(dumpsys: result.output)
    }

    /// 落ちた直後にソフトキーボードが出ているか(読めない・ブリッジの失敗以外は false)。ref 無しの type の案内用
    private func noInputFocusKeyboardShown(after error: DriverError) -> Bool {
        guard case .badResponse = error,
              let result = try? adbAnswering(["shell", "dumpsys", "window", "windows"]), result.status == 0 else { return false }
        return AndroidForegroundWindows.keyboardVisible(dumpsys: result.output)
    }

    /// 通知シェード・クイック設定・解除画面が入力フォーカスを持つか。読めないときは false(覆いの案内も、追加の BACK も撃たない側)
    public func shadeHoldsInputFocus() -> Bool {
        guard let windows = try? adbAnswering(["shell", "dumpsys", "window", "windows"]), windows.status == 0 else { return false }
        return shadeHoldsInputFocus(windows: windows.output)
    }

    /// `windows` = 読み済みの `dumpsys window windows`。窓が可視の回だけ焦点を読む(正常系に adb を足さない)
    func shadeHoldsInputFocus(windows: String) -> Bool {
        guard AndroidForegroundWindows.shadeCovering(dumpsys: windows),
              let focus = try? adbAnswering(["shell", "dumpsys", "window", "displays"]), focus.status == 0 else { return false }
        return AndroidForegroundWindows.inputFocusHeldByShade(dumpsys: focus.output)
    }

    /// ホストの ref をブリッジが知っている ref へ写す(DOM 由来だけ差し替わる。domBridgeRefs 参照)。
    /// **タップ系は写さない** —— あちらは座標をホストが持っているので、写すと逆に古い a11y の
    /// 中心へ撃つことになる
    private func bridgeRef(_ ref: Int?) -> Int? {
        guard let ref else { return nil }
        return domBridgeRefs[ref] ?? ref
    }

    /// ソフトキーボードを閉じる(DSL の hideKeyboard)。ブリッジの /hidekeyboard
    /// (BridgeRouter.handleHideKeyboard、ESCAPE キー注入)経由。adb keyevent 直行にしない
    /// (back() と違い、ESCAPE は IME にだけ吸われる想定でアプリの画面遷移を起こさない)
    /// ソフトキーボードを閉じる。**ESCAPE は効かない**(実機で確認。ブリッジの
    /// /hidekeyboard は撃っても IME が閉じない)ので、唯一効く BACK キーを使う。
    /// **BACK は出ていないときに撃つと画面が戻ってしまう**ため、必ず dumpsys で可視を確かめてから
    /// 撃つ(hideKeyboard は冪等が契約。出ていなければ no-op)
    public func hideKeyboard() async throws { beginAction(); _ = try await hideKeyboardIfShown() }

    /// 出ていなければ何も送らずに false(AppDriver.hideKeyboardIfShown の doc)
    public func hideKeyboardIfShown() async throws -> Bool {
        beginAction()
        // **読めないを「出ていない」に畳まない**(デバイスが居ない・adb が詰まった回に成功を返していた)
        let dumpsys = try adbAnswering(["shell", "dumpsys", "window", "windows"])
        guard dumpsys.status == 0 else {
            throw DriverError.badResponse(status: Int(dumpsys.status),
                body: "could not read whether the keyboard is showing (dumpsys window): \(dumpsys.tail)")
        }
        guard AndroidForegroundWindows.keyboardVisible(dumpsys: dumpsys.output) else { return false }
        // **通知シェード・クイック設定が前面だと BACK はそれを畳むだけでキーボードは残る**。クイック設定は
        // 「クイック設定 → 通知シェード → 閉じる」の2回の BACK で畳まれ、キーボード用の BACK はその後の1回(合わせて最大 3 回)。
        // 覆いが残っている間だけ BACK を重ね、覆いが無くなってからの1回は従来の1回と同じ(読み直さずに成功とする)。
        // 上限まで撃ってもキーボードが残るなら、閉じたと言わず断る
        // 覆いは焦点で見る: 通知の到着でも窓は可視になりうるが BACK はキーボードに届く。閉じ途中を見て重ねると、2回目がアプリの画面を戻す
        var covered = shadeHoldsInputFocus(windows: dumpsys.output)
        for _ in 0..<Self.hideKeyboardMaxBacks {
            try await sendKeyevent("KEYCODE_BACK", what: "hiding the keyboard")
            await settleViaBridge()
            guard covered else { return true }
            let again = try adbAnswering(["shell", "dumpsys", "window", "windows"])
            guard again.status == 0, AndroidForegroundWindows.keyboardVisible(dumpsys: again.output) else { return true }
            covered = shadeHoldsInputFocus(windows: again.output)
        }
        throw DriverError.badResponse(status: 422, body: "the keyboard is still showing after \(Self.hideKeyboardMaxBacks) BACK presses:"
            + " the notification shade or quick settings is in front and took them. Close it first (DSL: back() / MCP: ft_navigate back),"
            + " then hide the keyboard")
    }

    /// クイック設定(畳み 2 回)+ キーボード(1 回)
    static let hideKeyboardMaxBacks = 3

    /// ブリッジ snapshot の結果をホスト側 ref テーブルにも写す(CLI プロセス跨ぎの手動駆動を保つ)。internal = テストが表を置く口
    func syncLocalState(from snapshot: SnapshotResponse) {
        var centers: [Int: (x: Double, y: Double)] = [:]
        for element in snapshot.elements {
            centers[element.ref] = (x: element.frame.centerX, y: element.frame.centerY)
        }
        refCenters = centers
        refExpectationTable = Dictionary(snapshot.elements.map { ($0.ref, RefExpectation($0)) },
                                         uniquingKeysWith: { first, _ in first })
        lastSliders = snapshot.elements.filter { $0.type == "slider" }
        screen = snapshot.screen
        persistState()
    }

    public func type(ref: Int?, text: String) async throws {
        // ref は**ブリッジまで通す**(ホスト側で tap+ref:nil に分解しない)。分解すると
        // ブリッジは「フォーカス中のフィールドへ注入」(findFocus)しかできず、直前の scene で
        // 別フィールドがフォーカスを保持している+フォーカス遷移が負荷で遅れた実行で
        // 旧フィールドへ誤追記する(hello123secret42 事故)。ブリッジの ref 経路
        // (InputInjector.setTextAppendingAt)は「タップ点にある editable ノードそのもの」へ
        // SET_TEXT + 期限内リトライするため、誤爆が構造的に起きない。
        // v10-v12 のブリッジ側修正がここの分解のせいで一度も実行されていなかった。
        //
        // 末尾の改行1つは ACTION_SET_TEXT では文字として入るだけで IME アクションにならないため、
        // 分離して本文の SET_TEXT 後に Enter キーイベントを送る(pressEnter と同じ経路。文中の
        // 改行はそのまま文字として本文に残す)
        restoreStateIfNeeded()
        beginAction()
        try refuseIfStepExpectationContradicts(ref)
        let ref = try await confirmedFieldRef(ref)
        let target = bridgeRef(ref)
        let (main, hasTrailingNewline) = Self.splitTrailingNewline(text)
        do {
            var onPage = try await typedIntoBrowserPage(ref: ref, text: main)
            if !onPage { onPage = try await typedIntoNumberField(ref: ref, bridgeRef: target, text: main) }
            if onPage {
                noteInnerNewline(main)
                typedSinceLastTap = true
                if hasTrailingNewline { try await sendEnter() }
                return
            }
            guard hasTrailingNewline else {
                pendingTypeNote = try await acceptingUnreadNumber { try await withoutStepExpectation { try await withBridge {
                    try await $0.type(ref: target, text: text)
                    return $0.lastActionNote
                    } } }
                noteInnerNewline(main)
                typedSinceLastTap = true
                return
            }
            // 本文が空でも ref があれば SET_TEXT を通し、対象ノードへのフォーカス確立を維持する
            pendingTypeNote = try await acceptingUnreadNumber { try await withoutStepExpectation { try await withBridge {
                try await $0.type(ref: target, text: main)
                return $0.lastActionNote
                } } }
            noteInnerNewline(main)
        } catch let error as DriverError {
            // 前面が systemui(通知シェード・クイック設定・ロック画面・アシスタント)ならそれが入力フォーカスを持っている。
            // 照会は「フォーカス不在」で落ちた回だけ(正常系には掛からない)
            // 失敗の種類に依らず覆い・アプリ不在を言う(ロック画面の下の SET_TEXT 拒否・アプリが落ちた後の読み返しの失敗)
            let front = noInputFocusFront(after: error)
            // **木の前面を帳簿より先に使う**: 帳簿(currentPackage)は端末ごとの控えのファイルから別のプロセスの値が戻りうる
            // (同じ端末で前に別のアプリを launch したプロセス)。帳簿を先にすると、このプロセスの木が e2e.android のときに
            // 「the app of the last tree」として e2ey.flutter を名指し「落ちたか離れた」と誤って言った(Pixel 3a・MCP)。
            // このプロセスの launch / activate / openURL は木の控えを消すので、その後は帳簿(撃った相手)が使われる
            let lastTree = noFocusTreePackage
            throw Self.typeNoFocusAdvice(after: error, hadRef: ref != nil, front: front, lastTreePackage: lastTree,
                                         keyboardShown: ref == nil && noInputFocusKeyboardShown(after: error),
                                         fieldTypedSinceLastTap: typedSinceLastTap)
                ?? Self.noFocusFrontAdvice(after: error, front: front, lastTreePackage: lastTree) ?? error
        }
        do {
            try await sendEnter()
        } catch let error as DriverError {
            throw Self.enterAfterTypedBody(error)
        }
    }

    /// 値を読ませない数値の欄(ブラウザのページ)への入力は、受理された事実だけで成功にする
    private func acceptingUnreadNumber(_ type: () async throws -> String?) async throws -> String? {
        do { return try await type() } catch {
            guard let note = acceptedButUnreadNote(error) else { throw error }
            return note
        }
    }

    /// 打てた後にだけ足す(読まれなかった注記は次の操作の頭 = beginAction で消える)
    private func noteInnerNewline(_ body: String) {
        guard body.contains("\n") else { return }
        pendingTypeNote = [pendingTypeNote, Self.innerNewlineNote(bridgeNote: pendingTypeNote)].compactMap { $0 }.joined(separator: " / ")
    }

    /// 末尾の改行1つだけを分離する(text 全体が "\n" のときは分離しない=本文なしの pressEnter 相当に
    /// 潰さない)。戻り値: (本文, 末尾に改行があったか)
    static func splitTrailingNewline(_ text: String) -> (String, Bool) {
        guard text != "\n", text.hasSuffix("\n") else { return (text, false) }
        return (String(text.dropLast()), true)
    }

    /// Enter キーを押す(フォーカス中の入力欄への IME アクション相当)。ブリッジの /pressEnter
    /// (ACTION_IME_ENTER)を優先する: ソフトキーボード表示中の View/XML EditText では keyevent 66
    /// が IME に吸われ OnEditorActionListener に届かない(Compose は独自のキーイベント処理経路の
    /// ため keyevent でも発火する。実機実測で確認済み)。404(旧ブリッジ未実装)/409(フォーカス無し
    /// 等)/501(API 30未満)は下のキーイベント経路へフォールバックする。bridgeConnectionRefused
    /// 等それ以外のエラーは握り潰さずそのまま投げる。
    /// ブリッジが「入力フォーカスが無い」と言うときの目印(InputInjector と同期。
    /// **文言ではなくこの接頭辞で判定する** —— 文言は英語化で変わる)
    static let noInputFocusMarker = "no-input-focus"
    /// 注入器の no-input-focus の文に付く MCP 向けの対処(InputInjector.java の lastState と同期。変わると落とせず残るだけ)
    static let bridgeRefAdvice = " (tap the field by ref first)"

    /// ブリッジの pressEnter が失敗したあとの分岐(純関数 = 単体テストで固定する)。
    /// nil = キーイベントへフォールバックしてよい / 非 nil = このエラーで止める。
    ///
    /// **「フォーカスが無い」だけはフォールバックしない**(実測)。
    /// 409 は2種類あり、「IME アクションが失敗」はキーイベントで救えるが、
    /// 「そもそも入力フォーカスが無い」は**誰も受け取らない**ので、生の Enter を
    /// 撃って成功を返すと沈黙した誤りになる(入力欄のタップに失敗したまま
    /// 検索が実行されず、原因から遠いところで落ちていた)。
    /// 目印はブリッジ側の `no-input-focus:` 接頭辞(InputInjector。文言は英語化で変わるので
    /// 接頭辞で判定する)
    static func pressEnterAbort(after error: DriverError) -> DriverError? {
        guard case .badResponse(let status, let body) = error,
              status == 404 || status == 409 || status == 501 else { return error }
        if body.contains(multiLineNotInTreeMarker) {
            return DriverError.badResponse(status: status,
                body: "\(multiLineNotInTreeMarker): pressEnter did nothing: the focused field makes a new line on Enter but the keyboard squeezed it out of"
                    + " the accessibility tree, and a key event Enter sent to such a field can move focus elsewhere instead of"
                    + " adding the line. To add lines, close the keyboard (hideKeyboard / ft_hide_keyboard) and ft_type the whole value into the"
                    + " field by selector, with the newline inside the text (a newline at its end is pressed as Enter)")
        }
        guard body.contains(noInputFocusMarker) else { return nil }
        return DriverError.badResponse(status: status,
            body: "pressEnter did nothing: no field has input focus (the bridge found no focused input field to send Enter to)."
                + " Tap the field by ref first (ft_type with ref does this for you). If the field is not in the tree"
                + " (the keyboard can push it off the screen) that tap is not possible: the text may already be in the"
                + " field, so read it with ft_snapshot after ft_hide_keyboard instead of typing it again")
    }

    /// ブリッジが「焦点の欄は Enter が改行になるが木に無い」と言うときの目印(InputInjector.pressImeEnter と同期)。止める側:
    /// 木から落ちた View の複数行の欄へのキーイベントは改行を入れず焦点を別の部品へ移した(実機 Pixel 4a / 3a)
    static let multiLineNotInTreeMarker = DriverError.multiLineNotInTreeMarker
    /// ブリッジが「焦点の欄は木に無いが入力接続は生きている」と言うときの目印(InputInjector.pressImeEnter と同期。文言でなく接頭辞で見る)
    static let fieldNotInTreeMarker = "field-not-in-tree"
    /// その回にキーイベントで Enter を送った事実(木に欄が無いので値も改行の有無も読み返せない = 言っておく)
    static let enterSentToFieldNotInTreeNote = "Enter was sent as a key event: the focused field is not in the accessibility tree"
        + " (a field squeezed by the keyboard can drop out of it); the field is not one where Enter makes a new line, but whether the key event ran its action (submit / next) was not checked"

    public func pressEnter() async throws {
        beginAction()
        try await sendEnter()
    }

    /// Enter を送る本体。type の末尾の改行からも呼ぶので、注記は消さずに追記する(type の注記に続ける)
    private func sendEnter() async throws {
        var fieldNotInTree = false
        do {
            let note: String? = try await withBridge {
                try await $0.pressEnter()
                return $0.lastActionNote
            }
            if let note { pendingTypeNote = [pendingTypeNote, note].compactMap { $0 }.joined(separator: " / ") }
            return
        } catch let error as DriverError {
            if let abort = Self.pressEnterAbort(after: error) { throw abort }
            if case .badResponse(_, let body) = error, body.contains(Self.fieldNotInTreeMarker) { fieldNotInTree = true }
        }
        // gRPC の名前付きキーは使わない(理由は home())。"Enter" は GoHome/AppSwitch と同じ
        // sendKey なので同型の無音 no-op になる — ここは成功が返ると adb へ落ちない救済経路で、
        // 失敗の型が沈黙(誤った成功)なので単独では再現していないが塞ぐ
        try await sendKeyevent("66", what: "sending the Enter key")
        // keyevent は遷移完了を待たないため、直後の snapshot 用の整定待ち(home() と同様)。
        // ブリッジ経路はサーバ側 settle() 込みで応答するため不要
        await settleViaBridge()
        // 送れた後にだけ足す(type の末尾の改行から来た回は type の注記に続ける)
        if fieldNotInTree {
            pendingTypeNote = [pendingTypeNote, Self.enterSentToFieldNotInTreeNote].compactMap { $0 }.joined(separator: " / ")
        }
    }
}
