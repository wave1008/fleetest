// `AppDriver.webPageEdge` は既定実装(nil)を持つので、包むドライバが素通しを忘れてもコンパイルが通り、黙って聞かなくなる

import XCTest

final class WebPageEdgeForwardingTests: XCTestCase {
    /// ページの焦点(`pageFocus`)を素通しするドライバは、こちらも素通しする
    func testEveryWrapperForwardsTheQuestion() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        var wrappers = 0
        for module in ["FTCore", "FTBridgeClient"] {
            let folder = sources.appendingPathComponent(module)
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".swift") {
                // 要件と既定実装の宣言・木の先のブリッジを呼ぶ終点は包む側ではない
                if ["AppDriver.swift", "BridgeClient.swift"].contains(name) { continue }
                let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
                guard text.contains("func pageFocus(_ request: PageFocusRequest)") else { continue }
                wrappers += 1
                XCTAssertTrue(text.contains("func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double)") && text.contains(".webPageEdge(toward: finger, motionSeconds: motionSeconds)"), name)
            }
        }
        XCTAssertGreaterThanOrEqual(wrappers, 9, "走査が外れた")
    }
}
