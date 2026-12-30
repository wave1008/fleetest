// BridgeRouter+TextInput.swift
// 文字入力(/type)・消去(/clear)の読み返しつき実装(BridgeRouter のテキスト入力ハンドラ)。

import Foundation
import UIKit
import XCTest

extension BridgeRouter {

    /// **`typeText` が返ったことを完了の根拠にしない**(handleClear と同じ規律。2026-08-01)。
    /// 打鍵はキーボード(別プロセス)経由で**非同期に**アプリへ届くため、200 を返した時点では
    /// アプリの状態に入っていない。高負荷ではさらに取りこぼしも起きる。
    ///
    /// **実害**(フル E2E・2026-08-01): `type "#field_single" "persist99"` の直後の送信タップが
    /// **空の値で処理された**(失敗時の画面は `single=persist99` / `len=9` なのに `submitted=`)。
    /// タッチは直接アプリへ届くのに文字はキーボード経由で遅れるので、順序が入れ替わる。
    /// つまり「入っていない」ではなく「まだ入っていない」を 200 で隠していた。
    ///
    /// 対策は読み返し: 期待値(入力前の値 + 送る本文)になるまで待ち、
    ///   - 期待値の**前方一致で止まった**(= 打鍵の取りこぼし)→ 足りないぶんだけ追送
    ///   - 期待値を**含んで長い**(= 追送が二重に入った)→ 余分を delete で削る
    ///   - どちらでもない(自動修正・書式付け・マスク欄の `•••`)→ **検証を諦めて受理**
    ///     (嘘の成功は潰したいが、加工された入力を失敗にはしない)
    /// 上限は周回数ではなく deadline と進捗なし回数(handleClear と同じ設計)。
    ///
    /// **「値が変わらなくなる」まで待ってから追送する**のが肝。まだ届いていないだけの欄へ
    /// 追送すると同じ文字を2回入れる(Android の `InputInjector` で実害。
    /// DS-4.5「Android のテキスト注入の規律」)。
    ///
    /// 検証できない経路(ref なし・テキスト欄でない対象・secure 欄・文中の改行。改行は値のある複数行の欄へ打ち足した回だけ打った後に位置を見る)は
    /// `app.typeText` を1回だけ送る——ただし**この分岐だけ**焦点の有無を確かめてから送る
    /// (`requireKeyboardFocus`。焦点が無いまま撃つとランナーごと落ちるので、
    /// ここでだけライブクエリを払って先に 422 で失敗させる)。
    ///
    /// **読み返しはスナップショットで行い、ライブクエリ(`descendants` + `hasKeyboardFocus`)は
    /// 検証つきの主経路(isTextInput な ref)には使わない**。ライブクエリは1回 0.5s 級で、
    /// happy path が倍以上遅くなる(実測: /type の p50 が 842ms → 2,166ms)。
    /// **打鍵も `app.typeText` のまま**にする —— 要素に対する
    /// `typeText` はイベント合成の失敗が XCTest の失敗になり**ランナーごと落ちる**
    /// (実測1件: 高負荷で `Type '...' into "field_single" TextView` の Synthesize event を
    /// 最後にランナーが死んだ)。
    /// 打鍵の直前のタップは XCTest の待ちを飛ばす(/tap と同じ)。直後の typeText の前の待ちと連続して二重になり、
    /// 知らせを返さないアプリでは /type 1回に上限 6s × 4(タップの前後・打鍵の前後)= 24s かかって、ホストの
    /// 操作の上限 20s(BridgeClient.Timeout.interaction)を超えた —— 応答は失敗なのに文字は打たれていた(実測・Apple マップ)
    static func tapBeforeTyping(_ point: XCUICoordinate) {
        QuiescenceWait.around(skip: false, skipByDefault: true) {
            ResponseMeasurement.noteInjection()
            point.tap()
        }
    }

    func handleType(_ body: Data) throws -> BridgeHTTPServer.Response {
        _ = QuiescenceWait.takeCapNote()  // 前の操作の数え残しを捨てる(応答の注記はこの操作の分だけ)
        // **待ちの上限を縮めて打つ**(QuiescenceWait の冒頭)。上限まで待った回は注記に残す(読み手が遅さの理由を読める)
        typeLeftLeftover = false
        let note = try inputQuiescence(skipPostEvent: true) { try typeAndReadBack(body) }
        return .json(OKResponse(note: [note, QuiescenceWait.takeCapNote()].compactMap { $0 }.joined(separator: "; ")
            .nilIfEmpty, leftoverNotCleared: typeLeftLeftover ? true : nil))
    }

    /// `/type` の本体(戻り値は読み返しの注記)。待ちの上限は `handleType` が掛ける
    private func typeAndReadBack(_ body: Data) throws -> String? {
        let req = try decode(TypeRequest.self, body)
        let app = try requireForegroundAppForInput()
        // 打つ前のタップは ref の枠を撃つ。画面が切り替わった後に古い枠を撃つと、そこに居る別の物を押す
        var fresh: Captured?
        if let ref = req.ref {
            try requireExpectedRef(ref, expect: req.expect)
            fresh = try requireRefStillOnScreen(app, ref: ref)
        }
        // `clearFirst`(TypeRequest の doc): 欄を押さずに打て、空と読めるときだけ引き受ける。それ以外は撃たずに断る
        // (`/clear` の焦点の確かめ・反映の待ち・消去の後の撮り直しを、ここに2つ目として持たない。ホストが画面の読み直しからやり直す)。
        // **delete は先に送らない**(空の行を delete で消すアプリがある。リマインダーの題名で 3/3)
        if req.clearFirst == true {
            guard TypeReadback.canCheckLeftoverAfterTyping(req.text) else { throw Self.clearFirstRefused }
            if let ref = req.ref {
                guard let tree = fresh, let field = refElements[ref], TypeReadback.normalizedValue(of: field).isEmpty,
                      TypeReadback.readsEmpty(field, in: tree.elements),
                      alreadyFocusedInput(app, ref) != nil else { throw Self.clearFirstRefused }
            }
        }
        let focusBefore = focusBeforeTappingNonInput(app, ref: req.ref)
        var tapped: CGPoint?
        var cursorSentToEnd = false
        if let ref = req.ref, alreadyFocusedInput(app, ref) == nil {
            // キーボードの出現は直後の typeText の前の待ち(上限つき。飛ばす経路では下の awaitFocusOnTappedField)が待つ(keyboards クエリは
            // キーボードが別プロセス扱いのため常にタイムアウトし逆効果だった。2026-07-12実測)
            let point = try focusTapPointOffKeyboard(ref: ref, centre: try resolvePoint(ref: ref, x: nil, y: nil), fresh: fresh)
            // 待ちを飛ばす経路(DR-344)で入力欄を叩くときだけ、叩く前の焦点を控えて叩いた欄に焦点が乗るまで見る
            let landing = QuiescenceWait.skipping && refElements[ref].map(TypeReadback.isTextInput) == true
            // キーボードが出ているのに木のどの欄も焦点を持たない = 焦点の欄が画面の外。そのときも控える(叩いても移らないと
            // 前の欄へ打つ。木に居ないので `anotherInputHadFocus` では気づけない)
            let focusOffTree = fresh?.keyboardFrame != nil && !refElements.values.contains { $0.focused == true }
            let markBefore = landing || focusOffTree ? Self.focusMark(app) : nil
            Self.tapBeforeTyping(coordinate(app, point))
            tapped = point
            if landing { awaitFocusOnTappedField(app, ref: ref, tapped: point, before: markBefore) }
            try requireFocusLeftPreviousField(app, ref: ref, before: markBefore, tapped: point)
            cursorSentToEnd = moveCursorToEndAfterRefocus(app, ref: ref)
        }
        // 末尾の改行1つは本文と分けて送る(改行は Return キー相当で、値には残らない=検証対象外)。
        // 本文を入れ切ってから発火するので「空のまま送信された」も同時に塞げる
        let (main, hasTrailingNewline) = Self.splitTrailingNewline(req.text)
        // 入力前の値は**直近スナップショットの値をそのまま使う**(ホストは /type の直前に必ず
        // snapshot を撮っている)。ここで撮り直すと happy path に取得1回ぶん乗る
        //
        // **secure 欄(`isMaskedInput`)もここへ落とす**: 中身は伏せ字(`•`)でしか読めないため、
        // 下の読み返しループに入れると `expected` に `•` が混ざり、それを本物の1文字として
        // resend して欄へ literal な bullet を打ち込む(実害。TypeReadback.isMaskedInput
        // の doc 参照)。検証を諦めて1回だけ送る側にとどめる
        if !main.contains("\n"),
           let target = req.ref.flatMap({ refElements[$0] }),
           TypeReadback.isTextInput(target), !TypeReadback.isMaskedInput(target) {
            let note = try performTypeReadback(app, target: target, main: main, elementsBeforeTyping: Array(refElements.values),
                                               replacesContent: req.clearFirst == true, nodeLink: req.ref.flatMap { refNodeLinks[$0] },
                                               cursorSentToEnd: cursorSentToEnd, tapped: tapped != nil)
            // 本文を入れ切ってから発火する(app 全体へ送るのは従来どおり。要素への typeText は
            // ランナーごと落ちうる)。前の中身を消せずに残した回は送らない(焦点が離れた・欄が動いた後の Return は、別の欄か残った値を送信する。
            // ホストが `OKResponse.leftoverNotCleared` で失敗にする)
            if hasTrailingNewline, !typeLeftLeftover { return try sendReturn(app, after: note) }
            return note
        }
        // **この分岐だけ焦点の有無を確かめる**(ライブクエリ = 上のコメントで避けている
        // コストそのものだが、検証つきの主経路には持ち込まない・この分岐だけで払う)。
        // 焦点が無いまま `app.typeText` を撃つと XCTest が
        // "Neither element nor any descendant has keyboard focus" で失敗し、
        // テストが Tear Down して**ランナーごと落ちる**(ref が入力欄でない・
        // ref 無しで未フォーカスのどちらも踏む)。in-app は同じ状況で 409 を返せるので、
        // ここは 422 で先に失敗させて揃える(409 は requireApp() 専用という不変条件)
        let focusAfter = try Self.requireKeyboardFocus(app)
        // 伏せ字の欄は控えを持つが「入力欄でない ref」の断りは当たらない(下の待ち付きの門が受け持つ)
        let maskedRef = req.ref.flatMap { refElements[$0] }.map { TypeReadback.isMaskedInput($0) } ?? false
        if !maskedRef { try Self.requireFocusMoved(from: focusBefore, to: focusAfter, tapped: tapped, action: "type") }
        try awaitFocusMovedForMaskedType(app, ref: req.ref, before: focusBefore, after: focusAfter, tapped: tapped)
        // **焦点中の要素を読み返しに乗せる(改行の有無に関わらない)**。「改行が無ければ後続の読みで収束する」は誤り ——
        // 打鍵は遅れて届くだけでなく**失われる**: RN の検索欄で `tap` → `type("banana")` を 240 回撃つと 23 回欠けたまま
        // 200 を返し、返ってから 1.5 秒たっても欠けたままだった(2026-10-22・M1Ultra)。XCUITest はホストも読み返さない
        // (`verifiesTypedText`)ので、ここで確かめないと誤った緑になる。改行は本文の読み返しが通った後に送る
        // (E2E-RN 実測: `type("pqr\n")` が "pq" で確定 = 届く前に Return が先着する)。
        // 対象は焦点(`focusAfter`)を直近の snapshot と identifier/frame で突き合わせて特定する
        // (`matchFocusedElement`)。ref 経路が使う `refElements` の表はこの経路(ref なし)には無いので
        // ここで一度だけ突き合わせる(撮り直し1回 = 30〜120ms)。曖昧・非入力欄・secure 欄・文中に改行が残る形は
        // 検証不能として従来どおり一発撃ちへ落ちる
        if !main.contains("\n"),
           let captured = try? captureOnce(app),
           let target = Self.matchFocusedElement(focusAfter, in: captured.elements),
           TypeReadback.isTextInput(target), !TypeReadback.isMaskedInput(target) {
            if req.clearFirst == true, !TypeReadback.readsEmpty(target, in: captured.elements) { throw Self.clearFirstRefused }
            // 基準はタップの後の木(撃つ前の木だと、タップで変わった焦点の表示を「アプリの反応」と読む)
            let note = try performTypeReadback(app, target: target, main: main, elementsBeforeTyping: captured.elements,
                                               replacesContent: req.clearFirst == true, nodeLink: captured.nodeLinks[target.ref],
                                               cursorSentToEnd: cursorSentToEnd, tapped: tapped != nil)
            if hasTrailingNewline, !typeLeftLeftover { return try sendReturn(app, after: note) }
            return note
        }
        // 伏せ字の欄は読み返さずに撃つので、打鍵がどこへ行ったかを後から分けられない。打鍵の前後の欄の文字数と焦点の識別だけ注記に残す
        // (値そのものは出さない = 伏せ字)。この欄に限る(通常の欄は読み返しが担う・取得1回ぶんを払わない)
        let secureProbe = maskedRef || focusAfter.type == .secureTextField
        let valueBefore = secureProbe ? (req.ref.flatMap { refElements[$0] }.map { TypeReadback.normalizedValue(of: $0).count }) : nil
        if req.clearFirst == true { throw Self.clearFirstRefused }
        refusedClear = nil
        ResponseMeasurement.noteInjection()
        try Self.requireSent("the text") { app.typeText(req.text) }
        if secureProbe {
            let probe = secureTypeProbeNote(app, ref: req.ref.flatMap { refElements[$0] }, valueBefore: valueBefore,
                                            typed: main.count, focus: focusAfter)
            return main.contains("\n") ? probe + "; " + Self.multilineUnverifiedNote : probe
        }
        // 値のある複数行の欄へ打ち足した回だけは位置を見る(末尾へ送るキーが届かないと途中の行へ入る)。揃ったら「確かめていない」とは言わない
        if cursorSentToEnd, main.contains("\n"), let field = req.ref.flatMap({ refElements[$0] }), !TypeReadback.isMaskedInput(field) {
            let prior = TypeReadback.normalizedValue(of: field)
            let actual = try awaitCommit(app, target: field, expected: prior + req.text, typed: req.text, before: [],
                                         deadline: Date().addingTimeInterval(Self.typeBudgetSeconds))?.value
            if actual == prior + req.text { return nil }
            // この経路は打ち直す `plan` を通らないので、先頭へ入った形も断る
            if let actual, TypeReadback.landedBeforeEnd(prior: prior, typed: req.text, actual: actual,
                                                        headIsRetyped: false) { throw Self.landedMidway }
        }
        // **文中の改行で読み返しを飛ばした事実は言う**(黙ると「全部入った」に読める = 誤った緑)。
        // 改行ごとに区切って読み返す形にしない: Return ごとの待ち・焦点の読み直しが /type の時間切れ(20s)を超え、
        // 複数行の欄・焦点が移るフォームで誤った赤と遅さを生む。確かめたい書き手は改行を pressEnter() で分ける
        return main.contains("\n") ? Self.multilineUnverifiedNote : nil
    }

