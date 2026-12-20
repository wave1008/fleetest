/// 本体のモジュールが最適化付きでコンパイルされたか(Package.swift が本体のターゲットに debug でも `-O` を付ける = DR-350)。
/// `_isDebugAssertConfiguration` は**評価した側のモジュール**の設定で決まるので、FTCore の中で評価する(inlinable にしない)
public enum BuildOptimization {
    public static var coreIsOptimized: Bool { !_isDebugAssertConfiguration() }
}
