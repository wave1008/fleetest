// FTRuntime の `_` で始まる状態の欄(stateLock の下で触る)を、FTRuntime.swift / FTRuntime+*.swift の外の FTDSL ファイルから
// 直接触らない。拡張ファイルへ分けたので欄は internal で、コンパイラはモジュール内の誰の参照も止めない(ロックを経ない読み書き = 競合)。
import XCTest

final class FTRuntimeStateFieldAccessTests: XCTestCase {
    private static var dslRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTDSL")
    }

    private static func isRuntimeFile(_ name: String) -> Bool {
        name == "FTRuntime.swift" || (name.hasPrefix("FTRuntime+") && name.hasSuffix(".swift"))
    }

    /// FTRuntime*.swift が宣言する `_` で始まる欄の名前(`private` のものは他のファイルから見えないので除く)
    static func guardedFieldNames(in sources: [String]) -> Set<String> {
        let decl = try! NSRegularExpression(pattern: #"^\s*(?:(?:public|internal)(?:\(set\))?\s+)*(?:var|let)\s+(_[A-Za-z][A-Za-z0-9_]*)"#,
                                            options: .anchorsMatchLines)
        var names: Set<String> = []
        for source in sources {
            let ns = source as NSString
            for match in decl.matches(in: source, range: NSRange(location: 0, length: ns.length)) {
                names.insert(ns.substring(with: match.range(at: 1)))
            }
        }
        return names
    }

    /// `text` のコードの部分が `names` のどれかを識別子として参照していれば、その名前を返す
    static func referencedFields(_ names: Set<String>, in text: String) -> [String] {
        let code = StepExecutorExternalReferenceTests.codeOnly(text)
        return names.sorted().filter { name in
            let pattern = "(?<![A-Za-z0-9_])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z0-9_])"
            return code.range(of: pattern, options: .regularExpression) != nil
        }
    }

    func testStateFieldsAreTouchedOnlyFromRuntimeFiles() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.dslRoot.path).filter { $0.hasSuffix(".swift") }
        let runtimeSources = try files.filter(Self.isRuntimeFile).map {
            try String(contentsOf: Self.dslRoot.appendingPathComponent($0), encoding: .utf8)
        }
        let names = Self.guardedFieldNames(in: runtimeSources)
        XCTAssertTrue(names.contains("_scenarioAborted"), "欄の名前の採取が空振りしている(宣言の形が変わった)")
        var leaks: [String] = []
        for file in files.sorted() where !Self.isRuntimeFile(file) {
            let text = try String(contentsOf: Self.dslRoot.appendingPathComponent(file), encoding: .utf8)
            for name in Self.referencedFields(names, in: text) { leaks.append("\(file): \(name)") }
        }
        XCTAssertEqual(leaks, [], "FTRuntime の stateLock の下の欄を FTRuntime*.swift の外から直接触っている —— 公開の口(ロックを取るアクセサ)を通す")
    }
}
