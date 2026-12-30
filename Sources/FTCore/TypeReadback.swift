// TypeReadback.swift
// XCUITest ランナー /type の読み返し判定(純粋ロジック)。
// 実行系は BridgeRouter.handleType(Runner は SPM ターゲットではなく単体テストできないため、
// 判定だけをここへ切り出して FTCoreTests でテストする)。
// **両方のブリッジがコンパイルする**: XCUITest = project.xcproj の共有 FTCore グループと
// BridgeSourceSet.xcuitest / in-app = InAppBridge/build.sh の SWIFT_SOURCES と BridgeSourceSet.inApp
// (`isTextInput` を焦点の確認に使う)。それぞれ2箇所ずつ、片方だけ変えない。
// Foundation と BridgeDTO(ElementInfo)のみに依存すること。ホスト専用の関数を足さない(両ブリッジの指紋が鳴る)

import Foundation

public enum TypeReadback {

    /// 読み返した実際値から次の一手を決める。
    /// 前提: expected = 入力前の値 + 送る本文(呼び出し側が構成する)
    public enum Plan: Equatable {
        /// 期待値に一致(完了)
        case done
        /// 打鍵の取りこぼし(実際値が期待値の前方一致で止まった)。この文字列を追送する
        case resend(String)
        /// 二重入力(実際値が期待値を含んで長い)。この文字数だけ delete を打つ
        case deleteExcess(Int)
        /// **中央の欠落**(実際値が期待値の順序を保った部分列で、落ちた文字に可視文字を含む)=
        /// 打鍵の落ち。追送では埋められない位置なので**全文を打ち直す**(ランナー = delete × 実際値の
        /// 文字数 + 期待値 / ホスト = clearInput + type)。実データ: `hello123`→`hllo123` / `persist99`→`prsist99`
        case retype
        /// どちらでもない = 入力が加工されている(自動修正・書式付け・マスク欄の伏せ字)。
        /// 追送でも delete でも直せないので検証を諦めて受理する
        case unverifiable
        /// 前後の空白を除くと一致するが、**欄が返した前後の空白が打った空白と違う**、または語の間の空白の種類だけが違う(半角空白が全角空白 U+3000 に化けた等 =
        /// 欄が空白を読み返せている証拠)。追送でも delete でも直せないので受理するが、**打った文字と違う値が入った事実は注記で言う**
        case whitespaceAltered

        /// 前方一致で説明できる(追送・削除・完了)。部分列の説明(`.retype`)より確度が高い
        public var explainsByPrefix: Bool {
            switch self {
            case .done, .resend, .deleteExcess: return true
            case .retype, .unverifiable, .whitespaceAltered: return false
            }
        }
    }

    /// `protectedPrefixCount`: expected の先頭のうち**撃つ前から欄にあった値**の文字数(0 = 無い/不明)。
    /// 打鍵が落ちるのは撃った文字だけなので、その範囲の欠落は打鍵の落ちではない —— 欄の選択範囲を置き換えた
    /// 途中の読み(`hello world` の "hello" を選んで `X` → 一瞬 ` world`)を `.retype` にすると、欄を「hello  world」に壊す。
    /// 呼び手(ランナーの `performTypeReadback`・ホストの `StepExecutor+TypeClear`)が撃つ前の値の文字数を渡す
    public static func plan(expected: String, actual: String, protectedPrefixCount: Int = 0) -> Plan {
        if actual == expected { return .done }
        // **空白は a11y から読み返せない**(実測: 空白のみの値は「値なし」で返る/
        // 可視文字と混在していても空白の有無が読み返しに現れない欄がある)。
        // 前後の空白を除いて一致するなら、残った差分は「読めない空白」でしかありえないので、
        // 追送も delete も打たず検証を諦める——誤って追送すると同じ空白が毎周積まれて欄を壊す
        // (実測: 4周で12個の空白が入った)
        if expected.trimmingCharacters(in: .whitespacesAndNewlines)
            == actual.trimmingCharacters(in: .whitespacesAndNewlines) {
            // 読めない空白は「返ってこない」ので、欄が前後に空白を返しているのにそれが打った空白と違うなら加工
            if outerWhitespace(actual) != emptyOuterWhitespace, outerWhitespace(actual) != outerWhitespace(expected) {
                return .whitespaceAltered
            }
            return .unverifiable
        }
        // **語の間の空白が別の空白に化けた**(RN の iOS で `🙂 ok` → `🙂　ok`)= 空白の位置と数は同じで文字だけ違う。
        // 追送も delete も直せないので受理するが、欄が打った文字と違う値を持つ事実は言う
        if whitespaceFolded(expected) == whitespaceFolded(actual) { return .whitespaceAltered }
        if expected.hasPrefix(actual) { return .resend(String(expected.dropFirst(actual.count))) }
        if actual.hasPrefix(expected) { return .deleteExcess(actual.count - expected.count) }
        // **前方一致の後にしか置けない**: `hel` は `hello123` の部分列でもあり、先に見ると
        // 今自己修復できている「末尾の欠落 → 追送」を全文打ち直しに変えてしまう。
        // 落ちた文字が空白だけなら読めない空白(上の規則)と区別できないので諦める。ただし欄が空白を1つでも返しているなら読める欄
        if isSubsequenceDroppingVisibleCharacters(actual, of: expected, protectedPrefixCount: protectedPrefixCount) {
            return .retype
        }
        // **打った文字が撃つ前の値の前に入った**(`L3` に `x` で `xL3`)= 焦点を取り戻した後にカーソルが先頭へ戻った
        // (Compose の iOS の複数行。Cmd+↓ で末尾へ送るより後に戻ることがある)。文字は全部入っていて位置だけ違うので打ち直す。
        // 撃つ前の値の長さが分かるときだけ(分からなければ加工と区別できない)
        if protectedPrefixCount > 0, protectedPrefixCount < expected.count,
           actual == String(expected.dropFirst(protectedPrefixCount)) + String(expected.prefix(protectedPrefixCount)) {
            return .retype
        }
        return .unverifiable
    }

    /// 空白・改行を1文字ずつ半角空白に畳んだ文字列(数と位置は保つ)。畳んで一致するが元は違う = 空白の種類だけが化けた
    static func whitespaceFolded(_ text: String) -> String {
        String(text.map { $0.isWhitespace || $0.isNewline ? " " : $0 })
    }

