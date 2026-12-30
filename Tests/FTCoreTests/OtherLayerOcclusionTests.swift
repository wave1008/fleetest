// 塗り順の無い iOS の木で「別の層に覆われているかもしれない」対象を拾う門(`otherLayerCoverSuspect`)と、
// それを使う DSL の tap の配線(`hitTest(query:)` が false のときだけ撃たずに断る)の固定。
import XCTest
@testable import FTCore

final class OtherLayerOcclusionTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func element(_ ref: Int, _ type: String, _ id: String, _ frame: FTRect, depth: Int,
                         scrollable: Bool? = nil, z: Int? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth, scrollable: scrollable, z: z)
    }

    /// 半分のシート: 背面の一覧 A の行(対象)の中心を、シートの一覧 B の行が覆う
    private func sheetTree(zTarget: Int? = nil, zOther: Int? = nil, sameList: Bool = false) -> [ElementInfo] {
        let target = element(2, "button", "row_main_07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2,
                             z: zTarget)
        let other = element(4, "button", "queue_row_03", FTRect(x: 0, y: 380, width: 402, height: 60),
                            depth: 2, z: zOther)
        if sameList {
            return [element(1, "other", "list", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    target, other]
        }
        return [element(1, "other", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                target,
                element(3, "other", "list_queue", FTRect(x: 0, y: 300, width: 402, height: 574), depth: 1, scrollable: true),
                other]
    }

    private func suspect(_ tree: [ElementInfo], target ref: Int = 2) -> ElementInfo? {
        let target = tree.first { $0.ref == ref }!
        return TapTargetGeometry.otherLayerCoverSuspect(target, in: tree, screen: screen)
    }

    /// AX 当たり判定の警告(`axHitElsewhere`): 縮んだヘッダの裏のボタン(対象)の中心でナビバーのタイトルが答えた形
    private func axTree() -> [ElementInfo] {
        [element(1, "other", "root", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 0),
         element(2, "staticText", "title", FTRect(x: 100, y: 50, width: 200, height: 40), depth: 1),
         element(3, "button", "follow", FTRect(x: 20, y: 40, width: 100, height: 60), depth: 1),
         element(4, "staticText", "follow_caption", FTRect(x: 30, y: 50, width: 60, height: 20), depth: 2)]
    }

    func testAxHitOnAnotherElementIsReturned() {
        let tree = axTree()
        XCTAssertEqual(TapTargetGeometry.axHitElsewhere(target: tree[2], in: tree, axHit: 2)?.identifier, "title")
        // 枠が撃つ点(対象の中心 (70,70))を含まない答え(Compose の最小タッチ領域の形)は「点を覆う」と言わない
        XCTAssertNil(TapTargetGeometry.axHitCoversCentre(target: tree[2], in: tree, axHit: 2))
        var covering = tree
        covering[1].frame = FTRect(x: 60, y: 50, width: 200, height: 40)
        XCTAssertEqual(TapTargetGeometry.axHitCoversCentre(target: covering[2], in: covering, axHit: 2)?.identifier, "title")
        XCTAssertNil(TapTargetGeometry.axHitCoversCentre(target: covering[2], in: covering, axHit: 4), "子孫")
    }

    func testAxHitOnTargetItsChildItsAncestorOrNothingIsSilent() {
        let tree = axTree()
        XCTAssertNil(TapTargetGeometry.axHitElsewhere(target: tree[2], in: tree, axHit: 3))
        XCTAssertNil(TapTargetGeometry.axHitElsewhere(target: tree[2], in: tree, axHit: 4))
        XCTAssertNil(TapTargetGeometry.axHitElsewhere(target: tree[2], in: tree, axHit: 1))
        XCTAssertNil(TapTargetGeometry.axHitElsewhere(target: tree[2], in: tree, axHit: nil))
        XCTAssertNil(TapTargetGeometry.axHitElsewhere(target: tree[2], in: tree, axHit: 99), "木に無い ref は名指さない")
    }

    /// 問い合わせの門: 対象の中心に祖先・子孫でない別の要素が重なるタップだけ聞く(普通のタップに往復を足さない)
    func testAxHitIsAskedOnlyWhenAnotherElementOverlapsTheCentre() {
        let tree = axTree()
        var overlapping = tree
        overlapping[1] = element(2, "staticText", "title", FTRect(x: 56, y: 60, width: 226, height: 28), depth: 1)
        XCTAssertTrue(TapTargetGeometry.centreOverlappedOutsideLineage(tree[2], in: overlapping), "中心 (70,70) にタイトルの枠が重なる")
        XCTAssertFalse(TapTargetGeometry.centreOverlappedOutsideLineage(tree[2], in: tree), "タイトルが中心から外れていれば聞かない")
        let alone = [tree[0], tree[2], tree[3]]
        XCTAssertFalse(TapTargetGeometry.centreOverlappedOutsideLineage(tree[2], in: alone), "根(祖先)と自分の文字(子孫)だけなら聞かない")
    }

    func testSheetShapeNamesTheOtherLayersRow() {
        XCTAssertEqual(suspect(sheetTree())?.identifier, "queue_row_03")
    }

    func testOverlapInsideTheSameScrollContainerIsNotSuspected() {
        XCTAssertNil(suspect(sheetTree(sameList: true)))
    }

    func testAnyPaintOrderInTheTreeClosesTheGate() {
        XCTAssertNil(suspect(sheetTree(zTarget: 1, zOther: 2)))
        XCTAssertNil(suspect(sheetTree(zOther: 2)), "片方にだけ z があっても全か無かでない木は対象外")
    }

    func testLineageIsNotSuspected() {
        // 対象の祖先(行を包む別の押せる要素)・子孫は覆いではない
        let parent = element(1, "button", "card", FTRect(x: 0, y: 380, width: 402, height: 200), depth: 1, scrollable: nil)
        let target = element(2, "button", "inner", FTRect(x: 20, y: 400, width: 100, height: 60), depth: 2)
        let child = element(3, "button", "inner_child", FTRect(x: 30, y: 410, width: 50, height: 40), depth: 3)
        let tree = [parent, target, child]
        XCTAssertNil(TapTargetGeometry.otherLayerCoverSuspect(target, in: tree, screen: screen))
    }

    func testAnOtherThatWrapsTheTargetWholeIsNotSuspected() {
        // 別の容器の中の大きな押せる要素が対象を丸ごと包む(ラッパー)= 覆いではない
        let target = element(2, "button", "row", FTRect(x: 10, y: 400, width: 100, height: 40), depth: 2)
        let wrapper = element(4, "button", "wrapper", FTRect(x: 0, y: 300, width: 402, height: 300), depth: 2)
        let tree = [element(1, "other", "a", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    target,
                    element(3, "other", "b", FTRect(x: 0, y: 200, width: 402, height: 600), depth: 1, scrollable: true),
                    wrapper]
        XCTAssertNil(TapTargetGeometry.otherLayerCoverSuspect(target, in: tree, screen: screen))
    }

    func testAnOtherWhollyInsideTheTargetIsNotSuspected() {
        let target = element(2, "button", "big", FTRect(x: 0, y: 300, width: 402, height: 300), depth: 2)
        let small = element(4, "button", "small", FTRect(x: 100, y: 400, width: 50, height: 50), depth: 2)
        let tree = [element(1, "other", "a", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    target,
                    element(3, "other", "b", FTRect(x: 0, y: 200, width: 402, height: 600), depth: 1, scrollable: true),
                    small]
        XCTAssertNil(TapTargetGeometry.otherLayerCoverSuspect(target, in: tree, screen: screen))
    }

    func testNonOperableOtherIsNotSuspected() {
        var tree = sheetTree()
        tree[3].type = "staticText"
        XCTAssertNil(suspect(tree))
    }

    func testCentreOutsideTheScreenClosesTheGate() {
        var tree = sheetTree()
        tree[1].frame = FTRect(x: 0, y: 900, width: 402, height: 60)
        XCTAssertNil(suspect(tree))
    }

    func testOneSideWithoutAScrollContainerCountsAsAnotherLayer() {
        // 対象が容器の外(固定のバー)・相手が容器の中の行: 容器が違う
        var tree = sheetTree()
        tree.removeAll { $0.ref == 1 }
        XCTAssertEqual(suspect(tree)?.identifier, "queue_row_03")
    }

    func testCandidatesAreEveryOtherLayerOverlapInTreeOrder() {
        var tree = sheetTree()
        tree.append(element(6, "button", "queue_row_04", FTRect(x: 0, y: 410, width: 402, height: 60), depth: 2))
        let target = tree.first { $0.ref == 2 }!
        let all = TapTargetGeometry.otherLayerCoverCandidates(target, in: tree, screen: screen).map(\.ref)
        XCTAssertEqual(all, [4, 6])
        XCTAssertEqual(suspect(tree)?.ref, 4, "suspect は候補の先頭")
        XCTAssertTrue(TapTargetGeometry.otherLayerCoverCandidates(target, in: sheetTree(sameList: true), screen: screen).isEmpty)
    }

    /// 画面を移った直後に残る前の画面(左へ退いた同じ幅の容器)の行が、対象の中心に重なる形
    private func leftBehindTree(containerX: Double = -121, containerWidth: Double = 402,
                                containerFirst: Bool = true) -> [ElementInfo] {
        let previous = [element(1, "other", "list_previous", FTRect(x: containerX, y: 0, width: containerWidth, height: 874),
                                depth: 1, scrollable: true),
                        element(2, "button", "row_previous",
                                FTRect(x: containerX + 16, y: 390, width: containerWidth - 32, height: 70), depth: 2)]
        let current = [element(3, "other", "list_current", FTRect(x: 0, y: 0, width: 402, height: 874),
                               depth: 1, scrollable: true),
                       element(4, "button", "btn_target", FTRect(x: 0, y: 396, width: 402, height: 60), depth: 2)]
        return containerFirst ? previous + current : current + previous
    }

    private func reportable(_ tree: [ElementInfo]) -> ElementInfo? {
        let target = tree.first { $0.ref == 4 }!
        let covers = TapTargetGeometry.otherLayerCoverCandidates(target, in: tree, screen: screen)
        XCTAssertEqual(covers.map(\.ref), [2], "前提: 断りの候補には残る")
        return TapTargetGeometry.reportableCoverSuspect(for: target, among: covers, in: tree, screen: screen)
    }

    func testLeftBehindPreviousScreenRowIsNotReported() {
        XCTAssertNil(reportable(leftBehindTree()))
    }

    /// はみ出していない・幅が違う(引き出し)・対象より後ろ(手前に出る層)の容器の行は名指しに残す
    func testOtherLayerRowsStayReportable() {
        XCTAssertEqual(reportable(leftBehindTree(containerX: 0))?.ref, 2)
        XCTAssertEqual(reportable(leftBehindTree(containerX: -50, containerWidth: 320))?.ref, 2)
        XCTAssertEqual(reportable(leftBehindTree(containerFirst: false))?.ref, 2)
    }

    /// 撃ってよいのは「全部引けて・対象に届き・覆いのどれにも届かない」ときだけ(両方向)
    func testTouchClearsCoversOnlyWhenTheTouchReachesTheTargetAndNoCover() {
        func lands(_ refs: [Int], unresolved: [Int] = []) -> TouchLandsResponse {
            TouchLandsResponse(receiver: "HostingView", lands: refs, unresolved: unresolved)
        }
        XCTAssertTrue(TapTargetGeometry.touchClearsCovers(lands([2]), target: 2, covers: [4, 6]))
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(lands([2, 6]), target: 2, covers: [4, 6]), "覆いの1つに届く")
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(lands([4]), target: 2, covers: [4]), "対象に届かない")
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(lands([]), target: 2, covers: [4]), "何にも届かない(別の窓など)")
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(lands([2], unresolved: [4]), target: 2, covers: [4]), "引けない覆い")
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(nil, target: 2, covers: [4]), "答えられない(xcuitest モード)")
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(lands([2]), target: 2, covers: []), "覆いの候補が無い")
        // 自前描画(全要素が同じ view)= 覆いにも届く
        XCTAssertFalse(TapTargetGeometry.touchClearsCovers(lands([2, 4]), target: 2, covers: [4]))
    }

    /// true を覆す材料は「全部引けて・対象に届かず・覆いのどれかに届く」だけ(両方向)
    func testTouchLandsOnCoverInsteadOnlyOnPositiveEvidence() {
        func lands(_ refs: [Int], unresolved: [Int] = []) -> TouchLandsResponse {
            TouchLandsResponse(receiver: "HostingView", lands: refs, unresolved: unresolved)
        }
        let cover = ElementInfo(ref: 4, type: "button", identifier: "queue_row_03", label: "キュー 03", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2)
        XCTAssertEqual(TapTargetGeometry.touchLandsOnCoverInstead(lands([4]), target: 2, covers: [cover])?.ref, 4)
        XCTAssertNil(TapTargetGeometry.touchLandsOnCoverInstead(lands([2, 4]), target: 2, covers: [cover]), "対象にも届く(自前描画)")
        XCTAssertNil(TapTargetGeometry.touchLandsOnCoverInstead(lands([]), target: 2, covers: [cover]), "どれにも届かない")
        XCTAssertNil(TapTargetGeometry.touchLandsOnCoverInstead(lands([4], unresolved: [2]), target: 2, covers: [cover]), "引けない ref")
        XCTAssertNil(TapTargetGeometry.touchLandsOnCoverInstead(nil, target: 2, covers: [cover]), "答えられない")
    }

    /// 畳んだシートのグラバー(枠は中心を含まないが当たり判定だけ広い)。中心を含むシートの子として聞く相手に入る
    private func grabberTree() -> [ElementInfo] {
        [element(1, "other", "root", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 0),
         element(2, "button", "row_main_08", FTRect(x: 0, y: 755, width: 402, height: 74), depth: 1),
         element(3, "other", "sheet", FTRect(x: 0, y: 700, width: 402, height: 174), depth: 1),
         element(4, "other", "grabber", FTRect(x: 175, y: 796, width: 52, height: 3), depth: 2)]
    }

    func testUnrelatedLandsCandidatesTakeTheSheetAndItsChildrenButNotTheLineage() {
        let tree = grabberTree()
        let target = tree[1]
        // 根は深さで祖先と読まれるので除く。シートとその子のグラバーを聞く
        XCTAssertEqual(TapTargetGeometry.unrelatedLandsCandidates(for: target, in: tree).map(\.ref).sorted(), [3, 4])
        XCTAssertEqual(TapTargetGeometry.unrelatedLandsCandidates(for: tree[3], in: tree).map(\.ref).contains(2), true)
        // 中心を含む別の要素が上限を超える子を持つなら聞かない
        var big = tree
        for i in 0..<(TapTargetGeometry.unrelatedLandsAskLimit + 1) {
            big.append(element(10 + i, "other", "c\(i)", FTRect(x: 0, y: 0, width: 1, height: 1), depth: 2))
        }
        XCTAssertTrue(TapTargetGeometry.unrelatedLandsCandidates(for: target, in: big).isEmpty)
    }

    /// 断る材料は「対象の view を引けて・対象に届かず・聞いた木の別の要素に届く」だけ(両方向)
    func testTouchLandsOnUnrelatedElementOnlyOnPositiveEvidence() {
        let tree = grabberTree()
        let asked = [tree[2], tree[3]]
        let centre = (x: tree[1].frame.centerX, y: tree[1].frame.centerY)
        func lands(_ refs: [Int], unresolved: [Int] = []) -> TouchLandsResponse {
            TouchLandsResponse(receiver: "_UIGrabber", lands: refs, unresolved: unresolved)
        }
        XCTAssertEqual(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([4]), target: 2, centre: centre, asked: asked)?.ref, 4)
        XCTAssertNil(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([2, 4]), target: 2, centre: centre, asked: asked), "対象にも届く(自前描画)")
        XCTAssertNil(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([]), target: 2, centre: centre, asked: asked), "木の要素に届かない(木に無い透明な欄)")
        XCTAssertNil(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([4], unresolved: [2]), target: 2, centre: centre, asked: asked), "対象の view を引けない")
        XCTAssertEqual(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([4], unresolved: [3]), target: 2, centre: centre, asked: asked)?.ref, 4,
                       "別の要素の引けない ref は対象に届かない事実を変えない")
        XCTAssertNil(TapTargetGeometry.touchLandsOnUnrelatedElement(nil, target: 2, centre: centre, asked: asked), "答えられない(xcuitest モード)")
        XCTAssertNil(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([9]), target: 2, centre: centre, asked: asked), "聞いていない ref")
        // 届いた先の枠が対象の中心を含むなら断らない(対象と同じ枠の透明なボタンの兄弟・シート自身)
        XCTAssertNil(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([3]), target: 2, centre: centre, asked: asked),
                     "枠が中心を含む要素に届いただけでは断らない")
        XCTAssertEqual(TapTargetGeometry.touchLandsOnUnrelatedElement(lands([3, 4]), target: 2, centre: centre, asked: asked)?.ref, 4,
                       "中心を含まない要素にも届けば、その要素で断る")
        // 断らない側は、本物のタッチへ回す材料として名指す
        func atCentre(_ answer: TouchLandsResponse?) -> Int? {
            TapTargetGeometry.touchLandsOnElementAtCentre(answer, target: 2, centre: centre, asked: asked)?.ref
        }
        XCTAssertEqual(atCentre(lands([3])), 3)
        XCTAssertNil(atCentre(lands([2, 3])), "対象にも届く")
        XCTAssertNil(atCentre(lands([4])), "枠が中心を含まない要素は断る側")
        XCTAssertNil(atCentre(lands([3], unresolved: [2])), "対象の view を引けない")
        XCTAssertNil(atCentre(lands([])))
        XCTAssertNil(atCentre(nil))
    }

    /// 実物の形(E2EY-iOS の畳んだシート・inapp-boost の木): グラバーは中心を含む要素(ミニプレーヤー)の子でなく木の別の枝(浅い深さ)にある =
    /// 聞く相手に入らず lands は空。AX の当たり判定が答えたグラバーを聞き直す相手にする。対象に届く(自前描画)・中心を含む要素なら聞き直さない
    func testAxHitIsConfirmedOnlyWhenTheTouchMissesTheTarget() {
        let tree = [element(1, "other", "root", FTRect(x: 0, y: 163, width: 402, height: 711), depth: 0),
                    element(2, "button", "row_main_08", FTRect(x: 0, y: 755.3, width: 402, height: 74), depth: 4),
                    element(3, "other", "mini_player", FTRect(x: 41.8, y: 790.9, width: 318.5, height: 55.1), depth: 2),
                    element(4, "other", "grabber", FTRect(x: 175.2, y: 796.1, width: 51.6, height: 3.4), depth: 1)]
        let target = tree[1]
        XCTAssertFalse(TapTargetGeometry.unrelatedLandsCandidates(for: target, in: tree).map(\.ref).contains(4), "グラバーは聞く相手に入らない(実物の形)")
        func answer(_ lands: [Int], axHit: Int?, unresolved: [Int] = []) -> TouchLandsResponse {
            TouchLandsResponse(receiver: "_UIGrabber", lands: lands, unresolved: unresolved, axHit: axHit)
        }
        XCTAssertEqual(TapTargetGeometry.axHitToConfirm(answer([], axHit: 4), target: target, in: tree)?.ref, 4)
        XCTAssertNil(TapTargetGeometry.axHitToConfirm(answer([2], axHit: 4), target: target, in: tree), "対象に届く(自前描画)なら聞き直さない")
        XCTAssertNil(TapTargetGeometry.axHitToConfirm(answer([], axHit: 4, unresolved: [2]), target: target, in: tree), "対象の view を引けない")
        XCTAssertNil(TapTargetGeometry.axHitToConfirm(answer([], axHit: 3), target: target, in: tree), "枠が中心を含む要素は聞き直さない")
        XCTAssertNil(TapTargetGeometry.axHitToConfirm(answer([], axHit: nil), target: target, in: tree))
        XCTAssertNil(TapTargetGeometry.axHitToConfirm(nil, target: target, in: tree))
        let centre = (x: target.frame.centerX, y: target.frame.centerY)
        XCTAssertEqual(TapTargetGeometry.touchLandsOnUnrelatedElement(answer([4], axHit: 4), target: 2, centre: centre, asked: [tree[3]])?.ref, 4,
                       "聞き直してグラバーに届くと言えたら断る")
    }
}

