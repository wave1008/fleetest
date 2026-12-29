import XCTest
@testable import FTDSL
import FTCore

/// 型付きセレクタ(Sel)。**文字列版と同じ FlowLocator に畳まれること**が唯一の合格条件で、
/// ここが崩れると型付き経路だけ解決規則が違うという最悪の分岐になる(記法の意味は
/// FTSelectorTests が持ち、この場では「一致」だけを見る)。
final class SelTests: XCTestCase {

    /// 型付き版と文字列版が同じ主ロケータ・同じフォールバック連鎖になること
    private func assertSame(_ sel: Sel, _ expression: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        let typed = sel.ftSelector
        let parsed = FTSelector.parse(expression)
        XCTAssertEqual(typed.primary, parsed.primary, expression, file: file, line: line)
        XCTAssertEqual(typed.fallbacks, parsed.fallbacks, expression, file: file, line: line)
    }

    func testFilters() {
        assertSame(.id("login_btn"), "#login_btn")
        assertSame(.id("login", .startsWith), "#login*")
        assertSame(.id("login", .contains), "#*login*")
        assertSame(.id("login", .endsWith), "#*login")
        assertSame(.id("^p_\\d+$", .matches), "idMatches=^p_\\d+$")
        assertSame(.text("ログイン"), "ログイン")
        assertSame(.text("ログイン", .contains), "*ログイン*")
        assertSame(.text("ログイン", .startsWith), "ログイン*")
        assertSame(.text("ログイン", .endsWith), "*ログイン")
        assertSame(.text("^ログイン.*$", .matches), "textMatches=^ログイン.*$")
        assertSame(.type(.button), ".button")
        assertSame(.type(.button).nth(2), ".button[2]")
        assertSame(.type(.switch).id("PHOTOS_UPLOAD"), ".switch#PHOTOS_UPLOAD")
        assertSame(.type(.switch).id("PHOTOS", .startsWith), ".switch&&#PHOTOS*")
        assertSame(.type(.switch).text("Resource Upload"), ".switch&&Resource Upload")
        assertSame(.type(.button).value("太郎").enabled(true), ".button&&value=太郎&&enabled=true")
        assertSame(.placeholder("メールアドレス"), "placeholder=メールアドレス")
        assertSame(.checked(), "checked=true")
        assertSame(.type(.input).checked(false), ".input&&checked=false")
    }

    /// nth は 1 オリジン(内部 index は 0 オリジン)。1 番目も畳まない(記法の `[1]` と同じ = 選んだ書き方)
    func testNthIsOneOrigin() {
        XCTAssertEqual(Sel.type(.button).nth(1).ftSelector.primary, FlowLocator(type: "button", index: 0))
        XCTAssertEqual(Sel.type(.button).nth(1).ftSelector.primary, FTSelector.parse(".button[1]").primary)
        XCTAssertEqual(Sel.type(.button).nth(3).ftSelector.primary,
                       FlowLocator(type: "button", index: 2))
    }

    func testFallbackChain() {
        assertSame(.id("login_btn").or(.text("ログイン")), "#login_btn||ログイン")
        assertSame(.id("a").or(.id("b")).or(.text("c")), "#a||#b||c")
    }

    func testScope() {
        assertSame(.id("list").find(.type(.clickable).nth(2)), "#list >> .clickable[2]")
        assertSame(.id("outer").find(.id("inner")).find(.type(.button)),
                   "#outer >> #inner >> .button")
        // スコープは相対セレクタの基準・対象の双方に効く(文字列版と同じ構造になること)
        assertSame(.id("row").find(.text("数量").right(.button)), "#row >> <数量>:rightButton")
    }

