// 枠なしの払いの始点が前面の浮いた窓(ダイアログ・メニュー)の外に落ちるかの幾何判定(`ScrollStartCover.startsOutsideFloatingWindow`)
import XCTest
@testable import FTCore

final class FloatingWindowSwipeStartTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)

    private func el(_ ref: Int, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: ref)
    }

    private func snap(_ elements: [ElementInfo], keyboard: Bool = false) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                         keyboardShown: keyboard ? true : nil,
                         keyboardFrame: keyboard ? FTRect(x: 0, y: 1800, width: 1280, height: 1056) : nil)
    }

    /// E2E-Android のダイアログの実測(木の根 = ダイアログの窓 80,1274 1120x391)。上向きの払いの始点(0.7 = y 1999)は窓の外
    func testDialogInFrontWithTheStartBelowIt() {
        let dialog = [el(1, FTRect(x: 80, y: 1274, width: 1120, height: 391)), el(2, FTRect(x: 140, y: 1334, width: 108, height: 79))]
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .up, intent: .gesture, screen: screen)
        XCTAssertTrue(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog), at: start))
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog), at: (x: 640, y: 1400)), "窓の中の始点")
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(dialog, keyboard: true), at: start), "キーボード表示中は言わない")
    }

    /// 幅いっぱいの木(普通の画面・中身の無い WebView・キーボードで縮んだ窓)は、始点が囲む矩形の外でも言わない
    func testFullWidthTreesNeverCount() {
        let shrunk = [el(1, FTRect(x: 0, y: 63, width: 1280, height: 1478))]
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap(shrunk), at: (x: 640, y: 1999)))
        XCTAssertFalse(ScrollStartCover.startsOutsideFloatingWindow(in: snap([]), at: (x: 640, y: 1999)), "木が空なら言わない")
    }

    /// 固定コーパスの全数(Android): 当たるのはダイアログとメニューの2画面だけ(2026-11-30 に1件ずつ見た)。増えたら1件ずつ見てから変える
    func testRealAppCorpus() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("and-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThan(files.count, 20)
        var named: [String] = []
        for file in files {
            let s = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for finger in [FTSwipeDirection.up, .down, .left, .right] {
                let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .gesture, screen: s.screen)
                if ScrollStartCover.startsOutsideFloatingWindow(in: s, at: start) {
                    named.append(file.lastPathComponent); break
                }
            }
        }
        XCTAssertEqual(named, ["and-dialog_confirm.json", "and-overflow.json"], named.joined(separator: "\n"))
    }
}