/// DSL の tap: 門が開く木で `hitTest(query:)` が false のときだけ撃たずに断る
final class OtherLayerHitTestWiringTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func element(_ ref: Int, _ type: String, _ id: String, _ label: String, _ frame: FTRect, depth: Int,
                         scrollable: Bool? = nil, z: Int? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth, scrollable: scrollable, z: z)
    }

    private func sheetTree() -> [ElementInfo] {
        [element(1, "other", "list_main", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
         element(2, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2),
         element(3, "other", "list_queue", "list_queue", FTRect(x: 0, y: 300, width: 402, height: 574), depth: 1, scrollable: true),
         element(4, "button", "queue_row_03", "キュー 03", FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2)]
    }

    private func closedGateTree() -> [ElementInfo] {
        // 同じ容器の中の重なり = 門は閉じる
        [element(1, "other", "list", "list", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
         element(2, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2),
         element(4, "button", "queue_row_03", "キュー 03", FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2)]
    }

    private func run(_ tree: [ElementInfo], answer: HitTestAnswer, android: Bool = false)
        async -> (FakeQueryDriver, StepOutcome) {
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer)
        let outcome = await StepExecutor(driver: driver, isAndroid: android, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        return (driver, outcome)
    }

    func testFalseRefusesWithoutTouching() async {
        let (driver, outcome) = await run(sheetTree(), answer: .hittable(false))
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("cannot be hit"), message)
        XCTAssertTrue(message.contains("queue_row_03"), "覆いを名指しすること: \(message)")
        XCTAssertEqual(driver.queries.count, 1)
        XCTAssertEqual(driver.queries.first?.identifier, "row_main_07")
    }

    /// 断る前の読み直し: 画面の切り替わりの途中の木に残った前の画面の部品は、読み直すと無い = 新しい木の対象を押す。
    /// 覆いが残る・対象が動いた・まだ当たらない・対象が消えたときは断るまま
    func testACoverGoneOnRereadIsNotRefused() async {
        func run(after: [ElementInfo], then: HitTestAnswer) async -> (FakeQueryDriver, StepOutcome) {
            let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(false))
            driver.afterFirstHitTest = (after, then)
            let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
            return (driver, outcome)
        }
        let old = sheetTree()
        let gone = [old[0], element(9, "button", "row_main_07", "本文 07", old[1].frame, depth: 2)]
        let (fired, outcome) = await run(after: gone, then: .hittable(true))
        XCTAssertEqual(fired.taps, ["ref:9"], "新しい木の ref で押す \(outcome.status)")
        XCTAssertTrue(outcome.driverFallback?.contains("was gone when it was read again") == true, "\(outcome.driverFallback ?? "nil")")
        var moved = gone
        moved[1] = element(2, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 200, width: 402, height: 60), depth: 2)
        for (name, after, then) in [("覆いが残る", sheetTree(), HitTestAnswer.hittable(true)), ("動いた", moved, .hittable(true)),
                                    ("まだ当たらない", gone, .hittable(false)), ("答えなし", gone, .unavailable),
                                    ("対象が消えた", Array(gone.prefix(1)), .hittable(true))] {
            let (driver, refused) = await run(after: after, then: then)
            XCTAssertTrue(driver.taps.isEmpty, "\(name): 撃った \(driver.taps)")
            guard case .failed(let message) = refused.status else { XCTFail("\(name): \(refused.status)"); continue }
            XCTAssertTrue(message.contains("cannot be hit"), "\(name): \(message)")
        }
    }

    func testTrueAndUnavailableAndUnresolvableStillFire() async {
        for answer in [HitTestAnswer.hittable(true), .unavailable, .unresolvable] {
            let (driver, outcome) = await run(sheetTree(), answer: answer)
            XCTAssertFalse(driver.taps.isEmpty, "\(answer): 撃たれなかった \(outcome.status)")
            XCTAssertEqual(driver.queries.count, 1, "\(answer)")
        }
    }

    /// ブリッジが申告した可視域(中心が外)で寄せる前にも、覆いの当たりの確かめを通す(申告は兄弟の覆いを数えない)。
    /// 届かないと言い切れたら撃たない・答えが無ければ申告の可視域の中心を撃つ
    func testDeclaredVisiblePartStillPassesTheCoverCheck() async {
        var tree = sheetTree()
        tree[1].visibleFrame = FTRect(x: 0, y: 440, width: 402, height: 20)
        let (refused, refusedOutcome) = await run(tree, answer: .hittable(false))
        XCTAssertTrue(refused.taps.isEmpty, "撃った: \(refused.taps)")
        guard case .failed(let message) = refusedOutcome.status else { return XCTFail("\(refusedOutcome.status)") }
        XCTAssertTrue(message.contains("cannot be hit"), "覆いの確かめで断る: \(message)")
        let (fired, _) = await run(tree, answer: .unavailable)
        XCTAssertEqual(fired.taps.count, 1, "\(fired.taps)")
        XCTAssertEqual(fired.taps, ["xy:201.0,450.0"], "申告の可視域の中心")
    }

    /// type の焦点合わせのタップにも、tap と同じ覆いの判定を撃つ前に通す(覆いに届くと言い切れたら撃たずに断る)
    func testTypeIsRefusedWhenTheFocusTapWouldLandOnACover() async {
        var tree = sheetTree()
        tree[1] = element(2, "textField", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2)
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: .hittable(true),
                                     lands: TouchLandsResponse(receiver: "HostingView", lands: [4], unresolved: []))
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "type", locator: FlowLocator(label: "本文 07"), text: "7"))
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("did not touch"), message)
        XCTAssertTrue(message.contains("queue_row_03") || message.contains("キュー 03"), "覆いを名指しすること: \(message)")
    }

    /// 対照: 覆いの疑いが無い木では type は従来どおり撃つ
    func testTypeFiresWhenNothingCoversTheField() async {
        var tree = closedGateTree()
        tree[1] = element(2, "textField", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2)
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: .hittable(true))
        _ = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "type", locator: FlowLocator(label: "本文 07"), text: "7"))
        XCTAssertTrue(driver.taps.contains { $0.hasPrefix("type") }, "撃たれていない: \(driver.taps)")
    }

    /// 左へ退いた前の画面の行は撃った後の疑いに控えない(重なる別の層の行は控える)。押す前の当たり判定は聞く
    func testLeftBehindPreviousScreenRowIsNotRecordedAsASuspect() async {
        var tree = sheetTree()
        tree[0] = element(1, "other", "list_previous", "list_previous", FTRect(x: -121, y: 0, width: 402, height: 874),
                          depth: 1, scrollable: true)
        tree[1] = element(2, "button", "row_previous", "前の行", FTRect(x: -105, y: 400, width: 370, height: 52), depth: 2)
        tree[2] = element(3, "other", "list_current", "list_current", FTRect(x: 0, y: 0, width: 402, height: 874),
                          depth: 1, scrollable: true)
        tree[3] = element(4, "button", "btn_target", "対象", FTRect(x: 0, y: 396, width: 402, height: 60), depth: 2)
        for (subject, expected) in [(tree, false), (sheetTree(), true)] {
            let driver = FakeQueryDriver(elements: subject, screen: screen, answer: .hittable(true))
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            let label = expected ? "本文 07" : "対象"
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: label)))
            XCTAssertEqual(driver.taps.count, 1, "\(outcome.status)")
            XCTAssertEqual(driver.queries.count, 1)
            XCTAssertEqual(executor.lastInteraction?.coverSuspect != nil, expected,
                           "\(String(describing: executor.lastInteraction?.coverSuspect))")
        }
    }

    /// 重なる相手が無くても、申告の可視域が大きさ 0 の対象だけは当たり判定を聞き、false なら撃たない。申告なし・一部見えている・Android は聞かない
    func testEmptyDeclaredVisibleAreaAsksTheHitTestAndRefusesOnlyOnFalse() async {
        func tree(_ visible: FTRect?) -> [ElementInfo] {
            var row = element(2, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2)
            row.visibleFrame = visible
            return [element(1, "other", "list", "list", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true), row]
        }
        let empty = FTRect(x: 0, y: 400, width: 0, height: 0)
        let (refused, outcome) = await run(tree(empty), answer: .hittable(false))
        XCTAssertTrue(refused.taps.isEmpty, "撃った: \(refused.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("visible area is reported as empty"), message)
        XCTAssertEqual(refused.queries.count, 1)
        for answer in [HitTestAnswer.hittable(true), .unavailable, .unresolvable] {
            let (driver, outcome) = await run(tree(empty), answer: answer)
            XCTAssertEqual(driver.taps.count, 1, "\(answer): \(outcome.status)")
        }
        let unasked: [(String, FTRect?, Bool)] = [("申告なし", nil, false), ("一部", FTRect(x: 0, y: 400, width: 402, height: 60), false),
                                                  ("Android", empty, true)]
        for (name, visible, android) in unasked {
            let (driver, _) = await run(tree(visible), answer: .hittable(false), android: android)
            XCTAssertEqual(driver.queries.count, 0, name)
            XCTAssertEqual(driver.taps.count, 1, name)
        }
    }

    /// 同じ容器の中の重なりは別の層の門を開けない = false でも断らずに撃つ。押せる兄弟の最前面の覆いなので押す点は1回聞く
    /// (`hitPointAvoidedCovers`。false なら点は使わない)
    func testClosedGateNeverRefuses() async {
        let (driver, outcome) = await run(closedGateTree(), answer: .hittable(false))
        XCTAssertFalse(driver.taps.isEmpty, "門が閉じているのに断った: \(outcome.status)")
        XCTAssertEqual(driver.queries.count, 1)
    }

    /// false でも、in-app の当たり判定が「対象だけに届く」と答えたら撃ち、注記を残す(送って戻した SwiftUI の FAB の形)
    func testFalseButTouchReachingOnlyTheTargetFiresWithANote() async {
        let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(false),
                                     lands: TouchLandsResponse(receiver: "HostingView", lands: [2], unresolved: []))
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertEqual(driver.landsAsked, [[2, 4]], "対象と覆いの候補を聞くこと")
        XCTAssertEqual(driver.taps.count, 1, "撃たなかった: \(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.touchReachesTargetDespiteHitTest), "\(outcome.notes)")
    }

    /// false で、当たり判定が覆いにも届くと答えたら断る(自前描画・本当に覆われている形)
    func testFalseAndTouchReachingACoverRefuses() async {
        let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(false),
                                     lands: TouchLandsResponse(receiver: "FlutterView", lands: [2, 4], unresolved: []))
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("cannot be hit"), message)
        XCTAssertFalse(outcome.notes.contains(.touchReachesTargetDespiteHitTest))
    }

    /// true も誤ることがある(SwiftUI の半分のシートの裏の行): 当たり判定が「対象に届かず覆いに届く」と言い切ったときだけ断る
    func testTrueButTouchLandingOnlyOnACoverRefuses() async {
        let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true),
                                     lands: TouchLandsResponse(receiver: "HostingView", lands: [4], unresolved: []))
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertEqual(driver.landsAsked, [[2, 4]])
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("lands on"), message)
        XCTAssertTrue(message.contains("queue_row_03"), "届いた覆いを名指すこと: \(message)")
    }

    /// true で、対象にも届く(自前描画 = 全要素が同じ view)・答えられない・引けない ref がある、は従来どおり撃つ
    func testTrueFiresUnlessTheTouchProvablyMissesTheTarget() async {
        let answers: [TouchLandsResponse?] = [
            TouchLandsResponse(receiver: "FlutterView", lands: [2, 4], unresolved: []),
            TouchLandsResponse(receiver: "HostingView", lands: [2], unresolved: []),
            TouchLandsResponse(receiver: "HostingView", lands: [4], unresolved: [2]),
            TouchLandsResponse(receiver: nil, lands: [], unresolved: []),
            nil,
        ]
        for lands in answers {
            let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true), lands: lands)
            let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
            XCTAssertEqual(driver.taps.count, 1, "\(String(describing: lands)): 撃たれなかった \(outcome.status)")
        }
    }

    /// 覆いの候補に無いグラバーに本物のタッチが届くと言い切れたら、撃たずに断る(中心を含む別の要素があるタップだけ聞く)
    func testTouchLandingOnAnUnrelatedTreeElementRefusesEvenWithoutACoverCandidate() async {
        let tree = [element(1, "other", "root", "root", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 0),
                    element(2, "button", "row_main_08", "本文 08", FTRect(x: 0, y: 755, width: 402, height: 74), depth: 1),
                    element(3, "other", "sheet", "sheet", FTRect(x: 0, y: 700, width: 402, height: 174), depth: 1),
                    element(4, "other", "grabber", "Sheet Grabber", FTRect(x: 175, y: 796, width: 52, height: 3), depth: 2)]
        for (lands, fires) in [(TouchLandsResponse(receiver: "_UIGrabber", lands: [4], unresolved: []), false),
                               (TouchLandsResponse(receiver: "HostingView", lands: [2], unresolved: []), true),
                               (TouchLandsResponse(receiver: "Field", lands: [], unresolved: []), true)] {
            let driver = FakeQueryDriver(elements: tree, screen: screen, answer: .hittable(true), lands: lands)
            let outcome = await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false,
                                             tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 08")))
            XCTAssertEqual(driver.landsAsked.first?.first, 2, "\(outcome.status) \(outcome.notes)")
            XCTAssertEqual(driver.taps.isEmpty, !fires, "\(lands): \(outcome.status)")
            if !fires, case .failed(let message) = outcome.status { XCTAssertTrue(message.contains("lands on"), message) }
        }
    }

    /// 隠れたバーのボタンの中心に、一覧の上端の外へ出た(送り残しと読まれる)行が重なる形
    private func hiddenBarTree(rowOverlapsCentre: Bool = true) -> [ElementInfo] {
        [element(1, "other", "bar_top", "bar_top", FTRect(x: 0, y: 0, width: 402, height: 163), depth: 1),
         element(2, "button", "btn_top_action", "上アクション", FTRect(x: 322, y: 127, width: 64, height: 20), depth: 2),
         element(3, "other", "list", "list", FTRect(x: 0, y: 163, width: 402, height: 711), depth: 1, scrollable: true),
         element(4, "button", "row_h_12", "行 12",
                 FTRect(x: 0, y: rowOverlapsCentre ? 108 : 60, width: 402, height: 48), depth: 2)]
            + (0..<5).map { i in
                element(5 + i, "button", "row_h_\(13 + i)", "行 \(13 + i)",
                        FTRect(x: 0, y: 163 + Double(i) * 48, width: 402, height: 48), depth: 2)
            }
    }

    private func runHidden(_ tree: [ElementInfo], answer: HitTestAnswer, lands: TouchLandsResponse? = nil)
        async -> (FakeQueryDriver, StepOutcome) {
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer, lands: lands)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "上アクション")))
        return (driver, outcome)
    }

    func testOutsideWindowRowOverTheCentreIsNotACandidateButIsProbed() {
        let tree = hiddenBarTree()
        XCTAssertTrue(TapTargetGeometry.otherLayerCoverCandidates(tree[1], in: tree, screen: screen).isEmpty, "前提: 送り残しは候補から外れる")
        XCTAssertEqual(TapTargetGeometry.outsideWindowOverlapProbe(tree[1], in: tree, screen: screen)?.identifier, "row_h_12")
    }

    func testOutsideWindowRowNotOverTheCentreIsNotProbed() {
        let tree = hiddenBarTree(rowOverlapsCentre: false)
        XCTAssertNil(TapTargetGeometry.outsideWindowOverlapProbe(tree[1], in: tree, screen: screen))
    }

    /// 送り残しの行が中心に重なり false → 撃たずに断る(名指さない)
    func testOutsideWindowRowAndFalseRefusesWithoutNaming() async {
        let (driver, outcome) = await runHidden(hiddenBarTree(), answer: .hittable(false))
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        XCTAssertEqual(driver.queries.count, 1)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("cannot be hit"), message)
        XCTAssertFalse(message.contains("row_h_12") || message.contains("行 12"), "手前だと名指さない: \(message)")
    }

    /// 同じ形で true・答えられない・引き当て不能は撃つ(1回だけ聞く)
    func testOutsideWindowRowAndNonFalseAnswersFire() async {
        for answer in [HitTestAnswer.hittable(true), .unavailable, .unresolvable] {
            let (driver, outcome) = await runHidden(hiddenBarTree(), answer: answer)
            XCTAssertEqual(driver.taps.count, 1, "\(answer): 撃たれなかった \(outcome.status)")
            XCTAssertEqual(driver.queries.count, 1, "\(answer)")
        }
    }

    /// 重ならない形では照会しない
    func testOutsideWindowRowNotOverTheCentreNeverAsks() async {
        let (driver, _) = await runHidden(hiddenBarTree(rowOverlapsCentre: false), answer: .hittable(false))
        XCTAssertTrue(driver.queries.isEmpty, "\(driver.queries)")
        XCTAssertEqual(driver.taps.count, 1)
    }

    /// inapp-boost: false でも本物のタッチが対象だけに届くなら撃つ(既存の false の扱いと同じ)
    func testOutsideWindowRowAndFalseButTouchReachingOnlyTheTargetFires() async {
        let (driver, outcome) = await runHidden(
            hiddenBarTree(), answer: .hittable(false),
            lands: TouchLandsResponse(receiver: "HostingView", lands: [2], unresolved: []))
        XCTAssertEqual(driver.landsAsked, [[2, 4]])
        XCTAssertEqual(driver.taps.count, 1, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.touchReachesTargetDespiteHitTest))
    }

    /// CMP の xcuitest の木(E2EY-CMP の半分のシート・iPad の実測の形): 送れる容器は画面全体の1つだけで、シートの一覧は送れると申告されない
    private func sharedScrollerTree(scroller: FTRect? = nil, queueDepth: Int = 2, queueParent: Bool = true,
                                    queueY: Double = 380, z: Int? = nil) -> [ElementInfo] {
        var tree = [element(1, "scrollView", "root", "root", scroller ?? screen, depth: 1, scrollable: true, z: z),
                    element(2, "button", "row_main_13", "row_main_13", FTRect(x: 0, y: 400, width: 402, height: 56), depth: 3, z: z)]
        if queueParent {
            tree.append(element(3, "other", "list_queue", "list_queue", FTRect(x: 60, y: 300, width: 282, height: 574), depth: queueDepth, z: z))
        }
        tree.append(element(4, "button", "queue_row_00", "queue_row_00", FTRect(x: 60, y: queueY, width: 282, height: 56),
                            depth: queueDepth + 1, z: z))
        return tree
    }

    private func sharedProbe(_ tree: [ElementInfo]) -> String? {
        TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(tree[1], in: tree, screen: screen)?.identifier
    }

    private func runShared(_ tree: [ElementInfo], answer: HitTestAnswer, lands: TouchLandsResponse? = nil)
        async -> (FakeQueryDriver, StepOutcome) {
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer, lands: lands)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "row_main_13")))
        return (driver, outcome)
    }

    func testRowUnderASheetSharingTheFullScreenScrollerIsProbed() {
        let tree = sharedScrollerTree()
        XCTAssertTrue(TapTargetGeometry.otherLayerCoverCandidates(tree[1], in: tree, screen: screen).isEmpty, "前提: 容器が同じ = 既存の門は開かない")
        XCTAssertEqual(sharedProbe(tree), "queue_row_00")
        // 親が同じ(間の入れ物が木に出ない)でも深さが違えば別の枝
        XCTAssertEqual(sharedProbe(sharedScrollerTree(queueDepth: 1, queueParent: false)), "queue_row_00")
    }

    func testSharedScrollerProbeStaysClosedForOtherShapes() {
        XCTAssertNil(sharedProbe(sharedScrollerTree(queueParent: false)), "親も深さも同じ = 同じ一覧の行どうし")
        XCTAssertNil(sharedProbe(sharedScrollerTree(scroller: FTRect(x: 0, y: 100, width: 402, height: 774))), "画面全体の容器でない")
        XCTAssertNil(sharedProbe(sharedScrollerTree(queueY: 440)), "中心に重ならない")
        XCTAssertNil(sharedProbe(sharedScrollerTree(z: 0)), "塗り順のある木")
        var overLink = sharedScrollerTree()
        overLink[3].type = "link"
        XCTAssertNil(sharedProbe(overLink), "リンクの重なり")
        var linkTarget = sharedScrollerTree()
        linkTarget[1].type = "link"
        XCTAssertNil(sharedProbe(linkTarget), "リンクが対象")
        var inPage = sharedScrollerTree()
        inPage.insert(element(9, "webView", "page", "page", screen, depth: 2), at: 1)
        XCTAssertNil(TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(inPage[2], in: inPage, screen: screen), "ページの中身")
    }

    /// 門の残りの条件: 画面の外の中心・包含・相手の容器・画面全体と読む4辺
    func testSharedScrollerProbeBoundaries() {
        func tree(target: FTRect, over: FTRect) -> [ElementInfo] {
            var t = sharedScrollerTree()
            t[1].frame = target
            t[3].frame = over
            return t
        }
        let row = FTRect(x: 0, y: 400, width: 402, height: 56)
        XCTAssertNil(sharedProbe(tree(target: FTRect(x: 0, y: 860, width: 402, height: 56),
                                      over: FTRect(x: 60, y: 870, width: 282, height: 56))), "中心が画面の外")
        XCTAssertNil(sharedProbe(tree(target: row, over: FTRect(x: 0, y: 380, width: 402, height: 100))), "相手が対象を包む")
        XCTAssertNil(sharedProbe(tree(target: row, over: FTRect(x: 60, y: 410, width: 282, height: 30))), "対象が相手を包む")
        var ownScroller = sharedScrollerTree()
        ownScroller[2] = element(3, "other", "list_queue", "list_queue", FTRect(x: 60, y: 300, width: 282, height: 574),
                                 depth: 2, scrollable: true)
        XCTAssertNil(sharedProbe(ownScroller), "相手が別の容器(既存の門の担当)")
        for scroller in [FTRect(x: 10, y: 0, width: 392, height: 874), FTRect(x: 0, y: 0, width: 390, height: 874),
                         FTRect(x: 0, y: 0, width: 402, height: 860)] {
            XCTAssertNil(sharedProbe(sharedScrollerTree(scroller: scroller)), "\(scroller)")
        }
    }

    /// 手前のタブを押す手(E2E-CMP の実測の形): 裏へ潜った行が中心に重なるので聞くが、答えは true = 押す
    func testFrontTabOverAScrolledRowIsAskedAndStillTouched() async {
        let tree = [element(1, "scrollView", "root", "root", screen, depth: 1, scrollable: true),
                    element(2, "button", "row_11", "row_11", FTRect(x: 16, y: 790, width: 370, height: 56), depth: 3),
                    element(3, "button", "row_main_13", "row_main_13", FTRect(x: 0, y: 792, width: 134, height: 48), depth: 2)]
        XCTAssertEqual(TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(tree[2], in: tree, screen: screen)?.identifier, "row_11")
        let (driver, outcome) = await runShared(tree, answer: .hittable(true))
        XCTAssertEqual(driver.queries.count, 1)
        XCTAssertEqual(driver.taps.count, 1, "\(outcome.status)")
    }

    /// 容器の直後に並ぶ手前の層のボタンは、素の depth では容器の中身に見える。木に出した祖先の数で引けるときはそちらに従う
    func testButtonOutsideTheScrollerByKeptDepthIsNotProbed() {
        var tree = [element(1, "scrollView", "root", "root", screen, depth: 1, scrollable: true),
                    element(2, "button", "row", "row", FTRect(x: 0, y: 690, width: 402, height: 50), depth: 3),
                    element(3, "button", "fab", "fab", FTRect(x: 320, y: 700, width: 56, height: 56), depth: 2)]
        func probe() -> String? {
            TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(tree[2], in: tree, screen: screen)?.identifier
        }
        XCTAssertEqual(probe(), "row", "前提: 素の depth では開く")
        // 行は容器の子、ボタンは容器の兄弟(行をボタンの後ろに置くと行がボタンの子に読め、別の条件で外れる)
        for (i, kept) in [0, 1, 0].enumerated() { tree[i].keptDepth = kept }
        XCTAssertNil(probe())
    }

    /// 実アプリの木で新しく `isHittable` を聞くことになる件数(聞くだけ・断るのは false のときだけ)
    func testSharedScrollerProbeOnRealAppCorpus() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("ios-") }
        XCTAssertGreaterThan(files.count, 15, "コーパスに届いていない")
        var fired: [String] = []
        for file in files {
            let snap = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for e in snap.elements where BridgeSnapshotThinning.operableTypes.contains(e.type) {
                if TapTargetGeometry.otherLayerCoverSuspect(e, in: snap.elements, screen: snap.screen) == nil,
                   let over = TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(e, in: snap.elements, screen: snap.screen) {
                    fired.append("\(file.lastPathComponent): \(TapTargetGeometry.describe(e)) <- \(TapTargetGeometry.describe(over))")
                }
            }
        }
        // 増えたら1件ずつ見てから変える(Web ページの中身とリンクを外す前は 24 件)
        XCTAssertEqual(fired, [])
    }

    func testSharedScrollerOverlapAndFalseRefusesNamingTheOverlap() async {
        let (driver, outcome) = await runShared(sharedScrollerTree(), answer: .hittable(false))
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        XCTAssertEqual(driver.queries.count, 1)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("#queue_row_00 overlaps its centre"), message)
        XCTAssertTrue(message.contains("nothing was touched"), message)
    }

    func testSharedScrollerOverlapAndNonFalseAnswersFire() async {
        for answer in [HitTestAnswer.hittable(true), .unavailable, .unresolvable] {
            let (driver, outcome) = await runShared(sharedScrollerTree(), answer: answer)
            XCTAssertEqual(driver.taps.count, 1, "\(answer): 撃たれなかった \(outcome.status)")
        }
        let (driver, outcome) = await runShared(sharedScrollerTree(), answer: .hittable(false),
                                                lands: TouchLandsResponse(receiver: "HostingView", lands: [2], unresolved: []))
        XCTAssertEqual(driver.taps.count, 1, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.touchReachesTargetDespiteHitTest))
    }

    /// 中心だけ別の層の帯(タブ)に覆われ、上に見えている部分が残る行
    private func rowUnderTabTree(z: Bool) -> [ElementInfo] {
        [element(1, "other", "list_main", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true, z: z ? 0 : nil),
         element(2, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 760, width: 402, height: 100), depth: 2, z: z ? 1 : nil),
         element(3, "button", "tab_home", "ホーム", FTRect(x: 0, y: 790, width: 402, height: 84), depth: 1, z: z ? 2 : nil)]
    }

    /// 塗り順のある木(全要素に z。`PaintOrder.isReal`): 見えている部分を押し、別の層の照会は門が閉じて撃たない
    /// (照会が false を返しても断らない = 押せる行を断る誤った赤にしない)
    func testVisiblePartWinsOverTheQuery() async {
        let tree = rowUnderTabTree(z: true)
        XCTAssertNil(TapTargetGeometry.otherLayerCoverSuspect(tree[1], in: tree, screen: screen), "前提: 塗り順のある木は門が閉じる")
        let (driver, outcome) = await run(tree, answer: .hittable(false))
        XCTAssertTrue(driver.queries.isEmpty, "見えている部分を押せる形で照会した: \(driver.queries)")
        XCTAssertEqual(driver.taps.count, 1, "見えている部分を撃つこと: \(driver.taps) \(outcome.status)")
        XCTAssertTrue(driver.taps.first?.hasPrefix("xy:") == true, "\(driver.taps)")
    }

    /// 塗り順の無い木(z 無し)では見えている部分を選ばず、門が開いて照会し、false なら撃たずに断る
    func testWithoutPaintOrderTheQueryDecidesAndFalseRefuses() async {
        let tree = rowUnderTabTree(z: false)
        XCTAssertNotNil(TapTargetGeometry.otherLayerCoverSuspect(tree[1], in: tree, screen: screen), "前提: 門は開く形")
        let (driver, outcome) = await run(tree, answer: .hittable(false))
        XCTAssertEqual(driver.queries.count, 1)
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("cannot be hit"), message)
    }

    /// シートが木の前に並ぶ形(SwiftUI のように覆いが対象より前の ref)= 木の順の注記(may have hit)は出ない形。結果の文字を1つ持つ
    private func coverFirstTree() -> [ElementInfo] {
        [element(1, "other", "list_queue", "list_queue", FTRect(x: 0, y: 300, width: 402, height: 574), depth: 1, scrollable: true),
         element(2, "button", "queue_row_03", "キュー 03", FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2),
         element(3, "other", "list_main", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
         element(4, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2),
         element(5, "staticText", "txt_result", "player=none", FTRect(x: 16, y: 100, width: 200, height: 24), depth: 1)]
    }

    /// tap の後に結果を確かめて赤にする(実際に効かなかった = 失敗で分かる)
    private func tapThenFailingCheck(_ tree: [ElementInfo], answer: HitTestAnswer) async -> (tap: StepOutcome, check: StepOutcome) {
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let tap = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        let check = await executor.execute(FlowStep(assert: "textEquals", locator: FlowLocator(id: "txt_result"),
                                                    expected: "player=main:row_main_07", timeout: 0, occlusionGuard: false))
        return (tap, check)
    }

    /// **緑の手では黙り、後続が赤になったときだけ**、直前の tap が重なりの疑いのまま撃たれたことを名指して直し方を言う
    /// (true・答えなし・引き当て不能のどれでも = 照会で断れなかった形)
    func testFailureAfterAnUnconfirmedOtherLayerCoverNamesItAndSaysHowToFix() async {
        for answer in [HitTestAnswer.hittable(true), .unavailable, .unresolvable] {
            let (tap, check) = await tapThenFailingCheck(coverFirstTree(), answer: answer)
            guard case .passed = tap.status else { return XCTFail("\(answer): tap は撃つ \(tap.status)") }
            XCTAssertFalse((tap.driverFallback ?? "").contains("fix the scenario"), "\(answer): 緑の手で言った \(tap.driverFallback ?? "")")
            guard case .failed(let message) = check.status else { return XCTFail("\(answer): \(check.status)") }
            XCTAssertTrue(message.contains("queue_row_03") && message.contains("fix the scenario"), "\(answer): \(message)")
            XCTAssertTrue(check.notes.contains(.coveredTouchBeforeFailure), "\(answer): \(check.notes)")
        }
    }

    /// 木の順の覆い(may have hit)の形も同じく、赤になったときに直し方を言う
    func testFailureAfterATreeOrderCoverAlsoSaysHowToFix() async {
        var tree = sheetTree()
        tree.append(element(5, "staticText", "txt_result", "player=none", FTRect(x: 16, y: 100, width: 200, height: 24), depth: 1))
        let (_, check) = await tapThenFailingCheck(tree, answer: .hittable(true))
        guard case .failed(let message) = check.status else { return XCTFail("\(check.status)") }
        XCTAssertTrue(message.contains("fix the scenario"), message)
    }

    /// 容器の上端に貼り付いた見出しの下の行(塗り順の無い木 = 送り出さずに中心を撃つ)も、赤になったときに見出しを名指す。
    /// 形は 11/11 の xcuitest の赤の木: RN は見出しが全幅で木に出る・Flutter は見出しの文字の枠だけ(帯は推定)
    func testFailureAfterATapUnderAStickyHeaderNamesTheHeader() async {
        let rn = [element(1, "other", "scroll", "scroll", FTRect(x: 16, y: 157, width: 370, height: 700), depth: 1, scrollable: true),
                  element(2, "staticText", "hdr_B", "セクション B", FTRect(x: 16, y: 156, width: 370, height: 33), depth: 2),
                  element(3, "button", "row_s_B1", "本文 07", FTRect(x: 32, y: 161, width: 338, height: 44), depth: 2),
                  element(4, "button", "row_s_B2", "行 B2", FTRect(x: 32, y: 209, width: 338, height: 44), depth: 2),
                  element(5, "staticText", "txt_result", "player=none", FTRect(x: 16, y: 100, width: 200, height: 24), depth: 1)]
        let flutter = [element(1, "staticText", "hdr_F", "セクション F", FTRect(x: 16, y: 180, width: 83, height: 20), depth: 1),
                       element(2, "other", "scroll", "scroll", FTRect(x: 0, y: 170, width: 402, height: 704), depth: 1, scrollable: true),
                       element(3, "button", "row_s_F3", "本文 07", FTRect(x: 0, y: 170, width: 402, height: 45), depth: 2),
                       element(4, "button", "row_s_F4", "行 F4", FTRect(x: 0, y: 215, width: 402, height: 56), depth: 2),
                       element(5, "staticText", "txt_result", "player=none", FTRect(x: 16, y: 100, width: 200, height: 24), depth: 1)]
        for (name, tree, header) in [("RN", rn, "hdr_B"), ("Flutter", flutter, "hdr_F")] {
            let (tap, check) = await tapThenFailingCheck(tree, answer: .unavailable)
            guard case .passed = tap.status else { return XCTFail("\(name): tap は撃つ \(tap.status)") }
            guard case .failed(let message) = check.status else { return XCTFail("\(name): \(check.status)") }
            XCTAssertTrue(message.contains(header) && message.contains("fix the scenario"), "\(name): \(message)")
            XCTAssertTrue(check.notes.contains(.coveredTouchBeforeFailure), "\(name): \(check.notes)")
        }
    }

    /// 重なりの疑いが無い tap の後の赤には言わない
    func testFailureWithoutOverlapSaysNothingAboutCovering() async {
        let tree = [element(1, "other", "list_main", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    element(2, "button", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2),
                    element(5, "staticText", "txt_result", "player=none", FTRect(x: 16, y: 100, width: 200, height: 24), depth: 1)]
        let (_, check) = await tapThenFailingCheck(tree, answer: .unavailable)
        guard case .failed(let message) = check.status else { return XCTFail("\(check.status)") }
        XCTAssertFalse(message.contains("fix the scenario"), message)
        XCTAssertFalse(check.notes.contains(.coveredTouchBeforeFailure), "\(check.notes)")
    }

    /// 覆いに中心を覆われた行で XCTest が覆いの外の点を選んだら、その点を押す(実測 E2EY A13: 点 (40.2, 362.6) で行が効いた)。
    /// 点が覆いの中・中心のままなら従来どおり中心(ref)
    func testTrueWithAPointClearOfTheCoverTouchesThatPoint() async {
        for (point, expected) in [((200.0, 450.0), "xy:200.0,450.0"), ((200.0, 420.0), "ref:2"), ((201.0, 430.0), "ref:2")] {
            let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true))
            driver.hitPoint = point
            let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
            XCTAssertEqual(driver.taps.first, expected, "\(point)")
            if expected.hasPrefix("xy") {
                XCTAssertTrue((outcome.driverFallback ?? "").contains("away from #queue_row_03"), outcome.driverFallback ?? "")
            }
        }
    }

    /// 欄の操作は点を使わない(欄は中心で操作する)・in-app の答えが揃っていて点が対象に届かないなら使わない・点が系列の外の押せる要素の上なら使わない
    func testThePointIsNotUsedForFieldsOrWhenItLandsElsewhere() async {
        var fieldTree = sheetTree()
        fieldTree[1] = element(2, "textField", "row_main_07", "本文 07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2)
        // 点(y 450)は欄に届き、中心(y 430)は覆いに届く: 欄は点を使わず、中心で届く先の断りまで進む
        let fieldDriver = FakeQueryDriver(elements: fieldTree, screen: screen, answer: .hittable(true))
        fieldDriver.hitPoint = (200, 450)
        fieldDriver.landsAt = { _, y in TouchLandsResponse(receiver: "HostingView", lands: y >= 440 ? [2] : [4], unresolved: []) }
        let fieldOutcome = await StepExecutor(driver: fieldDriver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "type", locator: FlowLocator(label: "本文 07"), text: "7"))
        XCTAssertTrue(fieldDriver.taps.isEmpty, "欄に点を使った: \(fieldDriver.taps)")
        guard case .failed = fieldOutcome.status else { return XCTFail("\(fieldOutcome.status)") }

        let landsDriver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true),
                                          lands: TouchLandsResponse(receiver: "HostingView", lands: [4], unresolved: []))
        landsDriver.hitPoint = (200, 450)
        // 点の届く先を聞くのは主が in-app の回だけ(inapp-boost)
        _ = await StepExecutor(driver: landsDriver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertFalse(landsDriver.taps.contains { $0.hasPrefix("xy:") }, "覆いに届く点を使った: \(landsDriver.taps)")

        // 同じ層(対象と同じ一覧)の押せる要素の上の点
        var otherTree = sheetTree()
        otherTree.insert(element(5, "button", "btn_badge", "バッジ", FTRect(x: 150, y: 440, width: 100, height: 20), depth: 2), at: 2)
        let otherDriver = FakeQueryDriver(elements: otherTree, screen: screen, answer: .hittable(true))
        otherDriver.hitPoint = (200, 450)
        _ = await StepExecutor(driver: otherDriver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertFalse(otherDriver.taps.contains { $0.hasPrefix("xy:") }, "別の押せる要素の上の点を使った: \(otherDriver.taps)")
    }

    /// 別の層の押せる要素の上の点も使わない(塗り順の無い木では手前か奥か言えない)・xcuitest モード(主が in-app でない)は点の届く先を聞かない
    func testOtherLayerElementsAlsoBlockThePointAndXCUITestModeDoesNotAskLands() async {
        var tree = sheetTree()
        tree.append(element(5, "button", "queue_row_04", "キュー 04", FTRect(x: 150, y: 440, width: 100, height: 20), depth: 2))
        let blocked = FakeQueryDriver(elements: tree, screen: screen, answer: .hittable(true))
        blocked.hitPoint = (200, 450)
        _ = await StepExecutor(driver: blocked, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertFalse(blocked.taps.contains { $0.hasPrefix("xy:") }, "\(blocked.taps)")

        let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true),
                                     lands: TouchLandsResponse(receiver: "HostingView", lands: [], unresolved: []))
        driver.hitPoint = (200, 450)
        _ = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertEqual(driver.taps.first, "xy:200.0,450.0", "xcuitest モードは届く先を聞かずに点を使う")
    }

    /// in-app の答えが揃っていて、点が対象に届かないなら点を使わない
    func testInAppAnswerThatThePointMissesTheTargetDropsIt() async {
        let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true))
        driver.hitPoint = (200, 450)
        driver.landsAt = { _, y in TouchLandsResponse(receiver: "UIView", lands: y >= 440 ? [] : [2], unresolved: []) }
        _ = await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertFalse(driver.taps.contains { $0.hasPrefix("xy:200") }, "\(driver.taps)")
    }

    /// 木に出ていない台の中の点も XCTest は押せると答える: 確かめていない回は覆いに当たった可能性と点を言い、
    /// in-app の当たり判定が対象だけに届くと答えた回は言わない
    func testThePointNoteWarnsUnlessTheAppConfirmedTheTarget() async {
        let caveat = "may have landed on the cover"
        for (lands, inApp, warns) in [(nil, false, true), (nil, true, true),
                                      (TouchLandsResponse(receiver: "V", lands: [2], unresolved: []), true, false),
                                      (TouchLandsResponse(receiver: "V", lands: [2, 4], unresolved: []), true, true),
                                      (TouchLandsResponse(receiver: "V", lands: [2], unresolved: [4]), true, true)]
            as [(TouchLandsResponse?, Bool, Bool)] {
            let driver = FakeQueryDriver(elements: sheetTree(), screen: screen, answer: .hittable(true), lands: lands)
            driver.hitPoint = (200, 450)
            let outcome = await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inApp, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
            let note = outcome.driverFallback ?? ""
            XCTAssertTrue(note.contains("(200, 450)"), note)
            XCTAssertEqual(note.contains(caveat), warns, "\(String(describing: lands)) inApp=\(inApp): \(note)")
        }
    }

    /// 実測の A13(E2EY-iOS の xcuitest・報告書の木): 覆うボタンは行と同じ層の押せる兄弟 = 最前面の覆いの形だけで来る。
    /// XCTest の点 (40.2, 357.3) は覆いの外 → その点を押す。押せない最前面の覆いは避ける枠に入れない
    func testOperableFrontCoverOfTheSameLayerUsesThePoint() async {
        let tree = [element(1, "other", "list_q", "list_q", FTRect(x: 0, y: 160, width: 402, height: 600), depth: 1, scrollable: true),
                    element(2, "button", "row_q_02", "行 Q02", FTRect(x: 0, y: 295, width: 402, height: 56), depth: 2),
                    element(3, "button", "row_q_03", "本文 07", FTRect(x: 0, y: 351, width: 402, height: 56), depth: 2),
                    element(4, "button", "btn_partial_cover", "覆うボタン", FTRect(x: 16, y: 375, width: 370, height: 40), depth: 2)]
        XCTAssertEqual(TapTargetGeometry.hitPointAvoidedCovers(for: tree[2], in: tree, screen: screen, inferContainer: true,
                                                              paintOrderIsReal: false).map(\.ref), [4])
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: .hittable(true))
        driver.hitPoint = (40.2, 357.3)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
        XCTAssertEqual(driver.taps.first, "xy:40.2,357.3")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("btn_partial_cover"), outcome.driverFallback ?? "")

        var textCover = tree
        textCover[3] = element(4, "staticText", "txt_cover", "覆う文字", FTRect(x: 16, y: 375, width: 370, height: 40), depth: 2)
        XCTAssertTrue(TapTargetGeometry.hitPointAvoidedCovers(for: textCover[2], in: textCover, screen: screen, inferContainer: true,
                                                             paintOrderIsReal: false).isEmpty, "押せない覆いは足さない")
    }

    /// 貼り付く見出しの下の行も、XCTest が見出しの外の点を選んだらその点を押す(OI-216 の RN。実測 E2EX-RN: 点 (65.8, 205.6))
    func testStickyHeaderRowIsTouchedAtThePointClearOfTheHeader() async {
        let rn = [element(1, "other", "scroll", "scroll", FTRect(x: 16, y: 157, width: 370, height: 700), depth: 1, scrollable: true),
                  element(2, "staticText", "hdr_A", "セクション A", FTRect(x: 16, y: 157, width: 370, height: 33), depth: 2),
                  element(3, "button", "row_s_A0", "本文 07", FTRect(x: 32, y: 166, width: 338, height: 44), depth: 2),
                  element(4, "button", "row_s_A1", "行 A1", FTRect(x: 32, y: 214, width: 338, height: 44), depth: 2)]
        for (point, expected) in [((65.8, 205.6), "xy:65.8,205.6"), ((201.0, 188.0), "ref:3")] {
            let driver = FakeQueryDriver(elements: rn, screen: screen, answer: .hittable(true))
            driver.hitPoint = point
            _ = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(label: "本文 07")))
            XCTAssertEqual(driver.taps.first, expected, "\(point)")
        }
    }

    func testAndroidNeverAsks() async {
        let (driver, _) = await run(sheetTree(), answer: .hittable(false), android: true)
        XCTAssertTrue(driver.queries.isEmpty, "Android で照会した")
    }
}

