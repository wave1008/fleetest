// KeyboardPinchedField.swift
// キーボードに押さえられて薄い切れ端だけ残った入力欄を、探索が「見つけた」にしないための判定

import Foundation

enum KeyboardPinchedField {
    /// 切れ端と読む高さの上限(pt)。根拠: 結果 JSON の `scroll-search-end` で found かつ高さ 14 以下の 36 行のうち、`type` 以外の 28 行は
    /// 本物の小さい行、`type` の 8 件は全部キーボードに押さえられた欄(高さ 12.2)。Android は px を `pointScale` で pt に直して比べる
    static let maxSliverHeightPt = 14.0

    /// 下端が容器の下端と一致する許し(pt。枠の端数の丸め)
    static let bottomToleranceBandPt = 1.0

    /// 見つけた対象が、キーボードに押さえられて切れ端だけ見えている入力欄か。`type` / `clearInput` の対象が入力欄・高さが上限以下・
    /// 下端が見えている枠の下端と一致・キーボード表示中のときだけ(小さい文字・リンク・入力欄でない行は外れる)。
    /// 撃っても焦点が移らない(422)ので、見つけたとせずキーボードを閉じて探し直す。
    /// **見えている枠は `containerViewport` からキーボードの下を差し引いたもの**: 容器推定が枠を返さない木(画面全体になる)や、
    /// キーボードの下まで伸びる容器では、容器の下端(画面の下端)と欄の下端(キーボードの上端)が一致せず、この分岐が働かなかった
    /// 入力の対象として切れ端の判定に掛けてよい型か。入力欄の型に加え、型を持たない要素(`other`)も入れる: Flutter の複数行の欄は in-app の木で
    /// `other` として出る(E2EX-Flutter・横向きの `#field_multiline` で `textInput=false` のまま判定が外れた)。小さい文字・リンクは外す
    static func acceptsAsField(_ element: ElementInfo) -> Bool {
        TypeReadback.isTextInput(element) || !(OcclusionEligibility.isTextType(element.type) || element.type == "link")
    }

    /// 薄い入力の対象を見つかったで返す回(`type` / `clearInput` で高さが上限以下)の、上の判定の材料(`keyboard-pinched-check` の段)。
    /// それ以外は nil。判定が働かなかった回にどの条件が外れたかを測る口
    static func traceFacts(_ element: ElementInfo, containerViewport: FTRect, screen: FTRect, keyboard: FTRect?, keyboardShown: Bool,
                           action: String?, pointScale: Double, retryTried: Bool, startedOnOther: Bool, liftedModal: Bool) -> [String: String]? {
        let scale = max(pointScale, 1)
        guard action == StepAction.type.rawValue || action == StepAction.clearInput.rawValue,
              element.frame.height <= maxSliverHeightPt * scale else { return nil }
        let visible = ScrollGeometry.intersection(containerViewport, ScrollGeometry.viewport(screen, excludingKeyboard: keyboard)) ?? containerViewport
        return [
            "type": element.type,
            "textInput": StepTraceFormat.bool(TypeReadback.isTextInput(element)),
            "keyboardShown": StepTraceFormat.bool(keyboardShown),
            "keyboard": keyboard.map { StepTraceFormat.rect($0) } ?? "none",
            "frame": StepTraceFormat.rect(element.frame),
            "visible": StepTraceFormat.rect(visible),
            "retryTried": StepTraceFormat.bool(retryTried),
            "startedOnOther": StepTraceFormat.bool(startedOnOther),
            "liftedModal": StepTraceFormat.bool(liftedModal),
        ]
    }

    static func isPinched(_ element: ElementInfo, containerViewport: FTRect, screen: FTRect, keyboard: FTRect?, keyboardShown: Bool,
                          action: String?, pointScale: Double) -> Bool {
        guard keyboardShown, action == StepAction.type.rawValue || action == StepAction.clearInput.rawValue,
              acceptsAsField(element) else { return false }
        let visible = ScrollGeometry.intersection(containerViewport, ScrollGeometry.viewport(screen, excludingKeyboard: keyboard)) ?? containerViewport
        let scale = max(pointScale, 1)
        let bottom = element.frame.y + element.frame.height
        return element.frame.height <= maxSliverHeightPt * scale
            && abs(bottom - (visible.y + visible.height)) <= bottomToleranceBandPt * scale
    }
}
