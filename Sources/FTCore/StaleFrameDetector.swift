// StaleFrameDetector.swift
// 「木は変わったのに絵が前回とバイト同一 = 表示が凍結した古いフレームを返し続けている」の検知。
// MCP(ft_screenshot)と DSL の occlusion-guard(FM 照合前のスクショ)が**同じ判定を共有する**
// (MCPServer+Driver.swift は転送、StepExecutor+Assert.swift の occlusionFlip が配線元)。

import Foundation

public enum StaleFrameDetector {
    /// 1回分の観測(画像ハッシュ×木指紋)。呼び出し側が次回比較用に保持する
    public struct Record: Equatable, Sendable {
        public let imageHash: Int
        public let treeFingerprint: Int

        public init(imageHash: Int, treeFingerprint: Int) {
            self.imageHash = imageHash
            self.treeFingerprint = treeFingerprint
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
    /// 木指紋が変化したとき。**呼び出し側は返った record を必ず保存すること** —— ここで指紋を
    /// 新しい木へ更新するため、同じ凍結フレームへの注記は最初の1回だけになる(意図した設計。
    /// 記録を更新しない案は、静止画面の連写で木の自然な揺れを拾い誤検知を積む)
    public static func judge(png: Data, elements: [ElementInfo],
                             previous: Record?) -> (record: Record, isStale: Bool) {
        let record = Record(imageHash: hashBytes(png), treeFingerprint: treeFingerprint(of: elements))
        let isStale = previous.map {
            $0.imageHash == record.imageHash && $0.treeFingerprint != record.treeFingerprint
        } ?? false
        return (record, isStale)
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

    public static func showsPreviousValue(observed: String, expected: String, previous: String?) -> Bool {
        guard let previous else { return false }
        let p = TranscriptMatch.normalize(previous)
        guard !p.isEmpty, p != TranscriptMatch.normalize(expected) else { return false }
        return TranscriptMatch.judge(transcript: observed, expected: previous).state == .fullyVisible
    }
}
