// 浮いたシステムの窓(通知・クリップボードの小窓)だけを拾い、常設のバーと幕は拾わない。値は Pixel 10 Pro(1280x2856)の実測

import XCTest
@testable import FTCore

final class FloatingSystemWindowsTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)
    private let bars = SystemWindowReport.BarInsets(left: 0, top: 156, right: 0, bottom: 144)
    private let notification = FTRect(x: 48, y: 192, width: 1184, height: 360)
    private let clipboard = [FTRect(x: 0, y: 1662, width: 264, height: 216), FTRect(x: 0, y: 1878, width: 39, height: 6)]

    private func frames(_ windows: [[FTRect]], insets: SystemWindowReport.BarInsets? = nil, screen: FTRect? = nil) -> [FTRect] {
        FloatingSystemWindows.frames(SystemWindowReport(barInsets: insets, windows: windows), screen: screen ?? self.screen)
    }

    func testFloatingWindowsAreReportedByRegion() {
        XCTAssertEqual(frames([[notification], clipboard], insets: bars), [notification] + clipboard)
        XCTAssertEqual(frames([[notification], clipboard]), [notification] + clipboard)
    }

    func testBarsAndShadeAreNot() {
        let status = FTRect(x: 0, y: 0, width: 1280, height: 156)
        let gestureBar = FTRect(x: 0, y: 2712, width: 1280, height: 144)
        for insets in [bars, nil] {
            XCTAssertEqual(frames([[status], [gestureBar]], insets: insets), [])
        }
        XCTAssertEqual(frames([[screen]], insets: bars), [], "展開した通知の幕")
        // 横向き: ナビゲーションバーは右端の縦いっぱい、ステータスバーは手前のバーに削られて幅いっぱいでない
        let wide = FTRect(x: 0, y: 0, width: 2856, height: 1280)
        let sideInsets = SystemWindowReport.BarInsets(left: 0, top: 104, right: 144, bottom: 0)
        let side = FTRect(x: 2712, y: 0, width: 144, height: 1280)
        let trimmedStatus = FTRect(x: 0, y: 0, width: 2712, height: 104)
        XCTAssertEqual(frames([[side], [trimmedStatus]], insets: sideInsets, screen: wide), [])
        XCTAssertEqual(frames([[side]], screen: wide), [])
        // 畳んだタスクバーの取っ手(帯の中の小さな窓)
        XCTAssertEqual(frames([[FTRect(x: 500, y: 2780, width: 280, height: 40)]], insets: bars), [])
        XCTAssertEqual(frames([[]], insets: bars), [])
        XCTAssertEqual(FloatingSystemWindows.frames(nil, screen: screen), [])
    }

    private func element(x: Double, y: Double, inOverlayWindow: Bool? = nil) -> ElementInfo {
        var info = ElementInfo(ref: 1, type: "button", identifier: "sw", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: x - 10, y: y - 10, width: 20, height: 20), depth: 1)
        info.inOverlayWindow = inOverlayWindow
        return info
    }

    private func snapshot(_ element: ElementInfo) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [element], truncatedCount: 0,
                         systemWindows: SystemWindowReport(barInsets: bars, windows: [[notification], clipboard]))
    }

    func testNoteOnlyWhenTheCentreIsInsideTheRegion() {
        let under = element(x: 225, y: 427)
        let note = OverlayWindowOcclusion.forNote(snapshot(under))
        XCTAssertTrue(note.advisory(for: under)?.contains("system window floating above the app") == true)
        // クリップボードの外接矩形の中だが region の外
        XCTAssertNil(note.advisory(for: element(x: 200, y: 1881)))
        XCTAssertNil(note.advisory(for: element(x: 640, y: 1000)))
        XCTAssertNotNil(note.advisory(for: element(x: 225, y: 427, inOverlayWindow: true)))
    }

    /// 打つ前の断り・文中リンクの判定はアプリの窓だけ(合否を変えない)
    func testRefusalsIgnoreSystemWindows() {
        let under = element(x: 225, y: 427)
        XCTAssertNil(OverlayWindowOcclusion.resolve(reported: snapshot(under).overlayWindowFrames).advisory(for: under))
        XCTAssertFalse(OverlayWindowOcclusion.forNote(snapshot(under)).covers(under))
        XCTAssertNil(PointCover.at(x: 225, y: 427, in: snapshot(under)))
    }

    func testWireShapeDecodes() throws {
        let json = #"{"screen":{"x":0,"y":0,"width":1280,"height":2856},"elements":[],"truncatedCount":0,"#
            + #""safeAreaTop":{"measured":false},"systemWindows":{"barInsets":{"left":0,"top":156,"right":0,"bottom":144},"#
            + #""windows":[[{"x":48,"y":192,"width":1184,"height":360}]]}}"#
        let decoded = try JSONDecoder().decode(SnapshotResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.systemWindows, SystemWindowReport(barInsets: bars, windows: [[notification]]))
    }
}
