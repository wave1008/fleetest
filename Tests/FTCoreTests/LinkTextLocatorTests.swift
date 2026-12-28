import CoreGraphics
import CoreText
import XCTest
@testable import FTCore

final class LinkTextLocatorTests: XCTestCase {

    private func element(ref: Int, depth: Int, label: String?, frame: FTRect,
                         value: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: value,
                    placeholder: nil, enabled: true, frame: frame, depth: depth)
    }

    // MARK: - 木

    func testTreePointPicksTheMatchingDescendantCentre() throws {
        let paragraph = element(ref: 1, depth: 1, label: "同意する 利用規約 と",
                                frame: FTRect(x: 0, y: 100, width: 300, height: 40))
        let link = element(ref: 2, depth: 2, label: "利用規約", frame: FTRect(x: 100, y: 100, width: 60, height: 20))
        let point = try XCTUnwrap(LinkTextLocator.treePoint(linkText: "利用規約", element: paragraph,
                                                            in: [paragraph, link]))
        XCTAssertEqual(point.x, 130)
        XCTAssertEqual(point.y, 110)
        XCTAssertEqual(point.source, .tree)
    }

    func testTreePointIgnoresNonDescendantsAndTheElementItself() {
        let paragraph = element(ref: 1, depth: 1, label: "利用規約", frame: FTRect(x: 0, y: 0, width: 300, height: 40))
        // 兄弟(depth が同じ)は子孫ではない
        let sibling = element(ref: 2, depth: 1, label: "利用規約", frame: FTRect(x: 0, y: 50, width: 60, height: 20))
        XCTAssertNil(LinkTextLocator.treePoint(linkText: "利用規約", element: paragraph, in: [paragraph, sibling]))
    }

    func testTreePointSkipsCollapsedFramesAndPrefersTreeOrder() throws {
        let parent = element(ref: 1, depth: 1, label: nil, frame: FTRect(x: 0, y: 0, width: 300, height: 40))
        let collapsed = element(ref: 2, depth: 2, label: "規約", frame: FTRect(x: 0, y: 0, width: 0, height: 0))
        let real = element(ref: 3, depth: 2, label: nil, frame: FTRect(x: 10, y: 10, width: 20, height: 10), value: "規約")
        let point = try XCTUnwrap(LinkTextLocator.treePoint(linkText: "規約", element: parent,
                                                            in: [parent, collapsed, real]))
        XCTAssertEqual(point.x, 20)
        XCTAssertEqual(point.y, 15)
    }

    /// 文の部分(太字・大きさの違う語)が先に並んでいても、リンクのほうを押す。部分しか無ければ部分
    func testTreeChildPrefersTheLinkOverASentencePart() {
        func item(_ ref: Int, _ type: String, _ label: String, depth: Int, x: Double, part: Bool? = nil) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: x, y: 0, width: 60, height: 20), depth: depth, web: true)
            e.sentencePart = part
            return e
        }
        let sentence = item(1, "staticText", "利用規約(必読)は利用規約を参照", depth: 1, x: 0)
        let part = item(2, "staticText", "利用規約", depth: 2, x: 0, part: true)
        let link = item(3, "link", "利用規約", depth: 2, x: 120)
        XCTAssertEqual(LinkTextLocator.treeChild(linkText: "利用規約", element: sentence, in: [sentence, part, link])?.ref, 3)
        XCTAssertEqual(LinkTextLocator.treeChild(linkText: "利用規約", element: sentence, in: [sentence, part])?.ref, 2)
    }

    func testTreePointRequiresAWholeLabelMatch() {
        let parent = element(ref: 1, depth: 1, label: nil, frame: FTRect(x: 0, y: 0, width: 300, height: 40))
        let child = element(ref: 2, depth: 2, label: "利用規約に同意", frame: FTRect(x: 0, y: 0, width: 50, height: 20))
        XCTAssertNil(LinkTextLocator.treePoint(linkText: "利用規約", element: parent, in: [parent, child]))
    }

    // MARK: - 位置の写像(純粋関数)

    /// Vision は原点が左下。クロップ (100,200,200x100) px の右上 1/4 の中心 → 画像 px (250, 225) → 3x 端末で /3
    func testScreenPointMapsACropNormalizedBoxToScreenPoints() throws {
        let p = try XCTUnwrap(LinkTextLocator.screenPoint(
            normalizedBox: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
            crop: CGRect(x: 100, y: 200, width: 200, height: 100),
            imageWidth: 1200, imageHeight: 2400, screen: FTRect(x: 0, y: 0, width: 400, height: 800)))
        XCTAssertEqual(p.x, 250.0 / 3, accuracy: 0.001)
        XCTAssertEqual(p.y, 225.0 / 3, accuracy: 0.001)
    }

    /// Android は screen が px = 画像と同じ系なので倍率 1
    func testScreenPointIsIdentityScaleWhenScreenIsInPixels() throws {
        let p = try XCTUnwrap(LinkTextLocator.screenPoint(
            normalizedBox: CGRect(x: 0, y: 0, width: 1, height: 1),
            crop: CGRect(x: 10, y: 20, width: 100, height: 40),
            imageWidth: 1080, imageHeight: 2400, screen: FTRect(x: 0, y: 0, width: 1080, height: 2400)))
        XCTAssertEqual(p.x, 60, accuracy: 0.001)
        XCTAssertEqual(p.y, 40, accuracy: 0.001)
    }

    func testScreenPointRejectsDegenerateInput() {
        XCTAssertNil(LinkTextLocator.screenPoint(normalizedBox: .zero, crop: .zero,
                                                 imageWidth: 100, imageHeight: 100,
                                                 screen: FTRect(x: 0, y: 0, width: 100, height: 100)))
    }

    func testRangeFindsTheLinkInOriginalText() throws {
        let text = "Please accept the Terms of Service today"
        let range = try XCTUnwrap(LinkTextLocator.range(of: "terms of service", in: text))
        XCTAssertEqual(String(text[range]), "Terms of Service")
        XCTAssertNil(LinkTextLocator.range(of: "Privacy", in: text))
        XCTAssertNil(LinkTextLocator.range(of: "", in: text))
    }

    // MARK: - OCR(実際の Vision。描いた文字の位置へ当たること)

    private func renderedLine(_ text: String, width: Int, height: Int) throws -> Data {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ])
        ctx.textPosition = CGPoint(x: 10, y: 20)
        CTLineDraw(CTLineCreateWithAttributedString(attributed), ctx)
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testLocateLinkFindsTheRightWordInARenderedLine() async throws {
        let png = try renderedLine("Please accept the Terms of Service today", width: 640, height: 60)
        let screen = FTRect(x: 0, y: 0, width: 640, height: 60)
        let located = await RegionText.locateLink(linkText: "Terms of Service", pngData: png,
                                                  frame: screen, screen: screen)
        let result = try XCTUnwrap(located)
        let point = try XCTUnwrap(result.point, "OCR read: \(result.lines)")
        // 「Terms of Service」は行のほぼ中央(Helvetica 28pt で x = 約 230..400)
        XCTAssertGreaterThan(point.x, 220)
        XCTAssertLessThan(point.x, 420)
        XCTAssertGreaterThan(point.y, 10)
        XCTAssertLessThan(point.y, 50)
        // 行頭の語はもっと左 = 位置が語ごとに違う(要素の中心へ落ちていない)
        let head = await RegionText.locateLink(linkText: "Please", pngData: png, frame: screen, screen: screen)
        let headPoint = try XCTUnwrap(head?.point)
        XCTAssertLessThan(headPoint.x, 100)
    }

    func testLocateLinkReportsWhatItReadWhenTheTextIsAbsent() async throws {
        let png = try renderedLine("Please accept the Terms of Service today", width: 640, height: 60)
        let screen = FTRect(x: 0, y: 0, width: 640, height: 60)
        let located = await RegionText.locateLink(linkText: "Privacy Policy", pngData: png,
                                                  frame: screen, screen: screen)
        let result = try XCTUnwrap(located)
        XCTAssertNil(result.point)
        XCTAssertFalse(result.lines.isEmpty)
    }

    /// タブレットの幅いっぱいの段落(Pixel Tablet の E2EY-Android「文中リンク」の実物)。全体を渡すと Vision が1行も読めず、
    /// 文字の在る範囲へ切り直して読む。位置は切り直した矩形でなく画面の座標で返す
    func testLocateLinkRereadsTheTextRegionOfAVeryWideParagraph() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/LinkTextCrops/wide-paragraph.png")
        let png = try Data(contentsOf: url)
        let screen = FTRect(x: 0, y: 0, width: 2560, height: 60)
        let located = await RegionText.locateLink(linkText: "利用規約", pngData: png,
                                                  frame: FTRect(x: 32, y: 9, width: 2496, height: 42), screen: screen)
        let result = try XCTUnwrap(located)
        let point = try XCTUnwrap(result.point, "OCR read: \(result.lines)")
        XCTAssertEqual(point.x, 228, accuracy: 30)
        XCTAssertEqual(point.y, 30, accuracy: 15)
    }

    /// 文字の検出は行頭の `@` を矩形に含めない。余白が狭いと `@` が半分に切れて `Dalice` と読み、見つからなくなる
    func testLocateLinkKeepsTheFirstGlyphTheDetectorDrops() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/LinkTextCrops/wide-mention.png")
        let png = try Data(contentsOf: url)
        let located = await RegionText.locateLink(linkText: "@alice", pngData: png,
                                                  frame: FTRect(x: 32, y: 10, width: 2496, height: 40),
                                                  screen: FTRect(x: 0, y: 0, width: 2560, height: 60),
                                                  elementTexts: ["@alice さんが https://example.com/a を共有しました"])
        let result = try XCTUnwrap(located)
        let point = try XCTUnwrap(result.point, "OCR read: \(result.lines)")
        XCTAssertEqual(point.x, 74, accuracy: 25)
    }

    // MARK: - linkText が nil なら従来どおり

    func testFlowStepWithoutLinkTextKeepsCodeGenUnchanged() {
        let step = FlowStep(action: "tap", locator: FTSelector.parse("#a").primary)
        XCTAssertNil(step.linkText)
        XCTAssertEqual(ScenarioCodeGen.command(for: step), "tap(\"#a\")")
        var withLink = step
        withLink.linkText = "利用規約"
        XCTAssertEqual(ScenarioCodeGen.command(for: withLink), "tap(\"#a\", linkText: \"利用規約\")")
    }

    /// 割り込みの宣言(ft_batch の `irregularHandler`)。dismiss が detect と同じなら省いた形(DSL の既定)、
    /// 違えば `dismiss:` 付き(書いたままの代替 `||` も落とさない)
    func testIrregularHandlerDeclarationRendersAsTheDSLLine() {
        let same = FlowStep(action: "irregularHandler", locator: FlowLocator(label: "閉じる"), text: "閉じる")
        XCTAssertEqual(ScenarioCodeGen.command(for: same), "irregularHandler(\"閉じる\")")
        let other = FlowStep(action: "irregularHandler", locator: FlowLocator(label: "お知らせ"), text: "OK||閉じる")
        XCTAssertEqual(ScenarioCodeGen.command(for: other), "irregularHandler(\"お知らせ\", dismiss: \"OK||閉じる\")")
    }

    /// 読みと要素のテキストの突き合わせは全角・半角(NFKC)と空白・改行の違いを吸う。前の画面の文字が混ざる・途中で切れた読みは一致しない
    func testReadMatchesElementNormalizesWidthAndSpaces() {
        XCTAssertTrue(LinkTextLocator.readMatchesElement(lines: ["お知らせ：詳細はこちら"], elementTexts: ["お知らせ: 詳細はこちら"]))
        XCTAssertTrue(LinkTextLocator.readMatchesElement(lines: ["続行すると利用規約と", "されます。"], elementTexts: ["続行すると利用規約とされます。"]))
        XCTAssertFalse(LinkTextLocator.readMatchesElement(lines: ["スクロール", "続行すると利用規約と", "されます。"],
                                                          elementTexts: ["続行すると利用規約とされます。"]))
        XCTAssertFalse(LinkTextLocator.readMatchesElement(lines: ["@alice さんが https://exampl"],
                                                          elementTexts: ["@alice さんが https://example.com/a を共有しました"]))
        XCTAssertTrue(LinkTextLocator.readMatchesElement(lines: ["anything"], elementTexts: []), "材料が無ければ撮り直さない")
    }

    /// OCR の無い機械の inapp-boost で、XCUITest の木の同じ要素を引く(id が一意ならそれ・無ければ枠とラベルが一致する唯一の要素)
    func testSameElementInTheXCUITestTree() {
        func el(_ ref: Int, _ id: String?, _ label: String?, _ f: FTRect) -> ElementInfo {
            ElementInfo(ref: ref, type: "staticText", identifier: id, label: label, value: nil, placeholder: nil, enabled: true, frame: f, depth: 1)
        }
        let row = el(3, "txt_terms", "利用規約に同意", FTRect(x: 16, y: 260, width: 370, height: 40))
        let tree = [el(10, "txt_terms", "利用規約に同意", FTRect(x: 16, y: 260, width: 370, height: 40)),
                    el(11, nil, "利用規約", FTRect(x: 140, y: 270, width: 60, height: 20))]
        XCTAssertEqual(ElementCorrespondence.sameElement(row, in: tree)?.ref, 10)
        XCTAssertNil(ElementCorrespondence.sameElement(row, in: tree + [el(12, "txt_terms", "x", FTRect(x: 0, y: 0, width: 1, height: 1))]), "id が一意でなければ引かない")
        let noID = el(4, nil, "本文", FTRect(x: 16, y: 400, width: 370, height: 40))
        XCTAssertEqual(ElementCorrespondence.sameElement(noID, in: [el(20, nil, "本文", FTRect(x: 16.5, y: 400, width: 370, height: 40))])?.ref, 20)
        XCTAssertNil(ElementCorrespondence.sameElement(noID, in: [el(20, nil, "別", FTRect(x: 16, y: 400, width: 370, height: 40))]), "ラベルが違えば引かない")
    }

    // MARK: - uncoveredPoint(折り返したリンクの外接矩形から段落の他の片を引いた残り。Flutter の iOS で測った枠)

    private func span(_ ref: Int, _ label: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, depth: Int = 9) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: depth)
    }

    /// 前後の片が2行目の後ろと1行目の前を占める形: 1行目の、前の片の後ろの片(上端に接する)の左端から1行の高さぶんの中心
    func testUncoveredPointOfAWrappedLinkIsOnItsFirstLine() {
        let post = span(10, "", 16, 329, 370, 74, depth: 8)
        let link = span(13, "https://example.com/a", 12, 328, 266, 77)
        let tree = [post, span(11, "@alice", 12, 328, 88, 40), span(12, " さんが ", 91, 328, 101, 40), link,
                    span(14, " を共有しました", 194, 365, 194, 40)]
        let p = LinkTextLocator.uncoveredPoint(of: link, paragraph: post, in: tree, scale: 1)
        XCTAssertEqual(p.map { [$0.x, $0.y] }, [210.5, 346.5])
    }

    /// 次の片が折り返して2行目を丸ごと覆う形(「プライバシーポリシー」): 1行目の後ろの片の中心
    func testUncoveredPointWhenTheNextSpanAlsoWraps() {
        let terms = span(4, "", 16, 197, 370, 108, depth: 8)
        let link = span(8, "プライバシーポリシー", 12, 198, 363, 70)
        let tree = [terms, span(5, "続行すると", 12, 198, 136, 34), span(6, "利用規約", 139, 198, 111, 34), span(7, "と", 241, 198, 34, 34),
                    link, span(9, "に同意したものとみなされます。", 12, 234, 365, 70)]
        let p = LinkTextLocator.uncoveredPoint(of: link, paragraph: terms, in: tree, scale: 1)
        XCTAssertEqual(p.map { [$0.x, $0.y] }, [292, 215])
    }

    /// Android の Flutter(px・倍率 3)で測った枠: 中心 (616.5, 664.5) は2行の境目。1行目の「と」の後ろ・「 さんが 」の後ろを押す
    func testAndroidWrappedPointIsOnTheFirstLineInPixels() {
        let terms = span(1, "", 48, 555, 1184, 324, depth: 8), link = span(5, "プライバシーポリシー", 36, 543, 1161, 243)
        let tree = [terms, span(2, "続行すると", 36, 543, 405, 135), span(3, "利用規約", 414, 543, 330, 135), span(4, "と", 717, 543, 102, 135),
                    link, span(6, "に同意したものとみなされます。", 36, 651, 1161, 243)]
        XCTAssertEqual(LinkTextLocator.androidWrappedPoint(of: link, paragraph: terms, in: tree, scale: 3).map { [$0.x, $0.y] }, [873, 597])
        let post = span(1, "", 48, 951, 1184, 228, depth: 8), url = span(4, "https://example.com/a", 36, 954, 768, 228)
        let postTree = [post, span(2, "@alice", 36, 954, 255, 114), span(3, " さんが ", 264, 939, 291, 135), url, span(5, " を共有しました", 567, 1050, 576, 135)]
        let p = LinkTextLocator.androidWrappedPoint(of: url, paragraph: post, in: postTree, scale: 3)
        XCTAssertEqual(p?.x ?? 0, 603, accuracy: 20)
        XCTAssertEqual(p?.y ?? 0, 1002, accuracy: 20)
        XCTAssertNil(LinkTextLocator.androidWrappedPoint(of: span(9, "こちら", 627, 1281, 252, 60), paragraph: terms, in: tree, scale: 3), "1行のリンクは中心のまま")
    }

    /// 行頭の太字(文の部分)は、地の文が木に出ている証拠にしない(間の「お申し込み前に」は載らず、そこを押してしまう)
    func testUncoveredPointIgnoresSentenceParts() {
        let para = span(1, "ご注意お申し込み前に取消料の一覧をご確認ください", 0, 0, 300, 48, depth: 8)
        var bold = span(2, "ご注意", 0, 0, 48, 24)
        let link = span(3, "取消料の一覧を", 0, 0, 300, 48)
        XCTAssertNotNil(LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: [para, bold, link], scale: 1))
        bold.sentencePart = true
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: [para, bold, link], scale: 1))
        XCTAssertNil(LinkTextLocator.androidWrappedPoint(of: link, paragraph: para, in: [para, bold, link], scale: 1))
    }

    /// 段落の最後のリンク(後ろに片が無い): 最後の行の帯(字の後ろの空白を含む)は使わず、1行目の前の片の後ろ
    func testUncoveredPointIgnoresTheLastLineBandWhenNothingFollowsTheLink() {
        let para = span(1, "", 12, 198, 365, 70, depth: 8)
        let link = span(3, "https://example.com/long/a", 12, 198, 365, 70)
        let p = LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: [para, span(2, "詳しくは ", 12, 198, 100, 34), link], scale: 1)
        XCTAssertEqual(p.map { [$0.x, $0.y] }, [129, 215])
    }

    /// 2行目の途中から始まるリンク: 前の行の片が上端に 3pt 重なっても(床より薄い)引かず、リンクの1行目の前の片の後ろを選ぶ
    func testUncoveredPointIgnoresThinOverlapsFromTheLineAbove() {
        let para = span(1, "", 12, 328, 366, 114, depth: 8)
        let link = span(3, "https://example.com/a", 12, 365, 366, 77)
        let tree = [para, span(2, "@alice さんが今日", 12, 328, 366, 40), span(4, "共有: ", 12, 365, 150, 40), link,
                    span(5, " を共有しました", 100, 402, 288, 40)]
        let p = LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: tree, scale: 1)
        XCTAssertEqual(p.map { [$0.x, $0.y] }, [180.5, 383.5])
    }

    /// リンクだけを子に出す木(地の文「続行すると」「と」が木に無い): 1行目の片の左が隙間なく埋まらない = 地の文を押しうるので nil(中心)
    func testUncoveredPointIsNilWhenThePlainTextIsNotInTheTree() {
        let terms = span(4, "", 16, 197, 370, 108, depth: 8)
        let link = span(8, "プライバシーポリシー", 12, 198, 363, 70)
        let tree = [terms, span(6, "利用規約", 139, 198, 111, 34), link]
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: link, paragraph: terms, in: tree, scale: 1))
    }

    /// リンクだけを子に出す木: 直前の片がリンク(地の文「と」が木に無い)・リンクが行の始まりで段落に地の文の片が無い = nil(中心)
    func testUncoveredPointNeedsPlainTextInTheTree() {
        func link(_ ref: Int, _ label: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "link", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: w, height: h), depth: 9)
        }
        let para = span(1, "", 12, 198, 366, 108, depth: 8)
        let privacy = link(3, "プライバシーポリシー", 12, 198, 363, 70)
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: privacy, paragraph: para,
                                                    in: [para, link(2, "利用規約", 12, 198, 111, 34), privacy], scale: 1))
        let first = link(4, "privacy policy that wraps", 12, 198, 363, 70)
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: first, paragraph: para,
                                                    in: [para, first, link(5, "terms", 200, 234, 80, 34)], scale: 1))
        // 同じ形でも地の文の片が木にあれば、行の始まりのリンクの1行目
        XCTAssertNotNil(LinkTextLocator.uncoveredPoint(of: first, paragraph: para,
                                                       in: [para, first, span(6, " and ", 120, 234, 80, 34)], scale: 1))
    }

    /// 枠に掛かる片が無い(リンクだけの段落)・残りが床(8pt)より薄い・子を丸ごと含む入れ物は引かない = nil(呼び手は中心)
    func testUncoveredPointIsNilWithoutOverlappingSpansOrWithOnlyThinRemains() {
        let para = span(1, "", 0, 100, 400, 80, depth: 8)
        let link = span(2, "link", 10, 100, 300, 60)
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: [para, link], scale: 1))
        let wrapper = span(3, "", 0, 100, 400, 70)
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: [para, wrapper, link], scale: 1))
        let almostAll = span(4, "rest", 10, 100, 300, 53)
        XCTAssertNil(LinkTextLocator.uncoveredPoint(of: link, paragraph: para, in: [para, link, almostAll], scale: 1))
    }

    // MARK: - 行を跨いだ一致

    private func line(_ text: String, top: Double) -> (text: String, box: CGRect) {
        (text, CGRect(x: 0, y: top - 0.05, width: 1, height: 0.05))
    }

    /// 実機の OCR の読み(E2EY-CMP・accessibility): 「プライバシーポリシ」「ーに同意…」に割れる。片は 8 字と 1 字 → 1行目側
    func testCrossLineMatchPicksTheLongerPieceOfASplitWord() throws {
        let lines = [line("続行すると利用規約とプライバシーポリシ", top: 0.9), line("ーに同意したものとみなされます。", top: 0.84)]
        let m = try XCTUnwrap(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: lines))
        XCTAssertEqual(m.lineIndex, 0)
        XCTAssertEqual(m.utf16Range, 10..<19)
    }

    func testCrossLineMatchPrefersTheSecondLineWhenItHoldsMore() throws {
        let lines = [line("同意する プ", top: 0.9), line("ライバシーポリシーに", top: 0.84)]
        let m = try XCTUnwrap(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: lines))
        XCTAssertEqual(m.lineIndex, 1)
        XCTAssertEqual(m.utf16Range, 0..<9)
    }

    /// 並びは問わず(下の行が先に来ても)上から下へ並べ直し、欧文は空白1つで繋ぐ
    func testCrossLineMatchSortsLinesAndJoinsLatinWithASpace() throws {
        let lines = [line("world is", top: 0.84), line("say hello", top: 0.9)]
        let m = try XCTUnwrap(LinkTextLocator.crossLineMatch(of: "hello world", lines: lines))
        XCTAssertEqual(m.lineIndex, 1)
        XCTAssertEqual(m.utf16Range, 4..<9)
    }

    /// 反例: 別の段落の行末と次の段落の行頭が語を作る形(行間が行の高さより大きい)は繋がない
    func testCrossLineMatchDoesNotJoinLinesOfDifferentParagraphs() {
        let lines = [line("…プライバシーポリシ", top: 0.9), line("ーに同意", top: 0.6)]
        XCTAssertNil(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: lines))
    }

    /// 1行に収まる一致は1行ずつの探索の仕事(ここでは拾わない)
    func testCrossLineMatchIgnoresAMatchInsideOneLine() {
        let lines = [line("利用規約とプライバシーポリシー", top: 0.9), line("に同意", top: 0.84)]
        XCTAssertNil(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: lines))
    }

    func testCrossLineMatchReturnsNilWhenTheWordIsNotThere() {
        XCTAssertNil(LinkTextLocator.crossLineMatch(of: "存在しない", lines: [line("あいう", top: 0.9), line("えお", top: 0.84)]))
    }

    /// 反例: 横並びの2片(縦に重なる・横の範囲が重ならない)は折り返しではないので繋がない
    func testCrossLineMatchDoesNotJoinSideBySideFragments() {
        let left: (text: String, box: CGRect) = ("プライバシーポリシ", CGRect(x: 0, y: 0.85, width: 0.4, height: 0.05))
        let right: (text: String, box: CGRect) = ("ーに同意", CGRect(x: 0.5, y: 0.85, width: 0.4, height: 0.05))
        XCTAssertNil(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: [left, right]))
    }

    /// 反例: 箱の取れない行(`.zero`)は位置が言えないので、どちらの側でも繋がない
    func testCrossLineMatchDoesNotJoinLinesWithoutABox() {
        let a: (text: String, box: CGRect) = ("プライバシーポリシ", .zero)
        let b: (text: String, box: CGRect) = ("ーに同意", .zero)
        XCTAssertNil(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: [a, b]))
        let boxed = line("ーに同意", top: 0.84)
        XCTAssertNil(LinkTextLocator.crossLineMatch(of: "プライバシーポリシー", lines: [a, boxed]))
    }
}