    /// 打鍵の間に XCTest が失敗を言ったら成功を返さない。途中まで入ったかは言えないので、届いていないとは申告しない(`reason` を付けない)
    static func requireSent(_ what: String, _ send: () -> Void) throws {
        if let failure = UnrecordedIssues.during(send) { throw notSent(what, failure) }
    }

    /// 本文を入れ切った後の Enter。戻り値 = 応答の注記。欄から欄へ移りながら入れた後に、アプリがどこからも焦点を外した回だけは失敗にせず
    /// 注記で言う(in-app の `/type` の `returnSkippedNote` と合否を揃える)。焦点を聞くのは XCTest が失敗を言った後だけ
    private func sendReturn(_ app: XCUIApplication, after note: String?) throws -> String? {
        ResponseMeasurement.noteInjection()
        do {
            try Self.requireSent("Enter") { app.typeText("\n") }
            return note
        } catch {
            // 前面かは焦点を聞いた後に見る(聞く間に落ちた回も「焦点が無い」と読める)
            guard let note, note.contains(TypeReadback.carriedOnNote), app.state == .runningForeground,
                  TypeReadback.excusesUnsentReturn(note: note, focusIsAbsent: Self.focusIsAbsent(app),
                                                   appIsInFront: app.state == .runningForeground) else { throw error }
            return note + "; nothing had keyboard focus after the last character, and XCTest could not type the Return key"
        }
    }

    private static func notSent(_ what: String, _ failure: String) -> BridgeError {
        BridgeError(422, "XCTest could not type \(what): \(failure). The field may have lost keyboard focus or left the screen"
            + " when the keyboard came up — read the field before typing again")
    }

    /// `clearFirst` を引き受けられない断り。**何も送っていない**(ホストが読み直しからやり直す)
    private static let clearFirstRefused = BridgeError(
        422, "the field cannot be replaced in one request (nothing was sent)", reason: BridgeAPI.clearFirstRefusedReason)

    /// 伏せ字の欄への type の測定の注記。打鍵の前の文字数(欄の木の値)・打鍵の後の同じ欄の文字数・焦点の識別。
    /// 取れない値は「unread」と書く。判定には使わない
    private func secureTypeProbeNote(_ app: XCUIApplication, ref target: ElementInfo?, valueBefore: Int?,
                                            typed: Int, focus: FocusMark) -> String {
        let afterElements = (try? captureOnce(app))?.elements
        let focusFrame = FTRect(x: focus.frame.origin.x, y: focus.frame.origin.y, width: focus.frame.width, height: focus.frame.height)
        let matched = afterElements.flatMap { elements in
            FocusedElementMatch.index(identifier: focus.identifier, frame: focusFrame, in: elements).map { elements[$0] }
        }
        let fieldAfter = target.flatMap { t in afterElements.flatMap { TypeReadback.value(of: t, in: $0) } }?.count
        let focusAfter = matched.map { "\($0.type) value length \(TypeReadback.normalizedValue(of: $0).count)" } ?? "unread"
        func n(_ v: Int?) -> String { v.map(String.init) ?? "unread" }
        return "secure field type: typed \(typed) character(s); the target field held \(n(valueBefore)) before and \(n(fieldAfter))"
            + " after; the focused element was \(focus.identifier.isEmpty ? "(no id)" : "#" + focus.identifier) \(focus.type.rawValue)"
            + " at (\(Int(focus.frame.minX)),\(Int(focus.frame.minY)) \(Int(focus.frame.width))x\(Int(focus.frame.height)));"
            + " the focused element after typing: \(focusAfter)"
            + TypeReadback.secureTypeUncheckedSuffix(fieldAfter: fieldAfter, focusRead: matched != nil)
    }

    /// 打ち足しが前の値の途中の行へ入った。消して打ち直さない(改行を送信に使う欄では、打ち直しの改行で送ってしまう)
    private static let landedMidway = BridgeError(
        422, "the text went in before the end of the field's existing content instead of after it."
            + " It was already typed: clear the field before typing again, or type the whole text at once")

    /// 文中に改行を含む /type を読み返さずに送ったときの注記(ホストは driverFallback へ載せる)
    static let multilineUnverifiedNote = "the text contains a newline in the middle, so it was typed in one go and not"
        + " read back — whether every line landed was not checked (split it with pressEnter() to have each line verified)"

