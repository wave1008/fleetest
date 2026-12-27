// KeyboardOcclusion.swift
// キーボード chrome を含む実効矩形と、chrome 自身の ref をまとめた値(TapTargetGeometry の隣の型)。

import Foundation

/// 実効矩形(chrome で広げた申告 keyboardFrame)と、chrome 自身・その部分木の ref を
/// **1つにまとめた値**。常にセットで使われる —— 地球儀キー・変換候補バーのような chrome の
/// 部品は矩形の中に入るが、それらは「覆っている側」であって「覆われている側」ではないため、
/// 矩形だけを持ち回ると chrome 自身を chrome の下に隠れていると誤って言ってしまう。
///
/// ブリッジ申告の `keyboardFrame` は `.keyboard` ノードの frame だけで、**キー面のみ**を指す
/// (サジェストバー `SystemInputAssistantView` と、地球儀/Dictate 行を含む `inputView` の
/// 下端を含まない)。実測(iOS 3フィクスチャ): 申告 y=583..816 に対し、木にある chrome の frame
/// 和は y=538..874(画面高 874 = 下端まで)。
public struct KeyboardOcclusion: Sendable {
    /// 実効矩形。申告(reported)が無ければ nil
    public let frame: FTRect?
    /// chrome 自身と部分木の ref。この集合には「隠れている」と言わない
    private let excluded: Set<Int>
    /// Android の adjustResize で窓がキーボード上端まで縮み、覆われた要素が木から
    /// **消えている**(遮蔽ではなく脱落)形。根拠は非 excluded 要素の最下端(maxBottom)が
    /// 実効矩形の上端に一致し(差 ≤ 1pt/dp。`TapTargetGeometry.contains` と同じ丸め許容)、
    /// かつ実効矩形の上端より下へはみ出す要素が1つも無いこと。iOS は窓が縮まないため
    /// 常に false(はみ出す要素が残る。実測: Pixel 4a 実機 1267=1267 / 固定コーパス
    /// `and-form_keyboard` 1541=1541 が true・iOS 6画面と `and-maps_suggest_ime`・
    /// `and-browser_urlmenu` は要素がはみ出すため false)。
    /// **「隠れているものは数えられない」ので true だからといって「下に何も無い」とは言えない**
    public let windowResizedAboveKeyboard: Bool

    public static let none = KeyboardOcclusion(frame: nil, excluded: [], windowResizedAboveKeyboard: false)

    /// chrome が木に無ければ申告どおり・除外なし(旧ブリッジ・空葉除外で消えた場合の
    /// 後退防止。`ios-browser_startpage` と Android 全機種がこのケース)。
    /// **画面の外の申告はキーボード無し**(`KeyboardWait.onScreen`。隠れた・最小化したキーボードは nil ではなく
    /// 画面の下端より下の矩形で来る。実測: 画面高 874pt で (0,891 402x233) を「覆っている」と言っていた)。
    /// `screen` が nil(分からない)なら申告どおり
    public static func resolve(reported: FTRect?, in elements: [ElementInfo],
                               screen: FTRect?) -> KeyboardOcclusion {
        guard var reported else { return .none }
        if let screen, !KeyboardWait.onScreen(reported, screen: screen) { return .none }
        // 横向きの XCUITest は縦の座標系のままの枠(694x694 等 = 画面より高い)を申告・chrome の枠にも混ぜる(実機 iPhone 13 で再現)。
        // 画面に収まらない申告は木の `inputView` の枠に替え、収まらない chrome は実効矩形を広げる種にしない
        // (広げると画面の上半分を「キーボードの下」と断る)。ブリッジの `plausibleKeyboardFrame` の高さの規則と同じ向き —— 片方だけ変えない
        if let screen, !isPlausibleKeyboard(reported, screen: screen),
           let inputView = elements.first(where: { $0.identifier == "inputView" && isPlausibleKeyboard($0.frame, screen: screen) }) {
            reported = inputView.frame
        }
        // **OS の入力補助バー(WebView の欄の Previous / Next / Done)も覆いに入れる**: XCUITest の申告はバーを含まず、バーは申告に接しない
        // (予測変換の帯・すき間を挟む)ので交わりでは拾えない。外すと、バーの下に描かれた Web の要素を「覆われていない」と読み、撃った点が
        // バーに吸われて ✅ のまま押されていなかった(inapp-boost の XCUITest の木の照会で撃つ経路・E2E-RN の WebView。in-app ブリッジは版 341 から含めて申告する)
        let accessoryBars = KeyboardAccessoryDone.toolbars(in: elements, keyboard: reported)
        let seeds = (chromeElements(intersecting: reported, in: elements) + accessoryBars).filter { chrome in
            guard let screen else { return true }
            return isPlausibleKeyboard(chrome.frame, screen: screen)
        }
        guard !seeds.isEmpty else {
            return KeyboardOcclusion(frame: reported, excluded: [],
                                      windowResizedAboveKeyboard: resizedAboveKeyboard(
                                        frame: reported, excluded: [], in: elements))
        }
        let minX = seeds.reduce(reported.x) { min($0, $1.frame.x) }
        let minY = seeds.reduce(reported.y) { min($0, $1.frame.y) }
        let maxX = seeds.reduce(reported.x + reported.width) { max($0, $1.frame.x + $1.frame.width) }
        let maxY = seeds.reduce(reported.y + reported.height) { max($0, $1.frame.y + $1.frame.height) }
        let expanded = FTRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        // 広げた実効矩形で chrome を拾い直す —— 申告(reported)とは縁がちょうど接するだけの
        // chrome(SystemInputAssistantView が申告の直上に隣接する形)は seeds に入らないが、
        // 実効矩形には完全に収まる。ここで拾い直さないと、その部分木(地球儀キー等)が
        // 除外から漏れる
        let chrome = chromeElements(intersecting: expanded, in: elements) + accessoryBars
        var excluded: Set<Int> = []
        for c in chrome {
            excluded.insert(c.ref)
            excluded.formUnion(LocatorResolver.descendants(of: c, in: elements).map(\.ref))
        }
        return KeyboardOcclusion(frame: expanded, excluded: excluded,
                                  windowResizedAboveKeyboard: resizedAboveKeyboard(
                                    frame: expanded, excluded: excluded, in: elements))
    }

