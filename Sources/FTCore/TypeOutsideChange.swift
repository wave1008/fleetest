// type の読み返しが「欄の外の画面が変わった」と読んだ回の差の中身(足跡 `type-outside-change`)。記録だけで判定には使わない。
// 比べ方は `TypeReadback.screenChangedOutsideField` と同じ (型, ラベル, 値) の多重集合(TypeReadback.swift はブリッジ共有で編集不可 = ここに置く)

import Foundation

public enum TypeOutsideChange {
    static let maxListed = 5
    static let labelPrefix = 20

    public static func facts(field: ElementInfo, before: [ElementInfo], after: [ElementInfo],
                             keyboardBefore: Bool?, keyboardAfter: Bool?) -> [String: String] {
        func key(_ e: ElementInfo) -> String { "\(e.type)\u{1F}\(e.label ?? "")\u{1F}\(e.value ?? "")" }
        func outside(_ list: [ElementInfo]) -> [ElementInfo] {
            list.filter { !TypeReadback.isTargetField($0, target: field) }
        }
        func diff(_ from: [ElementInfo], minus other: [ElementInfo]) -> [ElementInfo] {
            var remaining: [String: Int] = [:]
            for e in outside(other) { remaining[key(e), default: 0] += 1 }
            return outside(from).filter { e in
                if let n = remaining[key(e)], n > 0 { remaining[key(e)] = n - 1; return false }
                return true
            }
        }
        let removed = diff(before, minus: after)
        let added = diff(after, minus: before)
        var facts = ["removed": describe(removed), "removedCount": String(removed.count),
                     "added": describe(added), "addedCount": String(added.count)]
        if let keyboardBefore { facts["keyboardBefore"] = StepTraceFormat.bool(keyboardBefore) }
        if let keyboardAfter { facts["keyboardAfter"] = StepTraceFormat.bool(keyboardAfter) }
        return facts
    }

    /// 欄の外の変化のうち、**別の入力欄の値が、打った文字を含んで変わった**もの(打鍵が別の欄へ入った形)。見つかれば呼び手は
    /// 「アプリが消費した」と読まず失敗にする。比べるのは入力欄の型(`TypeReadback.isTextInput`)だけ = 欄の echo の staticText は見ない。
    /// 変わる前の同じ欄(id、無ければ型 + 枠)が木に1つあって、打った文字の出現数が増えたときだけ(新しく出た欄・打った文字を含まない変化は対象外)
    public static func otherFieldReceivingTypedText(typed: String, field: ElementInfo, before: [ElementInfo],
                                                    after: [ElementInfo]) -> ElementInfo? {
        let typed = FlowMatchMode.normalizeInvisibleCharacters(typed)
        guard !typed.isEmpty else { return nil }
        func text(_ e: ElementInfo) -> String { FlowMatchMode.normalizeInvisibleCharacters(e.value ?? e.label ?? "") }
        func same(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
            if let identifier = a.identifier, !identifier.isEmpty { return b.identifier == identifier }
            return (b.identifier ?? "").isEmpty && a.type == b.type && a.frame == b.frame
        }
        func occurrences(_ haystack: String) -> Int { haystack.components(separatedBy: typed).count - 1 }
        let input = after.first { now in
            guard TypeReadback.isTextInput(now), !TypeReadback.isTargetField(now, target: field) else { return false }
            let earlier = before.filter { TypeReadback.isTextInput($0) && same($0, now) }
            guard earlier.count == 1, let was = earlier.first else { return false }
            return occurrences(text(now)) > occurrences(text(was))
        }
        if let input { return input }
        // 入れた先の欄が払いの後の木に居ない(キーボードの下に隠れた)形: 同じ id の別の要素の文字が「前の文字 + 打った文字」にちょうど変わった
        // (欄の値を写す表示 = `single=xy` → `single=xypq`)。前の文字が空・id が無い・対象の欄自身は数えない。呼ばれるのは対象の欄の読み返しが
        // 合わなかった回だけなので、対象の欄の値を写す表示はここで「前 + 打った文字」にならない
        return after.first { now in
            guard let identifier = now.identifier, !identifier.isEmpty, !TypeReadback.isTargetField(now, target: field) else { return false }
            let earlier = before.filter { $0.identifier == identifier }
            guard earlier.count == 1, let was = earlier.first, !text(was).isEmpty else { return false }
            return text(now) == text(was) + typed
        }
    }

    /// 打った文字が欄の placeholder と同じで、欄に入ったか。値の正規化は placeholder と同じ値を「未入力」と読むので、入っていても
    /// 「値が変わらない」になる(E2E-iOS の `type("#field_single", "単一行")` = 欄自身の echo を別の欄へ入った証拠と取り違えて赤)。
    /// 生の値が打つ前は違い、打った後に打った文字と同じになったときだけ言う(空の欄の value に placeholder を出す木では言えない)
    public static func placeholderTextLanded(typed: String, field: ElementInfo, before: [ElementInfo], after: [ElementInfo]) -> Bool {
        let typed = FlowMatchMode.normalizeInvisibleCharacters(typed)
        guard !typed.isEmpty, let was = TypeReadback.match(of: field, in: before), let now = TypeReadback.match(of: field, in: after),
              FlowMatchMode.normalizeInvisibleCharacters(now.placeholder ?? "") == typed else { return false }
        return FlowMatchMode.normalizeInvisibleCharacters(now.value ?? "") == typed
            && FlowMatchMode.normalizeInvisibleCharacters(was.value ?? "") != typed
    }

    public static func misdeliveryMessage(_ other: ElementInfo) -> String {
        "the text did not go into the field — \(TypeReadback.isTextInput(other) ? "another input field" : "an element showing another field's text") (\(TypedInputVerdict.describe(other))) changed instead;"
            + " not re-sent so that field does not receive it twice"
    }

    static func describe(_ elements: [ElementInfo]) -> String {
        elements.prefix(maxListed).map { e in
            let label = String((e.label ?? "").prefix(labelPrefix)).replacingOccurrences(of: "\n", with: " ")
            return "\(e.type) \(e.identifier ?? "-") \"\(label)\""
        }.joined(separator: " | ")
    }
}
