// SandboxBroker.swift
// サンドボックスの中のシナリオ実行バイナリは CoreSimulator・adb サーバへ繋げない(繋げると `simctl spawn` /
// `adb shell` で枠の外にプロセスを起こせる)。Simulator・iOS 実機・Android の操作は**親が代わりに実行する**:
// 子の `Shell.run` が `xcrun simctl …` / `xcrun devicectl …` / `<…>/adb …` を unix ソケット越しに親へ送り
// (`SandboxGateway`)、親は `BrokerPolicy`(`SimctlPolicy` / `DevicectlPolicy` / `AdbPolicy`)が認めた形だけを
// 枠の外で実行して結果を返す。
//
// ワイヤ(1接続 = 1往復・どちらも JSON 1行。対向は同じファイルの `SandboxGateway`):
//   要求 {"argv":[…], "timeout":秒?, "stdin":base64?}
//   応答 {"status":Int, "output":base64} / {"refused":"理由"}
import Foundation

// MARK: - 方針(純粋)

/// 親が子の代わりに実行してよい `simctl` の形。**列挙に無い形は断る**(新しい呼び出しを足したら
/// ここにも足す。足し忘れはサンドボックス有効時のデバイス実行だけが赤になる)
public enum SimctlPolicy {
    public struct Context: Sendable, Equatable {
        /// このレーンのデバイス。udid が nil ならデバイスを名指す操作は断る。deviceName で名指されたら udid へ置き換えて実行する
        public var udid: String?
        public var deviceName: String?
        /// 実機のレーンか。false(Simulator)のレーンでは devicectl の注入起動の環境変数(JSON)を中身まで検める
        /// (実機は注入先がデバイスの中の dylib なので検めなくてよかったが、Simulator は Mac 上の任意の dylib を注入できてしまう)
        public var physical: Bool
        /// ツール本体のルート(注入する dylib の置き場 `<root>/InAppBridge/build/` の親)
        public var toolRoots: [String]
        /// 子が書ける場所(実体パス)。ここにある物はインストールも注入もさせない
        public var childWritableRoots: [String]
        public var childWritablePattern: String?
        /// このレーンの Android 端末。nil(iOS のレーン・dry-run)なら端末を名指す adb / bundletool は断る
        public var serial: String?
        /// 親が adb を代行するときに使う adb(子が送ってきたパスは使わない)。nil なら adb は断る
        public var adbPath: String?
        /// 親が `.apks` のインストールを代行するときに使う bundletool。nil なら bundletool は断る
        public var bundletool: [String]?
        /// 写真ライブラリへ送ってよいファイルの置き場(`PhotoLibraryMedia.datasetRoots`)。空なら `addmedia` / `push` は断る
        public var datasetRoots: [String]

        public init(udid: String?, deviceName: String?, physical: Bool, toolRoots: [String],
                    childWritableRoots: [String], childWritablePattern: String? = nil,
                    serial: String? = nil, adbPath: String? = nil, bundletool: [String]? = nil,
                    datasetRoots: [String] = []) {
            self.udid = udid
            self.deviceName = deviceName
            self.physical = physical
            self.toolRoots = toolRoots
            self.childWritableRoots = childWritableRoots
            self.childWritablePattern = childWritablePattern
            self.serial = serial
            self.adbPath = adbPath
            self.bundletool = bundletool
            self.datasetRoots = datasetRoots
        }
    }

    public struct Refusal: Error, Equatable {
        public let reason: String
    }

    /// アプリへ渡してよい環境変数(`InAppLauncher.relaunch` が渡す集合)
    static let launchEnvironmentKeys: Set<String> = [
        "DYLD_INSERT_LIBRARIES", ProcessEnvironmentKey.port, ProcessEnvironmentKey.ownerRepo, ProcessEnvironmentKey.webViewDOM,
    ]

    /// `Shell.run` の引数列(先頭に `NAME=VALUE` が並びうる)から simctl の呼び出しを切り出す。
    /// simctl でなければ nil
    public static func split(_ argv: [String]) -> (environment: [String: String], simctl: [String])? {
        guard let parts = BrokerPolicy.split(argv), parts.tool == "simctl" else { return nil }
        return (parts.environment, parts.arguments)
    }