    /// 前後の空白(先頭の連なり + 末尾の連なり)。全部空白の文字列は先頭側に数える
    static let emptyOuterWhitespace = "\u{1F}"

    static func outerWhitespace(_ text: String) -> String {
        let leading = String(text.prefix { $0.isWhitespace || $0.isNewline })
        let trailing = leading.count == text.count ? "" : String(text.reversed().prefix { $0.isWhitespace || $0.isNewline }.reversed())
        return leading + "\u{1F}" + trailing
    }

    /// 数字パッド(0-9 だけのキーボード)に無い文字(ASCII の 0-9 以外。全角数字・改行も含む)を出現順・重複なしで返す。空 = 無い。
    /// 人は画面のキーボードで打てない文字なので、呼び手(in-app の /type)が注記にする。合否には使わない
    public static func charactersOffDigitPad(_ text: String) -> String {
        var seen = Set<Character>()
        var out = ""
        for ch in text where !(ch.unicodeScalars.count == 1 && (0x30...0x39).contains(ch.unicodeScalars.first!.value)) {
            if seen.insert(ch).inserted { out.append(ch) }
        }
        return out
    }

    /// 1回の type で全文を打ち直す上限(ランナー・ホストの両消費者が共有)。
    /// **1 = 打ち直しても同じ形で欠けるなら、それは打鍵の落ちではなくアプリ側の加工**として受理する
    /// (数字だけ通す欄が英字を捨てる等)。上限が無いと加工する欄で「消す→打つ→同じ値」が停滞に達し、緑だった step が 422 になる。
    /// **上げない・形が違うときも超えない**: 重ねると RN の加工する欄の 8/12 が値を壊したまま ok になった(`123` → `12312`)。代償は同じ位置が2回続けて落ちる形の
    /// 見逃し(RN の iOS で 2/55。docs/open-issues.md)
    public static let maxRetypes = 1

    /// 上限まで打ち直した後の始末。**打ち直す前と同じ値へ戻ったときだけ**アプリ側の加工として受理する。
    /// 違う値は、まだ動いている(打ち直しの途中の値を 123 → 12 と読んだ)か壊れたかなので、**打鍵せずに読み直し**、止まっても違えば失敗する
    /// (重ねて打ち直すと加工する欄の値が壊れる)。`previous` は直前の周回の読み
    public enum RetypeEnd: Equatable { case accept, readAgain, fail }

    public static func retypeEnd(actual: String, previous: String?, beforeRetype: String?) -> RetypeEnd {
        if actual == beforeRetype { return .accept }
        return actual == previous ? .fail : .readAgain
    }

