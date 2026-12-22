---
paths:
  - "Sources/FTAndroid/DeviceBooter.swift"
  - "Sources/FTBridgeClient/BridgeDiscovery.swift"
  - "Sources/FTBridgeClient/BridgeLauncher.swift"
  - "Sources/FTCore/FMUsageLedger.swift"
  - "Sources/FTCore/LocalStreamHolder.swift"
  - "Sources/FTCore/StreamLease.swift"
  - "Sources/FTCore/StreamOwner.swift"
  - "Sources/FTRemote/HostOccupancy.swift"
  - "Sources/fleetest/ApiDeviceCommands.swift"
  - "Sources/fleetest/ApiDeviceStreamCommand.swift"
  - "Sources/fleetest/ApiHostMetricsCommand.swift"
  - "Sources/fleetest/ApiMonitor*.swift"
  - "Sources/fleetest/BridgeDownRefusal.swift"
  - "Sources/fleetest/DevicesCommand.swift"
  - "Sources/fleetest/RemoteDeviceFanout.swift"
  - "Sources/fleetest/RemoteMonitorFanout.swift"
  - "vscode-fleetest/src/deviceStream.ts"
  - "vscode-fleetest/src/hostMetricsRetry.ts"
  - "vscode-fleetest/src/machineLockModel.ts"
  - "vscode-fleetest/src/monitorBridgeWatchdog.ts"
  - "vscode-fleetest/src/monitorDeviceModel.ts"
  - "vscode-fleetest/src/monitorDeviceOps.ts"
  - "vscode-fleetest/src/monitorDeviceStreamController.ts"
  - "vscode-fleetest/src/monitorProcessManager.ts"
  - "vscode-fleetest/src/remoteStreamAdmission.ts"
  - "Tests/FTAndroidTests/DeviceBooter*.swift"
  - "Tests/FTBridgeClientTests/BridgeDiscoveryTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherNotRunningMessageTests.swift"
  - "Tests/FTBridgeClientTests/BridgeLauncherStopTests.swift"
  - "Tests/FTCoreTests/FMUsageLedgerTests.swift"
  - "Tests/FTCoreTests/HostOccupancyTests.swift"
  - "Tests/FTCoreTests/LocalStreamHolderTests.swift"
  - "Tests/FTCoreTests/StreamLeaseTests.swift"
  - "Tests/FleetestTests/ApiMonitor*.swift"
  - "Tests/FleetestTests/BridgeDownLeaseGateTests.swift"
  - "Tests/FleetestTests/DeviceStreamDirectTargetTests.swift"
  - "Tests/FleetestTests/DevicesDownSweepFanoutTests.swift"
  - "Tests/FleetestTests/MonitorMachineScopeTests.swift"
  - "Tests/FleetestTests/RemoteDeviceFanoutTests.swift"
  - "Tests/FleetestTests/RemoteMonitorFanout*.swift"
  - "Tests/FleetestTests/SharedResourceOwnershipParityTests.swift"
  - "Sources/FTRemote/RemoteDispatch.swift"
  - "Sources/fleetest/ApiRestartBridgeCommand.swift"
  - "Sources/fleetest/ApiRunMachineFanout.swift"
  - "Sources/fleetest/BridgeCommand.swift"
  - "Sources/fleetest/DispatchTicketIssuer.swift"
  - "Sources/fleetest/RemoteCommands.swift"
  - "Sources/FTAndroid/DeviceWiper.swift"
  - "vscode-fleetest/src/liveTabHost.ts"
  - "vscode-fleetest/src/monitorHealthWatchdog.ts"
  - "vscode-fleetest/src/monitorPanel.ts"
  - "Sources/FTCore/HostMetricsSampler.swift"
  - "vscode-fleetest/src/monitorLiveController.ts"
---

# リモートの監視と配信・占有(使用中のデバイスを止める操作の断り) の規律

