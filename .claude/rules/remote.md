---
paths:
  - ".claude/skills/fleetest-remote-setup/**"
  - "Scripts/align.sh"
  - "vscode-fleetest/src/remote*.ts"
  - "Sources/FTRemote/**"
  - "Sources/FTCore/LocalConfig.swift"
  - "Sources/FTCore/PrebuiltScenarios.swift"
  - "Sources/FTCore/RemoteHostEntry.swift"
  - "Sources/FTCore/RunHooks.swift"
  - "Sources/FTCore/RunnerProfileView.swift"
  - "Sources/FTCore/ScenarioHost.swift"
  - "Sources/FTCore/ScenarioHost+Prebuilt.swift"
  - "Sources/FTCore/TransferIgnore.swift"
  - "Sources/fleetest/*Remote*.swift"
  - "Sources/fleetest/ApiRunCommand.swift"
  - "Sources/fleetest/ApiRunMachineFanout.swift"
  - "Sources/fleetest/ChildPrebuiltScenariosOption.swift"
  - "Sources/fleetest/DeviceMachineRunner.swift"
  - "Sources/fleetest/DispatchPrelock.swift"
  - "Sources/fleetest/DispatchSelfCopy.swift"
  - "Sources/fleetest/FleetRunner.swift"
  - "Sources/fleetest/HooksCommand.swift"
  - "Sources/fleetest/InterruptRelay.swift"
  - "Sources/fleetest/MachineFanoutFrontHalf.swift"
  - "Sources/fleetest/ProfileRunner*.swift"
  - "Sources/fleetest/RunHookRunner.swift"
  - "Sources/fleetest/RunnerProfileTransfer.swift"
  - "Tests/**/*Remote*.swift"
  - "Tests/FTCoreTests/LocalConfigTests.swift"
  - "Tests/FTCoreTests/ParentBoundCommandTests.swift"
  - "Tests/FTCoreTests/PipeLinePumpTests.swift"
  - "Tests/FTCoreTests/PrebuiltScenarios*.swift"
  - "Tests/FTCoreTests/RunnerProfileViewTests.swift"
  - "Tests/FTCoreTests/ScenarioHostChildEnvironmentTests.swift"
  - "Tests/FTCoreTests/SSHOptionsTests.swift"
  - "Tests/FTCoreTests/TransferIgnoreTests.swift"
  - "Tests/FTCoreTests/XcodeSelectionTests.swift"
  - "Tests/FleetestTests/ApiRunMachineFanout*.swift"
  - "Tests/FleetestTests/DeviceMachineRunner*.swift"
  - "Tests/FleetestTests/InterruptRelay*.swift"
  - "Tests/FleetestTests/LocalLeaseRefusalBeforeDispatchTests.swift"
  - "Tests/FleetestTests/RunHook*.swift"
  - "docs/remote-runner*.md"
  - "docs/remote-runner/*.md"
  - "Tests/FleetestTests/DispatchSelfCopyTests.swift"
  - "Tests/FleetestTests/DispatchRefusalReportTests.swift"
  - "Tests/FTCoreTests/MachineDispatchTests.swift"
  - "Tests/FleetestTests/RunProfileMachineDispatchTests.swift"
  - "Sources/fleetest/AndroidDeviceKindResolver.swift"
  - "Sources/fleetest/DeviceRequirementFanout.swift"
  - "Sources/fleetest/IOSDeviceKindResolver.swift"
---

# リモート(SSH ディスパッチ・登録簿・Xcode の選択・run 前後のスクリプト) の規律

- **リモートの純粋ロジック(SSH ディスパッチ・登録簿の解決・dispatch.lock・占有・setup 計画)は
  `Sources/FTRemote`**(利用側は fleetest CLI だけ。受け手のシナリオ実行バイナリにはリンクしない)。
  **FTCore から FTRemote を参照しない**(循環)—— `LocalConfig` が持つ登録簿のスキーマ
  `RemoteHostEntry` だけが FTCore に居る。他の分割は保留(理由は MN-10)