    public static func check(_ argv: [String], context: Context) -> Refusal? {
        guard let (environment, simctl) = split(argv), let verb = simctl.first else {
            return Refusal(reason: "not a simctl command")
        }
        let rest = Array(simctl.dropFirst())
        if verb != "launch", !environment.isEmpty {
            return Refusal(reason: "environment variables are only accepted for simctl launch")
        }
        // **レーンの UDID が分からなければ、デバイスを名指しする操作は断る**(素通しすると、子が別のレーンの
        // Simulator へ install / uninstall / terminate / privacy reset / openurl を撃てた。UDID が分からないレーンでは
        // 子もどの Simulator が自分のものか言えないので、正当な呼び出しは無い)
        func device(_ token: String) -> Refusal? {
            guard let udid = context.udid else {
                return Refusal(reason: "simctl \(verb): this lane's Simulator is not known (no UDID), so a command that"
                    + " names a device is refused")
            }
            return token == udid || token == context.deviceName
                ? nil : Refusal(reason: "simctl \(verb) targets another device: \(token)")
        }
        func bundle(_ token: String) -> Refusal? {
            isBundleID(token) ? nil : Refusal(reason: "not a bundle ID: \(token)")
        }
        switch verb {
        case "list":
            return rest == ["devices", "-j"] || rest == ["-j", "devicetypes", "devices"]
                ? nil : Refusal(reason: "simctl list \(rest.joined(separator: " ")) is not allowed")
        case "listapps":
            guard rest.count == 1 else { return shape(verb) }
            return device(rest[0])
        case "bootstatus":
            guard rest.count == 2, rest[1] == "-b" else { return shape(verb) }
            return device(rest[0])
        case "terminate", "uninstall":
            guard rest.count == 2 else { return shape(verb) }
            return device(rest[0]) ?? bundle(rest[1])
        case "get_app_container":
            guard rest.count == 2 || (rest.count == 3 && ["app", "data"].contains(rest[2])) else {
                return shape(verb)
            }
            return device(rest[0]) ?? bundle(rest[1])
        case "privacy":
            guard rest.count == 4, rest[1] == "reset", rest[2] == "all" else { return shape(verb) }
            return device(rest[0]) ?? bundle(rest[3])
        case "openurl":
            guard rest.count == 2 else { return shape(verb) }
            return device(rest[0])
        case "install":
            guard rest.count == 2 else { return shape(verb) }
            if let refusal = device(rest[0]) { return refusal }
            // 子が書ける場所のアプリは入れない(枠の中で作った実行物を Simulator = 枠の外で動かせる)
            return isChildWritable(rest[1], context: context)
                ? Refusal(reason: "simctl install from a location the sandboxed scenario can write: \(rest[1])")
                : nil
        case "addmedia":
            guard rest.count == 2 else { return shape(verb) }
            if let refusal = device(rest[0]) { return refusal }
            // 親が子の代わりに読むので、データセットのフォルダの外(symlink で出る形を含む)は送らない
            return PhotoLibraryMedia.isAllowedSource(rest[1], roots: context.datasetRoots)
                ? nil : Refusal(reason: "simctl addmedia only sends an image or video inside the dataset folder: \(rest[1])")
        case "launch":
            var arguments = rest
            if arguments.first == "--terminate-running-process" { arguments.removeFirst() }
            guard arguments.count == 2 else { return shape(verb) }
            return device(arguments[0]) ?? bundle(arguments[1]) ?? launchEnvironment(environment, context: context)
        case "spawn":
            // `simctl spawn` は Simulator の中(= 枠の外)で任意のコマンドを起こす口。固定の形だけ。
            // **cfprefsd の起こし直しは通さない**(SpringBoard の外観の部品が壊れる = FTBridgeClient の SimulatorPreferencesFlush)
            guard rest.count >= 1 else { return shape(verb) }
            let command = Array(rest.dropFirst())
            if command == ["launchctl", "list"] { return device(rest[0]) }
            // clearAppData が消した設定のドメインを cfprefsd に消させる。そのレーンの Simulator のアプリのコンテナの中だけ
            if command.count == 3, command[0] == "defaults", command[1] == "delete" {
                return device(rest[0]) ?? preferencesDomain(command[2], context: context)
            }
            return Refusal(reason: "simctl spawn \(command.joined(separator: " ")) is not allowed")
        default:
            return Refusal(reason: "simctl \(verb) is not allowed from a sandboxed scenario")
        }
    }

    /// `defaults delete` してよいドメインのパス = レーンの Simulator の `data/Containers/Data/Application/<容器>/Library/Preferences[/ByHost]/<ドメイン>`。
    /// 別の Simulator・容器の外・ホストの設定は断る(容器の中の symlink で外へ出る形は `SimulatorPreferencesPath.isDomain` が断る)
    /// `literally` = 実体へ固定した後の再検査(容器を文字列のまま比べる。`BrokerPolicy.resolvedForExecution`)
    /// `home` は差し替え口(テスト用)
    static func preferencesDomain(_ path: String, context: Context, literally: Bool = false,
                                  home: String = ScenarioSandbox.realHome()) -> Refusal? {
        let refusal = Refusal(reason: "simctl spawn defaults delete is only allowed for a preferences domain inside"
            + " this lane's app containers: \(path)")
        // 容器 = パスの中の最後の `/Library/Preferences/` より手前(ByHost の分は1段深い。ドメインの名前は `/` を含まない)
        guard let udid = context.udid, let marker = path.range(of: "/Library/Preferences/", options: .backwards) else {
            return refusal
        }
        let container = String(path[..<marker.lowerBound])
        // ホームは子の枠と同じ取り方(パスワードの台帳。HOME を見ない = `ScenarioSandbox.realHome`)
        let root = home + "/Library/Developer/CoreSimulator/Devices/\(udid)/data/Containers"
        let realContainer = literally ? container : ScenarioSandbox.canonicalPath(container)
        let realRoot = ScenarioSandbox.canonicalPath(root)
        // アプリのデータの容器だけ(group の容器は子が書けず、子から消させる経路も無い = 開けない。消すのは親の AppleSimulatorWipe)
        let kind = "/Data/Application/"
        let name = realContainer.hasPrefix(realRoot + kind) ? realContainer.dropFirst(realRoot.count + kind.count) : ""
        let inLane = !name.isEmpty && !name.contains("/")
        return inLane && SimulatorPreferencesPath.isDomain(path, inContainer: container) ? nil : refusal
    }

    private static func shape(_ verb: String) -> Refusal {
        Refusal(reason: "simctl \(verb) was called with arguments the sandbox does not allow")
    }

    public static func isBundleID(_ token: String) -> Bool {
        !token.isEmpty && !token.hasPrefix("-")
            && token.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
    }

    private static func launchEnvironment(_ environment: [String: String], context: Context) -> Refusal? {
        for (key, value) in environment {
            guard key.hasPrefix("SIMCTL_CHILD_") else {
                return Refusal(reason: "environment variable \(key) is not allowed for simctl launch")
            }
            if let refusal = launchVariable(String(key.dropFirst("SIMCTL_CHILD_".count)), value, context: context) {
                return refusal
            }
        }
        return nil
    }