    func testRelative() {
        assertSame(.text("通知").right(.switch), "通知:rightSwitch")
        assertSame(.text("通知").right(), "通知:right")
        assertSame(.text("通知").right(nth: 2), "通知:right(2)")
        assertSame(.text("通知").right(.button, nth: 2), "通知:rightButton(2)")
        assertSame(.text("通知").right().below(.button), "通知:right:belowButton")
        assertSame(.text("見出し").below(matching: .id("list").find(.type(.button))),
                   "見出し:below(#list >> .button)")
        assertSame(.text("変更").type(.button).right(matching: .text("数量")),
                   "<変更&&.button>:right(数量)")
    }

    /// フィルタ系メソッドは相対ステップの**後**なら対象(=ステップの filter)に効く
    func testFilterAfterRelativeAppliesToTarget() {
        assertSame(.text("通知").right().type(.switch), "通知:rightSwitch")
        assertSame(.text("通知").right().nth(2), "通知:right(2)")
        assertSame(.text("通知").right(.button).nth(2), "通知:rightButton(2)")
    }

    /// 表示テキストは再パース可能な正規形(レポート表示と指紋の鍵になる)
    func testTextIsReparseableCanonicalForm() {
        let cases: [Sel] = [
            .id("login_btn"),
            .id("login", .startsWith),
            .type(.button).nth(2),
            .id("list").find(.type(.clickable).nth(2)),
            .text("通知").right(.switch),
            .id("a").or(.text("b")),
        ]
        for sel in cases {
            let text = sel.ftSelector.text
            XCTAssertNil(FTSelector.validationError(text), text)
            XCTAssertEqual(FTSelector.parse(text).primary, sel.ftSelector.primary, text)
            XCTAssertEqual(FTSelector.parse(text).fallbacks, sel.ftSelector.fallbacks, text)
        }
    }

    /// 型付き経路は構文検証を通さない印が立つ。記法の予約文字を含むラベルでも
    /// 「再パースしたら別物」にならないための逃げ道(FTRuntime.perform の validateSelector)
    func testStructuredSkipsValidation() {
        let sel = Sel.text("A >> B").ftSelector
        XCTAssertTrue(sel.structured)
        XCTAssertEqual(sel.primary, FlowLocator(label: "A >> B"))
        XCTAssertFalse(FTSelector.parse("A >> B").structured)
    }

    func testCustomTypeIsNormalized() {
        XCTAssertEqual(SelType.custom("Cell").name, "cell")
        XCTAssertEqual(SelType.custom("cell").name, "cell")
    }

    /// 否定は記法(`text!=`)と同じ構造を作り、往復もする
    func testNotBuildsSameLocatorAsNotation() {
        let sel = Sel.type(.button).not(.text("キャンセル"))
        XCTAssertEqual(sel.ftSelector.primary,
                       FTSelector.parse(".button&&text!=キャンセル").primary)
        XCTAssertEqual(sel.ftSelector.text, ".button&&text!=キャンセル")
    }

    /// id の否定も同じ構造(idContains!=)になる
    func testNotBuildsSameLocatorAsNotationForId() {
        let sel = Sel.type(.button).not(.id("save", .contains))
        XCTAssertEqual(sel.ftSelector.primary,
                       FTSelector.parse(".button&&idContains!=save").primary)
        XCTAssertEqual(sel.ftSelector.text, ".button&&idContains!=save")
    }

    /// 相対ステップの後に書いた否定は**対象**に効く(他のフィルタ系メソッドと同じ規律)
    func testNotAppliesToRelativeTarget() {
        let sel = Sel.text("通知").right(.button).not(.text("編集"))
        let step = sel.ftSelector.primary.relative?.first
        XCTAssertEqual(step?.filter?.first?.not, [FlowLocator(label: "編集")])
        XCTAssertNil(sel.ftSelector.primary.not)
    }

    // MARK: - or の後の合成は全節へ配る(2026-08-02。以前は primary だけに掛かって黙って条件が消えていた)

