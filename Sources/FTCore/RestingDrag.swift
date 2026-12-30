/// 慣性を残さずに終えるドラッグ(`StepExecutor.slowDrag` = 探索の寄せ・逆走査など、`hintDrag` = iOS の近い対象への跳躍)をドライバ層へ運ぶ TaskLocal と、その経路の計画。
/// AppDriver の `drag` のシグネチャ(包むドライバが10個以上)を変えないための経路(`SettleOverride` と同じ形)。
/// **読むのは AndroidDriver.drag と iOS の `BridgeClient.drag` / `systemUIDrag`**(iOS は経路を `DragRequest.path` で両ブリッジへ渡す)。
/// 単位は木の座標(Android px / iOS pt)。iOS も同じ数字のまま pt で SwiftUI・RN・Compose・Flutter の一覧に慣性が出なかった。
///
/// 形: 速く大半を動かす → 0.3 秒で減速 → 最後の少しを遅く動かす → 止まって離す(`Shape.standard`)。一定の遅さ(120 px/s)で全部を動かすのと
/// 同じく慣性を残さず、780px で 3.5〜3.8 秒が約 1.5 秒になる(Emulator・View/XML・Compose・Flutter・RN の E2E の一覧で実測)。
/// **「速く動かして止まってから離す」だけにしない** —— RN の一覧は止まった時間を見ずに直前の速さで慣性を出した(780px が約 1060px 動いた)。
/// 遅い区間を 0.3 秒以上取ると RN も慣性を出さなかった。`fastSwipe` が有効なら `Shape.fast(for:)` の短い形を使う
/// (尾は遅い区間より短いが、速い区間を 0.3 秒に延ばした形で iOS・Android の RN も慣性 0 = PT-22)
public enum RestingDrag {
    @TaskLocal public static var requested: Bool = false

    /// 経路の形(区間の時間・距離の上限・速さ)。単位は木の座標(Android px / iOS pt)
    public struct Shape: Sendable, Equatable {
        /// 速く動かす区間の時間(秒)
        public let fastSeconds: Double
        /// 減速の区間の時間(秒)と距離の上限・総距離に対する上限の割合
        public let easeSeconds: Double
        public let easeMaxPx: Double
        public let easeMaxFraction: Double
        /// 最後の遅い区間の距離の上限・割合と速さ(/s)
        public let tailMaxPx: Double
        public let tailMaxFraction: Double
        public let tailSpeedPxPerSecond: Double
        /// 終点で止まる時間(秒)
        public let holdSeconds: Double

        /// 従来の形。300 px/s 以下で減速し(実測した形は 780px のうち 80〜90px)、最後の 20px を 0.33 秒で這う
        /// (RN でも慣性を出さなかった最後の区間 = 実測 20px / 0.3 秒)。速さは逆走査の一定の遅さ(120)の半分
        public static let standard = Shape(fastSeconds: 0.3, easeSeconds: 0.3, easeMaxPx: 90, easeMaxFraction: 0.15,
                                           tailMaxPx: 20, tailMaxFraction: 0.05, tailSpeedPxPerSecond: 60, holdSeconds: 0.1)
    }

    /// 経路の形。**`StepExecutor.slowDrag` だけが立てる**(`requested` と同じ運び方)
    @TaskLocal public static var shape: Shape = .standard

    /// 点と時刻の列(t は秒)。**一定の遅さの所要(`linearDurationMs`)より短くならないなら nil** = 呼び手は従来の一定の遅さで撃つ
    /// (短いドラッグは今のままで速い。減速の形の所要は最大 約 1.03 秒)。距離 0 も nil
    public static func points(fromX: Double, fromY: Double, toX: Double, toY: Double, linearDurationMs: Int,
                              shape: Shape = RestingDrag.shape) -> [GesturePoint]? {
        let fastSeconds = shape.fastSeconds, easeSeconds = shape.easeSeconds, holdSeconds = shape.holdSeconds
        let dx = toX - fromX, dy = toY - fromY
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0 else { return nil }
        let tailPx = min(shape.tailMaxPx, distance * shape.tailMaxFraction)
        let easePx = min(shape.easeMaxPx, distance * shape.easeMaxFraction)
        let tailSeconds = tailPx / shape.tailSpeedPxPerSecond
        let total = fastSeconds + easeSeconds + tailSeconds + holdSeconds
        guard total * 1000 < Double(linearDurationMs) else { return nil }
        func at(_ travelled: Double, _ t: Double) -> GesturePoint {
            let f = travelled / distance
            return GesturePoint(x: fromX + dx * f, y: fromY + dy * f, t: t)
        }
        let fastEnd = distance - easePx - tailPx
        var points = [at(0, 0), at(fastEnd, fastSeconds)]
        if easeSeconds > 0 { points.append(at(fastEnd + easePx, fastSeconds + easeSeconds)) }
        if tailSeconds > 0 { points.append(GesturePoint(x: toX, y: toY, t: fastSeconds + easeSeconds + tailSeconds)) }
        if holdSeconds > 0 { points.append(GesturePoint(x: toX, y: toY, t: total)) }
        return points
    }
}

extension RestingDrag {
    /// `fastSwipe` の実効値。**プロファイルが false なら常に無効**(ステップは切る方向だけ効く)
    public static func fastSwipeEffective(profile: Bool, step: Bool?) -> Bool { profile && (step ?? true) }
}

extension RestingDrag.Shape {
    /// 根拠 = PT-22(実測): iOS / Android の 8 フレームワーク・iOS の両モードで慣性 0・移動量は従来の形と同等。
    /// 最速の安全な形より 1 段遅くして余裕を持たせた(速い区間 0.1 秒は移動量が 0.66 まで落ちる回があった)
    static func fastShape(fastSeconds: Double, android: Bool) -> RestingDrag.Shape {
        // **Android は最後の遅い区間をタッチのしきい値(8dp ≒ 22px)より長く取る**: 一覧の端に当たる寄せで、遅い区間が 10px だと
        // View/XML の一覧が端の 12px 手前で止まった(20px で 2px 手前・40px で端。区間の長さだけで決まる = 寄せの後に払いが1本増えた)。
        // 速さは慣性 0 を確かめた 200px/s の1段下。iOS(pt)は 10pt で端まで届き、払いの増えた画面は無かった
        android
            ? RestingDrag.Shape(fastSeconds: fastSeconds, easeSeconds: 0, easeMaxPx: 0, easeMaxFraction: 0,
                                tailMaxPx: 40, tailMaxFraction: 0.15, tailSpeedPxPerSecond: 120, holdSeconds: 0)
            : RestingDrag.Shape(fastSeconds: fastSeconds, easeSeconds: 0, easeMaxPx: 0, easeMaxFraction: 0,
                                tailMaxPx: 10, tailMaxFraction: 0.05, tailSpeedPxPerSecond: 60, holdSeconds: 0)
    }

    /// スワイプを高速化する(`fastSwipe`)ときの形。**網羅の switch(default を置かない)** = 語彙を足した日にコンパイルで止める。
    /// 速い区間は Compose 0.2 秒・他 0.3 秒(Compose は 0.1 秒でも従来と同じだけ動いた)。UIKit・不明(nil)は未計測なので従来の形
    public static func fast(for framework: AppUIFramework?, android: Bool) -> RestingDrag.Shape {
        guard let framework else { return .standard }
        switch framework {
        case .compose: return fastShape(fastSeconds: 0.2, android: android)
        case .flutter, .reactNative, .swiftUI, .androidView: return fastShape(fastSeconds: 0.3, android: android)
        case .uikit: return .standard
        }
    }
}