/// XCUITest の木で一覧の枠が画面の外へはみ出す形(キーボードで縮んだメニューの台 = 台は木に出ない)の門と、DSL の tap の配線。
/// 実測(E2EX-iOS の長押しメニュー・xcuitest): 一覧 (15,82 250x874)・台の縁の項目 11 は hittable で点 (41,516.5)・台の外の 12 は false
final class ClippedByUndrawnAreaTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func element(_ ref: Int, _ type: String, _ label: String?, _ frame: FTRect, depth: Int,
                         scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth, scrollable: scrollable)
    }

    private func menuTree(listHeight: Double = 874) -> [ElementInfo] {
        [element(1, "collectionView", nil, FTRect(x: 15, y: 82, width: 250, height: listHeight), depth: 0, scrollable: true),
         element(2, "button", "項目 1", FTRect(x: 15, y: 92, width: 250, height: 42), depth: 1),
         element(3, "button", "項目 11", FTRect(x: 15, y: 512, width: 250, height: 42), depth: 1)]
    }

    func testListRunningPastTheScreenOpensTheGate() {
        let tree = menuTree()
        XCTAssertEqual(TapTargetGeometry.screenOverrunningContainer(of: tree[2], in: tree, screen: screen)?.ref, 1)
    }

    func testListInsideTheScreenKeepsTheGateClosed() {
        let tree = menuTree(listHeight: 447)
        XCTAssertNil(TapTargetGeometry.screenOverrunningContainer(of: tree[2], in: tree, screen: screen))
        // 縁ちょうど(丸めの 1pt 以内)も閉じる
        let edge = menuTree(listHeight: 792.5)
        XCTAssertNil(TapTargetGeometry.screenOverrunningContainer(of: edge[2], in: edge, screen: screen))
    }

    func testCentreOffTheScreenOrNoListKeepsTheGateClosed() {
        let tree = menuTree()
        let below = element(4, "button", "項目 30", FTRect(x: 15, y: 880, width: 250, height: 42), depth: 1)
        XCTAssertNil(TapTargetGeometry.screenOverrunningContainer(of: below, in: tree + [below], screen: screen))
        let loose = element(9, "button", "単独", FTRect(x: 0, y: 400, width: 100, height: 40), depth: 0)
        XCTAssertNil(TapTargetGeometry.screenOverrunningContainer(of: loose, in: [loose], screen: screen))
    }

    func testHitPointAwayFromCentreOnlyWhenInsideTheTargetAndShifted() {
        let target = menuTree()[2]   // 中心 (140, 533)
        XCTAssertEqual(TapTargetGeometry.hitPointAwayFromCentre(
            HitTestDetail(answer: .hittable(true), pointX: 41, pointY: 516.5), target: target, in: menuTree()).map { [$0.x, $0.y] }, [41, 516.5])
        XCTAssertNil(TapTargetGeometry.hitPointAwayFromCentre(
            HitTestDetail(answer: .hittable(true), pointX: 140.5, pointY: 533), target: target, in: menuTree()), "中心と同じ点")
        XCTAssertNil(TapTargetGeometry.hitPointAwayFromCentre(
            HitTestDetail(answer: .hittable(true), pointX: 41, pointY: 600), target: target, in: menuTree()), "対象の枠の外の点")
        XCTAssertNil(TapTargetGeometry.hitPointAwayFromCentre(
            HitTestDetail(answer: .unavailable, pointX: 41, pointY: 516.5), target: target, in: menuTree()), "押せると答えていない")
    }

    /// XCTest の点が対象の中の別の押せる要素(文中のリンク)の上なら使わない(中心を押す)。実測: E2EY-iOS の `#row_with_link`
    /// (行 (16,257 370x44)・リンク「こちら」(136,268 47x20))で XCTest の点がリンクに来て `link=inner` になった
    func testHitPointOnAnOperableChildIsNotUsed() {
        let row = element(10, "staticText", "お知らせ: 詳細はこちら", FTRect(x: 16, y: 257, width: 370, height: 44), depth: 1)
        let link = element(11, "link", "こちら", FTRect(x: 136, y: 268, width: 47, height: 20), depth: 2)
        let label = element(12, "staticText", "お知らせ", FTRect(x: 20, y: 268, width: 100, height: 20), depth: 2)
        let tree = [row, link, label]
        XCTAssertNil(TapTargetGeometry.hitPointAwayFromCentre(
            HitTestDetail(answer: .hittable(true), pointX: 150, pointY: 278), target: row, in: tree), "リンクの上の点を使った")
        // 押せない子(ラベル)の上の点は使う
        XCTAssertEqual(TapTargetGeometry.hitPointAwayFromCentre(
            HitTestDetail(answer: .hittable(true), pointX: 40, pointY: 278), target: row, in: tree).map { [$0.x, $0.y] }, [40, 278])
    }

    private func run(_ tree: [ElementInfo], answer: HitTestAnswer, point: (x: Double, y: Double)?,
                     omitsSystemUI: Bool = false) async -> (FakeQueryDriver, StepOutcome) {
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer)
        driver.hitPoint = point
        let outcome = await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: omitsSystemUI, isAndroid: false,
                                         tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "項目 11")))
        return (driver, outcome)
    }

    func testNotHittableRefusesWithoutTouching() async {
        let (driver, outcome) = await run(menuTree(), answer: .hittable(false), point: nil)
        XCTAssertTrue(driver.taps.isEmpty, "撃った: \(driver.taps)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("no part of it can be touched"), message)
        XCTAssertEqual(driver.queries.first?.label, "項目 11")
    }

    func testHittableAtAShiftedPointTouchesThatPoint() async {
        let (driver, outcome) = await run(menuTree(), answer: .hittable(true), point: (41, 516.5))
        XCTAssertEqual(driver.taps, ["xy:41.0,516.5"])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue((outcome.driverFallback ?? "").contains("XCUITest reports as touchable"), outcome.driverFallback ?? "")
    }

    func testHittableAtTheCentreTouchesAsBefore() async {
        let (driver, _) = await run(menuTree(), answer: .hittable(true), point: (140, 533))
        XCTAssertEqual(driver.taps, ["ref:3"], "中心(ref)で撃つこと")
    }

    func testListInsideTheScreenNeverAsks() async {
        let (driver, _) = await run(menuTree(listHeight: 447), answer: .hittable(false), point: nil)
        XCTAssertTrue(driver.queries.isEmpty, "門が閉じているのに照会した")
        XCTAssertFalse(driver.taps.isEmpty)
    }

    /// inapp-boost で XCUITest の木に撃つ回: 覆いの候補があれば false でも断らず後段の門(in-app の当たり判定で確かめる)へ任せ、
    /// 候補が無ければ断る(後段の門は聞かずに中心を撃つ = 切り取られた項目が効かないまま ✅)。点はどちらでも使う
    func testFallbackTreeInInAppBoostDefersOnlyWhenTheLaterGateWillCheck() async {
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "項目 11"))
        func plan(_ tree: [ElementInfo], _ answer: HitTestAnswer, point: (x: Double, y: Double)? = nil) async -> StepExecutor.CoveredTouchPlan? {
            let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer)
            driver.hitPoint = point
            let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
            executor.actsOnFallbackTreeThisStep = true
            return await executor.clippedByUndrawnAreaPlan(
                tree[2], in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0), step: step)
        }
        guard case .refuse? = await plan(menuTree(), .hittable(false)) else { return XCTFail("候補が無いのに断らなかった") }
        // 別のスクロール容器の押せる行が中心に重なる = 後段の門が聞く形
        let covered = menuTree() + [
            element(4, "scrollView", nil, FTRect(x: 0, y: 500, width: 402, height: 100), depth: 0, scrollable: true),
            element(5, "button", "覆い", FTRect(x: 0, y: 520, width: 402, height: 30), depth: 1)]
        let deferred = await plan(covered, .hittable(false))
        XCTAssertNil(deferred.map { "\($0)" }, "後段の門が確かめる形で断った")
        guard case .part(let rect, _)? = await plan(menuTree(), .hittable(true), point: (41, 516.5)) else {
            return XCTFail("点を使わなかった")
        }
        XCTAssertEqual([rect.centerX, rect.centerY], [41, 516.5])
    }

    /// 案内は書いた手で分ける: scroll: を書いていない tap には scroll: を足せと、書いた手・scroll: を受けない手には先に送れと言う
    func testRefusalRemedyFollowsTheWrittenStep() {
        let plain = StepExecutor.clippedOffTreeRefusal(FlowStep(action: "tap", locator: FlowLocator(label: "項目 14")), verb: "touch")
        XCTAssertTrue(plain.contains("add scroll:"), plain)
        XCTAssertTrue(plain.contains("may be cut off"), plain)
        let written = StepExecutor.clippedOffTreeRefusal(
            FlowStep(action: "tap", locator: FlowLocator(label: "項目 14"), direction: "down"), verb: "touch")
        XCTAssertFalse(written.contains("add scroll:"), written)
        XCTAssertFalse(written.contains("other way"), written)
        XCTAssertTrue(written.contains("scrollDown()"), written)
    }

    /// 欄の中心が切り取られ XCUITest の点が中心から外れた形・押せない形: 欄は中心で操作するので type も clearInput も撃たずに断る
    /// (実行の経路で確かめる = iOS の type / clearInput の焦点のタップの前の門が効くこと)
    func testFieldWhoseCentreIsCutOffIsNeitherTypedNorCleared() async {
        let tree = [element(1, "collectionView", nil, FTRect(x: 15, y: 82, width: 250, height: 874), depth: 0, scrollable: true),
                    element(2, "textField", "メモ", FTRect(x: 15, y: 512, width: 250, height: 42), depth: 1)]
        for (answer, point) in [(HitTestAnswer.hittable(true), (41.0, 516.5) as (Double, Double)?), (.hittable(false), nil)] {
            for step in [FlowStep(action: "type", locator: FlowLocator(label: "メモ"), text: "x"),
                         FlowStep(action: "clearInput", locator: FlowLocator(label: "メモ"))] {
                let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer)
                driver.hitPoint = point
                let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
                XCTAssertTrue(driver.taps.isEmpty, "\(step.action) \(answer): 撃った \(driver.taps)")
                guard case .failed(let message) = outcome.status else { XCTFail("\(step.action) \(answer): \(outcome.status)"); continue }
                XCTAssertTrue(message.contains("XCUITest reports"), message)
            }
        }
    }

    /// キーボードが出ているとき: 中心がキーボードの下の欄の false は断らない(キーボードに覆われた false = 後の段が出してから打つ)が、
    /// キーボードより上の欄の false と、中心から外れた点は断る(両方向)
    func testKeyboardExemptsOnlyAFalseAnswerForAFieldUnderIt() async {
        let keyboard = FTRect(x: 0, y: 538, width: 402, height: 336)
        func refusal(fieldY: Double, _ answer: HitTestAnswer, point: (x: Double, y: Double)? = nil) async -> String? {
            let tree = [element(1, "collectionView", nil, FTRect(x: 15, y: 82, width: 250, height: 874), depth: 0, scrollable: true),
                        element(2, "textField", "メモ", FTRect(x: 15, y: fieldY, width: 250, height: 42), depth: 1)]
            let driver = FakeQueryDriver(elements: tree, screen: screen, answer: answer)
            driver.hitPoint = point
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0,
                                            keyboardShown: true, keyboardFrame: keyboard)
            return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).clippedFieldRefusal(
                tree[1], in: snapshot, step: FlowStep(action: "type", locator: FlowLocator(label: "メモ"), text: "x"), verb: "type")
        }
        let underFalse = await refusal(fieldY: 600, .hittable(false))
        XCTAssertNil(underFalse, "キーボードの下の欄の false を断った")
        let aboveFalse = await refusal(fieldY: 400, .hittable(false))
        XCTAssertTrue(aboveFalse?.hasPrefix("did not type") == true, aboveFalse ?? "nil")
        XCTAssertTrue(aboveFalse?.contains("nothing was typed") == true, aboveFalse ?? "nil")
        let underShifted = await refusal(fieldY: 600, .hittable(true), point: (41, 605))
        XCTAssertTrue(underShifted?.contains("operated through its centre") == true, underShifted ?? "nil")
    }

    /// inapp-boost で XCUITest の木に撃つ回でも、欄は覆いの候補があっても後段へ任せずに断る(type は後段の門を通らない)
    func testFieldIsRefusedOnTheFallbackTreeEvenWithCoverCandidates() async {
        let tree = [element(1, "collectionView", nil, FTRect(x: 15, y: 82, width: 250, height: 874), depth: 0, scrollable: true),
                    element(2, "textField", "メモ", FTRect(x: 15, y: 512, width: 250, height: 42), depth: 1),
                    element(4, "scrollView", nil, FTRect(x: 0, y: 500, width: 402, height: 100), depth: 0, scrollable: true),
                    element(5, "button", "覆い", FTRect(x: 0, y: 520, width: 402, height: 30), depth: 1)]
        let driver = FakeQueryDriver(elements: tree, screen: screen, answer: .hittable(false))
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
        executor.actsOnFallbackTreeThisStep = true
        let refusal = await executor.clippedFieldRefusal(
            tree[1], in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0),
            step: FlowStep(action: "type", locator: FlowLocator(label: "メモ"), text: "x"), verb: "type")
        XCTAssertNotNil(refusal, "覆いの候補があるからと欄を通した")
    }

    /// in-app の木(inapp-boost の主)は切り取りの範囲で枠を絞って出す = 聞かない
    func testInAppTreeNeverAsks() async {
        let (driver, _) = await run(menuTree(), answer: .hittable(false), point: nil, omitsSystemUI: true)
        XCTAssertTrue(driver.queries.isEmpty, "in-app の木で照会した")
    }
}

