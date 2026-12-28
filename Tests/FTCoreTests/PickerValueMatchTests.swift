// ピッカーのホイールの値の照合(`PickerValueMatch`)。境界: ゼロ埋め・単位つき・英語の言い回し・数字で始まらない値・空。

import XCTest
@testable import FTCore

final class PickerValueMatchTests: XCTestCase {

    func testDigitsOfTheDeviceLanguageAreComparedAsNumbers() {
        XCTAssertTrue(PickerValueMatch.matches(current: "٧", wanted: "7"))
        XCTAssertTrue(PickerValueMatch.matches(current: "٠١", wanted: "1"))
        XCTAssertFalse(PickerValueMatch.matches(current: "٨", wanted: "7"))
        XCTAssertEqual(PickerValueMatch.androidDirection(current: "٥", wanted: "7"), .forward)
    }

    func testMatchesExactTextAndLeadingInteger() {
        XCTAssertTrue(PickerValueMatch.matches(current: "09", wanted: "09"))
        XCTAssertTrue(PickerValueMatch.matches(current: "07", wanted: "7"))
        XCTAssertTrue(PickerValueMatch.matches(current: "7", wanted: "07"), "数字だけの指定は数値で比べる")
        XCTAssertTrue(PickerValueMatch.matches(current: "14時", wanted: "14"))
        XCTAssertTrue(PickerValueMatch.matches(current: "9 o’clock", wanted: "9"))
        XCTAssertTrue(PickerValueMatch.matches(current: "30 minutes", wanted: "30"))
        XCTAssertTrue(PickerValueMatch.matches(current: "30 minutes", wanted: "30 minutes"))
    }

    func testDoesNotMatchPartialOrRoundedValues() {
        XCTAssertFalse(PickerValueMatch.matches(current: "19時", wanted: "1"), "部分一致はしない")
        XCTAssertFalse(PickerValueMatch.matches(current: "19時", wanted: "9"))
        XCTAssertFalse(PickerValueMatch.matches(current: "30 minutes", wanted: "3"))
        XCTAssertFalse(PickerValueMatch.matches(current: "January", wanted: "Jan"), "数字でない指定は完全一致だけ")
        XCTAssertFalse(PickerValueMatch.matches(current: "AM", wanted: "9"), "数字で始まらない値は数値照合に乗らない")
        XCTAssertFalse(PickerValueMatch.matches(current: "9", wanted: "AM"))
    }

    func testEmptyNeverMatches() {
        XCTAssertFalse(PickerValueMatch.matches(current: "", wanted: ""))
        XCTAssertFalse(PickerValueMatch.matches(current: "09", wanted: ""))
        XCTAssertFalse(PickerValueMatch.matches(current: "", wanted: "9"))
    }

    func testInvisibleCharactersAndWhitespaceAreIgnored() {
        XCTAssertTrue(PickerValueMatch.matches(current: "\u{200B}09\u{200B}", wanted: "09"))
        XCTAssertTrue(PickerValueMatch.matches(current: " 30  minutes ", wanted: "30 minutes"))
    }

    func testLeadingInteger() {
        XCTAssertEqual(PickerValueMatch.leadingInteger("14時"), 14)
        XCTAssertEqual(PickerValueMatch.leadingInteger("09"), 9)
        XCTAssertEqual(PickerValueMatch.leadingInteger("30 minutes"), 30)
        XCTAssertNil(PickerValueMatch.leadingInteger("AM"))
        XCTAssertNil(PickerValueMatch.leadingInteger(""))
        XCTAssertNil(PickerValueMatch.leadingInteger("x9"))
    }

