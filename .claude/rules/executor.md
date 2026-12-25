---
paths:
  - "Sources/FTCore/JudgmentCapture.swift"
  - "Sources/FTCore/AppDriver.swift"
  - "Sources/FTCore/LocatorResolver.swift"
  - "Sources/FTCore/RunOrchestrator.swift"
  - "Sources/FTCore/RunTypes.swift"
  - "Sources/FTCore/RunSummary.swift"
  - "Sources/FTCore/BridgeLiveness.swift"
  - "Sources/FTCore/ScenarioRunner.swift"
  - "Sources/FTCore/RunProfile.swift"
  - "Sources/FTCore/ResolvedProfile.swift"
  - "Sources/FTCore/ProfileResolver.swift"
  - "Sources/FTCore/RunTunables.swift"
  - "Sources/FTCore/ScenarioExecutionSettings*.swift"
  - "Sources/FTCore/ScenarioHost.swift"
  - "Sources/FTScenarioRunner/ScenarioRunnerMain.swift"
  - "Sources/FTCore/ScenarioEvent.swift"
  - "Sources/fleetest/RunCommonOptions.swift"
  - "Sources/FTCore/StepExecutor*.swift"
  - "Sources/FTCore/SystemUIGate*.swift"
  - "Sources/FTDSL/FTRuntime.swift"
  - "Sources/FTDSL/FTRuntime+*.swift"
  - "Sources/FTDSL/FTDriveCoreTypes.swift"
  - "Sources/FTDSL/DSLRunRecords.swift"
  - "Tests/FTCoreTests/AppDriverDefaultDispatchTests.swift"
  - "Tests/FTCoreTests/DriverErrorMessageTests.swift"
  - "Tests/FTCoreTests/OCRShortcutSkipNoteTests.swift"
  - "Tests/FTCoreTests/OCRShortcutWiringTests.swift"
  - "Tests/FTCoreTests/OCRToggleWiringTests.swift"
  - "Tests/FTCoreTests/OCRModelCompileWaitGateTests.swift"
  - "Tests/FTCoreTests/OCRModelCompileWiringTests.swift"
  - "Tests/FTCoreTests/OCRWitnessBandExploration.swift"
  - "Tests/FTCoreTests/ResolvedProfileDeviceLimitTests.swift"
  - "Tests/FTCoreTests/ScenarioExecutionSettingsTests.swift"
  - "Tests/FTCoreTests/ScenarioHostChildEnvironmentTests.swift"
  - "Tests/FTCoreTests/ScenarioHostDeadlineExclusionTests.swift"
  - "Tests/FTCoreTests/ScenarioHostDebugTests.swift"
  - "Tests/FTCoreTests/ScenarioHostDryRunDetailTests.swift"
  - "Tests/FTCoreTests/ScenarioHostInstallArgumentsTests.swift"
  - "Tests/FTCoreTests/ScenarioHostPackageRootTests.swift"
  - "Tests/FTCoreTests/ScenarioHostRegisterChildProcessTests.swift"
  - "Tests/FTCoreTests/ScenarioHostRunnerUnavailableTests.swift"
  - "Tests/FTCoreTests/ScenarioHostSkipBuildStaleTests.swift"
  - "Tests/FTCoreTests/ScenarioHostWatchdogDurationTests.swift"
  - "Tests/FTCoreTests/ScenarioHostWatchdogExitedChildTests.swift"
  - "Tests/FTCoreTests/SystemUIGateAssertOnAlertTests.swift"
  - "Tests/FTCoreTests/SystemUIGateTests.swift"
  - "Tests/FTDSLTests/FTRuntimeFailureKindTests.swift"
  - "Tests/FTDSLTests/FTRuntimeLifecycleTests.swift"
  - "Tests/FleetestTests/ResolvedProfileDeviceScopeTests.swift"
  - "docs/design/response.md"
---

# StepExecutor(実行時設定・失敗の文言・システムアラート) の規律

- **失敗の文言は構成(OS・ブリッジ・実機か)を知っている必要がある**(`FTCore.DriverErrorContext` を
  `DriverError` の同伴データに必須で持たせる。既定値を置かない = 新しい経路が渡し忘れたらコンパイルで止まる)。
  **detail に渡すのは一次情報だけ**(完成した説明文を渡すと固定文が二重に出る)→ MN-27
- **type の読み返しの有無はドライバの能力**(`AppDriver.verifiesTypedText`。xcuitest ランナー/
  Android 注入器 = true・in-app = false で、false のときだけ `StepExecutor` がホスト側で読み返す)
- **実行時設定は継ぎ目で解かない**。`fm`(`FMConfig`)/ `heal` / `occlusionOCR` / `containerInference` / timeouts は
  `FTCore.ScenarioExecutionSettings` 1つに束ね、`runSequential`/`runParallel` → `RunOrchestrator` →
  `ScenarioRunner.runOne` → `ScenarioHost.run` をそのまま通す。**既定値はこの型の init 1箇所だけ**
  —— 層ごとに引数へ解くと、その層の既定が**渡し忘れを合法にする**(コンパイルでも実行でも
  見えない)→ MN-17。プロファイル由来の値の写像元は変換 init
  (`ResolvedProfile` / `DeviceIndependentRunSettings` から)**だけ**で、欄を足して写像を忘れると
  `ScenarioExecutionSettingsTests` の `Mirror` 走査が落とす。
  **走査テストは型の効かない継ぎ目にだけ置く**(`OCRToggleWiringTests` に残すのは子プロセス境界の
  3本。型で守れる区間の走査は、リファクタのたびに走査だけが落ちる)。
  **`occlusionOCR` は OCR 全体のスイッチではない** —— プロファイルの `ocrTextVisibilityCheck`
  (可視性検証の OCR 段だけ)なので、**OCR の用途が増えてもこの Bool を再利用せず欄を足す**。
  **FM / OCR の親スイッチ(`fm` / `ocr`)は置かない**(DR-77。キーも
  チェックボックスも無い)—— FM を呼ぶかは `FMConfig.enabled = fmTextVisibilityCheck || screenLooksLike`
  で導く(両方 false なら実行バイナリへ `--no-fm`)。親と子で同じ状態を2か所に持っていた
  → MN-23
