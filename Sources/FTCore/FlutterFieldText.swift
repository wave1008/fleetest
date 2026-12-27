// FlutterFieldText.swift
// Android の Flutter の欄が入力を1文字も受け取らなかったかを、アプリの VM サービスのダンプ(アプリ自身が持つ値)で決める(DR-315)。
// a11y の木は書いた値を持ち続けるので、木からは分からない。debug / profile ビルドだけが答える

import Foundation

extension FlutterSemanticsDump {
    /// `semanticsId` のノードがアプリの持つ値として空か。true = 入力欄で `currentValueLength: 0` かつ `value` の行が無い /
    /// false = 値を持つ / nil = ノードが無い・入力欄でない・長さを申告していない(素の EditableText)= 言えない
    static func textFieldIsEmpty(dump: String, semanticsId: Int) -> Bool? {
        var inside = false
        var flags = ""
        var readingFlags = false
        var length: Int?
        var hasValue = false
        for line in dump.split(separator: "\n", omittingEmptySubsequences: true) {
            let body = line.drop(while: { $0 == " " || $0 == "│" || $0 == "├" || $0 == "└" || $0 == "─" })
            if body.hasPrefix("SemanticsNode#") {
                if inside { break }
                inside = Int(body.dropFirst("SemanticsNode#".count).prefix(while: { $0.isASCII && $0.isNumber })) == semanticsId
                continue
            }
            guard inside else { continue }
            // flags は折り返して次の行へ続く(続きの行に `名前:` は無い)
            if body.hasPrefix("flags: ") { readingFlags = true } else if body.contains(":") { readingFlags = false }
            if readingFlags { flags += body + " " }
            if body.hasPrefix("value: ") { hasValue = true }
            if body.hasPrefix("currentValueLength: ") { length = Int(body.dropFirst("currentValueLength: ".count)) }
        }
        guard flags.contains("isTextField") else { return nil }
        if hasValue { return false }
        return length.map { $0 == 0 }
    }
}

/// 打った文字が欄に1文字も入らなかったか(空の欄へ打った・置き換えた形だけ。前の値がある追記は言わない)
public enum FlutterUntakenText {
    public enum Verdict: Equatable, Sendable {
        case untaken
        case taken
        /// 欄は空だが、欄以外に新しい文字も現れた(受け取ってすぐ空にした・消去で表示が変わった、と入らなかったを分けられない)
        case emptyButAppReacted
        /// 答えが無い・木と合わない・欄が見つからない
        case unknown(reason: String)
    }

    /// アプリが受け取った値を描き直すまでの待ち。受け取った欄はその場で(次のフレームで)値を持つので払うのは入らなかった回だけ。
    /// 1秒 = 重い debug ビルドのフレーム(数百ミリ秒)を吸う幅
    public static let redrawGrace = Duration.seconds(1)
    static let pollInterval = Duration.milliseconds(200)

    /// 打った後の木で、焦点を持ち書いた値を申告している入力欄
    public static func field(in snapshot: SnapshotResponse, value: String) -> ElementInfo? {
        snapshot.elements.first { $0.focused == true && TypeReadback.isTextInput($0) && $0.value == value }
    }

    /// 打つ前に無かった文字が、欄以外に現れたか。受け取ってすぐ欄を空にする作り(チップ・確認コード)を「入らなかった」と言わないため
    static func appReacted(before: [ElementInfo], after: [ElementInfo], fieldRef: Int?) -> Bool {
        func texts(_ element: ElementInfo) -> [String] {
            [element.label, TypeReadback.isTextInput(element) ? nil : element.value].compactMap { $0 }.filter { !$0.isEmpty }
        }
        let known = Set(before.flatMap(texts))
        return after.contains { $0.ref != fieldRef && texts($0).contains { !known.contains($0) } }
    }

    /// `after` は直前に `driver.snapshot` で撮った木(ダンプの番号はブリッジの直近の木のもの)
    public static func judge(driver: AppDriver, before: [ElementInfo], after: SnapshotResponse, value: String,
                             grace: Duration = redrawGrace) async -> Verdict {
        guard let field = field(in: after, value: value) else { return .unknown(reason: "no-field") }
        let reacted = appReacted(before: before, after: after.elements, fieldRef: field.ref)
        let deadline = ContinuousClock.now + grace
        while true {
            let response = await driver.semanticsOrder()
            // 中心の照合が通った答えだけを信じる(`askSemanticsOrder` と同じ)。控えは使わない = 同じ木でも欄の中身は変わる
            guard let response, let dump = response.dump, PaintRankAnswer.make(response: response, elements: after.elements) != nil,
                  let id = response.nodes?.first(where: { $0.ref == field.ref })?.semanticsId,
                  let empty = FlutterSemanticsDump.textFieldIsEmpty(dump: dump, semanticsId: id) else {
                return .unknown(reason: response?.reason ?? "unusable-answer")
            }
            guard empty else { return .taken }
            guard ContinuousClock.now < deadline else {
                if reacted { return .emptyButAppReacted }
                // `after` は打った直後の1枚で、遅い台では受け取った表示がその後に出る(欄が空になった今の木で見直してから言う)
                guard let now = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass) else { return .unknown(reason: "no-tree") }
                let focused = now.elements.first { $0.focused == true && TypeReadback.isTextInput($0) }
                return appReacted(before: before, after: now.elements, fieldRef: focused?.ref) ? .emptyButAppReacted : .untaken
            }
            try? await Task.sleep(for: pollInterval)
        }
    }
}