    func testIOSCandidatesReplaceTheLeadingDigitsKeepingTheRowWording() {
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "14時", wanted: "19"), ["19", "19時"])
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "9 o’clock", wanted: "19"), ["19", "19 o’clock"])
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "09時", wanted: "7"), ["07", "7", "07時", "7時"], "ゼロ埋めの桁は current に合わせる")
        // 分の行は "00"〜"59"(実測: "5" も "05 minutes" も行が無く、"05" で通る)。今の値の先頭が0で始まらなくても桁はそろえる
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "30 minutes", wanted: "5"), ["05", "5", "05 minutes", "5 minutes"], "桁をそろえた数字を先に(外れの候補で待ちを使い切らない)")
        // 時計のタイマーの分の行は "5 分"(ゼロ埋めしない単位付き)。これだけがホイールを動かした
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "15 分", wanted: "5"), ["05", "5", "05 分", "5 分"])
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "30 minutes", wanted: "45"), ["45", "45 minutes"])
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "09", wanted: "09"), ["09"], "重複は除く")
    }

    /// 今の値と同じ単位の付いた指定は数字だけの指定と同じ候補(Apple マップの分の輪: "50分" だけでは動かず "50" で通った)
    func testIOSCandidatesTreatTheCurrentUnitLikeDigitsOnly() {
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "34分", wanted: "50分"), ["50", "50分"])
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "34分", wanted: "5分"), ["05", "5分", "05分"], "桁は current に合わせる")
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "34分", wanted: "50秒"), ["50秒"], "単位が違えばそのまま")
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "10:30", wanted: "11:30"), ["11:30"], "単位に数字を含む形は数で読まない")
        XCTAssertTrue(PickerValueMatch.matches(current: "05分", wanted: "5分"), "同じ単位なら数で比べる")
        XCTAssertFalse(PickerValueMatch.matches(current: "50秒", wanted: "50分"), "単位が違えば別の行")
        XCTAssertFalse(PickerValueMatch.matches(current: "51分", wanted: "50分"))
        XCTAssertFalse(PickerValueMatch.matches(current: "5時間", wanted: "5時"), "単位の前方一致は同じ単位でない")
        XCTAssertTrue(PickerValueMatch.matches(current: "05 分", wanted: "5分"), "単位の前の空白は単位を変えない")
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "15 分", wanted: "5分"), ["05", "5分", "05 分", "5 分"], "行の書き方(空白付き)も候補に残す")
    }

    func testIOSCandidatesFallBackToTheWantedTextOnly() {
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "AM", wanted: "PM"), ["PM"])
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "AM", wanted: "9"), ["9"], "current が数字で始まらない")
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "14時", wanted: "PM"), ["PM"], "wanted が数字だけでない")
        XCTAssertEqual(PickerValueMatch.iosCandidates(current: "", wanted: "9"), ["9"])
    }

    func testAndroidDirection() {
        XCTAssertEqual(PickerValueMatch.androidDirection(current: "14", wanted: "19"), .forward)
        XCTAssertEqual(PickerValueMatch.androidDirection(current: "14", wanted: "3"), .backward)
        XCTAssertNil(PickerValueMatch.androidDirection(current: "14", wanted: "14"))
        XCTAssertNil(PickerValueMatch.androidDirection(current: "January", wanted: "3"), "現在値が数値でない")
        XCTAssertNil(PickerValueMatch.androidDirection(current: "3", wanted: "March"), "目標が数字だけでない")
    }

    /// 合わせ直しの「動いたか」: 単位・接尾の違いは同じ行・先頭の整数が同じでも別の数・数字の続く行は別の行
    func testSameRowTreatsOnlyUnitSuffixesAsTheSameRow() {
        XCTAssertTrue(PickerValueMatch.sameRow("13", "13 o’clock"))
        XCTAssertTrue(PickerValueMatch.sameRow("14時", "14"))
        XCTAssertTrue(PickerValueMatch.sameRow("8:30 AM", "8:30 AM"))
        XCTAssertFalse(PickerValueMatch.sameRow("1", "1.5"))
        XCTAssertFalse(PickerValueMatch.sameRow("10", "10:30"))
        XCTAssertFalse(PickerValueMatch.sameRow("12 o’clock", "13 o’clock"))
    }

    /// 数字だけの指定は、先頭の整数が同じでも別の行("1.5"・"10:30")では合ったと言わない(止まった別の行で成功にしない)
    func testDigitsOnlyWantedDoesNotMatchADifferentRowSharingTheLeadingInteger() {
        XCTAssertFalse(PickerValueMatch.matches(current: "1.5", wanted: "1"))
        XCTAssertFalse(PickerValueMatch.matches(current: "10:30", wanted: "10"))
        XCTAssertTrue(PickerValueMatch.matches(current: "14時", wanted: "14"))
        XCTAssertTrue(PickerValueMatch.matches(current: "09", wanted: "9"))
        XCTAssertTrue(PickerValueMatch.matches(current: "5 分", wanted: "5"))
    }
}