    /// 起動するアプリへ渡す環境変数1つの検め(simctl の `SIMCTL_CHILD_` 付きも devicectl の JSON も共有)
    static func launchVariable(_ name: String, _ value: String, context: Context) -> Refusal? {
        guard launchEnvironmentKeys.contains(name) else {
            return Refusal(reason: "environment variable \(name) is not allowed for the launched app")
        }
        if name == "DYLD_INSERT_LIBRARIES", !isBridgeLibrary(value, context: context) {
            return Refusal(reason: "DYLD_INSERT_LIBRARIES is not the in-app bridge: \(value)")
        }
        return nil
    }

    /// 注入してよいのはツール本体の `InAppBridge/build/` の下だけ(子には書けない場所)
    static func isBridgeLibrary(_ path: String, context: Context) -> Bool {
        guard !path.contains(":"), !isChildWritable(path, context: context) else { return false }
        let real = ScenarioSandbox.canonicalPath(path)
        return context.toolRoots.contains { real.hasPrefix(ScenarioSandbox.canonicalPath($0) + "/InAppBridge/build/") }
    }

    /// 実機へ送ってよいのはツール本体の `InAppBridge/build/signed/` の下だけ(symlink を解決した後で比べる)
    static func isSignedBridgeLibrary(_ path: String, context: Context) -> Bool {
        guard !isChildWritable(path, context: context) else { return false }
        let real = ScenarioSandbox.canonicalPath(path)
        return context.toolRoots.contains {
            real.hasPrefix(ScenarioSandbox.canonicalPath($0) + "/InAppBridge/build/signed/")
        }
    }

    static func isChildWritable(_ path: String, context: Context) -> Bool {
        isLiterallyChildWritable(ScenarioSandbox.canonicalPath(path), context: context)
    }

    /// symlink を辿らず、渡された文字列のまま比べる(`real` = 実体パス)
    static func isLiterallyChildWritable(_ real: String, context: Context) -> Bool {
        if context.childWritableRoots.contains(where: { real == $0 || real.hasPrefix($0 + "/") }) {
            return true
        }
        if let pattern = context.childWritablePattern,
           real.range(of: pattern, options: .regularExpression) != nil {
            return true
        }
        return false
    }
}

