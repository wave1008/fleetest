// TypedFieldEvidence.swift
// 打鍵・Enter・キーボードを閉じる前後の木で、入力欄の値・焦点・中の文字を比べる純粋関数

import Foundation

public enum TypedFieldEvidence {
    /// Enter の前に焦点を持っていた欄の値が、後の木の同じ欄で変わったか(純粋)。同じ欄 = identifier(あれば)、無ければ枠の左上。
    /// 見つからない・前に焦点の欄が無ければ false(言えないことは言わない)
    static func focusedValueChanged(before: ElementInfo?, after: SnapshotResponse) -> Bool {
        guard let before else { return false }
        let match = after.elements.first {
            if let id = before.identifier { return $0.identifier == id && $0.type == before.type }
            return $0.type == before.type && $0.frame.x == before.frame.x && $0.frame.y == before.frame.y
        }
        guard let match else { return false }
        return match.value != before.value
    }

    /// 読み返した値が、打つ前の木の同じ欄の値と同じ(空でない)か。同じなら値は打鍵を映していない(打鍵で動く値なら動く)
    static func valueUnchangedByTyping(_ actual: String, element: ElementInfo, baseline: [ElementInfo]) -> Bool {
        guard !actual.isEmpty, !baseline.isEmpty,
              let before = TypeReadback.value(of: element, in: baseline) else { return false }
        return FlowMatchMode.normalizeInvisibleCharacters(before) == actual
    }

    /// 対象の中心を枠に含む入力欄(ちょうど1つのときだけ。2つ以上はどれに焦点が移るか言えない)
    static func textInputUnderCentre(of element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        let x = element.frame.x + element.frame.width / 2, y = element.frame.y + element.frame.height / 2
        let fields = elements.filter {
            $0.ref != element.ref && TypeReadback.isTextInput($0)
                && x >= $0.frame.x && x <= $0.frame.x + $0.frame.width && y >= $0.frame.y && y <= $0.frame.y + $0.frame.height
        }
        return fields.count == 1 ? fields.first : nil
    }

    /// 欄の見出し等の文字(`staticText`)を指した入力の行き先 = その中心を含むただ1つの入力欄。人がその文字を押すと下の欄に焦点が移る
    /// (RN の Paper の見出しは欄の子でなく、欄に重なる文字で来る)。ボタン等の型は対象外(押すと別の事が起きる)。
    /// **文字が、欄を含まず欄からはみ出す入れ物(ダイアログ・シート・トースト)の中に在るなら nil**: 裏の欄は人の指では届かない
    public static func fieldUnderText(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard element.type == "staticText",
              TapTargetGeometry.typeTargetVerdict(element, in: elements) == .notATextField(positively: false),
              let field = textInputUnderCentre(of: element, in: elements) else { return nil }
        let around = Set(TapTargetGeometry.ancestors(of: field, in: elements).map(\.ref))
        // 見出しの入れ物は欄の枠線の上へ文字の高さの分だけ出ることがある
        let slack = element.frame.height
        let inAnotherLayer = TapTargetGeometry.ancestors(of: element, in: elements).contains { box in
            box.ref != field.ref && !around.contains(box.ref)
                && (box.frame.x < field.frame.x - slack || box.frame.y < field.frame.y - slack
                    || box.frame.x + box.frame.width > field.frame.x + field.frame.width + slack
                    || box.frame.y + box.frame.height > field.frame.y + field.frame.height + slack)
        }
        return inAnotherLayer ? nil : field
    }

    /// 焦点の欄の枠の内側にあった文字付きの要素のうち、閉じた後の同じ欄の枠の内側に**同じ型・同じ文字で id だけ違う**要素が居るもの
    /// (焦点で id が入れ替わる欄の見出し。画面が変わったのではなく欄の状態が変わっただけ)。
    /// 閉じた後の欄は**同じ id・同じ型の要素**で引く(位置は変わりうる)。引けなければ空 = 従来どおり数える(消えたと言う側へ倒す)。
    /// 文字が違う・別の型・欄の外へ出た要素は対象外(欄の中に描かれたダイアログの見出しが別の画面に置き換わった形は数え続ける)
    static func captionsRenamedInFocusedField(focused: [ElementInfo], before: SnapshotResponse, after: SnapshotResponse) -> Set<Int> {
        func inside(_ e: FTRect, _ f: FTRect) -> Bool {
            e.x >= f.x - 1 && e.x + e.width <= f.x + f.width + 1 && e.y >= f.y - 1 && e.y + e.height <= f.y + f.height + 1
        }
        var refs = Set<Int>()
        for field in focused {
            guard let id = field.identifier, !id.isEmpty,
                  let afterField = after.elements.first(where: { $0.identifier == id && $0.type == field.type }) else { continue }
            for e in before.elements where e.focused != true && !(e.label ?? "").isEmpty && inside(e.frame, field.frame) {
                let successor = after.elements.contains { a in
                    a.type == e.type && a.label == e.label && a.identifier != e.identifier && a.focused != true
                        && inside(a.frame, afterField.frame)
                }
                if successor { refs.insert(e.ref) }
            }
        }
        return refs
    }
}
