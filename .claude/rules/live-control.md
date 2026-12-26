---
paths:
  - "Sources/FTBridgeClient/BridgeDiscovery.swift"
  - "Sources/FTBridgeClient/IOSPhysicalRunningApps.swift"
  - "Sources/fleetest/LiveBridge*.swift"
  - "Sources/fleetest-devicepoll/main.swift"
  - "Sources/fleetest/ApiLive*.swift"
  - "Sources/fleetest/LiveOperation*.swift"
  - "Sources/fleetest/BridgeCommand.swift"
  - "Sources/fleetest/LiveBridgeAutoStarter.swift"
  - "Sources/fleetest/LiveSessionFollower.swift"
  - "Tests/FTAndroidTests/BridgeCodePathVerdictTests.swift"
  - "Tests/FTAndroidTests/BridgeRouterGuardsJavaSyncTests.swift"
  - "Tests/FTBridgeClientTests/BridgeClientPhysicalTokenTests.swift"
  - "Tests/FTBridgeClientTests/BridgeClientTimeoutTests.swift"
  - "Tests/FTBridgeClientTests/BridgeClientTokenReloadTests.swift"
  - "Tests/FTBridgeClientTests/BridgeClientURLTests.swift"
  - "Tests/FTBridgeClientTests/BridgeDiscoveryTests.swift"
  - "Tests/FTBridgeClientTests/BridgeEndpointCorruptFileTests.swift"
  - "Tests/FTBridgeClientTests/BridgeEndpointTokenTests.swift"
  - "Tests/FTBridgeClientTests/BridgeHostPlumbingTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherCaptureSettingsTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherNotRunningMessageTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherPidReuseTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherRebuildTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherStopTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherTokenInjectionTests.swift"
  - "Tests/FTBridgeClientTests/BridgeMainThreadBudgetTests.swift"
  - "Tests/FTBridgeClientTests/BridgeProvisionerFailureLogTests.swift"
  - "Tests/FTBridgeClientTests/BridgeReadyLedgerTests.swift"
  - "Tests/FTBridgeClientTests/BridgeResultBundleSweepTests.swift"
  - "Tests/FTBridgeClientTests/BridgeStartupWaitTests.swift"
  - "Tests/FTBridgeClientTests/BridgeToolchainLedgerTests.swift"
  - "Tests/FTBridgeClientTests/BridgeToolchainLedgerWiringTests.swift"
  - "Tests/FTBridgeClientTests/IOSPhysicalRunningAppsTests.swift"
  - "Tests/FTCoreTests/BridgeContractTests.swift"
  - "Tests/FTCoreTests/BridgeCoordinateTapTargetTests.swift"
  - "Tests/FTCoreTests/BridgeDocRouteSyncTests.swift"
  - "Tests/FTCoreTests/BridgeIdentityCheckTests.swift"
  - "Tests/FTCoreTests/BridgeLivenessTests.swift"
  - "Tests/FTCoreTests/BridgeRouterStatusContractTests.swift"
  - "Tests/FTCoreTests/BridgeSnapshotThinningTests.swift"
  - "Tests/FTCoreTests/BridgeTTLTests.swift"
  - "Tests/FTCoreTests/BridgeTokenTests.swift"
  - "Tests/FTCoreTests/BridgeTokenWiringTests.swift"
  - "Tests/FleetestMCPTests/BridgeBusyHintBridgeResolutionTests.swift"
  - "Tests/FleetestMCPTests/BridgeRecoveryDecisionTests.swift"
  - "Tests/FleetestMCPTests/BridgeRecoveryWiringTests.swift"
  - "Tests/FleetestMCPTests/BridgeWedgedTransportTests.swift"
  - "Tests/FleetestTests/BridgeDownLeaseGateTests.swift"
  - "Tests/FleetestTests/BridgeStatusReportTests.swift"
  - "Tests/FleetestTests/BridgeTargetResolutionTests.swift"
  - "Tests/FleetestTests/BridgeUpDeviceResolutionTests.swift"
  - "Tests/FleetestTests/BridgeUpNoDuplicateBuildTests.swift"
  - "Tests/FleetestTests/BridgeUpPortMismatchMessageTests.swift"
  - "Tests/FleetestTests/BridgeUpPortRangeValidationTests.swift"
  - "Tests/FleetestTests/LiveBridgeAutoStarterPortHolderTests.swift"
  - "vscode-fleetest/src/*Live*.ts"
  - "vscode-fleetest/src/*live*.ts"
  - "vscode-fleetest/src/webview/**/live*"
  - "vscode-fleetest/src/webview/**/gridLive*"
  - "Sources/fleetest/ResidentProcessGuard.swift"
  - "Tests/FleetestTests/LiveOperationDSLTests.swift"
  - "Tests/FleetestTests/LiveWatchdogProgressScanTests.swift"
---

# ライブ操作 の規律

