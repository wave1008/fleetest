// 「木が画面を代表していない」判定の共有。
//
// 2つを守る:
//   1. **MCP と DSL が同じ答えを出す** —— 判定は `TreeCoverage` の1本で、MCP の
//      webViewGapNote / missingPageContentNote はその文言。実アプリの固定コーパスで
//      発火する画面の集合を**等号で**固定する(片方だけ動いたら落ちる)。例外は `collapsedTree` の
//      上端のバーから始まり下端だけ空いた短い画面: MCP は弱い文言で言い、DSL は注記しない。
//   2. **DSL の否定アサーションが黙らない** —— 空の木・部分的な木では notExist が必ず通るので、
//      緑であることは証拠にならない。注記が付くことを直接見る。
//
// 誤検知0の確認もここで兼ねる: 自前 SUT(`sut-`/`sutec-`)とネイティブ画面は1枚も発火しない。

import XCTest
@testable import FTCore
import FTTestSupport

final class TreeCoverageTests: XCTestCase {

    // MARK: - 固定コーパス

    private func corpus() throws -> [(name: String, snapshot: SnapshotResponse)] {
        try RealAppSnapshotCorpus.all()
    }

    /// **等号で固定する**(部分集合ではない)。増えたら1件ずつ見て真陽性だと確かめてから直すこと ——
    /// 黙って足すとこの砦は現状追認装置になる。値は `NoteCoverageTests` の
    /// webViewGapNote の baseline と一致していなければならない(同じ判定の別の呼び手)
    private let expectedGapFixtures: Set<String> = [
        "and-browser_weather", "and-browser_weather_weekly", "and-browser_weektable",
        // 2026-08-15 に足した J1順位表(gridWithoutHeaderNote の誤検知修正の witness 対)。
        // iOS 側だけが season セレクタ(「2026/27」)を a11y から落としており、**初めて iOS 単独**
        // (Android 対になし)で発火した真陽性
        "ios-browser_j1_standings",
    ]

    /// 同上。`NoteCoverageTests` の missingPageContentNote の baseline と一致
    private let expectedMissingContentFixtures: Set<String> = ["and-browser_jma_notree"]

    /// **モーダルが木を置き換えた形**(ネイティブも含む)。2026-09-04 に中身を検分した:
    /// `and-dialog_confirm` は「強制停止しますか?」の6要素だけ(背後の設定画面が無い)、
    /// `and-overflow` は地図のメニュー項目だけ。**どちらも真陽性**。
    ///
    /// **`and-browser_jma_notree` はここに含まない**(2026-09-07 に端の空白率へ判定を変えて
    /// 外れた): 要素19件が全部ブラウザ自身の chrome で、木の中身は端から端まで埋まっている
    /// (lead 0.026 / trail 0.000)。素の未代表率(内側込み・0.886)で疑っていたのは
    /// 「ページ本体がまるごと a11y に無い」という別の事実で、そちらは
    /// `missingPageContent` が引き続き真陽性として拾う(`expectedMissingContentFixtures`)。
    /// `underreports` の発火集合はこの入れ替わりで変わらない
    private let expectedCollapsedFixtures: Set<String> = [
        "and-overflow", "and-dialog_confirm",
    ]

    func testGapFiresOnExactlyTheKnownBrowserScreens() throws {
        let fired = Set(try corpus().filter { TreeCoverage.gap(in: $0.snapshot) != nil }.map(\.name))
        XCTAssertEqual(fired, expectedGapFixtures,
                       "webView の空白帯(TreeCoverage.gap)の発火集合が固定コーパスの期待と違う。余分な画面は木を1件ずつ見て、真陽性なら expectedGapFixtures と NoteCoverageTests の webViewGapNote の baseline の両方へ足し、誤検知なら TreeCoverage.gap を直す。足りない画面は判定が緩んでいるので TreeCoverage.gap を戻す(selector-snapshot.md「木が画面を代表していない」)")
    }

    func testMissingPageContentFiresOnExactlyTheKnownScreen() throws {
        let fired = Set(try corpus().filter { TreeCoverage.missingPageContent(in: $0.snapshot) }
            .map(\.name))
        XCTAssertEqual(fired, expectedMissingContentFixtures,
                       "ページ本体なしの判定(TreeCoverage.missingPageContent)の発火集合が固定コーパスの期待と違う。余分な画面は木を1件ずつ見て、真陽性なら expectedMissingContentFixtures と NoteCoverageTests の missingPageContentNote の baseline の両方へ足し、誤検知なら判定を直す。足りない画面は判定が緩んでいる(selector-snapshot.md「木が画面を代表していない」)")
    }

    /// **誤検知0**: 自前 SUT とネイティブ画面は1枚も疑われない。ここが破れると
    /// DSL の全シナリオに `treeUnderreported` が付き、注記が意味を失う。
    /// **接頭辞はブラウザなら何でもよい**(2026-08-15 に `ios-browser_j1_standings` が加わり、
    /// `and-browser` 限定では真陽性まで弾いてしまうようになった)——見ているのは「ネイティブ画面が
    /// 疑われないこと」であって「Android の Chrome だけが疑われること」ではない
    func testOnlyTheKnownScreensAreSuspected() throws {
        let suspected = Set(try corpus()
            .filter { TreeCoverage.underreports($0.snapshot) }
            .map(\.name))
        XCTAssertEqual(suspected,
                       expectedGapFixtures.union(expectedMissingContentFixtures)
                           .union(expectedCollapsedFixtures),
                       "疑われる画面の集合が変わった。増分を1件ずつ検分すること")
    }