/// 親が子の代わりに実行してよい `devicectl`(iOS 実機)の形。子は `devicectl` を枠の中から使えない
/// (CoreDevice の XPC を開けると、`simctl` と同じく枠の外で操作させる口になる)。
/// **列挙に無い形は断る**(新しい呼び出しを足したらここにも足す)
public enum DevicectlPolicy {
    public static func check(_ args: [String], context: SimctlPolicy.Context) -> SimctlPolicy.Refusal? {
        func refuse(_ reason: String) -> SimctlPolicy.Refusal { SimctlPolicy.Refusal(reason: reason) }
        // simctl と同じく、**レーンの UDID が分からなければデバイスを名指しする操作は断る**(素通しすると繋がっている
        // 別の実機へ撃てた。iOS 実機のレーンは常に UDID を持つので、閉じて失う正当な操作は無い)
        func device(_ token: String) -> SimctlPolicy.Refusal? {
            guard let udid = context.udid else {
                return refuse("devicectl: this lane's device is not known (no UDID), so a command that names a device is refused")
            }
            return token == udid ? nil : refuse("devicectl targets another device: \(token)")
        }
        /// 親に書かせる出力先。`-`(標準出力)か、子が元々書ける場所だけ(親を使って任意の場所へ書かせない)
        func output(_ token: String) -> SimctlPolicy.Refusal? {
            token == "-" || SimctlPolicy.isChildWritable(token, context: context)
                ? nil : refuse("devicectl --json-output outside the sandbox's writable locations: \(token)")
        }
        switch args {
        case ["list", "devices", "--json-output", "-", "-q"]:
            return nil
        case let a where a.count == 8 && Array(a[0..<4]) == ["device", "info", "apps", "--device"]
                && a[5] == "--include-all-apps" && a[6] == "--json-output":
            return device(a[4]) ?? output(a[7])
        case let a where a.count == 7 && Array(a[0..<4]) == ["device", "info", "lockState", "--device"]
                && Array(a[5...]) == ["--json-output", "-"]:
            return device(a[4])
        case let a where a.count == 8 && Array(a[0..<4]) == ["device", "info", "details", "--device"]
                && Array(a[5...]) == ["--json-output", "-", "-q"]:
            return device(a[4])
        // 開閉の観測(FoldControl.observeIOSSimulator)。表示中の画面を読むだけ
        case let a where a.count == 8 && Array(a[0..<4]) == ["device", "info", "displays", "--device"]
                && Array(a[5...]) == ["--quiet", "--json-output", "-"]:
            return device(a[4])
        case let a where a.count == 7 && Array(a[0..<4]) == ["device", "info", "processes", "--device"]
                && a[5] == "--json-output":
            return device(a[4]) ?? output(a[6])
        case let a where a.count == 6 && Array(a[0..<4]) == ["device", "install", "app", "--device"]:
            if let refusal = device(a[4]) { return refusal }
            // 子が書ける場所のアプリは入れない(枠の中で作った実行物を実機で動かせる)
            return SimctlPolicy.isChildWritable(a[5], context: context)
                ? refuse("devicectl install from a location the sandboxed scenario can write: \(a[5])") : nil
        case let a where a.count == 6 && Array(a[0..<4]) == ["device", "uninstall", "app", "--device"]:
            return device(a[4]) ?? (SimctlPolicy.isBundleID(a[5]) ? nil : refuse("not a bundle ID: \(a[5])"))
        case let a where a.count == 6 && Array(a[0..<4]) == ["device", "process", "openURL", "--device"]:
            return device(a[4])
        // in-app の実機注入(InAppLauncher)。署名済み dylib をデータコンテナへ置く。宛先は固定・子が書ける場所の source は断る
        case let a where a.count == 16 && Array(a[0..<4]) == ["device", "copy", "to", "--device"]
                && a[5] == "--source"
                && Array(a[7...]) == ["--destination", "tmp/libFTInAppBridge.dylib",
                                      "--domain-type", "appDataContainer", "--domain-identifier", a[12],
                                      "--json-output", "-", "-q"]:
            if let refusal = device(a[4]) { return refusal }
            if !SimctlPolicy.isBundleID(a[12]) { return refuse("not a bundle ID: \(a[12])") }
            // 注入は実機のレーンだけ(Simulator は dylib を置かない)
            guard context.physical else { return refuse("devicectl copy to is only allowed on a physical device's lane") }
            // a[6] = source。**親が子の代わりに読む**ので、署名済み dylib の置き場の中だけ(子が読めないファイルを端末へ持ち出させない)
            return SimctlPolicy.isSignedBridgeLibrary(a[6], context: context)
                ? nil : refuse("devicectl copy to only sends the signed bridge from InAppBridge/build/signed: \(a[6])")
        // in-app の注入起動(DYLD_INSERT_LIBRARIES は親が置いたコンテナの dylib)。env は JSON 1引数
        case let a where a.count == 10 && Array(a[0..<4]) == ["device", "process", "launch", "--device"]
                && a[5] == "--terminate-existing" && a[6] == "--environment-variables"
                && a[9] == "-q":
            if let refusal = device(a[4]) { return refusal }
            if !SimctlPolicy.isBundleID(a[8]) { return refuse("not a bundle ID: \(a[8])") }
            // 実機は注入先がデバイスの中の dylib なので中身は問わない。Simulator は Mac 上のパスを注入するので検める
            return context.physical ? nil : simulatorLaunchEnvironment(a[7], context: context)
        // Simulator のアプリが入っているかの照会(InstalledAppCheck.simulatorInstallVerdict(udid:))。出力が標準出力だけの形で、ファイルへ書く `--include-all-apps` の8語の形とは別
        case let a where a.count == 11 && Array(a[0..<4]) == ["device", "info", "apps", "--device"]
                && a[5] == "-q" && a[6] == "--include-all-apps" && a[7] == "--bundle-id"
                && Array(a[9...]) == ["--json-output", "-"]:
            return device(a[4]) ?? (SimctlPolicy.isBundleID(a[8]) ? nil : refuse("not a bundle ID: \(a[8])"))
        // 実機のアプリの終了(IOSPhysicalRunningApps.terminate)。devicectl は --pid しか受けない。宛先はレーンの端末だけ
        case let a where a.count == 8 && Array(a[0..<4]) == ["device", "process", "terminate", "--device"]
                && a[5] == "--pid" && a[7] == "-q":
            return device(a[4]) ?? (!a[6].isEmpty && a[6].allSatisfy(\.isASCII) && a[6].allSatisfy(\.isNumber)
                ? nil : refuse("not a process id: \(a[6])"))
        // 表示条件(外観・文字サイズ)の読み取りと設定。組み立ては `DisplaySettingsCommands`(`DisplaySettingsDevice` が撃つ)
        case let a where a.count == 10 && Array(a[0..<4]) == ["device", "info", "appearance", "--device"]
                && a[5] == "--timeout" && isDisplayTimeout(a[6]) && Array(a[7...]) == ["--json-output", "-", "-q"]:
            return device(a[4])
        case let a where a.count >= 10 && Array(a[0..<4]) == ["device", "settings", "appearance", "--device"]
                && a[5] == "--timeout" && isDisplayTimeout(a[6]) && a[7] == "-q" && displaySettingPairsAllowed(Array(a[8...])):
            return device(a[4])
        default:
            return refuse("devicectl \(args.prefix(3).joined(separator: " ")) is not allowed from a sandboxed scenario")
        }
    }

    /// Simulator のレーンの `--environment-variables` の JSON。全部文字列・接頭辞なしの名前で、`simctl launch` と同じ規則で検める
    static func simulatorLaunchEnvironment(_ json: String, context: SimctlPolicy.Context) -> SimctlPolicy.Refusal? {
        guard let environment = launchEnvironmentObject(json) else {
            return SimctlPolicy.Refusal(reason: "devicectl process launch: --environment-variables is not a JSON object of strings")
        }
        for (name, value) in environment {
            if let refusal = SimctlPolicy.launchVariable(name, value, context: context) { return refusal }
        }
        return nil
    }

    /// JSON → `[String: String]`。値が文字列でない・オブジェクトでなければ nil
    static func launchEnvironmentObject(_ json: String) -> [String: String]? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var result: [String: String] = [:]
        for (key, value) in object {
            guard let string = value as? String else { return nil }
            result[key] = string
        }
        return result
    }

    /// `--timeout` の値(整数の秒)
    static func isDisplayTimeout(_ token: String) -> Bool {
        !token.isEmpty && token.count <= 3 && token.allSatisfy(\.isASCII) && token.allSatisfy(\.isNumber)
    }

    /// `--mode` / `--text-size` / `--larger-accessibility-sizes` の組(各1回まで・1組以上・値は語彙の段階名か on/off だけ)
    static func displaySettingPairsAllowed(_ rest: [String]) -> Bool {
        guard !rest.isEmpty, rest.count % 2 == 0 else { return false }
        let allowed: [String: Set<String>] = [
            "--mode": Set(FTAppearance.allCases.map(\.iosMode)),
            "--text-size": Set(FTTextSize.allCases.map(\.iosStep)),
            "--larger-accessibility-sizes": ["on", "off"],
        ]
        var seen: Set<String> = []
        var index = 0
        while index < rest.count {
            guard let values = allowed[rest[index]], values.contains(rest[index + 1]), seen.insert(rest[index]).inserted
            else { return false }
            index += 2
        }
        return true
    }
}