- **用語(ユーザー決定。全体で一貫させる)**: **host = ホスト名 / IP**(ネットワークの実体)、
  **machine = その host に対するローカルエイリアス**(この Mac の登録簿だけが知る名前)。
  定義と4つの規律(①エイリアスをリモートへ出さない ②記録の鍵は host ③プロファイルに ssh 実体を
  書かない ④**手元の台帳をランナーの視点で書かない** = 他機のデバイスに `machine: "local"` と書くと、
  ディスパッチが手元へ落ち、監視では実在する手元の同名機が id 衝突で消える)は
  RR-0。**エイリアスは頻繁に変わりうるので記録・登録の鍵に
  しない**(例外はその machine 自身に関する構成)。JSON キーはプロファイル `devices[].machine`・
  登録簿 `machine`・記録 `host`。**拡張 ⇄ webview のメッセージと CLI ⇄ 拡張のワイヤも `machine`**
  (同時配布なので旧キーは読まない = **型検査の効かない webview 境界は
  往復テストで縛る**)→ MN-3.1。
  リモートへ送るプロファイルは `FTCore.RunnerProfileView` が「そのランナーから見た姿」へ畳む
  (自分のデバイスは `machine: "local"`・他機のデバイスは削除)ので、**転送物にも引数にもエイリアスは出ない**
- **ランナーの Xcode は発行側に合わせて自動選択する**(`FTRemote.XcodeSelection`。選択は
  `DEVELOPER_DIR` の export = **プロセス単位・sudo 不要**で、**`xcode-select -s` は使わない** ——
  機械全体に効くので共有ランナーでは他人の run を壊す)。守る規律4つ:
  **①照合(toolchain probe)と run は同じ解決を1回だけ通す**(別々に解決すると、照合した Xcode と
  実際に走る Xcode が食い違い、**緑のまま別の Xcode で走る**。`RemoteDeveloperDirWiringTests` が
  走査で固定)/ **②ちょうど1件一致のときだけ採る**(登録簿の pin > build 一致 > 製品版一致。
  0個・複数は候補を並べて拒否し、手近な Xcode へ黙って倒さない)/ **③届いた上で候補を列挙できなければ
  ambient**(見えないだけで運用を止めない。届かなかったときは ambient に倒さず 122。pin があれば pin で進む)/ **④モニターには効かせない**
  (`remoteExecCommand` の既定は nil。観測は dispatch.lock の**外**で常時 simctl を撃つので、
  版の違う simctl を同じ CoreSimulatorService に当てない)。**拒否の文言は原因で分ける** ——
  一致0個は「その Xcode を入れる」・複数は「pin する」で**対処が逆**。
  **toolchain 不一致そのものの仕分けは `RemoteCompat.verdict` の1箇所**(製品版が同じで build だけ
  違う = ベータ seed はディスパッチを止めない advisory・製品版違いと読めない指紋は blocking)
  → MN-3.7・MN-3.8
