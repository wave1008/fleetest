// スクロール探索の払いごとの記録(測る口。判定には使わない)。足跡の段 `scroll-search-gestures`(docs/results-json.md)。
// 払い(寄せ・逆走査・空打ちを含む)を撃った経路・始点→終点・所要と、探索の各読みの「容器の先頭の要素」を時系列で残す。
// 記録するのは `runScrollSearch` の間だけ(`searchGestureLog` が nil の間は何もしない = 探索の外の払いは載せない)

import Foundation

/// 記録の状態(`searchGestureLog`)。開始時刻(読みの経過 ms の基準)と直前の読みの id の集合(消えた・現れた数の基準)を持つ
struct SearchGestureLogState {
    var entries: [SearchGestureEntry] = []
    let start = ContinuousClock.now
    var previousIDs: Set<String>?
    /// 直前の読みの id ごとの要素(最初の1つ)。両方の読みにある id の枠・文字の変化を数える基準
    var previousByID: [String: ElementInfo] = [:]
}

struct SearchGestureEntry {
    var text: String
    /// 呼び手が直後に立てる `scrollTraceLastSend` の値(払いの種類)。読みの行には付かない
    var tag: String?
    var isGesture: Bool
}

/// 記録の上限。根拠: 既定の maxSwipes 8 の払い + 逆走査 8 本 + 各読み(払いと同数)と寄せが収まる倍。
/// 尽きたとき: 先頭の `keepHead` 件(探索の始め)を残し、後ろから詰めて間を `… N more` で省く
enum SearchGestureLogLimits {
    static let maxEntries = 40
    static let keepHead = 4
}

extension StepExecutor {
    func beginSearchGestureLog() { searchGestureLog = SearchGestureLogState() }

    /// 撃った払いを1行で残す(`main` = 主ドライバ(inapp-boost なら in-app・xcuitest モードなら XCUITest)/ `fallback` = typeDriver(XCUITest)へ回した)
    /// `isGesture` = 撃った払いか(false = 撃たなかった記録。`tagLastSearchGesture` が種類を付けない)
    func logSearchGesture(_ kind: String, path: FTSwipePath?, viaXCUITest: Bool, ms: Int, isGesture: Bool = true) {
        guard searchGestureLog != nil else { return }
        let where_ = path.map { p in
            "\(StepTraceFormat.number(p.fromX.rounded())),\(StepTraceFormat.number(p.fromY.rounded()))"
                + ">\(StepTraceFormat.number(p.toX.rounded())),\(StepTraceFormat.number(p.toY.rounded()))"
        } ?? "bridge-default"
        searchGestureLog?.entries.append(SearchGestureEntry(
            text: "\(kind) \(where_) \(viaXCUITest ? "fallback" : "main") \(ms)ms", tag: nil, isGesture: isGesture))
    }

    /// `scrollTraceLastSend` を立てた直後に、まだ種類の付いていない最後の払いへ付ける
    func tagLastSearchGesture(_ tag: String) {
        guard let index = searchGestureLog?.entries.lastIndex(where: { $0.isGesture }),
              searchGestureLog?.entries[index].tag == nil else { return }
        searchGestureLog?.entries[index].tag = tag
    }

    /// 探索の読み1回の「容器(無ければ画面)の中で一番上の id の付いた要素」を残す(払いの前後で何行動いたかを読む材料)。
    /// 領域を(ほぼ)覆う要素 = 容器自身とその祖先は除く(中身の行を言うため)
    func logSearchRead(_ label: String, _ snapshot: SnapshotResponse, container: FTRect?) {
        guard searchGestureLog != nil else { return }
        let region = container ?? snapshot.screen
        let top = Self.topIdentifiedElement(in: snapshot.elements, region: region)
        let elapsed = ContinuousClock.now - (searchGestureLog?.start ?? .now)
        let ids = Set(snapshot.elements.compactMap { $0.identifier }.filter { !$0.isEmpty })
        var text = "\(label) +\(Self.ms(elapsed))ms top=\(top.map { "\($0.identifier ?? "?")@\(StepTraceFormat.number($0.frame.y.rounded()))" } ?? "none")"
        // 木全体の id の出入り(払いで流れた行と、閉じたダイアログの中身のような流れでは説明できない消え方の材料)
        var byID: [String: ElementInfo] = [:]
        for element in snapshot.elements { if let id = element.identifier, !id.isEmpty, byID[id] == nil { byID[id] = element } }
        if let previous = searchGestureLog?.previousIDs {
            text += " ids -\(previous.subtracting(ids).count) +\(ids.subtracting(previous).count)"
            // 両方の読みにある id の変化(測る口: id の出入りが無く移動量 0 なのに「動いた」と数えた回の差の出どころ)
            text += Self.commonChange(previous: searchGestureLog?.previousByID ?? [:], now: byID)
        }
        searchGestureLog?.previousIDs = ids
        searchGestureLog?.previousByID = byID
        searchGestureLog?.entries.append(SearchGestureEntry(text: text, tag: nil, isGesture: false))
    }

    /// ` moved=<枠が動いた数>/max<最大の移動(pt/px)> text=<label・value が変わった数>`(変化が無ければ空)
    static func commonChange(previous: [String: ElementInfo], now: [String: ElementInfo]) -> String {
        var moved = 0, maxShift = 0.0, texts = 0
        for (id, after) in now {
            guard let before = previous[id] else { continue }
            let shift = max(abs(after.frame.x - before.frame.x), abs(after.frame.y - before.frame.y),
                            abs(after.frame.width - before.frame.width), abs(after.frame.height - before.frame.height))
            if shift > 0 { moved += 1; maxShift = max(maxShift, shift) }
            if after.label != before.label || after.value != before.value { texts += 1 }
        }
        var out = ""
        if moved > 0 { out += " moved=\(moved)/max\(StepTraceFormat.number((maxShift * 10).rounded() / 10))" }
        if texts > 0 { out += " text=\(texts)" }
        return out
    }

    static func topIdentifiedElement(in elements: [ElementInfo], region: FTRect) -> ElementInfo? {
        elements
            .filter { element in
                guard let id = element.identifier, !id.isEmpty, element.frame.width > 0, element.frame.height > 0 else { return false }
                if element.frame.width >= region.width * 0.9, element.frame.height >= region.height * 0.9 { return false }
                let c = (x: element.frame.centerX, y: element.frame.centerY)
                return c.x >= region.x && c.x <= region.x + region.width && c.y >= region.y && c.y <= region.y + region.height
            }
            .min { ($0.frame.y, $0.frame.x) < ($1.frame.y, $1.frame.x) }
    }

    /// 足跡へ出して記録を閉じる。払いが1本も無ければ出さない
    func finishSearchGestureLog() {
        guard let log = searchGestureLog?.entries else { return }
        searchGestureLog = nil
        guard log.contains(where: { $0.isGesture }) else { return }
        let lines = Self.boundedGestureLines(log.map { e in e.tag.map { "[\($0)] \(e.text)" } ?? e.text })
        var facts: [String: String] = [:]
        for (i, line) in lines.enumerated() { facts[String(format: "g%02d", i + 1)] = line }
        trace(.scrollSearchGestures, facts: facts)
    }

    static func boundedGestureLines(_ lines: [String]) -> [String] {
        let limit = SearchGestureLogLimits.maxEntries
        guard lines.count > limit else { return lines }
        let head = Array(lines.prefix(SearchGestureLogLimits.keepHead))
        let tail = Array(lines.suffix(limit - head.count - 1))
        return head + ["… \(lines.count - head.count - tail.count) more"] + tail
    }
}
