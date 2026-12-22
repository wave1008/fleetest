---
paths:
  - "Sources/FTRemote/DispatchOrder.swift"
  - "Sources/FTRemote/HostOccupancy.swift"
  - "Sources/FTRemote/RemoteDispatchLock.swift"
  - "Sources/FTRemote/RemoteDispatchQueue.swift"
  - "Sources/FTRemote/RemoteDispatchWait.swift"
  - "Sources/fleetest/ApiRunCommand.swift"
  - "Sources/fleetest/ApiRunEvents.swift"
  - "Sources/fleetest/ApiRunMachineFanout.swift"
  - "Sources/fleetest/DeviceMachineRunner.swift"
  - "Sources/fleetest/DispatchPrelock.swift"
  - "Sources/fleetest/DispatchTicketIssuer.swift"
  - "Sources/fleetest/FleetRunner.swift"
  - "Sources/fleetest/LocalDispatchLock.swift"
  - "Sources/fleetest/MachineFanoutFrontHalf.swift"
  - "Sources/fleetest/ProfileRunner.swift"
  - "Sources/fleetest/RemoteLock*.swift"
  - "Sources/fleetest/RemoteRunDispatcher*.swift"
  - "Tests/**/*DispatchLock*.swift"
  - "Tests/**/*DispatchQueue*.swift"
  - "Tests/FTCoreTests/DispatchOrderTests.swift"
  - "Tests/FleetestTests/DispatchPrelockTests.swift"
  - "Tests/FleetestTests/DispatchTicketPlumbingTests.swift"
  - "Tests/FleetestTests/LocalDeviceLeaseWaitPolicyTests.swift"
  - "Tests/FleetestTests/LocalLeaseRefusalBeforeDispatchTests.swift"
  - "Tests/FleetestTests/MachineFanoutFrontHalfTests.swift"
  - "Tests/FleetestTests/RemoteLockCommandTests.swift"
  - "Tests/FTCoreTests/DispatchUnlockThisMachineTests.swift"
  - "Tests/FleetestTests/DispatchWaitingEventTests.swift"
  - "Sources/FTRemote/RemoteDispatch.swift"
  - "Sources/FTRemote/RemoteHostFacts.swift"
  - "Sources/fleetest/Fleetest.swift"
  - "Sources/fleetest/MultiTargetRunner.swift"
  - "Sources/fleetest/RemoteAlign.swift"
  - "Sources/fleetest/RemoteCommands.swift"
---

# run のロック(1マシン1 run・待機列・複数機械の取得順) の規律

- **1マシンで同時に走る run は1本**(DR-97「高負荷になりすぎてテストが不安定に
  なる」= 避けたい副作用ではなく**守りたい不変条件**)。`dispatch.lock` は **`~/.fleetest/`**
  (機械グローバル)に1本で、**リモートのディスパッチもローカル run も同じロックを取る**
  (`Sources/fleetest/LocalDispatchLock.swift`。RR-13)。守る規律6つ:
  **①置き場を `<base>` の下に戻さない**(守るのはマシンの資源 = デバイス・ポート。base が2つあると
  ロックが割れるのに取り合う相手は同じ)/ **②ローカルの取得もコマンド文字列を書かない**
  (`RemoteDispatchQueue` が作る同じシェル片を `/bin/sh -c` で撃つ)/ **③取るのは run の入口**
  (ビルドにもデバイスにも触る前。`swift build` も重い負荷なので直列化する。**dry-run は取らない**)——
  **複数機械 fan-out は配分にシナリオ一覧が要る**ので、`DeviceMachineRunner` / `ApiRunMachineFanout` は
  **①チケットを `ScenarioHost.build` より前に発行して `setenv` で確定**(発行だけでは効かない ——
  取得側は `resolveTicket(environment:)` で環境を見るので、書かないと取得時の `Date()` で
  採り直され、build 中に並んだ別 run に追い越される)**②ローカルのロックを build の前に先取りし、
  配分が確定したら local に配られたかに関わらず無条件で解放**する(build を直列化するための
  一時的な先取り)。**本取得は `DispatchPrelock` が local を含めて全順序どおり**行う/
  **④ローカルのロックの回収は pid(+ `acquiredAt` との開始時刻の照合 = pid の再利用を弾く。
  `ProcessLiveness.isAliveAndNotStartedAfter`)**(リモートの pgrep はローカル run を見つけられず、掛けると
  死んだロックが永久に残る。同じ機械の pid は確定できるので**リモートより強い**判定)。
  **回収は待機の毎周試す** —— 1回だけにすると、待ち始めた時点では保持者が生きているのが普通なので
  その1回はほぼ必ず空振りし、**そのあと保持者が死んでも二度と試さない**(実地 2026-09-22:
  run の親を SIGKILL した後、待っている run が上限まで待ち続けた)。
  「他人のロックは何周しても答えが変わらない」は他人のロックには正しいが、**自分のロックは
  待っている間に保持者が死ぬ = 答えが変わる**(→ MN-42.1・MN-42.2)/
  **⑤ランナー機で自壊させない** —— ディスパッチ先の `run --runner local` は向こうから見れば手元の
  run なので、`RemoteShell.remoteRunCommand` が `FT_DISPATCH_LOCK_HELD='local'` を export して
  二重取得を止める(**`remoteExecCommand` には置かない** = exec はロックを取らない)/
  **⑥run-lease(デバイスごと)は残す** —— MCP の印と `start-device` 等は dispatch.lock を取らないので、
  デバイスごとの調停はあちらでしか成立しない。順序は「マシンの門 → デバイスの門」だが、**fan-out の
  `rejectIfLocalDevicesLeasedBeforeDispatch` だけは手前**(読み取りの先読み = どのロックも取る前に断る)。
  **`--wait-lock` が渡されていれば、この先読みも待ってから再判定する**(`WaitLockPolling` の同じ刻み。
  1マシン1 run が保証されている = 走っている run が終わればデバイスの lease は**必ず**空くので、
  待たずに断ると連続実行の後発が待機列に並べないまま落ちる。→ MN-42.4)
