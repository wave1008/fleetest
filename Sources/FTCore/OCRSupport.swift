// Vision の文字認識(OCR)を使ってよいかの単一判定点(FMVisionSupport と同じ形)。
//
// 読んだ文字を照合する・位置を決める使い方(テキストの可視性検証の OCR 段・tap(linkText:)・type の読み返しの画面確認・
// doctor の読み手確認)は macOS 27+ でだけ撃つ(macOS 26.7.2 の M4Max で `@alice` を `dalice`・"up" を "dn" と読み違えた = DR-334)。
// **欄に文字が1行でもあるかだけを見る使い方(消え残りの確かめ)とその下回り(コンパイル・読み手の確かめ)は macOS 26 でも撃つ**
// (読み違えても「ある/ない」は変わらない。飾りの文字を読み違えると赤に倒れるだけ)。
// 入口は RegionText.recognizeObservations の1箇所で、そこが保険の門(`OCRUse` を見て OCRUnsupportedError)。
// 呼び手は「非対応」を「OCR の故障」(readerIsAlive が false)と混ぜない。

import Foundation

public enum OCRSupport {
    /// 陽性対照の注入口: macOS 27+ の上でも macOS 26 として振る舞う(文字の照合だけ止まる)
    public static let fakeUnsupportedKey = "FT_FAKE_OCR_UNSUPPORTED"

    /// 純粋関数(テスト用)。`osSupported` の省略は OS の答え
    public static func isSupported(environment: [String: String], osSupported: Bool? = nil) -> Bool {
        (osSupported ?? osAnswer) && environment[fakeUnsupportedKey] != "1"
    }

    /// テストの差し替え口(タスクの中だけ効く = 並行するテストに漏れない)。nil = 実際の答え。
    /// 効くのは `isSupported` プロパティだけ(`isSupported(environment:)` と RegionText の段の決め方は見ない)。
    /// `Task.detached`(TaskBudget)の中へは引き継がれない = true にしても OCR の無い機械で OCR が動くようにはならない
    @TaskLocal public static var supportedOverride: Bool?

    /// 既定の環境(プロセスの環境変数)で読む
    public static var isSupported: Bool { supportedOverride ?? isSupported(environment: ProcessInfo.processInfo.environment) }

    public static let osSupportsOCR: Bool = {
        if #available(macOS 27, *) { return true }
        return false
    }()

    /// テストの差し替え口(プロセス全体 = `Task.detached` の中・`isSupported(environment:)`・段の決め方にも効く。production では nil =
    /// `OCRSupportTests` が固定)。**OCR の経路を前提にしたテストのクラスは `withOSSupportForTesting` で包む** —— 包まないと macOS 26 の
    /// 機械だけで落ちる(M4Max)。Vision 自体は macOS 26 でも読める。止めているのはツールの方針(冒頭)だけ
    static let osSupportsOCRForTesting = LockedValue<Bool?>(nil)
    static var osAnswer: Bool { osSupportsOCRForTesting.value ?? osSupportsOCR }

    public static func withOSSupportForTesting(_ body: () -> Void) {
        osSupportsOCRForTesting.value = true
        defer { osSupportsOCRForTesting.value = nil }
        body()
    }

    /// 無効理由(ユーザー向け文言。失敗文・注記・doctor 出力で共用)。OS が対応していないのではなくツールの方針なので「requires」と言わない
    public static let requirement = "fleetest matches or locates text with on-device OCR (Vision text recognition) only on macOS 27+"

    /// その使い方で Vision を撃ってよいか。`.presenceOnly` は OS を問わない(冒頭)
    public static func allows(_ use: OCRUse) -> Bool {
        switch use {
        case .textMatching: return isSupported
        case .presenceOnly: return true
        }
    }
}

/// OCR の使い方。**読んだ文字を照合するか位置に使うなら `.textMatching`**(読み違えると答えが変わる)。
/// `.presenceOnly` は「1行でも読めたか」だけを使う確かめ(消え残り)と、既知の絵を読ませる下回り(コンパイル・読み手の確かめ)
public enum OCRUse: Sendable {
    case textMatching
    case presenceOnly
}

/// OCR が非対応の環境で Vision を撃とうとした。`[]`(何も読めなかった)と区別するための専用のエラー
public struct OCRUnsupportedError: Error, CustomStringConvertible {
    public init() {}
    public var description: String { OCRSupport.requirement }
}
