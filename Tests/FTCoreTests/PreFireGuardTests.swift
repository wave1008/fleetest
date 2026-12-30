// 撃つ前の入口(PreFireGuard)の判定と、操作 × 経路の表(空の升で落ちる)

import XCTest
import FTTestSupport
@testable import FTCore

final class PreFireGuardTests: XCTestCase {
    private func e(_ ref: Int, _ id: String, _ f: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: f, depth: 2)
    }

    private let screen = FTRect(x: 0, y: 0, width: 360, height: 760)
    private let keyboard = FTRect(x: 0, y: 500, width: 360, height: 260)

    private func tree(_ elements: [ElementInfo], keyboardShown: Bool) -> SnapshotResponse {
        var s = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
        if keyboardShown { s.keyboardFrame = keyboard }
        return s
    }

    func testKeyboardCoverNeedsAShownKeyboard() {
        let button = e(1, "btn_clear", FTRect(x: 20, y: 440, width: 150, height: 60))
        let bar = e(2, "tab_controls", FTRect(x: 0, y: 440, width: 360, height: 60))
        let shown = tree([button, bar], keyboardShown: true)
        let occlusion = KeyboardOcclusion.resolve(reported: shown.keyboardFrame, in: shown.elements, screen: screen)
        guard case .raisedBar(let over)? = PreFireGuard.keyboardCover(of: button, in: shown, keyboard: occlusion) else {
            return XCTFail("せり上がったバーを拾えていない")
        }
        XCTAssertEqual(over.identifier, bar.identifier)
        let hidden = tree([button, bar], keyboardShown: false)
        let none = KeyboardOcclusion.resolve(reported: nil, in: hidden.elements, screen: screen)
        XCTAssertNil(PreFireGuard.keyboardCover(of: button, in: hidden, keyboard: none))
        let thin = e(3, "btn_send", FTRect(x: 199, y: 410, width: 175, height: 2))
        guard case .collapsed? = PreFireGuard.keyboardCover(of: thin, in: shown, keyboard: occlusion) else {
            return XCTFail("潰れた枠を拾えていない")
        }
    }

    /// 上がったタブ列(400-448)とキーボード(500)のすき間に、縮んだ Web ページの外のボタンが来た形
    func testATargetPushedBelowItsShrunkPageIsNamedOnlyInTheGapAboveTheKeyboard() {
        func cover(y: Double = 433, visible: FTRect? = FTRect(x: 0, y: 0, width: 0, height: 0), type: String = "webView", scrollable: Bool? = nil,
                   shown: Bool = true) -> ElementInfo? {
            let page = ElementInfo(ref: 1, type: type, identifier: "page", label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 127, width: 360, height: 273), depth: 1, scrollable: scrollable)
            var button = e(2, "btn", FTRect(x: 76, y: y, width: 98, height: 45))
            button.visibleFrame = visible
            let snapshot = tree([page, button], keyboardShown: shown)
            return PreFireGuard.belowShrunkContainer(button, in: snapshot, keyboard: KeyboardOcclusion.resolve(
                reported: snapshot.keyboardFrame, in: snapshot.elements, screen: screen).frame)
        }
        XCTAssertEqual(cover()?.identifier, "page")
        XCTAssertNil(cover(visible: nil), "描かれていないと言われていない")
        XCTAssertNil(cover(y: 380), "ページに一部が入っている")
        XCTAssertNil(cover(y: 520), "キーボードの下は別の判定")
        XCTAssertNil(cover(type: "other"), "スクロールする容器でない")
        XCTAssertEqual(cover(type: "other", scrollable: true)?.identifier, "page", "ネイティブの一覧")
        XCTAssertNil(cover(shown: false))
    }

    func testRefLessInputIsOnlyTheLocatorlessInputSteps() {
        XCTAssertEqual(PreFireGuard.refLessInput(FlowStep(action: "type")), .typing)
        XCTAssertEqual(PreFireGuard.refLessInput(FlowStep(action: "clearInput")), .clearing)
        XCTAssertEqual(PreFireGuard.refLessInput(FlowStep(action: "pressEnter")), .pressingEnter)
        XCTAssertNil(PreFireGuard.refLessInput(FlowStep(action: "tap")))
        XCTAssertNil(PreFireGuard.refLessInput(FlowStep(action: "type", locator: FlowLocator(id: "field"))))
        XCTAssertNil(PreFireGuard.refLessInputRefusal(what: "typing", frontWarning: ""))
        XCTAssertTrue(PreFireGuard.refLessInputRefusal(what: "typing", frontWarning: " (warning: x)")?
            .contains("nothing was sent") == true)
    }

    /// 入口を呼ぶのは Actions の1箇所(要素の操作の switch の前)。case ごとの個別の呼び出しを足さない
    func testEntranceIsCalledOnceBeforeTheActionSwitch() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        XCTAssertEqual(source.components(separatedBy: "reachBeforeTouch(").count - 1, 1)
        let entrance = try XCTUnwrap(source.range(of: "reachBeforeTouch("))
        let switchRange = try XCTUnwrap(source.range(of: "switch action {\n        case \"select\":"))
        XCTAssertLessThan(entrance.lowerBound, switchRange.lowerBound)
        XCTAssertFalse(source.contains("TapTargetGeometry.isCollapsedFrame"),
                       "潰れた枠・せり上がったバーの判定は PreFireGuard.keyboardCover の1箇所")
    }
}