private final class FakeQueryDriver: AppDriver, @unchecked Sendable {
    let elements: [ElementInfo]
    let screen: FTRect
    let answer: HitTestAnswer
    let lands: TouchLandsResponse?
    /// `hitTestWithPoint` が添える XCTest の点(nil = 点なし)
    var hitPoint: (x: Double, y: Double)?
    private(set) var taps: [String] = []
    private(set) var queries: [HitTestQuery] = []
    private(set) var landsAsked: [[Int]] = []
    var delivery: TapDelivery?
    var lastTapDelivery: TapDelivery? { delivery }

    /// 最初の当たり判定の後に変わる画面(木と、次からの答え)
    var afterFirstHitTest: (elements: [ElementInfo], answer: HitTestAnswer)?
    private var switched: Bool { afterFirstHitTest != nil && !queries.isEmpty }

    init(elements: [ElementInfo], screen: FTRect, answer: HitTestAnswer, lands: TouchLandsResponse? = nil) {
        self.elements = elements
        self.screen = screen
        self.answer = answer
        self.lands = lands
    }

    func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        let now = switched ? afterFirstHitTest!.answer : answer
        queries.append(query)
        return now
    }

    func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        let now = switched ? afterFirstHitTest!.answer : answer
        queries.append(query)
        return HitTestDetail(answer: now, pointX: hitPoint?.x, pointY: hitPoint?.y)
    }

    /// 点ごとの届く先(nil = どの点でも `lands`)
    var landsAt: ((Double, Double) -> TouchLandsResponse?)?

    func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? {
        landsAsked.append(refs)
        return landsAt?(x, y) ?? lands
    }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws { taps.append("type:\(ref.map(String.init) ?? "nil")") }
    func tap(ref: Int) async throws { taps.append("ref:\(ref)") }
    func tap(x: Double, y: Double) async throws { taps.append("xy:\(x),\(y)") }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: switched ? afterFirstHitTest!.elements : elements, truncatedCount: 0)
    }
}

