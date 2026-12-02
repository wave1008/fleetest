import Foundation

/// 撃つ点を覆うもの(キーボード・アプリの上に出た別ウィンドウ)。**判定だけを共有し、文言は呼び手が持つ**(対処が呼び手ごとに違う =
/// 文中リンクの断りと XCUITest の木で押す断り)。材料はブリッジの申告だけ(`CoordinateGuards.keyboardFrame` / `OverlayWindowOcclusion`)
public enum PointCover: Equatable, Sendable {
    case keyboard, overlayWindow

    public static func at(x: Double, y: Double, in snapshot: SnapshotResponse) -> PointCover? {
        if CoordinateGuards.keyboardFrame(containing: x, y, in: snapshot) != nil { return .keyboard }
        let overlays = OverlayWindowOcclusion.resolve(reported: snapshot.overlayWindowFrames).frames
        if overlays.contains(where: { x >= $0.x && x <= $0.x + $0.width && y >= $0.y && y <= $0.y + $0.height }) {
            return .overlayWindow
        }
        return nil
    }
}