- **受け手の環境で正解が変わる既定(待ち・締切・操作の所要)は `FTCore.RunTunables` に置く**(DR-170)
  (`ScenarioExecutionSettings.tunables` で運び、子へは `--tunables` の JSON 1つ)。欄名は将来の
  プロファイルのキー名。開放は `RunProfileDocument` に欄を足して変換 init で写すだけ。判定の閾値・
  安全網の上限は入れない。読むのは `StepExecutor` / `FTDriveCore` の `tunables` で、
  `?? FlowStep.defaultXxx` の固定値へ落とさない(`RunTunablesWiringTests`)。**コード生成は
  プロファイルを持たないので `FlowStep` の定数のまま**。**MCP は `profile` で作ったセッションだけそのプロファイルの値**
  (`DeviceSession.profileExecution` に `ScenarioExecutionSettings(resolved)` から `RunTunables` と容器推定を覚え(**以後の宛先を省いた呼び出しが
  来る port / serial の直接の鍵にも置く** = `rememberProfileExecution`)、executor の組み立てと
  セレクタ解決が `MCPServer.executionDefaults(args)` / `containerInferenceEnabled(args)` で読む。udid / serial の直指定は既定。
  既定の `RunTunables()` を直に渡すと ft_batch で通った手順が run で赤になる = `MCPProfileExecutionDefaultsTests`)
- **システムアラートの判定は2段**: 登録がある間は `SystemUIGate` が毎ステップ止める / 登録が
  無いときは **launch 直後と CAE の各フェーズの先頭の後の最初の触る操作と、失敗時だけ1回聞いて** `system-alert-present` の注記と
  題名を残す(止めない・閉じない)。画像判定の撮り分けもこの答えを使い、まだ聞いていなければフェーズの最初の画像判定で
  1回だけ聞く(ユーザー決定)。加えて**ツールが対象を待った後(有効待ち・ロケータの再試行)の指で触る操作だけ**は撃つ直前に1回聞き、前面なら撃たずに赤(DR-298)。待ち付きの手でアプリの木に相手が無い周回だけは 1 秒に1回聞き、SpringBoard の木で解ければ待ちを打ち切る(DR-359)。常時監視へ広げない。
  **画像判定の絵(可視性検証・findImage 系・分類器・screenLooksLike)は `StepExecutor.judgmentScreenshot` /
  `judgmentCapture` だけで撮る**(主ドライバの `screenshot()` を直に呼ばない = `JudgmentCaptureTests` の走査。
  撮り分けは `FTCore.JudgmentCapture`: inapp-boost モードでキーボード表示中かフェーズの照会でアラートが前面のときか、前面を離れたかもしれない印(`appMayHaveLeft`)があって前面に無いと答えたときだけ XCUITest)。
  **失敗時の証跡の絵は inapp-boost モードなら XCUITest(`XCUIScreen`)で撮る**(`FTRuntime.handleFailure`。in-app の絵は
  アプリの window しか描かず OS のアラートが写らない)。保存前に PNG の向きの申告で回す(`FailureEvidenceImage.displayOriented`。横向きで 90° 回ったままになる)。**iOS の「飲まれたタップ」注記はアラートの可能性を
  併記する**(iOS の木はアプリのプロセスだけ = アラートを出したタップも無変化に見える)
- **前のシナリオが残したシステムアラートはシナリオの開始前に消す**(CLAUDE.md「失敗の記録と操作の規律」の、ツールが閉じる範囲の続き)。
  押すのは何も決めないボタンと権限の拒否側と、ソフトウェアアップデートの保留(「あとで」。開始前に残っている分だけ)だけ・無いか押しても残れば Simulator は
  SpringBoard の起こし直し(押し直さない。横向きで出たまま縦へ戻ったアラートはボタンがアラートの枠の外へはみ出し、押しても閉じない)→ MN-72
- **判定の関数を `StepExecutor` の static に置かない**。置くと判定の型が実行機に依存する(依存は実行機 → 判定の
  一方向。ロケータ解決は `LocatorResolver`・容器推定は `ContainerGeometry`)。コンパイラは止めないが、実行機の外からの
  `StepExecutor.<member>` の参照は `StepExecutorExternalReferenceTests` の表が止める(判定なら表へ足さず FTCore の型へ置く)。
  実行機の中に判定の static を足すと `StepExecutorStaticJudgmentTests` が落とす(凍結表 `frozen` は空。足して通さない)→ MN-57
- **`AppDriver` に既定実装を足すときはプロトコル要件にも宣言する**(要件でないと存在型越しの呼び出しが黙って既定実装に落ちる。
  `AppDriverDefaultDispatchTests`)
- **ブリッジの ref は、そのドライバが最後に撮った木の中でだけ有効**(ランナー・in-app・Android のブリッジは撮るたびに ref の表を作り直す)。
  **撮ったら、その後に撃つ ref はその木から引き直す**(`liftCoveredTarget` / `ClearOutcome.cleared(actingDriverSnapshot:)` /
  `awaitTypeCommit` の `liveRef`)。事後確認・読み返しの撮影の後に撃つ前の `element.ref` を使うと、番号のずれた別の要素に撃って
  成功を返す(E2E-CMP S0040 で replace の打鍵がパスワード欄へ入った = MN-92.4)。引き直せなければ撃たずに失敗にする
