import Foundation

/// 内蔵画面を2枚以上持つシミュレータ(折りたたみの iPhone Duo = 外側 `LCD` / 内側 `LCD-1`)で、
/// **いま表示中の画面**を選ぶ。`simctl io screenshot|recordVideo` も `devicectl device capture` も、
/// 画面の指定が無いと「Cannot choose between 2 displays」で exit 22 になる(Xcode 27.2 beta 3 で実測)。
/// **主画面(`--display=primary`)に固定しない** —— 開くとアプリは内側へ移るので、閉じた側の黒い画面を撮る。
/// 表示中かどうかは `devicectl device info displays` の `active` だけが言う(simctl の enumerate は
/// 両方とも Power state: On と答える)。単画面の機種は `active` 欄自体を持たない。
/// 同期相手: Sources/fleetest-simstream/main.m の ftActiveDisplaySize(同じ判定の ObjC 版)
public enum SimulatorActiveDisplay {
    public struct Display: Equatable, Sendable {
        /// simctl の `--display=` が受け取る Screen ID
        public let displayID: Int
        public let pixelWidth: Int
        public let pixelHeight: Int
        /// devicectl の `pointScale`(Duo は 3)。無ければ nil = pt の大きさは分からない(1 と決めない)
        public let pointScale: Double?

        public init(displayID: Int, pixelWidth: Int, pixelHeight: Int, pointScale: Double? = nil) {
            self.displayID = displayID
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.pointScale = pointScale
        }

        /// 表示中の画面の大きさ(pt)。SpringBoard の木の画面と比べる(`AppIconLocator.treeMatchesShownDisplay`)
        public var pointSize: (width: Double, height: Double)? {
            guard let pointScale, pointScale > 0 else { return nil }
            return (Double(pixelWidth) / pointScale, Double(pixelHeight) / pointScale)
        }
    }

    /// `devicectl device info displays --json-output -` の全体 → 指定すべき画面。
    /// 内蔵画面が1枚以下なら nil(指定しない = 従来どおり)。複数あって表示中が1枚に決まらなければ nil
    /// (指定しないので simctl は exit 22 で落ち、呼び手の既存の失敗の扱いに乗る。推測で片方を撮らない)
    public static func select(fromDevicectlJSON data: Data) -> Display? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let displays = result["displays"] as? [[String: Any]] else { return nil }
        let integrated = displays.filter { ($0["type"] as? [String: Any])?["integrated"] != nil }
        guard integrated.count > 1 else { return nil }
        let active = integrated.filter { ($0["active"] as? Bool) == true }
        guard active.count == 1, let chosen = active.first,
              let id = chosen["displayId"] as? Int,
              let size = chosen["nativeSize"] as? [Int], size.count == 2 else { return nil }
        let scale = (chosen["pointScale"] as? NSNumber)?.doubleValue
        return Display(displayID: id, pixelWidth: size[0], pixelHeight: size[1], pointScale: scale)
    }

    /// 1回の問い合わせ(実測 0.14 秒・M2 Ultra)。失敗・単画面は nil
    public static func resolve(udid: String) -> Display? { resolve(udid: udid, timeout: 15) }

    static func resolve(udid: String, timeout: Double) -> Display? {
        guard let out = try? Shell.runData(
            ["xcrun", "devicectl", "device", "info", "displays", "--device", udid, "--quiet", "--json-output", "-"],
            timeout: timeout), out.status == 0 else { return nil }
        return select(fromDevicectlJSON: out.data)
    }

    /// `simctl io <udid> <op>` の op の直後に足す引数(単画面・解決できないときは空)
    public static func simctlIOArguments(udid: String) -> [String] {
        resolve(udid: udid).map { ["--display=\($0.displayID)"] } ?? []
    }

    /// 撮影。**まず devicectl**(simctl 0.83 → 0.50 秒・7台同時の中央値)で撮り、**失敗したら種類を問わず simctl へ倒す**
    /// (読むだけで副作用が無い)。devicectl が撮れたときは表示中の画面の問い合わせを撃たない。
    /// 倒れた先は従来と同じ: 表示中の画面を引いて(`resolve` = 問い合わせ1回)複数画面なら `simctl io --display=`、
    /// 引けない・単画面なら指定なしの simctl を1回。fold の開閉にも毎回追従する。
    /// 複数画面(iPhone Duo)で devicectl が何を撮るかは未確認(PT-13)。
    /// **`timeout` は全段で共有する1つの期限**(段ごとに渡すと最悪3倍待つ)。期限で止めた段は `Shell` の kill と出力の回収の
    /// 猶予(計 3 秒)だけ延びる。期限が尽きた段の先は撃たない(devicectl の時間切れなら simctl へ倒れない)。
    /// 子(サンドボックス)からは撃たない(`DevicectlPolicy` に `capture screenshot` は無い。親だけ)
    public static func screenshot(udid: String, path: String, timeout: Double) -> Shell.Result? {
        let deadline = Date().addingTimeInterval(timeout)
        let first = try? Shell.run(
            ["xcrun", "devicectl", "device", "capture", "screenshot", "--device", udid, "-q", "--destination", path],
            timeout: timeout)
        if let first, first.status == 0 { return first }
        // devicectl の時間切れはここで期限が尽きている(kill の猶予の分だけ過ぎる)ので simctl へ倒れない
        guard let afterCapture = remaining(until: deadline) else { return nil }
        let display = resolve(udid: udid, timeout: afterCapture).map { ["--display=\($0.displayID)"] } ?? []
        guard let afterResolve = remaining(until: deadline) else { return nil }
        return try? Shell.run(["xcrun", "simctl", "io", udid, "screenshot"] + display + [path], timeout: afterResolve)
    }

    /// 期限までの残り(秒)。尽きていれば nil
    static func remaining(until deadline: Date, now: Date = Date()) -> Double? {
        let left = deadline.timeIntervalSince(now)
        return left > 0 ? left : nil
    }
}
