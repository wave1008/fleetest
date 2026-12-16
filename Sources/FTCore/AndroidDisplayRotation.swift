// AndroidDisplayRotation.swift
// `adb shell dumpsys window displays` の出力から、最初のディスプレイの「前面が要求している向き」
// (`mLastOrientation` = ActivityInfo.SCREEN_ORIENTATION_*)と表示の回転(`mRotation`)を読む純粋パーサと、
// 回転の指示がアプリの宣言で断られるかの判定。AndroidDriver.rotate が使う。
// **宣言が向きを固定しているなら待っても回らない**(ランチャーは nosensor = 5 で、user_rotation を
// 書いても表示は 0 のまま。実測 Pixel 9 emulator / Pixel 3a・4a)ので、期限まで待たずに断れる。

import Foundation

public enum AndroidDisplayRotation {

    public struct State: Equatable, Sendable {
        /// 前面が要求している向き(SCREEN_ORIENTATION_*)。読めなければ nil
        public let requestedOrientation: Int?
        /// 表示の回転(Surface.ROTATION_* = 0...3)。読めなければ nil
        public let rotation: Int?
        /// 自然な向き(回転前)の大きさ = `init=WxH`。gRPC タッチの座標系(AndroidTouchRotation)。読めなければ nil
        public let naturalSize: AndroidTouchRotation.Size?

        public init(requestedOrientation: Int?, rotation: Int?, naturalSize: AndroidTouchRotation.Size? = nil) {
            self.requestedOrientation = requestedOrientation
            self.rotation = rotation
            self.naturalSize = naturalSize
        }
    }

    /// 最初の `Display: mDisplayId=` ブロックだけを読む(折りたたみ端末などの2枚目を混ぜない)。
    /// `mRotation=ROTATION_0` の形(構成のダンプ)は数えず、行頭の `mRotation=<数字>` だけを採る
    public static func parse(_ dumpsys: String) -> State {
        let lines = dumpsys.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.firstIndex(where: { $0.hasPrefix("Display: mDisplayId=") }) else {
            return State(requestedOrientation: nil, rotation: nil)
        }
        var requested: Int?
        var rotation: Int?
        var natural: AndroidTouchRotation.Size?
        for line in lines[(start + 1)...] {
            if line.hasPrefix("Display: mDisplayId=") { break }
            if requested == nil, line.hasPrefix("mLastOrientation=") {
                requested = leadingInt(line.dropFirst("mLastOrientation=".count))
            }
            if natural == nil, line.hasPrefix("init=") {
                let size = line.dropFirst("init=".count).prefix { !$0.isWhitespace }.split(separator: "x")
                if size.count == 2, let w = Int32(size[0]), let h = Int32(size[1]), w > 0, h > 0 {
                    natural = AndroidTouchRotation.Size(width: w, height: h)
                }
            }
            if rotation == nil, line.hasPrefix("mRotation=") {
                rotation = leadingInt(line.dropFirst("mRotation=".count))
            }
        }
        return State(requestedOrientation: requested, rotation: rotation, naturalSize: natural)
    }

    /// 前面の宣言がこの向きを禁じているときの理由(禁じていない・不明なら nil = 待つ側)。
    /// 縦専用(1/7/9/12)へ横を、横専用(0/6/8/11)へ縦を求めたとき、および nosensor(5)/ locked(14)で
    /// 表示がまだ目標でないとき(どちらも user_rotation に従わない)
    /// `naturalSize` = 回転前の大きさ(`State.naturalSize`)。読めなければ回転の偶奇からは判定しない(待つ側)
    public static func refusal(requestedOrientation: Int, rotation: Int?, naturalSize: AndroidTouchRotation.Size?,
                               wantsLandscape: Bool) -> String? {
        let name = orientationName(requestedOrientation)
        if wantsLandscape, portraitOnly.contains(requestedOrientation) {
            return "the app in front requests a portrait-only orientation (\(name)), so it does not rotate to landscape"
        }
        if !wantsLandscape, landscapeOnly.contains(requestedOrientation) {
            return "the app in front requests a landscape-only orientation (\(name)), so it does not rotate to portrait"
        }
        if ignoresUserRotation.contains(requestedOrientation),
           let rotation, let naturalSize, displayIsLandscape(rotation: rotation, naturalSize: naturalSize) != wantsLandscape {
            return "the app in front requests \(name), which does not follow the rotation fleetest sets"
                + " (the display stays at rotation \(rotation))"
        }
        return nil
    }

    /// その回転で表示が横か。**本来の向きが横の端末(タブレット)では回転 0 が横**(偶奇だけで決めると逆になる。
    /// Pixel Tablet の Emulator: `init=2560x1600`・回転 1 で縦)
    public static func displayIsLandscape(rotation: Int, naturalSize: AndroidTouchRotation.Size) -> Bool {
        (rotation % 2 == 1) != (naturalSize.width > naturalSize.height)
    }

    /// `rotateTo` が書く `user_rotation`(0 か 1。どちらの横でもよい = `FTOrientation` の契約)。本来の向きが読めなければ
    /// 縦の端末として書く —— 書いた後は表示の縦横で確かめて待つので、外れても黙って成功にはならない(期限で 422)
    public static func userRotation(wantsLandscape: Bool, naturalSize: AndroidTouchRotation.Size?) -> Int {
        let naturalLandscape = naturalSize.map { $0.width > $0.height } ?? false
        return wantsLandscape == naturalLandscape ? 0 : 1
    }

    static let portraitOnly: Set<Int> = [1, 7, 9, 12]
    static let landscapeOnly: Set<Int> = [0, 6, 8, 11]
    static let ignoresUserRotation: Set<Int> = [5, 14]

    public static func orientationName(_ value: Int) -> String {
        let names = [-1: "unspecified", 0: "landscape", 1: "portrait", 2: "user", 3: "behind", 4: "sensor",
                     5: "nosensor", 6: "sensorLandscape", 7: "sensorPortrait", 8: "reverseLandscape",
                     9: "reversePortrait", 10: "fullSensor", 11: "userLandscape", 12: "userPortrait",
                     13: "fullUser", 14: "locked"]
        return names[value].map { "\($0) = \(value)" } ?? "\(value)"
    }

    private static func leadingInt(_ text: Substring) -> Int? {
        let digits = text.prefix { $0 == "-" || $0.isNumber }
        return Int(digits)
    }
}