/// AX の当たり判定の照会(`axHitElsewhere`)の門: 主が in-app(inapp-boost)で主の木で解決した回だけ聞く・activate で押した回は疑いを捨てる
final class AXHitProbeWiringTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    /// 縮んだヘッダの裏のボタン(中心 (66,90))に、木の先に並ぶ題名の枠が重なる形。z は無い
    private func tree() -> [ElementInfo] {
        [ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                     frame: FTRect(x: 0, y: 0, width: 402, height: 874), depth: 0),
         ElementInfo(ref: 2, type: "staticText", identifier: "txt_title", label: "題名", value: nil, placeholder: nil, enabled: true,
                     frame: FTRect(x: 56, y: 80, width: 226, height: 28), depth: 1),
         ElementInfo(ref: 3, type: "button", identifier: "btn_follow", label: "フォロー", value: nil, placeholder: nil, enabled: true,
                     frame: FTRect(x: 16, y: 66, width: 101, height: 48), depth: 1),
         // 中心を含まない別の要素(Compose の最小タッチ領域で枠の外の要素を答えた形)
         ElementInfo(ref: 4, type: "button", identifier: "btn_far", label: "離れた", value: nil, placeholder: nil, enabled: true,
                     frame: FTRect(x: 120, y: 66, width: 40, height: 48), depth: 1)]
    }

    private func run(inAppPrimary: Bool, delivery: TapDelivery? = nil, framework: AppUIFramework? = nil,
                     axHit: Int? = 2) async -> (FakeQueryDriver, StepExecutor, StepOutcome) {
        let driver = FakeQueryDriver(elements: tree(), screen: screen, answer: .hittable(true),
                                     lands: TouchLandsResponse(receiver: "View", lands: [3], unresolved: [], axHit: axHit))
        driver.delivery = delivery
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inAppPrimary, isAndroid: false, tunables: RunTunables(),
                                    uiFramework: framework)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_follow")))
        return (driver, executor, outcome)
    }

    /// 測る口(OI-170 ①): 自前描画で AX の当たり判定が系統の外の要素を答え、その枠が撃つ点を含んだら注記だけ(撃つのは同じ)
    func testSelfRenderedAxHitCoveringTheCentreIsNoted() async {
        let (driver, _, outcome) = await run(inAppPrimary: true, framework: .compose)
        XCTAssertTrue(outcome.notes.contains(.axHitOtherElementAtCentre), "\(outcome.notes)")
        XCTAssertEqual(driver.taps.count, 1, "撃ち方は変えない")
        let (_, _, swiftUI) = await run(inAppPrimary: true, framework: .swiftUI)
        XCTAssertFalse(swiftUI.notes.contains(.axHitOtherElementAtCentre), "自前描画だけ")
        let (_, _, own) = await run(inAppPrimary: true, framework: .compose, axHit: 3)
        XCTAssertFalse(own.notes.contains(.axHitOtherElementAtCentre), "対象自身")
        let facts = outcome.trace.first { $0.stage == StepTraceStage.axHitAtCentre.rawValue }?.facts
        XCTAssertEqual(facts, ["action": "tap", "axHit": "#txt_title", "suspect": "none"])
        let (_, _, activated) = await run(inAppPrimary: true, delivery: .activate, framework: .compose)
        XCTAssertTrue(activated.notes.contains(.axHitOtherElementAtCentre), "届け方に関わらず残す(断るなら撃つ前)")
        let (_, _, xcuitest) = await run(inAppPrimary: false, framework: .compose)
        XCTAssertFalse(xcuitest.notes.contains(.axHitOtherElementAtCentre), "答えの無い XCUITest には聞かない")
        let (_, _, far) = await run(inAppPrimary: true, framework: .compose, axHit: 4)
        XCTAssertFalse(far.notes.contains(.axHitOtherElementAtCentre), "枠が撃つ点を含まない")
    }

    func testAskedOnlyWhenTheInAppBridgeIsPrimary() async {
        let (inApp, executor, _) = await run(inAppPrimary: true)
        // 中心の覆いの候補(3)に加え、系統の外で中心を含む要素(2)も1回の問い合わせで聞く(届いた先の判定)
        XCTAssertEqual(inApp.landsAsked, [[3, 2]])
        XCTAssertEqual(executor.lastInteraction?.axHitSuspect, "#txt_title")
        let (xcuitest, _, _) = await run(inAppPrimary: false)
        XCTAssertTrue(xcuitest.landsAsked.isEmpty, "答えの無い XCUITest へ聞いた: \(xcuitest.landsAsked)")
    }

    func testActivatePressDropsTheSuspect() async {
        let (_, executor, _) = await run(inAppPrimary: true, delivery: .activate)
        XCTAssertNil(executor.lastInteraction?.axHitSuspect, "activate は座標を撃たない = 名指さない")
    }
}