- リモート実行(`run --runner` の SSH ディスパッチ):
  - **ssh 越しに何かを起動する経路を新設したら非対話 PATH の補正
    (`/opt/homebrew:/usr/local/bin`)を必ず写す**(既存は `RemoteShell.remoteRunCommand`)。
    **補正は Homebrew の2つだけなので、fleetest が呼ぶ外部の道具は素の名前を PATH 任せで撃たず Locator を通す**
    (`AdbLocator` / `BundletoolLocator`。ランナー機の道具は `~/.local/bin` にあることがあり、素の名前を PATH 任せで撃つと
    非対話 ssh から見えず供給が落ちる)
  - **ssh 越しのコマンドにグロブを書かない**(相手は zsh。`for w in <マッチ無し>` は**シェルごと
    落ちて後続の文が全部消える**)—— 一覧は `find … 2>/dev/null` で作る → MN-3.5
  - **子プロセスを spawn する経路を足したら中断のリレーも足す**(`InterruptRelay`)。
    **async 文脈でパイプを行読みするときは `FTRemote.PipeLinePump`**(semaphore の `wait` を
    async 文脈に書かない = Swift 6 でエラー。同期関数の既存2箇所は据え置き)。
    **SIGKILL へのエスカレートは ssh にだけ**。**シグナルソースは1プロセスに1組**
    → MN-3.2。`fleetest remote unlock` は自分の死んだディスパッチのロックだけを外す(`RemoteDispatchUnlock`)。**持ち主・生死を問わず奪うのは `--force` を明示したときだけ**(`decideForced`。生死の確認はしない = 確かめた体裁を作らない。RR-13)。**`--runner local` で手元のロックも外せる**(判定の軸は issuer ではなく **issuerHost** —— この機械が置いたロックは pid で確定・別の Mac が置いたロックは `--force` でだけ外す(DR-384。転送・ビルド中や `remote lock` の保持中は run のプロセスが無いので、pgrep の空は死んだ証拠にならない))。リモートの生死の確認は **base を仮定して pgrep しない**(別 base の生きた run を「居ない」と答えて守っているロックを外す)。**ロックの自動回収・unlock はランナー上でその run が生きていないことを確かめてから外す**(手元の pid が死んでもリモートの run は生きている)。**`-tt` の ssh は `ParentBoundCommand` で包む**(`kill -9` で親が死ぬと孤児の ssh がリモートの run を出力の write で止めたままにする)
  - **リモートの dispatch.lock も手元と同じ規律で待つ**: 待機の毎周に中断を見て列から抜ける(取得後・リモート run の開始前に中断済みなら外して抜ける)/ 死んだ自分のロックの回収は毎周試す / `DispatchPrelock.acquireInOrder` は中断で握った分を逆順に外し印も捨てて false を返し、呼び手(DeviceMachineRunner / ApiRunMachineFanout / FleetRunner)は子を1つも起こさない。**正常終了(exit 0/1)と run を始める前の断り(125 = 適合の不一致・122 = 届かなかった。DR-256)以外で外すときは run が終わったことを確かめてから**(判定は `subRunNeverStartedOrEndedNormally` の1箇所)(timeout・ssh 断は `releaseLockIfRunEnded`・fan-out の親は `releaseDispatchLockAsParent(exitCode:)`)—— 無条件の `rm -rf` は後始末中の run に次の run を重ねる。**中断したときも回収の前に向こうの run の終わりを待つ**(`awaitRemoteRunEnd` / `shouldAwaitRemoteRunEnd`。ssh は SIGHUP で即座に閉じるが向こうはそこから run.json を書き終えるので、待たないと開始欄だけの写しを回収して「クラッシュ」に見える)。**ssh/scp/rsync のキープアライブは `FTRemote.SSHOptions` の1箇所**(新しい ssh の組み立てはここを通す。`SSHOptionsTests` が呼び手を走査で固定)
  - **機械分担の run は手元のデバイスの二重使用を、どの機械へも配る前に断る**
    (`ProfileRunner.rejectIfLocalDevicesLeasedBeforeDispatch`。run の機械分担・複数対象・api run の機械分担の3経路。子の中の拒否だけだと
    リモート分が走り続けて同時刻の別 run を弾く)→ MN-32
  - **`--runner M` + 明示 `--device` は M のデバイスに限定**
    (`RemoteDispatchExplicitDeviceScope`)。**`--runner local` も同じ判定を通す**
    (run / api run の2経路。絞らないと別ホストのエントリの UDID を手元で探して
    `no simulator with that UDID` で止まる)
  - **LPT はリモートでも実績で回る**: 実績 JSON は run のたびに常に回収・実績と観測窓は
    machine 別・フリート割り当ては facts キャッシュ(`.fleetest/remote-hosts/<host>.json`)で
    機械別に見積もる(実測は PT-3.7)。**facts の machine 採取は
    relink より前** → MN-3.3
  - 設計・却下案・セキュリティ前提は docs/remote-runner/ / **利用者向けの導入手順は
    docs/remote-runner-setup.md** / **エージェント向けは
    `.claude/skills/fleetest-remote-setup/SKILL.md`**(機械作業は `fleetest remote setup` に委ね、
    聞くこと・人手へ渡すこと・結果の読み方だけを持つ)。**片方だけ変えない** —— 手順に影響する
    変更(レイアウト・併用不可オプション・適合チェックの項目)は docs とスキルの両方に入れる