    /// **`or` は文字列版の `(a|b)` グループと同じ**: 後から足したフィルタは全節に掛かる。
    /// primary だけに掛けると第2節が無条件で残り、書いた `.button` が黙って効かない
    func testFilterAfterOrAppliesToEveryClause() {
        XCTAssertEqual(Sel.text("a").or(.text("b")).type(.button).ftSelector.text,
                       ".button&&a||.button&&b")
    }

    /// 序数も同じ。文字列版の `(a|b)&&[2]` = 「各節の2番目」に揃える(design/ の既知の非対応と同義)
    func testOrdinalAfterOrAppliesToEveryClause() {
        XCTAssertEqual(Sel.text("a").or(.text("b")).nth(2).ftSelector.text, "a&&[2]||b&&[2]")
    }

    /// 相対ステップも全節へ。primary だけに足すと第2節が「基準そのもの」のまま別要素を掴む
    func testRelativeStepAfterOrAppliesToEveryClause() {
        XCTAssertEqual(Sel.text("a").or(.text("b")).right(.switch).ftSelector.text,
                       "a:rightSwitch||b:rightSwitch")
    }

    /// **`find` はどちらの側の `or` も落とさない**(祖先 × 子孫の全組み合わせ)。
    /// 以前はレシーバの fallbacks が丸ごと消え、書いたヒール連鎖が片方だけになっていた
    func testFindKeepsAlternativeAncestors() {
        XCTAssertEqual(Sel.id("a").or(.id("b")).find(.text("x")).ftSelector.text,
                       "#a >> x||#b >> x")
    }

    /// 祖先が先(ヒール連鎖の優先順位)・子孫が後。両側に or があるときの順序を固定する
    func testFindOrdersAncestorMajor() {
        XCTAssertEqual(Sel.id("a").or(.id("b")).find(Sel.text("x").or(.text("y"))).ftSelector.text,
                       "#a >> x||#a >> y||#b >> x||#b >> y")
    }

    /// **`not` は引数側の全節を除外する**(`not` の各要素は「どれかに当たれば除く」)。
    /// 以前は other.fallbacks が捨てられ、除外したいものの半分だけが効いていた
    func testNotExcludesEveryClauseOfTheArgument() {
        XCTAssertEqual(Sel.type(.button).not(Sel.text("c").or(.text("d"))).ftSelector.text,
                       ".button&&text!=c&&text!=d")
    }

    // MARK: - 1オリジンでない序数はプロセスを落とさず失敗ステップにする

    /// `Sel.nth(0)` は**crash させない**(1プロセス=1シナリオなので落とすとレポートごと消える)。
    /// 文字列版の `"[0]"` が validationError で失敗ステップになるのと同じ扱いに揃える
    func testNonPositiveOrdinalIsReportedInsteadOfCrashing() {
        XCTAssertNotNil(Sel.text("a").nth(0).ftSelector.preflightError)
        XCTAssertNotNil(Sel.text("a").right(.button, nth: 0).ftSelector.preflightError)
        XCTAssertNil(Sel.text("a").nth(1).ftSelector.preflightError, "正当な序数は素通りすること")
    }

    /// 空(空白だけ)の値は文字列版の `#`・`=` と同じく実行前に断る(44周目: `Sel.text("")` の notExist が緑)
    func testEmptyValuesAreReportedBeforeRunning() {
        XCTAssertNotNil(Sel.text("").ftSelector.preflightError)
        XCTAssertNotNil(Sel.id(" ").ftSelector.preflightError)
        XCTAssertNotNil(Sel.value("").ftSelector.preflightError)
        XCTAssertNotNil(Sel.type(.button).text("").ftSelector.preflightError)
        XCTAssertNotNil(Sel.text("\n").ftSelector.preflightError, "改行だけも空(44周目 im4 F1)")
        XCTAssertNotNil(Sel.placeholder("\t\n").ftSelector.preflightError)
        XCTAssertNil(Sel.text("OK").ftSelector.preflightError)
        // 型名の空も同じ(どの要素にも一致せず notExist が緑になる)
        for bad in [Sel.type(.custom("")), Sel.text("A").type(.custom(" ")), Sel.text("A").right(.custom("")),
                    Sel.text("A").right().type(.custom("")), Sel.type(.button).not(.type(.custom("")))] {
            XCTAssertTrue(bad.ftSelector.preflightError?.contains("empty type name") == true, bad.ftSelector.text)
        }
        XCTAssertNil(Sel.type(.custom("Cell")).ftSelector.preflightError)
        XCTAssertNil(Sel.text("A").right(.custom("cell")).ftSelector.preflightError)
    }