    /// 払いの指を置けない矩形 = 実効矩形に、その直上に接する Chromium の自動入力の帯(`keyboard_accessory`。Android のブラウザ)を足したもの。
    /// 帯の上から払うとページが動かない。**実効矩形には足さない**(帯の中のボタンを「キーボードの下」・縮んだ窓を「縮んでいない」と読む)
    static func swipeBlockedFrame(in snapshot: SnapshotResponse) -> FTRect? {
        guard let frame = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen).frame else { return nil }
        guard let bar = snapshot.elements.first(where: {
            $0.identifier == "keyboard_accessory" && abs($0.frame.y + $0.frame.height - frame.y) <= 1
        })?.frame else { return frame }
        return FTRect(x: frame.x, y: bar.y, width: frame.width, height: frame.y + frame.height - bar.y)
    }

    /// 実効矩形が要素の中心を覆っているか(chrome 自身・その部分木は覆われる側に数えない)。
    /// 枠は同じ木の `elements` と同じ単位(iOS=pt / Android=px)で来るので、呼び手は同じスナップショットの値を渡す
    public func coversCentre(of element: ElementInfo) -> Bool {
        guard let frame, !excluded.contains(element.ref) else { return false }
        let f = element.frame
        let cx = f.x + f.width / 2, cy = f.y + f.height / 2
        return cx >= frame.x && cx <= frame.x + frame.width && cy >= frame.y && cy <= frame.y + frame.height
    }

    /// 画面より低い枠か(縦の座標系のまま横向きに申告された枠は画面より高くなる)。Runner の `isPlausibleKeyboard` の部分集合で、
    /// 幅・左右の位置は見ない(1pt 未満の食い違いで本物の chrome を落とさない)
    static func isPlausibleKeyboard(_ f: FTRect, screen: FTRect) -> Bool {
        f.width > 0 && f.height > 0 && f.height < screen.height
    }

    private static func resizedAboveKeyboard(frame: FTRect, excluded: Set<Int>,
                                             in elements: [ElementInfo]) -> Bool {
        let candidates = elements.filter { !excluded.contains($0.ref) }
        guard !candidates.isEmpty else { return false }
        let maxBottom = candidates.reduce(-Double.greatestFiniteMagnitude) {
            max($0, $1.frame.y + $1.frame.height)
        }
        guard abs(maxBottom - frame.y) <= 1 else { return false }
        return !candidates.contains { $0.frame.y + $0.frame.height > frame.y + 1 }
    }

    private static func chromeElements(intersecting rect: FTRect,
                                       in elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter {
            guard let id = $0.identifier,
                  TapTargetGeometry.keyboardChromeIdentifiers.contains(id) else { return false }
            return ScrollGeometry.intersection(rect, $0.frame) != nil
        }
    }

    /// 「中心がソフトキーボードの下」。**chrome 自身とその部分木には言わない**
    /// (地球儀キー・変換候補バー等は覆っている側であり、覆われているとは言えない)
    public func advisory(for element: ElementInfo, operation: String = "tap") -> String? {
        guard !excluded.contains(element.ref) else { return nil }
        return TapTargetGeometry.keyboardCoveredAdvisory(element, keyboardFrame: frame, operation: operation)
    }

    public func covers(_ element: ElementInfo) -> Bool { advisory(for: element) != nil }

    /// **中心がキーボードの下でも、上端側がキーボードの上に見えている要素の、見えている部分**(人はそこを押せる)。
    /// 床は `visibleTapRect` と同じ `minimumVisibleTapExtent` × scale(新しい定数は置かない)。
    /// キーボードの部品自身・実効矩形が無い・見えている部分が床に届かないときは nil
    public func visibleAboveKeyboard(_ element: ElementInfo, scale: Double = 1) -> FTRect? {
        guard let kb = frame, !excluded.contains(element.ref) else { return nil }
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        let f = element.frame
        let visibleHeight = min(f.y + f.height, kb.y) - f.y
        guard f.y < kb.y, visibleHeight >= floor, f.width >= floor else { return nil }
        return FTRect(x: f.x, y: f.y, width: f.width, height: visibleHeight)
    }

    /// キーボードの部品(chrome 自身とその部分木)か。アプリの要素として数えない呼び手が使う
    public func isKeyboardChrome(_ element: ElementInfo) -> Bool { excluded.contains(element.ref) }
}
