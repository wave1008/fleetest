// StaleFrameDetector.swift
// 「木は変わったのに絵が前回とバイト同一 = 表示が凍結した古いフレームを返し続けている」の検知。
// MCP(ft_screenshot)と DSL の occlusion-guard(FM 照合前のスクショ)が**同じ判定を共有する**
// (MCPServer+Driver.swift は転送、StepExecutor+Assert.swift の occlusionFlip が配線元)。

import Foundation

public enum StaleFrameDetector {
    /// 木をどのブリッジから読んだか。**同じ画面でも出どころが違えば要素数・型・枠が違う**ので、指紋は同じ出どころ同士だけで比べる
    public enum TreeSource: Hashable, Sendable {
        /// 主ドライバ(inapp-boost モードなら in-app)
        case main
        /// inapp-boost モードが XCUITest へ照会した木
        case xcuitest
        /// 主ドライバが WebView の画面を画面ごと XCUITest へ委譲した木。**主ドライバの木に WebView が居て、中身を読めなかった**ことを含意する
        case delegated

        /// 主ドライバの snapshot の出どころ(WebView の委譲は主ドライバの中で XCUITest の木に替わる)。
        /// XCUITest へ直接照会した木には使わない(木は自分の出どころを名乗らない。照会した側が `.xcuitest` を渡す)
        public init(ofMainDriver snapshot: SnapshotResponse) {
            let delegated = [WebViewPath.delegated, WebViewPath.delegatedEmpty]
            self = snapshot.webViewPath.map(delegated.contains) == true ? .delegated : .main
        }
    }

    /// 1つの絵の観測(画像ハッシュ×出どころごとの木指紋)。呼び出し側が次回比較用に保持する
    public struct Record: Equatable, Sendable {
        public let imageHash: Int
        /// **この絵と組で観測した**木の指紋だけ(絵が変わったら捨てる = 前の画面の木と比べない)
        public let treeFingerprints: [TreeSource: Int]
        /// この絵と組で最後に観測した主ドライバの画面に WebView が居たか(`.main` と `.delegated` は木を比べられないが、これは比べられる)。未観測は nil
        public let mainShowsWebView: Bool?

        public init(imageHash: Int, treeFingerprints: [TreeSource: Int], mainShowsWebView: Bool?) {
            self.imageHash = imageHash
            self.treeFingerprints = treeFingerprints
            self.mainShowsWebView = mainShowsWebView
        }
    }

    /// PNG 生バイトのハッシュ。**縮小前のバイト列**を渡すこと —— JPEG 再エンコードは決定的でない
    /// 可能性があるため、比較は常に生 PNG で行う。バイト列を明示して全部畳む(`combine(data)` は格納の形によって
    /// 中身を畳まない = 実機 iOS の in-app の指紋で観測。macOS では再現していないが、外れると古い絵を黙って通す)
    public static func hashBytes(_ data: Data) -> Int {
        var hasher = Hasher()
        data.withUnsafeBytes { hasher.combine(bytes: $0) }
        return hasher.finalize()
    }

    /// 要素木の軽量指紋。要素数 + 各要素の (type, identifier, label, frame の整数丸め) を畳む。
    /// **ref は含めない**: MCP 層が snapshot ごとに ref へオフセットを掛けて世代管理するため、
    /// 同じ木でも取得経路(native のまま/セッション ref に振り直し済み)で番号が変わり得る。
    /// 含めると同じ木を「別物」と誤検知して鮮度警告が誤検知になる。
    /// **単独では「木が安定したまま絵だけ古い」形を拾えない**(木を比べる方法の限界)。
    /// judge はこれを画像ハッシュとの併用で補う
    public static func treeFingerprint(of elements: [ElementInfo]) -> Int {
        var hasher = Hasher()
        hasher.combine(elements.count)
        for element in elements {
            hasher.combine(element.type)
            hasher.combine(element.identifier)
            hasher.combine(element.label)
            hasher.combine(Int(saturating: element.frame.x.rounded()))
            hasher.combine(Int(saturating: element.frame.y.rounded()))
            hasher.combine(Int(saturating: element.frame.width.rounded()))
            hasher.combine(Int(saturating: element.frame.height.rounded()))
        }
        return hasher.finalize()
    }