/// broker が代行するコマンドの振り分け(`xcrun simctl …` / `xcrun devicectl …` / `<…>/adb …` / bundletool)
public enum BrokerPolicy {
    static let tools: Set<String> = ["simctl", "devicectl"]

    /// `Shell.run` の引数列(先頭に `NAME=VALUE` が並びうる)から代行の対象を切り出す。対象でなければ nil
    public static func split(_ argv: [String]) -> (environment: [String: String], tool: String, arguments: [String])? {
        var environment: [String: String] = [:]
        var index = 0
        while index < argv.count, let eq = argv[index].firstIndex(of: "="),
              !argv[index].hasPrefix("/"), argv[index] != "xcrun" {
            let key = String(argv[index][..<eq])
            guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { break }
            environment[key] = String(argv[index][argv[index].index(after: eq)...])
            index += 1
        }
        // adb は絶対パスで起こされる(`AndroidDriver.findADB`)。名前だけで見分け、実行は親の adb で行う
        if argv.count >= index + 2, (argv[index] as NSString).lastPathComponent == "adb" {
            return (environment, "adb", Array(argv[(index + 1)...]))
        }
        // bundletool は実行ファイルか `java -jar <….jar>`(`BundletoolLocator`)。実行は親の bundletool で行う
        if argv.count >= index + 2, (argv[index] as NSString).lastPathComponent == "bundletool" {
            return (environment, "bundletool", Array(argv[(index + 1)...]))
        }
        if argv.count >= index + 4, (argv[index] as NSString).lastPathComponent == "java",
           argv[index + 1] == "-jar", argv[index + 2].lowercased().hasSuffix(".jar") {
            return (environment, "bundletool", Array(argv[(index + 3)...]))
        }
        guard argv.count >= index + 3, argv[index] == "xcrun", tools.contains(argv[index + 1]) else {
            return nil
        }
        return (environment, argv[index + 1], Array(argv[(index + 2)...]))
    }

    /// 親が実際に実行する引数列。adb と bundletool は子が送ったパスを捨てて親が見つけたものへ差し替える
    /// (子に任意の実行ファイルを `adb` / `bundletool` という名前で実行させない)
    public static func executableArgv(_ argv: [String], context: SimctlPolicy.Context) -> [String]? {
        guard let (_, tool, arguments) = split(argv) else { return nil }
        switch tool {
        case "adb": return context.adbPath.map { [$0] + arguments }
        case "bundletool": return BundletoolPolicy.executableArgv(arguments, context: context)
        default: return argv
        }
    }

    /// simctl のデバイスの語がレーンのデバイス名なら udid へ置き換える(`check` を通った引数列に掛ける)。
    /// 名前のまま実行すると、同名の別の Simulator を操作しうる
    static func addressingByUDID(_ argv: [String], context: SimctlPolicy.Context) -> [String] {
        guard let udid = context.udid, let name = context.deviceName,
              let (_, tool, arguments) = split(argv), tool == "simctl", arguments.first != "list" else { return argv }
        let index = arguments.first == "launch" && arguments.dropFirst().first == "--terminate-running-process" ? 2 : 1
        guard arguments.indices.contains(index), arguments[index] == name else { return argv }
        var result = argv
        result[argv.count - arguments.count + index] = udid
        return result
    }

    /// 引数列の中で親が Mac のファイルとして開く(消す)パスの種類
    enum HostPath {
        /// 入れる・注入する実行物(simctl / devicectl / adb の install・devicectl copy to の `--source`・注入するライブラリ・bundletool の `--apks=`)
        case binary
        /// 写真ライブラリへ送る元(simctl addmedia・adb push)
        case media
        /// `simctl spawn … defaults delete` のドメイン
        case preferences
    }

    /// 引数列の中の `HostPath` を全部 `transform` に掛けた引数列。**パスを受け取る形を方針に足したらここにも足す**
    /// (実体へ固定する・固定後に検める、の両方がこの1箇所で引数列の中のパスを見つける)
    static func mappingHostPaths(_ argv: [String], physical: Bool, _ transform: (HostPath, String) -> String) -> [String] {
        guard let (_, tool, original) = split(argv) else { return argv }
        let head = argv.count - original.count
        var prefix = Array(argv[..<head])
        let dyld = "SIMCTL_CHILD_DYLD_INSERT_LIBRARIES="
        for (i, token) in prefix.enumerated() where token.hasPrefix(dyld) {
            prefix[i] = dyld + transform(.binary, String(token.dropFirst(dyld.count)))
        }
        var args = original
        switch tool {
        case "simctl":
            if args.count == 3, args[0] == "install" { args[2] = transform(.binary, args[2]) }
            if args.count == 3, args[0] == "addmedia" { args[2] = transform(.media, args[2]) }
            if args.count == 5, args[0] == "spawn", args[2] == "defaults", args[3] == "delete" {
                args[4] = transform(.preferences, args[4])
            }
        case "devicectl":
            if args.count == 6, Array(args[0..<4]) == ["device", "install", "app", "--device"] { args[5] = transform(.binary, args[5]) }
            // 実機へ送る dylib の元(検めた `--source`)。実機の launch は env を検めないので、ここが送り込みの唯一の砦
            if args.count == 16, Array(args[0..<4]) == ["device", "copy", "to", "--device"], args[5] == "--source" {
                args[6] = transform(.binary, args[6])
            }
            // 注入するライブラリ(Simulator のレーン)。JSON を作り直す。
            // 実機のレーンはデバイスの中のパスで Mac の実体パスではないので触らない
            if !physical, args.count == 10, Array(args[0..<4]) == ["device", "process", "launch", "--device"],
               args[6] == "--environment-variables", let env = DevicectlPolicy.launchEnvironmentObject(args[7]),
               let dylib = env["DYLD_INSERT_LIBRARIES"],
               let data = try? JSONSerialization.data(
                   withJSONObject: env.merging(["DYLD_INSERT_LIBRARIES": transform(.binary, dylib)]) { $1 }, options: [.sortedKeys]),
               let json = String(data: data, encoding: .utf8) {
                args[7] = json
            }
        case "adb":
            if let i = args.firstIndex(of: "install"), args.count - 1 > i, let last = args.last, last.hasSuffix(".apk") {
                args[args.count - 1] = transform(.binary, last)
            }
            if let i = args.firstIndex(of: "push"), args.count == i + 3 { args[i + 1] = transform(.media, args[i + 1]) }
        case "bundletool":
            let apks = "--apks="
            args = args.map { $0.hasPrefix(apks) ? apks + transform(.binary, String($0.dropFirst(apks.count))) : $0 }
        default:
            break
        }
        return prefix + args
    }