- **リモート制御(実行プロファイルの `remoteControl`)**: ワークスペース(資材の置き場)+
  **run 前後のスクリプト**(RR-17)。**スクリプトに宣言は無い** ——
  `<workspace>/scripts/run-setup.sh` / `run-teardown.sh` が**あれば実行、無ければ何もしない**
  (名前も置き場所も固定。拡張のフォームにも入力欄を置かない = DR-89)。
  **呼ぶのは `ProfileRunner.run` と `ApiRunCommand` の2箇所** —— リモートの子は
  `fleetest run --runner local` として向こうで同じコードを通るので `RemoteRunDispatcher` には
  足さない。守る規律6つ: **①setup の失敗は run を止める**(teardown の失敗は結果を変えない)/
  **②デバイスに触る前に撃つ** / **③片付けは defer だけに頼らない** —— setup の前に
  `.fleetest/hooks/<pid>.json` を置き、次の run 開始時と `fleetest hooks reap`(`remote clean` が撃つ)が死んだ pid の
  ぶんを代わりに実行する(**生存判定は pid だけ。mtime を見ない**)。**④刺さっても打ち切らない**
  (上限の根拠がこちらに無い)—— 無音が `RunHookStall.silentWarningSeconds`(60 秒)を跨ぐたびに
  警告を 1 行出して待ち続ける(出力が来れば数え直す)。**⑤dry-run では撃たない**(dry-run は
  dispatch.lock を取らない = 走行中の run の依存サービスを teardown が落としうる。`RunHookDryRunWiringTests`)/
  **⑥スクリプトは Seatbelt の中で動く**(RR-17「スクリプト」= 書けるのは `<workspace>/data/` と
  マシン側 `hooks.writablePaths`・繋げるのは宣言した公開ポートと親の gateway・環境は明示した鍵だけ・コンテナの操作は
  `fleetest-services exec|logs|status|port` で親が代行。終了後にプロセスグループを掃除し、控えに動いている子の pid を書く =
  `hooks reap` は先に子を止める)。
  **転送から外すのは `.fleetest-transfer-ignore`**(`FTCore.TransferIgnore`)。
  **rsync の `-F`(dir-merge)は使わない** → MN-3.4。
  **3つの転送(run ディスパッチ・fan-out の `RemoteProjectSync`・プロジェクト外ミラー)が
  同じ走査を通る**(`rsyncArgs` の `ignore:` は既定値無し = 読み忘れはコンパイルで止まる)
- **手元でビルド済みのシナリオ実行バイナリは、条件が揃うときだけランナーへ送る**(`PrebuiltScenarios.decide`。手元の製品が新しい・ツールの**全体の要約**(`digest`)と toolchain の完全一致・`--tool-rev` 無し)。送る口は `RemoteRunDispatcher.performDispatch` の1箇所(置き場は `<workDir>/.fleetest/dispatch/<stamp>/prebuilt/<製品名>`)。子は内部フラグ `--prebuilt-scenarios` / `--prebuilt-origin-root`(`ChildPrebuiltScenariosOption`)で受け、`ScenarioHost.usePrebuilt` が登録して `runnerURL` が最初に見る。条件を欠くか送れなければ子は今までどおり自分でビルドする。レポートのパスは `FT_SCENARIO_ORIGIN_ROOT` で手元のルートを外す
