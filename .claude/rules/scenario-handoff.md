---
paths:
  - "Sources/FTAndroid/AndroidDeviceTraits.swift"
  - "Sources/FTCore/BroadcastPlan.swift"
  - "Sources/FTCore/DeviceRequirement*.swift"
  - "Sources/FTCore/DynamicSplit.swift"
  - "Sources/FTCore/NotApplicableHandoff.swift"
  - "Sources/FTCore/RunOrchestrator+DeviceRequirements.swift"
  - "Sources/FTCore/RunOrchestrator+WorkerLoop.swift"
  - "Sources/FTCore/ScenarioQueue.swift"
  - "Sources/fleetest/AndroidDeviceKindResolver.swift"
  - "Sources/fleetest/ApiDeviceTraitsCommand.swift"
  - "Sources/fleetest/DeviceRequirement*.swift"
  - "Sources/fleetest/DeviceTraitsObserver.swift"
  - "Sources/fleetest/DynamicDispatcher.swift"
  - "Sources/fleetest/IOSDeviceKindResolver.swift"
  - "Tests/**/*NotApplicable*.swift"
  - "Tests/**/*DeviceRequirement*.swift"
  - "Tests/**/DynamicDispatcher*.swift"
  - "Tests/**/*DeviceKindResolverTests.swift"
  - "Tests/FTCoreTests/DynamicSplit*.swift"
  - "Tests/FTCoreTests/ScenarioQueue*.swift"
  - "Tests/FTCoreTests/PulledDispatchTests.swift"
  - "Sources/FTCore/RunOrchestrator+Supervision.swift"
  - "Sources/FTCore/RunTypes.swift"
  - "Sources/FTCore/StdioPullSource.swift"
  - "Sources/fleetest/ApiRunMachineFanout.swift"
  - "Sources/fleetest/DeviceMachineRunner.swift"
  - "Sources/fleetest/MultiTargetRunner.swift"
  - "Sources/FTCore/RunOrchestrator.swift"
  - "Sources/FTCore/WorkQueueProtocol.swift"
  - "Sources/fleetest/RunMemoRelay.swift"
---

# シナリオの台への割り当て(台の条件・対象外の回し直し) の規律

- **台の条件(`@RequiresDevice` / `@ExcludesDevice`)の機械をまたぐ判定は、親が子の機械の台の性質を `fleetest api device-traits` で読む**(DR-237。`DeviceRequirementFanout`。読みに失敗した機械はその台を「読めなかった」にしてログ1行・他の機械へ波及させない。どの機械も取れないシナリオはログだけで結果に書かない)
- **対象外(`notApplicableReason`)で終わったシナリオは確定させず、同じ run の未試行の台へ回す**(DR-214。判定は `NotApplicableHandoff.decide` の1箇所 =
  機械の中は `ScenarioQueue.noteNotApplicable`・機械をまたぐ run は `DynamicDispatcher.handleNotApplicable`)。守る規律3つ: **①子は機械の中に回す先が無いときだけ
  親へ `na` を撃ち、返事(`verdict`)が来るまで結果を確定しない**(`ScenarioPullSource.declareNotApplicable` は既定実装を置かない。中断・EOF は従来の対象外)/
  **②尽きたレーンを終わらせない** —— 他のレーン(親は他のエントリ)が束ねていないシナリオを走らせていて、それを自分がまだ試していない間は保留する
  (対象外で戻ってくるため。保留しないと健全な台が尽きて終わった後に「未試行の台が落ちた」と読まれて赤になる)。
  **親のレーンの印はそのレーンの次の要求で消える**ので、子は配られた単位を機械の中で回し直し始めたら `kept`(on)を、
  手元で終わったら `kept`(off)を親へ送る。**台の条件に合わないレーンが引いて手元に戻した単位も同じ**(`ScenarioQueue.parkedUnits`。
  送らないと、親が引いたレーンの印を走行中と数えて取れるレーンを保留し続ける)。on は、取れるレーンが変わる出来事(不達の振り直し・
  2回目以降の宣言・レーンの終わり)でも送り直し、取れるレーンが居なくなったら off にする。(`ScenarioPullSource.noteKept` は既定実装を置かない。親は `DynamicDispatcher.State.kept`
  でも待たせる。これが無いと手元の6台が順に試す間に他のマシンが終わり、最後に赤になった = 11/23 の回帰の E2E-Android)。
  **親へ頼まずに手元で待ち始めるレーンは、待ち始めに1回 `gone` を送る**(終わった単位の印が親に残り、ほかのレーンを保留し続ける)。
  **待たせたレーンが手元に戻った item を取れなくなる形を作らない** —— 親は `kept`(on)を受けたらそのマシンの保留中の要求へ
  `again`(`PullAnswer.recheck` = 尽きにしない)を返して手元を見直させ、子は回し直し中の item を自分がまだ試していない間は親へ頼まず
  手元で待つ(どちらが欠けても、2台のマシンが互いの回し直しを待ち合って終わらない。`NotApplicableMutualHandOnTests`)。
  **親の仮置き(`DynamicSplit.decide` の `triedBy`)は、試したエントリのレーンを置き場に数えない**(数えると取れないレーンへ仮置きして
  全員が保留し、空いたレーンは見直しの時刻を作らないので run が止まった = 11/26 のフル E2E。`triedBy` に既定値を置かない)。
  **親の「戻ってくるかもしれない」には同じエントリの別のレーンも数える**(1回の見直しで同じ子の1本へ渡し残りへ none を返すと、
  子が記帳する前に none でレーンを終わらせ、子の中の「試していない台が落ちた」= 赤になった)/
  **③`@RunInOrder` / `@RunOnSingleDevice` は動かさず、`@RunOnSingleMachine` は機械の中だけ**。回し直した分は子の割り当て(`assigned`)から外す
  (結果の照合に残すと「結果が無い」になる)。**iOS Simulator と Android Emulator は、試した台と同じ観測の種類(iOS = simctl の機種 + runtime・Android = AVD の `hw.device.name` + `image.sysdir.1` + ヒンジ。
`NotApplicableHandoff.covered`)の台は試した扱い**(機械の中は `RunWorker.deviceKind`・親は `IOSDeviceKindResolver` / `AndroidDeviceKindResolver`。
Android の文字列は `AndroidDeviceTraits.emulatorKind` の1か所・別の機械の AVD は `remote exec <機> -- api avd-kinds <AVD>...` で読む)。
**種類はプロファイルの `model`(表示専用)から作らない・不明(実機・
  解決できない台を含むエントリ)は覆わない**・**覆いの証拠は試した台で観測した種類だけ**(子が `na` の `kinds` で送る。親がエントリの台を引き直した種類は証拠にしない = 子は台を絞り、引き直した台と使った台は限らない)・親の観測は配り手を作った時点に裏で引き、機械ごとに1回(子の出力を読むスレッドで ssh を待たない)。配る側の除外は `DynamicDispatcher.isExcluded` の1箇所