    /// `/type` の読み返しループ本体。ref 経路(`refElements` から引いた対象)・焦点経由
    /// (`matchFocusedElement` で特定した対象)の両方から呼ぶ共有実装。呼び手は `target` が
    /// `TypeReadback.isTextInput` かつ `!isMaskedInput` であることを確認してから呼ぶこと
    /// (secure 欄を読み返しに乗せると伏せ字を literal 文字として撃ち込む。TypeReadback.isMaskedInput の doc)。
    /// 戻り値は driverFallback へ運ぶ注記(打ち直しが起きたときだけ non-nil)。
    /// `elementsBeforeTyping` は全文が欠けたときの判定にだけ使う。
    /// `replacesContent` = 空と読めた欄の置き換え(`TypeRequest.clearFirst`)。読み返しに前の中身が見えたら(`TypeReadback.holdsLeftover`)、
    /// 読めた値を消す本数の delete と全文で1回だけ打ち直す。`nodeLink` = 対象の節(余りが見えた回だけ、描画の出どころを聞く)
    /// 末尾の改行は呼び手が本体の読み返し成立後に別送する(呼び手側のコメント参照)
    private func performTypeReadback(_ app: XCUIApplication, target initialTarget: ElementInfo, main: String,
                                     elementsBeforeTyping initialElements: [ElementInfo],
                                     replacesContent: Bool, nodeLink: NodeLink?, cursorSentToEnd: Bool,
                                     tapped: Bool) throws -> String? {
        var target = initialTarget
        var elementsBeforeTyping = initialElements
        var relocatedByFocus = false
        var movedAndUnread = false
        var unreadable = false
        var notResentAfterRefusedClear = false
        let refusedBeforeTyping = refusedClear.flatMap { refused -> String? in
            guard refused.bundleID == sessionBundleID else { return nil }
            if let cleared = refused.field, let typed = initialTarget.identifier, !cleared.isEmpty, !typed.isEmpty, cleared != typed { return nil }
            return refused.value
        }
        refusedClear = nil
        let expected = TypeReadback.normalizedValue(of: target) + main
        var pending = main
        var previous: String?
        var stagnantRounds = 0
        var rounds = 0
        var retypes = 0
        var beforeRetype: String?
        var retypeAbandoned = false
        var consumedByApp = false
        var carriedOn = false
        var whitespaceAltered = false
        var targetLeftTree = false
        var valueCutAtLimit = false
        var clearedLeftover = false
        var beforeClearingLeftover: String?
        var leftoverKeptAsFormatting = false
        var leftoverNotCleared = false
        var whitespaceReadable: Bool?
        // 直前の追送を撃った時点の値。追送の後も同じ値なら、それ以上撃っても重複するだけ(ホストの verifyTypedText と同じ規律)
        var valueAtLastResend: String?
        // 直前の打鍵で XCTest が言った失敗。値を読めた回は値で決め、読めない回だけ赤にする
        var sendFailure: String?
        // 打ち直しの delete は末尾から消す前提。複数行の欄はカーソルが先頭寄りに残ることがある(TypeReadback.plan の位置違い)ので、先に末尾へ送る
        var moveToEndBeforeTyping = false
        var deadline = Date().addingTimeInterval(Self.typeBudgetSeconds)
        loop: while true {
            if !pending.isEmpty {  // 空 = 打ち直しの結果を読み直すだけの周回(TypeReadback.retypeEnd)
                ResponseMeasurement.noteInjection()
                if moveToEndBeforeTyping {
                    Self.sendCursorToDocumentEnd(app)
                    moveToEndBeforeTyping = false
                }
                sendFailure = UnrecordedIssues.during { app.typeText(pending) }
            }
            rounds += 1
            // 読めない・曖昧 = 検証不能なので受理する(TypeReadback.value 参照)
            guard let (actual, carried) = try awaitCommit(app, target: target, expected: expected, typed: main,
                                                          before: elementsBeforeTyping, deadline: deadline) else {
                if let sendFailure { throw Self.notSent("the text", sendFailure) }
                let after = try captureOnce(app).elements
                targetLeftTree = TypeReadback.leftTheTree(target, in: after)
                if targetLeftTree, let other = TypeReadback.priorFocusedInputThatReceived(
                    target, typed: main, before: elementsBeforeTyping, after: after) {
                    let name = other.identifier.map { "#\($0)" } ?? other.label.map { "\"\($0)\"" } ?? other.type
                    throw BridgeError(422, "the text did not go into the target (it is no longer in the screen tree) —"
                        + " the field that had keyboard focus before typing (\(name)) gained it instead."
                        + " It was already sent: do not type it again without clearing that field")
                }
                // id の無い欄は枠で引くので、キーボードの出現で動くと引けない。焦点の欄で1回だけ引き直す(ライブクエリはこの回だけ)。
                // 引き直した後は読むだけで打たない(下の relocatedByFocus。次の画面の似た欄と見分け切れない)
                if !targetLeftTree, !relocatedByFocus, !after.contains(where: { TypeReadback.sameField(target, $0) }) {
                    relocatedByFocus = true
                    if let focus = Self.focusMark(app), let moved = Self.matchFocusedElement(focus, in: after),
                       TypeReadback.isMovedField(target, moved, before: elementsBeforeTyping) {
                        // 動く前の欄を別の欄と数えない
                        elementsBeforeTyping.removeAll { TypeReadback.isTargetField($0, target: initialTarget) }
                        target = moved
                        pending = ""
                        continue loop
                    }
                }
                movedAndUnread = relocatedByFocus && !targetLeftTree
                unreadable = true
                break
            }
            // 目標は撃つ前の値 + 本文が既定で、ヒントが value に載る欄では本文だけへ採り直す
            // (規則はホストと共有 = TypeReadback.readbackTarget。採り直さないと `.retype` が
            // ヒント文字列ごと打ち込む)
            // 撃つ前から欄にあった値の範囲の欠落は打鍵の落ちではない(選択範囲の置き換え。TypeReadback.plan)
            // 木の value が XCTest の上限で切れた = 残りは読めない。追送すると二重に入るので、読めた先頭の一致で受理して注記する
            if TypeReadback.valueCutAtXCTestLimit(expected: expected, actual: actual) {
                valueCutAtLimit = true
                break loop
            }
            let priorCount = expected.count - main.count
            if cursorSentToEnd, retypes == 0,
               TypeReadback.landedBeforeEnd(prior: String(expected.prefix(priorCount)), typed: main, actual: actual, headIsRetyped: true) { throw Self.landedMidway }
            if tapped, retypes == 0, valueAtLastResend == nil,
               TypeReadback.landedInsideLine(prior: String(expected.prefix(priorCount)), typed: main, actual: actual) {
                throw BridgeError(422, TypeReadback.landedInsideLineMessage)
            }
            if tapped, retypes == 0, valueAtLastResend == nil,
               TypeReadback.replacedInsideLine(prior: String(expected.prefix(priorCount)), typed: main, actual: actual) {
                throw BridgeError(422, TypeReadback.replacedInsideLineMessage)
            }
            let readbackTarget = TypeReadback.readbackTarget(expected: expected, typedOnly: main, actual: actual,
                                                             protectedPrefixCount: priorCount)
            let plan = TypeReadback.plan(expected: readbackTarget, actual: actual,
                                         protectedPrefixCount: readbackTarget == expected ? priorCount : 0)
            // 空白だけの値が打つ前に読める欄なら、本文の前後に増えただけの空白はアプリが足したもの(出どころの照会はこの回だけ)
            func leavesLeftover(whitespaceWasReadable: Bool) -> Bool {
                TypeReadback.holdsLeftover(typed: main, actual: actual, placeholder: target.placeholder,
                                           whitespaceWasReadable: whitespaceWasReadable)
            }
            var leftover = replacesContent && plan != .done && leavesLeftover(whitespaceWasReadable: false)
            if leftover, !leavesLeftover(whitespaceWasReadable: true) {
                if whitespaceReadable == nil {
                    whitespaceReadable = TypeReadback.whitespaceOnlyValueIsReadable(axClass: initialTarget.axClass,
                                                                                    renderer: nodeLink.flatMap { renderer(of: $0) })
                }
                leftover = whitespaceReadable != true
            }
            if relocatedByFocus, leftover {
                leftoverNotCleared = true
                break loop
            }
            if relocatedByFocus, plan != .done, plan != .whitespaceAltered {
                movedAndUnread = true
                break loop
            }
            // 残りが続く欄へ移った回は追送しない(1文字ごとに焦点が進む確認コード。追送は打ち終えた欄を壊す)
            if case .resend = plan, valueAtLastResend == nil, retypes == 0, let carried {
                if case .partly(let last) = carried { throw BridgeError(422, TypeReadback.carriedPartlyMessage(last)) }
                carriedOn = true
                break loop
            }
            switch plan {
            // 前の中身を消す1回は `retypes` に数えない: 値は必ず変わるので、続く欠け・加工(`   ABC` → `ABC`)は通常の規則で読む
            case _ where leftover && !clearedLeftover:
                // 全文が入ると次の欄へ焦点を移すアプリでは、delete と打ち直しが次の欄へ入る(ライブクエリはこの回だけ)
                guard let focus = Self.focusMark(app),
                      let focused = Self.matchFocusedElement(focus, in: try captureOnce(app).elements),
                      TypeReadback.sameField(target, focused) else {
                    leftoverNotCleared = true
                    break loop
                }
                pending = String(repeating: XCUIKeyboardKey.delete.rawValue, count: TypeReadback.deletesToEmpty(actual)) + main
                moveToEndBeforeTyping = target.type == "textView" || !actual.hasSuffix(main)
                beforeClearingLeftover = actual
                clearedLeftover = true
                // 長い本文では最初の打鍵だけで予算を使い切る。打ち直しの打鍵のぶんを足して測り直す
                deadline = Date().addingTimeInterval(Self.typeBudgetSeconds
                    + Double(TypeReadback.deletesToEmpty(actual) + main.count) * Self.leftoverSecondsPerCharacter)
            case _ where leftover:
                // 消しても同じ値へ戻る = アプリが空白などを足す欄
                switch TypeReadback.retypeEnd(actual: actual, previous: previous, beforeRetype: beforeClearingLeftover) {
                case .accept:
                    leftoverKeptAsFormatting = true
                    break loop
                case .readAgain:
                    pending = ""
                case .fail:
                    throw BridgeError(422, "the field still holds other content besides the typed text after it was cleared and the text"
                        + " was typed again (\(actual.count) character(s) against the expected \(expected.count)); not typed again")
                }
            case .unverifiable where TypeReadback.retypeBrokeField(retypes: retypes, expected: readbackTarget, actual: actual),
                 .retype where retypes >= TypeReadback.maxRetypes:
                switch TypeReadback.retypeEnd(actual: actual, previous: previous, beforeRetype: beforeRetype) {
                case .accept:
                    retypeAbandoned = true
                    break loop
                case .readAgain:
                    pending = ""
                case .fail:
                    throw BridgeError(422, "the field does not hold the typed text after retyping"
                        + " (\(actual.count) character(s) against the expected \(expected.count)); not retyped again")
                }
            case .done, .unverifiable:
                break loop
            case .whitespaceAltered:
                whitespaceAltered = true
                break loop
            case .resend where valueAtLastResend == actual:
                // **追送しても値が動かなければ2回目は撃たない**(撃つたびにアプリへ同じ入力が届きうる)
                throw BridgeError(422, "the field did not change after re-sending the missing text"
                    + " (\(rounds) round(s) of keystrokes left \(actual.count) character(s)"
                    + " against the expected \(expected.count)). The missing text was sent twice in all and was not sent again;"
                    + " if the app keeps it somewhere else (e.g. in another field), it is there twice")
            case .resend(let missing):
                // **全文が欠けた**(欄が打つ前の値のまま)ときは、欄の外の画面がアプリの反応で変わったかを見る。
                // 変わっていれば届いて消費された(TypeReadback.screenChangedOutsideField)= 追送しない
                // **別の入力欄が変わったなら、打鍵はそちらへ入った**(消費ではない。TypeReadback.otherInputThatChanged)。
                // 追送すると同じ文字がその欄へもう一度入るので撃たずに断る
                if valueAtLastResend == nil, missing == main {
                    let after = try captureOnce(app).elements
                    if let other = TypeReadback.otherInputThatChanged(target, before: elementsBeforeTyping, after: after) {
                        let name = other.identifier.map { "#\($0)" } ?? other.label.map { "\"\($0)\"" } ?? other.type
                        throw BridgeError(422, "the text did not go into the field — another input field (\(name))"
                            + " changed instead, so the tap meant to focus the field most likely landed on that one;"
                            + " not re-sent so that field does not receive it twice")
                    }
                    if TypeReadback.screenChangedOutsideField(target, before: elementsBeforeTyping, after: after) {
                        consumedByApp = true
                        break loop
                    }
                    // 別の欄へ入った回の断りより後 = 赤を注記に変えない
                    if refusedBeforeTyping == actual {
                        notResentAfterRefusedClear = true
                        break loop
                    }
                }
                valueAtLastResend = actual
                pending = missing
            case .deleteExcess(let count):
                pending = String(repeating: XCUIKeyboardKey.delete.rawValue, count: count)
            case .retype:
                // 中央の欠落 = 消してから全文を打ち直す(.deleteExcess と同じ機構。TypeReadback.Plan.retype)
                pending = String(repeating: XCUIKeyboardKey.delete.rawValue, count: TypeReadback.deletesToEmpty(actual)) + readbackTarget
                moveToEndBeforeTyping = target.type == "textView"
                retypes += 1
                beforeRetype = actual
            }
            stagnantRounds = (actual == previous) ? stagnantRounds + 1 : 0
            previous = actual
            if stagnantRounds >= Self.typeMaxStagnantRounds || Date() >= deadline {
                // 残った値そのものは出さない(パスワード欄も通る経路)。長さと周回数だけ出す。
                // **409 ではなく 422**(理由は handleClear のコメント)
                throw BridgeError(422, "the field did not end up holding the expected text"
                    + " (\(rounds) round(s) of keystrokes left \(actual.count) character(s)"
                    + " against the expected \(expected.count))")
            }
        }
        // 打ち直した事実は注記で返す(ホストは driverFallback へ載せる = 緑の run で何回起きたかを数える口)
        // 空と読めた欄の置き換えで読み返せなかった回は、前の中身が残っていないかも確かめていない
        let leftoverUnchecked = replacesContent ? "; " + TypeReadback.leftoverUncheckedNote : ""
        if targetLeftTree { return TypeReadback.targetLeftTreeNote + leftoverUnchecked }
        if movedAndUnread { return TypeReadback.targetMovedNote + leftoverUnchecked }
        if unreadable, replacesContent { return TypeReadback.leftoverUncheckedNote }
        if leftoverNotCleared {
            typeLeftLeftover = true
            return "the field holds more than the typed text (spaces or its placeholder text), and it had moved or lost keyboard focus,"
                + " so it was not cleared and typed again — check the field's value"
        }
        if notResentAfterRefusedClear {
            return "the field still shows the value it had when it could not be emptied, so whether the text went in was not confirmed; not re-sent"
        }
        if valueCutAtLimit {
            return "the accessibility tree cuts a field's value at \(TypeReadback.xctestValueUTF16Limit) UTF-16 units;"
                + " that much was read back and matched, the rest could not be read and was not re-sent"
                + " — check the whole value with the app's own display if it matters"
        }
        if carriedOn { return TypeReadback.carriedOnNote }
        if consumedByApp {
            return "when read back right after typing, the field did not show the typed text, while the screen outside it changed —"
                + " taken as the app consuming the input (e.g. submitting a complete code or starting a search); not re-sent."
                + " Check the field's value if it matters"
        }
        if whitespaceAltered {
            return (clearedLeftover ? "the field held other content, so it was cleared and the text was typed again; " : "")
                + "the field holds different whitespace than the typed text"
                + " (e.g. a space became a full-width space); accepted — check the value with textIs"
        }
        if leftoverKeptAsFormatting {
            return "the field held more than the typed text, and still did after it was cleared and the text was typed again;"
                + " accepted as content the app adds (formatting)"
        }
        if retypeAbandoned {
            return "retyped the whole text once, but the field still lost the same characters;"
                + " accepted as input the app transforms"
        }
        if retypes > 0 {
            return "retyped the whole text \(retypes) time(s) after a keystroke was dropped mid-string"
        }
        return clearedLeftover ? "the field read as empty before typing but held other content afterwards,"
            + " so it was cleared and the text was typed again" : nil
    }

