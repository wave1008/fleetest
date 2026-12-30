// ドライバの応答が成功(200)なのに、本文が画像として使えなかった。XCUITest は撮れないとき(Simulator の画面が用意できず待ちが切れた回)に
// エラーではなく 0 バイトの PNG を返すので、ドライバの境界で「撮れなかった」に変える。
import Foundation

public struct UnreadableScreenshot: LocalizedError, StepFailureKindProviding, Equatable {
    public let byteCount: Int
    public init(byteCount: Int) { self.byteCount = byteCount }

    public var errorDescription: String? {
        byteCount == 0
            ? "the device returned an empty screenshot (0 bytes), so no picture of the screen was taken"
            : "the device returned a screenshot that is not a complete PNG (\(byteCount) bytes), so no picture of the screen was taken"
    }
    /// ドライバには届いていて、答えが使えなかった
    public var stepFailureKind: StepFailureKind? { .driverError }

    private static let signature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    private static let endChunk = Data([0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])

    /// 復号はしない(毎回の撮影で払う)。先頭の署名と末尾の IEND だけを見る = 空・PNG でない・途中で切れた、を落とす
    public static func validated(_ png: Data) throws -> Data {
        guard png.count > signature.count + endChunk.count, png.starts(with: signature),
              png.suffix(endChunk.count) == endChunk else { throw UnreadableScreenshot(byteCount: png.count) }
        return png
    }
}
