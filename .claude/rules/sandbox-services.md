---
paths:
  - "Sources/FTCore/AdbPolicy.swift"
  - "Sources/FTCore/HooksSettings.swift"
  - "Sources/FTCore/RunHooks.swift"
  - "Sources/FTCore/SandboxBroker.swift"
  - "Sources/FTCore/SandboxProxy.swift"
  - "Sources/FTCore/ScenarioHost+Sandbox.swift"
  - "Sources/FTCore/ScenarioHost.swift"
  - "Sources/FTCore/ScenarioSandbox.swift"
  - "Sources/FTCore/ScriptSandbox.swift"
  - "Sources/FTCore/ConnectionOwner.swift"
  - "Sources/FTCore/Stub*.swift"
  - "Sources/FTCore/ExternalUpstream.swift"
  - "Sources/FTDSL/CommandsStub.swift"
  - "Sources/FTDSL/CommandsFake.swift"
  - "Sources/FTDSL/ServerMessages.swift"
  - "Sources/FTCore/ServiceGateway.swift"
  - "Sources/FTCore/Services*.swift"
  - "Sources/FTServices/**"
  - "Sources/fleetest-mcp/MCPServer+Services.swift"
  - "Sources/fleetest/ApiServicesOwnerCommand.swift"
  - "Sources/fleetest/HooksCommand.swift"
  - "Sources/fleetest/MonitorServicesOrphanReaper.swift"
  - "Sources/fleetest/RunHook*.swift"
  - "Sources/fleetest/Services*.swift"
  - "Tests/FTServicesTests/**"
  - "Tests/FTAndroidTests/AdbPolicyBuilderSyncTests.swift"
  - "Tests/**/*Sandbox*.swift"
  - "Tests/**/*Services*.swift"
  - "Tests/FTCoreTests/AdbPolicyTests.swift"
  - "Tests/FTCoreTests/HooksSettingsTests.swift"
  - "Tests/FTCoreTests/ServiceGatewayTests.swift"
  - "Tests/FleetestTests/RunHook*.swift"
  - "docs/sandbox-seatbelt.md"
  - "Sources/FTCore/RunHookHost.swift"
  - "Sources/fleetest/ProfileRunner+Supply.swift"
  - "Sources/fleetest-services/**"
  - "Sources/FTDSL/RunHooks.swift"
  - "Tests/FTCoreTests/RunHookHostTests.swift"
---

# サンドボックス・compose のサービス・run 前後のスクリプトの枠 の規律

- **シナリオのサンドボックス(Seatbelt・常に有効 = DR-137)**: 全拒否が土台の Seatbelt でシナリオ実行バイナリを包む
  (`FTCore.ScenarioSandbox`。入口は `ScenarioHost.sandboxedLaunch` = 実行・dry-run・`list`・`compile-ocr`・`@RunHooks` の全部。
  `ScenarioSandboxWiringTests` / `RunHookHostTests`)。外せるのはマシン側の `sandbox.disabled` だけ。守る規律5つ:
  **①シナリオ実行バイナリを起こす経路を足したら入口を通す**(起こし方に関わらず利用者のコードが動きうる)/
  **②子が書く場所を足したら `writablePaths` にも足す**(親が決める場所は `Scope.extraWritable`)・
  **`simctl` / `devicectl` / `adb` の呼び出しを足したら `SimctlPolicy` / `DevicectlPolicy` / `AdbPolicy` にも足す**
  (子は CoreSimulator / CoreDevice / adb サーバに繋げず、親の `SandboxBroker` が代行する。
  `AdbPolicyBuilderSyncTests.swift` が adb の組み立てと、Sources の simctl / devicectl の定数の呼び出しを方針と両方向で突き合わせる)/
  **③緩める口をプロジェクトと環境変数に置かない**(設定はマシン側の固定パスだけ・`HOME` / `TMPDIR` /
  `XDG_CONFIG_HOME` / `FT_*_DIR` から書ける場所や読ませない場所を広げない)/
  **④開けるものは名指しで足す**(全許可へ戻さない。全許可の枠からは `simctl spawn` と `open -a` で外へ出られた)/
  **⑤拒否は先に起こした `log stream` で拾う**。規則の形・書式の罠・壁の外に残るものは DS-11.7
- **サービスの宣言(compose.yaml)の解釈・検査・計画は `Sources/FTServices`**(RR-17。利用側は fleetest CLI と
  fleetest-mcp だけ = 受け手のシナリオ実行バイナリには Yams ごとリンクしない。`PackageLinkageTests` が Package.swift の推移的な
  リンク依存を走査で固定)。**FTCore から FTServices を参照しない**(broker へ方針を差し込む口だけ FTCore に置く)。守る規律4つ:
  **①経路は1本** —— 読む(`ComposeReader`)→ 展開(`ComposeTreeExpander` = 正規化の前・秘密は `environment` の値だけ)→
  正規化(`ComposeNormalizer`)→ 検査(`ComposePolicy`)→ 計画(`ServicePlanner`)。正規化後の型に展開をかける経路を足さない /
  **②全部純粋関数** —— ファイルの実体・symlink・空きポート・乱数・時刻は呼び手が入力で渡す(`PathFact`・`PlanOptions`)/
  **③拒否は `ComposeRefusal` の case で表し全部集めて返す**(文言は英語の `message`。拒否を文字列の一致で判定しない)/
  **④許可は全階層の許可表**(知らないキー・型は断る。`version` と `x-*` だけ無視して1行言う)。
  dockerfile の実体パスの鍵は `ComposePolicy.dockerfileKey` の1箇所(検査と計画が別々に組むと片方だけ引けない)