    /// 断った Sel の説明行は空の引用にせず、呼び出しの形を見せる(`notExist ""` ではどの Sel か読めなかった)
    func testRefusedSelShowsItsCallFormInTheStepDescription() {
        XCTAssertEqual(Sel.text("").ftSelector.text, "Sel.text(\"\")")
        XCTAssertEqual(Sel.text("  ", .contains).ftSelector.text, "Sel.text(\"  \", .contains)")
        XCTAssertEqual(Sel.id("").ftSelector.text, "Sel.id(\"\")")
        XCTAssertEqual(Sel.type(.custom("")).ftSelector.text, "Sel.type(.custom(\"\"))")
        // 組み立てに残った部分があればその記法のまま(従来どおり)
        XCTAssertEqual(Sel.type(.button).text("").ftSelector.text, ".button")
        XCTAssertEqual(Sel.text("OK").ftSelector.text, "OK")
    }

    /// 誤りは合成をまたいで運ばれる(途中で握り潰すと実行前に落とせない)
    func testInvalidOrdinalSurvivesComposition() {
        XCTAssertNotNil(Sel.id("list").find(Sel.text("a").nth(0)).ftSelector.preflightError)
        XCTAssertNotNil(Sel.text("a").nth(0).or(.text("b")).ftSelector.preflightError)
    }
}

/// `scroll:` の4方向(tap / exist)と `scroll: .noScroll` の
/// Sel オーバーロード。実装は String 版と同じ経路(tap(_:Sel,scroll:)/exist(_:Sel,scroll:))へ
/// 委譲するだけなので、ここでは「委譲そのものが正しいか」(スクロール方向の転記ミス等)を、
/// 実際にドライバまで実行して確認する(SelTests 本体は FlowLocator 比較だけで済むが、
/// これらはコマンド分岐そのものが検証対象なので CommandDispatchTests と同じ実行スタイルを取る)。
final class SelScrollVariantDispatchTests: XCTestCase {

    /// 初期スナップショットには対象が無く、`revealDirection` と同じ向きにスワイプされて初めて現れる。
    /// 違う方向にスワイプされ続けても maxSwipes まで現れないので、方向の転記ミスは即座に見つかる
    /// (対象が見つからずタイムアウト/未タップのまま終わる)
    private final class ScrollRevealDriver: AppDriver {
        private(set) var tapped: [Int] = []
        private(set) var swipes: [FTSwipeDirection] = []
        private var revealed = false
        private let revealDirection: FTSwipeDirection

        /// 最初から出ている要素
        private let shown: [ElementInfo]

        init(revealDirection: FTSwipeDirection, shown: [ElementInfo] = []) {
            self.revealDirection = revealDirection
            self.shown = shown
        }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            let elements = revealed
                ? [ElementInfo(ref: 1, type: "button", identifier: "target", label: "対象",
                               value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 1, y: 1, width: 10, height: 10), depth: 0)]
                : shown
            return SnapshotResponse(sessionBundleID: nil,
                                    screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws { tapped.append(ref) }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {
            swipes.append(direction)
            if direction == revealDirection { revealed = true }
        }
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func makeCore(driver: AppDriver) -> FTDriveCore {
        FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                    scenarioID: "T.S0030", scenarioTitle: "t",
                    delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                    fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("ft-sel-scroll-test.json"),
                    emit: { _ in })
    }

