// SplitSource.swift
// ソースを名指しで読む走査テストの口。`<名前>.swift` と、それを分けた同じフォルダの `<名前>+*.swift` をつなげて返す
// (本体が先・残りは名前順)。分けた後も、移した中身を名指しのテストが黙って見なくなる(件数の下限・否定の検査が緑のまま)ことを防ぐ。
// 分けたファイルが無ければ本体だけ = 分ける前と同じ。ファイルごとの件数・ファイル名の集合を見るテストには使わない(つなげると区別できない)

import Foundation

public enum SplitSource {
    /// `relativePath`(リポジトリの根からの相対。例 `Sources/fleetest/RemoteRunDispatcher.swift`)と、その分けたファイルの本文
    public static func read(_ relativePath: String, root: URL) throws -> String {
        let main = root.appendingPathComponent(relativePath)
        let dir = main.deletingLastPathComponent()
        let base = main.deletingPathExtension().lastPathComponent
        let parts = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix(base + "+") && $0.hasSuffix(".swift") }
            .sorted()
        return try ([main] + parts.map { dir.appendingPathComponent($0) })
            .map { try String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n")
    }
}
