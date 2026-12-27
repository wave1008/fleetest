// WebViewDOMSnapshot.swift を単独でコンパイルするための、FTCore の型の代わり(読み取り JS だけを使うので、中身は要らない)
public struct FTRect: Equatable, Sendable { var x, y, width, height: Double }
public struct ElementInfo { var scrollable: Bool?, scrollActions: [String]?, scrollAxis: String? }
enum BridgeAPI { static func keptParents(parents: [Int?], order: [Int]) -> [Int?] { order.map { parents[$0] } } }