    /// 発火した画面のうち「モーダルかも」と言うのはモーダルの形だけ。固定コーパスの発火はどれも真陽性なので全部モーダルの形。
    /// 下端だけが空いた全幅の短い画面(評価で5セッションが誤読した形)は弱い文言に回る
    func testModalWordingOnlyForTheModalShape() throws {
        for (name, snapshot) in try corpus() where TreeCoverage.collapsedTree(in: snapshot) {
            XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(snapshot), name)
        }
        func el(_ ref: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: "e\(ref)", label: "e\(ref)", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: 1)
        }
        // 実測の形(e2ey_flutter_ios の文中リンク画面): 戻る・題・行が上に寄り、最下は y=330(402x874)
        let short = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                     elements: [el(1, 4, 62, 48, 48), el(2, 56, 74, 200, 24), el(3, 16, 283, 156, 47),
                                                el(4, 16, 120, 370, 120)], truncatedCount: 0)
        XCTAssertTrue(TreeCoverage.collapsedTree(in: short), "前提: 発火はする")
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(short))
        // 左端から始まり右だけが空く形(実測の誤発火: 左 0.04・右 0.18〜0.57)。上端は詰まっている
        let rightGap = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                        elements: [el(1, 8, 0, 150, 100), el(2, 8, 100, 150, 100), el(3, 8, 200, 150, 100)],
                                        truncatedCount: 0)
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(rightGap))
        // 左に余白がある(実測の真陽性 0.13・0.29)形はモーダル
        let inset = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                     elements: [el(1, 60, 0, 300, 100), el(2, 60, 100, 300, 100), el(3, 60, 200, 300, 100)],
                                     truncatedCount: 0)
        XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(inset))
        // 幅 393pt の 320pt のアラート(左 0.093)が上寄り(上 0.2)でも、役割の申告でモーダル。同じ枠の button だけなら形では外れる
        func alertTree(_ type: String) -> SnapshotResponse {
            var box = el(1, 36.5, 170, 320, 160); box.type = type
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 393, height: 852),
                                    elements: [box, el(2, 52, 190, 288, 20), el(3, 52, 270, 288, 44)], truncatedCount: 0)
        }
        XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(alertTree("alert")))
        XCTAssertTrue(TreeCoverage.underreports(alertTree("alert")), "役割の申告だけで救われる形も DSL の注記に届く")
        // 入力つきのアラートでキーボードのキーが木に載る(xcuitest モード)形: キーは viewport の外なので収まりの判定に数えない
        var typingAlert = alertTree("alert")
        typingAlert.keyboardFrame = FTRect(x: 0, y: 538, width: 393, height: 314)
        typingAlert.elements += [el(10, 0, 600, 40, 50), el(11, 353, 800, 40, 50)]
        XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(typingAlert))
        // 形でモーダルと言えなくても、上端(セーフエリア 54pt)に届かない木は数える(左上に寄るメニュー)。届いていれば数えない
        var menuLike = alertTree("other"); menuLike.safeAreaTop = .measured(54)
        XCTAssertTrue(TreeCoverage.underreports(menuLike))
        var reaching = menuLike; reaching.elements.append(el(4, 0, 62, 393, 54))
        reaching.elements.append(el(5, 0, 62, 44, 44))
        XCTAssertTrue(TreeCoverage.collapsedTree(in: reaching), "前提: 端の空白では発火する形")
        XCTAssertFalse(TreeCoverage.underreports(reaching))
        // セーフエリアより上で終わる帯(ステータスバーの下地)は届いたと数えない
        var strip = menuLike; strip.elements.append(el(6, 0, 0, 393, 54))
        XCTAssertTrue(TreeCoverage.underreports(strip))
        // 画面の外(横)の要素は届いたと数えない
        var offscreen = menuLike; offscreen.elements.append(el(7, -402, 62, 393, 54))
        XCTAssertTrue(TreeCoverage.underreports(offscreen))
        // 描かれた alert が木の全部を収めないなら(閉じた後の残り)役割ではモーダルと言わない
        var stale = reaching; stale.elements[0].type = "sheet"
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(stale))
        // 上端が測れていない木は数える側
        var unmeasured = reaching; unmeasured.safeAreaTop = .unknown
        XCTAssertTrue(TreeCoverage.underreports(unmeasured))
        // 閉じた後に残った枠0の alert は数えない
        var leftover = alertTree("other")
        leftover.elements.append(ElementInfo(ref: 9, type: "alert", identifier: nil, label: "old", value: nil, placeholder: nil,
                                             enabled: true, frame: FTRect(x: 0, y: 0, width: 0, height: 0), depth: 1))
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(leftover))
        XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(alertTree("sheet")))
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(alertTree("other")))
        // 上に はみ出た要素は切って数える: y=-10 の行が上端を覆っていれば上端の空きではない
        let scrolled = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                        elements: [el(1, 8, -10, 380, 100), el(2, 8, 400, 380, 60), el(3, 8, 460, 380, 60)],
                                        truncatedCount: 0)
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(scrolled))
        // viewport(キーボードの上)に1つも無い木は全部が空き = モーダルの形(端の空白率 1 と同じ読み)
        var typing = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                      elements: [el(1, 8, 600, 380, 60), el(2, 8, 660, 380, 60), el(3, 8, 720, 380, 60)],
                                      truncatedCount: 0)
        typing.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(typing))
        // viewport の下の要素は上端に数えない: 上端の行(y=20)と、キーボードの下の行(y=600)の組は上端が詰まっている
        var typingTop = typing
        typingTop.elements = [el(1, 8, 20, 380, 60), el(2, 8, 600, 380, 60), el(3, 8, 660, 380, 60)]
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(typingTop))
        // 枠0の残り・画面の外のセルで左の余白を潰さない
        var centred = inset
        centred.elements += [ElementInfo(ref: 8, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 0, y: 0, width: 0, height: 0), depth: 1),
                             el(9, -300, 100, 200, 100)]
        XCTAssertTrue(TreeCoverage.collapsedTreeLooksLikeModal(centred))
        // 左に一部はみ出したセル(中心は画面の外)は余白を潰す側に数える = 左端から始まる短い画面はモーダルと読まない
        let shelf = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                     elements: [el(1, -150, 0, 200, 100), el(2, 60, 0, 300, 100), el(3, 60, 100, 300, 100)],
                                     truncatedCount: 0)
        XCTAssertFalse(TreeCoverage.collapsedTreeLooksLikeModal(shelf))
    }

    /// **DSL の注記は短い画面に付けない・本物のモーダルとメニューには付ける**(E2EX・E2EY の SUT で撮った木)。
    /// 短い画面は `collapsedTree` が真のまま(MCP は弱い文言で言う)で、`underreports` だけ外れる。
    /// Flutter の iOS のメニュー(左上に寄る・窓の申告も無い)は形ではモーダルと言えず、上端に届かないことで残る
    func testUnderreportsSkipsShortScreensButKeepsModals() throws {
        func tree(_ name: String) throws -> SnapshotResponse { try TreeCoverageTrees.load(name) }
        for name in ["ios-alert", "ios-action-sheet", "ios-flutter-dialog", "ios-flutter-menu", "and-cmp-dropdown-menu"] {
            let modal = try tree(name)
            XCTAssertTrue(TreeCoverage.collapsedTree(in: modal), name)
            XCTAssertTrue(TreeCoverage.underreports(modal), "本物のモーダルの裏の notExist は注記する: \(name)")
        }
        for name in ["ios-rn-short-after-menu", "and-cmp-short-menu", "ios-rn-editor"] {
            let short = try tree(name)
            XCTAssertTrue(TreeCoverage.collapsedTree(in: short), "前提: 端の空白では発火する形: \(name)")
            XCTAssertFalse(TreeCoverage.underreports(short), "モーダルを閉じた後の短い画面: \(name)")
        }
    }

    /// 既定値はリテラルで固定する(根拠は `TreeCoverage.safeAreaTopReachFraction` の doc)
    func testSafeAreaTopReachFractionIsPinned() {
        XCTAssertEqual(TreeCoverage.safeAreaTopReachFraction, 0.05)
    }

    /// **モーダル形の発火集合を等号で固定する**(ネイティブを含む)
    func testCollapsedTreeFiresOnExactlyTheKnownScreens() throws {
        let fired = Set(try corpus().filter { TreeCoverage.collapsedTree(in: $0.snapshot) }.map(\.name))
        XCTAssertEqual(fired, expectedCollapsedFixtures,
                       "モーダル形(TreeCoverage.collapsedTree)の発火集合が固定コーパスの期待と違う。余分な画面は木を1件ずつ見て、真陽性なら expectedCollapsedFixtures へ足し、誤検知(疎いだけの健全なネイティブ画面等)なら TreeCoverage.collapsedTree を直す。足りない画面は判定が緩んでいる(selector-snapshot.md「木が画面を代表していない」)")
    }

    /// **健全な疎いネイティブ画面は疑われない**(2026-09-07 の witness)。`sut-e2e_noid` は
    /// 下部タブバーがあり内容が上半分で終わるだけの画面(素の未代表率 0.3806 ≥ 0.35 で
    /// 誤検知していた)。端の空白は lead 0.089 / trail 0.039 でどちらも閾値未満 ——
    /// `collapsedTree` と `underreports` の両方を分けて見る: 前者だけ見て緑でも、
    /// もし判定の担当が `missingPageContent` 側へ静かに移っていたら `underreports` は
    /// 気付かないまま真になり得る
    func testAScreenWithContentEndingHalfwayIsNotSuspected() throws {
        let sut = try XCTUnwrap(try corpus().first { $0.name == "sut-e2e_noid" }?.snapshot)
        XCTAssertGreaterThanOrEqual(TreeCoverage.unrepresentedScreenFraction(sut),
                                    TreeCoverage.collapsedTreeFractionThreshold,
                                    "前提: 内側込みの素の未代表率では閾値を超える画面であること")
        XCTAssertFalse(TreeCoverage.collapsedTree(in: sut))
        XCTAssertFalse(TreeCoverage.underreports(sut))
    }

    /// **`and-browser_jma_notree` は `collapsedTree` からは外れるが `missingPageContent` が
    /// 拾う**(2026-09-07)。木の中身(ブラウザ chrome 19件)は端から端まで埋まっているので
    /// `collapsedTree` は黙るのが正しいが、ページ本体が1つも公開されていない事実は消えていない
    /// ので `underreports` は真のまま —— この2つを分けて書かないと、検知の担当が
    /// `collapsedTree` から `missingPageContent` へ入れ替わったことに気付けない
    func testTheBrowserChromeOnlyScreenMovesToMissingPageContentNotCollapsedTree() throws {
        let jma = try XCTUnwrap(try corpus().first { $0.name == "and-browser_jma_notree" }?.snapshot)
        XCTAssertFalse(TreeCoverage.collapsedTree(in: jma))
        XCTAssertTrue(TreeCoverage.missingPageContent(in: jma))
        XCTAssertTrue(TreeCoverage.underreports(jma))
    }

    /// **陰性対照(閾値の要)**: ソフトキーボードで空いた帯を「木が落ちている」と読まない。
    /// `and-form_keyboard` はキーボードを除かずに測ると端の空白率 0.364 で閾値 0.35 を
    /// 超えるが、空き帯の正体はキーボードなので、除けば 0.041 で圏外に落ちる。
    /// ここが破れると入力中の画面が全部疑われる
    func testAKeyboardBandIsNotCountedAsAMissingTree() throws {
        let form = try XCTUnwrap(try corpus().first { $0.name == "and-form_keyboard" }?.snapshot)
        XCTAssertGreaterThan(TreeCoverage.unrepresentedScreenFraction(form), 0.35,
                             "前提: 素で測ると閾値を超える画面であること")
        XCTAssertLessThan(TreeCoverage.unrepresentedFractionExcludingKeyboard(form), 0.35)
        // **判定が使う量を直接縛る**(collapsedTree は端の空白で判定する)。
        // キーボードを除かないとこの値は 0.364 で閾値を超える
        XCTAssertLessThan(TreeCoverage.edgeUnrepresentedFractionExcludingKeyboard(form), 0.35)
        XCTAssertFalse(TreeCoverage.collapsedTree(in: form))
        XCTAssertFalse(TreeCoverage.underreports(form))
    }

    /// 3つの原因の**和**であること(どれか1つだけ配線した変異を殺す)
    func testUnderreportsIsTheUnionOfAllCauses() throws {
        let fired = Set(try corpus().filter { TreeCoverage.underreports($0.snapshot) }.map(\.name))
        XCTAssertEqual(fired, expectedGapFixtures.union(expectedMissingContentFixtures)
            .union(expectedCollapsedFixtures))
    }

    // MARK: - 閾値(合成木で境界を撃つ)

    private let screen = FTRect(x: 0, y: 0, width: 1000, height: 1000)

    /// 容器いっぱいの webView と、`bandHeight` の空白を挟んで上下に葉を置いた木。
    /// 帯は上端にも下端にも接しない(接する帯は数えない仕様)
    private func treeWithBand(height bandHeight: Double) -> SnapshotResponse {
        let gapTop = 200.0
        let leaves: [ElementInfo] = [
            ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "top", value: nil,
                        placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 0, width: 1000, height: gapTop), depth: 2),
            ElementInfo(ref: 3, type: "staticText", identifier: nil, label: "bottom", value: nil,
                        placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: gapTop + bandHeight, width: 1000,
                                      height: 1000 - gapTop - bandHeight), depth: 2),
        ]
        let container = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 1000, height: 1000), depth: 1,
                                   scrollable: true)
        return SnapshotResponse(sessionBundleID: nil, screen: screen,
                                elements: [container] + leaves, truncatedCount: 0)
    }

    /// **viewport に収まりきるページでは空白帯を証拠にしない**(2026-08-15 の監査ラウンドの witness:
    /// Chrome の `DNS_PROBE_FINISHED_NXDOMAIN` エラーページが容器の 75% を「落ちたかもしれない」と
    /// 警告していたが、スクリーンショットでは本当に白紙だった)。
    ///
    /// **両方向に掛ける** —— 証拠を消す変異(常に黙る)と、証拠を無視する変異(常に鳴る)の
    /// どちらも殺せるように、同じ帯で「鳴らない木」と「鳴る木」を並べる。
    /// 証拠の形は OS で違うので**2つとも**確かめる(Android=スクロール容器 / iOS=画面外ノード)
    func testABandInAPageThatFitsTheViewportIsNotEvidence() {
        let fitting = withoutBeyondViewportEvidence(treeWithBand(height: 400))
        XCTAssertNil(TreeCoverage.gap(in: fitting),
                     "収まりきるページの空白帯は「木が落とした」証拠にならない"
                     + "(白紙のページと幾何では区別できない)")
        XCTAssertNotNil(TreeCoverage.gap(in: treeWithBand(height: 400)),
                        "前提: 同じ帯はスクロール容器の申告があれば発火すること")
        let offscreenOnly = SnapshotResponse(
            sessionBundleID: nil, screen: screen, elements: fitting.elements, truncatedCount: 0,
            offscreen: [ElementInfo(ref: 99, type: "staticText", identifier: nil, label: "below",
                                    value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 0, y: 3000, width: 1000, height: 40),
                                    depth: 2)])
        XCTAssertNotNil(TreeCoverage.gap(in: offscreenOnly),
                        "画面外ノードの報告だけでもページは viewport の外へ続いている"
                        + "(iOS の webView は scrollable を申告しない)")
    }

    /// `scrollable` の申告だけを落とした同じ木(他は1バイトも変えない)
    private func withoutBeyondViewportEvidence(_ tree: SnapshotResponse) -> SnapshotResponse {
        let elements = tree.elements.map { element -> ElementInfo in
            guard element.type == "webView" else { return element }
            return ElementInfo(ref: element.ref, type: element.type,
                               identifier: element.identifier, label: element.label,
                               value: element.value, placeholder: element.placeholder,
                               enabled: element.enabled, frame: element.frame,
                               depth: element.depth, scrollable: nil)
        }
        return SnapshotResponse(sessionBundleID: nil, screen: tree.screen, elements: elements,
                                truncatedCount: 0)
    }

    /// 容器比 8% を下回る帯では騒がない。**容器 = 画面いっぱい**の木なので、ここで効いているのは
    /// 容器比のほう(画面比を単独で確かめるのは下の test)
    func testASmallBandRelativeToItsContainerIsIgnored() {
        XCTAssertNotNil(TreeCoverage.gap(in: treeWithBand(height: 120)),
                        "容器比 12% / 画面比 12% の帯は発火するはず")
        XCTAssertNil(TreeCoverage.gap(in: treeWithBand(height: 40)),
                     "容器比 4% の帯で騒いではいけない")
    }

    /// **画面比の下限が単独で効くこと**。容器が画面の一部しか占めない木でないと2つの閾値は
    /// 区別できない —— 容器 = 画面の木だけで確かめると、画面比を 0 にする変異が生き残る
    /// (実際に生き残った。2026-08-15 の変異チェック)。
    /// 帯は容器の 20%(容器比は通る)だが画面の 4%(画面比で落ちる)
    func testTheScreenFractionFloorAloneSilencesASmallContainer() {
        let containerTop = 100.0, containerHeight = 200.0, band = 40.0
        let container = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: containerTop, width: 1000,
                                                 height: containerHeight), depth: 1,
                                   scrollable: true)
        let top = ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "top", value: nil,
                              placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: containerTop, width: 1000, height: 80),
                              depth: 2)
        let bottom = ElementInfo(ref: 3, type: "staticText", identifier: nil, label: "bottom",
                                 value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: containerTop + 80 + band, width: 1000,
                                               height: containerHeight - 80 - band), depth: 2)
        let tree = SnapshotResponse(sessionBundleID: nil, screen: screen,
                                    elements: [container, top, bottom], truncatedCount: 0)
        XCTAssertGreaterThan(band / containerHeight, TreeCoverage.gapBandContainerFraction,
                             "前提: 容器比では通る帯であること")
        XCTAssertLessThan(band / screen.height, TreeCoverage.gapBandScreenFraction,
                          "前提: 画面比では落ちる帯であること")
        XCTAssertNil(TreeCoverage.gap(in: tree),
                     "画面の 4% の穴で騒いではいけない(小さな容器の中の小さな穴)")
    }

    /// **画面比の床は長辺で取る**(実測 2026-09-05・実機 Pixel 4a)。同じページの同じ行間
    /// (57px)が、横向きでは容器 607px・短辺 1080 に対して 9.4%/5.3% の両方が旧閾値(短辺基準)
    /// を超えて誤検知したが、行間そのものは回転で変わらない。長辺(2340)に対しては 2.4% で
    /// 沈黙するので、縦横どちらでも同じ判定になるはずが正しい
    func testGapScreenFractionFloorUsesTheLongEdgeSoRotationDoesNotFlipTheVerdict() {
        func leaf(_ ref: Int, _ label: String, y: Double, height: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil,
                        placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 1000, height: height), depth: 2)
        }
        // wv_text (493..560) と wv_link (618..) の間の行間。frame の値は実機の生値
        let leaves: [ElementInfo] = [
            leaf(2, "wv_heading", y: 359, height: 87),
            leaf(3, "wv_text", y: 493, height: 67),
            leaf(4, "wv_link", y: 618, height: 54),
            leaf(5, "wv_footer", y: 720, height: 121),
        ]
        let landscapeContainer = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                             value: nil, placeholder: nil, enabled: true,
                                             frame: FTRect(x: 136, y: 275, width: 2204, height: 607),
                                             depth: 1, scrollable: true)
        let landscape = SnapshotResponse(sessionBundleID: nil,
                                         screen: FTRect(x: 0, y: 0, width: 2340, height: 1080),
                                         elements: [landscapeContainer] + leaves, truncatedCount: 0)
        XCTAssertNil(TreeCoverage.gap(in: landscape),
                     "横向きの薄い webView 容器で、ただの行間が誤検知した")

        let portraitContainer = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                            value: nil, placeholder: nil, enabled: true,
                                            frame: FTRect(x: 0, y: 334, width: 1080, height: 1808),
                                            depth: 1, scrollable: true)
        let portrait = SnapshotResponse(sessionBundleID: nil,
                                        screen: FTRect(x: 0, y: 0, width: 1080, height: 2340),
                                        elements: [portraitContainer] + leaves, truncatedCount: 0)
        XCTAssertNil(TreeCoverage.gap(in: portrait),
                     "前提: 同じ行間は縦向きでは容器比 3.2% で元から沈黙する側であること")
    }

    /// **真陽性は長辺に倒しても生きている**(2026-08-12 の実測値そのもの: 容器 2216px に対し
    /// 302px の取りこぼし)。縦向きは長辺 = 高さなので、床を長辺に変えても効きは変わらない
    func testGapStillFiresOnTheOriginalVerticalTruePositive() {
        let containerTop = 100.0, containerHeight = 2219.0, band = 302.0
        let container = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: containerTop, width: 1080,
                                                 height: containerHeight), depth: 1,
                                   scrollable: true)
        let top = ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "top", value: nil,
                              placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: containerTop, width: 1080, height: 500), depth: 2)
        let bottom = ElementInfo(ref: 3, type: "staticText", identifier: nil, label: "bottom",
                                 value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: containerTop + 500 + band, width: 1080,
                                               height: containerHeight - 500 - band), depth: 2)
        let tree = SnapshotResponse(sessionBundleID: nil,
                                    screen: FTRect(x: 0, y: 0, width: 1080, height: 2424),
                                    elements: [container, top, bottom], truncatedCount: 0)
        XCTAssertNotNil(TreeCoverage.gap(in: tree),
                        "実測の取りこぼし(302px)が TreeCoverage.gap で発火しなくなった。縦向きでは長辺 = 高さなので、長辺基準の床を変えた変更が縦向きの効きを落としている。床を戻すか、縦向きの真陽性が残る値にする")
    }

    /// **上端に接する帯は数えない**(容器の余白はどのページにもある)。
    /// 上の葉を外すと同じ大きさの空白が上端に接する形になり、黙るのが正しい
    func testABandTouchingTheTopEdgeIsNotCounted() {
        var tree = treeWithBand(height: 300)
        tree.elements = tree.elements.filter { $0.label != "top" }
        XCTAssertNil(TreeCoverage.gap(in: tree))
    }

    /// **葉だけを数える**(容器を数えると、どんな木でも「埋まっている」に見える)。
    ///
    /// 足す容器は**容器より低く**すること: 葉の絞り込みには高さの条件
    /// (`frame.height < 容器の可視高`)もあり、容器と同じ高さの矩形はそちらで落ちるので、
    /// **scrollable/webView を無視する変異を1つも殺せない**(実際に生き残った。2026-08-15)。
    /// ここでは帯(y=200..500)をちょうど覆う 400 高の容器を2形とも置く
    func testContainersDoNotFillTheBand() {
        for (type, scrollable) in [("scrollView", true), ("webView", nil as Bool?)] {
            var tree = treeWithBand(height: 300)
            tree.elements.append(ElementInfo(ref: 9, type: type, identifier: "inner", label: nil,
                                            value: nil, placeholder: nil, enabled: true,
                                            frame: FTRect(x: 0, y: 150, width: 1000, height: 400),
                                            depth: 2, scrollable: scrollable))
            XCTAssertNotNil(TreeCoverage.gap(in: tree),
                            "\(type) が帯を埋めたことにされた(葉だけを数えていない)")
        }
    }

    // MARK: - 高さ条件はテキストを持たない要素にだけ効く(2026-08-15 レビュー修正)

    /// ヘッダ(0-100)+3000pt の本文(100-3100)+フッタ(700-1000)。本文が可視高(1000)より
    /// 高いラッパーと区別できないまま除外されると、埋まっている 100-700 が空白帯に見える
    private func treeWithTallLeaf(bodyLabel: String?, bodyValue: String?) -> SnapshotResponse {
        let container = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 1000, height: 1000), depth: 1,
                                   scrollable: true)
        let header = ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "header",
                                 value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 0, width: 1000, height: 100), depth: 2)
        let body = ElementInfo(ref: 3, type: "staticText", identifier: nil, label: bodyLabel,
                               value: bodyValue, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 100, width: 1000, height: 3000), depth: 2)
        let footer = ElementInfo(ref: 4, type: "staticText", identifier: nil, label: "footer",
                                 value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 700, width: 1000, height: 300), depth: 2)
        return SnapshotResponse(sessionBundleID: nil, screen: screen,
                                elements: [container, header, body, footer], truncatedCount: 0)
    }

    /// 確定トレースそのもの: ラベル付きの縦長本文は可視高より高くても覆いに数える(誤検知の直し)
    func testATallLabeledLeafCoversTheBandItSpans() throws {
        let tree = treeWithTallLeaf(bodyLabel: "article body text", bodyValue: nil)
        XCTAssertFalse(TreeCoverage.underreports(tree),
                       "ラベル付き本文で埋まっている帯が空白と誤報告された")
    }

    /// ラベルも値も持たない同じ形(全面ラッパー)は従来どおり覆いに数えない ——
    /// 高さ条件の役目(ラッパーの除外)が残っていること。逆方向の変異を殺す
    func testATallUnlabeledLeafStillDoesNotCoverTheBand() throws {
        let tree = treeWithTallLeaf(bodyLabel: nil, bodyValue: nil)
        XCTAssertNotNil(TreeCoverage.gap(in: tree),
                        "ラベルも値も無い全面ラッパーが覆いにされた(高さ条件が効いていない)")
    }

    /// OR のもう一方の枝: value だけ(label は nil)でも覆いになる
    func testATallLeafWithOnlyAValueCoversTheBand() throws {
        let tree = treeWithTallLeaf(bodyLabel: nil, bodyValue: "27.4")
        XCTAssertNil(TreeCoverage.gap(in: tree),
                     "value だけ持つ縦長葉が覆いにされなかった")
    }

    /// **アドレス欄が無ければ黙る**: 空白率だけで判定するとネイティブ画面まで拾う
    /// (地図の `and-overflow` は 0.564 に達するが、ブラウザではないので黙るべき)
    func testMissingPageContentRequiresAnAddressBar() {
        let blank = SnapshotResponse(
            sessionBundleID: nil, screen: screen,
            elements: [ElementInfo(ref: 1, type: "other", identifier: "top_strip", label: nil,
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 1000, height: 50), depth: 1)],
            truncatedCount: 0)
        XCTAssertGreaterThan(TreeCoverage.unrepresentedScreenFraction(blank),
                             TreeCoverage.missingPageContentFractionThreshold)
        XCTAssertFalse(TreeCoverage.missingPageContent(in: blank), "アドレス欄が無いので黙るはず")

        var browser = blank
        browser.elements.append(ElementInfo(ref: 2, type: "textField", identifier: "url_bar",
                                           label: nil, value: "https://example.com",
                                           placeholder: nil, enabled: true,
                                           frame: FTRect(x: 0, y: 0, width: 1000, height: 50),
                                           depth: 1))
        XCTAssertTrue(TreeCoverage.missingPageContent(in: browser))
    }

    /// **打ち切られた木からは結論しない**(2026-08-15 の witness: `maxElements: 6` で撮った
    /// Chrome のエラーページが「webView 容器すら無い」と断言した。既定の上限で読み直すと在る)。
    /// 材料が3つとも「要素が無いこと」なので、**上限で落とされただけの木でも同じように真になる**
    func testMissingPageContentIsNotConcludedFromATruncatedTree() {
        let elements = [
            ElementInfo(ref: 1, type: "other", identifier: "top_strip", label: nil, value: nil,
                        placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 0, width: 1000, height: 50), depth: 1),
            ElementInfo(ref: 2, type: "textField", identifier: "url_bar", label: nil,
                        value: "https://example.com", placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 0, width: 1000, height: 50), depth: 1),
        ]
        let whole = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements,
                                     truncatedCount: 0)
        XCTAssertTrue(TreeCoverage.missingPageContent(in: whole),
                      "前提: 打ち切りが無ければこの木は真陽性の形")
        let truncated = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements,
                                         truncatedCount: 1)
        XCTAssertFalse(TreeCoverage.missingPageContent(in: truncated),
                       "落とされた要素を「公開されていない」と読んではいけない"
                       + "(件数は truncationNote が別に言う)")
        XCTAssertFalse(TreeCoverage.underreports(truncated),
                       "否定アサーションの裏取りにもこの疑いを持ち込まないこと")
    }

    /// **webView が居る画面では黙る**(そちらは `gap` の担当。二重に言わない)
    func testMissingPageContentStaysSilentWhenAWebViewExists() {
        var tree = treeWithBand(height: 300)
        tree.elements.append(ElementInfo(ref: 8, type: "textField", identifier: "url_bar",
                                         label: nil, value: "https://example.com",
                                         placeholder: nil, enabled: true,
                                         frame: FTRect(x: 0, y: 0, width: 1000, height: 50),
                                         depth: 1))
        XCTAssertFalse(TreeCoverage.missingPageContent(in: tree))
    }

    // MARK: - モーダルがアドレス欄ごと木を置き換える形(2026-09-01・実機 iPhone 13)

    func testAModalThatRemovedTheAddressBarIsStillSuspected() {
        let tree = modalCollapsedBrowserTree()
        XCTAssertNil(TreeCoverage.addressBarCandidate(in: tree),
                     "前提: モーダルがアドレス欄ごと消した木であること")
        XCTAssertGreaterThan(TreeCoverage.unrepresentedScreenFraction(tree), 0.5)
        XCTAssertTrue(TreeCoverage.missingPageContent(in: tree),
                      "画面に見えているページが木から消えているのに疑われなかった")
        XCTAssertTrue(TreeCoverage.underreports(tree))
    }

    /// **ネイティブアプリのモーダルも同じ形として拾う**(2026-09-04 に広げた)。
    /// ブラウザ専用の `missingPageContent` は黙るが、`collapsedTree` が拾う ——
    /// 固定コーパスで同じ形が2枚(設定の確認ダイアログ・地図のメニュー)見つかり、
    /// どちらも背後の画面が木から消えている真陽性だった
    func testTheSameShapeInANativeAppIsAlsoSuspected() {
        let native = modalCollapsedBrowserTree(session: "com.sutec.mobile")
        XCTAssertFalse(TreeCoverage.missingPageContent(in: native),
                       "ブラウザ専用の判定は黙ること(こちらの根拠はブラウザではない)")
        XCTAssertTrue(TreeCoverage.collapsedTree(in: native))
        XCTAssertTrue(TreeCoverage.underreports(native))
    }

    /// **陰性対照②**: ブラウザでも本文が木に在れば黙る(常に真を返す変異を殺す)
    func testABrowserTreeThatPublishesItsPageIsNotSuspected() {
        var filled = modalCollapsedBrowserTree()
        filled.elements.append(ElementInfo(ref: 7, type: "staticText", identifier: nil,
                                           label: "Example Domain", value: "Example Domain",
                                           placeholder: nil, enabled: true,
                                           frame: FTRect(x: 78, y: 0, width: 187, height: 441),
                                           depth: 8))
        XCTAssertLessThan(TreeCoverage.unrepresentedScreenFraction(filled), 0.5)
        XCTAssertFalse(TreeCoverage.missingPageContent(in: filled))
    }
}

