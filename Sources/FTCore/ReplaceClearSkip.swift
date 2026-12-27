// ReplaceClearSkip.swift
// 置き換え(replace: true)の前処理の消去を、打つ前に読んだ木で「欄が空」なら省く判定(DR-361)。純粋関数。
// DSL(StepExecutor)と MCP(ft_type)が共有する。消去の省略は誤ると連結(沈黙した誤り)になるので、**空と言い切れる形だけ**を空にする。

import Foundation

public enum ReplaceClearSkip {

    /// `fastReplace` の実効値。**プロファイルが false なら常に無効**(ステップは切る方向だけ効く)
    public static func effective(profile: Bool, step: Bool?) -> Bool { profile && (step ?? true) }

    /// **消去を省くか**の1箇所の判定(DSL のロケータ付き・ロケータ無しと MCP の `ft_type` が共有する)。
    /// 実効値が有効で、text が空でなく、**改行を含まず**、欄が空と読めるときだけ true。
    /// - **改行入りは省かない**: 1行の欄は "\n" を値に残さず(`holdsExtraContent` の包含判定が外れて誤った緑になる)、
    ///   仮に拾えても打ち直しは Enter(送信)を二重に撃つ = 届いたか分からない操作の撃ち直しになる
    public static func skipsClear(profile: Bool, step: Bool?, text: String, field: ElementInfo?) -> Bool {
        guard allows(profile: profile, step: step, text: text), let field else { return false }
        return fieldIsEmpty(field)
    }

    /// 欄を見る前の門(実効値・text が空でない・改行なし)。焦点の欄を後から引く経路(ロケータ無し)が先にこちらで絞る
    public static func allows(profile: Bool, step: Bool?, text: String) -> Bool {
        effective(profile: profile, step: step) && !text.isEmpty
            && !text.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" })
    }

    /// 消去を省いてよい欄か。入力欄の型で、**ブリッジが「文字が空」と申告した**(`ElementInfo.inputEmpty == true`)ときだけ true。
    /// - **`value` の nil / 空文字からは空と読まない**: 空の欄も「中身があっても value を出さない欄」も value は nil で、見分けられない
    ///   (省いた後も nil のまま安全網の読み返しが効かず、前の中身を残した緑になる)。申告するのは実物が読めるブリッジだけ
    ///   (iOS in-app の UITextField / UITextView・Android の view / compose の編集欄。XCUITest・Flutter・WebView は申告しない = 常に消す)
    /// - **申告があっても value が非空なら false**(申告と値が食い違う木は信じない)
    /// - **value が placeholder と同じでも、申告があれば true**: 申告は実物の文字が空の事実で、placeholder は別の欄(`placeholder`)の値。
    ///   `TypeReadback.normalizedValue` が同値を未入力と読む規則とは別の話(あちらは読み返しの目標を決める側)
    /// - **secure 欄は false**: 伏せ字しか読めず、省いた後の読み返し(`holdsExtraContent`)が成立しない = 省いた誤りが沈黙する
    /// - 入力欄でない型(容器・ボタン等)は false
    public static func fieldIsEmpty(_ element: ElementInfo) -> Bool {
        guard TypeReadback.isTextInput(element), !TypeReadback.isMaskedInput(element) else { return false }
        guard element.inputEmpty == true else { return false }
        return (element.value ?? "").isEmpty
    }

    /// **消去を先に送らず、打つドライバに任せてよい欄か**(DR-375)。空の「申告」は要らない —— ドライバが打つ直前に見直し、打った後の
    /// 読み返しに前の中身が見えたときだけ消して打ち直す。空の欄へ delete を送らない(空の行を delete で消すアプリがある = リマインダー)。
    /// **焦点がすでに欄にあるときだけ**: 欄を叩いて画面が替わった回に、替わった先の欄の前の中身を残したまま打ちうる
    /// `named` = 欄を ref で名指しする手。ランナーはキーボードが出ている木でしか「押さずに打てる欄」と認めないので、出ていなければまとめない
    /// (ハードウェアキーボードの構成で、毎回断られて1往復を捨てる)
    public static func joinsClear(profile: Bool, step: Bool?, text: String, field: ElementInfo?, in snapshot: SnapshotResponse?,
                                  named: Bool, driver: AppDriver) -> Bool {
        guard let snapshot, !named || KeyboardWait.isShown(snapshot), driver.clearsEmptyFieldWhileTyping,
              effective(profile: profile, step: step), TypeReadback.canCheckLeftoverAfterTyping(text),
              let field, field.focused == true else { return false }
        return TypeReadback.readsEmpty(field, in: snapshot.elements)
    }

