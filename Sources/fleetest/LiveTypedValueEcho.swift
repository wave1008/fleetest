// ライブ操作の入力(type)の値を操作記録へ残してよいかの判定(純粋関数。DR-314)。
//
// **欄の型では決めない**: パスワード欄は型に出ないことがある(CMP の iOS は両方 textView・Flutter の in-app は textField)。
// 決め手は**入力の後の木で、その欄の値に打った文字が平文で載ったか**(マスクされた欄の値はどの経路でも伏せ字 `•••` =
// E2E の 5 フレームワーク × iOS(XCUITest・in-app)/ Android の 12 通りで実測)。
// 守ること:
// - **入力欄の型の要素の value だけを見る**(他の要素の label・value は見ない = 打った文字を平文で表示する確認用の文字がある)。
//   secureTextField と申告された欄は値に関わらず伏せる。**既知の抜け道**: 「表示」ボタンで平文にした欄は型も値も普通の欄と
//   同じになる(SwiftUI は SecureField が TextField に替わる)ので残る = 画面に平文で出た値は残してよいとする(DR-314)
// - **焦点の申告がある木では、焦点のある入力欄だけ**と比べる(type は焦点の欄へ打つ。申告が無い木だけ全部の入力欄を見る)
// - **操作の前の木の同じ欄と比べ、「前の値 + 打った文字」になったときだけ**残す(木が古いまま返ると前と同じ値 =
//   別の欄に前から載っていた文字を取り違えない。CMP の Android で操作直後の木が古いことがあった)
// - 前後どちらかの値に伏せ字(`•` `●`)が混ざる欄は伏せる(最後の1文字だけ平文で見せるパスワード欄の値に備える)。
//   **欄の値が打った1文字だけになった回も伏せる** —— そのパスワード欄の1文字目は伏せ字が混ざらず平文の欄と見分けられない
//   (PIN・OTP の1桁ずつの欄は毎回この形。Emulator の4アプリでは1文字目も `•` で来たが、機種・設定の差を判定の前提にしない)
// - 判定できなければ伏せる(前の木が無い・欄を引き当てられない・値が読めない)
import FTCore

enum LiveTypedValueEcho {

    /// 平文の値を持ちうる入力欄の型(ブリッジの型語彙。secureTextField は入れない)
    static let plainInputTypes: Set<String> = ["textField", "textView", "searchField"]

    /// 枠で欄を引き当てるときの許容[pt/px]。木の枠は 120.30000000000001 のような値で来るので、同じ位置の揺れだけを吸う
    /// (キーボードの出入りで欄が動いた回は引き当てない = 伏せる側)
    static let frameTolerance: Double = 1

    /// 伏せ字に使われる文字(iOS・Android とも U+2022。● は一部の部品)
    static let maskCharacters: Set<Character> = ["\u{2022}", "\u{25CF}"]

    /// type の actionResult に載せる step。判定できなければ `reread` で木を1回だけ読み直す(前後の木が揃っているときだけ)
    static func resolvedStep(_ pending: LiveTypedResultPending, after: SnapshotResponse?,
                             reread: () async -> SnapshotResponse?) async -> FlowStep {
        var visible = isVisibleAsPlainText(typed: pending.text, before: pending.before, after: after)
        if !visible, after != nil, pending.before != nil {
            visible = isVisibleAsPlainText(typed: pending.text, before: pending.before, after: await reread())
        }
        return visible ? LiveOperationDSL.revealingTypedValue(pending.maskedStep, text: pending.text) : pending.maskedStep
    }

    static func isVisibleAsPlainText(typed: String, before: SnapshotResponse?, after: SnapshotResponse?) -> Bool {
        guard !typed.isEmpty, let before, let after else { return false }
        let inputs = after.elements.filter { plainInputTypes.contains($0.type) }
        let focused = after.elements.filter { $0.focused == true }
        // 焦点の申告がある木で、焦点が入力欄でない(secure 欄など)なら、他の入力欄の値は見ない = 伏せる
        let candidates = focused.isEmpty ? inputs : inputs.filter { $0.focused == true }
        for element in candidates {
            guard let value = element.value, value.hasSuffix(typed),
                  let previous = counterpart(of: element, in: before),
                  plainInputTypes.contains(previous.type) else { continue }
            let old = previous.value ?? ""
            guard !(old + value).contains(where: maskCharacters.contains) else { continue }
            guard !(value == typed && typed.count == 1) else { continue }
            // 末尾に足された / 空(または placeholder を値に持つ欄)へ打った。前と同じ値は古い木 = 判定に使わない
            if value == old + typed || (value == typed && old != value) { return true }
        }
        return false
    }

    /// 操作の前の木の同じ欄。identifier があればそれで(同じ id が複数なら枠も合うもの)、無ければ型と枠で引く
    static func counterpart(of element: ElementInfo, in snapshot: SnapshotResponse) -> ElementInfo? {
        if let identifier = element.identifier, !identifier.isEmpty {
            let sameID = snapshot.elements.filter { $0.identifier == identifier }
            if sameID.count == 1 { return sameID[0] }
            return sameID.first { framesMatch($0.frame, element.frame) }
        }
        return snapshot.elements.first { $0.type == element.type && framesMatch($0.frame, element.frame) }
    }

    private static func framesMatch(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= frameTolerance && abs(a.y - b.y) <= frameTolerance
            && abs(a.width - b.width) <= frameTolerance && abs(a.height - b.height) <= frameTolerance
    }
}