    /// 引数列の中のパスを実体パスに固定する。設定のドメインは置き場(親フォルダ)だけを固定する ——
    /// ドメインの名前まで辿ると、名前が symlink のものを断る検査(`SimulatorPreferencesPath.isDomain`)が先の実体を見てしまう
    static func pinnedPaths(_ argv: [String], physical: Bool) -> [String] {
        mappingHostPaths(argv, physical: physical) { kind, path in
            guard kind == .preferences else { return ScenarioSandbox.canonicalPath(path) }
            let ns = path as NSString
            return ScenarioSandbox.canonicalPath(ns.deletingLastPathComponent) + "/" + ns.lastPathComponent
        }
    }

    /// 子の要求を検め、**実体パスへ固定した引数列をもう一度検めて**返す。実行してよいのはこの戻り値だけ。
    /// 子は途中の symlink の向きを変え続けられるので、検査・固定・実行が別々にパスを解決すると、検査では安全な場所・
    /// 実行では子が作ったアプリを指させられる。固定後の検査は**文字列のまま**も見る(`literalRefusal`)——
    /// 実在するパスの文字列が子の書ける場所の外なら、途中のどの段も子には差し替えられず、以後の解決は毎回同じ答えになる
    static func resolvedForExecution(_ argv: [String], context: SimctlPolicy.Context,
                                     pin: ([String], Bool) -> [String] = { pinnedPaths($0, physical: $1) })
        -> Result<[String], SimctlPolicy.Refusal> {
        if let refusal = check(argv, context: context) { return .failure(refusal) }
        let fixed = pin(addressingByUDID(argv, context: context), context.physical)
        if let refusal = check(fixed, context: context) ?? literalRefusal(fixed, context: context) { return .failure(refusal) }
        return .success(fixed)
    }

    private static func literalRefusal(_ argv: [String], context: SimctlPolicy.Context) -> SimctlPolicy.Refusal? {
        var refusal: SimctlPolicy.Refusal?
        _ = mappingHostPaths(argv, physical: context.physical) { kind, path in
            // 実体が無いパスは途中の symlink が残りうる(先を後から作れる)。`/.` で始まるのは `/.vol`・`/.nofollow` 等のカーネルの別名で、
            // 同じ物が別の綴りになる。どちらも「文字列が子の書ける場所の外」が安全を意味しない
            if kind != .preferences, path.hasPrefix("/.") {
                refusal = SimctlPolicy.Refusal(reason: "a path through a file-system alias: \(path)")
                return path
            }
            if kind != .preferences, !FileManager.default.fileExists(atPath: path) {
                refusal = SimctlPolicy.Refusal(reason: "a path that does not exist: \(path)")
                return path
            }
            switch kind {
            case .binary:
                if SimctlPolicy.isLiterallyChildWritable(path, context: context) {
                    refusal = SimctlPolicy.Refusal(reason: "a path that resolves into a location the sandboxed scenario can write: \(path)")
                }
            case .media:
                if !context.datasetRoots.contains(where: { path.hasPrefix(ScenarioSandbox.canonicalPath($0) + "/") }) {
                    refusal = SimctlPolicy.Refusal(reason: "a path that resolves outside the dataset folder: \(path)")
                }
            case .preferences:
                refusal = SimctlPolicy.preferencesDomain(path, context: context, literally: true) ?? refusal
            }
            return path
        }
        return refusal
    }

    /// 実行する直前の形(`resolvedForExecution` の戻り値に掛ける)。
    /// devicectl の `--json-output <子のパス>` は親だけの一時ファイル(`outputDirectory` の下)へ差し替え、元のパスを
    /// `childOutput` で返す —— **親は子の書ける場所へ書かない**(書くと symlink を辿らされる)。中身は応答で子へ返し、子が枠の中で書く
    static func redirectingOutput(_ argv: [String], outputDirectory: String)
        -> (argv: [String], childOutput: String?, parentOutput: String?) {
        guard let (_, tool, original) = split(argv), tool == "devicectl",
              let i = argv.lastIndex(of: "--json-output"), i >= argv.count - original.count,
              i + 1 < argv.count, argv[i + 1] != "-" else { return (argv, nil, nil) }
        var result = argv
        let path = (outputDirectory as NSString).appendingPathComponent("ftb-out-\(UUID().uuidString).json")
        result[i + 1] = path
        return (result, argv[i + 1], path)
    }

