// 1ページを macOS の WKWebView に出し、本番の読み取り JS の結果を1行ずつ出して画像も撮る(期待値は持たない。検査は probe-dom.swift)
import AppKit
import WebKit

public struct FTRect: Equatable, Sendable { var x, y, width, height: Double }   // WebViewDOMSnapshot.swift が使う分だけ

@main struct ReadDOM {
    @MainActor static func main() async throws {
        let args = CommandLine.arguments, width = Double(args[2])!, height = Double(args[3])!
        _ = NSApplication.shared
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        web.load(URLRequest(url: URL(string: args[1])!))
        try await Task.sleep(nanoseconds: 1_500_000_000)
        for script in args.dropFirst(5) {   // 操作(JS)。1つずつ撃って描き直しを待つ
            do { _ = try await web.evaluateJavaScript(script + "; 1") } catch { print("⚠️ \(script): \(error)") }
            try await Task.sleep(nanoseconds: 600_000_000)
        }
        let raw = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String ?? ""
        let object = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] ?? [:]
        let nodes = object["nodes"] as? [[String: Any]] ?? []
        func depth(_ i: Int) -> Int { (nodes[i]["host"] as? Int).map { depth($0) + 1 } ?? 0 }
        for (i, n) in nodes.enumerated() {
            func number(_ key: String) -> Int { Int((n[key] as? Double ?? 0).rounded()) }
            var line = String(repeating: "  ", count: depth(i)) + "\(n["role"] ?? "") \"\(n["label"] ?? "")\""
            if let id = n["identifier"] { line += " #\(id)" }
            for key in ["value", "placeholder"] { if let v = n[key] { line += " \(key)=\"\(v)\"" } }
            if n["checked"] as? Bool == true { line += " checked" }
            if n["enabled"] as? Bool == false { line += " disabled" }
            if let s = n["scroll"] { line += " scroll=\(s)" }
            print(line + " (\(number("x")),\(number("y")) \(number("width"))x\(number("height")))")
        }
        if let error = object["error"] { print("error: \(error)") }
        print("nodes=\(nodes.count) truncated=\(object["truncated"] ?? "") pageScroll=\(object["pageScroll"] ?? "") crossOriginFrames=\(object["crossOriginFrames"] ?? "")")
        let image = try await web.takeSnapshot(configuration: nil)
        let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
        try png?.write(to: URL(fileURLWithPath: args[4]))
    }
}
