// 落ちたステップに添える絵(`StepOutcome.evidenceImage` / `evidenceSource`)を選ぶ。呼び手(FTRuntime)がレポートのステップ行の下に置き、
// ファイル名の印を出どころで分ける。

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// `StepOutcome.evidenceImage` の出どころ
public enum EvidenceImageSource: Sendable, Equatable {
    /// このステップの画像の判定(分類器・画像の照合・リンク文字の OCR)が使った絵
    case judgment
    /// 直前の通った単数の findImage / existImage が照合した絵(このステップは自分の絵を持たずに落ちた)
    case precedingImageMatch
    /// 可視性検証が「見えない」とした要素の切り抜き(FM・OCR に渡すのと同じ `OcclusionCrop.rect`)
    case visibilityCheck
}

/// 可視性検証が赤とした絵と要素の枠。**切り抜くのはステップが落ちたときだけ**(見えるまで待つ間は赤の回ごとに控えを置き換えるだけ =
/// 待ちの周回ごとに PNG を解いて切り直さない)。class = 切り抜きの結果を控える(落ちたステップで絵と出どころの両方が読む = 2回切らない)
final class VisibilityFailureCrop {
    let screenshot: Data
    let frame: FTRect
    let screen: FTRect

    init(screenshot: Data, frame: FTRect, screen: FTRect) {
        self.screenshot = screenshot
        self.frame = frame
        self.screen = screen
    }

    /// 切り抜いた PNG。切れなければ nil(呼び手は絵を添えないだけ)。余白は `OcclusionVerifier.cropPadding` の既定(24px)と同じ = FM が見た絵と同じ範囲
    private(set) lazy var croppedPNG: Data? = Self.crop(screenshot, frame: frame, screen: screen, cropPadding: 24)

    private static func crop(_ screenshot: Data, frame: FTRect, screen: FTRect, cropPadding: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithData(screenshot as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let rect = OcclusionCrop.rect(frame: frame, screen: screen, imageWidth: full.width,
                                            imageHeight: full.height, cropPadding: cropPadding),
              let crop = full.cropping(to: rect) else { return nil }
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, crop, nil)
        return CGImageDestinationFinalize(dst) ? out as Data : nil
    }
}

extension StepExecutor {
    /// 落ちたステップに添える絵: 自分の判定の絵 > 可視性検証の切り抜き > 直前のステップの照合の絵(入口で移した `precedingImageMatchScreenshot`)。
    /// 通ったステップは持たない
    func failureEvidenceImage(_ status: StepResult.Status) -> Data? {
        guard !Self.isSuccess(status) else { return nil }
        return classifierScreenshotThisStep ?? visibilityFailureThisStep?.croppedPNG ?? precedingImageMatchScreenshot
    }

    /// `failureEvidenceImage` と同じ順で出どころを言う(切り抜けなかった可視性検証は飛ばす = 絵と出どころを食い違わせない)
    func failureEvidenceSource(_ status: StepResult.Status) -> EvidenceImageSource? {
        guard !Self.isSuccess(status) else { return nil }
        if classifierScreenshotThisStep != nil { return .judgment }
        if visibilityFailureThisStep?.croppedPNG != nil { return .visibilityCheck }
        return precedingImageMatchScreenshot != nil ? .precedingImageMatch : nil
    }
}