- **ライブ操作は他の機械のデバイスも開ける**(DR-79「その機械で動かす」): serve を
  `fleetest remote exec <machine> -- api live serve` で**向こうに**起こす(同じ実機が Wi-Fi 越しにこの Mac から
  見えても、USB で握っている機械のランナーと2本にしない)。グリッドビューの `gridLiveAction` の `remote` が machine・udid を
  運び、一覧は取り直しても足し戻す(`remoteOptions`)。絵はモニター自身の配信(リモート機は `api device-stream`)で取る。
  **stdin で命令を受ける子を `remote exec` で起こすとき、到達確認の ssh は `-n`**(読むと最初の命令を捨てる)。
  **ブリッジ未起動(booted)のデバイスへ切り替えたら観測を1回撃つ**(`requestOpenObservation`。自動のフレーム取得は
  自動起動を撃たない)。**前面追従の候補はシミュレータ = `launchctl list` / 実機 = devicectl の
  processes × apps(`IOSPhysicalRunningApps`)** —— 片方だけ変えない。**本人確認へ渡す `/status` は
  `BridgeDiscovery.statusForIdentityCheck` で udid を補う**(実機のランナーは名乗らない = 補わないと
  既定ポートの別の実機を「自分」と読む)→ MN-47。
  **1コマンドの中で撃つ外部呼び出しの timeout は command watchdog(30 秒)より十分短く**し、失敗は控えて
  毎コマンド撃ち直さない(`DevicectlBackoff`)—— watchdog が serve を殺すたびに自動起動が走る。
  **内側の上限が command watchdog の基準値を超えるコマンド(`Timeout.session` 45秒で撃つ appSwitcher/home/refresh)は
  `ApiLiveServeCommand.watchdogAllowanceSeconds` でその分を watchdog に足す**(拡張側は `serveCommandAllowanceMs` が
  gesture/press/drag/pinch/fold を ms で持つ。片方だけ変えない)。
  **serve が受けるのは拡張が撃つ命令だけ・ref では撃たない**(ref で撃つのは MCP。命令を足すなら守り・猶予・DSL の行も同時に = DS-13.3 (b))。
  **窓は本人確認・操作・観測をまとめて数えるので、観測を撃つ命令は
  `observationAllowanceSeconds`(session)も足す**(窓に渡すのは和の `watchdogWindowAllowanceSeconds`)——
  猶予が無いと、内側の期限より先に watchdog が serve ごと殺す → MN-66。
  **観測の段(前面追従・screenshot・snapshot・springboard 退避・失敗の注記)は段の数を猶予へ足さず、手前で
  `ResidentProcessGuard.noteCommandProgress()` を撃って窓を張り直す**(窓は「進まない時間」を測る。前面追従は
  `followFrontmost` だけを通す。`LiveWatchdogProgressScanTests` がファイル全体の await を走査し、操作の段だけ表で免除)→ MN-68.1
  **実機に2本目のランナーを立てない**(ライブ操作の自動起動 `LiveBridgeAutoStarter.launchBridge` が、同じ実機を
  宛先に持つ別ポートの xcodebuild を見たら断る。起動途中のランナーは走査に載らない。bridge up / 供給は起動途中のデバイスを
  待って引き取るので門は置かない)→ MN-49.4。
  **Simulator も、同じ台に残骸と言えないランナー(忙しくて /status に答えない・起動途中でまだ待ち受けていない)が居れば、
  起動先と同じポートでも起動しない**(`BridgeLauncher.partitionRunnersElsewhere(_:repoRoot:)` → `isLeftoverRunner` = 接続拒否・このワークスペース・
  起動途中でない、の3つが揃ったものだけが残骸 → MN-101。`XCUIBridgeResolver.start` と `ApiLiveServe.busyRunnerPort` も同じ判定で
  そのポートへ振り替える)。**判断に使う走査は `BridgeDiscovery.scanDetailed`**(答えないが待ち受けている = silent を別に返す。
  `scan` は答えたものだけ)→ MN-99
  **`--udid` がこの Mac のシミュレータ一覧にも実機一覧にも無いなら、自動起動を一度も撃たずに起動時点で
  即エラー終了する**(`ApiLiveServe.udidStartupOutcome`。判定は MCP と同じ `SimulatorCatalog.lookupUDID`
  の1箇所——2つ目の判定を作らない)。**一覧そのものが読めない(unreadable)は「居ない」に畳まず進む**
  ——ここで断らないと、実在しない udid は `xcodebuild build-for-testing` を2回(各約60秒)空撃ちしたあとに
  ようやく失敗し、その間 `bridgeStarting: true` と誤った接続断の説明を出し続ける
  **既定ポートが無応答で、in-app の台帳がそのポートを「このデバイスの in-app」と記録していたら XCUITest として掴まない**
  (`InAppBridgeState.isRecordedForDevice` → udid の走査で XCUITest のポートへ乗り換える)。背面で止まったアプリの in-app は
  答えないので、掴むと home・前面追従を含む全操作が「The network connection was lost」になる(run の起動し直しで
  XCUITest と in-app のポートが入れ替わった後に実地で踏んだ)
- **serve にコマンドを足したら、操作記録の DSL の行(`LiveOperationDSL.built(for:)`。外から読む口は `rendered`)を足すか、行を持たない理由を
  `LiveOperationDSLTests.commandsWithoutALine` に書く**(全数を `perform` の case と突き合わせて落とす)。変換は MCP の下書きと同じ
  `FlowStep` → `ScenarioCodeGen` を通し、拡張(TS)に変換を書かない(同じ操作の行が MCP とライブ操作で割れる)
- **serve は起こす直前に宛先(serial・port・udid)を取り直す**(`MonitorLiveController.startServeAfterRefresh` だけから起こす)。控えのまま
  起こすと、起動し直しで入れ替わった Emulator の serial の別の台を操作する。取れない・一覧に無い・Android で serial が無いときは起こさない
  (次の操作で取り直す)。**serve が生きている間の入れ替わり**は serve 側が起動時の AVD 名と命令ごとに比べて断る(読めない台は断らない)。
  例外は1つ = 手元の Emulator で AVD 名が読めず、adb の一覧からも serial が消えた回(`androidGoneMessage`)は断って終わる。他の機械の
  serve では断らない(拡張の `swappedRemote` が同じ serial の間起こし直さず、戻ってきた Emulator を開けなくなる)
- **宛先のデバイスでないと断った回は、乗り換えられたときだけ追従・観測する**(乗り換えられずに前のドライバで観測すると他人の画面を出す。
  `emitRefusal` は snapshot まで返す = 省くと拡張が時間切れで serve を起動し直す)