- **リモートのデバイスの監視と配信**: 手元の `api monitor` は simctl/adb = **この機械しか観測
  できない**。別の機械のぶんは `RemoteMonitorFanout` が
  `remote exec <runner> -- api monitor --device-machine local` を1本ずつ立てて合流させ、
  ライブ映像は**1デバイス = 1本の ssh**(`api device-stream` が向こうで宛先を解決し配信ヘルパーへ
  `execv` で化ける = stdout のバイト列が手元起動時と同一なので `StreamPipeline` をそのまま使える)。**多重化の枠は作らない**(却下理由は RR-13)。
  守る規律3つ: **①他の機械のデバイスを走査しない**(仕分けは `ApiMonitorCommand.scope` が pure に持つ)/
  **②観測していないデバイスは `state:"unknown"`** —— offline と別の値にする(同じにすると向こうで
  動いていても止まって見える。拡張の `MonitorDeviceState` と対)/ **③配信が張れなければ
  ポーリングへ落ちる**。**版が揃っていないと状態も映像も来ない**。
  **操作も同じ規律** —— 一括だけでなく**タイル1枚の起動・停止もその機械へ回す**
  (`--device-machine` を付けずに `api start-device --name` を撃つと、同名のデバイスが別の機械にも
  居るとき**別の機械の設定でこの Mac にシミュレータが1台できる**、という事故を防ぐのがこの規律。
  `findDevice` は (machine, name) で引き、`--device-machine` 省略時に同名のデバイスが複数の機械に
  居れば `.ambiguous` で断る —— 黙って手元を選びはしない)。
  **中継する側が machine を埋める**(3経路とも: `RemoteMonitorFanout.ingest` /
  `RemoteDeviceFanout.machineStamped` / `ApiRunMachineFanout` の rehost)—— 子は
  `--device-machine local` で走るので自分のデバイスを `machine:null` と名乗り、そのまま流すと拡張が
  **同名の手元のタイル**を書き換える(機械ごとに2台ずつ起きていても「全体で2台」に見える)。
  **ブリッジ watchdog はリモートのデバイスも見る**(2026-09-25)。成立の条件は2つ —— ①修復手段:
  lifecycle ジョブが machine を運び、リモートは `remote exec <machine> -- api start-device
  … --device-machine local` で回る ②記録の鍵を **`device.id`(machine 込みで一意)**にした
  (name 単位だった頃は「向こうの connected が手元のハングを隠す / 向こうの booted が手元の
  健全なデバイスを再起動する」)。**webview へ出す `bridgeWatch` には machine を載せる**
  (省略 = 手元。落とすと `findTileByName` が同名の手元タイルに当たる)。
  **健全性 watchdog(`monitorHealthWatchdog`)はまだリモートを見ない** —— Wi-Fi 修復に
  相当する `api` の口が無く、そこだけ手元の adb 直叩きのため。実機はどちらの watchdog も
  見ない(供給に数分かかり枠を専有する。機械に依らない除外)。
  **ホストの負荷(MEM/CPU/GPU/Vision/FM。Vision = Vision / Core ML の呼び出し = OCR と画像分類器)も同じ** —— 拡張が
  `remote exec <runner> -- api host-metrics` を機械ごとに立て、ツールバーのグラフを
  **機械ごとの行**にする(左端は手元が `local`・以降は機械名。1行のときはラベルを出さない)。
  **行の集合は直近の monitorDevices に居る機械で決める**(表示フィルタは通さない = ssh の churn を
  作らない。保持中だけは保持の直前に行があった機械のうち占有を観測できているものを残す = グラフは保持で
  消さない・新しくは足さない)/ **消えた機械の行は捨てる**(古い値を出し続けない。外した機械の子が遅れて
  吐いたサンプルも送らない = webview が行を作り直す)/ **機械名は spawn した側が付ける**
  (サンプル自身は持たない)。**FM も同じ行に乗る**が、host-metrics は FM を自分では叩かない
  (測る対象を自分で消費してしまう)—— **FM を呼んだプロセスが
  `~/.fleetest/fm-usage/<pid>.json` に置いた控えを毎 tick 読む**(`FTCore.FMUsageLedger`。
  機械グローバル = `api host-metrics` に `--project` が無い性質を保つ / 生存判定は **pid だけで
  mtime を見ない** / **読めない(不明)は null・呼び出し 0 件は 0** で混ぜない / 初見の pid は
  増分 0)。**run のイベントからは供給しない** —— 拡張が起こした run しか見えず、CLI 実行や
  他人の run が 0 に見えるため