    public static func check(_ argv: [String], context: SimctlPolicy.Context) -> SimctlPolicy.Refusal? {
        guard let (environment, tool, arguments) = split(argv) else {
            return SimctlPolicy.Refusal(reason: "not a simctl or devicectl command")
        }
        if tool == "simctl" { return SimctlPolicy.check(argv, context: context) }
        guard environment.isEmpty else {
            return SimctlPolicy.Refusal(reason: "environment variables are not accepted for \(tool)")
        }
        if tool == "adb" {
            guard context.adbPath != nil else {
                return SimctlPolicy.Refusal(reason: "adb was not found on this Mac (set ANDROID_HOME or ANDROID_SDK_ROOT)")
            }
            return AdbPolicy.check(arguments, context: context)
        }
        if tool == "bundletool" {
            guard context.bundletool != nil, context.adbPath != nil else {
                return SimctlPolicy.Refusal(reason: "bundletool or adb was not found on this Mac"
                    + " (brew install bundletool, or set FT_BUNDLETOOL / ANDROID_HOME)")
            }
            return BundletoolPolicy.check(arguments, context: context)
        }
        return DevicectlPolicy.check(arguments, context: context)
    }
}

// MARK: - 親側

/// シナリオ1本(子1つ)ごとに立てる。レーンのデバイスに固定した方針で答えるので、子が他のレーンの
/// ソケットへ繋いでも自分のデバイス以外は触れない(プロファイルは自分のソケットしか開けない)
// @unchecked: 格納プロパティはすべて不変(`execute` は @Sendable)。接続ごとのスレッドは引数の fd だけを触る
// @unchecked: 格納プロパティは不変(`acceptor` は init の中で1回だけ書く)
public final class SandboxBroker: @unchecked Sendable {
    public let socketPath: String
    private let context: SimctlPolicy.Context
    /// 待ち受けと受付のスレッド(待ち受けの fd を閉じるのは受付のスレッドだけ = AcceptLoop の宣言)
    private var acceptor: AcceptLoop?
    private let execute: @Sendable ([String], Double?, Data?) -> (status: Int32, output: Data)

    /// 子へ「コマンドが完了しなかった」(時間切れ・起動の失敗)を返すときの終了コード。子の呼び手が「撃ったか分からない」を
    /// 見分ける契約(`BridgeClient.stopOnSimulator`)。値はシェルの「実行できなかった」に揃えた
    public static let didNotCompleteStatus: Int32 = 127

    /// 既定の実行。投げた理由(時間切れ = ShellError.timedOut・起動の失敗)をそのまま子へ返す。一律に「起動できない」と
    /// 答えると、負荷で simctl が時間切れになった事実が「xcrun が無い」に化けて失敗の記録が事実と食い違う
    static func runForChild(_ argv: [String], timeout: Double?, stdin: Data?) -> (status: Int32, output: Data) {
        do {
            return try Shell.runRaw(argv, timeout: timeout, stdin: stdin)
        } catch {
            return (didNotCompleteStatus,
                    Data("\(argv.first ?? "the command") did not complete: \(error.localizedDescription)".utf8))
        }
    }

    /// 1往復で読む要求の上限(バイト)。`simctl` の引数列と base64 の stdin が収まればよい
    static let maxRequestBytes = 1 << 20

    public init(context: SimctlPolicy.Context, directory: String,
                execute: (@Sendable ([String], Double?, Data?) -> (status: Int32, output: Data))? = nil) throws {
        self.context = context
        self.execute = execute ?? Self.runForChild
        socketPath = (directory as NSString).appendingPathComponent("ftb-\(UUID().uuidString.prefix(8)).sock")
        let listener = try UnixSocket.listen(path: socketPath)
        do {
            acceptor = try AcceptLoop(listener: listener, name: "fleetest-sandbox-broker") { [weak self] client in
                guard let self else { close(client); return false }
                Thread.detachNewThread { self.serve(client) }
                return true
            }
        } catch {
            close(listener)
            unlink(socketPath)
            throw error
        }
    }

    /// 待ち受けを止め、閉じ終わってからソケットのファイルを消す(何度呼んでもよい)
    public func stop() {
        acceptor?.stop()
        unlink(socketPath)
    }

    private func serve(_ client: Int32) {
        defer { close(client) }
        guard let line = UnixSocket.readLine(client, limit: Self.maxRequestBytes),
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let argv = object["argv"] as? [String] else {
            UnixSocket.writeLine(client, ["refused": "malformed request"])
            return
        }
        let resolved: [String]
        switch BrokerPolicy.resolvedForExecution(argv, context: context) {
        case .success(let fixed):
            resolved = fixed
        case .failure(let refusal):
            // 親のログにも残す: 子のドライバには失敗を捨てる呼び出し(`try?`)があり、子へ返すだけでは
            // 方針の足し忘れが黙った縮退になる
            let shown = argv.map { ($0 as NSString).lastPathComponent == "adb" ? "adb" : $0 }.joined(separator: " ")
            ConsoleOut.err("sandbox: refused \(shown) — \(refusal.reason)")
            UnixSocket.writeLine(client, ["refused": refusal.reason])
            return
        }
        let pinned = BrokerPolicy.redirectingOutput(resolved, outputDirectory: NSTemporaryDirectory())
        guard let executable = BrokerPolicy.executableArgv(pinned.argv, context: context) else {
            UnixSocket.writeLine(client, ["refused": "cannot resolve the command to run"])
            return
        }
        let stdin = (object["stdin"] as? String).flatMap { Data(base64Encoded: $0) }
        let result = execute(executable, object["timeout"] as? Double, stdin)
        var response: [String: Any] = [
            "status": Int(result.status), "output": result.output.base64EncodedString(),
        ]
        if let parentOutput = pinned.parentOutput, let childOutput = pinned.childOutput {
            defer { unlink(parentOutput) }
            if let data = FileManager.default.contents(atPath: parentOutput) {
                response["outputFile"] = ["path": childOutput, "data": data.base64EncodedString()]
            }
        }
        UnixSocket.writeLine(client, response)
    }
}