    /// 省いた回の打った後の読み返しが、打った文字列の**ほかに中身を持つ**(= 省いた判定が誤っていた)か。
    /// 値が打った文字列を含み、それより長いときだけ true。含まない値(自動修正・書式付け・打鍵の落ち)は読み返しの既存の規則に任せる。
    /// 不可視文字はそろえて比べる(`verifyTypedText` と同じ正規化)
    public static func holdsExtraContent(fieldValue: String, typed: String) -> Bool {
        let value = FlowMatchMode.normalizeInvisibleCharacters(fieldValue)
        let text = FlowMatchMode.normalizeInvisibleCharacters(typed)
        guard !text.isEmpty else { return false }
        return value.count > text.count && value.contains(text)
    }
}

/// 追記(replace: false)のはずが、前の中身が消えて打った文字だけになったか(焦点のタップが語を選択し、打鍵が置き換える形)。
/// DSL(StepExecutor)と MCP(ft_type)が共有する。**前の値が本当の中身と言える欄だけ**: ブリッジが placeholder を別に申告し、値がそれと違うとき
/// (申告の無い欄はヒント・説明文を value で返すことがあり、打った後に消えるのが正常 = 区別できないので言わない)
public enum AppendOverwrite {

    /// 打った後の読み返しに値する形か(打つ前の欄と本文だけで決まる = 読みを足すかの門)
    public static func wantsCheck(before: ElementInfo, typed: String) -> Bool {
        guard TypeReadback.isTextInput(before), !TypeReadback.isMaskedInput(before),
              !(before.placeholder ?? "").isEmpty, !typed.contains(where: \.isNewline) else { return false }
        let prior = FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: before))
        let text = FlowMatchMode.normalizeInvisibleCharacters(typed)
        // 前の値が本文に含まれる = 置き換えと追記後の整形を値から分けられない
        guard !prior.isEmpty, !text.isEmpty, !text.contains(prior) else { return false }
        // 1文字の欄(OTP 等)は古い字を捨てて新しい字を入れるのが正当
        if prior.count == 1 && text.count == 1 { return false }
        // 0 だけの数値(`0`・`¥0`・`0.00`)は、追記の先頭の 0 をアプリが落とす整形で打った文字だけになる
        let digits = prior.filter(\.isNumber)
        return digits.isEmpty || !digits.allSatisfy { $0 == "0" }
    }

    /// `after` = 打った後に読み返した同じ欄
    public static func replaced(before: ElementInfo, typed: String, after: ElementInfo) -> Bool {
        guard wantsCheck(before: before, typed: typed), !TypeReadback.isMaskedInput(after) else { return false }
        return FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: after))
            == FlowMatchMode.normalizeInvisibleCharacters(typed)
    }
}

/// 置き換えの消去が「値が残った」で終わった欄へ、追記として1回だけ打ってよいかと、その結果の判定。DSL と MCP(ft_type)が共有する。
/// 欄によっては空でも読み上げの説明文を value に返す(iOS の Compose の SearchBar)= 消去には中身が残ったように見える。
/// **値が消去の前後で1文字も変わっていないときだけ**打ち、読み返しが打った文字と完全一致したときだけ成功にする
public enum UnemptiedFieldAppend {

    /// XCUITest ランナーの消去の 422(`ClearResidualCheck.runnerEmptyRefusalPrefix`)か。覆い・焦点などの他の断りは含めない
    public static func isEmptyRefusal(_ error: Error) -> Bool {
        guard case DriverError.badResponse(422, let body) = error else { return false }
        return body.hasPrefix(ClearResidualCheck.runnerEmptyRefusalPrefix)
    }

