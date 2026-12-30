// SwiftUI の ScrollView のページ単位の送りは、in-app の contentOffset ではアプリの状態(scrollPosition(id:))が追いつかないので指へ回す

import XCTest
@testable import FTCore

final class SwiftUIScrollFingerTests: XCTestCase {

    func testOnlyPagingSwiftUIScrollViewsNeedAFinger() {
        for name in ["SwiftUI.HostingScrollView", "_TtC7SwiftUIP33_ABC17HostingScrollView", "NSKVONotifying_SwiftUI.HostingScrollView"] {
            XCTAssertTrue(SwiftUIScrollFinger.isRequired(scrollViewClassName: name, isPagingEnabled: true), name)
            XCTAssertFalse(SwiftUIScrollFinger.isRequired(scrollViewClassName: name, isPagingEnabled: false),
                           "\(name): 普通の列は縦横とも in-app のまま(指は慣性で1本の量が変わる)")
        }
    }

    func testOtherScrollViewsStayInApp() {
        for name in ["UIScrollView", "UICollectionView", "RCTEnhancedScrollView", "WKScrollView", "MyApp.HostingScrollView",
                     "SwiftUI.UpdateCoalescingCollectionView"] {
            XCTAssertFalse(SwiftUIScrollFinger.isRequired(scrollViewClassName: name, isPagingEnabled: true), name)
        }
    }

    /// 動かす前に断る(動かしてから指へ回すと二重に送る)
    func testTheBridgeDecidesBeforeMoving() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let gate = try XCTUnwrap(bridge.range(of: "if SwiftUIScrollFinger.isRequired("))
        let refusal = try XCTUnwrap(bridge.range(of: "throw InAppError(501, BridgeAPI.scrollNeedsFingerPrefix"))
        let move = try XCTUnwrap(bridge.range(of: "Self.scroll(scrollView, direction: req.direction, path: req.path,"))
        XCTAssertTrue(gate.lowerBound < refusal.lowerBound && refusal.lowerBound < move.lowerBound)
    }
}