    /// 焦点(`requireKeyboardFocus` が撮ったライブの値)を直近の snapshot の要素と突き合わせる。
    /// ref 経路は `refElements` の表から対象を引けるが、この経路(ref なし)は焦点そのものしか
    /// 手掛かりが無いのでここで一度だけ突き合わせる。規律は `TypeReadback.value(of:in:)` と同じ:
    /// identifier があればそれで、無ければ frame で、**候補が複数(曖昧)なら nil**
    /// (別の要素を誤って読み返しの対象にすると、検証にも取りこぼしにもならない別要素へ delete/resend
    /// を打ち込む)
    private static func matchFocusedElement(_ focus: FocusMark, in elements: [ElementInfo]) -> ElementInfo? {
        let frame = FTRect(x: focus.frame.origin.x, y: focus.frame.origin.y,
                           width: focus.frame.width, height: focus.frame.height)
        return FocusedElementMatch.index(identifier: focus.identifier, frame: frame, in: elements)
            .map { elements[$0] }
    }

    /// 入力の打ち切り時間(秒)と、値が変わらない周回の許容数。handleClear と同じ設計・同じ値
    /// (どちらも「1周まるごと打鍵が落ちる」ことがあるので 1 では早すぎる)
    private static let typeBudgetSeconds: TimeInterval = 8
    private static let typeMaxStagnantRounds = 4
    /// 前の中身を消して打ち直す1文字ぶんの秒数。実測 18〜28ms/字の約2倍(ホストの `typeSecondsPerCharacter` と同じ値)
    private static let leftoverSecondsPerCharacter: TimeInterval = 0.05
    /// 追送に踏み切る前に「値が動かないこと」を確認する時間。**実測の反映遅れより十分長く取る**
    /// (6シミュレータ並列 + Android スイート並走で、打鍵が値に載るまでの実測は 0.7s 以下)。
    /// 短くすると、まだ届いていないだけの欄へ追送して二重入力になる
    private static let typeStableSeconds: TimeInterval = 1.5
    /// 読み返しの間隔。1回ごとにツリー取得(数十〜数百 ms)が乗るので、これ以上細かくしない
    private static let typePollSeconds: TimeInterval = 0.05

    /// 期待値になるまで待ち、最後に読めた値を返す(nil = 検証不能。TypeReadback.value 参照)。
    /// 抜ける条件は3つ: **期待値に一致** / **値が typeStableSeconds のあいだ変わらない** / deadline。
    /// 「変わらなくなるまで待つ」のが肝 —— 打鍵はキーボード(別プロセス)経由で非同期に届くので、
    /// まだ届いていない欄へ追送すると二重入力になる。
    /// 一致していれば最初の1取得で返るので、happy path に待ちは乗らない。
    /// `carried` = 返す値と同じ木で、残りが続く欄へ移っていたか(全部移っていれば待たずに返る。`before` = 打つ前の木)
    private func awaitCommit(_ app: XCUIApplication, target: ElementInfo, expected: String, typed: String,
                             before: [ElementInfo], deadline: Date) throws -> (value: String, carried: TypeReadback.CarriedText?)? {
        var elements = try captureOnce(app).elements
        var lastValue = TypeReadback.value(of: target, in: elements)
        var lastChange = Date()
        while true {
            guard let value = lastValue else { return nil }
            if value == expected { return (value, nil) }
            let carried = TypeReadback.carriedIntoFollowingFields(target, expected: expected, typed: typed,
                                                                  before: before, after: elements)
            if case .whole? = carried { return (value, carried) }
            if Date() >= deadline { return (value, carried) }
            if Date().timeIntervalSince(lastChange) >= Self.typeStableSeconds { return (value, carried) }
            Thread.sleep(forTimeInterval: Self.typePollSeconds)
            elements = try captureOnce(app).elements
            let current = TypeReadback.value(of: target, in: elements)
            if current != lastValue {
                lastChange = Date()
                lastValue = current
            }
        }
    }

    /// 末尾の改行1つだけを本文から切り離す(text 全体が "\n" のときは分離しない)。
    /// InAppBridge / AndroidDriver の同名ヘルパと同じ規則 —— 「type の末尾改行 = pressEnter」が
    /// 3ブリッジ共通の契約
    private static func splitTrailingNewline(_ text: String) -> (main: String, hasTrailingNewline: Bool) {
        guard text != "\n", text.hasSuffix("\n") else { return (text, false) }
        return (String(text.dropLast()), true)
    }

