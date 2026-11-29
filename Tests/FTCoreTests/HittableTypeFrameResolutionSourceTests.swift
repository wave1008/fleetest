// /hittable の3本目の引き当て(型 + 枠)を守る。id もラベルも無い容器(CMP のシートの一覧等)は
// identifier・label では引けず、これが無いと inapp-boost の scrollFrame が「matched nothing」になる。
// XCUIElement はホストで動かせないので、ハンドラのソースを走査する。

import XCTest

final class HittableTypeFrameResolutionSourceTests: XCTestCase {
    private func read(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/\(name)"), encoding: .utf8)
    }

    func testHittableFallsBackToTypeAndFrame() throws {
        let router = try read("BridgeRouter.swift")
        let start = try XCTUnwrap(router.range(of: "func handleHittable"))
        let end = try XCTUnwrap(router.range(of: "func captureOnce", range: start.upperBound..<router.endIndex))
        let body = String(router[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(body.contains("elementType(named: identity.type)"), "型 + 枠の3本目の引き当てが無い")
        XCTAssertTrue(body.contains("\"type-frame\""))
        XCTAssertTrue(body.contains("unique(app.descendants(matching: type)"), "枠の一致 + 一意の確認(unique)を通すこと")
        // 名前(identifier / label)がある要素は型と枠だけで引かない・候補数に上限を置く(尽きたら unresolved)
        XCTAssertTrue(body.contains("if !hasName, let type"), "identifier も label も無いときだけ3本目を通す")
        XCTAssertTrue(body.contains("candidateLimit: Self.typeFrameCandidateLimit"), "3本目の候補数の上限")
        XCTAssertTrue(body.contains("query.count > candidateLimit"), "上限を超えたら列挙しない")
    }

    func testElementTypeLookupIsInverseOfTypeName() throws {
        let snapshot = try read("BridgeRouter+Snapshot.swift")
        XCTAssertTrue(snapshot.contains("static func elementType(named name: String)"))
        XCTAssertTrue(snapshot.contains("typeName($0).lowercased() == wanted"), "逆引きは typeName を定義元にする(写像の2つ目の定義を作らない)")
        // 木の型の名前は先頭が小文字(`scrollView`)・typeName は `ScrollView`。区別して比べると1つも一致せず3本目が一度も引けなかった
        XCTAssertTrue(snapshot.contains("let wanted = name.lowercased()"), "大文字小文字を見ずに比べる")
    }
}
