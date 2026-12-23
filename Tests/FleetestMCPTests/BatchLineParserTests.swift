// ft_batch のステップ文法(BatchLineParser / BatchArgSpecTable / BatchStepResolver)専用のテスト。
// MCPBatchTests.swift はツール全体(server.call 経由)の契約を見るのに対し、こちらは
// パーサ・引数の妥当性判定を単体で見る(デバイス・MCPServer の状態には一切触れない)。

import XCTest
// @testable: ScenarioCodeGen.command(for:) は internal(FTCore に住む。移動前は FTDSL だった)
@testable import FTCore
@testable import fleetest_mcp

final class BatchLineParserTests: XCTestCase {

    // MARK: - 文字列・日本語・エスケープ('…' のみ)

    func testQuotedStringWithJapanese() throws {
        let parsed = try BatchLineParser.parse("type '#field' 'ログイン'")
        XCTAssertEqual(parsed.name, "type")
        XCTAssertEqual(parsed.args, [
            BatchLineArg(label: nil, value: .string("#field")),
            BatchLineArg(label: nil, value: .string("ログイン")),
        ])
    }

    func testEscapedQuoteAndBackslash() throws {
        let parsed = try BatchLineParser.parse("type '#f' 'say \\'hi\\' \\\\ ok'")
        XCTAssertEqual(parsed.args.last?.value, .string("say 'hi' \\ ok"))
    }

    /// **Swift の文字列リテラルと同じ集合を解く**(2026-09-06 のバグ出し: `\t` のバックスラッシュを
    /// 黙って落として "atb" で走らせていた —— 走った batch と draft の Swift で文字列が食い違う)
    func testSwiftStringEscapesAreDecodedLikeTheDSL() throws {
        XCTAssertEqual(try BatchLineParser.parse("type '#f' 'a\\tb'").args.last?.value,
                       .string("a\tb"))
        XCTAssertEqual(try BatchLineParser.parse("type '#f' 'l1\\nl2\\r\\0'").args.last?.value,
                       .string("l1\nl2\r\0"))
    }

    /// 解けないエスケープは**落とさず断る**(`'C:\Users'` → "C:Users" で走らせない)。
    /// 文言は「どれが」「どこで」「何なら書けるか」の3つを持つ
    func testUnknownEscapeIsRejectedNamingItAndTheSupportedSet() {
        XCTAssertThrowsError(try BatchLineParser.parse("type '#f' 'C:\\Users'")) { error in
            let reason = (error as? BatchLineSyntaxError)?.reason ?? "\(error)"
            XCTAssertTrue(reason.contains("unsupported escape \\U"), reason)
            XCTAssertTrue(reason.contains("at column 14"), reason)  // 1-based。'C:' の直後の `\`
            XCTAssertTrue(reason.contains("\\t"), reason)
            XCTAssertTrue(reason.contains("\\\\"), reason)
        }
    }

    // "…" は '…' と等価(JSON の \" 経由で届く自然な書き方を拒まない。推奨は '…')

    func testDoubleQuotedStringEqualsSingleQuoted() throws {
        XCTAssertEqual(try BatchLineParser.parse("type \"#field\" \"ログイン\""),
                       try BatchLineParser.parse("type '#field' 'ログイン'"))
    }

    func testEachQuoteStyleMayContainTheOtherQuote() throws {
        XCTAssertEqual(try BatchLineParser.parse("type '#f' 'say \"hi\"'").args.last?.value,
                       .string("say \"hi\""))
        XCTAssertEqual(try BatchLineParser.parse("type \"#f\" \"it's\"").args.last?.value,
                       .string("it's"))
    }

    func testUnterminatedStringIsRejected() {
        for line in ["tap '#a", "tap \"#a", "tap '#a\""] {  // 3本目は引用符の混在(閉じ違い)
            XCTAssertThrowsError(try BatchLineParser.parse(line), line) { error in
                XCTAssertTrue((error as? BatchLineSyntaxError)?.reason.contains("unterminated") == true,
                              "\(error)")
            }
        }
    }

    // MARK: - 待つ上限のラベルは DSL と同じ `waitSeconds:`

    /// 索引の signature とビルダーのキーが食い違うと、実在する `waitSeconds:` を「未対応」と断り、
    /// DSL に無い `timeout:` を受ける(索引だけ改名したときに実際にそうなった。2026-09-19)
    func testWaitCapLabelFollowsTheDSL() throws {
        let signature = try XCTUnwrap(DSLCommandIndex.all.first { $0.name == "tap" }?.signature)
        let keys = try XCTUnwrap(MCPServer.batchStepBuilders["tap"]?.keys)
        let accepted = try BatchStepResolver.resolve(
            command: "tap", signature: signature,
            args: try BatchLineParser.parse("tap '#a' waitSeconds: 2").args,
            declaredKeys: keys, stepIndex: 0)
        XCTAssertEqual(accepted["waitSeconds"] as? Double, 2)
        XCTAssertThrowsError(try BatchStepResolver.resolve(
            command: "tap", signature: signature,
            args: try BatchLineParser.parse("tap '#a' timeout: 2").args,
            declaredKeys: keys, stepIndex: 0)) { error in
            XCTAssertTrue("\(error.localizedDescription)".contains("has no \"timeout:\" parameter"),
                          error.localizedDescription)
        }
    }

