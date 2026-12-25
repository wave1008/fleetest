// SimctlTimeout.swift
// 周期の外で撃つ simctl の締切(秒)。CoreSimulatorService が詰まると simctl は無期限に返らず、呼び手(MCP の直列の列・
// シナリオの子・デバイスの回復)ごと止まる。尽きると `ShellError.timedOut`(コマンド名と秒数入り)で失敗にする。
// モニターの周期から呼ぶ一覧は `SimulatorCatalog.simctlTimeoutSeconds`(短い)、台を1つ止めるのは `SimulatorShutdownRetry`。

public enum SimctlTimeout {
    /// 転送を伴わない1コマンド(listapps・openurl・uninstall・privacy・launch・create・list)。根拠: 遅い listapps で約 2.7 秒、
    /// 混雑時の伸び(撮影の実測で約9倍)を見ても 30 秒に届かない。その倍
    public static let command: Double = 60
    /// ファイルを写すもの(install・addmedia)。所要はファイルの大きさと同時の台数で伸び、上限を実測で決められないので、
    /// 実機のインストールと同じ値(`BridgeClient.Timeout.physicalInstall`)= 詰まりを終わらせるためだけの上限
    public static let copy: Double = BridgeClient.Timeout.physicalInstall
    /// `shutdown all`。根拠: ブリッジを掴んだままの1台で約 50 秒(止めてからなら約 5 秒)。1台ぶんの 30 秒では足りないので倍を見る。
    /// 尽きても成否は一覧の実状態で決める(呼び手が3回まで繰り返す)
    public static let shutdownAll: Double = 100
}