    private func run(driver: AppDriver, _ body: () -> Void) {
        let core = makeCore(driver: driver)
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
    }

    /// tap(scroll: .down) はコンテンツ `.down` = 指を上へ動かす(FTScrollDirection.swipe 参照)
    func testTapScrollDownSelUsesSameDirectionAsStringVersion() {
        let byString = ScrollRevealDriver(revealDirection: .up)
        run(driver: byString) { tap("#target", scroll: .down) }
        XCTAssertEqual(byString.tapped, [1], "String 版が正しい方向で見つけられていない")

        let bySel = ScrollRevealDriver(revealDirection: .up)
        run(driver: bySel) { tap(.id("target"), scroll: .down) }
        XCTAssertEqual(bySel.tapped, [1], "Sel 版がString版と異なる方向でスクロールしている")
    }

    func testTapScrollUpSelUsesSameDirectionAsStringVersion() {
        let byString = ScrollRevealDriver(revealDirection: .down)
        run(driver: byString) { tap("#target", scroll: .up) }
        XCTAssertEqual(byString.tapped, [1])

        let bySel = ScrollRevealDriver(revealDirection: .down)
        run(driver: bySel) { tap(.id("target"), scroll: .up) }
        XCTAssertEqual(bySel.tapped, [1], "Sel 版がString版と異なる方向でスクロールしている")
    }

    func testTapScrollRightSelUsesSameDirectionAsStringVersion() {
        let byString = ScrollRevealDriver(revealDirection: .left)
        run(driver: byString) { tap("#target", scroll: .right) }
        XCTAssertEqual(byString.tapped, [1])

        let bySel = ScrollRevealDriver(revealDirection: .left)
        run(driver: bySel) { tap(.id("target"), scroll: .right) }
        XCTAssertEqual(bySel.tapped, [1], "Sel 版がString版と異なる方向でスクロールしている")
    }

    func testTapScrollLeftSelUsesSameDirectionAsStringVersion() {
        let byString = ScrollRevealDriver(revealDirection: .right)
        run(driver: byString) { tap("#target", scroll: .left) }
        XCTAssertEqual(byString.tapped, [1])

        let bySel = ScrollRevealDriver(revealDirection: .right)
        run(driver: bySel) { tap(.id("target"), scroll: .left) }
        XCTAssertEqual(bySel.tapped, [1], "Sel 版がString版と異なる方向でスクロールしている")
    }

    /// withScroll* の外側文脈があっても tap(scroll: .noScroll) は一切スワイプしない
    /// (String 版・Sel 版とも、対象が現在画面に無ければタップされないまま終わる)
    func testTapNoScrollSelDoesNotScrollEvenInsideOuterScrollContext() {
        let stringDriver = ScrollRevealDriver(revealDirection: .up)
        run(driver: stringDriver) {
            withScrollDown { tap("#target", waitSeconds: 0, scroll: .noScroll) }
        }
        XCTAssertTrue(stringDriver.swipes.isEmpty, "String 版がスクロールしてしまった")
        XCTAssertTrue(stringDriver.tapped.isEmpty)

        let selDriver = ScrollRevealDriver(revealDirection: .up)
        run(driver: selDriver) {
            withScrollDown { tap(.id("target"), waitSeconds: 0, scroll: .noScroll) }
        }
        XCTAssertTrue(selDriver.swipes.isEmpty, "Sel 版がスクロールしてしまった")
        XCTAssertTrue(selDriver.tapped.isEmpty)
    }

