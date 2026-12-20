// 足切りで文字を読まない押せる要素が縁で切れている疑いの判定(`OcclusionEligibility.isClippedAtEdgeUnread`)。注記だけで合否は変えない。
import XCTest
@testable import FTCore

final class EdgeCutLabelNoteTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func el(_ ref: Int, _ type: String, _ frame: FTRect, depth: Int = 0, label: String? = "行 05",
                    scrollable: Bool? = nil, clickable: Bool? = nil, web: Bool? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: depth)
        e.scrollable = scrollable
        e.clickable = clickable
        e.web = web
        return e
    }

    private func fires(_ target: ElementInfo, _ others: [ElementInfo] = [], label: String = "行 05") -> Bool {
        OcclusionEligibility.isClippedAtEdgeUnread(target, expectedText: label, isUserText: false,
                                                   in: others + [target], screen: screen)
    }

    private var container: ElementInfo {
        el(1, "scrollView", FTRect(x: 0, y: 100, width: 400, height: 500), scrollable: true)
    }

    func testButtonTouchingScrollContainerEdgeFires() {
        let bottom = el(2, "button", FTRect(x: 0, y: 560, width: 200, height: 40), depth: 1)
        XCTAssertTrue(fires(bottom, [container]))
        let top = el(2, "button", FTRect(x: 0, y: 100, width: 200, height: 40), depth: 1)
        XCTAssertTrue(fires(top, [container]))
    }

    func testButtonInMiddleOfContainerDoesNotFire() {
        XCTAssertFalse(fires(el(2, "button", FTRect(x: 0, y: 300, width: 200, height: 40), depth: 1), [container]))
    }

    /// 画面の端: 枠がまたがり見えている面積が半分以下のときだけ。半分より多く見えている・完全に内側は言わない
    func testScreenEdgeStraddleFiresOnlyWhenHalfOrLessIsVisible() {
        XCTAssertTrue(fires(el(2, "button", FTRect(x: 20, y: 777, width: 200, height: 52))))
        XCTAssertFalse(fires(el(2, "button", FTRect(x: 20, y: 790 - 40, width: 200, height: 52))), "半分より多く見えている")
        XCTAssertFalse(fires(el(2, "button", FTRect(x: 20, y: 700, width: 200, height: 52))))
    }

    func testOutOfScope() {
        let edge = FTRect(x: 0, y: 560, width: 200, height: 40)
        XCTAssertFalse(fires(el(2, "staticText", edge, depth: 1), [container]), "文字の型は絵で読む段が受ける")
        XCTAssertFalse(fires(el(2, "image", edge, depth: 1), [container]), "押せない要素")
        XCTAssertFalse(fires(el(2, "button", edge, depth: 1, web: true), [container]), "Web(DOM)")
        XCTAssertTrue(fires(el(2, "other", edge, depth: 1, clickable: true), [container]))
        XCTAssertFalse(fires(el(2, "button", edge, depth: 1), [container], label: ""), "期待文字列が空")
        XCTAssertFalse(fires(el(2, "button", edge, depth: 1), [container], label: "★"), "描かれる文字が無いラベル")
        XCTAssertFalse(fires(el(2, "button", edge, depth: 1), [container], label: "題名, 未実行"), "結合ラベル")
    }

    /// 固定コーパスの全数: 発火の数を固定する。増えたら1件ずつ見て、縁で切れた押せる要素だと確かめてから変える
    /// (木だけで絵が無いので、実際に文字が窓の外かは数えられない = 注記は合否を変えない)
    func testRealAppCorpusFiringCountIsKnown() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThan(files.count, 40)
        var fired: [String] = []
        for file in files {
            let snap = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for e in snap.elements {
                let label = e.label ?? ""
                guard !label.isEmpty,
                      OcclusionEligibility.sameLabelTextDescendant(of: e, expectedText: label, isUserText: false,
                                                                   in: snap.elements) == nil,
                      OcclusionEligibility.isClippedAtEdgeUnread(e, expectedText: label, isUserText: false,
                                                                 in: snap.elements, screen: snap.screen)
                else { continue }
                fired.append("\(file.lastPathComponent): \(e.type) \(label)")
            }
        }
        XCTAssertEqual(fired.count, 19, fired.joined(separator: "\n"))
    }
}