- **共有(複数ユーザー)の規律**(RR-18.7。M2 実装済み): **占有を知るために
  ssh を足さない** —— `dispatch.lock` はその機械のディスクにあるので、**向こうで走っている子
  (`api monitor` の fan-out)にローカルで読ませ**既存の NDJSON(`monitorLock`)に相乗りさせる
  (読む場所は `~/.fleetest` 固定・判定は `FTRemote.HostOccupancy` の1箇所)。
  **手元も同じ1行を出す**(手元の run も同じロックを取るので「ランナー機の文脈か」は占有と無関係。
  綴りは `machine` 欄の省略 = `monitorRuns` / `monitorDevices` と同じ手元の表し方)。守る規律4つ:
  **①「不明」と「空き」を混ぜない**(子が落ちたら `observed:false`。**控えは消さない** ——
  消すと「一度も聞いていない機械」= 配信してよい、と同じ形になり run の最中に配信が再開する。
  不明の間は**配信を畳んだまま・保持者は名乗らない**(判定は拡張側の
  `vscode-fleetest/src/machineLockModel.ts` の `lock.held || !lock.observed` の1箇所。
  **Swift 側は `observed` を NDJSON へ載せるだけ**で畳む判断をしない)。
  不明を空きに倒すと破壊的操作の確認が「走っている run は無い」と誤って請け合う)/
  **②配信の退避は保持者を問わない**(自分の run でも干渉は同じ)**が、畳むのは配信だけで観測は続ける**。
  **自分の run のぶんだけは「デバイスモニター」タブの「ライブ更新」(既定 ON = 配信を続ける)で利用者が選ぶ**
  (DR-84。他人の run・観測できない機械は常に畳む。`streamFoldMachines`)。
  **OFF は run の有無を問わず全台の配信と画面の取り込みを止める**(負荷を下げる口。パネルが隠れたときと同じ
  `deviceStream.setVisible(false)`。DR-85)/
  **③二重配信は拒否でなく事実で止める**(`FTCore.StreamLease` の控えを監視が読んで
  `streamedByOther` を配り、拡張が起こさない。**起こしてから断る形にすると ssh の再試行ループ**
  になる。**同じ Mac の別ウィンドウは台帳でなくプロセスの実体で判定する** = `FTCore.LocalStreamHolder`
  が `ps -E` で同じデバイスのヘルパーを探し、最も早く起動した1本の所有者の印(`FTCore.StreamOwner` =
  拡張ホストが立てる `FT_STREAM_OWNER`。`RemoteShell` が ssh 越しに運ぶので**ランナー機の上でも
  同じ判定が走り、同じ利用者の2ウィンドウも止まる**。`FT_PARENT_PID` は運ばない)が自分と違えば
  `streamedByOther`。保持者は両方のウィンドウが同じ答えを出す規則で1本に決める)/ **④他人の run を殺す操作はロックを読む**(`remote clean` は中止・
  `--ignore-lock` で押し切る。**読めないときは通す** = 掃除が永久にできなくなるほうが害が大きい)。
  **デバイスを止める操作も同じ**(`DeviceBooter.shutdownOne` / `shutdownAll` が実際に止める前に
  `deviceInUseRefusal` = run-lease と **MCP の印(`mcp-<鍵>@<pid>.lease`)** の保持者を読む。文言は run と MCP で分ける。`api stop-device` / `stop-all-devices` / `restart-devices` /
  `wipe-device` / `devices down --profile` / **`bridge down`(`--port` / `--all` / `--platform android` の3経路とも)**
  の全部がここを通る。押し切るのは CLI の `--force` だけ)。**門は CLI の口にだけ置く** ——
  `BridgeLauncher.stop()` / `stopAll()` は供給と古いブリッジの掃除からも呼ばれるので、
  あちらに足すと run が起動できなくなる。**宛先が引けないときは通す**(無応答のブリッジを
  止められないと回復手段が無くなる)**が、「応答しない」を「死んでいる」と読まない** ——
  駆動中の XCUITest は操作の間 /status を返さない(quiescence 待ちで数十秒ブロックする実測がある)ので、
  **走査に載らないポートは `BridgeDiscovery.probeStatus` の4値で見て、断るのは本当に busy
  (`.timedOut`)のときだけ**(`BridgeDownRefusal.unresponsiveButBoundRefusal`。`--port` / `--all` の
  両経路。押し切るのは `--force`)。**「固まった転送」(`.transportFailed` = ブリッジが死んで
  iproxy だけがポートを握る)は断らない** —— 止めることが唯一の回復手段なのに「待て」と言い続ける
  袋小路になる(実地 2026-09-23 → MN-46.4)。複数ポートは `probeStatuses` で並列に撃つ。
  鍵(udid)が引けない = lease も照合できないので、**いちばん使用中のときだけ門が開く**という
  逆向きの穴になっていた(実地 2026-09-22: MCP が操作中のブリッジが無言で止まり、そのセッションは
  「no running bridge」しか返さなくなった → MN-42.5)。待受も無ければ従来どおり通す
  (固まったブリッジを止める手段を奪わない)。`bridge down --all` の判定は `BridgeDownRefusal.decide`
  (純粋関数。文言は `DeviceBooter` の既存関数から組み立て、新しい文言を作らない)
  **プロファイル無しの全掃討 `devices down` はデバイスを選べないので、生きた run-lease か MCP の印が1本でもあれば
  掃討ごと断る**(`DeviceBooter.sweepRefusal`。判定はリモートへ分散する前。`--force` は子へ、
  `remote clean --ignore-lock` は `--force` として運ぶ)→ MN-25。
  **モニターの「全て終了」は拡張が自分のライブ操作の serve を畳んで印が消えてから撃つ**
  (`LiveTabHost.suspendServeForSweep` → 掃討 → `resumeServeAfterSweep`。ライブ操作も MCP と同じ印を
  書くので、畳まないと全掃討がその印で丸ごと断られ何も止まらない → MN-48)。
  **奪う口(`--force-lock` / `--force`)を GUI に出さない**。