/// 利用者が切った OCR の段(`ocrTextVisibilityCheck: false`)を、撃つ前の覆いの読みは試みない: 候補を作る前に返し、足跡も残さない
final class CoverDrawnOverOcrOffTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func element(_ ref: Int, _ label: String, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: 1)
    }

    private func traceStages(mode: RegionTextGateMode) async -> [String] {
        let driver = FakeQueryDriver(elements: [], screen: screen, answer: .unavailable)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        executor.occlusionOCRMode = mode
        let target = element(1, "本文", FTRect(x: 0, y: 400, width: 200, height: 60))
        let cover = element(2, "覆い", FTRect(x: 50, y: 380, width: 200, height: 60))
        var phase = StepExecutor.PhaseAccumulator()
        _ = await executor.coverDrawnOver(target, ownText: "本文", elements: [target, cover], screen: screen,
                                          keyboardShown: false, phase: &phase)
        return executor.traceThisStep.finished().map(\.stage)
    }

    func testOffLeavesNoTraceAndOnDoes() async {
        let off = await traceStages(mode: .off)
        XCTAssertFalse(off.contains("cover-drawn-check"), "切った段を試みたように見せない: \(off)")
        let on = await traceStages(mode: .on)
        XCTAssertTrue(on.contains("cover-drawn-check"), "陽性対照(OCR を切っていなければ答えを出さなかった理由が残る): \(on)")
    }
}


