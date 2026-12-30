// ElementCorrespondence.swift
// 別の木(撮り直し・別のブリッジの木)の中で同じ要素を引き直す・同じ状態かを比べる・遷移の途中の同じ要素の2つの実体を見分ける。
// 加えて、領域の中で最も上の id 付き要素(探索の記録の目印)と、枠の包含(丸めの許容なし)

import Foundation

public enum ElementCorrespondence {
    /// 動いている要素の枠が続けて同じになるまで読み直す上限。標準のめくりの動き(約 0.4 秒)の 5 倍。**回数で数えない**: 1回の読みは
    /// in-app で数 ms・XCUITest で数百 ms と違い、回数だと in-app は動きが終わる前に尽きる。使い切っても動き続ける要素は最後に読んだ枠を
    /// 押し、`stillMovingNote` を付ける(人も動いている物を押す)
    public static let movingFrameLimit: Duration = .seconds(2)

    /// 読み直しの前の間。続く2枚の間が短いと、動き始めや減速の途中を「止まった」と読む(周期の根拠は `SettlePolling`)
    public static func pauseBeforeReread(_ reader: AppDriver, lastReadMs: Int = 0) async throws {
        let ms = SettlePolling.settleSleepMs(afterSnapshotMs: lastReadMs, bypassing: false, treeLags: reader.treeLagsBehindMotion)
        try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }

    public static let stillMovingNote = "the element was still moving when it was touched, so the touch went to where it was last seen"

    /// select の撮り直しで、撮り直した要素が最初に掴んだ要素と同じ状態か(押せるか・ラベル・値・チェック)。違えば画面が先へ進んだ
    static func sameStateForRetake(_ first: ElementInfo, _ again: ElementInfo) -> Bool {
        first.enabled == again.enabled && first.label == again.label && first.value == again.value && first.checked == again.checked
    }

    /// 別の木(アプリの XCUITest の木)で、in-app の木の要素と同じ要素。id が一意ならそれ、無ければ枠(1pt)とラベルが一致する唯一の要素。引けなければ nil
    static func sameElement(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        if let id = element.identifier, !id.isEmpty {
            let byID = elements.filter { $0.identifier == id }
            return byID.count == 1 ? byID[0] : nil
        }
        let byFrame = elements.filter { near($0.frame, element.frame) && $0.label == element.label }
        return byFrame.count == 1 ? byFrame[0] : nil
    }

    public static func near(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= 1 && abs(a.y - b.y) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    /// 動いた後でも引ける `sameElement`: 同じ枠に居ればそれ、居なければ、id(無ければ型+ラベル)が一致する唯一の要素。決まらなければ nil
    public static func sameElementMoved(_ element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        if let id = element.identifier, !id.isEmpty {
            let byID = elements.filter { $0.identifier == id }
            if byID.count == 1 { return byID[0] }
            let there = byID.filter { near($0.frame, element.frame) && $0.label == element.label }
            return there.count == 1 ? there[0] : nil
        }
        if let same = sameElement(element, in: elements) { return same }
        guard !(element.label ?? "").isEmpty else { return nil }
        let named = elements.filter { ($0.identifier ?? "").isEmpty && $0.type == element.type && $0.label == element.label }
        return named.count == 1 ? named[0] : nil
    }

    /// 撮った木の中で、id(無ければ型+ラベル)で1つに決まるか
    static func isTheOnlyOne(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        if let id = element.identifier, !id.isEmpty { return elements.filter { $0.identifier == id }.count == 1 }
        return elements.filter { $0.type == element.type && $0.label == element.label }.count == 1
    }

    /// 領域の中で最も上(y、同じなら x)の id 付き要素。中心が領域の中にあるものだけで、領域の 9 割以上を占める要素(容器そのもの)は除く。
    /// 探索の払いの記録(`top=`)で、払うたびに何が先頭に来たかを示す目印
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

    /// タップした要素を**別の木の中で**探し直す。id があれば id、無ければ型+ラベル。
    /// 見つからなければ nil = 黙る(消えた要素について「動いた」とは言えない)
    static func relocate(_ target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        if let id = target.identifier, !id.isEmpty {
            return elements.first { $0.identifier == id }
        }
        guard let label = target.label, !label.isEmpty else { return nil }
        return elements.first { $0.type == target.type && $0.label == label }
    }

    /// 画面の遷移の途中で重なる同じ要素の2つの実体: 同じ id・同じ大きさで、どちらかが画面の縁からはみ出している(滑って出入りする途中)。
    /// 実測(E2EX-RN の xcuitest・詳細の「次へ」の直後): `select` は最初に一致した古い実体 (-105,132 370x17) を対象にし、新しい実体
    /// (16,132 370x17) を覆いと読んだ = 対象の側がはみ出していた
    static func isTransitionTwin(_ other: ElementInfo, of target: ElementInfo, screen: FTRect) -> Bool {
        guard let id = other.identifier, !id.isEmpty, id == target.identifier,
              abs(other.frame.width - target.frame.width) <= 1, abs(other.frame.height - target.frame.height) <= 1 else { return false }
        func outside(_ f: FTRect) -> Bool {
            f.x < screen.x - 1 || f.y < screen.y - 1 || f.x + f.width > screen.x + screen.width + 1 || f.y + f.height > screen.y + screen.height + 1
        }
        return outside(other.frame) || outside(target.frame)
    }

    /// outer が inner を縁ちょうどまで含むか(丸めの許容なし。`TapTargetGeometry.contains` は 1pt 許す = 置き換えない)
    static func encloses(_ outer: FTRect, contains inner: FTRect) -> Bool {
        outer.x <= inner.x && outer.y <= inner.y
            && outer.x + outer.width >= inner.x + inner.width && outer.y + outer.height >= inner.y + inner.height
    }
}
