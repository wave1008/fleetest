// TypedTextMemory.swift
// 直前の type が入れた文字を、次のセレクタなしの type が消して置き換えたか(時刻ピッカーで「時」から「分」へ焦点が進まず、14 が 05 に替わる形)

import Foundation

struct TypedTextMemory {
    /// 直前の type が入れた文字。間に画面へ触る操作が1つも無い間だけ生きる
    private(set) var previous: String?
    private var atStart: String?
    /// 直前の type が入れた欄(分かったときだけ)
    private var previousField: ElementInfo?
    private var fieldAtStart: ElementInfo?
    /// このステップの replace の消去が相手にした焦点の欄(消す直前の読み。木が焦点を出さない構成ではブリッジの申告)
    var clearedField: ElementInfo?

    /// 木から焦点の欄が分からなかった回だけ、ブリッジの申告で埋める(枠は受け口のもの)
    mutating func adopt(_ report: ClearedFieldReport?) {
        guard clearedField == nil, let report else { return }
        clearedField = ElementInfo(ref: 0, type: "textField", identifier: nil, label: nil, value: report.text, placeholder: nil,
                                   enabled: true, frame: report.frame, depth: 0, focused: true)
    }

    /// hideKeyboard は焦点を動かさない・掴むだけの手は画面に触らない = 捨てない(`lastTypedField` と同じ規則)
    mutating func beginStep(action: String, grabsOnly: Bool) {
        atStart = previous
        fieldAtStart = previousField
        clearedField = nil
        if !grabsOnly, action != "hideKeyboard" { previous = nil }
    }

    /// 改行で焦点は次の欄へ移りうるので覚えない
    mutating func typed(_ text: String?, into field: ElementInfo?) {
        previousField = field
        previous = text.flatMap { $0.isEmpty || $0.contains("\n") ? nil : $0 }
    }

    /// 消した欄の中身が、直前の type の文字そのものだったか。伏せ字・整形される欄は一致しないので言わない
    func replacedPreviousText(with text: String?) -> Bool {
        guard let atStart, let clearedField, text != atStart else { return false }
        if let fieldAtStart, Self.isAnotherField(fieldAtStart, clearedField) { return false }
        return TypeReadback.normalizedValue(of: clearedField) == atStart
    }

    /// 別の欄だと言える形だけ true(隣の欄に元から同じ文字があった回に、焦点が移らなかったと言わない)。縦の位置はキーボードで動くので見ない
    static func isAnotherField(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
        if let left = a.identifier, let right = b.identifier, !left.isEmpty, !right.isEmpty, left != right { return true }
        return abs(a.frame.centerX - b.frame.centerX) > max(a.frame.width, b.frame.width) / 2
    }
}

/// 消去の応答の申告(`OKResponse.clearedField`)を、包むドライバを通さずに呼び手へ渡す口。束ねていない呼び手では何もしない。
/// 1手で2回消した回は最初の申告を残す(2回目は空になった欄)
public enum ClearedFieldScope {
    @TaskLocal static var current: LockedValue<ClearedFieldReport?>?

    public static func report(_ field: ClearedFieldReport?) {
        guard let field else { return }
        current?.withLock { if $0 == nil { $0 = field } }
    }
}

extension StepExecutor {
    /// replace の消去を、ブリッジの申告を受ける箱で包む(消去が通った回だけ採る)
    func adoptingClearedField(_ clear: () async throws -> ClearOutcome) async throws -> ClearOutcome {
        let reported = LockedValue<ClearedFieldReport?>(nil)
        let outcome = try await ClearedFieldScope.$current.withValue(reported) { try await clear() }
        typedTextMemory.adopt(reported.value)
        return outcome
    }

    /// セレクタなしの type の成功に、直前の type の文字を置き換えた事実を足す(合否は変えない)
    func notingTypedOverPreviousType(_ outcome: StepOutcome, step: FlowStep) -> StepOutcome {
        guard case .passed = outcome.status else { return outcome }
        if step.replace == true, typedTextMemory.replacedPreviousText(with: step.text) { noteCodesThisStep.insert(.typedOverPreviousType) }
        typedTextMemory.typed(step.text, into: typedTextMemory.clearedField)
        return outcome
    }
}
