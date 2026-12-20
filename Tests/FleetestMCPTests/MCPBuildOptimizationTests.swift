import XCTest
@testable import fleetest_mcp

/// MCP サーバのモジュールは debug でも最適化する(DR-350。効果の本命 = 木と注記の組み立て。Package.swift の末尾)
final class MCPBuildOptimizationTests: XCTestCase {
    func testTheMCPServerModuleIsOptimized() {
        XCTAssertTrue(MCPServer.moduleIsOptimized, "fleetest-mcp が -O でコンパイルされていない(実行ファイルのターゲットが外れた)")
    }
}