    /// 索引の signature に `waitSeconds:` を持つコマンドは、ビルダを持つ限り全部 ft_batch でも `waitSeconds:` を受ける(待ちの上限は全コマンド共通の名前)。
    /// 受けていない既知の穴だけを表に置く(直したら表から消す。消し忘れは下の逆向きの検査で落ちる)
    private static let waitSecondsNotAcceptedInBatch: [String: String] = [:]

    func testEveryBuilderWhoseSignatureHasWaitSecondsAcceptsIt() throws {
        var checked = 0
        for (command, builder) in MCPServer.batchStepBuilders.sorted(by: { $0.key < $1.key }) {
            let info = try XCTUnwrap(DSLCommandIndex.all.first { $0.name == command }, command)
            let hasLabel = BatchArgSpecTable.forms(for: command, signature: info.signature)
                .contains { $0.labels.contains("waitSeconds") }
            guard hasLabel else { continue }
            checked += 1
            let args = try BatchLineParser.parse("\(command) waitSeconds: 2").args
            let resolved = try? BatchStepResolver.resolve(command: command, signature: info.signature,
                                                          args: args, declaredKeys: builder.keys, stepIndex: 0)
            if Self.waitSecondsNotAcceptedInBatch[command] != nil {
                XCTAssertNil(resolved, "\(command) は waitSeconds: を受けるようになっている —— waitSecondsNotAcceptedInBatch から消すこと")
            } else {
                XCTAssertEqual(resolved?["waitSeconds"] as? Double, 2,
                               "\(command) は signature に waitSeconds: があるのにビルダの keys が受けない —— "
                               + "MCPServer.batchStepBuilders[\"\(command)\"].keys へ足す(索引と同時に変える規律)")
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 10, "waitSeconds: を持つコマンドの走査が空に近い")
    }

    /// signature のラベル全体(waitSeconds 以外も)と keys の差。**ft_batch が意図して受けないラベルだけ**を表に置く
    private static let labelsNotAcceptedInBatch: [String: Set<String>] = [:]

    func testSignatureLabelsMissingFromBuilderKeysAreExactlyTheKnownGaps() throws {
        var gaps: [String: Set<String>] = [:]
        for (command, builder) in MCPServer.batchStepBuilders {
            let info = try XCTUnwrap(DSLCommandIndex.all.first { $0.name == command }, command)
            let labels = Set(BatchArgSpecTable.forms(for: command, signature: info.signature).flatMap(\.labels)
                .map { BatchArgSpecTable.dictKeyAliases[$0] ?? $0 })
            let missing = labels.subtracting(builder.keys)
            if !missing.isEmpty { gaps[command] = missing }
        }
        XCTAssertEqual(gaps, Self.labelsNotAcceptedInBatch,
                       "索引の signature のラベルと batchStepBuilders の keys の差が表と違う。索引を変えたらビルダの keys も同時に変える"
                       + "(意図して受けないラベルだけ labelsNotAcceptedInBatch へ理由付きで)")
    }

    /// `type("…", pressEnter: true)`(ft_type の引数の書き方)は、pressEnter が別の行のコマンドだと言う(地図の計測で3回、同じ書き方で1手を失った)。
    /// コマンド名でないラベルには言わない
    func testALabelThatIsACommandPointsToItsOwnLine() throws {
        let signature = try XCTUnwrap(DSLCommandIndex.all.first { $0.name == "type" }?.signature)
        let keys = try XCTUnwrap(MCPServer.batchStepBuilders["type"]?.keys)
        func message(_ line: String) -> String {
            do {
                _ = try BatchStepResolver.resolve(command: "type", signature: signature,
                                                  args: try BatchLineParser.parse(line).args, declaredKeys: keys, stepIndex: 0)
                return ""
            } catch { return error.localizedDescription }
        }
        XCTAssertTrue(message("type 'x' pressEnter: true").contains("add it as the next step, with no parentheses: …; pressEnter."),
                      message("type 'x' pressEnter: true"))
        XCTAssertFalse(message("type 'x' submit: true").contains("as the next step"), message("type 'x' submit: true"))
    }

    /// scrollTo の `waitSeconds:` は ft_batch でも受け、FlowStep.timeout に載る(読み込み中の一覧で端と確定しない待ち)
    func testScrollToWaitSecondsReachesTheStep() throws {
        let signature = try XCTUnwrap(DSLCommandIndex.all.first { $0.name == "scrollTo" }?.signature)
        let builder = try XCTUnwrap(MCPServer.batchStepBuilders["scrollTo"])
        let raw = try BatchStepResolver.resolve(
            command: "scrollTo", signature: signature,
            args: try BatchLineParser.parse("scrollTo '#row' waitSeconds: 6").args,
            declaredKeys: builder.keys, stepIndex: 0)
        let (step, _) = try builder.build(raw)
        XCTAssertEqual(step.timeout, 6)
        let (plain, _) = try builder.build(try BatchStepResolver.resolve(
            command: "scrollTo", signature: signature,
            args: try BatchLineParser.parse("scrollTo '#row'").args,
            declaredKeys: builder.keys, stepIndex: 0))
        XCTAssertNil(plain.timeout, "省略は従来どおり(待ちを足さない)")
        XCTAssertTrue(ScenarioCodeGen.command(for: step)?.contains("waitSeconds: 6") == true)
    }

    // MARK: - 位置引数とラベル付き引数の混在

    func testPositionalAndLabeledArgsMixed() throws {
        let parsed = try BatchLineParser.parse("tap '#a' holdSeconds: 1.5 waitSeconds: 2")
        XCTAssertEqual(parsed.args, [
            BatchLineArg(label: nil, value: .string("#a")),
            BatchLineArg(label: "holdSeconds", value: .number(1.5)),
            BatchLineArg(label: "waitSeconds", value: .number(2)),
        ])
    }

    // MARK: - ドット形

    func testDotIdentifierValue() throws {
        let parsed = try BatchLineParser.parse("swipe .down")
        XCTAssertEqual(parsed.args, [BatchLineArg(label: nil, value: .dotIdent("down"))])
    }

    func testDotIdentifierAsLabeledValue() throws {
        let parsed = try BatchLineParser.parse("scrollTo '#a' direction: .up")
        XCTAssertEqual(parsed.args.last, BatchLineArg(label: "direction", value: .dotIdent("up")))
    }

    // MARK: - 引数なしは名前だけ

    func testBareNameWithoutArgs() throws {
        let parsed = try BatchLineParser.parse("pressEnter")
        XCTAssertEqual(parsed, BatchParsedLine(name: "pressEnter", args: []))
    }

    // MARK: - 行末 `;`・余分な空白(`;` は splitSteps が消す — normalize は trim だけ)

    func testTrailingSemicolonAndWhitespaceAreStripped() {
        XCTAssertEqual(MCPServer.flattenBatchLines("   tap '#a'  ;  "), ["tap '#a'"])
    }

    // MARK: - 引数の区切りは空白だけ(黙って連結を2引数に読まない)

    func testMissingSpaceBetweenArgumentsIsRejected() {
        XCTAssertThrowsError(try BatchLineParser.parse("type '#field''abc'")) { error in
            guard let syntax = error as? BatchLineSyntaxError else { return XCTFail("\(error)") }
            XCTAssertTrue(syntax.reason.contains("space between arguments"), syntax.reason)
        }
    }

    func testStrayClosingParenIsNamed() {
        XCTAssertThrowsError(try BatchLineParser.parse("tap '#a')")) { error in
            guard let syntax = error as? BatchLineSyntaxError else { return XCTFail("\(error)") }
            XCTAssertTrue(syntax.reason.contains("stray \")\""), syntax.reason)
        }
    }

    // MARK: - 廃止した表記(正形の括弧・カンマ)は書き換え方を添えて拒む

    func testParenthesizedCallIsRejectedWithTheRewrite() {
        XCTAssertThrowsError(try BatchLineParser.parse("type(\"#field\", \"abc\")")) { error in
            guard let syntax = error as? BatchLineSyntaxError else { return XCTFail("\(error)") }
            XCTAssertTrue(syntax.reason.contains("parentheses"), syntax.reason)
            XCTAssertTrue(syntax.reason.contains("type '#id'"), syntax.reason)
        }
    }

    func testCommaBetweenArgsIsRejectedWithTheRewrite() {
        for line in ["type '#f', 'abc'", "type '#f' , 'abc'", "type '#f' 'a',"] {
            XCTAssertThrowsError(try BatchLineParser.parse(line), line) { error in
                guard let syntax = error as? BatchLineSyntaxError else { return XCTFail("\(error)") }
                XCTAssertTrue(syntax.reason.contains("spaces, not commas"), syntax.reason)
            }
        }
    }

    // MARK: - 手の分割(splitSteps: ";" と改行。引用符の中は区切らない)

    func testSplitStepsOnSemicolonWithAndWithoutSpaces() {
        for element in [
            "type '#f' 'abc';scrollTo '#item' direction: .down",
            "type '#f' 'abc'; scrollTo '#item' direction: .down",
            "type '#f' 'abc' ;scrollTo '#item' direction: .down",
        ] {
            XCTAssertEqual(MCPServer.flattenBatchLines(element),
                           ["type '#f' 'abc'", "scrollTo '#item' direction: .down"], element)
        }
    }

    func testSplitStepsDoesNotSplitInsideQuotes() {
        XCTAssertEqual(BatchLineParser.splitSteps("type '#f' 'a;b'"), ["type '#f' 'a;b'"])
        XCTAssertEqual(BatchLineParser.splitSteps("type \"#f\" \"a;b\";swipe .up"),
                       ["type \"#f\" \"a;b\"", "swipe .up"])
    }

    // MARK: - 空行・改行分割(MCPServer.flattenBatchLines)

    func testFlattenDropsBlankLinesAndSemicolons() {
        let lines = MCPServer.flattenBatchLines("  ; tap '#a'; \n ;swipe .up")
        XCTAssertEqual(lines, ["tap '#a'", "swipe .up"])
    }

    func testFlattenSplitsOnNewlines() {
        let lines = MCPServer.flattenBatchLines("tap '#a'\nswipe .up\n\ntap '#b'")
        XCTAssertEqual(lines, ["tap '#a'", "swipe .up", "tap '#b'"])
    }

    // MARK: - 入れ子呼び出し・配列・演算子・クロージャを弾く

    func testNestedCallIsRejected() {
        XCTAssertThrowsError(try BatchLineParser.parse("tap foo('x')")) { error in
            guard let syntax = error as? BatchLineSyntaxError else {
                return XCTFail("\(error)")
            }
            XCTAssertTrue(syntax.reason.contains("nested calls"), syntax.reason)
        }
    }

    func testArrayLiteralIsRejected() {
        XCTAssertThrowsError(try BatchLineParser.parse("tap ['#a' '#b']")) { error in
            guard let syntax = error as? BatchLineSyntaxError else {
                return XCTFail("\(error)")
            }
            XCTAssertTrue(syntax.reason.contains("arrays"), syntax.reason)
        }
    }

    func testClosureIsRejected() {
        XCTAssertThrowsError(try BatchLineParser.parse("withScrollDown { tap '#a' }")) { error in
            XCTAssertTrue(error is BatchLineSyntaxError, "\(error)")
        }
    }

    // MARK: - 未知の名前でも構文レベルでは name が読める(呼び出し側がシグネチャの有無を判定する)

    func testSyntaxErrorStillCapturesTheCommandNameWhenReadable() {
        XCTAssertThrowsError(try BatchLineParser.parse("tap #a")) { error in
            guard let syntax = error as? BatchLineSyntaxError else {
                return XCTFail("\(error)")
            }
            XCTAssertEqual(syntax.commandName, "tap")
        }
    }

    // MARK: - 引数の数が合わない場合を弾く(BatchStepResolver)

    func testTooManyPositionalArgumentsIsRejected() {
        // pressEnter はシグネチャに引数が無い
        XCTAssertThrowsError(try resolve(command: "pressEnter", line: "pressEnter '#a'")) { error in
            let message = (error as? BatchStepResolver.ResolveError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("does not take"), message)
        }
    }

    // MARK: - 未対応ラベルを名指しで弾く

    func testUnsupportedLabelNamesItselfAndListsWhatIsSupported() {
        XCTAssertThrowsError(
            // いまは signature のラベルを全部受けるので、受けないラベルのある形を keys で作る
            try BatchStepResolver.resolve(command: "irregularHandler",
                                          signature: XCTUnwrap(DSLCommandIndex.all.first { $0.name == "irregularHandler" }).signature,
                                          args: BatchLineParser.parse("irregularHandler '#a' dismiss: '#b' times: 3").args,
                                          declaredKeys: ["detect", "dismiss"], stepIndex: 0)
        ) { error in
            let message = (error as? BatchStepResolver.ResolveError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("\"times:\""), message)
            XCTAssertTrue(message.contains("does not support"), message)
            XCTAssertTrue(message.contains("detect, dismiss"), message)
        }
    }

    // MARK: - type … replace: (D)

    func testTypeReplaceTrueSetsReplaceOnTheStep() throws {
        let raw = try resolve(command: "type", line: "type '#field' 'x' replace: true")
        let builder = MCPServer.batchStepBuilders["type"]!
        let (step, summary) = try builder.build(raw)
        XCTAssertEqual(step.replace, true)
        XCTAssertFalse(summary.contains("(append)"), summary)
    }

    /// 既定は置き換え(DR-360)。`replace` を省いても明示の true が立つ
    func testTypeDefaultsToReplace() throws {
        let raw = try resolve(command: "type", line: "type '#field' 'x'")
        let builder = MCPServer.batchStepBuilders["type"]!
        let (step, summary) = try builder.build(raw)
        XCTAssertEqual(step.replace, true)
        XCTAssertFalse(summary.contains("(append)"), summary)
        let noSelector = try resolve(command: "type", line: "type 'x'")
        XCTAssertEqual(try builder.build(noSelector).0.replace, true)
    }

    /// `replace: false` は追記。明示の false が立つ(nil に畳まない)
    func testTypeReplaceFalseSetsExplicitFalse() throws {
        let raw = try resolve(command: "type", line: "type '#field' 'x' replace: false")
        let builder = MCPServer.batchStepBuilders["type"]!
        let (step, summary) = try builder.build(raw)
        XCTAssertEqual(step.replace, false)
        XCTAssertTrue(summary.contains("(append)"), summary)
    }

    /// 空文字の断りは replace: false のときだけ(既定の置き換えは欄を空にする形)
    func testEmptyTextIsRefusedOnlyWithReplaceFalse() throws {
        let builder = MCPServer.batchStepBuilders["type"]!
        XCTAssertNoThrow(try builder.build(try resolve(command: "type", line: "type '#field' ''")))
        XCTAssertThrowsError(try builder.build(try resolve(command: "type", line: "type '#field' '' replace: false")))
    }

    func testTypeReplaceRejectsANonBoolValue() {
        XCTAssertThrowsError(try resolve(command: "type", line: "type '#field' 'x' replace: 'yes'")) { error in
            let message = (error as? BatchStepResolver.ResolveError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("\"replace\""), message)
            XCTAssertTrue(message.contains("does not accept"), message)
        }
    }

    /// 引用符の過不足は、直し方まで言う(`repeat: '2'` が「does not accept "2"」だけで、直し方が分からなかった)
    func testQuotingMistakesNameTheFix() {
        func message(_ command: String, _ line: String) -> String {
            do { _ = try resolve(command: command, line: line); return "(accepted)" } catch {
                return (error as? BatchStepResolver.ResolveError)?.message ?? "\(error)"
            }
        }
        XCTAssertTrue(message("scrollDown", "scrollDown repeat: '2'").hasSuffix("Write it without quotes: 2, not '2'."))
        XCTAssertTrue(message("tap", "tap '#a' holdSeconds: '1.5'").hasSuffix("Write it without quotes: 1.5, not '1.5'."))
        XCTAssertTrue(message("type", "type '#a' 'x' replace: 'false'").hasSuffix("Write it without quotes: false, not 'false'."))
        XCTAssertTrue(message("type", "type '#a' 123").hasSuffix("Put the value in quotes."))
        // 引用符を外しても通らない値・囲むと別の意味になる欄(ref のつもりの数・選択肢)には言わない
        for (command, line) in [("scrollDown", "scrollDown repeat: 'two'"), ("scrollDown", "scrollDown repeat: '2.5'"),
                                ("scrollDown", "scrollDown repeat: .up"), ("type", "type '#a' 'x' replace: 'yes'"),
                                ("tap", "tap '#a' holdSeconds: '.5'"), ("scrollDown", "scrollDown repeat: '+2'"),
                                ("tap", "tap '#a' holdSeconds: '0x10'"), ("tap", "tap 12"), ("tap", "tap '#a' scroll: true"),
                                ("scrollTo", "scrollTo '#a' scrollFrame: 54")] {
            let text = message(command, line)
            XCTAssertTrue(text.contains("does not accept"), text)
            XCTAssertFalse(text.contains("quotes"), text)
        }
    }

    // MARK: - settle:

    func testSettleFalseReachesTheStepOnEveryBuilderThatTakesIt() throws {
        let lines: [(command: String, line: String)] = [
            ("scrollDown", "scrollDown settle: false"),
            ("swipe", "swipe .up settle: false"),
            ("scrollTo", "scrollTo '#x' settle: false"),
            ("tap", "tap '#x' settle: false"),
            ("tap", "tap x: 10 y: 20 settle: false"),
            ("type", "type '#f' 'abc' settle: false"),
            ("clearInput", "clearInput '#f' settle: false"),
            ("pressEnter", "pressEnter settle: false"),
            ("hideKeyboard", "hideKeyboard settle: false"),
            ("rotateTo", "rotateTo .landscape settle: false"),
            ("doubleTap", "doubleTap '#x' settle: false"),
            ("pinchOut", "pinchOut '#x' settle: false"),
            ("swipeBy", "swipeBy dxRatio: 0.1 dyRatio: 0.1 settle: false"),
            ("swipeElementToElement", "swipeElementToElement '#a' '#b' settle: false"),
            ("swipePointToPoint", "swipePointToPoint startX: 1 startY: 2 endX: 3 endY: 4 settle: false"),
            ("scrollToTop", "scrollToTop settle: false"),
        ]
        for (command, line) in lines {
            let raw = try resolve(command: command, line: line)
            let step = try MCPServer.batchStepBuilders[command]!.build(raw).step
            XCTAssertEqual(step.settle, false, line)
        }
    }

    func testSettleTrueOrOmittedLeavesNil() throws {
        let omitted = try resolve(command: "scrollToBottom", line: "scrollToBottom")
        XCTAssertNil(try MCPServer.batchStepBuilders["scrollToBottom"]!.build(omitted).step.settle)
        let explicit = try resolve(command: "swipe", line: "swipe .up settle: true")
        XCTAssertNil(try MCPServer.batchStepBuilders["swipe"]!.build(explicit).step.settle)
    }

    // MARK: - waitForSettle

    func testWaitForSettleLineCarriesEveryArgumentIntoTheStep() throws {
        let raw = try resolve(command: "waitForSettle",
                              line: "waitForSettle '#list' quietSeconds: 1.2 throwsException: false waitSeconds: 5")
        let step = try MCPServer.batchStepBuilders["waitForSettle"]!.build(raw).step
        XCTAssertEqual(step.action, "waitForSettle")
        XCTAssertEqual(step.locator, FTSelector.parse("#list").primary)
        XCTAssertEqual(step.quietSeconds, 1.2)
        XCTAssertEqual(step.throwsException, false)
        XCTAssertEqual(step.timeout, 5)
    }

    /// 省略した引数は nil のまま運ぶ(waitSeconds の既定は executor が tunables で解く)。`throwsException: true` は既定なので nil
    func testWaitForSettleOmittedArgumentsStayNil() throws {
        let bare = try MCPServer.batchStepBuilders["waitForSettle"]!
            .build(try resolve(command: "waitForSettle", line: "waitForSettle")).step
        XCTAssertNil(bare.locator)
        XCTAssertNil(bare.quietSeconds)
        XCTAssertNil(bare.throwsException)
        XCTAssertNil(bare.timeout)
        let explicitTrue = try MCPServer.batchStepBuilders["waitForSettle"]!
            .build(try resolve(command: "waitForSettle", line: "waitForSettle throwsException: true")).step
        XCTAssertNil(explicitTrue.throwsException)
    }

    /// quietSeconds の値域は表(`ArgumentBounds`)が持つ。リテラルで書く(定義元の定数を期待値に流用しない)
    func testQuietSecondsBoundIsOneTenthToFiveSeconds() {
        XCTAssertNotNil(ArgumentBounds.violation("quietSeconds", 0.05))
        XCTAssertNotNil(ArgumentBounds.violation("quietSeconds", 5.5))
        XCTAssertNil(ArgumentBounds.violation("quietSeconds", 0.1))
        XCTAssertNil(ArgumentBounds.violation("quietSeconds", 5))
    }

    // MARK: - 未知のラベル(シグネチャにも無い)は別の文言で弾く

    func testUnknownLabelIsRejectedWithADifferentMessage() {
        XCTAssertThrowsError(try resolve(command: "tap", line: "tap '#a' bogus: 1")) { error in
            let message = (error as? BatchStepResolver.ResolveError)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("\"bogus:\""), message)
            XCTAssertTrue(message.contains("has no"), message)
            XCTAssertFalse(message.contains("does not support"), message)
        }
    }

