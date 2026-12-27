import FTTestSupport
import XCTest
@testable import FTCore

/// OS のメニューを開いたままの枠なしの払い: 項目の上から始め、メニューの外で離す
final class PopupMenuSwipeTests: XCTestCase {
    private let phone = FTRect(x: 0, y: 0, width: 402, height: 874)

    /// 実測の木(iPhone 18 Pro・E2EX-iOS)。容器の高さは項目の数に依らず画面の高さ
    private func menu(x: Double, top: Double, count: Int, screen: FTRect) -> [ElementInfo] {
        var elements = [ElementInfo(ref: 1, type: "collectionView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: x, y: top, width: 250, height: screen.height), depth: 1)]
        elements[0].scrollable = true
        for i in 0..<count {
            let f = FTRect(x: x, y: top + 10 + Double(i) * 42, width: 250, height: 42)
            elements.append(ElementInfo(ref: 2 + i, type: "button", identifier: "item_\(i)", label: "項目 \(i + 1)", value: nil, placeholder: nil,
                                        enabled: true, frame: f, depth: 2))
        }
        return elements
    }

    private func snap(_ elements: [ElementInfo], _ screen: FTRect) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example", screen: screen, elements: elements, truncatedCount: 0)
    }

    func testTheSwipeStartsOnAnItemAndIsReleasedOutsideTheMenu() throws {
        let landscape = FTRect(x: 0, y: 0, width: 874, height: 402)
        for (x, top, count, screen) in [(76.0, 337.0, 3, phone), (27, 132, 3, phone), (27, 327, 13, phone), (78, 94, 3, landscape)] {
            let rows = try XCTUnwrap(PopupMenuSwipe.rows(in: snap(menu(x: x, top: top, count: count, screen: screen), screen)))
            for finger in [FTSwipeDirection.up, .down, .left, .right] {
                let (w, h) = (screen.width, screen.height)
                let full: FTSwipePath
                switch finger {
                case .up: full = FTSwipePath(fromX: w / 2, fromY: h * 0.8, toX: w / 2, toY: h * 0.2)
                case .down: full = FTSwipePath(fromX: w / 2, fromY: h * 0.2, toX: w / 2, toY: h * 0.8)
                case .left: full = FTSwipePath(fromX: w * 0.8, fromY: h / 2, toX: w * 0.2, toY: h / 2)
                case .right: full = FTSwipePath(fromX: w * 0.2, fromY: h / 2, toX: w * 0.8, toY: h / 2)
                }
                let path = try XCTUnwrap(PopupMenuSwipe.path(full, area: rows.area, rowHeight: rows.rowHeight, screen: screen, finger: finger))
                XCTAssertTrue(rows.area.containsClosed(x: path.fromX, y: path.fromY), "\(finger) \(path)")
                XCTAssertFalse(rows.area.containsClosed(x: path.toX, y: path.toY), "\(finger) \(path)")
            }
        }
    }

    /// 反例: 画面いっぱいの一覧・幅の狭い一覧の外に要素がある画面はメニューでない
    func testListsAreNotMenus() {
        let outside = ElementInfo(ref: 90, type: "staticText", identifier: nil, label: "見出し", value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 16, y: 62, width: 200, height: 20), depth: 1)
        XCTAssertNil(PopupMenuSwipe.rows(in: snap(menu(x: 76, top: 337, count: 3, screen: phone) + [outside], phone)))
        var wide = menu(x: 0, top: 0, count: 8, screen: phone)
        for i in wide.indices { wide[i].frame.width = 402 }
        XCTAssertNil(PopupMenuSwipe.rows(in: snap(wide, phone)))
    }

    /// 探索の払いは全部、項目の上から始まりメニューの外で終わる(動かない後の払い直しも含む)
    func testEverySearchSwipeKeepsTheMenuOpen() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [menu(x: 76, top: 337, count: 3, screen: phone)])
        driver.screenOverride = phone
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .swiftUI)
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "absent"), direction: "up", maxSwipes: 3, occlusionGuard: false))
        let area = FTRect(x: 76, y: 347, width: 250, height: 126)
        XCTAssertFalse(driver.swipePaths.isEmpty)
        XCTAssertTrue(driver.swipePaths.allSatisfy { p in
            p.map { area.containsClosed(x: $0.fromX, y: $0.fromY) && !area.containsClosed(x: $0.toX, y: $0.toY) } ?? false
        }, "\(driver.swipePaths)")
    }
}
