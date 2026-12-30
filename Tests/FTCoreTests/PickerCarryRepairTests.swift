// 合わせた輪につられて動いた隣の輪を戻す(`PickerCarryRepair`)。木は偽の配列、戻す操作は記録だけ。
// 戻すのは「撃つ前の木でその輪の中に見えていた隣の行へ1行だけ動いた」輪だけ。

import XCTest
@testable import FTCore

final class PickerCarryRepairTests: XCTestCase {

    private func wheel(_ ref: Int, _ value: String, x: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "pickerWheel", identifier: nil, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: 100, width: 100, height: 300), depth: 1)
    }
    /// 輪の中に見える隣の行(上・下)
    private func rows(_ above: String, _ below: String, x: Double, refBase: Int) -> [ElementInfo] {
        [(above, 100.0), (below, 300.0)].enumerated().map { offset, row in
            ElementInfo(ref: refBase + offset, type: "button", identifier: nil, label: row.0, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: x, y: row.1, width: 100, height: 100), depth: 2)
        }
    }
    private let minuteFrame = FTRect(x: 200, y: 100, width: 100, height: 300)

    /// 分を近い向きで回したら時が 19 → 18 に繰られた: 時を 19 へ戻す。ref は読み直した木のもの
    func testSetsTheCarriedWheelBack() async throws {
        let before = [wheel(1, "19", x: 0)] + rows("18", "20", x: 0, refBase: 2) + [wheel(5, "10", x: 200)]
        let after = [wheel(11, "18", x: 0)] + rows("17", "19", x: 0, refBase: 13) + [wheel(12, "45", x: 200)]
        let fixed = [wheel(21, "19", x: 0), wheel(22, "45", x: 200)]
        var sets: [(Int, String)] = []
        let report = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
                                                     read: { fixed }, set: { sets.append(($0.ref, $1)) })
        XCTAssertEqual(sets.map(\.0), [11], "戻す ref は合わせた直後に読んだ木から引く")
        XCTAssertEqual(sets.map(\.1), ["19"])
        XCTAssertEqual(report.restored.map(\.before), ["19"])
        XCTAssertEqual(report.remaining, [])
        XCTAssertEqual(report.targetValue, "45")
    }

    /// 12 時間制の時が 11 ↔ 12 を通って午前午後が入れ替わった: 2行の輪の隣の行なので戻す
    func testSetsAFlippedAmPmWheelBack() async throws {
        let ampm = FTRect(x: 0, y: 100, width: 100, height: 300)
        let before = [wheel(1, "午前", x: 0)] + rows("", "午後", x: 0, refBase: 2) + [wheel(5, "11", x: 200)]
        let after = [wheel(11, "午後", x: 0)] + rows("午前", "", x: 0, refBase: 13) + [wheel(12, "3", x: 200)]
        var sets: [String] = []
        _ = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
                                            read: { [wheel(21, "午前", x: 0), wheel(22, "3", x: 200)] },
                                            set: { wheel, value in
                                                XCTAssertEqual(wheel.frame, ampm)
                                                sets.append(value)
                                            })
        XCTAssertEqual(sets, ["午前"])
    }

    /// 両向きで1行の移動でない変化は戻さない: 日の詰め(31 → 28 / 30。戻すと日が一周して月を繰る)・連動する輪の入れ替え(都市)
    func testLeavesAChangeThatIsNotOneRow() async throws {
        let clamped = try await PickerCarryRepair.run(
            before: [wheel(1, "31", x: 0)] + rows("30", "1", x: 0, refBase: 2) + [wheel(5, "Jan", x: 200)],
            after: [wheel(11, "28", x: 0)] + rows("27", "1", x: 0, refBase: 13) + [wheel(12, "Feb", x: 200)], target: minuteFrame, targetCrossedEnd: false,
            read: { XCTFail("読まない"); return [] }, set: { _, _ in XCTFail("撃たない") })
        XCTAssertEqual(clamped.remaining.map(\.after), ["28"])
        // 1行だけの詰め(1/31 → 4 月で 31 → 30): 動いた先 30 は撃つ前の隣に見えていたが、戻す先 31 は直後の隣(29 と 1)に無い
        let clampedByOne = try await PickerCarryRepair.run(
            before: [wheel(1, "31", x: 0)] + rows("30", "1", x: 0, refBase: 2) + [wheel(5, "Jan", x: 200)],
            after: [wheel(11, "30", x: 0)] + rows("29", "1", x: 0, refBase: 13) + [wheel(12, "Apr", x: 200)], target: minuteFrame, targetCrossedEnd: false,
            read: { XCTFail("読まない"); return [] }, set: { _, _ in XCTFail("撃たない") })
        XCTAssertEqual(clampedByOne.remaining.map(\.after), ["30"])
        let swapped = try await PickerCarryRepair.run(
            before: [wheel(1, "Osaka", x: 0)] + rows("Nagoya", "Sapporo", x: 0, refBase: 2) + [wheel(5, "Japan", x: 200)],
            after: [wheel(11, "Paris", x: 0), wheel(12, "France", x: 200)], target: minuteFrame, targetCrossedEnd: false,
            read: { XCTFail("読まない"); return [] }, set: { _, _ in XCTFail("撃たない") })
        XCTAssertEqual(swapped.remaining.map(\.after), ["Paris"])
    }

    /// 隣の行は動いた輪の枠の中だけを見る: 同じ文字が別の輪(合わせた分の輪)の行に出ていても裏付けにしない
    func testIgnoresMatchingRowsOutsideTheMovedWheel() async throws {
        let before = [wheel(1, "11", x: 0), wheel(5, "10", x: 200)] + rows("12", "13", x: 200, refBase: 6)
        let after = [wheel(11, "12", x: 0), wheel(12, "45", x: 200)] + rows("11", "46", x: 200, refBase: 16)
        let report = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
                                                     read: { XCTFail("読まない"); return [] },
                                                     set: { _, _ in XCTFail("撃たない") })
        XCTAssertEqual(report.remaining.map(\.after), ["12"])
        XCTAssertEqual(report.restored, [])
    }

    /// 戻す途中でページが送られ、輪がまとめて動いた(実測・E2EX-Android の 12 時間制の TimePicker: 午前午後の輪を1段送るとピッカーを窓へ
    /// 入れるためにページが 177px 送られた)。動いた分を差し引いて輪を引き、時の繰り上がりも戻し、合わせた輪も読み直せる
    func testFollowsWheelsWhenThePageScrollsWhileSettingBack() async throws {
        func at(_ dy: Double, ampm: String, hour: String, minute: String, refBase: Int) -> [ElementInfo] {
            func w(_ ref: Int, _ value: String, x: Double) -> ElementInfo {
                ElementInfo(ref: refBase + ref, type: "pickerWheel", identifier: nil, label: nil, value: value, placeholder: nil, enabled: true,
                            frame: FTRect(x: x, y: 100 + dy, width: 100, height: 300), depth: 1)
            }
            func r(_ ref: Int, _ label: String, x: Double, y: Double) -> ElementInfo {
                ElementInfo(ref: refBase + ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: x, y: y + dy, width: 100, height: 100), depth: 2)
            }
            let other = ampm == "午前" ? "午後" : "午前"
            let hourAbove = hour == "0" ? "11" : String((Int(hour) ?? 0) - 1), hourBelow = hour == "11" ? "0" : String((Int(hour) ?? 0) + 1)
            return [w(1, ampm, x: 0), r(2, other, x: 0, y: ampm == "午前" ? 300 : 100),
                    w(3, hour, x: 200), r(4, hourAbove, x: 200, y: 100), r(5, hourBelow, x: 200, y: 300),
                    w(6, minute, x: 400)]
        }
        let before = at(0, ampm: "午後", hour: "11", minute: "58", refBase: 0)
        let after = at(0, ampm: "午前", hour: "0", minute: "03", refBase: 10)
        var reads = [at(-177, ampm: "午後", hour: "0", minute: "03", refBase: 20),
                     at(-177, ampm: "午後", hour: "11", minute: "03", refBase: 30)]
        var sets: [(Int, String)] = []
        let report = try await PickerCarryRepair.run(
            before: before, after: after, target: FTRect(x: 400, y: 100, width: 100, height: 300), targetCrossedEnd: false,
            read: { reads.removeFirst() }, set: { sets.append(($0.ref, $1)) })
        XCTAssertEqual(sets.map(\.1), ["午後", "11"], "時の輪もページの送りを差し引いて引き、戻す")
        XCTAssertEqual(sets.map(\.0), [11, 23], "ref はそれぞれ直前に読んだ木(送られた後の木)のもの")
        XCTAssertEqual(report.remaining, [])
        XCTAssertEqual(report.unrestored, [])
        XCTAssertEqual(report.targetValue, "03")
    }

    /// 戻した後の木で輪を引けない(ページが輪の大きさごと変わった等)= 戻せたと言わず、確かめられないものとして残す
    func testDoesNotCallAWheelRestoredWhenItCannotBeFoundAgain() async throws {
        let before = [wheel(1, "19", x: 0)] + rows("18", "20", x: 0, refBase: 2) + [wheel(5, "10", x: 200)]
        let after = [wheel(11, "18", x: 0)] + rows("17", "19", x: 0, refBase: 13) + [wheel(12, "45", x: 200)]
        let report = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
                                                     read: { [] }, set: { _, _ in })
        XCTAssertEqual(report.restored, [])
        XCTAssertEqual(report.unrestored.map(\.after), ["(could not be read)"])
        XCTAssertNil(report.targetValue)
    }

    /// 戻せなかった(422 = 止まった)輪は remaining に残し、同じ輪を2度は撃たない
    func testLeavesAWheelThatCouldNotBeSetBackAndDoesNotRetryIt() async throws {
        let before = [wheel(1, "19", x: 0)] + rows("18", "20", x: 0, refBase: 2) + [wheel(5, "10", x: 200)]
        let after = [wheel(11, "18", x: 0)] + rows("17", "19", x: 0, refBase: 13) + [wheel(12, "45", x: 200)]
        var sent = 0
        let report = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
                                                     read: { after },
                                                     set: { _, _ in
                                                         sent += 1
                                                         throw DriverError.badResponse(status: 422, body: "stopped")
                                                     })
        XCTAssertEqual(sent, 1, "止まった輪は2回目を試さない")
        XCTAssertEqual(report.restored, [])
        XCTAssertEqual(report.remaining.map(\.after), ["18"])
        XCTAssertEqual(report.unrestored.map(\.after), ["18"], "戻そうとして戻らなかった = 呼び手が失敗にする")
    }

    /// 戻すこと自体がまた隣を繰る: 日付が 2025-12-31 へ戻った(年・月が動いた)とき、年を戻してから月を 12 → 1 へ戻すと
    /// 年がまた 2027 へ繰られる(実機で観測)。戻した輪がまた動いたらもう一度戻す
    func testSetsAWheelBackAgainWhenSettingAnotherWheelBackMovedItAgain() async throws {
        let yearRows = { (y: Int, ref: Int) in self.rows(String(y - 1), String(y + 1), x: 0, refBase: ref) }
        let monthRows = { (m: String, a: String, b: String, ref: Int) in [self.wheel(ref, m, x: 200)] + self.rows(a, b, x: 200, refBase: ref + 1) }
        let dayFrame = FTRect(x: 400, y: 100, width: 100, height: 300)
        func tree(year: Int, month: String, a: String, b: String, ref: Int) -> [ElementInfo] {
            [wheel(ref, String(year), x: 0)] + yearRows(year, ref + 1) + monthRows(month, a, b, ref + 10)
        }
        let before = tree(year: 2026, month: "1", a: "12", b: "2", ref: 0)
        let afterTurn = tree(year: 2025, month: "12", a: "11", b: "1", ref: 100)
        var reads = [tree(year: 2026, month: "12", a: "11", b: "1", ref: 200),   // 年を戻した
                     tree(year: 2027, month: "1", a: "12", b: "2", ref: 300),    // 月を 12 → 1 へ戻したら年が繰られた
                     tree(year: 2026, month: "1", a: "12", b: "2", ref: 400)]    // 年をもう一度戻した
        var sets: [String] = []
        let report = try await PickerCarryRepair.run(before: before, after: afterTurn, target: dayFrame, targetCrossedEnd: false,
                                                     read: { reads.removeFirst() }, set: { sets.append($1) })
        XCTAssertEqual(sets, ["2026", "1", "2026"])
        XCTAssertEqual(report.remaining, [])
        XCTAssertEqual(report.unrestored, [])
    }

    /// 動いた輪が無ければ何も撃たない・読まない
    func testDoesNothingWhenNoOtherWheelMoved() async throws {
        let before = [wheel(1, "19", x: 0)] + rows("18", "20", x: 0, refBase: 2) + [wheel(5, "10", x: 200)]
        let after = [wheel(11, "19", x: 0), wheel(12, "45", x: 200)]
        var reads = 0
        let report = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
                                                     read: { reads += 1; return after },
                                                     set: { _, _ in XCTFail("撃たない") })
        XCTAssertEqual(reads, 0)
        XCTAssertEqual(report.remaining, [])
        XCTAssertEqual(report.targetValue, "45")
    }

    /// うるう日(2028-02-29)で年を 2027 にすると OS は 3/1 へ送る: 月は1行・日は端を越えて動く。月だけ戻した 2/1 は OS も人も作らないので、
    /// どの輪も戻さず事実だけ残す
    func testLeavesEveryWheelWhenAnotherWheelCrossedItsEdge() async throws {
        let report = try await PickerCarryRepair.run(
            before: [wheel(1, "2", x: 0)] + rows("1", "3", x: 0, refBase: 2) + [wheel(5, "2028", x: 200)]
                + [wheel(6, "29", x: 400)] + rows("28", "01", x: 400, refBase: 7),
            after: [wheel(11, "3", x: 0)] + rows("2", "4", x: 0, refBase: 12) + [wheel(15, "2027", x: 200)]
                + [wheel(16, "01", x: 400)] + rows("31", "02", x: 400, refBase: 17), target: minuteFrame, targetCrossedEnd: false,
            read: { XCTFail("読まない"); return [] }, set: { _, _ in XCTFail("撃たない") })
        XCTAssertEqual(report.restored, [])
        XCTAssertEqual(report.unrestored, [])
        XCTAssertEqual(report.remaining.map(\.after), ["3", "01"])
        XCTAssertEqual(report.targetValue, "2027")
    }

    /// 合わせた輪自身が端を越えて繰り上げた回(2/29 23:59 → 分を 00 = 3/1 0:00)は、日が一緒に端を越えていても1行の輪を戻す。
    /// 端を越えた事実は、送った途中の印か、打った回の撃つ前の隣の行(59 の下の 00)から取る。戻し切れない輪は失敗の材料に残る
    func testStillSetsBackWhenTheTargetWheelItselfCrossedItsEdge() async throws {
        func tree(month: [String], day: [String], minute: [String], ref: Int) -> [ElementInfo] {
            [(month, 0.0), (minute, 200.0), (day, 400.0)].enumerated().flatMap { i, w in
                [wheel(ref + i * 3, w.0[1], x: w.1)] + rows(w.0[0], w.0[2], x: w.1, refBase: ref + i * 3 + 1)
            }
        }
        let crossed = [["1", "2", "3"], ["2", "3", "4"]], day = [["28", "29", "01"], ["31", "01", "02"]]
        for (from, to, sentAcross) in [(["58", "59", "00"], ["59", "00", "01"], false), (["56", "57", "58"], ["02", "03", "04"], true)] {
            let before = tree(month: crossed[0], day: day[0], minute: from, ref: 1)
            let after = tree(month: crossed[1], day: day[1], minute: to, ref: 101)
            var sets: [String] = []
            let report = try await PickerCarryRepair.run(before: before, after: after, target: minuteFrame, targetCrossedEnd: sentAcross,
                                                         read: { after }, set: { sets.append($1) })
            XCTAssertEqual(sets.first, "2", "\(from) → \(to)")
            XCTAssertEqual(report.unrestored.map(\.before), ["2"], "戻らなかった輪を黙って警告だけにした")
        }
    }

    /// 反例: 日の詰め(31 → 30。端を越えていない)が混ざっても、月を送って繰り上がった年は戻す
    func testStillSetsTheCarriedYearBackWhenTheDayWasOnlyClamped() async throws {
        let day = [wheel(6, "31", x: 400)] + rows("30", "1", x: 400, refBase: 7)
        let clamped = [wheel(16, "30", x: 400)] + rows("29", "1", x: 400, refBase: 17)
        let before = [wheel(1, "2026", x: 0)] + rows("2025", "2027", x: 0, refBase: 2) + [wheel(5, "12", x: 200)] + day
        let after = [wheel(11, "2027", x: 0)] + rows("2026", "2028", x: 0, refBase: 12) + [wheel(15, "4", x: 200)] + clamped
        var sets: [String] = []
        let report = try await PickerCarryRepair.run(
            before: before, after: after, target: minuteFrame, targetCrossedEnd: false,
            read: { [wheel(21, "2026", x: 0), wheel(25, "4", x: 200), wheel(26, "30", x: 400)] }, set: { sets.append($1) })
        XCTAssertEqual(sets, ["2026"])
        XCTAssertEqual(report.remaining.map(\.after), ["30"])
    }
}