    func testExistScrollDownSelUsesSameDirectionAsStringVersion() {
        let byString = ScrollRevealDriver(revealDirection: .up)
        var stringElement: FTElement!
        run(driver: byString) { stringElement = exist("#target", scroll: .down) }
        XCTAssertEqual(stringElement.id, "target")

        let bySel = ScrollRevealDriver(revealDirection: .up)
        var selElement: FTElement!
        run(driver: bySel) { selElement = exist(.id("target"), scroll: .down) }
        XCTAssertEqual(selElement.id, "target", "Sel 版がString版と異なる方向でスクロールしている")
    }

    func testExistScrollUpSelUsesSameDirectionAsStringVersion() {
        let byString = ScrollRevealDriver(revealDirection: .down)
        var stringElement: FTElement!
        run(driver: byString) { stringElement = exist("#target", scroll: .up) }
        XCTAssertEqual(stringElement.id, "target")

        let bySel = ScrollRevealDriver(revealDirection: .down)
        var selElement: FTElement!
        run(driver: bySel) { selElement = exist(.id("target"), scroll: .up) }
        XCTAssertEqual(selElement.id, "target", "Sel 版がString版と異なる方向でスクロールしている")
    }

    /// withScroll* の外側文脈があっても exist(scroll: .noScroll) は一切スワイプせず、
    /// 現在画面に無ければ「空の FTElement」(id も nil)を返す
    func testExistNoScrollSelDoesNotScrollEvenInsideOuterScrollContext() {
        let stringDriver = ScrollRevealDriver(revealDirection: .up)
        var stringElement: FTElement!
        run(driver: stringDriver) {
            withScrollDown { stringElement = exist("#target", waitSeconds: 0, scroll: .noScroll) }
        }
        XCTAssertTrue(stringDriver.swipes.isEmpty, "String 版がスクロールしてしまった")
        XCTAssertNil(stringElement.id)

        let selDriver = ScrollRevealDriver(revealDirection: .up)
        var selElement: FTElement!
        run(driver: selDriver) {
            withScrollDown { selElement = exist(.id("target"), waitSeconds: 0, scroll: .noScroll) }
        }
        XCTAssertTrue(selDriver.swipes.isEmpty, "Sel 版がスクロールしてしまった")
        XCTAssertNil(selElement.id, "Sel 版のフォールバック FTElement が空でない")
    }

    /// `scroll:` の3値の解決(全コマンド共通の1箇所 = effectiveScroll)。
    /// **省略(nil)と `.noScroll` は別** —— 省略は文脈に従い、`.noScroll` は文脈があっても送らない
    func testScrollOptionResolvesExplicitOverContextAndNoScrollCancelsTheContext() {
        let core = makeCore(driver: ScrollRevealDriver(revealDirection: .up))
        XCTAssertNil(core.effectiveScroll(nil), "文脈なし・省略は送らない")
        XCTAssertEqual(core.effectiveScroll(.left), .left)
        XCTAssertNil(core.effectiveScroll(.noScroll))
        core.runWithScrollContext(.direction(.down)) {
            XCTAssertEqual(core.effectiveScroll(nil), .down, "省略は文脈に従う")
            XCTAssertEqual(core.effectiveScroll(.up), .up, "明示の向きは文脈に勝つ")
            XCTAssertNil(core.effectiveScroll(.noScroll), ".noScroll は文脈があっても送らない")
        }
        for direction in FTScrollDirection.allCases {
            XCTAssertEqual(FTScrollOption(direction).direction, direction)
        }
    }

    /// 実行時: 失敗ステップとして記録され、シナリオが中断すること(crash しない)。
    /// **失敗理由まで見る** — 「要素が見つからない」でも passed==false になるので、
    /// 理由を見ないと序数の防波堤が外れても緑のままで気付けない(2026-08-02 に実際に無力だった)
    func testInvalidOrdinalFailsTheStepWithTheOrdinalReason() {
        let driver = ScrollRevealDriver(revealDirection: .up)
        let core = makeCore(driver: driver)
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        scenario { scene(1, "s") { action { tap(Sel.text("a").nth(0)) } } }

        XCTAssertFalse(core.finalRecord.passed, "不正な序数は失敗として記録すること")
        let reasons = core.finalRecord.scenes.flatMap(\.steps).compactMap { step -> String? in
            if case .failed(let reason) = step.status { return reason }
            return nil
        }
        XCTAssertEqual(reasons.count, 1, "1ステップだけが失敗するはず: \(reasons)")
        XCTAssertTrue(reasons[0].contains("1-origin"),
                      "序数の誤りとして落とすこと(要素未検出に化けていない): \(reasons[0])")
        XCTAssertTrue(driver.tapped.isEmpty, "デバイスに触る前に落とすこと")
    }

