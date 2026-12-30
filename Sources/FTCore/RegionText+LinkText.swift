import CoreGraphics
import Foundation
import ImageIO
import Vision

extension RegionText {
    /// 覆いの確かめの追加の読みを予算つきで走らせ、諦めた読みを `abandonedInFlight` に数える(戻ったら引く)。数えないと、裏で走り続ける
    /// 読みの後ろへ次のステップの読みを積む(`shouldTakeShortcut`)
    static func countingAbandoned<T: Sendable>(budget: Duration = RegionText.occlusionBudget,
                                               _ work: @escaping @Sendable () async -> T) async -> Budgeted<T> {
        let outcome = await TaskBudget.run(budget, onLateFinish: { (_: T, _: Duration) in
            noteAbandoned(-1)
            lateFinishObserverForTesting?()
        }, work)
        if case .exhausted = outcome { noteAbandoned(+1) }
        return outcome
    }

    public struct LinkLocation: Sendable {
        /// 見つかった位置(画面座標)。nil = どの段でも見つからなかった
        public let point: (x: Double, y: Double)?
        /// 読めた行(失敗文言に添える)。最後に読んだ段のもの
        public let lines: [String]
        public let attempts: Int
    }

    /// `frame`(画面座標)を切り出して OCR で読み、`linkText` が描かれている位置を返す。
    /// 拡大段(`upscaleLadder`)は `resolve` と同じ規則: 読めるまで上げ、**1行も読めなければ止める**。
    /// 等倍で0行のときは、文字の在る範囲へ切り直して等倍から読み直す(1回だけ。横に極端に長い切り出しは描かれた文字も読めない =
    /// `readTextRegion` の doc。タブレットの幅いっぱいの段落 2496×42 で実測)。位置は切り直した矩形から画面へ戻す
    /// `elementTexts` = 読む対象の要素のラベル・値(言語を決める材料。探す語が ASCII でも要素が和文なら日本語を足す)。
    /// nil = 画像不正 / crop が作れない / OCR が失敗
    public static func locateLink(linkText: String, pngData: Data, frame: FTRect, screen: FTRect,
                                  elementTexts: [String] = [],
                                  cropPadding: CGFloat = 0) async -> LinkLocation? {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(source, 0, nil),
              var rect = OcclusionCrop.rect(frame: frame, screen: screen,
                                            imageWidth: full.width, imageHeight: full.height,
                                            cropPadding: cropPadding),
              var cropped = full.cropping(to: rect) else { return nil }
        let languages = languages(forAny: [linkText] + elementTexts)
        var lastLines: [String] = []
        var attempts = 0
        var narrowed = false
        var index = 0
        while index < upscaleLadder.count {
            let step = upscaleLadder[index]
            attempts += 1
            let crop = enlarged(cropped, by: step)
            let start = Date()
            let observations: [RecognizedTextObservation]
            do {
                observations = try await recognizeObservations(crop, languages: languages, use: .textMatching)
            } catch {
                VisionUsageLedger.record(ok: false, ms: Date().timeIntervalSince(start) * 1000)
                return nil
            }
            VisionUsageLedger.record(ok: true, ms: Date().timeIntervalSince(start) * 1000)
            var lines: [String] = []
            // 全部の行を読んでから返す(呼び手が読みを要素のテキストと突き合わせる = LinkTextLocator.readMatchesElement)
            var found: (x: Double, y: Double)?
            var candidates: [RecognizedText] = []
            for observation in observations {
                guard let candidate = observation.topCandidates(1).first else { continue }
                lines.append(candidate.string)
                candidates.append(candidate)
                guard found == nil, let range = LinkTextLocator.range(of: linkText, in: candidate.string),
                      let box = candidate.boundingBox(for: range),
                      let point = LinkTextLocator.screenPoint(
                        normalizedBox: box.boundingBox.cgRect, crop: rect,
                        imageWidth: full.width, imageHeight: full.height, screen: screen)
                else { continue }
                found = point
            }
            // 1行の中で見つからなければ、縦に連なる隣の行と繋いで探す(語が折り返しで2行に割れた形)
            if found == nil,
               let match = LinkTextLocator.crossLineMatch(
                of: linkText, lines: candidates.map { ($0.string, $0.boundingBox(for: $0.string.startIndex..<$0.string.endIndex)?.boundingBox.cgRect ?? .zero) }) {
                let candidate = candidates[match.lineIndex]
                let utf16 = candidate.string.utf16
                if let lo = utf16.index(utf16.startIndex, offsetBy: match.utf16Range.lowerBound, limitedBy: utf16.endIndex),
                   let hi = utf16.index(utf16.startIndex, offsetBy: match.utf16Range.upperBound, limitedBy: utf16.endIndex),
                   let box = candidate.boundingBox(for: lo..<hi) {
                    found = LinkTextLocator.screenPoint(
                        normalizedBox: box.boundingBox.cgRect, crop: rect,
                        imageWidth: full.width, imageHeight: full.height, screen: screen)
                }
            }
            if let found { return LinkLocation(point: found, lines: lines, attempts: attempts) }
            lastLines = lines
            if lines.isEmpty {
                guard index == 0, !narrowed, let region = try? await textRegion(in: cropped, horizontalPaddingRatio: linkRegionHorizontalPaddingRatio),
                      let cut = cropped.cropping(to: region) else { break }
                narrowed = true
                rect = CGRect(x: rect.integral.minX + region.minX, y: rect.integral.minY + region.minY,
                              width: region.width, height: region.height)
                cropped = cut
                continue
            }
            index += 1
        }
        return LinkLocation(point: nil, lines: lastLines, attempts: attempts)
    }
}