    /// **/type の未検証な分岐(guard の else)だけが払うライブクエリ**(handleType 冒頭の
    /// コメント参照。検証つきの主経路には持ち込まない)。焦点が無いまま `app.typeText` を
    /// 撃つと XCTest の event synthesis が失敗し、テストが Tear Down してランナーごと落ちる。
    /// in-app の同じ状況の文言(`no focused input field — tap the target field
    /// first`)と揃える。**409 ではなく 422**(409 は requireApp() 専用という不変条件。
    /// ここは「セッションはあるが今は打てない」であってセッション消失ではない)
    @discardableResult
    /// **焦点が立つまで `FocusWait` の上限だけ待つ**(タップの後に焦点が遅れて立つ欄がある = Flutter の入力欄・ダイアログ)。
    /// 以前は `focusMark` の `snapshot()` が一致の無いとき約 2 秒待つ性質が、黙ってこの待ちを担っていた(v156 で
    /// exists を先に聞くようにして消え、E2EX-Flutter の入力が「焦点が無い」で落ちた)。立っていれば最初の1回で返る
    private static func requireKeyboardFocus(_ app: XCUIApplication) throws -> FocusMark {
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        var mark = focusMark(app)
        while mark == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
            mark = focusMark(app)
        }
        if mark == nil {
            // **上限内に立たなかった回だけ**、打鍵の前に XCTest が払う「アプリが落ち着くまで」の待ちを1回挟んで見直す(上限は
            // QuiescenceWait.quiescenceCapSeconds)。同じ機械で 8 台の Flutter が同時に描くと、タップの後の焦点が 1.8〜4.6 秒後に
            // 立った(32 本中 16 回が上限を越え、立たなかった回は 0)。焦点が立たない形(容器を叩いた)はこの分だけ断りが遅れる
            let waitStart = Date()
            if QuiescenceWait.skipping {
                // 入力の XCTest の待ちを飛ばす経路(`inputQuiescence`。DR-344)では下の待ちが空振りする(swizzle が即 return)ので、
                // 同じ上限だけ焦点そのものを見続ける(空振りのままだと窓が 1.5s × 2 に縮み、4.6 秒後に立つ焦点を取りこぼす)
                let extraDeadline = Date().addingTimeInterval(QuiescenceWait.quiescenceCapSeconds)
                while mark == nil, Date() < extraDeadline {
                    Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
                    mark = focusMark(app)
                }
            } else {
                QuiescenceWait.waitPreEvent(app)
            }
            let retryDeadline = Date().addingTimeInterval(FocusWait.waitSeconds)
            if mark == nil { mark = focusMark(app) }
            while mark == nil, Date() < retryDeadline {
                Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
                mark = focusMark(app)
            }
            NSLog("[fleetest] keyboard focus missed %.1fs; after the settle wait: %@ (%.2fs)", FocusWait.waitSeconds,
                  mark == nil ? "none" : "found", Date().timeIntervalSince(waitStart))
        }
        guard let focused = mark else {
            throw BridgeError(422, "nothing has keyboard focus, so there is nothing to type into."
                + " If you passed a ref, it is probably not the input element itself — tapping a"
                + " container does not move focus. Tap the field (or pass the ref of the element"
                + " whose type is a text field) and try again")
        }
        return focused
    }

    /// **焦点を持つ入力欄**(型を入力欄に限る)。型を問わない `firstMatch` は、焦点のある欄を
    /// もう一度タップして開いた編集メニュー(Paste / AutoFill の collectionView)を返すことがあり、
    /// 値の読めないその要素を相手に空打ちして 200 を返していた(2026-09-17 M13。SwiftUI・24 回に 1 回)
    private static func focusedInput(_ app: XCUIApplication) -> XCUIElement {
        let types: [UInt] = [XCUIElement.ElementType.textField, .secureTextField, .textView, .searchField]
            .map(\.rawValue)
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true AND elementType IN %@", types))
            .firstMatch
    }

    /// 焦点を持つ要素の控え。タップの前後で「焦点が動いたか」を比べるためだけに使う
    private struct FocusMark: Equatable {
        let identifier: String
        let type: XCUIElement.ElementType
        let frame: CGRect
    }

    /// ライブクエリ1回(0.5s 級)。検証つきの主経路には持ち込まない(handleType 冒頭のコメント参照)。
    /// 先に `exists`(一致が無いと `snapshot()` は約 2 秒待ってから失敗する。withFocusedFlag と同じ)
    private static func focusMark(_ app: XCUIApplication) -> FocusMark? {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard focused.exists, let snap = try? focused.snapshot() else { return nil }
        return FocusMark(identifier: snap.identifier, type: snap.elementType, frame: snap.frame)
    }

    /// 焦点がどこにも無いと**読めた**か。`focusMark` の nil は、聞けなかった回・要素はあるのに読めなかった回も含む
    private static func focusIsAbsent(_ app: XCUIApplication) -> Bool {
        var found = true
        let failure = UnrecordedIssues.during {
            found = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch.exists
        }
        return failure == nil && !found
    }

    /// **入力欄でない ref への type / clear は、タップで焦点が動いたことを確かめる**。確かめないと、
    /// 焦点を持たない要素を叩いても前の欄の焦点はそのまま残り、**前の欄へ打って(消して)200 を返す**
    /// (ホストは xcuitest の読み返しを信じて二重に確かめないので誤った緑になる。実測: Flutter で
    /// パスワード欄に焦点を残して送信ボタンの ref へ type → パスワード欄に追記)。
    /// 比べるのは**タップ前に焦点を持っていた要素そのもの**で、タップした座標ではない —— 最初に
    /// キーボードが出たとき SwiftUI は中身をずらすので、叩いた時点の座標では正しい欄を取り違える。
    /// 入力欄の ref はここを通さない(叩けば焦点が動くので、主経路にライブクエリを足さない)
    private func focusBeforeTappingNonInput(_ app: XCUIApplication, ref: Int?) -> FocusMark? {
        // 入力欄の ref も**伏せ字の欄だけ**は控える: 読み返しに乗らない(`typeAndReadBack` の secure 欄)ので、焦点が別の欄に残ったまま
        // 打っても別の欄の変化を誰も見ない。控えは追記の type の `awaitFocusMovedForMaskedType` が使う(払うのは伏せ字の欄だけ)
        guard let ref, let target = refElements[ref],
              !TypeReadback.isTextInput(target) || TypeReadback.isMaskedInput(target) else { return nil }
        return Self.focusMark(app)
    }

    /// **伏せ字の欄への追記の type は、タップで焦点が ref の欄へ移ったことを確かめてから打つ**(replace / clear の `awaitClearFocusTarget` と同じ門)。
    /// 焦点のためのタップが届かず(帯・バーの下の欄)焦点が別の欄に残ると、読み返せない伏せ字の欄では別の欄へ打って 200 になった。
    /// 焦点が遅れて移る欄(Flutter)のため `FocusWait` の上限まで待つ。撃つ前の断りなので届いていない(撃ち直してよい)。
    /// タップ前の焦点がすでに ref の欄なら動かないのが正しい(`focusIsRefField`)
    private func awaitFocusMovedForMaskedType(_ app: XCUIApplication, ref: Int?, before: FocusMark?,
                                              after: FocusMark, tapped: CGPoint?) throws {
        guard let ref, let before, let tapped, let target = refElements[ref], TypeReadback.isMaskedInput(target),
              !focusIsRefField(before, ref: ref) else { return }
        var current = after
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        while (current == before && !current.frame.contains(tapped)) || focusIsOnAnotherField(current, ref: ref)
            || focusStayed(from: before, to: current, ref: ref, tapped: tapped) {
            guard Date() < deadline else {
                throw BridgeError(422, "tapping the ref did not move keyboard focus to it within"
                    + " \(FocusWait.waitSeconds)s — focus is still on another field, so typing now"
                    + " would put the text into that field instead")
            }
            Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
            guard let mark = Self.focusMark(app) else { return }
            current = mark
        }
    }

    /// 入力欄を叩いた後も焦点が別の名指しできる入力欄に残っていたら打たない(叩いた点がバーや重なりの下で欄に届かないと、
    /// 打鍵は前の欄へ入り、対象が送られて木から消えると読み返しでも気づけない)。ライブクエリは直近の読みで別の欄が
    /// 焦点を持っていた回だけ。焦点が読めない・同じ欄かもしれない回は打つ。伏せ字の欄は `awaitFocusMovedForMaskedType`
    private func requireFocusLeftPreviousField(_ app: XCUIApplication, ref: Int, before: FocusMark?, tapped: CGPoint) throws {
        guard let target = refElements[ref], TypeReadback.isTextInput(target), !TypeReadback.isMaskedInput(target),
              TypeReadback.anotherInputHadFocus(tapped: target, elements: Array(refElements.values))
                || (before.map { !$0.identifier.isEmpty && !focusIsRefField($0, ref: ref) } ?? false) else { return }
        /// `seconds` の間に焦点が前の欄を離れたら true(読めない焦点も true = 打つ)
        func focusLeaves(within seconds: TimeInterval) -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            while let mark = Self.focusMark(app), focusIsOnAnotherField(mark, ref: ref)
                || focusStayed(from: before, to: mark, ref: ref, tapped: tapped) {
                guard Date() < deadline else { return false }
                Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
            }
            return true
        }
        let waitStart = Date()
        if focusLeaves(within: FocusWait.waitSeconds) { return }
        // 断る前に `requireKeyboardFocus` と同じ延長を1回挟む(負荷下は焦点の移動が上限を越える。打鍵の前の XCTest の待ちが
        // 吸収していた遅れを、この門が先に赤にしない)。**飛ばす経路では延長しない** —— 直前の `awaitFocusOnTappedField` が同じ欄の
        // 焦点を上限まで見ている。重ねると /type の固定の待ちがホストの時間切れに近づき、入ったのに到達不能になりうる
        if !QuiescenceWait.skipping {
            QuiescenceWait.waitPreEvent(app)
            if focusLeaves(within: FocusWait.waitSeconds) { return }
        }
        throw BridgeError(422, "tapping the ref did not move keyboard focus to it within"
            + " \(String(format: "%.1f", Date().timeIntervalSince(waitStart)))s"
            + " — focus is still on another field, so nothing was typed")
    }

    private static func requireFocusMoved(from before: FocusMark?, to after: FocusMark,
                                          tapped: CGPoint?, action: String) throws {
        guard let before, let tapped, after == before, !after.frame.contains(tapped) else { return }
        throw BridgeError(422, "keyboard focus did not move when the target was tapped — it is still on"
            + " the field that had it before, so \(action) would act on that field instead."
            + " The ref is probably not a text input: pass the ref of the input element itself")
    }

    /// hasKeyboardFocus な要素を探して末尾へカーソルを送ってから delete を打つ。**文中をタップして
    /// delete すると左側の一部しか消えない**ため、必ず frame の右端近くをタップしてカーソルを
    /// 末尾に揃える。
    ///
    /// **周回数を固定しないこと**(2026-07-31 実測)。高負荷では `typeText` が打鍵を取りこぼし、
    /// 送った delete が全部は入らない —— 実測の失敗3件はいずれも
    /// `"hello123"(8打鍵)→"hel"`、`"hel"(3打鍵)→"h"` と、**毎周 6 割前後しか入らない**。
    /// 2周固定だった頃はここで打ち切られ「値が残っています」で落ちていた(高負荷で約 2%)。
    /// 残り文字数は単調に減るので、**空になるまで回せば収束する**。
    /// 上限は周回数ではなく deadline と「進捗なし」で持つ:
    /// 進捗なしを数えるのは、delete では消えない欄(入力を書き戻すバリデーション等)で
    /// deadline いっぱい叩き続けないため。通常は1周で終わるので速度は変わらない。
    ///
    /// **失敗は 409 ではなく 422**(2026-07-31 修正)。ここは「セッションはあるが今のこの画面では
    /// クリアできない」であって、`requireApp` のセッション消失とは別物。409 で返していた頃は
    /// `SessionRecoveryDriver` が**一律にセッション消失と断定**し、無用な activate を撃ったうえで
    /// 「ランナーが再起動した可能性」という誤った理由でステップを落としていた(実害: E2E の
    /// clearInput 失敗の原因が読めなかった)。**この経路で 409 を返さないこと** —
    /// XCUITest ランナーの 409 は `requireApp` の1箇所だけという不変条件を
    /// `BridgeRouterStatusContractTests` が守っている。
    /// 422 を選ぶ理由: 501/404 は「このブリッジでは不可」(XCUITest へのフォールバック判定)、
    /// 503 は「アプリが起動していない」に取られているため。
    /// ホスト側の `isClearInputFallback` は 409 と同じく 422 でもフォールバックを許すので、
    /// inapp-boost モードの in-app→XCUITest の再試行はこれまでどおり効く。
    ///
    /// **ref を渡された経路はタップ直後の1回読みで焦点を判定しない**(2026-09-17 実測)。
    /// Flutter はタップからフォーカス移動までが非同期で、直後は前の欄や無焦点が見える
    /// (`awaitClearFocusTarget` 参照。InAppBridge.requireFocusMoved と同じ設計)。
    func handleClear(_ body: Data) throws -> BridgeHTTPServer.Response {
        _ = QuiescenceWait.takeCapNote()
        try inputQuiescence(skipPostEvent: false) { try clearFocusedInput(body) }   // 上限は handleType と同じ理由
        return .json(OKResponse(note: QuiescenceWait.takeCapNote()))
    }

    private func clearFocusedInput(_ body: Data) throws {
        refusedClear = nil
        let req = try decode(ClearRequest.self, body)
        let app = try requireForegroundAppForInput()
        let focused: XCUIElement
        // この要求で欄を押した時刻(右端の押し直しとの間隔を空けるため。下の周回)
        var fieldTappedAt: Date?
        // iPad ではキーを送らずに消し始め、消し残ったときだけ送る(`CursorKeyPolicy`)
        var refocusKeyDeferred = false
        var residualKeySent = false
        if let ref = req.ref {
            try requireExpectedRef(ref, expect: req.expect)
            let fresh = try requireRefStillOnScreen(app, ref: ref)
            if let live = alreadyFocusedInput(app, ref) {
                focused = live
            } else {
                let point = try focusTapPointOffKeyboard(ref: ref, centre: try resolvePoint(ref: ref, x: nil, y: nil), fresh: fresh)
                let focusBefore = Self.focusMark(app)
                Self.tapBeforeTyping(coordinate(app, point))
                fieldTappedAt = Date()
                if Self.cursorKeySwitchesKeyboard {
                    refocusKeyDeferred = refElements[ref].map(TypeReadback.needsCursorAtEndAfterRefocus) ?? false
                    // キーは見送っても焦点の待ちは同じだけ払う(Flutter 等は遅れて立ち、下の待ちだけでは短い)
                    if refocusKeyDeferred { _ = try? Self.requireKeyboardFocus(app) }
                } else {
                    moveCursorToEndAfterRefocus(app, ref: ref)
                }
                let refIsTextInput = refElements[ref].map(TypeReadback.isTextInput) ?? false
                let focusWasOnRefField = focusIsRefField(focusBefore, ref: ref)
                focused = try Self.awaitClearFocusTarget(app, tapped: point, focusBefore: focusBefore,
                                                         focusWasOnRefField: focusWasOnRefField,
                                                         refIsTextInput: refIsTextInput,
                                                         isAnotherField: {
                                                             self.focusIsOnAnotherField($0, ref: ref)
                                                                 || self.focusStayed(from: focusBefore, to: $0, ref: ref, tapped: point)
                                                         })
            }
        } else {
            let typed = Self.focusedInput(app)
            let f = typed.exists ? typed : app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
            // **原因を名指しする**(2026-08-12 のブラウザ監査): 「ref を指定してください」だけだと
            // ref を渡した呼び手が読む先を失う —— 実際に起きるのは「渡した ref が入力欄ではなく、
            // タップしても焦点が立たない容器だった」形(Safari の畳んだアドレスバー等)。
            // ref なしのこの経路は焦点がすでに立っている前提(タップしていない)なので待たない
            guard f.exists else {
                throw BridgeError(422, "nothing has keyboard focus, so there is no field to clear."
                    + " If you passed a ref, it is probably not the input element itself — tapping a"
                    + " container does not move focus. Tap the field (or pass the ref of the element"
                    + " whose type is a text field) and try again")
            }
            focused = f
        }
        if try Self.presentRemainingText(of: focused) == nil, !Self.readsAsEmptyMaskedField(focused),
           !BlindDeletePolicy.isKnownEmptyWebField(value: focused.value as? String, onWebPage: { Self.isInputType(focused.elementType) && isWebField(app, focused) }) {
            // 空白のみの内容は a11y から読めない(value が nil か placeholder と同値に見える。
            // TypeReadback のコメント参照)ので、この欄が本当に空か「見えない空白が残っている」かは
            // 区別できない。長さも分からないので固定本数の当て推量で消す——空欄への delete は
            // no-op なので外れて多く撃っても損は無く、それでも残るほど長ければ次の /type の
            // 読み返し不一致が唯一の合図になる(2026-08-31・実機実測)
            // 先に右端を押さない(焦点のある欄を短い間隔で押し直すと編集メニューが出て残る。下の周回の doc)
            try Self.requirePresent(focused)
            ResponseMeasurement.noteInjection()
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue,
                                 count: Self.invisibleContentDeleteBurst))
        }
        let startedAt = Date()
        // 長文は字数に比例して伸ばす(床だけだと 8 秒で打ち切られる)。ホストの待ちより小さい(ClearChunking の doc)
        var deadline = startedAt.addingTimeInterval(Self.clearBudgetSeconds)
        var previous: String?
        var firstText: String?   // 1周目に読んだ値(包みの ref は控えに値が無い)
        var stagnantRounds = 0
        var rounds = 0
        var webFillerLeft = false
        while let text = try Self.presentRemainingText(of: focused), !text.isEmpty {
            deadline = max(deadline, startedAt.addingTimeInterval(
                ClearChunking.budgetSeconds(floor: Self.clearBudgetSeconds, characters: text.count)))
            // 「打っても減らない」が続いたら delete では消せない欄。deadline まで叩かず抜ける
            stagnantRounds = (text == previous) ? stagnantRounds + 1 : 0
            if BlindDeletePolicy.isWebFillerBreak(text, isTextView: focused.elementType == .textView, rounds: rounds, stagnantRounds: stagnantRounds,
                                                  onWebPage: { isWebField(app, focused) }) {
                webFillerLeft = true
                break
            }
            if stagnantRounds >= Self.clearMaxStagnantRounds || Date() >= deadline { break }
            previous = text
            if firstText == nil { firstText = text }
            rounds += 1
            try Self.requirePresent(focused)
            // **右端を押してカーソルを末尾へ寄せるのは2周目の1回だけ**(1周目で残った = カーソルが末尾に無かったときだけ)。
            // 焦点のある欄を短い間隔で2回押すと iOS の編集メニュー(Paste / Select All)が出て画面に残り、次の操作が
            // それに当たりうる(実機 SE3・CMP: 中心 → 右端の連打で再現)。この要求で中心を押していたら間隔を空けてから押す。
            // 3周目以降は押さない(右端の連打も同じ2回押し。それでもカーソルより後ろが残れば下のキーで送る)
            if rounds == 2 {
                if let tappedAt = fieldTappedAt {
                    let wait = Self.editMenuRetapGapSeconds - Date().timeIntervalSince(tappedAt)
                    if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                }
                try tapFieldEndIfHittable(app, focused)
                try Self.requirePresent(focused)
            }
            if CursorKeyPolicy.sendsOnResidual(
                round: rounds, keySwitchesKeyboard: Self.cursorKeySwitchesKeyboard,
                isTextView: focused.elementType == .textView, refocusKeyDeferred: refocusKeyDeferred,
                alreadySent: residualKeySent, left: text, before: [firstText ?? "", req.ref.flatMap { refElements[$0]?.value } ?? ""]) {
                residualKeySent = moveCursorToEndOfResidual(app)
            } else if residualKeySent, stagnantRounds > 0 {
                // キーが届いていない。右端を押してから編集メニューが出ない間を空けて、最後の行を押す
                Thread.sleep(forTimeInterval: Self.editMenuRetapGapSeconds)
                try tapLastLine(app, focused)
                try Self.requirePresent(focused)
            }
            // 打鍵は app 全体へ(要素へ向けると、叩いた後に焦点が動いたとき要素スコープの失敗でランナーを落とし得る。
            // 入力先は叩いた欄 = 最前のレスポンダ。下の木で読み返す経路と同じ)
            ResponseMeasurement.noteInjection()
            Self.typeDeletes(app, count: text.count, deadline: deadline)
            // 待ちを飛ばす経路(DR-344)では消去の反映を待つ XCTest の後の待ちが無い。反映前に読むと同じ文字数を消し足し、
            // 「減らない」の数え(clearMaxStagnantRounds)が進んで残りのある欄で抜けうるので、値が変わるまで見る
            if QuiescenceWait.skipping {
                let settleBy = min(deadline, Date().addingTimeInterval(FocusWait.waitSeconds))
                while Date() < settleBy, (try? Self.presentRemainingText(of: focused)) == text {
                    Thread.sleep(forTimeInterval: Self.typePollSeconds)
                }
            }
        }
        if !webFillerLeft, let residual = try Self.presentRemainingText(of: focused) {
            refusedClear = (residual, req.ref.flatMap { refElements[$0]?.identifier }, sessionBundleID)
            // 残った値そのものは出さない(パスワード欄も通る経路)。長さと周回数だけ出す
            throw BridgeError(422, "could not empty the field"
                + " (\(residual.count) character(s) still there after \(rounds) round(s))")
        }
        // **ref の欄そのものを木で読み返す**(ホストの事後検証と同じ材料)。ライブの焦点要素の値だけで
        // 「空になった」と言うと、焦点が別の要素に化けていたときに消えていない欄へ 200 を返す(M13)。
        // 伏せ字の欄は読み返しの材料にしない(TypeReadback.isMaskedInput)
        if let ref = req.ref, let target = refElements[ref], !TypeReadback.isMaskedInput(target) {
            while true {
                let tree = try captureOnce(app), elements = tree.elements
                guard let left = TypeReadback.value(of: target, in: elements), !left.isEmpty, !(webFillerLeft && left == "\n") else { break }
                guard Date() < deadline else {
                    refusedClear = (left, target.identifier, sessionBundleID)
                    throw BridgeError(422, "could not empty the field (\(left.count) character(s)"
                        + " still there after \(rounds) round(s); the focused element reported empty)")
                }
                rounds += 1
                // 位置は今の木から取る(キーボードで中身がずれる)。打鍵は**アプリ全体へ**送る ——
                // 編集メニューが開いている間は要素に向けた typeText が別の要素へ向き、欄に届かなかった
                // (40 回中 2 回)。キーボードの入力先は叩いた欄(最前のレスポンダ)なので app で届く
                let now = elements.first { current in
                    if let identifier = target.identifier, !identifier.isEmpty {
                        return current.identifier == identifier
                    }
                    return current.frame == target.frame
                }?.frame ?? target.frame
                if let point = CursorKeyPolicy.rightEdgeTapPoint(field: now, keyboard: tree.keyboardFrame.map(Self.ftRect), elements: elements) {
                    Self.tapBeforeTyping(coordinate(app, CGPoint(x: point.x, y: point.y)))
                }
                ResponseMeasurement.noteInjection()
                Self.typeDeletes(app, count: left.count, deadline: deadline)
                // 待ちを飛ばす経路(DR-344)では、反映前に読み直すと次の周回が右端をすぐ押し直す = 焦点のある欄への短い間隔の
                // 2回押しで編集メニューが出て残る(上の rounds == 2 の門と同じ形)。木の値が変わるまで見る
                if QuiescenceWait.skipping {
                    let settleBy = min(deadline, Date().addingTimeInterval(FocusWait.waitSeconds))
                    while Date() < settleBy,
                          let elements = try? captureOnce(app).elements, TypeReadback.value(of: target, in: elements) == left {
                        Thread.sleep(forTimeInterval: Self.typePollSeconds)
                    }
                }
            }
        }
        // **控えの値も空にする**: /type は「入力前の値」を直近スナップショットの控え(refElements)から
        // 取るので、clear → type を撮り直さずに続けると clear 前の値を期待に足して再送し、
        // 消したはずの文字列が戻る(実機 iPhone 13・2026-08-31: replace で `   モバイル   `)
        if let ref = req.ref {
            refElements[ref]?.value = nil
            // 消した欄は焦点を持ったまま = 撮り直さずに続く /type(MCP の replace)が押し直さないよう、次の POST へ渡す
            lastReadFocusedRef = ref
            clearedFieldWithFocus = refElements[ref]
        }
    }

    /// 待ちを飛ばす経路(`inputQuiescence`。DR-344)では、タップの後の打鍵の前の XCTest の待ち(キーボードの出現と焦点の移動を兼ねる)が
    /// 空振りするので、叩いた欄に焦点が乗るまで見る(前の欄に焦点が残ったまま打つと前の欄へ入る・焦点が無いまま打つとランナーごと落ちる)。
    /// 乗った = 焦点の枠が叩いた点を含む、または**叩く前の焦点から変わり**、識別子と型が ref の欄と一致する(`focusIsRefField`)。
    /// 「変わり」を外さない —— 行ごとに同じ id の欄が並ぶ画面で、前の行の欄に焦点が残ったままでも一致して即抜け、前の欄へ打って
    /// 読み返しも id の重複で値を引けず 200 になる(誤った緑)。上限は従来の待ちと同じ `quiescenceCapSeconds`(知らせを返さない
    /// アプリでは従来もこの上限まで待ってから打っていた)。乗らないまま上限に来たら従来どおり打つ(断らない = 従来より悪くしない。
    /// 行き先の食い違いは読み返しと焦点の門が受け持つ)。前面から外れたら読まずに抜ける(前面に居ないアプリへのライブクエリはランナーごと落ちる)
    private func awaitFocusOnTappedField(_ app: XCUIApplication, ref: Int, tapped: CGPoint, before: FocusMark?) {
        let start = Date()
        let deadline = start.addingTimeInterval(QuiescenceWait.quiescenceCapSeconds)
        // 叩く前の焦点がすでに同じ id・型の欄なら id の一致では決めない(枠の比較を含む `!=` は、前の欄がキーボードの出現で
        // 動いただけでも成り立つ = 前の欄のまま「乗った」と読む)。叩いた点を含む枠だけで受け入れる
        let byIdIsAmbiguous = focusIsRefField(before, ref: ref)
        while app.state == .runningForeground {
            if let mark = Self.focusMark(app),
               mark.frame.contains(tapped) || (!byIdIsAmbiguous && mark != before && focusIsRefField(mark, ref: ref)) { return }
            guard Date() < deadline else { break }
            Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
        }
        NSLog("[fleetest] input: focus did not land on the tapped field within %.1fs — typing anyway (as before)",
              Date().timeIntervalSince(start))
    }

    /// 直前の読み(GET /snapshot)で ref の入力欄が焦点を持ち(`focusedRefForThisRequest` = キーボードが出ているか、直前に /clear した欄)、
    /// **今もライブの焦点の欄が ref の欄(枠が ref の中心を含む)**なら、その焦点の要素を返す。
    /// **そのときは打つ前・消す前に欄を押さない** —— 押し直すと短い間隔の2回押しになり、iOS の編集メニューが出て残る。
    /// ライブの確認を省かない: 撮った後に焦点が移っていると、読み返しの無い欄(伏せ字・改行入り)では別の欄へ打って 200 になる
    func alreadyFocusedInput(_ app: XCUIApplication, _ ref: Int) -> XCUIElement? {
        guard focusedRefForThisRequest == ref, let target = refElements[ref], TypeReadback.isTextInput(target) else {
            return nil
        }
        let live = Self.focusedInput(app)
        guard live.exists, live.frame.contains(CGPoint(x: target.frame.centerX, y: target.frame.centerY)) else { return nil }
        return live
    }

    /// タップ前の焦点がすでに ref の欄だったか。**そうなら焦点が「変わらない」のが正しい** —— 焦点の枠がタップ点
    /// (解決した瞬間の中心)を含まなくても「別の欄」ではない(id の無いアラートの欄はキーボードの出入りで枠が動く)。
    /// 判定: 型が入力欄で、identifier が一致する。ref に identifier が無いときは、直近の木で identifier の無い
    /// 同型の入力欄がその1つだけのときに限る(複数あれば取り違えるので false = 従来どおり別の欄と断る)
    private func focusIsRefField(_ mark: FocusMark?, ref: Int) -> Bool {
        guard let mark, let target = refElements[ref], TypeReadback.isTextInput(target) else { return false }
        let markType: String
        switch mark.type {
        case .textField: markType = "textField"
        case .secureTextField: markType = "secureTextField"
        case .textView: markType = "textView"
        case .searchField: markType = "searchField"
        default: return false
        }
        guard markType == target.type else { return false }
        if let identifier = target.identifier, !identifier.isEmpty { return mark.identifier == identifier }
        guard mark.identifier.isEmpty else { return false }
        let unnamedSameType = refElements.values.filter {
            $0.type == markType && ($0.identifier ?? "").isEmpty
        }
        return unnamedSameType.count == 1
    }

    /// 焦点が ref の欄でない別の入力欄にあるか(規則は `TypeReadback.focusIsOnAnotherField`)
    private func focusIsOnAnotherField(_ mark: FocusMark, ref: Int) -> Bool {
        guard let target = refElements[ref] else { return false }
        return TypeReadback.focusIsOnAnotherField(focusedIdentifier: mark.identifier, tapped: target,
                                                  elements: Array(refElements.values))
    }

    /// 叩く前に焦点のあった別の欄に、まだ焦点があるか(規則は `TypeReadback.focusStayedOnPriorField`)
    private func focusStayed(from before: FocusMark?, to now: FocusMark, ref: Int, tapped: CGPoint) -> Bool {
        guard let before, let target = refElements[ref] else { return false }
        return TypeReadback.focusStayedOnPriorField(
            before: (before.identifier, before.type.rawValue), now: (now.identifier, now.type.rawValue),
            focusCoversTap: now.frame.contains(tapped), tapped: target)
    }

    /// iPad では `typeKey` を1回送るだけで、以後の数字の欄がテンキーの吹き出しになり、アプリの要素が木から全部消える
    /// (`KeypadPopover`。再起動まで続き、後のシナリオにも残る)。`typeText` で送る矢印・End はカーソルを動かさない
    static var cursorKeySwitchesKeyboard: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// 消し残りのある欄で、カーソルを文書の末尾へ送る(欄の右端を押しても、その高さの行の行末までしか寄らない)。
    /// 送るかは `CursorKeyPolicy.sendsOnResidual`。焦点が無いまま送るとランナーごと落ちるので、立たなければ送らない
    /// 戻り値 = 送ったか
    private func moveCursorToEndOfResidual(_ app: XCUIApplication) -> Bool {
        guard (try? Self.requireKeyboardFocus(app)) != nil else { return false }
        ResponseMeasurement.noteInjection()
        Self.sendCursorToDocumentEnd(app)
        return true
    }

    /// ⌘+↓ を**続けて2回**送る。`typeKey` は仮想のキーボードをつないだ直後にキーを送るので、アプリが受け口を登録する前(約 75ms 後)の
    /// 1回目は SpringBoard へ渡って失われることがある(OS で一度このキーを使った後に起動し直したアプリ。iOS 27.3 で1回だけは 0/10・2回は 7/7)。
    /// 送る前に待っても効かない(登録はつないだことで始まる)。末尾での2回目は動かないので害が無い
    private static func sendCursorToDocumentEnd(_ app: XCUIApplication) {
        for _ in 0..<2 { app.typeKey(.downArrow, modifierFlags: .command) }
    }

    /// 叩いて焦点を取り戻した複数行の欄で、カーソルを文書の末尾へ送る(`TypeReadback.needsCursorAtEndAfterRefocus`・Cmd+↓)。
    /// 焦点が無いまま送ると XCTest が失敗しランナーごと落ちるので、**焦点が立つまで待ち(`requireKeyboardFocus`。Flutter 等は遅れて立つ)、
    /// 立たなければ送らない**(失敗の報告は後続の判定が行う。対象は値のある複数行だけなので、待ちの費用はこの形だけが払う)
    /// 戻り値 = 送ったか
    @discardableResult
    private func moveCursorToEndAfterRefocus(_ app: XCUIApplication, ref: Int) -> Bool {
        guard let element = refElements[ref], TypeReadback.needsCursorAtEndAfterRefocus(element),
              (try? Self.requireKeyboardFocus(app)) != nil else { return false }
        ResponseMeasurement.noteInjection()
        Self.sendCursorToDocumentEnd(app)
        return true
    }

    /// 焦点の欄の右端を叩いてカーソルを末尾へ寄せる。**欄がそこで叩けない(他の部品の裏・画面の外)なら叩かない** ——
    /// 叩くと手前の部品を押す(実機 iPhone SE3 の CMP: キーボード表示中にパスワード欄が下のタブバーの裏へ回り、
    /// 枠の右端は「情報」タブの上だった)。叩かなくても削除キーは焦点の欄(最前のレスポンダ)へ届き、
    /// カーソルが末尾でなければ消し残りは読み返しのループが拾う(消せなければ 422)。isHittable は要素ごとに往復する(数十 ms)
    /// 縦の中央がキーボードの裏なら見えている部分を押す(裏を押すと予測変換やキーを押す)
    private func tapFieldEndIfHittable(_ app: XCUIApplication, _ field: XCUIElement) throws {
        guard field.isHittable else { return }
        let frame = field.frame
        let tree = try captureOnce(app)
        guard let point = CursorKeyPolicy.rightEdgeTapPoint(
            field: Self.ftRect(frame), keyboard: tree.keyboardFrame.map(Self.ftRect), elements: tree.elements) else { return }
        Self.tapBeforeTyping(coordinate(app, CGPoint(x: point.x, y: point.y)))
    }

    private static func ftRect(_ r: CGRect) -> FTRect {
        FTRect(x: r.minX, y: r.minY, width: r.width, height: r.height)
    }

    /// 焦点の欄の最後の行を押してカーソルをそこへ置く(`CursorKeyPolicy.lastLineTapPoint`。押せない位置なら何もしない)
    private func tapLastLine(_ app: XCUIApplication, _ field: XCUIElement) throws {
        guard field.isHittable else { return }
        let frame = field.frame
        let tree = try captureOnce(app)
        guard let point = CursorKeyPolicy.lastLineTapPoint(
            field: Self.ftRect(frame), keyboard: tree.keyboardFrame.map(Self.ftRect), elements: tree.elements) else { return }
        Self.tapBeforeTyping(coordinate(app, CGPoint(x: point.x, y: point.y)))
    }

    /// ref を渡された clear の焦点待ち(FocusWait.waitSeconds が上限・FocusWait.pollSeconds が刻み。
    /// 唯一の定義元は BridgeDTO の doc)。**一致していれば最初の1取得で返る**ので happy path は
    /// 遅くならない。以後の消去/残り判定はここで返した要素に対して行う——差し替えないと、
    /// 前の欄が残焦点のまま「空になった」と誤読する(実測: シミュレータの xcuitest で
    /// `clearInput` が値の残存を見逃した。2026-09-17)
    /// **受け入れるのは「タップした点を含む」か「タップ前の焦点から変わった」焦点**。後者を外すと、
    /// 容器の ref(内側に入力欄がちょうど1つ。MCP は警告して撃つ)で焦点が内側の欄へ正しく移っても
    /// 点を含まないので断ってしまう。**ただし別の入力欄と識別子で言える焦点(`isAnotherField`)はどちらでも受け入れない**
    /// (重なった欄では叩きが隣の欄へ落ち、焦点が「変わる」= そのまま消すと無関係な欄を空にする)。
    /// 待つのは「無焦点」・「タップ前と同じ欄のまま」・「別の入力欄」の間だけ
    private static func awaitClearFocusTarget(_ app: XCUIApplication, tapped: CGPoint,
                                              focusBefore: FocusMark?,
                                              focusWasOnRefField: Bool,
                                              refIsTextInput: Bool,
                                              isAnotherField: (FocusMark) -> Bool) throws -> XCUIElement {
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        var lastElsewhere: FocusMark?
        while true {
            if let mark = focusMark(app) {
                if !isAnotherField(mark),
                   mark.frame.contains(tapped) || mark != focusBefore || focusWasOnRefField {
                    let element = focusedInput(app)
                    if element.exists { return element }
                } else {
                    lastElsewhere = mark
                }
            }
            if Date() >= deadline { break }
            Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
        }
        if lastElsewhere != nil {
            throw BridgeError(422, "tapping the ref did not move keyboard focus to it within"
                + " \(FocusWait.waitSeconds)s — focus is still on another field, so clearing now"
                + " would empty that field instead")
        }
        guard !refIsTextInput else {
            // ref は入力欄型だと分かっているので「入力欄でないかも」とは言わない(事実だけ言う)
            throw BridgeError(422, "tapping the input field did not give it keyboard focus within"
                + " \(FocusWait.waitSeconds)s")
        }
        throw BridgeError(422, "nothing has keyboard focus, so there is no field to clear."
            + " If you passed a ref, it is probably not the input element itself — tapping a"
            + " container does not move focus. Tap the field (or pass the ref of the element"
            + " whose type is a text field) and try again")
    }

    /// delete を `ClearChunking.charactersPerChunk` 本ずつ送り、チャンクの間で打ち切り予算を見る(1回の typeText に
    /// 全文字を載せると、その間は予算を見られず長文でホストの待ちを超える)。尽きたら残りを送らない
    /// (呼び手が残りの文字数つきで 422 にする)
    private static func typeDeletes(_ app: XCUIApplication, count: Int, deadline: Date) {
        ResponseMeasurement.noteInjection()
        for n in ClearChunking.chunks(for: count) {
            if Date() >= deadline { return }
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: n))
        }
    }

    /// クリアの打ち切り時間(秒)。実測では 8 文字が 3 周で空になるので、
    /// 長文でも収まるだけの余裕を持たせた上限
    private static let clearBudgetSeconds: TimeInterval = 8
    /// 残り文字数が変わらない周回の許容数。1周まるごと打鍵が落ちることがあるので 1 では早すぎる
    private static let clearMaxStagnantRounds = 4
    /// 焦点のある欄を2回押すとき、編集メニューを出さないために空ける間隔(秒)。実機 SE3・CMP の実測: 約 0.45 秒の間隔の
    /// 中心 → 右端で出て、1 秒以上空ければ出なかった。払うのは「この要求で中心を押し、1周目で消し切れなかった」回だけ
    private static let editMenuRetapGapSeconds: TimeInterval = 1.0
    /// 読めない(空白のみの)内容へ撃つ当て推量の delete 本数。長さが分からないので、人や
    /// ツールが誤って残しがちな空白の連続を覆う値として 8 を置く(2026-08-31 実機実測の根拠は
    /// 直前のコメント参照)
    private static let invisibleContentDeleteBurst = 8

    /// **消去の途中で欄が消えたら、それ以上触らずに 422 で断る**。消えた要素の value / frame を読む・
    /// typeText を撃つと XCTest が失敗を記録し、数件で Tear Down してランナーごと消える(2026-09-19:
    /// WebView の中身(WebContent)を消去の途中で止めると、3 件目の失敗で Tear Down。毎回再現)。
    /// `exists` は失敗を記録しない。確認と操作の間の短い窓は残るが、失敗が重なる形は止まる
    private static func requirePresent(_ element: XCUIElement) throws {
        guard element.exists else {
            throw BridgeError(422, "the field went away while it was being cleared (the screen changed"
                + " under it — for example a web view reloaded its content, or the app removed an empty row when it received"
                + " the delete keys). Take a fresh snapshot and try again; for a field that is already empty, type with replace: false")
        }
    }

    /// 伏せ字の欄が空と読めたか(`BlindDeletePolicy`)。打鍵はアプリの入力先へ届くので、消す物の無い削除を送らない
    private static func readsAsEmptyMaskedField(_ element: XCUIElement) -> Bool {
        BlindDeletePolicy.isKnownEmpty(isMasked: element.elementType == .secureTextField,
                                       value: element.value as? String, placeholder: element.placeholderValue)
    }

    /// `requirePresent` を通してから `remainingText` を読む(handleClear の読み取りはすべてここを通す)
    private static func presentRemainingText(of element: XCUIElement) throws -> String? {
        try requirePresent(element)
        return remainingText(of: element)
    }

    /// 入力欄の型か(焦点は包みや WebView 自身にも立ち、その値の nil は「欄が空」を意味しない)
    private static func isInputType(_ type: XCUIElement.ElementType) -> Bool {
        [.textField, .secureTextField, .textView, .searchField].contains(type)
    }

    private func isWebField(_ app: XCUIApplication, _ field: XCUIElement) -> Bool {
        guard field.exists else { return false }   // 無い欄の枠を読むと XCTest が失敗を記録する(`requirePresent`)
        return isOnWebPage(field.frame, app: app)
    }

    /// value が placeholder と一致/空なら nil(クリア済み扱い)を返す
    private static func remainingText(of element: XCUIElement) -> String? {
        guard let value = element.value as? String, !value.isEmpty else { return nil }
        if let placeholder = element.placeholderValue, value == placeholder { return nil }
        return value
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