/// 覆われていない部分を押す経路(`.visiblePart`)も、撃つ点の本物の当たり判定で「対象に届かず木の別の要素に届く」と言い切れたら撃たずに断る
/// (半分に開いたシートの下に丸ごと入った行。覆いに数えられる押せる子だけでは足りない)
final class VisiblePartTouchLandsRefusalTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 874, height: 402)

    private func tree() -> [ElementInfo] {
        var target = ElementInfo(ref: 1, type: "button", identifier: "row_main_15", label: "本文 15", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 8, y: 309, width: 858, height: 48), depth: 1)
        // シートは押せない型: 押せる型だと対象を包む手前の要素として覆いに数えられ(`coveredTouch`)、幾何だけで tooThin に断られて当たり判定まで来ない
        var sheet = ElementInfo(ref: 2, type: "other", identifier: nil, label: "Bottom Sheet", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 261, width: 874, height: 288), depth: 1)
        var queue = ElementInfo(ref: 3, type: "button", identifier: "queue_row_00", label: "キュー 00", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 8, y: 327, width: 858, height: 48), depth: 2)
        target.z = 10; sheet.z = 20; queue.z = 21
        return [target, sheet, queue]
    }

    private func run(lands: TouchLandsResponse?, inApp: Bool = true) async -> (FakeQueryDriver, StepOutcome) {
        let driver = FakeQueryDriver(elements: tree(), screen: screen, answer: .unavailable, lands: lands)
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inApp, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_main_15"), timeout: 0))
        return (driver, outcome)
    }

    func testRefusesWhenThePartLandsOnTheSheetInstead() async {
        let (driver, outcome) = await run(lands: TouchLandsResponse(receiver: "View", lands: [2], unresolved: [], axHit: nil))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("lands on") && message.contains("Bottom Sheet") && message.contains("nothing was touched"), message)
        XCTAssertTrue(driver.taps.isEmpty, "断ったのに撃った: \(driver.taps)")
    }

    func testFiresWhenTheTouchReachesTheTargetOrNoAnswer() async {
        let (reaching, a) = await run(lands: TouchLandsResponse(receiver: "View", lands: [1, 2], unresolved: [], axHit: nil))
        guard case .passed = a.status else { return XCTFail("対象にも届く(自前描画)は撃つ: \(a.status)") }
        XCTAssertFalse(reaching.taps.isEmpty)
        let (_, b) = await run(lands: nil)
        guard case .passed = b.status else { return XCTFail("答えが無ければ撃つ: \(b.status)") }
        let (xcuitest, c) = await run(lands: TouchLandsResponse(receiver: "View", lands: [2], unresolved: [], axHit: nil), inApp: false)
        guard case .passed = c.status else { return XCTFail("in-app が主でなければ聞かない: \(c.status)") }
        XCTAssertTrue(xcuitest.landsAsked.isEmpty)
    }
}
