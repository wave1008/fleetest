// 型を書かないラベル指定は画像に当てない(DR-270)。商品画像のラベルが商品名と同じで、木で先に来る画像を押していた
// (sut-ec-mobile の iOS)。画像しか持たないラベルも外し、見つからない文言で `.image&&…` を案内する。
// 否定フィルタの内側では外さない(`.image&&!X` の除外が効かなくなる)

import XCTest
@testable import FTCore

final class LabelSkipsImagesTests: XCTestCase {

    private func element(_ ref: Int, type: String, label: String?) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: Double(ref) * 40, width: 200, height: 30), depth: 1)
    }

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil,
                         screen: FTRect(x: 0, y: 0, width: 200, height: 600),
                         elements: elements, truncatedCount: 0)
    }

    private func pick(_ selector: String, _ elements: [ElementInfo]) -> ElementInfo? {
        LocatorResolver.match(FTSelector.parse(selector).primary, in: snapshot(elements))
    }

    private func count(_ selector: String, _ elements: [ElementInfo]) -> Int {
        LocatorResolver.candidates(FTSelector.parse(selector).primary, elements: elements)?.count ?? 0
    }

    /// **本題**: 木で先に来る同名の画像ではなく、文字を選ぶ
    func testBareLabelPicksTextOverEarlierImage() {
        let elements = [element(1, type: "image", label: "腕時計"),
                        element(2, type: "staticText", label: "腕時計")]
        XCTAssertEqual(pick("腕時計", elements)?.ref, 2, "画像に当たった")
        XCTAssertEqual(count("腕時計", elements), 1, "数える用途にも画像が入った")
    }

    /// 部分一致・正規表現もラベル指定なので同じ
    func testPartialAndRegexLabelsSkipImages() {
        let elements = [element(1, type: "image", label: "腕時計 A"),
                        element(2, type: "staticText", label: "腕時計 A")]
        XCTAssertEqual(pick("*腕時計*", elements)?.ref, 2)
        XCTAssertEqual(pick("textMatches=^腕時計", elements)?.ref, 2)
    }

    /// 画像しか持たないラベルは当たらない(常に外す = ユーザー決定)。型を書けば当たる
    func testImageOnlyLabelNeedsExplicitType() {
        let elements = [element(1, type: "image", label: "その他のオプション")]
        XCTAssertNil(pick("その他のオプション", elements))
        XCTAssertEqual(pick(".image&&その他のオプション", elements)?.ref, 1)
    }

    /// 見つからない文言は `.image&&…` を案内する。文字が在る(= 当たる)ときと、画像も無いときは黙る
    func testHintNamesTheTypedImageSelector() {
        let imageOnly = [element(1, type: "image", label: "情報")]
        let hint = LocatorResolver.imageLabelHint(for: FTSelector.parse("情報").primary, in: imageOnly)
        XCTAssertTrue(hint?.contains("\".image&&情報\"") == true, String(describing: hint))
        XCTAssertNil(LocatorResolver.imageLabelHint(for: FTSelector.parse(".image&&情報").primary, in: imageOnly))
        XCTAssertNil(LocatorResolver.imageLabelHint(for: FTSelector.parse("別").primary, in: imageOnly))
        XCTAssertNil(LocatorResolver.imageLabelHint(for: FTSelector.parse("#情報").primary, in: imageOnly))
    }

    /// 記法として読まれるラベルは案内でも `=` で逃がす(素の `.image&&#タグ` は id の指定になる)
    func testHintEscapesLabelsThatReadAsSyntax() {
        let imageOnly = [element(1, type: "image", label: "#タグ")]
        let hint = LocatorResolver.imageLabelHint(for: FTSelector.parse("=#タグ").primary, in: imageOnly)
        XCTAssertTrue(hint?.contains("\".image&&text=#タグ\"") == true, String(describing: hint))
        XCTAssertEqual(pick(".image&&text=#タグ", imageOnly)?.ref, 1, "案内どおりに書いても当たらない")
    }

    /// 案内の形は元の行の照合の形を保つ(部分一致の行に完全一致の形を示さない)。示した形は画像に当たる
    func testHintKeepsThePartialMatchOfTheLine() {
        let imageOnly = [element(1, type: "image", label: "その他のオプション")]
        let written = LocatorResolver.typedImageSelector(for: FTSelector.parse("*オプション*").primary)
        XCTAssertNotNil(written)
        XCTAssertEqual(written.flatMap { pick($0, imageOnly)?.ref }, 1, String(describing: written))
        let hint = LocatorResolver.imageLabelHint(for: FTSelector.parse("*オプション*").primary, in: imageOnly)
        XCTAssertTrue(hint?.contains("\"\(written ?? "")\"") == true, String(describing: hint))
    }

    /// 逃がしても節が割れるラベル(`&&` を含む)には貼っても当たらない形を示さず、型を書けとだけ言う
    func testHintDoesNotShowAFormThatSplitsTheLabel() {
        let label = "A&&B"
        let locator = FlowLocator(label: label)
        XCTAssertNil(LocatorResolver.typedImageSelector(for: locator))
        let imageOnly = [element(1, type: "image", label: label)]
        let hint = LocatorResolver.imageLabelHint(for: locator, in: imageOnly)
        XCTAssertTrue(hint?.contains("add its type (.image)") == true, String(describing: hint))
        XCTAssertFalse(hint?.contains(".image&&") == true, String(describing: hint))
    }

    /// 文字が当たる(外れた理由が画像ではない = 序数・相対・スコープ)ときは画像の案内を出さない
    func testHintStaysQuietWhenTheTextIsThere() {
        let elements = [element(1, type: "image", label: "腕時計"),
                        element(2, type: "staticText", label: "腕時計")]
        XCTAssertNil(LocatorResolver.imageLabelHint(for: FTSelector.parse("text=腕時計&&pos=2").primary, in: elements))
    }

    /// 下書き・書き戻しの組み立ても同じ規則: 同じラベルの画像があっても文字には素のラベルを勧め、画像には型付きを勧める
    func testSelectorNamingFollowsTheRule() {
        let elements = [element(1, type: "image", label: "腕時計"),
                        element(2, type: "staticText", label: "腕時計"),
                        element(3, type: "image", label: "情報")]
        let snap = snapshot(elements)
        let naming = SelectorNaming(snap)
        XCTAssertEqual(naming.selector(for: elements[1], in: snap), "腕時計")
        XCTAssertEqual(naming.selector(for: elements[0], in: snap), ".image&&腕時計")
        XCTAssertEqual(naming.selector(for: elements[2], in: snap), ".image&&情報")
    }

    /// 画像を相対セレクタの基準にするときは型込みの囲み(`<.image&&…>`)で名指す(素のラベルは画像に当たらない)
    func testImageAnchorIsWrittenWithItsType() {
        let elements = [
            ElementInfo(ref: 1, type: "image", identifier: nil, label: "電車", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 100, width: 40, height: 40), depth: 1),
            ElementInfo(ref: 2, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 150, y: 100, width: 40, height: 40), depth: 1),
        ]
        let snap = snapshot(elements)
        let picked = SelectorNaming(snap).selector(for: elements[1], in: snap)
        XCTAssertEqual(picked, ".image&&電車:right(.other)")
        XCTAssertEqual(picked.flatMap { pick($0, elements)?.ref }, 2)
    }

    /// 否定フィルタの内側では外さない: `.image&&!X` は X の画像を除外できる
    func testNegatedLabelStillExcludesImages() {
        let elements = [element(1, type: "image", label: "広告"),
                        element(2, type: "image", label: "商品")]
        XCTAssertEqual(pick(".image&&!広告", elements)?.ref, 2)
        XCTAssertEqual(count(".image&&!広告", elements), 1)
    }

    /// ラベルを使わない指定(型だけ・id)は画像を外さない
    func testNonLabelSelectorsStillReachImages() {
        let elements = [element(1, type: "image", label: "写真")]
        XCTAssertEqual(pick(".image", elements)?.ref, 1)
    }
}