/// 与えた木をそのまま返すドライバ(DSL 配線の確認用)
private final class FixedTreeDriver: AppDriver {
    private let response: SnapshotResponse

    init(_ response: SnapshotResponse) { self.response = response }

    func snapshot() async throws -> SnapshotResponse { response }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// 否定アサーションが**通った回に**注記を運ぶこと。緑は証拠にならないので直接見る
final class TreeCoverageStepNoteTests: XCTestCase {

    /// webView の内側に大きな空白帯がある木(TreeCoverageTests の合成木と同じ形)
    private func gappyTree() -> SnapshotResponse {
        let container = ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil,
                                   value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 1000, height: 1000), depth: 1,
                                   scrollable: true)
        let top = ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "top", value: nil,
                              placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: 0, width: 1000, height: 200), depth: 2)
        let bottom = ElementInfo(ref: 3, type: "staticText", identifier: nil, label: "bottom",
                                 value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 500, width: 1000, height: 500), depth: 2)
        return SnapshotResponse(sessionBundleID: nil,
                                screen: FTRect(x: 0, y: 0, width: 1000, height: 1000),
                                elements: [container, top, bottom], truncatedCount: 0)
    }

    /// 同じ木から空白帯だけを埋めたもの(陰性対照)
    private func fullTree() -> SnapshotResponse {
        var tree = gappyTree()
        tree.elements.append(ElementInfo(ref: 4, type: "staticText", identifier: nil,
                                         label: "middle", value: nil, placeholder: nil,
                                         enabled: true,
                                         frame: FTRect(x: 0, y: 200, width: 1000, height: 300),
                                         depth: 2))
        return tree
    }

    func testAPassingAbsenceOnAnUnderreportedTreeCarriesTheNote() async {
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "submit"),
                            timeout: 0, occlusionGuard: false)
        let outcome = await StepExecutor(driver: FixedTreeDriver(gappyTree()), isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertTrue(outcome.notes.contains(.treeUnderreported),
                      "部分的な木で成立した不在が黙って通った: \(outcome.notes) / \(outcome.status)")
    }

    /// **陰性対照**: 帯が埋まっていれば付かない(常に出す変異を殺す)
    func testACompleteTreeCarriesNoNote() async {
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "submit"),
                            timeout: 0, occlusionGuard: false)
        let outcome = await StepExecutor(driver: FixedTreeDriver(fullTree()), isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertFalse(outcome.notes.contains(.treeUnderreported), "\(outcome.notes)")
    }

    /// count も不在を結論するので同じ注記が要る
    func testTheNoteAlsoReachesCount() async {
        let step = FlowStep(assert: "count", locator: FlowLocator(id: "submit"),
                            timeout: 0, expectedCount: 0)
        let outcome = await StepExecutor(driver: FixedTreeDriver(gappyTree()), isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertTrue(outcome.notes.contains(.treeUnderreported), "count: \(outcome.notes)")
    }

    /// **肯定側には載せない**(2026-08-15 のデバイス実行で確定)。隣の `noteEmptyWebView` は
    /// 4経路すべてから呼ぶので揃えたくなるが、こちらは a11y に出ない部分がある WebView なら
    /// **どの画面でも立つ**。4経路へ広げたところ、5 SUT の緑の run すべてで
    /// `exist "WebView 画面外テキスト"` に毎回付いた(真陽性だが**毎回出る注記は率を見る役に
    /// 立たない**うえ、通った `exist` に「不在の証拠にならない」と書くのは噛み合わない)
    func testAPositiveAssertDoesNotCarryTheNote() async {
        let step = FlowStep(assert: "exists", locator: FlowLocator(label: "top"),
                            timeout: 0, occlusionGuard: false)
        let outcome = await StepExecutor(driver: FixedTreeDriver(gappyTree()), isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertTrue(StepExecutor.isSuccess(outcome.status), "\(outcome.status)")
        XCTAssertFalse(outcome.notes.contains(.treeUnderreported),
                       "通った肯定形に付いた: \(outcome.notes)")
    }

    /// モーダルで消えた本文への不在も注記まで届くこと(判定は TreeCoverageTests 側)
    func testTheModalTreeMakesAPassingAbsenceCarryTheNote() async {
        let step = FlowStep(assert: "notExists", locator: FlowLocator(label: "Example Domain"),
                            timeout: 0, occlusionGuard: false)
        let outcome = await StepExecutor(driver: FixedTreeDriver(modalCollapsedBrowserTree()),
                                         isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertTrue(StepExecutor.isSuccess(outcome.status), "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.treeUnderreported),
                      "モーダルで消えた本文への notExists が黙って通った: \(outcome.notes)")
    }
}


/// 実測の転記: Safari で example.com を**表示したまま**「さらに表示」メニューを開くと、
/// 木はメニューの部分木 22 要素だけになり、ページ本文・アドレス欄・ツールバーが消える
/// (画面 390x844 / 上から 441pt = 52.3% に要素が1つも無い)。ここでは形が同じ骨だけを置く。
/// **アドレス欄が無いのが要点** —— 悪い形ほど検知が外れていた
func modalCollapsedBrowserTree(session: String? = "com.apple.mobilesafari") -> SnapshotResponse {
    func button(_ ref: Int, _ identifier: String?, _ label: String,
                _ frame: FTRect, depth: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: identifier, label: label, value: nil,
                    placeholder: nil, enabled: true, frame: frame, depth: depth)
    }
    let menu = ElementInfo(ref: 1, type: "collectionView", identifier: nil, label: nil,
                           value: nil, placeholder: nil, enabled: true,
                           frame: FTRect(x: 106, y: 441, width: 250, height: 844), depth: 7,
                           scrollable: true)
    return SnapshotResponse(
        sessionBundleID: session, screen: FTRect(x: 0, y: 0, width: 390, height: 844),
        elements: [
            menu,
            button(2, "ShareButton", "共有", FTRect(x: 106, y: 451, width: 250, height: 42), depth: 9),
            button(3, nil, "ブックマークに追加", FTRect(x: 106, y: 493, width: 250, height: 42), depth: 9),
            button(4, "NewTabButton", "新規タブ", FTRect(x: 106, y: 618, width: 250, height: 42), depth: 9),
            button(5, "SidebarButton", "ブックマーク", FTRect(x: 114, y: 733, width: 117, height: 77), depth: 9),
            button(6, "TabOverviewButton", "すべてのタブ", FTRect(x: 231, y: 733, width: 117, height: 77), depth: 9),
        ],
        truncatedCount: 0)
}