- **スクリプト(run-setup.sh / run-teardown.sh)の枠は用途 `.script`**(`ScenarioSandbox.Scope.purpose`。入口は `FTCore.ScriptSandbox.launch`・
  呼ぶのは `RunHookRunner.runScript` の1箇所 = `RunHookRunnerSandboxWiringTests`)。**用途で変わる集合は `ScenarioSandbox` の中の分岐に
  置き、呼び手の値の工夫で絞らない**(`writablePaths` / `profile`)。スクリプトが書ける場所を足すなら `hooks.writablePaths` の検め
  (`HooksSettings.validate` の protected = `ScriptSandbox.protectedLocations`)に重なる場所が無いかを先に見る。
  **中継 `fleetest-services` に動詞を足す → `ServicePolicy`(FTServices・純粋)と `ServicePolicyTests` に足す**(ランタイムのオプションは
  利用者に書かせない・サービスの集合は宣言だけが決める)。gateway のワイヤ(`ServiceGatewayWire`)を変えたら `fleetest-services` も同じ
  コミットで(同じ FTCore を使うので版は持たない = 必ず一緒にビルドされる)
- **`fleetest services up` は常駐の所有者(`api services-owner`)を起こし、控えは `kind = owner`**(run の控えと同じ置き場・同じ生存判定 =
  `ServicesOwnerLaunch` / `ApiServicesOwnerCommand`)。run は `ServicesSession.takeOverOwners` で所有者へ SIGTERM を送り**排他の外で**
  終了を待ってから作る(所有者も同じ排他で片付ける = 握ったまま待つと待ち合う)。待ちの上限は控えの `stopGraceSeconds` から
  (`ServicesTeardown.teardownBudgetSeconds`。新しい数字を置かない)。**控え(`ServicesLease`)の欄を足したら `currentSchemaVersion` を +1**
  (読み替えは置かない)。Android 実機の `adb reverse` は親が張り、控えの `adbReverse` で外す(`ServicesAdbReverse`。資源ではないので
  解除の失敗で控えを残さない)。**張る前に `--list` で宛先を見る** —— 同じ宛先なら触らず、別の宛先なら起動の失敗(届く・届かないを
  推定で言わない)。`services reset --force` は**生きている持ち主の控えを消さない**(所有者には合図して排他の外で待ち、待ち切れなければ
  何も消さない・run は止めない・読めない控えもその pid が生きていれば消さない。判定は `Reset.forceDecision` の純粋関数)。
  **排他は押し切らない**(`ServicesLock` に強制解除の経路を足さない。取れなければ消さずに止める)。**排他の実体は固定ファイルの flock**
  (mkdir + 「死んだ持ち主を照合して削除」に戻さない = 照合と削除の間の窓で他者のロックを消す)。親だけが書く場所(`services.lock/`・
  `services/`・`mcp-ask-offered.json` 等)を足したら `ScenarioSandbox.writeDeniedPaths` にも足す(flock は inode に付く = 消されると排他が崩れる)。
  **控えを書く・消すのは `ServicesLeaseStore.write` / `.remove` だけ**(機械共通の索引 `~/.fleetest/services-leases/` を同時に保つ =
  run ボードはこの索引から控えを引く。直に `removeItem` すると監視と `services status` が食い違う。`ServicesLeaseIndexTests` が走査で落とす。DS-18.10)。`services up` の引数(`--physical` / `--serial`)と run の実機のレーンは `ServicesUpOptions` の1箇所で
  `ServicesSession.up` へ入る(呼び手ごとに別の経路を作らない)
- **外部のサーバーへの転送(`forwardTo`。DR-398)**: 許可は `sandbox.allowedDomains` だけで決める・証明書の検証を外す口を置かない・つなげなかった分を本物の応答に数えない・
  外部へ流す経路を足したら `ExternalUpstream.refusal`(書き込みは `forwardWrites` だけ)をつなぐ前に見て、止めた事実をシナリオへ届ける
  (セッションがあれば `reportProblem(_:to:)`・無ければ `reportProblem(_:on:)`。403 をアプリへ書く**前**に送る)
- **`stub` の中継(DR-396・RR-17)**: 通信元を言えない接続を本物へ流さない(差し替えが効かなかった事実が消える)・指定の寿命は制御ソケットの
  接続に結ぶ・子がつなぐソケットは `DeviceSessionHandoff.socketPaths` に載せる(サンドボックスの枠に名指しされる)・Emulator の起動引数の
  `-feature -WiFiPacketStream` を外さない