    // MARK: - coverage: ビルダを持つ全コマンドが「シグネチャから導出できる」か「明示表にある」

    func testEveryBatchBuilderCommandHasAResolvableArgSpec() {
        for command in MCPServer.batchStepBuilders.keys.sorted() {
            guard let info = DSLCommandIndex.all.first(where: { $0.name == command }) else {
                return XCTFail("\(command) はビルダを持つのに DSLCommandIndex に無い")
            }
            let forms = BatchArgSpecTable.forms(for: command, signature: info.signature)
            XCTAssertFalse(forms.isEmpty,
                           "\(command) はシグネチャ \"\(info.signature)\" から引数の形を導出できず、"
                            + "positionalOverrides にも無い — 明示表へ追加すること")
        }
    }

    /// 導出した位置引数(エイリアス適用後)は、必ずそのビルダの宣言キーに含まれる ——
    /// 名前が食い違うと「解決はできるが辞書キーが違ってビルダに無視される」という
    /// 一番気付きにくい壊れ方をする
    func testDerivedPositionalNamesAreAlwaysAmongTheBuilderDeclaredKeys() {
        for (command, builder) in MCPServer.batchStepBuilders {
            guard let info = DSLCommandIndex.all.first(where: { $0.name == command }) else { continue }
            for form in BatchArgSpecTable.forms(for: command, signature: info.signature) {
                for name in form.positional {
                    let dictKey = BatchArgSpecTable.dictKeyAliases[name] ?? name
                    XCTAssertTrue(builder.keys.contains(dictKey),
                                  "\(command): 位置引数 \"\(name)\" (dict key \"\(dictKey)\") が"
                                    + " 宣言キー \(builder.keys) に無い")
                }
            }
        }
    }