    /// 打ち直した後の値を `plan` が `.unverifiable` と読んだとき、受理してはいけないか。打ち直す前は部分列で説明できた値が
    /// 説明できなくなった = 消し切れず欄を壊した(`123` → `1233`)形で、加工ではない。読めない空白だけの差は受理のまま
    public static func retypeBrokeField(retypes: Int, expected: String, actual: String) -> Bool {
        retypes > 0 && expected.trimmingCharacters(in: .whitespacesAndNewlines)
            != actual.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// XCTest の木が返す `value` の上限(UTF-16 の単位数)。実測(iOS 27.2 の Simulator・xcuitest モード・UIKit の
    /// UITextField): `k`×600 → value 512 文字・`🙂`×300 → 256 文字(= 512 単位)。同じ欄を in-app の木で読むと 600 文字で、
    /// 同じ画面の label(echo)は切れない = value だけを XCTest が切る。fleetest のコードに 512 の上限は無い
    public static let xctestValueUTF16Limit = 512

    /// 読み返した値が XCTest の上限で切れた**だけ**か(上限ちょうどの長さで、目標の先頭と一致し、目標は上限より長い)。
    /// 真なら残りは木から読めない —— 前方一致の欠けとして追送すると、届いていた残りがもう一度入る
    /// (実測: `🙂`×300 で残りの 44 個が二重に入った)。上限の位置でサロゲートの対が割れた値は一致しないので今までどおり
    public static func valueCutAtXCTestLimit(expected: String, actual: String) -> Bool {
        actual.utf16.count == xctestValueUTF16Limit && expected.utf16.count > xctestValueUTF16Limit
            && expected.hasPrefix(actual)
    }

    /// 読み返しが目標にする値。**既定は `expected`(撃つ前の値 + 本文)**で、それが前方一致で説明できない
    /// ときだけ「撃った文字だけ」(`typedOnly`)を候補にする。ホスト(`StepExecutor.readbackTarget`)と
    /// XCUITest ランナー(`BridgeRouter.handleType`)が共有する = 同じ欄で判断が食い違わない。
    ///
    /// **なぜ要るか**: 空欄のヒント文字列を `value` に載せ `placeholder` を出さない欄では、撃つ前の値が
    /// 実在の内容ではないので `expected` が最初から偽になる(`単一行hello123`)。撃った文字だけの
    /// `actual` はヒント付きの `expected` の**部分列にもなる**ので、`expected` を目標に `.retype` へ
    /// 落とすと**ヒント文字列ごと欄へ打ち込む**。
    ///
    /// 順序(入れ替えないこと): ①`expected` が前方一致(.done/.resend/.deleteExcess)で説明できる →
    /// `expected`(撃つ前の値と本文が同じ欄で、追記が届かなかった失敗を `.done` に見せない)
    /// ②`typedOnly` が前方一致で説明できる → `typedOnly` ③`expected` が `.retype` → `expected`
    /// (撃つ前の値が実在で追記の途中が落ちた形 = `old`+`new` が `onew`)④`typedOnly` が `.retype` →
    /// `typedOnly` ⑤どちらでもない → `expected`(今までどおり諦める)。
    /// 呼び手が不可視文字を正規化してから渡す(このファイルは正規化を持たない)
    public static func readbackTarget(expected: String, typedOnly: String, actual: String,
                                      protectedPrefixCount: Int = 0) -> String {
        guard expected != typedOnly else { return expected }
        let byExpected = plan(expected: expected, actual: actual, protectedPrefixCount: protectedPrefixCount)
        if byExpected.explainsByPrefix { return expected }
        let byTypedOnly = plan(expected: typedOnly, actual: actual)
        if byTypedOnly.explainsByPrefix,
           !typedOnlyExcessIsPriorValue(expected: expected, typedOnly: typedOnly, actual: actual) {
            return typedOnly
        }
        if case .retype = byExpected { return expected }
        if case .retype = byTypedOnly { return typedOnly }
        if let replaced = selectionReplacedTarget(expected: expected, typedOnly: typedOnly, actual: actual) { return replaced }
        return expected
    }

    /// 欄の語を選択して打った(選択範囲が置き換わる)が、**撃った文字の後ろが欠けた**形(`hello world` の `hello` を選んで
    /// `ABCD` → `AB world`)の目標 `ABCD world`。`actual` = 撃った文字の先頭の一部 + 撃つ前の値の後ろ側(空でない)のとき、
    /// 撃った文字 + その後ろ側を返す(`.retype` で全文を打ち直せる)。当たらなければ nil。
    /// 先頭の一部は空でなく、撃った文字より短いこと(全部あれば `typedOnlyExcessIsPriorValue` の領分)
    static func selectionReplacedTarget(expected: String, typedOnly: String, actual: String) -> String? {
        guard !typedOnly.isEmpty, expected.hasSuffix(typedOnly) else { return nil }
        let prior = String(expected.dropLast(typedOnly.count))
        guard !prior.isEmpty else { return nil }
        var tail = prior.count
        while tail > 0 {
            let suffix = String(prior.suffix(tail))
            if actual.hasSuffix(suffix) {
                let head = String(actual.dropLast(suffix.count))
                if !head.isEmpty, head.count < typedOnly.count, typedOnly.hasPrefix(head) { return typedOnly + suffix }
            }
            tail -= 1
        }
        return nil
    }

    /// `actual` = 撃った文字 + 余り で、余りが撃つ前の値の後ろ側そのもの(`hello world` の先頭の語を選択して
    /// `ABCD` → `ABCD world`・カーソルが先頭で `Q` → `Qhello world`)のとき true。これを typedOnly の
    /// `.deleteExcess` で読むと、削除がカーソルから後ろ向きに撃った文字を消して欄を元に戻す(撃った文字を自分で消す)。
    /// 余りが撃った文字と同じなら二重入力と区別できないので false(従来どおり削除)。
    /// ヒント付きの空欄(撃つ前の値がヒント文字列)の二重入力は余りが撃った文字の繰り返しなので、ここに当たらない
    static func typedOnlyExcessIsPriorValue(expected: String, typedOnly: String, actual: String) -> Bool {
        guard !typedOnly.isEmpty, expected.hasSuffix(typedOnly), actual.hasPrefix(typedOnly) else { return false }
        let prior = String(expected.dropLast(typedOnly.count))
        let excess = String(actual.dropFirst(typedOnly.count))
        guard !prior.isEmpty, !excess.isEmpty, excess != typedOnly else { return false }
        return prior.hasSuffix(excess)
    }

    /// `actual` が `expected` の順序を保った真部分列で、落ちた文字に空白でないものが含まれるか。
    /// 空白だけが落ちた形も、`actual` の語の間に空白が残っていれば真(`foo bar baz` → `foobar baz` = この欄は空白を読み返せる)
    /// `protectedPrefixCount` 以内(expected の先頭 = 撃つ前から欄にあった値)の欠落があれば false
    public static func isSubsequenceDroppingVisibleCharacters(_ actual: String, of expected: String,
                                                              protectedPrefixCount: Int = 0) -> Bool {
        guard actual.count < expected.count else { return false }
        var dropped: [Character] = []
        var index = actual.startIndex
        var position = 0
        for ch in expected {
            if index < actual.endIndex, actual[index] == ch {
                index = actual.index(after: index)
            } else {
                if position < protectedPrefixCount { return false }
                dropped.append(ch)
            }
            position += 1
        }
        guard index == actual.endIndex else { return false }
        if dropped.contains(where: { !$0.isWhitespace && !$0.isNewline }) { return true }
        return actual.trimmingCharacters(in: .whitespacesAndNewlines).contains { $0.isWhitespace }
    }

    /// 読み返しの対象になる型(値がテキストとして読める要素)。ここに無い型は検証せず素通しする
    /// (**嘘の成功は潰したいが、値を持たない要素で必ず失敗する経路を作らない**)。
    /// 型は ElementInfo が先頭小文字に畳んだ後の名前
    public static func isTextInput(_ element: ElementInfo) -> Bool {
        ["textField", "secureTextField", "textView", "searchField"].contains(element.type)
    }

    /// 叩いた後の焦点が**別の入力欄にあると識別子で言えるか**(XCUITest ランナーの消去・伏せ字の追記の撃つ前の断り)。
    /// true は「叩いた要素が入力欄・焦点の identifier が空でなく叩いた欄と違う・それが木の別の入力欄の identifier」のときだけ。
    /// false に倒す形(断らない): 容器の ref(焦点は中の欄へ移る)・identifier の無い焦点・包みと中身の欄(枠が丸ごと収まり、深さも違う。
    /// 重なっただけの並びの欄は別の欄 = `FTRect.contains` の中心判定は使わない)
    public static func focusIsOnAnotherField(focusedIdentifier: String, tapped: ElementInfo,
                                             elements: [ElementInfo]) -> Bool {
        guard isTextInput(tapped), !focusedIdentifier.isEmpty, focusedIdentifier != tapped.identifier else { return false }
        let named = elements.filter { $0.ref != tapped.ref && isTextInput($0) && $0.identifier == focusedIdentifier }
        return !named.isEmpty && !named.contains { wraps(tapped, $0) || wraps($0, tapped) }
    }

    /// 叩いた後の焦点が**叩く前に持っていた別の欄のまま**と言えるか。前の欄が送りで画面の外へ出て木に無いと
    /// `focusIsOnAnotherField` では言えず、枠の比較は送りで動いただけでも「移った」になる(SwiftUI の Form・横向き)。
    /// 比べるのは identifier と型だけ。叩いた点を含む枠(包みと中身の欄)・identifier の無い焦点は言わない
    public static func focusStayedOnPriorField(before: (identifier: String, type: UInt), now: (identifier: String, type: UInt),
                                               focusCoversTap: Bool, tapped: ElementInfo) -> Bool {
        isTextInput(tapped) && !focusCoversTap && !before.identifier.isEmpty && before == now
            && now.identifier != tapped.identifier
    }

    /// 直近の読みで、叩く欄とは別の名指しできる入力欄が焦点を持っていたか(true の回だけ、叩いた後の焦点をライブで確かめてから打つ)
    public static func anotherInputHadFocus(tapped: ElementInfo, elements: [ElementInfo]) -> Bool {
        elements.contains {
            $0.focused == true && focusIsOnAnotherField(focusedIdentifier: $0.identifier ?? "", tapped: tapped,
                                                        elements: elements)
        }
    }

    /// 打つ前に焦点を持っていた**別の**入力欄が、打った文字ぶん増えているか(増えていればその欄)。対象が木から消えて
    /// 読み返せない回の、打鍵がそちらへ入ったことの裏付け。伏せ字の欄は中身を照合できないので長さだけで見る
    public static func priorFocusedInputThatReceived(_ target: ElementInfo, typed: String, before: [ElementInfo],
                                                     after: [ElementInfo]) -> ElementInfo? {
        guard !typed.isEmpty,
              let was = before.first(where: { $0.focused == true && isTextInput($0) && !isTargetField($0, target: target) })
        else { return nil }
        let now = after.filter { element in
            guard isTextInput(element) else { return false }
            if let identifier = was.identifier, !identifier.isEmpty { return element.identifier == identifier }
            return (element.identifier ?? "").isEmpty && element.type == was.type && element.frame == was.frame
        }
        guard now.count == 1, let field = now.first else { return nil }
        let old = normalizedValue(of: was), new = normalizedValue(of: field)
        guard new.count - old.count >= typed.count, isMaskedInput(was) || new.contains(typed) else { return nil }
        return field
    }

    /// 伏せ字の欄への打鍵の後、欄も焦点の要素も読めなかった回に測定の注記へ足す事実(読めた回は空)
    public static func secureTypeUncheckedSuffix(fieldAfter: Int?, focusRead: Bool) -> String {
        guard fieldAfter == nil, !focusRead else { return "" }
        return "; neither the field nor the focused element could be read after typing, so whether the text arrived was not checked"
    }

    private static func wraps(_ outer: ElementInfo, _ inner: ElementInfo) -> Bool {
        let o = outer.frame, i = inner.frame
        return outer.depth < inner.depth && i.x >= o.x && i.y >= o.y
            && i.x + i.width <= o.x + o.width && i.y + i.height <= o.y + o.height
    }

    /// **叩いて焦点を取り戻したあと、カーソルを末尾へ送ってから打つ・消す対象か**(複数行の欄で、値が既にあるもの)。
    /// 複数行かは型(textView)か値の改行で見る(Flutter iOS の複数行は XCUITest の木で textField)。
    /// Compose Multiplatform(iOS)の複数行は、焦点を取り戻すとカーソルが先頭へ戻り、叩く位置(右端でも)を変えても動かない
    /// (実測 E2EX-CMP: `type(欄,"L3"); type(別の欄,"p"); type(欄,"x")` が `xL3`・右端を2回叩いて `y` も `yL3`)。
    /// 打ち足しが先頭へ入り(読み返しは文字の集合しか見ず通る)、clearInput は先頭への delete が空振りして4周で不発になった。
    /// Cmd+↓ は文書の末尾へ動かす(同じ実測で `L3y`)。1行の欄へは送らない(Web の number・候補の出る欄は下向きのキーで値や候補が動く)。途中へ入った回は `landedInsideLine` が言う
    public static func needsCursorAtEndAfterRefocus(_ element: ElementInfo) -> Bool {
        let value = normalizedValue(of: element)
        return !value.isEmpty && !isMaskedInput(element) && (element.type == "textView" || holdsLineBreak([value]))
    }

    /// 末尾へ打ち足したはずの文字が、前の値の**途中の行か先頭**へそのまま入ったか(`a\nb\nc` に `x` で `a\nbx\nc`)。
    /// 途中は、後ろに残った分に「改行とその先の文字」があるときだけ言う —— 単位を後ろに付け直す欄(`100円` に `5` で `1005円`)と、
    /// 見えない末尾の改行を値に含める欄(`abc\n` に `x` で `abcx\n`)は、正しく打っても同じ形になる。
    /// 先頭は `headIsRetyped`(= `plan` が打ち直す1行の本文。途中とも読める `1\n2` に `1` で `11\n2` も含む)なら言わない。
    /// 値が XCTest の上限で切れた読みは切った形どうしで比べ、`plan` が先頭と読めないので先頭も言う。
    /// 呼び手はカーソルを末尾へ送った回だけ聞く(書き手が途中へ打つ操作を落とさない)
    public static func landedBeforeEnd(prior: String, typed: String, actual: String, headIsRetyped: Bool) -> Bool {
        let isCut = actual.utf16.count == xctestValueUTF16Limit && (prior + typed).utf16.count > xctestValueUTF16Limit
        func read(_ value: String) -> String { isCut ? String(decoding: value.utf16.prefix(xctestValueUTF16Limit), as: UTF16.self) : value }
        guard !typed.isEmpty, actual != read(prior + typed),
              let lastText = prior.lastIndex(where: { !$0.isNewline }) else { return false }
        // 末尾の見えない改行の前 = その欄の本当の末尾(本文が前の値の繰り返しだと、先頭・途中とも読める)
        if let last = prior.last, last.isNewline, actual == read(prior.dropLast() + typed + String(last)) { return false }
        if actual == read(typed + prior) { return isCut || !headIsRetyped }
        guard let lastBreak = prior[..<lastText].lastIndex(where: \.isNewline) else { return false }
        return prior.indices.contains { at in
            at > prior.startIndex && at <= lastBreak && actual == read(prior[..<at] + typed + prior[at...])
        }
    }

    /// 打った文字のうち値に残る分。1行の欄では末尾の改行1つは Return キーで、値に残らない(複数行の欄と、途中にも改行のある形は除かない)
    public static func withoutReturnKey(_ typed: String, in target: ElementInfo) -> String {
        guard target.type != "textView", typed.last?.isNewline == true, !typed.dropLast().contains(where: \.isNewline) else { return typed }
        return String(typed.dropLast())
    }

    /// 本文を入れ切った後に Return だけ打てなかった回を、失敗でなく注記で返してよいか。欄から欄へ移りながら入れた後に、アプリが前面のまま
    /// どこからも焦点を外した回だけ(落ちた・焦点を読めなかった回は、送信されたかが言えないので失敗)
    public static func excusesUnsentReturn(note: String?, focusIsAbsent: Bool, appIsInFront: Bool) -> Bool {
        note?.contains(carriedOnNote) == true && focusIsAbsent && appIsInFront
    }

    /// in-app ブリッジが Return を**送った後**の待ちで時間切れになったときの失敗文(504)
    public static func busyAfterReturnMessage(textTyped: Bool, lineBreakPending: Bool) -> String {
        "the Return key was already sent" + (textTyped ? " and the text is already in the field" : "")
            + ", but the app's main thread was busy or blocked afterwards"
            + (lineBreakPending ? "; the line break for the multi-line field may have gone in or may still go in once the main thread frees up" : "")
            + ". Not re-sent so the app does not receive it twice — check the screen before typing or pressing Enter again"
    }

    /// 1行の欄へ末尾に打ち足したはずの文字が、前の値の**途中**へそのまま入ったか(長い値の中心を叩くと、そこにカーソルが立つ)。
    /// 数字の後ろに単位か小数だけが残る形(`100円` に `5` で `1005円`)と、後ろに残った分が記号だけの形は、欄が付け直した飾りと見分けられないので言わない。
    /// 呼び手は、自分で欄を叩いてから打った回だけ聞く(書き手が途中へ打つ操作を落とさない)
    public static func landedInsideLine(prior: String, typed: String, actual: String) -> Bool {
        guard !typed.isEmpty, actual.count == prior.count + typed.count, actual != prior + typed, actual != typed + prior,
              !holdsLineBreak([prior, typed]) else { return false }
        let split = prior.indices.dropFirst().first { actual == prior[..<$0] + typed + prior[$0...] }
        guard let split else { return false }
        let left = prior[split...]
        if !left.contains(where: { $0.isLetter || $0.isNumber }) { return false }
        let isAmount = typed.allSatisfy { !$0.isLetter } && prior[prior.index(before: split)].isNumber
        return !isAmount || left.contains(where: \.isNumber) && left.first != "."
    }

    /// `landedInsideLine` のときの失敗文
    public static let landedInsideLineMessage = "the text went into the middle of the field's existing content instead of after it."
        + " It was already typed: clear the field before typing again, or type the whole text at once"

    /// 1行の欄へ末尾に打ち足したはずの文字が、前の値の**途中の一続きと入れ替わった**か(`qrst uvwx abcd` に `de` で `qrst de abcd`)。
    /// 言わない形 = 欄の加工・書式と見分けられないもの: 残りが金額の小数・単位だけ(`landedInsideLine` と同じ)・消えたのが同じ文字の並び
    /// (`2026/MM/DD` の `MM`・`0000`)か1文字(`2026/月/日`)。先頭の語が消えた形(先頭に残りが無い)も言わない。
    /// 呼び手は、自分で欄を叩いてから打った回だけ聞く(書き手が語を選んで置き換える操作は同じ形になる)
    public static func replacedInsideLine(prior: String, typed: String, actual: String) -> Bool {
        let rest = actual.count - typed.count
        guard !typed.isEmpty, rest >= 2, rest < prior.count, !actual.hasPrefix(prior), !holdsLineBreak([prior, typed]) else { return false }
        func isText(_ character: Character) -> Bool { character.isLetter || character.isNumber }
        // 打った文字と前の値が重なると切り方が複数ある(`aab` の中の `a`)。どの切り方でも言えるときだけ言う
        let cuts: [(removed: Substring, left: Substring)] = (1..<rest).compactMap { head in
            let left = prior.suffix(rest - head)
            guard actual == prior.prefix(head) + typed + left else { return nil }
            return (prior.dropFirst(head).dropLast(left.count), left)
        }
        return !cuts.isEmpty && cuts.allSatisfy { removed, left in
            guard Set(removed.filter(isText)).count > 1, left.contains(where: isText) else { return false }
            let isAmount = !typed.contains(where: \.isLetter) && !removed.contains(where: \.isLetter)
            return !isAmount || left.contains(where: \.isNumber) && left.first != "." && left.first != ","
        }
    }

    /// `replacedInsideLine` のときの失敗文
    public static let replacedInsideLineMessage = "the text replaced part of the field's existing content instead of going in after it."
        + " It was already typed: clear the field before typing again, or type the whole text at once"

    /// どれかに改行がある = 1行の欄には無い形なので、型が textField でも複数行の欄として扱える
    public static func holdsLineBreak(_ values: [String]) -> Bool {
        values.contains { $0.contains(where: \.isNewline) }
    }

    /// `values` = [消し残り, 消す前の値…]。残りが消す前の値の**末尾の一部**か = 削除がカーソルの手前だけを消した
    public static func leftAfterCursor(_ values: [String]) -> Bool {
        guard let left = values.first, !left.isEmpty else { return false }
        return values.dropFirst().contains { $0.count > left.count && $0.hasSuffix(left) }
    }

    /// secure 欄(パスワード等)か。**この型だけは読み返しの材料に使ってはいけない** ——
    /// 中身は常に伏せ字(`•`)でしか読めず、`•` は本文とは無関係な記号なので、`expected`
    /// (= 入力前の値 + 送る本文)へ混ぜると `plan` が「•」を実際の1文字として resend し、
    /// 欄へ literal な bullet 文字を打ち込む(実害: `abc`→再フォーカス→`XY` が
    /// `XY••XY` になった。Android の `InputInjector.applied` はマスク欄を長さ一致だけで見て
    /// 同じ事故を避けている——`TypeReadbackReformatJavaSyncTests` 参照)。
    /// 呼び手は secure 欄では読み返しループそのものへ入らないこと(`app.typeText` を1回だけ送る)
    public static func isMaskedInput(_ element: ElementInfo) -> Bool {
        element.type == "secureTextField"
    }

    /// スナップショット中の対象要素の値(placeholder 表示・未入力は空文字)。
    /// nil = 検証不能。対象が見つからないだけでなく、**候補が複数あるときも nil**
    /// (別の空欄を「入っていない」と誤読して追送すると、本当のフォーカス欄へ二重入力する。
    /// 曖昧なら検証を諦める側に倒す)。
    /// **nil と空文字を混ぜないこと** —— 空文字として扱うと「1文字も入っていない」と読んで
    /// 全文を打ち直し、二重入力になる。
    /// 突き合わせは identifier 優先(キーボードの出現で frame は動く)、無ければ frame 一致
    public static func value(of target: ElementInfo, in elements: [ElementInfo]) -> String? {
        let matches = elements.filter { sameField(target, $0) }
        guard matches.count == 1, let match = matches.first else { return nil }
        return normalizedValue(of: match)
    }

    /// 読み返しの突き合わせ。id の無い入力欄は枠で引き、**入力欄だけを候補にする**
    /// (Flutter は同じ枠に id 付きの other が重なる。数えると複数候補 = 検証不能になる)
    static func sameField(_ target: ElementInfo, _ element: ElementInfo) -> Bool {
        if let identifier = target.identifier, !identifier.isEmpty { return element.identifier == identifier }
        return element.frame == target.frame && (!isTextInput(target) || isTextInput(element))
    }

    /// GET /snapshot で焦点を持っていた欄を、次の /type が押し直さずに打てる欄として渡すか。
    /// キーボードがまだ画面に無い回は、直前の /clear が押して焦点を移した欄(`cleared`)だけ渡す = キーボードが出るのが遅い端末で、
    /// 出る前の木を読むたびに押し直して編集メニューを出していた(実機 iPhone 13・CMP・かなのキーボードで毎回)
    public static func carriesFocusToTheNextType(focused: ElementInfo, keyboardOnScreen: Bool, cleared: ElementInfo?) -> Bool {
        keyboardOnScreen || cleared.map { $0.type == focused.type && sameField($0, focused) } == true
    }

    /// `leftTheTree` のときの注記(ランナーの応答と StepNote が共有)
    public static let targetLeftTreeNote = "the target is no longer in the screen tree after typing (it may have moved out of view,"
        + " e.g. pushed up by the keyboard), so whether the text went in was not read back\n"
        + "to check, bring the field back into view (hideKeyboard / rotate back) and read it with valueIs / valueContains"

    /// 欄が打つ前の位置に無く、焦点の欄でも打った文字を確かめられなかったときの注記(ランナーの応答)。動いたのか画面が替わったのかは区別できない
    public static let targetMovedNote = "the field was no longer where it was before typing (it moved, or the app changed the screen),"
        + " and the typed text could not be confirmed; not re-sent\nto check, read the field with valueIs / valueContains"

    /// 空と読めた欄を消さずに打ち、読み返せなかった回の注記(ランナーの応答)
    public static let leftoverUncheckedNote = "the field read as empty, so it was not cleared before typing, and it could not be read"
        + " afterwards — whether other content (such as spaces) was left in it was not checked"

    /// 焦点の欄 `focused` を、枠が動いて引けなくなった id の無い欄 `target` の移動先と見てよいか。id のある対象は id で引けるので対象外。
    /// 同じ型・大きさ・横位置の id の無い入力欄で、**打つ前の木にその形の欄が対象のほかに無い**こと(桁ごとに欄が分かれた確認コードは
    /// 打つと焦点が次の欄へ移る。取り違えると別の欄を読んで「入った」と言う)
    static func isMovedField(_ target: ElementInfo, _ focused: ElementInfo, before: [ElementInfo]) -> Bool {
        guard (target.identifier ?? "").isEmpty, isTextInput(target), isTextInput(focused), !isMaskedInput(focused),
              sameShape(focused, target), abs(focused.frame.x - target.frame.x) <= 1 else { return false }
        return !before.contains { sameShape($0, target) && $0.frame != target.frame }
    }

    private static func sameShape(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        (a.identifier ?? "").isEmpty && a.type == b.type
            && abs(a.frame.width - b.frame.width) <= 1 && abs(a.frame.height - b.frame.height) <= 1
    }

    /// 打った後に、対象が木から居なくなったか(読み返せなかった理由の事実)。id の無い入力欄(包みの中の欄)は枠が動くと引けないので、
    /// 入力欄が木に1つも無いときだけ居なくなったと言う(Flutter の横向きはキーボードが一覧を高さ 0 まで縮める)。
    /// 押し上げで欄が木の外へ出た形・一覧へ切り替わった形・自動送信された形は区別できないので、呼び手は赤にせず事実(居なくなった)だけ言う
    public static func leftTheTree(_ target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard let identifier = target.identifier, !identifier.isEmpty else {
            return isTextInput(target) && !elements.contains(where: isTextInput)
        }
        return !elements.contains { $0.identifier == identifier }
    }

    /// 消さずに打つ本文の上限(UTF-16)。木の value の上限の半分 = 前の中身と合わせても切れず、打つ・消す・1回打ち直すがホストの待ちに収まる
    public static let leftoverCheckTextLimit = xctestValueUTF16Limit / 2

    /// 消さずに打ち、打った後の読み返しで前の中身の有無を確かめてよい本文か(DR-375)。末尾の改行1つは読み返しの後に別に送るので除いて見る。
    /// 途中の改行(読み返さない)・空白だけ(値に出ない)・長い本文は確かめられない
    public static func canCheckLeftoverAfterTyping(_ text: String) -> Bool {
        let body = text.hasSuffix("\n") ? String(text.dropLast()) : text
        return !body.contains(where: \.isNewline) && !body.allSatisfy(\.isWhitespace) && body.utf16.count <= leftoverCheckTextLimit
    }

    /// `target` が入力欄で、`elements` の中で1つに決まり、空と読めるか(伏せ字は値から空を読めないので false)。
    /// 空の読みは「空白だけ」と「placeholder と同じ文字列が入っている」を含む = 打った後に `holdsLeftover` で確かめる
    public static func readsEmpty(_ target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        isTextInput(target) && !isMaskedInput(target) && value(of: target, in: elements) == ""
    }

    /// 値を末尾から全部消すのに要る delete の本数。**見た目の文字数で数えない** —— iOS はタイ語などの結合文字を1つずつ消す
    /// (`กี่` は見た目1文字・3本。足りないと前の中身が残ったまま打ち直す)。絵文字は国旗・肌色・家族の合成でも1本で消える
    /// (余りの delete は空の行を消しうる)。どちらも SwiftUI・CMP・Flutter・RN で実測
    public static func deletesToEmpty(_ value: String) -> Int {
        value.reduce(0) { count, character in
            let isEmoji = character.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
            return count + (isEmoji ? 1 : character.unicodeScalars.count)
        }
    }

    /// 空と読めた欄へ `typed` を打った後の値 `actual` に、打つ前からの中身が見えるか。空の読みに隠れるのは空白と placeholder と同じ文字列だけで、
    /// 打つと一緒に読めるようになる(`   abc`。SwiftUI・CMP・Flutter・RN・UIKit の検索欄・WebView で実測)。それ以外の余り(`$100.00`)はアプリの整形なので false。
    /// 打鍵が欠けた・大文字にされた回(`   ab`・`SEARCHABC`)でも見えるよう、本文を含まない値は端だけで見る
    /// `whitespaceWasReadable` = 空白だけの値が打つ前に読める欄(`whitespaceOnlyValueIsReadable`)。空と読めた時点で空白は無かったので、
    /// 本文がそろっていて前後に空白が増えただけなら、アプリが足したもの。欠け・大文字化が重なった値は `plan` が説明できず注記なしで通すので、ここで拾う
    public static func holdsLeftover(typed: String, actual: String, placeholder: String?, whitespaceWasReadable: Bool) -> Bool {
        guard actual != typed, !typed.hasPrefix(actual) else { return false }
        let hint = (placeholder ?? "").lowercased()
        // placeholder が空白だけの欄では、同じ空白が中身でも空と読める = 足された空白と見分けられない
        if whitespaceWasReadable, hint.isEmpty || !hint.allSatisfy(\.isWhitespace),
           actual.trimmingCharacters(in: .whitespaces) == typed.trimmingCharacters(in: .whitespaces) { return false }
        if let range = actual.range(of: typed) {
            let rest = String(actual[..<range.lowerBound] + actual[range.upperBound...])
            if rest.allSatisfy(\.isWhitespace) || rest.lowercased() == hint { return true }
        }
        // 本文自身の端の空白より多いか(` abc` → `    ABC`)
        func edge(_ text: some Sequence<Character>) -> Int { text.prefix(while: \.isWhitespace).count }
        if edge(actual) > edge(typed) || edge(actual.reversed()) > edge(typed.reversed()) { return true }
        return !hint.isEmpty && actual.lowercased().hasPrefix(hint) && !typed.lowercased().hasPrefix(hint)
    }

    /// XCUITest で、空白だけの値がそのまま読める欄か(iOS 27.3 の Simulator で `"   "`・全角空白を入れて実測)。UIKit の本物の欄
    /// (SwiftUI・RN も実体はこれ)・Flutter・WebView は読め、CMP は空と同じ nil になる。ほかの自前描画・不明は読めない側に倒す
    public static func whitespaceOnlyValueIsReadable(axClass: String?, renderer: @autoclosure () -> String?) -> Bool {
        if let axClass, ["UITextField", "UITextView", "UISearchTextField", "UISearchBarTextField"].contains(axClass) { return true }
        return ["flutter", "web"].contains(renderer() ?? "")
    }

    /// 値の正規化(nil・placeholder と同値は「未入力」= 空文字)
    public static func normalizedValue(of element: ElementInfo) -> String {
        guard let value = element.value, !value.isEmpty else { return "" }
        if let placeholder = element.placeholder, value == placeholder { return "" }
        return value
    }

    /// `element` が打った対象そのものか。id を持つ容器(Flutter の `other id=…`)を狙った type では、同じ枠の id の無い入力欄が
    /// 対象の実体なので「別の欄」と数えない(同じ枠だけ。容器の中の別の欄は別の欄のまま)
    static func isTargetField(_ element: ElementInfo, target: ElementInfo) -> Bool {
        if let identifier = target.identifier, !identifier.isEmpty {
            if element.identifier == identifier { return true }
            return (element.identifier ?? "").isEmpty && isTextInput(element) && element.frame == target.frame
        }
        return element.frame == target.frame
    }

    /// identifier の無い欄どうしが同じ欄か(型 + frame)。**placeholder が食い違えば別の欄** —— 焦点のタップで画面が送られると、
    /// 前の欄の居た枠に次の欄が来る(実測 E2EX-Flutter「入力の種類」: 「姓」の枠に空の「名」が来て「別の欄まで消えた」と言った)
    public static func sameUnidentifiedInput(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        guard (b.identifier ?? "").isEmpty, a.type == b.type, a.frame == b.frame else { return false }
        if let was = a.placeholder, let now = b.placeholder, was != now { return false }
        return true
    }

    /// 打った後の欄が**打つ前の値のまま**(全文が欠けた)とき、**別の入力欄の値が変わったか**(変わった欄を返す)。
    /// 変わっていれば打鍵は別の欄へ入った(打つ前のタップが別の欄に当たった)ので、`screenChangedOutsideField` より先に見る ——
    /// 入力欄の変化を「アプリが消費した」と読むと、別の欄へ入った文字を受理して緑にする(実測 E2E-CMP S0040 の xcuitest:
    /// replace の "xyz" がパスワード欄へ入り、置き換えは成功と返った)。突き合わせは identifier、無ければ `sameUnidentifiedInput`。
    /// 打つ前の木に無い欄は比べない(新しく出た欄を「変わった」と言わない)
    public static func otherInputThatChanged(_ field: ElementInfo, before: [ElementInfo],
                                             after: [ElementInfo]) -> ElementInfo? {
        func isField(_ element: ElementInfo) -> Bool { isTargetField(element, target: field) }
        func same(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
            if let identifier = a.identifier, !identifier.isEmpty { return b.identifier == identifier }
            return sameUnidentifiedInput(a, b)
        }
        let inputsBefore = before.filter { isTextInput($0) && !isField($0) }
        return after.first { now in
            guard isTextInput(now), !isField(now) else { return false }
            let earlier = inputsBefore.filter { same($0, now) }
            guard earlier.count == 1, let was = earlier.first else { return false }
            return normalizedValue(of: was) != normalizedValue(of: now)
        }
    }

    /// 欄に入らなかった残りが、続く入力欄へ移ったか。`.whole` = 残りが全部ある / `.partly` = すぐ次の欄(値)までは続きだが、残りが足りない
    public enum CarriedText {
        case whole
        case partly(ElementInfo)
    }

    /// 打った文字の先頭だけが欄にあり、残りが**木の並びで続く入力欄へ順に**入っているか(1文字ごとにアプリが焦点を次の欄へ進める確認コード)。
    /// 欄の値だけ見ると「残りが欠けた」と同じ形で、追送すると打ち終えた欄を壊す。nil = そう言えない(追送してよい)。
    /// 続く欄が打つ前と同じ値の回(同じコードの打ち直し)は、2つ以上の欄が残りと一致したときだけ認める(1つだけの一致は偶然と見分けられない)。
    /// 打つ前から値のあった欄は、値の前か後ろに増えた分が残りの続きなら入ったと読む(1文字に切り詰めない欄の打ち直し: `2` → `26`)。
    /// 1行の欄では、打った文字の末尾の改行1つ(= Return キー。値に残らない)を除いて比べる
    public static func carriedIntoFollowingFields(_ target: ElementInfo, expected: String, typed: String,
                                                  before: [ElementInfo], after: [ElementInfo]) -> CarriedText? {
        let body = withoutReturnKey(typed, in: target)
        let expected = body != typed && expected.last?.isNewline == true ? String(expected.dropLast()) : expected
        let typed = body
        guard isTextInput(target), !isMaskedInput(target), let held = value(of: target, in: after), !held.isEmpty,
              let goal = [expected, typed].first(where: {
                  $0.hasPrefix(held) && $0.count > held.count && $0.count - held.count < typed.count
              }),
              let index = after.firstIndex(where: { sameField(target, $0) }) else { return nil }
        /// 打つ前の値(同じ欄が1つに決まらなければ nil)
        func priorValue(_ field: ElementInfo) -> String? {
            let earlier = before.filter {
                guard isTextInput($0) else { return false }
                if let identifier = field.identifier, !identifier.isEmpty { return $0.identifier == identifier }
                return sameUnidentifiedInput(field, $0)
            }
            return earlier.count == 1 ? normalizedValue(of: earlier[0]) : nil
        }
        var rest = goal.dropFirst(held.count)
        var last: ElementInfo?
        var used = 0
        var changed = false
        for field in after[after.index(after: index)...] where isTextInput(field) {
            let value = normalizedValue(of: field)
            guard !isMaskedInput(field), !value.isEmpty else { break }
            let prior = priorValue(field)
            let gained: [String] = rest.hasPrefix(value) ? [value] : prior.map { prior -> [String] in
                guard !prior.isEmpty, value.count > prior.count else { return [] }
                return [value.hasPrefix(prior) ? String(value.dropFirst(prior.count)) : nil,
                        value.hasSuffix(prior) ? String(value.dropLast(prior.count)) : nil].compactMap { $0 }
            } ?? []
            guard let arrived = gained.first(where: { rest.hasPrefix($0) }) else { break }
            rest = rest.dropFirst(arrived.count)
            last = field
            used += 1
            if let prior, prior != value { changed = true }
            if rest.isEmpty { return changed || used >= 2 ? .whole : nil }
        }
        guard changed, let last else { return nil }
        return .partly(last)
    }

    /// `.whole` のときの注記(ランナーの応答と StepNote が共有。MCP はこの文で見分ける)
    public static let carriedOnNote = "the app moved the focus on while typing, so the field holds only the first part"
        + " and the rest went into the fields after it, in order"

    /// `.partly` のときの失敗文
    public static func carriedPartlyMessage(_ last: ElementInfo) -> String {
        let name = last.identifier.map { "#\($0)" } ?? last.label.map { "\"\($0)\"" } ?? last.type
        return "the app moved the focus on while typing, and only part of the text is in the field and the fields after it"
            + " (matched up to \(name)); not re-sent so the fields do not receive it twice"
    }

    /// 打った後の欄が**打つ前の値のまま**(全文が欠けた)とき、**欄の外の画面が変わったか**。
    /// 値だけでは「打鍵が丸ごと落ちた」と「届いてアプリが消費した」(6 桁そろうと送信して欄を空にする
    /// OTP 欄 = E2EY の PIN と OTP)を区別できず、後者で追送すると**アプリへ二度目の入力**になる(送信の二重実行)。
    /// 変わっていれば後者として追送しない。比べるのは欄以外の要素の (型, ラベル, 値) の多重集合だけ
    /// (枠は見ない = キーボードで押し上げられた配置換えを反応と数えない)。欄は `value(of:in:)` と同じ規則で除く
    public static func screenChangedOutsideField(_ field: ElementInfo, before: [ElementInfo],
                                                 after: [ElementInfo]) -> Bool {
        func isField(_ element: ElementInfo) -> Bool { isTargetField(element, target: field) }
        func signature(_ elements: [ElementInfo]) -> [String: Int] {
            elements.filter { !isField($0) }.reduce(into: [:]) { counts, element in
                counts["\(element.type)\u{1F}\(element.label ?? "")\u{1F}\(element.value ?? "")", default: 0] += 1
            }
        }
        return signature(before) != signature(after)
    }
}

/// /clear の削除を分けて送る単位と打ち切り予算(ランナーが使う純粋関数。ホストの待ちは `BridgeClient.clearAllowance`)。
/// 全文字ぶんの delete を1回の typeText で送ると、その間は打ち切り予算を一度も見られず、長文でホストの待ち(20 秒)を超える。
/// **削除も /type と同じ約 18〜28ms/字**(実測は `BridgeClient.typeSecondsPerCharacter`)なので、1チャンク 100 字 = 約 2〜3 秒に区切り、
/// チャンクの間で予算を見る。**尽きたとき**: 以降の delete を送らず、残りの文字数つきの 422(ランナーの「could not empty the field」)
public enum ClearChunking {
    /// 1回の typeText で送る delete の本数。根拠: 約 28ms/字 × 100 = 約 2.8 秒(1チャンクが数秒以内)
    public static let charactersPerChunk = 100
    /// ホストの待ち(`BridgeClient.clearAllowance`)が字数に足す秒/字。ランナーの予算(`budgetSeconds`)はこれより小さく取る
    public static let hostSecondsPerCharacter: Double = 0.05
    /// ランナーの打ち切り予算が字数に足す秒/字。根拠: 実測の上限 28ms/字に余裕を足した値で、ホストの 0.05 より小さい
    /// (ランナーが先に諦めて理由つきで返す。ホストの時間切れ = 何が起きたか分からない失敗にしない)
    public static let runnerSecondsPerCharacter: Double = 0.04

    /// `count` 本の delete を `charactersPerChunk` ずつの本数に分ける(0 以下は空)
    public static func chunks(for count: Int) -> [Int] {
        guard count > 0 else { return [] }
        var remaining = count
        var out: [Int] = []
        while remaining > 0 {
            let n = min(remaining, charactersPerChunk)
            out.append(n)
            remaining -= n
        }
        return out
    }

    /// 打ち切り予算(秒)。短い欄は固定の床(`floor`)、長文は字数に比例して伸ばす
    public static func budgetSeconds(floor: Double, characters: Int) -> Double {
        max(floor, Double(max(characters, 0)) * runnerSecondsPerCharacter)
    }
}