    /// 判定+記録更新を1関数に閉じる。isStale = previous があり、画像がバイト同一なのに
    /// **同じ出どころの**木指紋が変化したときか、主ドライバの画面に WebView が現れた・消えたとき(出どころが替わっただけの回は、その出どころの基準を置くだけ)。**呼び出し側は返った record を必ず保存すること** —— ここで指紋を
    /// 新しい木へ更新するため、同じ凍結フレームへの注記は最初の1回だけになる(意図した設計。
    /// 記録を更新しない案は、静止画面の連写で木の自然な揺れを拾い誤検知を積む)
    public static func judge(png: Data, elements: [ElementInfo], treeSource: TreeSource,
                             previous: Record?) -> (record: Record, isStale: Bool) {
        let imageHash = hashBytes(png)
        let fingerprint = treeFingerprint(of: elements)
        let comparable = previous?.imageHash == imageHash ? previous : nil
        var fingerprints = comparable?.treeFingerprints ?? [:]
        let showsWebView: Bool? = switch treeSource {
        case .main: elements.contains { $0.type == "webView" }
        case .delegated: true
        case .xcuitest: nil
        }
        let treeChanged = fingerprints[treeSource].map { $0 != fingerprint } ?? false
        let webViewChanged = showsWebView.flatMap { now in comparable?.mainShowsWebView.map { $0 != now } } ?? false
        if webViewChanged { fingerprints = [:] }   // どれも前の画面の木
        fingerprints[treeSource] = fingerprint
        return (Record(imageHash: imageHash, treeFingerprints: fingerprints,
                       mainShowsWebView: showsWebView ?? comparable?.mainShowsWebView), treeChanged || webViewChanged)
    }

    /// 一度古いと判定した絵(`knownStaleImageHash`)と**バイト同一の絵はまだ古い**。`judge` は記録を新しい木へ
    /// 更新するので、同じ凍結の絵が次のステップでは古いと言えず、その絵で判定していた(実測 E2E-RN の WebView:
    /// タップ後の select で古いと見送った `wv_result=-` の絵を、次の textIs が 7 秒撮り続けて OCR だけで赤にした)。
    /// 覚えるのは古いと判定した絵の1枚だけ・絵が変わったら忘れる(呼び手の責務)
    public static func isKnownStale(png: Data, knownStaleImageHash: Int?) -> Bool {
        guard let knownStaleImageHash else { return false }
        return hashBytes(png) == knownStaleImageHash
    }

    /// FM が読んだ文字が、**その要素の1つ前に緑だった値**(期待文字列と違う)なら、絵が古いまま木だけ新しくなった形。
    /// 全バイト比較(`judge`)は1回しか機会が無く、1画素でも違うと基準が上書きされて以後発火しない穴を、文字で塞ぐ。
    /// 前の値と無関係な文字が描かれていれば false(従来どおり赤)。読んだ文字が無い・前の値が無い・前の値が今の期待と
    /// 同じ(= 古い絵ではなく単なる不一致)も false。誤読は `TranscriptMatch.judge` の許容に任せる(OCR は足さない)
    /// 足跡 `stale-frame` の材料(測る口: OI-552): 指紋を変えた木の差を、指紋と同じ欄(type・id・label・整数の枠)で要約する。
    /// 要素の鍵は type#id|label(同じ鍵が複数あれば出現順で対にする)。例は各 `exampleLimit` 件まで
    public static func treeDiffFacts(before: [ElementInfo], after: [ElementInfo],
                                     exampleLimit: Int = 3) -> [String: String] {
        func key(_ e: ElementInfo) -> String { "\(e.type)#\(e.identifier ?? "")|\(e.label ?? "")" }
        func box(_ r: FTRect) -> [Int] {
            [r.x, r.y, r.width, r.height].map { Int(saturating: $0.rounded()) }
        }
        var pool: [String: [[Int]]] = [:]
        for e in before { pool[key(e), default: []].append(box(e.frame)) }
        var added: [String] = []
        var moved: [String] = []
        for e in after {
            let k = key(e)
            let b = box(e.frame)
            guard var list = pool[k], !list.isEmpty else { added.append(k); continue }
            let old = list.removeFirst()
            pool[k] = list
            if old != b { moved.append("\(k) \(old.map(String.init).joined(separator: ","))→\(b.map(String.init).joined(separator: ","))") }
        }
        var removed: [String] = []
        for e in before {
            let k = key(e)
            guard pool[k]?.isEmpty == false else { continue }
            removed.append(k)
            pool[k]?.removeFirst()
        }
        func summary(_ xs: [String]) -> String {
            xs.isEmpty ? "0" : "\(xs.count): " + xs.prefix(exampleLimit).joined(separator: " / ")
        }
        return ["treeCount": "\(before.count)→\(after.count)", "added": summary(added),
                "removed": summary(removed), "moved": summary(moved)]
    }