    // MARK: - 往復: ScenarioCodeGen が描く行(正形)を最小形へ変換してパーサへ戻し、同じ正形が再び出ること
    //
    // バッチ文法は最小形のみ(正形は受けない)なので、正形→最小形の機械変換を挟む。
    // このゲートが守るのは「executor/codegen が表せる全ステップがバッチ文法でも表せる」こと

    /// 正形 `tap("#a", holdSeconds: 1.5)` → 最小形 `tap '#a' holdSeconds: 1.5`。
    /// 引用符の中を守りながら、トップレベルの `(` `)` `,` を空白に・`"` を `'` に置き換える
    private func minimalForm(of canonical: String) -> String {
        var out = ""
        var inQuote = false
        var escaped = false
        for ch in canonical {
            if inQuote {
                if escaped { escaped = false; out.append(ch); continue }
                if ch == "\\" { escaped = true; out.append(ch); continue }
                if ch == "\"" { inQuote = false; out.append("'"); continue }
                out.append(ch)
                continue
            }
            switch ch {
            case "\"": inQuote = true; out.append("'")
            case "(", ")", ",": out.append(" ")
            default: out.append(ch)
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// 往復の見本。**`testEveryBatchExecutableCommandRoundTrips` が「ft_batch が実行できる
    /// コマンドを全部覆っているか」を等号で見る**ので、ビルダを足したらここへも1本足すこと
    private static func roundTripFixtures() -> [FlowStep] {
        let selA = FTSelector.parse("#a")
        let selB = FTSelector.parse("#b")
        func fallbacks(_ sel: FTSelector) -> [FlowLocator]? {
            sel.fallbacks.isEmpty ? nil : sel.fallbacks
        }
        return [
            FlowStep(action: "tap", locator: selA.primary, fallbacks: fallbacks(selA)),
            FlowStep(action: "tap", locator: selA.primary, fallbacks: fallbacks(selA), duration: 1.5),
            FlowStep(action: "tap", locator: selA.primary, fallbacks: fallbacks(selA), linkText: "利用規約"),
            // 探索(scroll: .down = 指は up)と操作系の waitSeconds(5 でも省かない = 操作系の既定は 5 ではない)
            FlowStep(action: "tap", locator: selA.primary, fallbacks: fallbacks(selA), direction: "up",
                     timeout: 5, maxSwipes: 5),
            FlowStep(action: "select", locator: selA.primary, fallbacks: fallbacks(selA), direction: "down",
                     maxSwipes: FlowStep.defaultMaxSwipes),
            FlowStep(action: "type", locator: selA.primary, fallbacks: fallbacks(selA), text: "hello",
                     direction: "left", timeout: 2, maxSwipes: 3),
            FlowStep(action: "clearInput", locator: selA.primary, fallbacks: fallbacks(selA), timeout: 1.5),
            FlowStep(action: "swipePointToPoint", duration: 0.3, x: 200, y: 550, toX: 200, toY: 250),
            FlowStep(action: "select", locator: selA.primary, fallbacks: fallbacks(selA)),
            FlowStep(action: "type", locator: selA.primary, fallbacks: fallbacks(selA), text: "hello"),
            FlowStep(action: "type", locator: nil, text: "hello"),  // フォーカス中の要素へ(セレクタ省略)
            FlowStep(action: "type", locator: selA.primary, fallbacks: fallbacks(selA), text: "hello",
                    replace: true),
            FlowStep(action: "pressEnter"),
            FlowStep(action: "hideKeyboard"),
            FlowStep(action: "clearInput", locator: selA.primary, fallbacks: fallbacks(selA)),
            FlowStep(action: "clearInput", locator: nil),
            FlowStep(action: "swipe", direction: "up"),
            FlowStep(action: "swipe", direction: "left"),
            FlowStep(action: "doubleTap", locator: selA.primary, fallbacks: fallbacks(selA)),
            FlowStep(action: "doubleTap", locator: nil),
            FlowStep(action: "setPickerValue", locator: selA.primary, fallbacks: fallbacks(selA), text: "19"),
            FlowStep(action: "setSliderValue", locator: selA.primary, fallbacks: fallbacks(selA), text: "75"),
            FlowStep(action: "pinchOut", locator: selA.primary, fallbacks: fallbacks(selA),
                    duration: 1.0, scale: 3.0),
            FlowStep(action: "pinchIn", locator: nil, scale: 0.3),
            FlowStep(action: "swipeBy", locator: selA.primary, fallbacks: fallbacks(selA),
                    duration: 2.0, dxRatio: 0.5, dyRatio: -0.2),
            FlowStep(action: "swipeElementToElement", locator: selA.primary,
                    fallbacks: fallbacks(selA), endLocator: selB.primary),
            FlowStep(action: "scrollTo", locator: selA.primary, fallbacks: fallbacks(selA),
                    direction: "down", maxSwipes: 3,
                    scrollFrame: FTSelector.parse("#list").primary),
            FlowStep(action: "scrollTo", locator: selA.primary, fallbacks: fallbacks(selA)),
            FlowStep(action: "rotateTo", direction: "landscape"),
            // scroll / scrollToEdge は**向きごとに DSL 名が違う**(scrollDown … scrollToLeftEdge)。
            // 名前の写像も往復で確かめたいので4方向とも置く
            FlowStep(action: "scroll", direction: "up",
                     scrollFrame: FTSelector.parse("#list").primary),
            FlowStep(action: "scroll", direction: "down", maxSwipes: 3),
            FlowStep(action: "scroll", direction: "left"),
            FlowStep(action: "scroll", direction: "right"),
            FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 12,
                     scrollFrame: FTSelector.parse("#list").primary),
            FlowStep(action: "scrollToEdge", direction: "down"),
            FlowStep(action: "scrollToEdge", direction: "left"),
            FlowStep(action: "scrollToEdge", direction: "right"),
            // DSL の既定を外す引数(省略 = 実行器の既定。外したときだけ行に出る)と余白の比率
            FlowStep(action: "tap", locator: selA.primary, fallbacks: fallbacks(selA), containerInference: false),
            FlowStep(action: "select", locator: selA.primary, fallbacks: fallbacks(selA), occlusionGuard: false),
            FlowStep(action: "scrollTo", locator: selA.primary, fallbacks: fallbacks(selA), containerInference: false,
                     scrollFrame: FTSelector.parse("#list").primary, startMarginRatio: 0.2, endMarginRatio: 0.3),
            FlowStep(action: "scroll", direction: "up", startMarginRatio: 0.25),
            FlowStep(action: "scrollToEdge", direction: "down", endMarginRatio: 0.1),
            FlowStep(action: "irregularHandler", locator: selA.primary, fallbacks: fallbacks(selA),
                     text: "OK||閉じる"),
            FlowStep(action: "irregularHandler", locator: selA.primary, fallbacks: fallbacks(selA), text: "OK||閉じる", maxSwipes: 3),
            FlowStep(action: "iosAlertHandler", text: "許可しない||拒否", expected: "*位置情報*||*location*"),
            FlowStep(action: "iosAlertHandler", text: "許可しない||拒否", expected: "*位置情報*||*location*", maxSwipes: 3),
            FlowStep(action: "waitForSettle"),
            FlowStep(action: "waitForSettle", locator: selA.primary, fallbacks: fallbacks(selA),
                     timeout: 5, quietSeconds: 1.2, throwsException: false),
        ]
    }

    /// **ft_batch が実行できるコマンドは全部シナリオ行へ書き戻せること**。
    /// 見本を並べるだけの往復テストでは、**ビルダを足しても見本を足さなければ黙って穴が空く**
    /// —— 実際 `scrollDown/Up/Left/Right` は実行できるのに codegen に `case "scroll"` が無く、
    /// `// (unsupported step: …)` へ落ちていた(2026-08-12 に発見)。等号で照合して、
    /// ビルダを足した人が見本も足さざるを得ないようにする
    func testEveryBatchExecutableCommandRoundTrips() {
        let rendered = Self.roundTripFixtures().compactMap { ScenarioCodeGen.command(for: $0) }
        let covered = Set(rendered.map { String($0.prefix(while: { $0 != "(" })) })
        XCTAssertEqual(covered, Set(MCPServer.batchStepBuilders.keys),
                       "ft_batch が実行できるコマンドと、往復の見本が食い違っている"
                       + "(見本を足すか、ScenarioCodeGen に描き方を足すこと)")
    }

    func testRoundTripThroughScenarioCodeGen() throws {
        for step in Self.roundTripFixtures() {
            guard let line = ScenarioCodeGen.command(for: step) else {
                return XCTFail("ScenarioCodeGen が \(step) を描けなかった(fixture 側の不備)")
            }
            let parsed = try BatchLineParser.parse(minimalForm(of: line))
            guard let info = DSLCommandIndex.all.first(where: { $0.name == parsed.name }) else {
                return XCTFail("\(line): \(parsed.name) が DSLCommandIndex に無い")
            }
            guard let builder = MCPServer.batchStepBuilders[parsed.name] else {
                return XCTFail("\(line): \(parsed.name) にビルダが無い")
            }
            let raw = try BatchStepResolver.resolve(command: parsed.name, signature: info.signature,
                                                    args: parsed.args, declaredKeys: builder.keys)
            let (rebuilt, _) = try builder.build(raw)
            let roundTripLine = ScenarioCodeGen.command(for: rebuilt)
            XCTAssertEqual(line, roundTripLine, "round trip mismatch for \(line)")
        }
    }

    /// DSL の既定を外す引数と余白の比率は、書き戻した行に出て、組み直した手順に同じ値で戻る。
    /// 往復の一致だけでは、書き戻しで消えた引数を両側から同じように落として緑のまま通る
    func testOptOutLabelsAndMarginsSurviveTheWriteBack() throws {
        let sel = FTSelector.parse("#a")
        let cases: [(FlowStep, String, (FlowStep) -> Bool)] = [
            (FlowStep(action: "tap", locator: sel.primary, containerInference: false),
             "containerInference: false", { $0.containerInference == false }),
            (FlowStep(action: "tap", locator: sel.primary, fastSwipe: false),
             "fastSwipe: false", { $0.fastSwipe == false }),
            (FlowStep(action: "scrollTo", locator: sel.primary, fastSwipe: false),
             "fastSwipe: false", { $0.fastSwipe == false }),
            (FlowStep(action: "select", locator: sel.primary, occlusionGuard: false),
             "visibility: .any", { $0.occlusionGuard == false }),
            (FlowStep(action: "scrollTo", locator: sel.primary, containerInference: false),
             "containerInference: false", { $0.containerInference == false }),
            (FlowStep(action: "scrollTo", locator: sel.primary, startMarginRatio: 0.2, endMarginRatio: 0.3),
             "startMarginRatio: 0.2, endMarginRatio: 0.3", { $0.startMarginRatio == 0.2 && $0.endMarginRatio == 0.3 }),
            (FlowStep(action: "scroll", direction: "up", startMarginRatio: 0.25),
             "startMarginRatio: 0.25", { $0.startMarginRatio == 0.25 }),
            (FlowStep(action: "scrollToEdge", direction: "down", endMarginRatio: 0.1),
             "endMarginRatio: 0.1", { $0.endMarginRatio == 0.1 }),
        ]
        for (step, label, holds) in cases {
            let line = try XCTUnwrap(ScenarioCodeGen.command(for: step), "\(step.action ?? "")")
            XCTAssertTrue(line.contains(label),
                          "\(line): \(label) が書き戻しで落ちた —— ScenarioCodeGen.command の該当コマンドの分岐に足す(通ったバッチはシナリオへ 1:1 で写せる契約)")
            let parsed = try BatchLineParser.parse(minimalForm(of: line))
            let info = try XCTUnwrap(DSLCommandIndex.all.first { $0.name == parsed.name })
            let builder = try XCTUnwrap(MCPServer.batchStepBuilders[parsed.name])
            let raw = try BatchStepResolver.resolve(command: parsed.name, signature: info.signature,
                                                    args: parsed.args, declaredKeys: builder.keys)
            XCTAssertTrue(holds(try builder.build(raw).step),
                          "\(line): ft_batch のビルダが \(label) を手順へ載せていない —— MCPServer.batchStepBuilders[\"\(parsed.name)\"] で FlowStep へ渡す")
        }
    }

    // MARK: - helper

    private func resolve(command: String, line: String) throws -> [String: Any] {
        let parsed = try BatchLineParser.parse(line)
        let info = DSLCommandIndex.all.first(where: { $0.name == command })!
        let builder = MCPServer.batchStepBuilders[command]!
        return try BatchStepResolver.resolve(command: command, signature: info.signature,
                                             args: parsed.args, declaredKeys: builder.keys)
    }
}
