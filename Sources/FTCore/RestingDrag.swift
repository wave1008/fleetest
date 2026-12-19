/// 慣性を残さずに終えるドラッグ(`StepExecutor.slowDrag` = 探索の寄せ・逆走査など)をドライバ層へ運ぶ TaskLocal と、その経路の計画。
/// AppDriver の `drag` のシグネチャ(包むドライバが10個以上)を変えないための経路(`SettleOverride` と同じ形)。
/// **読むのは AndroidDriver.drag と iOS の `BridgeClient.drag` / `systemUIDrag`**(iOS は経路を `DragRequest.path` で両ブリッジへ渡す)。
/// 単位は木の座標(Android px / iOS pt)。iOS も同じ数字のまま pt で SwiftUI・RN・Compose・Flutter の一覧に慣性が出なかった。
///
/// 形: 速く大半を動かす → 0.3 秒で減速 → 最後の少しを遅く動かす → 止まって離す。一定の遅さ(120 px/s)で全部を動かすのと
/// 同じく慣性を残さず、780px で 3.5〜3.8 秒が約 1.5 秒になる(Emulator・View/XML・Compose・Flutter・RN の E2E の一覧で実測)。
/// **「速く動かして止まってから離す」だけにしない** —— RN の一覧は止まった時間を見ずに直前の速さで慣性を出した(780px が約 1060px 動いた)。
/// 遅い区間を 0.3 秒以上取ると RN も慣性を出さなかった
public enum RestingDrag {
    @TaskLocal public static var requested: Bool = false

    /// 速く動かす区間の時間(秒)
    static let fastSeconds = 0.3
    /// 減速の区間の時間(秒)と距離の上限(px)・総距離に対する上限の割合。300 px/s 以下で減速する(実測した形は 780px のうち 80〜90px)
    static let easeSeconds = 0.3
    static let easeMaxPx = 90.0
    static let easeMaxFraction = 0.15
    /// 最後の遅い区間の距離の上限(px)・割合と速さ(px/s)。速さは逆走査の一定の遅さ(`StepExecutor.reverseSweepDragSpeed` = 120)の半分。
    /// 20px を 0.33 秒 = RN でも慣性を出さなかった最後の区間(実測 20px / 0.3 秒)と同じ
    static let tailMaxPx = 20.0
    static let tailMaxFraction = 0.05
    static let tailSpeedPxPerSecond = 60.0
    /// 終点で止まる時間(秒)。離す直前の速さを 0 にする
    static let holdSeconds = 0.1

    /// 点と時刻の列(t は秒)。**一定の遅さの所要(`linearDurationMs`)より短くならないなら nil** = 呼び手は従来の一定の遅さで撃つ
    /// (短いドラッグは今のままで速い。減速の形の所要は最大 約 1.03 秒)。距離 0 も nil
    public static func points(fromX: Double, fromY: Double, toX: Double, toY: Double, linearDurationMs: Int) -> [GesturePoint]? {
        let dx = toX - fromX, dy = toY - fromY
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0 else { return nil }
        let tailPx = min(tailMaxPx, distance * tailMaxFraction)
        let easePx = min(easeMaxPx, distance * easeMaxFraction)
        let tailSeconds = tailPx / tailSpeedPxPerSecond
        let total = fastSeconds + easeSeconds + tailSeconds + holdSeconds
        guard total * 1000 < Double(linearDurationMs) else { return nil }
        func at(_ travelled: Double, _ t: Double) -> GesturePoint {
            let f = travelled / distance
            return GesturePoint(x: fromX + dx * f, y: fromY + dy * f, t: t)
        }
        let fastEnd = distance - easePx - tailPx
        return [
            at(0, 0),
            at(fastEnd, fastSeconds),
            at(fastEnd + easePx, fastSeconds + easeSeconds),
            GesturePoint(x: toX, y: toY, t: fastSeconds + easeSeconds + tailSeconds),
            GesturePoint(x: toX, y: toY, t: total),
        ]
    }
}
