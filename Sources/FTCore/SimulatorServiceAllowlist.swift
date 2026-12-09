import Foundation

/// iOS Simulator の中で無効化してよい launchd サービスの許可表(唯一の定義元)。
/// **利用者は無効にするサービスを選べない**(`slimSimulator` のチェックだけ。ここに無いラベルは触らない)。
/// 載せる条件: サードパーティ向けの公開 API の窓口でなく、SpringBoard・XCTest・ブリッジが要らないもの。
/// 載せてはいけない例(公開 API の窓口): searchd(Core Spotlight)・siriactionsd・corespeechd・sirittsd・calaccessd・
/// chronod(WidgetKit)・homed・healthd(HealthKit)・locationd・usernotificationsd・storekitd・maild・
/// contactsd・assetsd・adprivacyd。
/// **Watch 連携(`NanoLaunchDaemons` / `NanoLaunchDaemonsAltAccount` のフォルダ)も載せない**: `nanoregistrylaunchd` が起動のたびに
/// `launch_enable_directory` でフォルダごと有効へ戻す(2026-12-09 に陽性対照で観測。止めても run の途中で6本が戻った)。表を足す変更はテスト(`SimulatorServiceAllowlistTests`)のリテラルも更新する
public enum SimulatorServiceAllowlist {
    public static let ordered: [String] = [
        "com.apple.newsd",  // News
        "com.apple.nanotimekitcompaniond",  // Watch の文字盤
        "com.apple.SafariBookmarksSyncAgent",  // ブックマークの iCloud 同期
        "com.apple.Maps.mapssyncd",  // マップのお気に入り同期
        "com.apple.findmy.findmylocated",  // 探す
        "com.apple.healthcontentd",  // ヘルスケアの記事
        "com.apple.healthappd",  // ヘルスケア App 専用(HealthKit は healthd なので残る)
        "com.apple.fitnesscoachingd",  // フィットネスのコーチング
        "com.apple.fitnessintelligenced",  // フィットネスの推論
        "com.apple.tvremoted",  // Apple TV リモート
        "com.apple.photoanalysisd",  // 写真のバックグラウンド解析(PhotoKit は assetsd なので残る)
        "com.apple.geoanalyticsd",  // マップの分析
        "com.apple.diagnosticextensionsd",  // 診断拡張
        "com.apple.ap.promotedcontentd",  // App Store の広告(AdAttributionKit は adprivacyd なので残る)
        "com.apple.parsecd",  // Spotlight / Safari の Web 候補
        "com.apple.parsec-fbf",  // Spotlight / Safari の Web 候補(フィードバック)
        "com.apple.siriinferenced",  // Siri の推論
        "com.apple.siriknowledged",  // Siri の知識
        "com.apple.spotlightknowledged",  // Spotlight の知識(Core Spotlight は searchd なので残る)
        "com.apple.spotlightknowledged.updater",  // Spotlight の知識の更新
        "com.apple.PosterBoard",  // ロック画面の壁紙ギャラリー(現在の壁紙の描画は残る。ホーム画面・アプリ起動は確認済み)
        "com.apple.Safari.passwordbreachd",  // Safari のパスワード漏えい検査
        "com.apple.icloudmailagent",  // iCloud メール(maild は残る)
    ]

    public static let labels: Set<String> = Set(ordered)

    /// `slimSimulator`(既定 true)のとき無効にする集合 = 許可表の全部
    public static let defaultDisabled: Set<String> = labels
}
