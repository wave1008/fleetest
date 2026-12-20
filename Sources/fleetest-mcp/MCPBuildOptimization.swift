extension MCPServer {
    /// このモジュール(fleetest-mcp)が最適化付きでコンパイルされたか(DR-350)。`_isDebugAssertConfiguration` は評価したモジュールの
    /// 設定で決まるので、このモジュールの中で評価する(inlinable にしない)
    static var moduleIsOptimized: Bool { !_isDebugAssertConfiguration() }
}