    /// 木の変化が、対象に重ならない要素が**足されただけ・消えただけ**か(対象は前の木にも同じ type・id・label・値・枠で居る)。
    /// 足された物と消えた物が両方ある回(動いた・文字が替わった)は言わない。対象でない要素の値の変化は数えない(一覧の値は送れる量で変わる)。
    /// 絵が同じまま木がこう変わっても、対象の見え方が変わる理由は無い = 絵が古いとは言わない。前の絵で「描かれていない」と読めた対象が、
    /// 一覧の行が木に遅れて出入りしただけで緑に抜けた(E2EY-CMP の縮んだ見出し: 行が 39→42 / 42→39 の回が緑・変わらない回は赤)
    public static func rowsOnlyCameOrWentAwayFromTarget(_ target: ElementInfo, before: [ElementInfo], after: [ElementInfo]) -> Bool {
        func fingerprint(_ e: ElementInfo) -> String {
            let frame = [e.frame.x, e.frame.y, e.frame.width, e.frame.height].map { String(Int(saturating: $0.rounded())) }
            return ([e.type, e.identifier ?? "", e.label ?? ""] + frame).joined(separator: "\u{1F}")
        }
        func missing(from others: [ElementInfo], in elements: [ElementInfo]) -> [ElementInfo] {
            var remaining = others.reduce(into: [String: Int]()) { $0[fingerprint($1), default: 0] += 1 }
            return elements.filter { e in
                let key = fingerprint(e)
                guard let n = remaining[key], n > 0 else { return true }
                remaining[key] = n - 1
                return false
            }
        }
        // 照合は木に載っている枠で行う。呼び手の `target` は、削られた枠を戻した後の枠を持つことがある(重なりはその広い方で見る)
        let inTree = after.first { $0.ref == target.ref } ?? target
        guard before.contains(where: { fingerprint($0) == fingerprint(inTree) && $0.value == inTree.value }) else { return false }
        let added = missing(from: before, in: after), removed = missing(from: after, in: before)
        guard added.isEmpty || removed.isEmpty else { return false }
        // 送る容器の外に丸ごと居る行は描かれていない(E2EY-CMP: 縮んだヘッダの下から始まる一覧の行が、木では見出しの枠に数 pt 重なる)
        func isDrawn(_ e: ElementInfo, in elements: [ElementInfo]) -> Bool {
            guard let index = elements.firstIndex(where: { $0.ref == e.ref }),
                  let scroller = ContainerGeometry.nearestScrollableAncestor(of: e, at: index, in: elements) else { return true }
            return overlaps(e.frame, scroller.frame)
        }
        func overlaps(_ a: FTRect, _ b: FTRect) -> Bool {
            ScrollGeometry.intersection(a, b).map { $0.width > 0 && $0.height > 0 } ?? false
        }
        return !added.contains { overlaps($0.frame, target.frame) && isDrawn($0, in: after) }
            && !removed.contains { overlaps($0.frame, target.frame) && isDrawn($0, in: before) }
    }

    public static func showsPreviousValue(observed: String, expected: String, previous: String?) -> Bool {
        guard let previous else { return false }
        let p = TranscriptMatch.normalize(previous)
        guard !p.isEmpty, p != TranscriptMatch.normalize(expected) else { return false }
        return TranscriptMatch.judge(transcript: observed, expected: previous).state == .fullyVisible
    }
}
