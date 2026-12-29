// in-app の合成入力の適用範囲を縛る。
// ①ref タップで activate 不発のとき 501 → XCUITest へ回すのは SwiftUI だけ(RN・自前描画・UIKit は合成タッチが効く)
// ②スクロールの delegate 通知を合成してよい相手(アプリ自身の delegate だけ)

import XCTest
import FTCore

final class InAppSyntheticInputScopeTests: XCTestCase {
    func testOnlySwiftUIAccessibilityNodesRejectSyntheticTap() {
        for framework in AppUIFramework.allCases {
            XCTAssertEqual(framework.rejectsSyntheticTap(nodeIsView: false), framework == .swiftUI, "\(framework)")
            // UIView の要素(アラートのボタン・UIKit 部品)は SwiftUI のアプリでも合成タッチのまま
            XCTAssertFalse(framework.rejectsSyntheticTap(nodeIsView: true), "\(framework)")
        }
    }

    func testBridgeReadsTheGates() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"),
                                encoding: .utf8)
        XCTAssertTrue(bridge.contains("rejectsSyntheticTap(nodeIsView: node is UIView) == true"))
        XCTAssertTrue(bridge.contains("ScrollDelegateNotification.shouldNotify("))
    }

    private static func bridgeSource(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/\(name)"), encoding: .utf8)
    }

    private static func slice(_ code: String, from: String, to: String) throws -> String {
        let start = try XCTUnwrap(code.range(of: from), "見当たらない: \(from)")
        let end = try XCTUnwrap(code.range(of: to, range: start.upperBound..<code.endIndex), "見当たらない: \(to)")
        return String(code[start.lowerBound..<end.lowerBound])
    }

    /// 座標のタップも、activate が不発の SwiftUI の要素では合成タッチを送る前に 501 で断る(送ると何も起きないまま成功を返す)
    func testCoordinateTapRefusesBeforeTheSyntheticTouch() throws {
        let body = try Self.slice(try Self.bridgeSource("InAppBridge.swift"),
                                  from: "let hit = Self.topmostHitView(at: p)", to: "self.synthTap(hit?.window ?? window, p)")
        XCTAssertTrue(body.contains("rejectsSyntheticTap(nodeIsView: refusedNodeIsView) == true"))
        XCTAssertTrue(body.contains("throw InAppError(501, \"activate did not fire on the SwiftUI element"))
    }

    /// 撮った後に解放された SwiftUI の要素も、合成タッチを送る前に 501 で断る
    func testReleasedSwiftUINodesAreRefusedBeforeTheSyntheticTouch() throws {
        let body = try Self.slice(try Self.bridgeSource("InAppBridge.swift"), from: "guard let node = self.nodes.object(forKey: NSNumber(value: ref)) as? NSObject else {\n                // 保持ノードが無い",
                                  to: "synthFallback(try self.pageTapWindow")
        XCTAssertTrue(body.contains("rejectsSyntheticTap(nodeIsView: false) == true"))
        XCTAssertTrue(body.contains("throw InAppError(501,"))
    }

    /// アプリが止めた一覧(isScrollEnabled == false)は送らない。余地の判定の入口に入っていること
    func testDisabledScrollViewsHaveNoRoom() throws {
        let code = try Self.bridgeSource("InAppBridge.swift")
        let room = try Self.slice(code, from: "private static func hasRoom(", to: "private static func isHeldWithHiddenContent(")
        XCTAssertTrue(room.contains("sv.isScrollEnabled && hasHiddenContent(sv, finger)"))
        // 余地の計算を直に呼ぶのは2つの判定だけ(他の経路が止めた一覧を「余地あり」と読まない)
        XCTAssertEqual(code.components(separatedBy: "hasHiddenContent(").count - 1, 3)
        XCTAssertEqual(code.components(separatedBy: "throw Self.heldScrollError(").count - 1, 2, "ページと UIKit の一覧")
    }

    /// WebView の中の要素も、手前の窓に覆われていれば木から落として数える・押す前にも確かめる
    func testWebElementsAreCheckedAgainstWindowsInFront() throws {
        let code = try Self.bridgeSource("InAppBridge.swift")
        XCTAssertTrue(code.contains("InAppSnapshot.droppingCovered(captured, webView: webView,"))
        XCTAssertTrue(code.contains("coveredByFrontWindow: merged.frontWindowCover,"))
        XCTAssertTrue(code.contains("if visible.elements.isEmpty, !captured.elements.isEmpty { fullyCovered.insert(container.ref) }"))
        XCTAssertTrue(code.contains("fullyCovered.contains(base.elements[i].ref) { coveredWebViews.append(copy.ref) }"))
        XCTAssertEqual(code.components(separatedBy: "try self.pageTapWindow(ref: ref, at:").count - 1, 3, "tap・type・clear")
        let page = try Self.slice(code, from: "private func pageTapWindow(", to: "static func backToFront(")
        XCTAssertTrue(page.contains("page === owner else { throw covered(\"web view\") }"), "手前の別のページを押さない")
        XCTAssertTrue(page.contains("owner?.window?.convert(point, to: nil as UIWindow?)"), "原点のずれた窓")
        XCTAssertTrue(page.contains("window.convert(onScreen, from: nil as UIWindow?)"), "原点のずれた窓")
        let drop = try Self.slice(try Self.bridgeSource("InAppSnapshot.swift"), from: "static func droppingCovered(", to: "static func merged(")
        XCTAssertTrue(drop.contains("coveringWindow(own.convert(captured.frames[index], to: nil as UIWindow?), by: front)"))
        XCTAssertTrue(drop.contains("BridgeAPI.keptParents(parents: captured.parents, order: kept)"))
        XCTAssertTrue(drop.contains("visible.covered += Set(captured.frames.indices).subtracting(kept)"), "XCUITest の木の照会が覆われた要素を採らない")
    }

    func testNotifiesAppDelegates() {
        XCTAssertTrue(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "E2EYApp.ChatViewController", scrollViewClassName: "UITableView"))
        XCTAssertTrue(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "_TtC9MySwiftUIApp8Delegate", scrollViewClassName: "UIScrollView"))
        XCTAssertTrue(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "RCTScrollView", scrollViewClassName: "RCTCustomScrollView"))
    }

    func testDoesNotNotifySwiftUIOrWebKitOrMissingDelegate() {
        XCTAssertFalse(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "SwiftUI.UIKitScrollViewDelegate", scrollViewClassName: "UIScrollView"))
        XCTAssertFalse(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "_TtC7SwiftUIP33_ABC12UIKitScrollViewDelegate", scrollViewClassName: "UIScrollView"))
        XCTAssertFalse(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "_TtGC7SwiftUI8Foo", scrollViewClassName: "UIScrollView"))
        XCTAssertFalse(ScrollDelegateNotification.shouldNotify(
            delegateClassName: "WKWebView", scrollViewClassName: "WKScrollView"))
        XCTAssertFalse(ScrollDelegateNotification.shouldNotify(
            delegateClassName: nil, scrollViewClassName: "UITableView"))
    }
}