    /// 除外の照合は属性だけ = 序数・相対・スコープを持つ除外は黙って無視せず断る
    func testNotRejectsPositionalExclusions() {
        let base = Sel.type(.button)
        for bad in [base.not(.text("a").nth(1)), base.not(.text("a").right(.button)),
                    base.not(Sel.id("list").find(.text("a"))), base.not(.text("a").or(.text("b").nth(2)))] {
            XCTAssertTrue(bad.ftSelector.preflightError?.contains("attributes only") == true,
                          bad.ftSelector.preflightError ?? "nil")
        }
        XCTAssertNil(base.not(.text("a").or(.id("b"))).ftSelector.preflightError)
    }

    /// 否定だけの節は文字列版(`A:right(!B)`)と同じく実行前に断る。解決すると何にも一致せず、
    /// notExist / countIs(…, 0) が何も確認しないまま緑になる
    func testNegationOnlyClauseIsRejectedWhereverItIs() {
        let base = Sel.text("A")
        let bare = base.right().not(.text("B"))
        for bad in [bare, bare.nth(2), base.or(bare), bare.right(.button), bare.find(.type(.button)), Sel.id("list").find(bare),
                    base.below(matching: Sel.text("C").left().not(.text("B")))] {
            XCTAssertTrue(bad.ftSelector.preflightError?.contains("only a negation") == true,
                          "\(bad.ftSelector.text): \(bad.ftSelector.preflightError ?? "nil")")
        }
        XCTAssertNotNil(FTSelector.parse("A:right(!B)").preflightError, "文字列版と扱いが揃っていること")
    }

    /// 肯定の条件があれば、書いた順を問わず通す(検査は組み立ての途中でなく最後に掛ける)
    func testNegationWithAPositiveConditionPassesInAnyOrder() {
        let base = Sel.text("A")
        for good in [base.not(.text("B")), base.right().type(.button).not(.text("B")), base.right().not(.text("B")).type(.button),
                     base.right(.button).not(.text("B")), base.right().not(.text("B")).enabled(), base.right(), base.right(nth: 2),
                     Sel.id("list").find(.type(.button).not(.text("B")))] {
            XCTAssertNil(good.ftSelector.preflightError, good.ftSelector.text)
        }
    }

    func testNegationOnlyNotExistFailsInsteadOfPassing() {
        // A の右に C がある = 「A の右の B 以外」は在るので、notExist が緑なら誤り
        let shown = [("A", 10.0), ("C", 200.0)].enumerated().map { index, item in
            ElementInfo(ref: index + 1, type: "button", identifier: nil, label: item.0, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: item.1, y: 100, width: 80, height: 40), depth: 0)
        }
        let core = makeCore(driver: ScrollRevealDriver(revealDirection: .up, shown: shown))
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        scenario { scene(1, "s") { action { notExist(Sel.text("A").right().not(.text("B"))) } } }

        XCTAssertFalse(core.finalRecord.passed, "何も確認していない notExist を緑にしないこと")
        let reasons = core.finalRecord.scenes.flatMap(\.steps).compactMap { step -> String? in
            if case .failed(let reason) = step.status { return reason }
            return nil
        }
        XCTAssertTrue(reasons.first?.contains("only a negation") == true, "\(reasons)")
    }
}
