// StubUsage.swift
// シナリオがサーバーの代役(stub / fake)をどれだけ使ったかの事実。子の `scenarioFinished.stubUsage` → 結果 JSON・ログ・レポートの印に使う。

import Foundation

public struct StubUsage: Codable, Sendable, Equatable {
    /// `stub` を宣言した数(`clearStubs` でやめた分も含む)
    public var stubs: Int
    /// `fake` の名前(宣言の順)
    public var fakes: [String]
    /// stub が応えた(固定・加工・遅延・切断)回数
    public var stubReplies: Int
    /// fake が応えた回数
    public var fakeReplies: Int
    /// 本物のサーバーへ手を加えずに流した回数
    public var realReplies: Int

    public init(stubs: Int, fakes: [String], stubReplies: Int, fakeReplies: Int, realReplies: Int) {
        self.stubs = stubs
        self.fakes = fakes
        self.stubReplies = stubReplies
        self.fakeReplies = fakeReplies
        self.realReplies = realReplies
    }

    public static let stubMark = "[STUB]"
    public static let fakeMark = "[FAKE]"

    /// 見出し・1行のまとめに付ける印(`[STUB][FAKE]`)。宣言が無ければ空
    public var marks: String { (stubs > 0 ? Self.stubMark : "") + (fakes.isEmpty ? "" : Self.fakeMark) }

    /// `[STUB][FAKE] server replies: 3 by stub, 5 by fake (Shop), 12 by the real server (since the first stub / fake)`
    public var summary: String {
        var parts: [String] = []
        if stubs > 0 { parts.append("\(stubReplies) by stub") }
        if !fakes.isEmpty { parts.append("\(fakeReplies) by fake (\(fakes.joined(separator: ", ")))") }
        parts.append("\(realReplies) by the real server (since the first stub / fake)")
        return "\(marks) server replies: " + parts.joined(separator: ", ")
    }
}
