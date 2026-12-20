import XCTest
@testable import FTCore

/// 本体は debug でも最適化し、テストは最適化しない(DR-350。Package.swift の末尾)
final class BuildOptimizationTests: XCTestCase {
    func testCoreIsOptimizedAndTheTestsAreNot() {
        XCTAssertTrue(BuildOptimization.coreIsOptimized, "本体(FTCore)が -O でコンパイルされていない")
        XCTAssertTrue(_isDebugAssertConfiguration(), "テストのターゲットまで最適化されている(テストを直したときのビルドが延びる)")
    }
}
