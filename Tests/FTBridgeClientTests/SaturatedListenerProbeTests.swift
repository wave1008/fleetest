// 生死の判定が connect の「分からない」(`.unknown` = 時間切れ・溢れた待受の reset)を「誰も居ない」と
// 読まないこと(MN-62.1: .notBound と答えると、ライブ操作の自動起動が生きたランナーを
// 片付けうる)。溢れた待受への connect は reset が混ざるが毎回ではない(実測)ので、実ソケットでは
// 決定的に作れない —— 入口の判定を純粋関数で3値とも固定する。

import XCTest
@testable import FTBridgeClient

final class SaturatedListenerProbeTests: XCTestCase {

    func testOnlyRefusedIsReadAsNobodyThere() {
        XCTAssertEqual(BridgeDiscovery.entryVerdict(.refused), .notBound)
        XCTAssertNil(BridgeDiscovery.entryVerdict(.unknown),
                     "a connect that could not tell must go on to the HTTP probe, not be read as nobody listening")
        XCTAssertNil(BridgeDiscovery.entryVerdict(.connected))
    }

    func testNobodyListeningIsStillNotBound() async throws {
        let port = try TestPorts.withNoListener()
        XCTAssertFalse(BridgeDiscovery.mayBeListening(port: port, repoRoot: nil))
        let probe = await BridgeDiscovery.probeStatus(port: port, repoRoot: nil, timeoutSeconds: 1)
        XCTAssertEqual(probe, .notBound)
    }

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// `probeStatus` の入口は `entryVerdict` を通る(`isBound` で門を掛け直すと `.unknown` がまた畳まれる)
    func testProbeStatusEntryGoesThroughEntryVerdict() throws {
        let text = try String(contentsOf: Self.repoRoot.appendingPathComponent(
            "Sources/FTBridgeClient/BridgeDiscovery.swift"), encoding: .utf8)
        let body = try XCTUnwrap(Self.body(of: "public static func probeStatus(", in: text), "probeStatus の本体が切り出せない")
        XCTAssertTrue(body.contains("entryVerdict(connectProbe("), body)
        // 否定の検査は本体の終わりまで見る(文字数で切ると、窓の後ろに足された isBound( を見逃して緑のまま通る)
        XCTAssertFalse(body.contains("isBound("), body)
    }

    /// マーカーの中か直後の最初の `{` から、対応する `}` までの本体(両端を含む)。文字列("…"・"""…"""・'…')と
    /// コメント(//・/* */)の中の波括弧は数えない。見つからない・閉じないなら nil(走査が外れた = 呼び手が落とす)
    private static func body(of marker: String, in source: String) -> String? {
        guard let r = source.range(of: marker) else { return nil }
        let chars = Array(source[r.lowerBound...])
        var i = 0, depth = 0, start: Int?
        func at(_ k: Int, _ s: String) -> Bool {
            let p = Array(s)
            return k + p.count <= chars.count && Array(chars[k..<(k + p.count)]) == p
        }
        while i < chars.count {
            if at(i, "//") {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            if at(i, "/*") {
                i += 2
                while i < chars.count, !at(i, "*/") { i += 1 }
                i += 2
                continue
            }
            if at(i, "\"\"\"") {
                i += 3
                while i < chars.count, !at(i, "\"\"\"") { i += chars[i] == "\\" ? 2 : 1 }
                i += 3
                continue
            }
            if chars[i] == "\"" || chars[i] == "'" {
                let quote = chars[i]
                i += 1
                while i < chars.count, chars[i] != quote, chars[i] != "\n" { i += chars[i] == "\\" ? 2 : 1 }
                i += 1
                continue
            }
            if chars[i] == "{" {
                if start == nil { start = i }
                depth += 1
            } else if chars[i] == "}", start != nil {
                depth -= 1
                if depth == 0, let s = start { return String(chars[s...i]) }
            }
            i += 1
        }
        return nil
    }

    /// `isBound`(connected だけ true)を使ってよいのは「不明なら触らない」前段フィルタだけ。
    /// 生死・持ち主を決める呼び手が増えたら `mayBeListening` を使わせる(等号で固定)
    func testIsBoundCallersAreOnlyNonDestructivePrefilters() throws {
        let sources = Self.repoRoot.appendingPathComponent("Sources")
        var callers: [String] = []
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "swift", let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            if code.contains(where: { $0.contains("BridgeDiscovery.isBound(") }) {
                callers.append(url.lastPathComponent)
            }
        }
        XCTAssertEqual(Set(callers), ["StaleLedgerSweep.swift", "DoctorCommand.swift"],
                       "isBound folds 'cannot tell' into 'nobody there' — use mayBeListening for liveness/ownership")
    }
}
