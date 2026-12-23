// 打っている間に動いた id の無い欄を、焦点の欄で引き直してよいか(XCUITest ランナーの読み返し)。取り違えると別の欄を読んで「入った」と言う

import XCTest
@testable import FTCore

final class TypeReadbackMovedFieldTests: XCTestCase {
    private func field(_ ref: Int, id: String? = nil, type: String = "textField", y: Double, height: Double = 44) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 20, y: y, width: 300, height: height), depth: 1)
    }

    func testTheSameShapedFieldPushedUpIsTheMovedField() {
        let target = field(1, y: 600)
        XCTAssertTrue(TypeReadback.isMovedField(target, field(1, y: 320), before: [target]))
    }

    func testAnotherFieldIsNotTheMovedField() {
        let target = field(1, y: 600)
        let other = field(2, y: 320)
        XCTAssertFalse(TypeReadback.isMovedField(target, other, before: [target, other]), "打つ前から居た別の欄")
        XCTAssertFalse(TypeReadback.isMovedField(target, field(2, y: 40), before: [target, other]), "全体が動いた後の別の欄(同じ形の欄が2つ)")
        var beside = field(2, y: 320)
        beside.frame = FTRect(x: 340, y: 320, width: 300, height: 44)
        XCTAssertFalse(TypeReadback.isMovedField(target, beside, before: [target]), "横位置が違う")
        XCTAssertFalse(TypeReadback.isMovedField(target, field(2, id: "email", y: 320), before: [target]), "id を持つ別の欄")
        XCTAssertFalse(TypeReadback.isMovedField(target, field(2, y: 320, height: 120), before: [target]), "大きさが違う")
        XCTAssertFalse(TypeReadback.isMovedField(target, field(2, type: "textView", y: 320), before: [target]), "型が違う")
        XCTAssertFalse(TypeReadback.isMovedField(target, field(2, type: "other", y: 320), before: [target]), "入力欄でない")
        let named = field(1, id: "name", y: 600)
        XCTAssertFalse(TypeReadback.isMovedField(named, field(1, y: 320), before: [named]), "id のある対象は id で引く")
    }

    /// 引き直した欄は次の画面の似た欄かもしれないので、読むだけで打たない(ランナーは単体で回せないのでソースで見る)
    func testTheRunnerDoesNotTypeIntoARelocatedField() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        let relocated = try XCTUnwrap(source.range(of: "target = moved\n                        pending = \"\"\n                        continue loop"))
        let gate = try XCTUnwrap(source.range(of: "if relocatedByFocus, plan != .done, plan != .whitespaceAltered {\n                movedAndUnread = true\n                break loop"))
        let retyping = try XCTUnwrap(source.range(of: "            switch plan {\n"))
        XCTAssertTrue(relocated.upperBound < gate.lowerBound && gate.upperBound < retyping.lowerBound)
    }

    /// 消せなかった欄へ追送しない判定は、別の欄へ入った回の断りより後(先に置くと赤が注記つきの緑になる)・追送より前
    func testTheRunnerChecksOtherFieldsBeforeGivingUpOnAnUnemptiedField() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        let other = try XCTUnwrap(source.range(of: "if let other = TypeReadback.otherInputThatChanged(target,"))
        let refused = try XCTUnwrap(source.range(of: "if refusedBeforeTyping == actual {\n                        notResentAfterRefusedClear = true\n                        break loop"))
        let resend = try XCTUnwrap(source.range(of: "pending = missing\n"))
        XCTAssertTrue(other.upperBound < refused.lowerBound && refused.upperBound < resend.lowerBound)
    }
}