- **順番待ちは FIFO の待機列**(RR-18.9。`FTRemote.RemoteDispatchQueue`):
  `dispatch.lock` の**手前**に `~/.fleetest/dispatch.queue/<13桁epoch>~<issuer>~<group>` を置き、
  **先頭のチケットの持ち主だけが `mkdir` を撃つ**(ロックの原子性は mkdir のまま)。
  守る規律4つ: **①待たない取得も列を通す**(通さないと並んでいる人を追い越せて FIFO が壊れる。
  列を通らないのは `--force-lock` だけ)/ **②チケットの鍵は発行側が1回だけ採り
  `FT_DISPATCH_TICKET` で全機械へ運ぶ**(機械ごとに採り直すと同じ run の前後関係が機械によって
  食い違い、互いに相手の機械を待つ)/ **③失効は mtime の 30 秒**(= ポーリング間隔 × 3。
  **ここが唯一 mtime に頼る場所** = 発行側の pid はランナーから見えない。**失効しても run は
  1本も殺さない** —— 列から落ちるだけで、ロック本体には時刻判定を一切入れない)/
  **④保持者が読めないときに「実行中」と言わない**(自分の番でないだけのときは、控えが nil でも
  ロックは空いていることがある = RR-18.7「不明と空きを混ぜない」の同型)。
  待機は `dispatchWaiting`(NDJSON)で拡張の実行ログビューへ出し、**ログとイベントは同じ刻みの
  式を1つ通す**(数字が2箇所で食い違わない)
- **複数機械 run のロックは親が1台ずつ取る**(資源順序付け。RR-18.10。
  `FTRemote.DispatchOrder` / `Sources/fleetest/DispatchPrelock.swift`): **全員が同じ順序でしか
  取らない**ので循環待ちを作れない(検出も自己解消も要らない)。守る規律6つ:
  **①順序の鍵はランナーのハードウェア UUID**(`IOPlatformUUID`。**IP は1台に複数付き・
  ホスト名は重複と mDNS で変わる・`<base>` 配下の ID は同じ Mac に base を2つ作ると割れる**。
  採取は接続の1往復に相乗り = ssh を足さない)/ **②並べ替えは `DispatchOrder.sorted` の1箇所**
  (不明は最後尾・tie-break まで下ろして全順序にする = 非安定ソートで並びが揺れない)/
  **③印(`FT_DISPATCH_LOCK_HELD`)は真偽値でなく ssh 宛先**(環境変数は子孫へ継がれるので、
  真偽値だと別の宛先の子まで取得を飛ばして誰もロックを持たない)/ **④子は取得と解放の両方を
  スキップする**(取得だけ飛ばすと子の defer が親のロックを消し、解放だけ飛ばすと子が親を待って詰む)/
  **⑤子へ `--wait-lock` を渡さない**(待つのは親。渡すと親が待ち切った上限を子がもう一度払う)/
  **⑥local を全順序の外へ出さない**(→ MN-42.3) —— 「手元はもう取ってあるから飛ばす」という口を作ると、
  **A が手元を握って M1Max を待ち、B が M1Max を握って手元を待つ**形が作れて①〜②の保証が消える
  (build 前の先取りは**必ず解放してから** `acquireInOrder` に入る。`DispatchPrelock` の local 分岐から
  取得を飛ばす return を足さない = `DispatchLockBeforeBuildOrderingTests` が走査で固定)。
  **取れなかった機械は飛ばす**(部分列でも順序の一貫性は保たれる)・**印が無ければ子が自分で取る**
  ので単発 run は無改造。**緑の run では1度も実行されない**ので、差し替え口に偽のランナー群を
  注入した単体と、**順序付けが無い形で確定的にデッドロックする陽性対照**を対で置く
