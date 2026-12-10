/// StepExecutor の tap だけが、in-app ブリッジへ「押す前の当たり判定で別の view に当たるなら押さずに断れ」と頼むための TaskLocal
/// (`TapRequest.handOffWhenHitElsewhere`。`RefExpectationScope` と同じ形)。
/// 立てるのは XCUITest ブリッジへ回せる(typeDriver がある)ときだけ = 断られた後の本物のタッチの送り先が無いのに頼まない。
/// ドライバ(BridgeClient)が読んで要求へ載せる。MCP・他の操作は立てない = 従来どおり押して注記だけ
public enum RealTouchHandOffScope {
    @TaskLocal public static var enabled = false

    /// `when` のときだけ `enabled` を立てて `body` を撃つ
    public static func firing<T>(when enabled: Bool, _ body: () async throws -> T) async rethrows -> T {
        try await $enabled.withValue(enabled) { try await body() }
    }
}
