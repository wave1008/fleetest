// 操作 × 撃つ前の入口の表(空の升で落ちる)と、送る先の無い覆い・貼り付く見出し・注記の操作名

import XCTest
@testable import FTCore

final class StepActionCoverageTests: XCTestCase {
    private func e(_ ref: Int, _ id: String, _ f: FTRect, type: String = "button", depth: Int = 2) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: f, depth: depth)
    }

    private let screen = FTRect(x: 0, y: 0, width: 360, height: 760)
    private let keyboard = FTRect(x: 0, y: 500, width: 360, height: 260)

    /// **操作 × 撃つ前の入口** の表。`StepAction` の全 case が表に載っていないと落ちる
    func testEveryStepActionHasAnEntranceRow() {
        var longPress = FlowStep(action: "tap")
        longPress.duration = 0.8
        let button = e(1, "btn", FTRect(x: 20, y: 440, width: 150, height: 60))
        let surface = e(2, "list", FTRect(x: 0, y: 0, width: 360, height: 700), type: "scrollView", depth: 1)
        // action → (小さな要素, 大きな面)
        let table: [StepAction: (button: PreTouchEntrance.EntrancePlan, surface: PreTouchEntrance.EntrancePlan)] = [
            .doubleTap: (.full, .full), .holdStart: (.full, .full), .swipeElementToElement: (.full, .full),
            // 払いは画面内で切られる大きな面は通さない(緑を赤にしない)
            .swipeBy: (.full, .skip),
            .pinchOut: (.full, .withoutLift), .pinchIn: (.full, .withoutLift), .gesture: (.full, .withoutLift),
            .tap: (.skip, .skip), .type: (.skip, .skip), .clearInput: (.skip, .skip),
            .findImage: (.skip, .skip), .findImages: (.skip, .skip), .existImage: (.skip, .skip),
            .swipe: (.skip, .skip), .scroll: (.skip, .skip), .scrollToEdge: (.skip, .skip), .flick: (.skip, .skip),
            .scrollTo: (.skip, .skip), .swipePointToPoint: (.skip, .skip), .fold: (.skip, .skip),
            .unfold: (.skip, .skip), .hinge: (.skip, .skip), .rotateTo: (.skip, .skip), .pressEnter: (.skip, .skip),
            .hideKeyboard: (.skip, .skip), .holdEnd: (.skip, .skip), .waitForSettle: (.skip, .skip),
            .select: (.skip, .skip), .setPickerValue: (.skip, .skip), .setSliderValue: (.skip, .skip),
        ]
        for action in StepAction.allCases {
            guard let row = table[action] else { XCTFail("\(action) が経路の表に無い"); continue }
            let step = FlowStep(action: action.rawValue)
            XCTAssertEqual(PreTouchEntrance.entrancePlan(action: action.rawValue, step: step, element: button, screen: screen),
                           row.button, "\(action) 小さな要素")
            XCTAssertEqual(PreTouchEntrance.entrancePlan(action: action.rawValue, step: step, element: surface, screen: screen),
                           row.surface, "\(action) 大きな面")
        }
        XCTAssertEqual(PreTouchEntrance.entrancePlan(action: "tap", step: longPress, element: button, screen: screen), .full)
        XCTAssertEqual(PreTouchEntrance.entrancePlan(action: "unknown", step: FlowStep(action: "unknown"), element: button,
                                                 screen: screen), .skip)
        XCTAssertEqual(PreFireGuard.elementTouchActions,
                       ["doubleTap", "swipeElementToElement", "holdStart", "swipeBy", "pinchOut", "pinchIn", "gesture"])
        XCTAssertEqual(PreFireGuard.keyboardSensitiveActions,
                       PreFireGuard.elementTouchActions.union(["tap", "type", "clearInput"]))
    }

    /// executor の action の switch / 比較に出る文字列は全部 `StepAction` にある(新しい操作は分類を決めないと通らない)
    func testExecutorActionLiteralsAreAllClassified() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var literals = Set<String>()
        let literal = try NSRegularExpression(pattern: "\"(\\w+)\"")
        let comparison = try NSRegularExpression(pattern: "\\baction [!=]= \"(\\w+)\"")
        func collect(_ regex: NSRegularExpression, in text: String) {
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let r = Range(m.range(at: 1), in: text) { literals.insert(String(text[r])) }
            }
        }
        // 操作名で分ける判定を実行機の外へ移したら、移した先のファイルもここへ足す(足さないと移した比較が検査の外に出る)
        let files = ["StepExecutor+Actions", "StepExecutor+Actions+Tap", "StepExecutor+Actions+Type", "StepExecutor+DirectActions", "StepExecutor+Hold", "StepExecutor+PreTouch",
                     "StepExecutor+TypeClear", "StepExecutor+FindImage", "StepActionTraits", "PreTouchEntrance"]
        for name in files {
            let text = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/\(name).swift"), encoding: .utf8)
            for line in text.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("//") { continue }
                collect(comparison, in: t)
                // switch action の case(Actions.swift の本体と performGesture は 8 桁字下げ)
                if name == "StepExecutor+Actions", line.hasPrefix("        case \""), t.hasSuffix(":") { collect(literal, in: t) }
            }
        }
        let known = Set(StepAction.allCases.map(\.rawValue))
        XCTAssertGreaterThan(literals.count, 15, "走査が action に届いていない")
        XCTAssertEqual(literals.subtracting(known), [], "StepAction に無い action がある。touchClass を決めて足す")
    }

    func testKeyboardAdvisoryNamesTheOperation() {
        let button = e(1, "btn", FTRect(x: 20, y: 600, width: 150, height: 60))
        let note = TapTargetGeometry.keyboardCoveredAdvisory(button, keyboardFrame: keyboard,
                                                             operation: StepAction.touchNoun(for: "pinchOut"))
        XCTAssertTrue(note?.contains("the pinch will land") == true)
        XCTAssertTrue(TapTargetGeometry.keyboardCoveredAdvisory(button, keyboardFrame: keyboard)?
            .contains("the tap will land") == true)
    }

    /// 貼り付く見出しが木で容器の直前に並んでも、祖先と読まれず帯として拾われる
    func testPinnedBandIsNotMisreadAsAncestorWhenItPrecedesTheContainer() {
        let container = FTRect(x: 0, y: 160, width: 360, height: 500)
        let header = e(1, "hdr_E", FTRect(x: 16, y: 180, width: 83, height: 20), type: "staticText", depth: 9)
        var scroller = e(2, "list", container, type: "scrollView", depth: 10)
        scroller.scrollable = true
        let row = e(3, "row_s_E3", FTRect(x: 0, y: 170, width: 360, height: 40), type: "other", depth: 11)
        let tree = [header, scroller, row]
        XCTAssertEqual(TapTargetGeometry.pinnedBandCovering(row, in: tree, container: container)?.identifier, "hdr_E")
        XCTAssertNotNil(TapTargetGeometry.pinnedBandNote(for: row, in: tree, operation: "touch"))
        // 本物の祖先(枠が対象を含む)は覆いに数えない
        let parent = e(4, "hdr_P", FTRect(x: 0, y: 160, width: 360, height: 60), type: "other", depth: 9)
        let child = e(5, "child", FTRect(x: 10, y: 170, width: 100, height: 30), type: "staticText", depth: 10)
        XCTAssertNil(TapTargetGeometry.pinnedBandCovering(child, in: [parent, child], container: container))
    }

    /// キーボード表示中の枠なし払いは、キーボードの上に残った領域の中心を含む最大の scrollable を容器にする
    /// (画面全体だと始点が一覧の外の固定ヘッダに落ちて動かない。反転チャットの一覧は (0,485) から始まる)
    func testKeyboardScrollContainerPicksTheListNotTheWholeScreen() {
        let screenRect = FTRect(x: 0, y: 0, width: 1080, height: 2400)
        let list = ElementInfo(ref: 1, type: "scrollView", identifier: "list_chat", label: nil, value: nil,
                               placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 485, width: 1080, height: 930), depth: 2, scrollable: true)
        let carousel = ElementInfo(ref: 2, type: "scrollView", identifier: "tags", label: nil, value: nil,
                                   placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 600, width: 1080, height: 300), depth: 3, scrollable: true,
                                   scrollActions: ["left", "right"])
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [list, carousel],
                                        truncatedCount: 0, keyboardShown: true,
                                        keyboardFrame: FTRect(x: 0, y: 1541, width: 1080, height: 859))
        XCTAssertEqual(KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: true)?.identifier, "list_chat")
        let none = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [carousel],
                                    truncatedCount: 0, keyboardShown: true,
                                    keyboardFrame: FTRect(x: 0, y: 1541, width: 1080, height: 859))
        XCTAssertNil(KeyboardGeometry.keyboardScrollContainer(in: none, vertical: true),
                     "縦に払えない容器しか無ければ nil(画面全体のまま)")
    }

    /// 一覧が下寄せで、キーボードの上の領域の中心を含まないときも、見えている部分のある一覧を容器にする
    /// (E2E-iOS のキーボードの覆い画面の実測の枠。画面全体へ落とすと、容器の上へ送られた欄を見えていると読んで払わなかった)
    func testKeyboardScrollContainerFallsBackToTheVisibleListBelowTheCentre() {
        let screenRect = FTRect(x: 0, y: 0, width: 402, height: 874)
        let keyboard = FTRect(x: 0, y: 573, width: 402, height: 301)
        let list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                               placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 380, width: 402, height: 460), depth: 2, scrollable: true)
        let hidden = ElementInfo(ref: 2, type: "scrollView", identifier: "under_keyboard", label: nil, value: nil,
                                 placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 600, width: 402, height: 200), depth: 2, scrollable: true)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [hidden, list],
                                        truncatedCount: 0, keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertEqual(KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: true)?.identifier, "list")
        let onlyHidden = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [hidden],
                                          truncatedCount: 0, keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertNil(KeyboardGeometry.keyboardScrollContainer(in: onlyHidden, vertical: true),
                     "キーボードの下に丸ごと隠れた容器は採らない(払う始点が置けない)")
    }

    /// 横向きで secure の欄に焦点があるときの自動入力バー(`SystemInputAssistantView` の中の scrollable `CenterPageView`)を、
    /// 枠なしの探索の容器にしない(E2E-RN の iOS・874x402 の実測の枠。キーボードが画面の半分を超えて viewport が画面全体に戻り、
    /// 中心 (437,201) がバーに入って高さ 44 の容器を払い・量っていた = キーボードを閉じる手順の条件が外れた)
    func testKeyboardAutofillBarIsNotTheScrollContainer() {
        let screenRect = FTRect(x: 0, y: 0, width: 874, height: 402)
        func el(_ ref: Int, _ id: String?, _ frame: FTRect, type: String, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: frame, depth: depth, scrollable: scrollable)
        }
        let elements = [
            el(1, "btn_input_submit", FTRect(x: 78, y: 297, width: 62, height: 48), type: "button", depth: 1),
            el(2, "inputView", FTRect(x: 75, y: 178, width: 724, height: 224), type: "other", depth: 1),
            el(3, "SystemInputAssistantView", FTRect(x: 75, y: 178, width: 724, height: 44), type: "other", depth: 2),
            el(4, "CenterPageView", FTRect(x: 75, y: 178, width: 724, height: 44), type: "scrollView", depth: 3, scrollable: true),
            el(5, nil, FTRect(x: 105, y: 178, width: 664, height: 44), type: "button", depth: 4),
        ]
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: elements,
                                        truncatedCount: 0, keyboardShown: true,
                                        keyboardFrame: FTRect(x: 75, y: 222, width: 724, height: 180))
        XCTAssertNil(KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: true))
        XCTAssertNil(ContainerGeometry.uniqueScrollContainer(in: snapshot, vertical: true))
        XCTAssertNil(DeclaredScrollEdge.scrollContainerElement(step: FlowStep(action: "tap", locator: FlowLocator(id: "btn_input_submit")),
                                                               in: snapshot, vertical: true))
    }

    /// 横向きでキーボードが中心線をまたぐ(viewport が画面全体に戻る)とき、キーボードの下に丸ごと隠れた scrollable(焦点の外の複数行の欄)を
    /// 「見えている」と数えて容器にしない(E2E-RN の iOS・in-app の木の実測の枠。採ると、キーボードが容器の下部を覆わない形に読んで
    /// 閉じてやり直す手順が外れ、探索は2本払って赤になった)。キーボードの上に一部が見えている容器は従来どおり採る
    func testKeyboardScrollContainerIgnoresAScrollableHiddenUnderAKeyboardCrossingTheCentre() {
        let screenRect = FTRect(x: 0, y: 0, width: 874, height: 402)
        let keyboard = FTRect(x: 0, y: 178, width: 874, height: 224)
        let multiline = ElementInfo(ref: 20, type: "textView", identifier: "field_multiline", label: nil, value: nil,
                                    placeholder: nil, enabled: true,
                                    frame: FTRect(x: 79, y: 379, width: 716, height: 64), depth: 3, scrollable: true)
        let hiddenOnly = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [multiline],
                                          truncatedCount: 0, keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertNil(KeyboardGeometry.keyboardScrollContainer(in: hiddenOnly, vertical: true))
        let list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                               placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 120, width: 874, height: 282), depth: 2, scrollable: true)
        let withList = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [list, multiline],
                                        truncatedCount: 0, keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertEqual(KeyboardGeometry.keyboardScrollContainer(in: withList, vertical: true)?.identifier, "list")
        // 中心 (437,201) を含んでも、丸ごとキーボードの下なら採らない(中心の規則にも見えている面積の条件が要る)
        let centredHidden = ElementInfo(ref: 2, type: "scrollView", identifier: "under", label: nil, value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 100, y: 180, width: 600, height: 220), depth: 2, scrollable: true)
        let centredOnly = SnapshotResponse(sessionBundleID: nil, screen: screenRect, elements: [centredHidden],
                                           truncatedCount: 0, keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertNil(KeyboardGeometry.keyboardScrollContainer(in: centredOnly, vertical: true))
    }
}