    /// 打ってよい欄(`elements` = 消去の後の木)。改行入りは打たない(Enter が走り、値の一致でも確かめられない)
    public static func target(before: ElementInfo?, in elements: [ElementInfo], typed: String) -> ElementInfo? {
        guard let before, !typed.isEmpty, !typed.contains(where: \.isNewline),
              let after = TypeReadback.match(of: before, in: elements),
              TypeReadback.isTextInput(after), !TypeReadback.isMaskedInput(after), !TypeReadback.isMaskedInput(before) else { return nil }
        let prior = FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: before))
        let left = FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: after))
        return !prior.isEmpty && prior == left ? after : nil
    }

    /// 打った後の欄が、打った文字だけを持つか
    public static func holdsOnlyTyped(_ field: ElementInfo?, typed: String) -> Bool {
        guard let field, !TypeReadback.isMaskedInput(field) else { return false }
        return FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: field))
            == FlowMatchMode.normalizeInvisibleCharacters(typed)
    }

    /// 成功の注記・赤の失敗文に足す事実(CLI の表示)
    public static let typedNote = "the field could not be emptied and its value did not change, so the text was typed once;"
        + " the field now reads only the typed text (the old value was guidance text, not content)"
    public static let typedButNotHeldFact = "the field's value had not changed, so the text was typed once in case it was guidance text,"
        + " but the field does not read only the typed text afterwards — the text may have been added to the old content;"
        + " check the field (not typed again)"
}

/// まとめた type(`TypeRequest.clearFirst`)の断り(`BridgeAPI.clearFirstRefusedReason`)。**何も送っていない**と確定している。
/// 呼び手は読み直しから1回だけ、任せずに(消去を先に撃って)やり直す。その印は呼び手が手の間だけ持つ(DSL = `clearsBeforeTyping` / MCP = `joinsClear: false`)。
/// `DriverError.staleRef` にしない = 欄は動いておらず、「要素が動いた」という記録と待ちの予算を付けると事実と違う
public struct ClearFirstRefused: Error, LocalizedError {
    public init() {}
    public var errorDescription: String? { "the field could not be replaced in one request; nothing was sent" }
}

/// `type` へ「前の中身を残さない」を渡す口(`TypeRequest.clearFirst`)。`BridgeClient.type` が読む。撃つ側は `ReplaceClearSkip.joinsClear` が
/// true の手だけを包む。判定の後の読み直しで打つ先が替わりうる(WebView の委譲が解けて in-app になる)ので、読まないドライバなら打たずに断る
/// (渡すと、消されずに追記になる)
public enum TypeClearFirstScope {
    @TaskLocal public static var isOn = false
    /// この入力に続けて Enter を送る。ft_type の pressEnter と、次の手が pressEnter の ft_batch の type が立てる。前の中身が残って消せなかった回を、
    /// 本文の末尾の改行と同じく、ドライバが注記でなく失敗にする(`enterNotPressedAfterLeftover`)
    @TaskLocal public static var returnFollows = false
    /// 前の中身が残ったまま消せなかった(`OKResponse.leftoverNotCleared`)と、打ったドライバが呼び手へ知らせる箱。`StepExecutor.execute` と ft_type が渡す
    @TaskLocal public static var leftoverSeen: LockedValue<Bool>?
    /// 置き換えの入力(`TypeRequest.replaceLateContent`)。消した・空と読めた後、打つまでの間にアプリが入れた中身(自動入力・下書きの復元)へ継ぎ足さない
    @TaskLocal public static var replacesLateContent = false

    /// 印が立った後の Enter を断る文(DSL と ft_type が同じ事実を言う。対処は呼び手が足す)
    public static let enterAfterLeftover = "an earlier type entered its text, but its field holds more than that text (spaces or its placeholder"
        + " text), and it had moved or lost keyboard focus, so it was not cleared; Enter could submit that value or act on another field"
    public static let enterNotPressedAfterLeftover = "the text was typed, but the field holds more than the typed text (spaces or its"
        + " placeholder text) and it had moved or lost keyboard focus, so it was not cleared and Enter was not pressed"
        + " — check the field's value before going on"

    /// 前の中身が残った印を、この操作の後も覚えておくか(`StepExecutor.typedOverLeftover` と MCP の `DeviceSession.typedOverLeftover` の寿命)。
    /// 追記・hideKeyboard・pressEnter は、残った中身も焦点の欄も変えたと言えない。ほかの画面へ触る操作は忘れる
    public static func keepsLeftover(action: String, hasLocator: Bool, replace: Bool?) -> Bool {
        action == "hideKeyboard" || action == "pressEnter" || (action == "type" && !hasLocator && replace != true)
    }

    public static func typing<T>(clearFirst: Bool, returnFollows: Bool? = nil, replacing: Bool, with driver: AppDriver,
                                 _ body: () async throws -> T) async throws -> T {
        if clearFirst, !driver.clearsEmptyFieldWhileTyping { throw ClearFirstRefused() }
        return try await $isOn.withValue(clearFirst) {
            try await $replacesLateContent.withValue(replacing) {
                try await $returnFollows.withValue(returnFollows ?? Self.returnFollows) { try await body() }
            }
        }
    }
}