// MARK: - 子側

/// `Shell.runRaw` の入口で呼ぶ。**`FT_SANDBOX_BROKER` が立っているときだけ**働く(立てるのは
/// サンドボックスで包むときの `ScenarioHost`)。simctl / devicectl / adb / bundletool 以外は nil を返して素通しする
public enum SandboxGateway {
    public static let environmentKey = "FT_SANDBOX_BROKER"
    /// 立っていると adb / bundletool を親へ送らず子が自分で実行する(`MachineSettings.allowDirectAdb`)
    public static let directAdbKey = "FT_SANDBOX_DIRECT_ADB"
    /// 断られたときの終了コード(シェルの「実行できない」と同じ 126)
    public static let refusedStatus: Int32 = 126

    static let socketPath: String? = {
        let path = ProcessInfo.processInfo.environment[environmentKey]
        return (path?.isEmpty ?? true) ? nil : path
    }()

    static let directAdb = ProcessInfo.processInfo.environment[directAdbKey] == "1"

    static func intercept(_ argv: [String], timeout: Double?, stdin: Data?) -> (Int32, Data)? {
        guard let socketPath else { return nil }
        if directAdb, passesThroughWhenDirect(argv) { return nil }
        return forward(argv, timeout: timeout, stdin: stdin, socketPath: socketPath)
    }

    /// `allowDirectAdb` のとき子が自分で実行する呼び出し(adb と bundletool)
    static func passesThroughWhenDirect(_ argv: [String]) -> Bool {
        guard let tool = BrokerPolicy.split(argv)?.tool else { return false }
        return tool == "adb" || tool == "bundletool"
    }

    static func forward(_ argv: [String], timeout: Double?, stdin: Data?,
                        socketPath: String) -> (Int32, Data)? {
        guard BrokerPolicy.split(argv) != nil else { return nil }
        var request: [String: Any] = ["argv": argv]
        if let timeout { request["timeout"] = timeout }
        if let stdin { request["stdin"] = stdin.base64EncodedString() }
        guard let client = try? UnixSocket.connect(path: socketPath) else {
            return (refusedStatus, Data("sandbox: cannot reach the fleetest broker at \(socketPath)".utf8))
        }
        defer { close(client) }
        UnixSocket.writeLine(client, request)
        guard let line = UnixSocket.readLine(client, limit: Int.max),
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            return (refusedStatus, Data("sandbox: the fleetest broker closed the connection".utf8))
        }
        if let refused = object["refused"] as? String {
            return (refusedStatus, Data("sandbox: refused — \(refused)".utf8))
        }
        // 親が代わりに作った出力ファイル(devicectl の --json-output)は子が自分で書く = 書き込みは枠が検める
        if let file = object["outputFile"] as? [String: String], let path = file["path"],
           let data = file["data"].flatMap({ Data(base64Encoded: $0) }) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
        let output = (object["output"] as? String).flatMap { Data(base64Encoded: $0) } ?? Data()
        return (Int32(object["status"] as? Int ?? Int(refusedStatus)), output)
    }
}

// MARK: - ソケット

enum UnixSocket {
    struct PathTooLong: Error {}

    private static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw PathTooLong() }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in bytes.enumerated() { buffer[index] = byte }
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    static func listen(path: String, backlog: Int32 = 16) throws -> Int32 {
        var address = try address(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        // **待受に掛ける**(accept したソケットが引き継ぐ)。相手が先に閉じた後では setsockopt が
        // 失敗し、応答の write が SIGPIPE で親ごと落とす = 子が接続を切るだけで run を殺せる
        var noSigpipe: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigpipe, socklen_t(MemoryLayout<Int32>.size))
        unlink(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        // 同じユーザーの他プロセスからも繋がせない理由は無いが、他ユーザーには開けない
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(descriptor, backlog) == 0 else {
            let code = errno
            close(descriptor)
            throw POSIXError(.init(rawValue: code) ?? .EIO)
        }
        return descriptor
    }

    /// `closeOnExec`: 子プロセスへ fd を継がせない(長生きの子が接続を握ったままだと、持ち主が死んでも相手の接続が閉じない。
    /// socket() の直後に付ける = connect までの間に起こした子にも継がれない)
    static func connect(path: String, closeOnExec: Bool = false) throws -> Int32 {
        var address = try address(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        if closeOnExec { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
        var noSigpipe: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigpipe, socklen_t(MemoryLayout<Int32>.size))
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            let code = errno
            close(descriptor)
            throw POSIXError(.init(rawValue: code) ?? .EIO)
        }
        return descriptor
    }

    static func readLine(_ descriptor: Int32, limit: Int) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while data.count <= limit {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return data.isEmpty ? nil : data }
            if let newline = buffer[..<count].firstIndex(of: 0x0A) {
                data.append(contentsOf: buffer[..<newline])
                return data
            }
            data.append(contentsOf: buffer[..<count])
        }
        return nil
    }

    static func writeLine(_ descriptor: Int32, _ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        var noSigpipe: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigpipe, socklen_t(MemoryLayout<Int32>.size))
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let written = write(descriptor, raw.baseAddress! + offset, raw.count - offset)
                if written < 0, errno == EINTR { continue }
                guard written > 0 else { return }
                offset += written
            }
        }
    }
}
