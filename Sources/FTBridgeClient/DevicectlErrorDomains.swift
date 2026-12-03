import Foundation

/// devicectl の `--json-output -` が失敗時に出す JSON から、エラーのドメインを構造で取り出す(文言の一致では決めない)。
/// 構造は階層の深さが版で変わりうるので、全ての辞書の `domain` と `errorSignature`(ドメイン列の欄)を再帰で拾う。
/// 読めなければ空 = 呼び手は従来の文(確かめられないので断定しない)
enum DevicectlErrorDomains {
    /// アプリのデータコンテナが無い = そのアプリがこのデバイスに入っていない(`copy to --domain-type appDataContainer` の失敗)
    static let containerLookup = "ContainerLookupErrorDomain"

    static func domains(in output: String) -> Set<String> {
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let data = String(output[start...end]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var found = Set<String>()
        collect(root, into: &found)
        return found
    }

    /// CoreDevice のエラードメインと「デバイスを知らない」のコード(一度も起動していない Simulator 等。Xcode 27.2 で実測)
    static let coreDeviceDomain = "com.apple.dt.CoreDeviceError"
    static let unknownDeviceCode = 1000

    /// 起動を受け付けたが pid を取れなかった(`The process identifier of the launched application could not be determined.
    /// It may have already terminated.` Xcode 27.2 の回帰で実測)。**届いたかどうかは分からない**(起動して即死したのか、
    /// 起動しなかったのか区別できない)ので撃ち直さない(DR-136)
    static let launchedProcessUnknownCode = 10004

    /// devicectl の出力が「CoreDevice がそのデバイスを知らない」= **何も届いていないと確定している**失敗か。
    /// 説明文(`The specified device was not found`)の一致では決めない。**最上位のエラーだけ**のドメインとコードで決める
    /// (下位のエラーに 1000 が入れ子で出ただけで「届いていない」と読むと、届いた起動を撃ち直す = DR-136)
    static func indicatesUnknownDevice(_ output: String) -> Bool { topLevelCoreDeviceCode(output) == unknownDeviceCode }

    /// 起動が pid を取れずに終わった(`launchedProcessUnknownCode`)か。最上位のエラーだけで決める
    static func indicatesLaunchedProcessUnknown(_ output: String) -> Bool {
        topLevelCoreDeviceCode(output) == launchedProcessUnknownCode
    }

    /// 最上位のエラーが CoreDevice のものならそのコード:
    /// 標準エラーの最初の `(<ドメイン> error <コード> (0x…))` か、JSON の最上位の `error` の `domain` と `code`(Xcode 27.2 で実測した形)
    static func topLevelCoreDeviceCode(_ output: String) -> Int? {
        if let first = output.range(of: #"\(([^\s()]+) error (-?[0-9]+) \(0x"#, options: .regularExpression) {
            let parts = output[first].dropFirst().split(separator: " ")
            guard parts.count >= 3, parts[0] == coreDeviceDomain else { return nil }
            return Int(parts[2])
        }
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let data = String(output[start...end]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = root["error"] as? [String: Any],
              error["domain"] as? String == coreDeviceDomain else { return nil }
        return (error["code"] as? NSNumber)?.intValue
    }

    /// `devicectl device info apps --include-all-apps --bundle-id <bid> --json-output -` の標準出力 → 入っているか。
    /// `result.apps` に `bundleIdentifier` が `bundleID` と一致する要素があれば true・0件なら false。
    /// 読めない・要素はあるのにどれも一致しない(絞り込みの意味が版で変わった)なら nil(入っている/いないを決めない)
    static func installedAppCount(fromInfoAppsJSON output: String, bundleID: String) -> Bool? {
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let data = String(output[start...end]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let apps = result["apps"] as? [Any] else { return nil }
        if apps.isEmpty { return false }
        return apps.contains { ($0 as? [String: Any])?["bundleIdentifier"] as? String == bundleID } ? true : nil
    }

    static func indicatesNotInstalled(_ output: String) -> Bool { domains(in: output).contains(containerLookup) }

    private static func collect(_ node: Any, into found: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let d = dict["domain"] as? String { found.insert(d) }
            if let sig = dict["errorSignature"] as? String, sig.contains(containerLookup) { found.insert(containerLookup) }
            for v in dict.values { collect(v, into: &found) }
        } else if let arr = node as? [Any] {
            for v in arr { collect(v, into: &found) }
        }
    }
}
