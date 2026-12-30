# 実行結果の JSON(results/)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 正典 | `results/` に貯まる実行結果の JSON のスキーマ(唯一の定義元) | 結果 JSON を読む/変えるとき | 結果の分析コマンドの使い方(→ [user-docs/reference/running/results_analysis_ja.md](user-docs/reference/running/results_analysis_ja.md)) |

`fleetest run` / `fleetest api run` は結果を `<project>/results/` に貯める。
**このページがスキーマの唯一の定義元**(DTO は `Sources/FTCore/RunRecord.swift`)。

```
results/runs/<YYYY-MM>/<runID>/
  run.json                   ... この run 全体(RunMetaRecord)
  scenarios/<シナリオID>.json  ... シナリオ 1 回分(ScenarioRunRecord)
  scenarios/<シナリオID>~2.json ... 同一 run 内の再実行(連番)
  host-metrics.ndjson        ... 実行中のホスト負荷(cpu/gpu/mem)と FM(回数・死活)/Vision(回数。OCR・画像分類器)
  events/<シナリオID>[~N].ndjson ... シナリオ 1 回分の実行ログ(時刻付き。scenarios/ と同じ名前で対になる)
  events/.inflight-<UUID>.ndjson ... 書き込み中、または途中で kill されて確定しなかった実行ログ
  superseded/<シナリオID>[~N].<k>.json ... 凍結・環境エラーの振り直しで取り消した記録(消さず退避)
  events/superseded/<シナリオID>[~N].<k>.ndjson ... 同じ取り消しの実行ログ(json と同じ k)
  diagnostics/<udid先頭8桁>-<時刻>-<理由>.txt ... iOS Simulator の不具合を検出した時点の状態(`launchctl list` の SpringBoard 等・直近 10 分の統合ログ・ホストのクラッシュレポート名)。理由は `display-not-applied` / `bridge-startup-timeout` / `worker-revive`(同じ置き場・udid・理由は統合ログを遡る 10 分の間に1回)。**`bridge-startup-timeout` の多くは `<プロジェクト>/.fleetest/diagnostics/` に入る** —— ブリッジの供給はシナリオのビルドと並行で、run の結果フォルダが決まる(`RunRecorder.begin`)前に時間切れになるため。採れなかった項目は「not captured: …」と事実だけ書く。統合ログは背景で採るので、書き終える前にプロセスが終わると「log not captured」が残る。保持容量の掃除の対象外(1ファイル約 160 KB 以下)
```

`runID` = `<yyyyMMdd-HHmmss(UTC)>Z-<乱数8hex>`(固定幅なので**辞書順 = 時系列順**)。
マシン名は入れない(ホスト名が表示へ漏れるため。複数マシンの衝突回避は乱数の幅で担保し、
どの機械の run かは `host` 欄が持つ)。2026-09-01 より前の記録は `<yyyyMMdd-HHmmss(UTC)>Z-<マシン名>-<乱数4hex>` で、そのまま読める。

**後方互換の契約**: 後発追加の欄は Optional にする。必須にした欄は、既存の記録の移行スクリプトを同じ変更に入れる(読み替えは置かない。.claude/rules/results-retention.md)。**古い run も読み続けられる**ように、
新しい欄が無い = キーごと省略される(空配列・false は書かない)。rawValue(`failureKind` /
`notes` の文字列)は永続化されるので**一度出したものは変えない**。

---

## 保持容量(何がいつ消えるか)

run の**完了後に、別プロセスの背景で**保持容量の掃除が走る(既定 ON。切るのは `sweepAfterRun`)。
**テストの実行時間には含まれない** —— run は掃除を起こしたら待たずに終わる(`RunCompletionSweep`)。
**発動するのは合計が上限の 90% を超えたカテゴリだけ**で、古いセッションから**丸ごと**落として
90% まで戻す(次の run が書く分として上限の 10% を空けておく。半端に残るセッションを作らない)。
判定は `FTCore.RetentionSweep.plan`(純粋関数)、90% は `RetentionPolicy.sweepTriggerPercent` が唯一の定義元。
**消す処理は機械で同時に1本**(`FTCore.RetentionSweepLock` = `~/.fleetest/retention-sweep.lock` の flock)。
背景の掃除は先客がいれば黙って抜け、手動の掃除は先客の pid を名指しして断る。

| カテゴリ | 対象 | 削除の単位 | 既定の上限 | 最小値 |
|---|---|---|---|---|
| `deviceCaptures` | シミュレータ内の XCUITest 添付(Apple の仕組みが勝手に撮る録画・スクショ) | ブリッジのセッション | 2 GiB | 1 GiB |
| `recordings` | fleetest の録画 `results/runs/<月>/<runID>/recordings/` | run 1件 | 50 GiB | 2 GiB |
| `reports` | `<project>/reports/` と、実行プロファイルの `reportDir` が指す置き場の `.md`・`.png`・`.failure.json`(直下の `scenario-<日付>-…` と run の要約 `run-<日付>-<時刻>-<8桁>.md` の命名に合うものだけ。run の要約も同じ日の単位で消える。1回きりの `--report-dir` は記録が無いので見ない) | 日 1件 | 2000 MiB | 100 MiB |
| `logs` | `<repoRoot>/.fleetest/*.log` | ファイル1本 | 100 MiB | 10 MiB |
| `xcresult` | `<repoRoot>/.fleetest/xcresult/`(XCUITest ランナーの結果の束) | 束1つ(起動1回ぶん) | 5 GiB | 1 GiB |
| `eventLogs` | 実行ログ `results/runs/<月>/<runID>/events/`(`.inflight-*`・`superseded/` を含む) | run 1件 | 2 GiB | 100 MiB |

**最小値は書き込みの門だけで効かせる**(`api retention --import` が未満を断り、設定タブは欄の下限で
最小値へ引き上げて送る)。定義元は `RetentionPolicy.min…`、拡張へは `api retention` の `minimums` で渡す。
実効値(掃除が使う値)は設定ファイルの値を引き上げない。

**結果 JSON は消えない**。`recordings/` を落としても `run.json` と `scenarios/*.json`、
`host-metrics.ndjson`(1本の上限 16 MB・超えたら `.1` へ1回だけ回す = 1 run 最大 32 MB)は残るので、
フレークの推移も LPT の実績も過去に遡れる。`superseded/` の json も消さない。**消えるのは録画・レポート・実行ログ(`events/`)だけ** —— 古い run の
`reportPath` が指す `.md` は消えている場合があり、読み手は不在に耐えること(拡張の2経路は
存在を確かめてから開く)。

**消さないもの(guarded)**: 終わったばかりの自分の run / 進行中の run(`run.json` に完了時刻が無い)/
今日のレポート / 生きているブリッジのログ / 稼働中ブリッジが開始した後の添付 / **生きているブリッジが
書き込み中の xcresult の束**。
guarded だけで線を超えていても**消せるものは全部消す**(線に届かないことを理由に手を止めない)。

**背景の掃除は時間で打ち切らない**(テストに乗らないので打ち切る理由が無い)。次の run と
重なっても邪魔しないよう**背景帯**(`PRIO_DARWIN_BG`)で CPU とディスクを譲る。顛末は
`<repoRoot>/.fleetest/cleanup.log`(毎回上書き)。手動は `fleetest clean` / 設定タブの「今すぐクリーンアップ」
(同じ 90% の規則)。**`--dry-run` は1バイトも消さずに一覧だけ出す**(錠も取らない)。

設定は `fleetest api retention`(マシン設定 `~/.config/fleetest/config.json`。VSCode 設定ではない
= 端末から直接打った run にも効く)。拡張はモニターの設定タブ「ログ・録画」のクリーンアップ欄から同じ口を叩く。

**`deviceCaptures` はもう新しくは溜まらない**。ブリッジの起動時に XCTest の自動記録を止めている
(`BridgeLauncher.captureSettings` = 静止画・常に捨てる)。ビルドが書く既定は「動画で撮る・成功したら
捨てる」で、終わらない UI テストであるブリッジでは捨てる時点が永久に来なかった。実測(XCUITest 3本):
既定 = 動画 4 本・59.8 MB 増 / 停止後 = 増加 0(合否と所要は同じ)。**残るのはこの設定より前に
起動したブリッジの分だけ**で、それをこの掃除が片付ける。
同じ理由で、ブリッジを起こす `xcodebuild` には**結果の束と作業フォルダの置き場を必ず渡す**
(`-resultBundlePath <tool>/.fleetest/xcresult/bridge-<port>.xcresult` を起動のたびに作り直す・
`-derivedDataPath` はビルドと同じ置き場)。渡さないと Xcode が既定の DerivedData に起動ごとの新しい
フォルダを作り、誰も読まない結果の束を積んだ(実測 100 個・1.8 GB・1 日約 50 個)。**孤児**
(生きたランナーの居ないポートの束)は `BridgeLauncher.sweepOrphanResultBundles` が provision の
入口で無条件に消す。

**`xcresult` は生きているブリッジの分を消せない**(guarded)。束の中身は XCTest が起動から継続して
書き込む**セッションログ**(「終わらない UI テスト」の全操作 —— `XCTWaiter` / `XCTContext` の活動の
生ログ)で、`BridgeLauncher.captureSettings`(動画・スクショを止める設定)の対象外(実測: 実機ブリッジ1本を 75 分立てただけで 324 MB、8台規模の負荷試験では全体で 733 MB/時)。
**このログを起動時の設定で絞れる手掛かりは調べて見つからなかった** —— xcodebuild の
`-collect-test-diagnostics on-failure|never`(xctestrun の `DiagnosticCollectionPolicy`)は候補に
見えたが、その説明(「失敗検知時の sysdiagnose 風の追加診断」)どおり失敗時専用の別診断を切り替える
もので、このセッションログ自体は一度も失敗していないブリッジでも起動から継続して書かれる
(この Mac の実データで確認: 3時間以上生きているブリッジの束のログが、テスト失敗が一度も
無いまま伸び続けていた)。効果を A/B で確かめる手段(同時に2本のブリッジを長時間立てて
増分を比べる)がこのリポジトリの検証にはまだ無いため、確かめずに設定へは足していない。
掃除ができるのは**孤児**だけで(通常は `sweepOrphanResultBundles` がここへ来る前に消している)、
guarded だけで上限を超えたときは他のカテゴリと同じく**事実を言う**(何が容量を占めているか・
立てっぱなしのブリッジを落とせば消せること)。実機ブリッジや MCP セッションのように立てっぱなしに
する使い方では 1 台あたり約 6 GB/日で伸び続ける。**VSCode 拡張が開いていれば、同じ条件で使われていない
ブリッジを起動し直して束を孤児にし、この掃除に消させる**(DS-12.2「ブリッジ診断ログ(xcresult)の
起動し直し」)。拡張を開いていない(CLI・MCP だけ)ときは今までどおり事実を言うだけ。

**掃除が見る場所は2つ**(`RetentionSweeper.Roots`)。録画・レポート・`install.sh` のログは
**シナリオのパッケージ**(受け手の WORK_DIR)、ブリッジのログと台帳は**ツールのクローン**にある。
受け手の外部構成(既定)では別の場所なので、背景の掃除には親が決めた2つを `FT_PACKAGE_ROOT` /
`FT_TOOL_ROOT` で渡す(子に解決し直させると取り違え、受け手の録画・レポートを1度も掃除しなかった)。
**保守者のクローン構成では2つが一致するので、この取り違えは手元の実データでは出ない**。

---

## `--since` の文法

`fleetest results *`(`log`・`frames` を除く)/ `fleetest api results` の `--since` と MCP `ft_results` の `since` が共有する唯一の実装は `Sources/FTCore/TimeBoundParse.swift`。
受理するのは3形だけ:

| 形 | 例 | 意味 |
|---|---|---|
| `<数>[smhd]` | `90s` / `30m` / `2h` / `30d` | 相対期間(小数可・0以下は拒否)。now から遡る |
| `YYYY-MM-DD` | `2026-09-01` | UTC 0時(表の時刻はローカルなので、日本時間では 09:00 に当たる。ローカルの 0 時に揃えるなら `@<epoch>` を使う) |
| `@<epoch>` | `@1757280000` | unix epoch 秒(**`@` 接頭辞が必須**。小数可)。GNU `date -d @<epoch>` と同じ慣用 |

**裸の数値は拒否する** —— epoch として読むと `30d` の打ち間違いの `30` が epoch 30(≈1970年 =
実質全期間)として黙って通ってしまうため。どれにも一致しなければエラー(呼び出し側は
`TimeBoundParse.rejection(option:raw:)` の文言を返す)。時刻境界を取るオプションを新設するときは
必ずこの1箇所を通す。**範囲は 0001-01-01〜9999-12-31(UTC)**: 結果の月ディレクトリ名は年を `%04d` で辞書順に比べるので、紀元前や5桁の年は窓が黙って空になる(範囲外は不正として断る)。

## 落ちた run の仕分け(このページの主目的)

**ツールは「環境要因の失敗」を判定しない**。アプリが重いのかマシンが混んでいるのかは
区別できず、推測を混ぜると誤った緑・誤った赤を作る。出すのは**事実**だけ:

| 知りたいこと | 見る欄 |
|---|---|
| どのフェーズで落ちたか | `failedSteps[].section` = `condition` / `action` / `expectation` / `beforeAll` / `setUpDevice` / `beforeEach` / `afterEach` / `afterAll` / `tearDownDevice` |
| 何のコマンドで落ちたか | `failedSteps[].command`(`tap` / `exist` …) |
| どの経路で落ちたか | `failedSteps[].failureKind`(下表) |
| そのステップに何が起きていたか | `failedSteps[].notes`(`interruption-dismissed` 等) |
| ステップに到達すらしなかったか | `failedSteps` が空 + `errorLogs` / `skipKind` |
| デバイスが飛んだ run か | `run.json` の `workerAnomalies`(構造化)/ `degradedWorkers`・`freezeRetries`(表示用) |

```bash
# 割り込みを閉じたステップで落ちた = 操作が吸われた可能性がある
jq -r 'select(.passed==false) | .failedSteps[]
       | select((.notes // []) | index("interruption-dismissed"))
       | "\(.section)\t\(.command)\t\(.description)"' \
  results/runs/2026-08/*/scenarios/*.json

# 落ちたシナリオを「フェーズ × 素性」で数える
jq -r 'select(.passed==false) | .failedSteps[0]
       | "\(.section // "-")\t\(.failureKind // "-")\t\(.command // "-")\t\(.description)"' \
  results/runs/2026-08/*/scenarios/*.json | sort | uniq -c

# ワーカーが飛んだ run を除外する
jq -r 'select(.workerAnomalies == null) | .runID' results/runs/2026-08/*/run.json
```

### failureKind(`StepFailureKind`)

| 値 | 意味 |
|---|---|
| `selector-syntax` | 実行前の構文検証で落とした。**デバイスには1度も触っていない** |
| `argument-rejected` | 要求の値だけで撃つ前に断った: ホストの引数の検査(秒数が負・無限・`linkText` が空・hinge の角度が範囲外など)か、ブリッジの `reason: invalid-argument`(in-app の座標の tap が画面の外・Return の無いキーボードの欄への /pressEnter)・`return-key-inserts-line`(XCUITest ブリッジの無い構成で、焦点の Flutter の欄のリターンキーが既定の /pressEnter)。**何も撃っていない**(hideKeyboard は背景のタップを撃った後なので種別を付けない)。run はレーンの連続失敗に数えない |
| `not-found` | ロケータが解決できなかった(スクロール探索を含めて木に居ない) |
| `assertion` | 要素は掴めたが期待した値・状態と違った |
| `driver-unreachable` | ブリッジへ到達できなかった(接続拒否・応答なし) |
| `app-not-running` | iOS で、対象アプリのプロセスが居なかった(このシナリオは止めていない。クラッシュ報告が見つかったか、プロセスの照会で確かめた)ので、アプリの中の in-app ブリッジが答えなかったか、XCUITest ランナーかホストが撃つ前に断った(ランナーは応答の `reason` = `app-not-running`)。run はブリッジ不達として振り直さず、赤のまま残す |
| `app-stopped-by-session` | このセッション自身が止めたアプリ(terminateApp 後に launch していない)へ操作して接続できなかった。run はブリッジ不達として再キューしない |
| `driver-error` | ドライバは応答したがエラーを返した(HTTP エラー応答)。Android の `adb shell input keyevent` が返らずに打ち切られ、アプリが前面にあると確かめた回もこれ(キーが届いたかは分からない) |
| `stale-ref` | ブリッジが撃つ前に断った(掴んだ要素が撃つ直前の木で動いた・消えた)。**届いていない**。撃ち直しの予算が尽きた回だけ失敗になる |
| `timeout` | ステップが制限時間内に返らなかった |
| `app-not-installed` | 対象アプリがデバイスに入っていなかった(起動前の検査で確定) |
| `app-in-background` | iOS の inapp-boost モードで、アプリが前面に無かった(XCUITest の前面の照会で確かめた)。`home()`・`appSwitcher()`・`tapAppIcon()`・`openURL()` の後は撃つ前に聞いて断る。それ以外は、in-app ブリッジが答えず、アプリのプロセスは生きていて前面に無いと確かめた回(iOS に一時停止された)か、XCUITest ブリッジへの要求が時間切れになり、同じ2つを確かめた回(`back()`)。run はブリッジ不達として再キューせず、ブリッジの生存プローブもしない |
| `system-ui-covered` | **OS のシステム UI(権限アラート等)がアプリを覆っていた**。XCUITest ランナーの `GET /systemalert` の申告で、**`iosAlertHandler` の登録が残っている間だけ**出る。もう1つの出どころは、`appSwitcher()` の後でアプリスイッチャーが前面のままのステップ(XCUITest の覆いの照会で `SBSwitcherWindow` を見たときだけ。撃たずに断る) |
| `display-not-applied` | **端末の表示条件(外観・文字サイズ)を設定したのに、in-app のアプリが受け取っていなかった**(`/status` の申告と期待の不一致が 5 秒続いた)。iOS の inapp-boost モードだけ。設定値の読み返しは合っている。Simulator は次のシナリオの前に SpringBoard を起こし直す(実行ログの 🧹 の行)・実機は回復しない |
| (欄が無い) | **言えない** —— 推測で埋めない |

**描画崩壊の検査**(iOS Simulator のみ)の失敗は、`description` が `screen rendering check (before launchApp | at the end of the scenario …)` の
失敗ステップで、**`failureKind` も `command` も無い**(経路も DSL コマンドも言えない)。`detail` に事実(アプリの領域が一色 / N 個の文字要素のどれも描かれていない・
1 秒あけた2枚のスクリーンショット・最後に描画を確認してから画面を見ずに通った検証 N 件の名前)だけが入る。設計は docs/design/dsl-execution.md「描画崩壊の検査」。

`not-found` は「画面が違う」と「セレクタが古い」を区別しない(どちらもこの経路)。
そこの判断は読み手が持つ情報(直前のステップ・注記・host-metrics)と合わせて行う。

---

## フレークの推移を見る(run 横断)

上の節は**落ちた run 1つ**の仕分け。**複数の run を並べて「フレークは良くなったか」を言うときは、
先に分母を揃える**。揃えないと結論が逆に出る —— このリポジトリ自身の 2026-07〜08 の記録で、
素の失敗率は 1.13% → 2.06% → 2.14%(**悪化**)、下の4つを揃えると 0.89% → 1.11% → 0.80%
(**改善**)になった。

| 揃えるもの | なぜ | どうする |
|---|---|---|
| **run の本数** | デバッグ用の小さな run は**コードが半分直った状態**で回すので失敗率が桁違い(実測: 1〜2本の run は 18〜27%、30本+ の run は 0.5〜1.1%)。期間ごとに小さな run の比率が変わると、それだけで推移が動く | 30本+ の run だけを見る(下のレシピ) |
| **シナリオの集合** | 追加・削除が多い(2026-07〜08 の E2E は `(project, platform, scenarioID)` 601 通りのうち、3期間すべてに登場するのは 80)。**新しい witness は開発中なので落ちて当たり前** | 比べる全期間に登場するものだけに絞る(名前で外す判断は docs/verification/judgment.md「フレークの集計は「調査由来の失敗」を除いてから読む」) |
| **標本数** | 1% のフレークは 40 回の実行では半分の確率で1度も現れない。**「フレークを示したシナリオ数」は実行回数が減るだけで下がる** | 期間ごとの最小回数へ間引いて再標本化する |
| **デバイス構成** | `worker` の顔ぶれは黙って変わる。**小画面・旧 API のデバイスが1台入っただけで「Android が悪化した」に見える**(実例: `tap` が画面外のデバイスでだけ落ちた) | `worker` 別に割り、片方の期間にしか居ないデバイスは落とす |

**`results slow` / `results insights`(と `api results` の `slow`/`insights` キー)は「シナリオの集合」の
単位を自分で守る**: 集計は scenarioID だけでなく **(scenarioID, platform)** で束ねる。
E2E-CMP のように同じ scenarioID を iOS/Android の両方で回すプロジェクトで、scenarioID だけで
前後半・連続失敗・偏りを見ると2つの platform の記録が混ざる(実測: iOS を xcuitest モードで
1回回しただけで、Android の記録と混ざった `duration regressed` が10本以上出た)。
`SlowTestRow`/`InsightRow` はどちらも `platform` 欄を持ち、メッセージにも `[platform]` が付く。
**機械をまたぐ集計も機械ごとに分ける**: `deviceBias` と `devices` は (host, worker)・`durationRegression` は機械ごとに前半/後半を比べる
(速さの違う機械の記録を混ぜると、機械の入れ替わりが「悪化」に見える)。`InsightRow` の `host` はこの2種の行だけに付く記録の鍵の
マシン(生の host。拡張は登録名へ読み替えて、デバイスの健全性の行へのリンクに添える)。

```bash
# 30本+ の run(= フルスイート相当)のシナリオ実行だけを取り出す
find results/runs/2026-0[78] -mindepth 1 -maxdepth 1 -type d \
  -exec sh -c '[ "$(ls "$1"/scenarios 2>/dev/null | wc -l)" -ge 30 ] && ls "$1"/scenarios/*.json' _ {} \; \
  > /tmp/suite.txt

# シナリオ × 合否(分母と分子が同時に出る)
tr '\n' '\0' < /tmp/suite.txt | xargs -0 \
  jq -r '"\(.platform)\t\(.scenarioID)\t\(.passed)"' | sort | uniq -c

# 失敗をデバイス別に割る(デバイスに固有か、シナリオに固有かの判別)
tr '\n' '\0' < /tmp/suite.txt | xargs -0 \
  jq -r 'select(.passed==false) | "\(.worker // "-")\t\(.scenarioID)"' | sort | uniq -c | sort -rn
```

**長い期間を跨ぐときは欄の欠落を先に確かめる**。後発追加の欄(Optional のもの)は古い run には
無い —— このリポジトリ自身の記録では `failureKind` と `workerAnomalies` はどちらも
**2026-08-20 が初出**で、それ以前の失敗 1,205 件は経路が空。**「`not-found` が減った」と
読める推移は、欄が無かっただけのことがある。**

---

## events/\*.ndjson(実行ログ)

シナリオ 1 回分の**生の到着記録**(子プロセスの stdout の NDJSON・stderr・ホストが合成したイベント)。
書き手は `FTCore.ScenarioEventLog`(配線は `ScenarioHost.run`。`recording` がある run / api run /
機械分担の経路だけが書く = MCP・dry-run は書かない)。人が読む口は `fleetest results log <runID>`
(整形は `FTCore.EventLogFormat`、`--raw` で原文)。

- **1行 = 1 JSON**: `{"t":"2026-09-28T00:14:03.123Z","stream":"stdout","event":{…}}`。
  `t` は**ホストが行を受け取った時刻**(UTC・ミリ秒)。`stream` は `stdout` / `stderr` / `host`
  (`host` = 起動前の中止・タイムアウトでホストが合成したもの)。stdout の行が JSON オブジェクトなら
  **原文のまま** `event` に入れる(`ScenarioEvent` に再エンコードしない = 未知の欄も残る)。
  それ以外(stderr・JSON でない行)は `event` の代わりに `"text":"…"`
- **確定の手順**: 書いている間は `events/.inflight-<UUID>.ndjson`。記録(`scenarios/*.json`)を
  書いた直後に、stderr を読み終えてから `<fileBase>.ndjson` へ rename する。**kill されると
  `.inflight-*` のまま残る** —— 中途の証跡なので消さない(どのシナリオかは中の `event.scenario` で分かる)
- **対応**: `events/<fileBase>.ndjson` ⇔ `scenarios/<fileBase>.json`(`RunRecorder.record` の戻り値を共有)
- **バリアントのある run のファイル名**: `<fileBase>` は `<ID>@<variant>`(バリアントの無い run は `<ID>` のまま)。`ScenarioEvent` にも省略可の `variant` が付く(NDJSON は `scenario` と対)
- **振り直しの退避**: `RunRecorder.discardLast` は取り消す記録を削除せず `superseded/<fileBase>.<k>.json` と
  `events/superseded/<fileBase>.<k>.ndjson` へ**同じ k** で移す(`RunResultsStore.supersedeScenario`)。
  k は 1 からの空き番号(discardLast は連番を巻き戻すので同じ fileBase が再利用される)。
  集計・LPT・JUnit は `scenarios/` だけを読むので、退避した記録は数に入らない
- **量**(2026-09-28 実測・全緑): 1 シナリオ中央値 7〜15 KB / 最大 87 KB、1 run 約 0.6 MB。
  保持カテゴリ `eventLogs` が古い run から `events/` ごと消す
- **api の NDJSON 契約とは別物**: api run が stdout に流すイベントには時刻・通し番号の欄が無い。
  時系列を追うのはこのファイルの `t` で行う

## run.json(`RunMetaRecord`)

| フィールド | 型 | 意味 |
|---|---|---|
| schemaVersion | Int | レコードのスキーマ版(これより新しい版は読み手がスキップする) |
| runID | String | この run の ID |
| project | String | プロジェクト名 |
| profile | String? | 実行プロファイル名 |
| host | String | **実行マシンのホスト名**(`FT_MACHINE` > hostname を sanitize したもの)。**LPT の同一マシン判定はこれ**。**マシン名(設定タブで付けたローカルエイリアス)は記録しない** —— エイリアスは頻繁に変わりうるので記録の鍵にしない(DR-76。用語は RR-0) |
| toolchain | String? | **この run を実行した機械のツールチェーン指紋**(`xcodebuild -version` + iOS Simulator SDK のビルド。`FTCore.ToolchainFingerprint.current()`)。Xcode の無い機械(Android 専用のランナー等)では欠落。リモート実行でツールチェーンの混在(ベータ seed 違いは advisory で止めない。RR-7)を許すぶん、**その赤がどの機械の Xcode で出たかを run 横断で追うための事実** |
| trigger | String | `"api"`(拡張)/ `"cli"` |
| pid | Int? | run を書いたプロセスの pid(`fleetest run` / `api run` 自身)。**同じ `host` でだけ意味を持つ**。insights の `unfinishedRuns` は、finishedAt の無い run のうち **同じ機械で pid がまだ生きているものを「実行中」として数えない**(2026-09-14 より前の記録には無く、その run は従来どおり未完了として数える) |
| startedAt / finishedAt | String / String? | ISO8601。**finishedAt が無い = 未完了**(クラッシュ検出。`interrupted`/`abortReason` が付いた run は finishedAt を持つので、この判定には掛からない) |
| total / passed / failed | Int? | 実行完了まで nil |
| workerAnomalies | [WorkerAnomalyRecord]? | ワーカー異常の構造化記録(下記)。**機械的な除外はここを見る** |
| degradedWorkers | [String]? | 劣化・離脱したワーカー(「label: 理由」)。表示用 |
| freezeRetries | [String]? | 結果取り消し+振り直しの監査記録。表示用。**Android のドライバ不達(ブリッジ断)もここに載る**(2026-09-16 より。ワーカーは離脱させない) |
| blankRepairs / blankExclusions | [String]? | run 前の blank/凍結判定で修復した / 除外したワーカー(Android の修復と iOS のシミュレータ再起動の両方。`BlankWorkerTriage.Result.repaired`) |
| measurementInvalid | Bool? | `--performance` の run でレーン数が変わり所要時間が計測に使えない |
| measurementInvalidReasons | [String]? | 同上の理由(英語) |
| performanceMode | Bool? | `--performance` の run だけ true(false は書かない)。有効な計測 run = これが true かつ measurementInvalid が無い run。2026-09-01 より前の記録には無い |
| issuer | String? | ディスパッチ発行者の自己申告(認証ではない) |
| fmDead | [String]? | **run を閉じた時点**でこの機械の FM が死んでいた経路(`"text"` / `"vision"`。`FTCore.FMLiveness`)。生きていた・不明なら欄ごと省略 —— **欄が無いことを「生きていた」と読まない**。**run 全体の状態ではない**(途中で死んで戻った run はここに出ない。そちらは `scenarios/*.json` の `fm.failures` / `fm.firstError`)。**緑の run を仕分けるための欄** —— FM が死んだ run の緑は テキストの可視性検証(内部名 occlusion-guard)・screenLooksLike が素通りしただけかもしれない(自己修復は FM を呼ばないため対象外)。2026-09-03 より前の記録には無い。**台帳(FMLiveness)の観測が古い/無い経路は、`FMBreaker.isOpen`(サーキットブレーカが開いている = 直前に連続失敗した既知の事実)が真なら dead として補う**(観測済みの経路は上書きしない。ブレーカは呼ばずに死と言える唯一の根拠 —— run 全体がブレーカ開の間に終わり、台帳が一度も更新されないまま run が閉じるケースを拾う。2026-09-09 より前の記録は台帳の観測だけで、この補いを持たない) |
| fmDeadReason | String? | `fmDead` の理由(`text: … / vision: …`)。**ブレーカ由来の補いは `"circuit breaker open"` になる**(実呼び出しの失敗理由が無いため)。`fmDead` が無ければ省略 |
| guarded | Int? | **occlusion-guard(誤った緑の検査)が run 全体で `occlusionFlip` の `visibilityGuardActive` 判定を通ったステップ数**(run 横断合計)。**分母は occlusionFlip に実際に入った回数であって、`visibilityGuardActive` が true になった回数(検査対象の候補数)ではない** —— tap 等のアクションは `occlusionFlip` を通らないのでこの欄には数えない(`select` は可視性検証に入るので数える)。足切り(型・ラベル・インク)で FM を呼ばずに素通りした回も、`occlusionFlip` の入口ガードは通っているのでここに数える。1度もガードに入らなかった run では省略(0 は書かない) |
| guardSkipped | Int? | `guarded` のうち、FM が判定を返せず(死活・ブレーカ・呼び出しの枠の待ち・常駐プロセスに届かない・安全判定による拒否)素通りした回(`visibility-guard-skipped`)。**`guarded` が1件以上ある run では、0件でも必ず書く**(欄が無い=観測なし、0=観測したが起きなかった、を混ぜない)。`guarded` が省略された run では同じく省略 |
| guardStaleFrame | Int? | `guarded` のうち、絵が古いまま撮り直しても stale で素通りした回(`stale-screenshot`。古いと判定した絵とバイト同一のままなら、次のステップでも古いと扱う。exists・テキスト比較は古い間は待って撮り直し、締め切りまで古いままだった回だけ素通りする。findImage / findImages / existImage で古い絵を待って撮り直した回にも立つ)。`guardSkipped` と同じ 0/nil の規律 |
| runGroup | String? | **同じ実行から分かれた run を束ねる鍵**。デバイスが複数の機械にまたがるプロファイルは機械ごとに別 run(別 runID・別 machine・リモートは向こうの時計)になるので、`profile` と開始時刻では同じ実行かどうか決められない。ファンアウトの親が1回だけ発行し、手元の子にもリモートの子にも同じ値が入る。形は runID と同じで、拡張のテストセッションの一覧は**runID の日時が鍵の1時間前より古い run を束に入れない**(時計がそれより遅れた機械の run は単独のセッションとして並ぶ)。**単機の run と 2026-08-26 より前の記録では欠落**(束ねる相手が居ない) |
| effectiveSettings | EffectiveSettingsRecord? | **その run で実際に効いていた判定系の設定**(プロファイルの値そのものではなく、`--set heal=…`/`--set fmTextVisibilityCheck=…` 等の CLI 上書きを反映した後の実効値)。下記の4フィールドを常に持つ。**欄が無い = この版より前の記録**であって、FM が無効だった意味ではない(fmDead 等と同じく「無い」と「false」を混ぜない) |
| setOverrides | [String: String]? | **この run に効いた `--set <key>=<value>` の上書き**(キーは実行プロファイル JSON のキーそのもの、値は型を問わず文字列化したもの。例 `{"scenarioTimeout": "3", "iosMode": "xcuitest"}`)。上書きが無い run では省略(空辞書ではなく無し)。**打ち切り run(`--set scenarioTimeout=…` で短くした run 等)を insights/flaky の集計から機械的に外すための欄** —— この欄が無い記録では、`--set` で打ち切った run と通常の失敗が見分けられない(この版より前の記録は全て欄が無い) |
| interrupted | Bool? | **この run が SIGINT/SIGTERM/SIGHUP(拡張の「テストを中断」・端末の Ctrl-C・`kill <pid>`・ssh の切断等)を受けたか**。**供給段(デバイス・ブリッジの用意)の最中の中断も含む**(受け付けは記録の開始直後から)。true の run は途中で打ち切られており、残っていたシナリオは `"the run was interrupted (SIGINT/SIGTERM) before this scenario started"` という理由で failed に数えられる。false は書かない(既存レコードと同じ形)。**始まらなかったシナリオは `skipKind: "interrupted"` で記録され、`results insights`・flaky の判定と成功率(`results summary` / `devices`)からは外れる**(中断のたびに回帰の疑いを並べない・止めただけの run で成功率を下げない)。`results list` は件数の後に ` (interrupted)` を付ける(`abortReason` のある run は ` (aborted)`)。2026-09-11 より前の記録には無い(それより前は中断で finishedAt 自体が欠落していた) |
| abortReason | String? | **ツールが異常として run を止めたときの理由**(英語、人間可読)。3つの形がある —— ①**供給段(ワーカー構築・レーン検査・Android の全台が実行前のチェックで除外された等)の例外で、run 全体が始まる前に終わった**: `total` 分すべて未実行(`passed:0`)/ ②**遅延参加の OS(iOS)が1台も合流せず、run を途中で止めた**: 走り始めていたシナリオは最後まで走らせて記録し、残りは同じ理由の未実行(`noWorker`)として記録する(`passed` は 0 とは限らない)/ ③**`beforeRun()` が失敗した**: `"beforeRun() failed: <理由>"`(マシンをまたぐ run の子も同じ理由を持つ)。`total` は 0・`--failed` の対象には記録しない・終了コード 1・`results list` は ` (aborted)` を付ける。正常終了・`interrupted` の run では省略(②は利用者の中断ではないので `interrupted` を立てない)。**この欄が無いと理由はログにしか残らず、`results insights` の「クラッシュか強制終了」に紛れる**。2026-09-11 より前の記録には無い |
| responseMeasurement | ResponseMeasurementRunInfo? | **レスポンス計測モード(プロファイルの `responseMeasurement: true`)の run だけ**書く。無い = 計測モードの run ではない(旧い記録も同じ意味)。前回比は同じデバイス・同じ `host` の run どうしだけを比べるので、デバイスを論理名ではなく端末で識別する。欄: `deviceName`(プロファイル上の論理名)・`serial`(Android の adb serial。省略あり)・`udid`(iOS の UDID。省略あり。前回比の「同じ端末」は `serial ?? udid ?? deviceName`)・`model` / `osVersion`(プロファイルに書かれていれば。端末から読み直さない。省略あり)・`repeatCount`(各シナリオを続けて回した回数 = `responseRepeat`)。繰り返しの結果ファイルは `<id>`、`<id>~2`、… で、`total` / `passed` / `failed` は繰り返しを含む本数 |
| servicesWarnings | [String]? | **サービス(`scripts/compose.yaml`)の起動時に出た警告**(Android 実機への `adb reverse` が張れなかった 等。英語の文言そのまま。UDP の経路が届かないのは警告でなく起動の失敗 = `abortReason`)。**合否は変えない**(警告だけ)。警告が無い run と、この版より前の記録では省略 |
| workerModes | [WorkerModeRecord]? | **iOS のデバイスごとの実効モード**(参加した順)。欄: `worker`(`scenarios/*.json` の `worker` と同じ規則 = join できる)・`requested`(実行プロファイルが頼んだモード `inapp-boost` / `xcuitest`)・`effective`(実際に使ったモード)・`reason`(**requested と effective が違うときだけ**。供給が縮退を決めた一次情報の文言。例: 実機の in-app が注入できず XCUITest で走った `in-app injection is not available (the app's signing certificate (…) is not in this machine's keychain)`)。記録は参加したデバイスだけ(供給に失敗して参加しなかったデバイスは載らない)。Android だけの run・iOS が1台も参加しなかった run・この版より前の記録では省略 |
| variants | [String]? | **プロファイルが宣言したバリアントの名前**(宣言の順。`variants` の無い run は欄ごと省く = DR-75)。`--failed` の ID の記録(`<profile>/<ID>`)を、この宣言のバリアントの単位の記録から集約する母集団 |
| summaryPath | String? | **この run の要約 Markdown**(`FTCore.RunSummaryReport`。失敗の表を先頭に、スキップ・取り消し・成功の一覧とレポートへのリンクを並べる)のパス。`scenarios/*.json` の `reportPath` と同じ形(パッケージルート相対。外なら絶対)。置き場は各シナリオのレポートのフォルダが1つに揃っていればそこ、無い・割れていればプロジェクトの `reports/`。名前は `run-<yyyyMMdd>-<HHmmss>-<runID 末尾8桁>.md`(日時は run 開始のローカル時刻)。**書けなかった(または要約を持たない古い)run は欄ごと省く** —— 要約を書き終えてから run.json を書くので、欄がある = ファイルを書き終えている |
| slowWorkers | [String]? | **デバイスそのものが遅いことの観測**(`FTCore.SlowWorkerDetector`。`worker: median snapshot <N>ms over <M> samples (other lanes <K>ms)` の1行×デバイス)。ワーカーごとの in-app snapshot 所要(`scenarios/*.json` の `timeline[].snapshotMs`)の中央値が、標本8件以上かつ**同じ run の他ワーカー全体の中央値の10倍以上・かつ絶対値1,000ms以上**のときだけ載る(相対だけだとホスト負荷で全台が遅い run を1台のせいにし、絶対だけだと元から遅い環境で毎回鳴るため、両方を要求する)。**警告のみで除外・自動修復はしない** —— 既存の劣化検知(XCUITestランナーの遅いa11y照会での起動し直し・凍結トリアージ)は原理的にこの帯(ステップtimeout未満の遅さ)を見ないので、これが唯一の痕跡になる。**他ワーカーが1台も無い(単機の)runでは常に省略**(相対比較ができない)。CLI/`api run` はこの配列が1件でもあれば末尾に `⚠️ slow lane: …` を追加で出す(既存の劣化警告とは別行)。**2つ目の形(間欠的に詰まるデバイス)も同じ欄に載る**(2026-09-16): 中央値は正常でも `worker: <N> of <M> snapshots took 2000ms+ (p90 <P>ms, other lanes <K> of <L>)` の1行。標本8件以上・2秒超が5本以上かつ20%以上・他レーン全体の2秒超の割合がこのレーンの1/10以下、の全部を満たすときだけ(実測: 劣化デバイスは26〜43%・健全なレーンは最大9%(22標本中2本))。中央値判定が立ったデバイスには出さない(1台1件) |

### effectiveSettings(`EffectiveSettingsRecord`)

**4つのフィールドは常に明示的に書く**(true/false のどちらも省略しない)。FM の設定の入れ物ではない —— FM を使うのは `fmTextVisibilityCheck` と `screenLooksLike` だけで、`heal` は指紋照合(DR-7)・`ocrTextVisibilityCheck` は Vision。2026-11-17 に `fmSettings` から改名した(既存の記録は移行済み。MN-54)。

| フィールド | 型 | 意味 |
|---|---|---|
| heal | Bool | ロケータ自己修復(指紋照合)の実効値。FM は使わない(他のトグルとは独立) |
| fmTextVisibilityCheck | Bool | テキストの可視性検証の FM の段の実効値 |
| screenLooksLike | Bool | `screenLooksLike` の実効値 |
| ocrTextVisibilityCheck | Bool | テキストの可視性検証の OCR の段の実効値(プロファイル + `--set` を反映した値)。2つの段は独立で、どちらかが true なら視覚検証は走る |

FM を呼ぶ構成だったかは `fmTextVisibilityCheck || screenLooksLike` で判定する(両方 false の run では FM を一切呼ばない)。

### host-metrics.ndjson の容量・FM/Vision 欄

1行 = 1サンプル(既定 1Hz)。**回数と死活は別の軸**で、混ぜて読まないこと。

| フィールド | 型 | 意味 |
|---|---|---|
| cpuCores | Int | その機械の論理コア数(`ProcessInfo.processorCount`)。**必須欄**(拡張は欠けた行を捨てる)。モニターの `CPU n` |
| gpuCores | Int? | その機械の GPU コア数(IOAccelerator の `gpu-core-count`。プロセスで1回だけ読む)。**null = 読めない機械**(キーは省略しない)。モニターの `GPU n` |
| fmCalls / fmFailures / fmTotalMs | Int? | そのサンプリング間隔で完了した FM 呼び出し(この機械の全プロセス合計。供給元は `FMUsageLedger`)。**null = 控えを読めなかった(不明)/ 0 = 呼び出しが無かった**。混ぜない |
| visionCalls / visionFailures / visionTotalMs | Int? | そのサンプリング間隔で完了した Vision / Core ML(FM 以外)の呼び出し(この機械の全プロセス合計。供給元は `VisionUsageLedger`。モニターの Vision)。数えるのは4種: **OCR の `recognize` 1回**(occlusion-guard Tier-2 の `RegionText`。拡大は読めるまで最大3段・それでも誤読なら余白を外してもう1回読むので、1回のガードで最大4件になりうる)/ **画像分類器の推論1回**(`VisionClassifier`。checkIsON/OFF・imageIs と、学習直後の見本の点検で見本1枚につき1回)/ **学習1回** / **画像特徴量の生成1回**(`FindImage`。findImage / findImages が候補1件ごとに1回・テンプレートはプロセス内で初回だけ)。OCR の暖機は数えない。**null = 控えを読めなかった(不明)/ 0 = 呼び出しが無かった**。混ぜない |
| fmTextState / fmVisionState | String? | `"alive"` / `"dead"` / **null = 不明**(観測が無い・`FMLiveness.freshSeconds` より古い)。**呼び出しが0件でも埋まる**のが回数欄との決定的な違い —— 誰も FM を使っていない間、回数だけでは「使われていない」と「死んでいる」が同じ絵になる |
| fmDeadReason | String? | 死んでいる経路と理由(`text: … / vision: …`)。**1Hz で流れる行なので 200 文字で切る**(全文は `fleetest doctor --fm-only` と `scenarios/*.json` の `fm.firstError`) |
| fmDeadSources | [String] | 死んでいる経路の観測の出どころ(`FMLiveness.Source`: `call` / `probe` / `breaker` / `availability`。重複なし・死が無ければ空。**必須欄**)。`availability` だけなら Apple Intelligence が off・非対応機・モデル未取得で、再起動では戻らない(拡張の再起動の案内はこのときは出さない = DR-329) |
| fmCheckedAt | Double? | 上の死活を観測した epoch 秒(新しいほうの経路)。**いつの観測かを必ず見る** —— 最大 120 秒古くなりうる |
| ocrCompiling | Int | その時点で OCR モデルをコンパイル中のプロセス数(`OCRModelCompileLedger.activeCount()`。**必須欄**)。0 = コンパイル中ではない。初回の OCR はコンパイルが終わるまで FM へ倒れる(`ocr-shortcut-not-ready`)ので、FM 死活とは別に見る |

死活の供給元は2つ: **①実仕事の FM 呼び出しの成否**(連続 `FMBreaker.threshold` 回の失敗で死。
経路ごとに数える)と **②死活プローブ**(`api host-metrics --fm-probe`。拡張のモニターだけが渡す。
**台帳が古く、かつ誰も FM を使っていないときだけ**1回撃つ)。プローブは `FMUsageLedger` に
書かないので、回数欄は「実仕事」だけを表し続ける。**Vision に死活・プローブは無い**(回数欄だけ)。

### WorkerAnomalyRecord

| フィールド | 型 | 意味 |
|---|---|---|
| kind | String | `degraded`(劣化・離脱)/ `requeued`(振り直し。その回の `scenarios/*.json` は消えずに `superseded/` へ退避される(集計からは外れる。events/ も `events/superseded/` へ同じ連番で退避)。**Android のドライバ不達(ブリッジ断)も 2026-09-16 よりここに入る**)/ `retryLimit`(上限到達。**最後の失敗記録はそのまま残る** —— `failedSteps` / `errorLogs` / `timeline` を持つ実物で、合成の skipped 記録には置き換えない)/ `renderingHeld`(白紙・文字消えを報告したが、同じプラットフォームに他のレーンが居ない・同じシナリオが別のレーンでも同じ状態を報告した、のどちらかでレーンを切り離さず結果を残した。cause `rendering`。reason に事実だけ)/ `rebootAdvised`(デバイスの再起動で戻らなかった、または今回のマシンの起動以降すでに再起動した台で同じ状態をまた見つけた = 再起動を繰り返さず、マシンの再起動を案内した。cause `rendering`。**マシンの再起動はツールが撃たない**)/ `circuitHeld`(連続失敗が閾値に達したが、その間に他のレーンが1本も通っていないので離脱させなかった。streak ごとに1件)/ `preRunExcluded`(run **前**の点検で除外した。2026-09-27 より。点検は blank 判定と、Android Emulator のホストへの経路(2026-10-19 より)。**理由は `reason` に台ごと**)/ `preRunRepaired`(run **前**の点検で修復して復帰させた。2026-09-27 より)/ `recovered`(run **中**の回復操作を1回実行した。効いたかは判定しない。2026-09-27 より) |
| worker | String? | `"<platform>:<デバイス論理名>"`。**`scenarios/*.json` の `worker` と同じ規則 = join できる** |
| label | String | 表示用の識別子(`degradedWorkers` の1行と同一) |
| scenarioID | String? | `requeued` / `retryLimit` / `circuitHeld` / `renderingHeld` の対象。**表示の凍結の回復(`recovered`・cause `frozen`)の記録も持つ** |
| reason | String | 英語・人間可読 |
| cause | String? | **`degraded`/`requeued`/`retryLimit`/`circuitHeld`/`renderingHeld`/`rebootAdvised`(どちらも `rendering`)/`recovered`(描画の回復 = `rendering`・表示の凍結 = `frozen`)/`preRunExcluded`(Android の消えた台・iOS の凍結の回復の途中で一覧から落ちた台 = `deviceGone`)だけ持つ**理由の分類(生成箇所が型から決める。`reason` の文字列を後から解析しない)。値は `frozen`(画面の凍結)/ `deviceGone`(デバイスが消えた。offline/not found)/ `bridgeUnreachable`(ブリッジに届かない)/ `bridgeTakenOver`(ブリッジが別のデバイスのものになった)/ `rendering`(描画の状態 = 白紙・文字消えを報告したレーンの切り離し)/ `consecutiveFailures`(連続失敗)(**前の run から引き継いだ連続失敗を含むことがある**。`reason` に「including N carried over from earlier runs」と出る。台帳は `<repo>/.fleetest/lane-streak-<platform:デバイス論理名>.json`。通ると消え(離脱では消さない)、中断で終わった失敗は持ち越さない)/ `accessibilityFault`(一時的なアクセシビリティ異常)/ `noResponse`(接続できない・status に応答しない)/ `displayNotApplied`(表示条件がアプリへ届かなかった iOS Simulator。`failureKind=display-not-applied` の失敗を捨てて振り直した。レーンは離脱させず、次のシナリオの前に SpringBoard を起こし直す。外観が届かない件 = docs/verification/resolved.md)。**写像できない reason は省略**(2026-09-27 より前の記録には無い) |
| recovery | String? | **`recovered` と描画の状態を直した `preRunRepaired` だけ持つ**回復の種類。値は `runnerRestart`(XCUITest ランナーを同じポートで起動し直した)/ `displayServerRestart`(全面が黒い Simulator の backboardd を起こし直して戻した)/ `workerRevive`(離脱したワーカーの論理デバイスを復帰させた)/ `displaySleepWake`(止まった表示を sleep/wake で戻した。Android Emulator だけ。2026-10-18 より。2026-12-23 より、消灯と点灯が端末の申告で届いたと確かめた回だけ。確かめられずに絵が戻った回は、描画の状態の回復では `recovered` / `preRunRepaired` を `recovery` なしで置き、表示の凍結の回復では `recovered` を置かない。それより前の記録は届いていない回を含みうる)/ `deviceRestart`(止まった表示のデバイスを再起動した = Emulator はゲストの再起動か停止→起動・Simulator は shutdown→boot。2026-10-18 より)。`rendering` の `recovered`/`requeued` は、白紙・文字消えを報告したレーンを離脱させて回復を1回撃った記録(下記「描画の状態の手当て」)。`displayServerRestart` と後の 2 つは**シナリオの境目の表示の確認**(`DisplayFreezeWatch`。同じ絵が 60 秒以上返り、home を押しても変わらなかった)が撃ったもので、同じ事象の `requeued`/`degraded`(cause `frozen`・reason「a frozen display (…)」)と対で出る(下記の注記参照) |

**レーンを外した `degraded` の行と `degradedWorkers` は対になる**(前者が機械可読、後者が人向けの1行)。
**cause が `deviceGone` の `degraded`(描画の回復中・Android の run 前の点検でデバイスが消えた台)は anomaly だけを足し、`degradedWorkers` には載らない**
(`degradedWorkers` へ足すのは `reportWorkerFailed` だけ)。`workerAnomalies` の他の kind(`requeued` / `retryLimit` / `renderingHeld` 等)に対応する `degradedWorkers` の行は無い。

**`preRunExcluded` / `preRunRepaired` は既存の `blankExclusions` / `blankRepairs`(label だけの表示用の2欄)と同じ事実の worker 鍵つき版**(既存の2欄は消さない)。**生成は triage 直後・triage 前のワーカー一覧(label→論理名が引ける)がまだ手元にある場所でだけ行う**(`WorkerAnomalyRecord.preRunTriage`)。`fleetest run --profile` と `api run` は同じ供給の実装(`ProfileSupplyLanes`)を通るので、両 OS の除外が `blankExclusions` と `preRunExcluded` の両方に載る(2026-10-20 より前の `fleetest run --profile` の記録は iOS の除外を `blankExclusions` に載せていない)。

**`recovered`/`recovery` が捉えるのは実装にある回復経路のうち5つ**(`runnerRestart` / `workerRevive` /
`displaySleepWake` / `displayServerRestart` / `deviceRestart`)。
Android の凍結事後判定(`AndroidHealthProbe.observeBlankAndRepair`)が試みる sleep/wake 修復は、
成否が「このシナリオ失敗を凍結起因と判定するか」の bool 1つに畳み込まれてしまい、run.json へ
「修復が効いたか」を別に運ぶ経路が無いため、**`recovered` に含めていない**
(修復を試みたことは workerLog の1行にだけ残る)。iOS の run 前 blank 回復(全面が黒いときの backboardd の起こし直し → simctl shutdown→boot)は
`preRunRepaired` の側で表現する。run **中**にデバイスそのものを再起動するのは**シナリオの境目の表示の確認**
(`DisplayFreezeWatch`)だけで、それが `displayServerRestart`(絵が戻ったと確かめた回だけ)と `deviceRestart`。**撃った事実**であって効いたかは
判定しない(効いたかは次のシナリオの合否と、次の境目の確認が答える)。

### appCrash(`AppCrashRecord`。`scenarios/*.json` のみ)

検出できたときだけ置く(自由文の後解析はしない。検出箇所から型で運ぶ)。

| フィールド | 型 | 意味 |
|---|---|---|
| evidence | String | `crashReport`(iOS Simulator。`SimulatorCrashReport` が直近の `.ips` を見つけた。inapp-boost モードはブリッジの切断の時点、xcuitest モードは失敗時にアプリのプロセスが居ないとき = `SimulatorAppProcess.failureEvidence`。実機は .ips が Mac に無いので記録しない)/ `fatalException`(Android。crash バッファの FATAL EXCEPTION を見つけた)/ `nativeSignal`(Android。crash バッファのネイティブのクラッシュ = `Fatal signal` と debuggerd の `>>> <package> <<<` を見つけた。Flutter・NDK)/ `processGone`(iOS Simulator の inapp-boost モード。このシナリオが対象アプリを起こし、その後止めていない(`terminateApp`・`removeApp`・`clearAppData` を通していない)のに、失敗の時点でプロセスが居なかった。`.ips` は見つからなかった。外から止められたのか OS が報告を書かずに終えたのかは区別しない)。**どの値でもそのシナリオは振り直さず赤のまま残す**(in-app ブリッジはアプリの中に居るので、ブリッジ不達として振り直すと2回目の緑で消える)。Android は**シナリオの開始以降**のクラッシュだけを載せる(前の run・前のシナリオの同じアプリのクラッシュを帰属させない) |
| path | String? | iOS のみ。見つかった `.ips` のパス |
| summary | String? | iOS = クラッシュ理由の1行 / Android = FATAL EXCEPTION ブロックの先頭行か `Fatal signal …` の行 |

2026-09-27 より前の記録には無い。

---

## scenarios/\*.json(`ScenarioRunRecord`)

| フィールド | 型 | 意味 |
|---|---|---|
| schemaVersion / runID / scenarioID | | シナリオ ID = クラス名.メソッド名 |
| variant | String? | **バリアント名**(実行の単位 = `scenarioID` + `variant`)。`variants` の無い run は欄ごと省く(DR-75。省いた記録のファイル名・JUnit・`--failed` の記録は変わらない)。`scenarios/<ID>@<variant>.json`・`events/` の対応・レポート・録画のクリップ名・`recordings/index.json` の `variant` も同じ。JUnit の testcase 名は `S0010[dark]`(`--broadcast` のように同じ単位が複数の端末で回った run は ` (<worker>)` も付く)。`results summary` / `flaky` / `slow` / `insights` / `compare` の行と LPT・残り見積もり・「別のデバイスでも落ちている」の判定の鍵は (scenarioID, variant, platform)(そのバリアントの履歴が無ければバリアント無しの履歴で見積もる)。`fleetest results … --variant <name>` で絞る |
| title | String? | `@Test` のタイトル |
| platform | String | `ios` / `android` |
| worker | String? | `"<platform>:<デバイス論理名>"`(並列実行時)。**`fleetest run --broadcast`(ブロードキャスト)では同じ `scenarioID` が台数ぶん並ぶ**(ファイルは `~N` 連番)ので、デバイスごとの合否はこの欄で引く |
| host / profile | String / String? | host = 実行マシンのホスト名(run.json と同じ) |
| passed | Bool | シナリオ全体の成否 |
| timedOut | Bool? | ホストが子を打ち切ったか。理由は `errorLogs` の ⏱ 行で分かる —— 出力の途切れなら `⏱ The scenario produced no output for <S>s (allowed <A>s = …) and was killed`、全体の上限なら `⏱ The scenario exceeded <N>s (<出所>) and was killed (last output from the scenario <S>s before)`(`<S>` = 打ち切った瞬間の最後の出力からの秒) |
| startedAt / durationMs | String / Int | |
| scenes | [SceneResultRecord] | シーン単位の合否・所要(`scene` / `title` / `passed` / `durationMs`)。**並びは scene を開いた順**(md・timeline と同じ。入れ子の内の scene は外の直後)。**`durationMs` は scene の開始〜終了の壁時計**(procedure / doUntilTrue / repeatWhileCanSelect の締めの行と中のステップを重ねて足さない。入れ子の外の scene は内の scene の時間を含む)。**内の scene が赤なら外の scene も `passed: false`**。**`skipped`(Bool?)= 手順を1つ以上持ち全部 skipped で実行されなかった scene**(打ち切りで本体を飛ばした scene。`passed` は true のままなので成功と区別する印はこの欄)。**true のときだけ書く**(欄が無い = skipped ではない。古い記録・手順が無い scene・実行された scene)。定義は `SceneRecordData.isSkipped` の1箇所 |
| steps | StepCountsRecord | 状態別のステップ数(`total` / `passed` / `failed` / `skipped` / `healed` / `passedViaFallback` / `inconclusive` / `viaHeldValue` / `guarded` / `guardSkipped` / `guardStaleFrame` / `paced` / `pacedMs`。`guarded` から3つは下記) |
| failedSteps | [FailedStepRecord]? | **失敗時のみ**。下記 |
| fixSuggestions | [FixSuggestionRecord]? | セレクタの修正提案(**成否によらず**残る)。1件の欄は `scene` / `file` / `line` / `oldSelector` / `newSelector`(すべて省略可) |
| errorLogs | [String]? | ❌/⚠️/⏱ で始まるログの末尾5件。**失敗時のみ** |
| fm | FMUsageRecord? | FM 呼び出しの実測(成否によらず)。呼び出し・skip・枠の待ちのどれも無ければ省く(全部 skip だった回は `calls: 0` で残る) |
| timeline | [TimelineStepRecord]? | 全ステップ(到着順)。`notes` を含む |
| skipKind | String? | `notApplicable`(対象プラットフォーム外 = 意図された未実行)/ `noWorker`(ワーカー不在等の事故)/ `earlierTestFailed`(`@RunInOrder` のクラスで前のテストが失敗したので後続を実行しなかった = 1度も走っていない。run の失敗数・JUnit の `<failure>`・`--failed` には数えるが、成功率と `results insights`・flaky の履歴からは外す。理由は `failedSteps[0]` に前のテストの名前つきで残る)/ `earlierSetupFailed`(同じクラスの `beforeAll` / `setUpDevice` が失敗したので本体を実行しなかった = 子を起こしていない合成記録。`earlierTestFailed` と同じ扱い: run の失敗数・JUnit の `<failure>`・`--failed` には数えるが、成功率と `results insights`・flaky の履歴からは外す。`--broadcast` では `beforeAll` を走らせていない台の分もこの印になる。`results trend` は `⏭ not run` と出す)/ `interrupted`(run の中断で始まらなかった。run の失敗数には数えるが、`results insights`・flaky の判定と成功率からは外す)。**run の前に合成する platform 対象外(`notApplicable`)も `skipReason` を持ち、run.json の `total` に含まれる**(`passed` には数えない = 下の `skipReason` の恒等式がそのまま成り立つ) |
| skipReason | String? | シナリオ自身が実行中に「この環境では成り立たない」と宣言した理由(今は iOS のホームボタン機での `appSwitcher()`)。`skipKind: notApplicable` と対で、`passed: true`(失敗ではない)・宣言以降の step は skipped。`fleetest run` が走らせる前に合成する記録(platform 対象外。理由は `not applicable: declared platform …, but this run covers …`)もこの欄に同じ理由を持ち、`failedSteps[0].description` にも同じ文が入る。**run のまとめでは緑でも赤でもない skipped**(コンソール `⏭ skipped (not applicable)`・NDJSON は `scenarioFinished.notApplicableReason` と `runFinished.skipped`・拡張はテスト結果を skipped にする)。run.json にキーは足さず、`total` には含めて `passed` には数えない(skipped = total - passed - failed)。成功率・フレークの統計からは外す |
| interrupted | Bool? | **run が中断(SIGINT/SIGTERM)された後に失敗で終わった**(中断は走っているシナリオ子を止めるので、シナリオの性質とは無関係に落ちる)。true のときだけ書く。`skipKind: interrupted` と同じく `results insights` と flaky の判定からは外す。**成功率からは外さない**(印は書いた時点の中断の状態だけで付き、中断の前に確定した本当の失敗も混ざる) |
| mode | String? | **iOS でそのシナリオを走らせたデバイスの実効モード**(`inapp-boost` / `xcuitest`。改名前の記録は `inapp` のまま = 読み替えない)。inapp-boost モードは XCUITest ブリッジに in-app ブリッジを足した構成で、in-app ブリッジで撃てる操作はそちらで速く撃ち、撃てない手順(長押し・スワイプ・ピンチ等)は XCUITest ブリッジで撃つ。回した手順は `note` 欄(`timeline[].note`・`events/*.ndjson` の step の `note`)に `fell back to XCUITest` が入る(**`steps.passedViaFallback` とは別物** = あちらはセレクタの代替候補で解決できた手順の数)。頼んだモードから縮退したかとその理由は run.json の `workerModes`(`worker` で join)。Android・合成レコード(始まらなかったシナリオ)・この版より前の記録は省略(= 不明。`xcuitest` と読まない) |
| humanOperations | [HumanOperationRecord]? | **そのシナリオの実行中(`startedAt` から確定まで)に、人が同じデバイスをライブ操作(`api live serve`)で触った事実**(時刻順)。`run` の実行中にモニターから操作する運用(ヒューマンインザループ)で、介入が原因の赤をアプリの不具合と読まないための印 —— **分類はしない・事実だけ**。要素は `at`(ISO 8601・UTC・ミリ秒つき)/ `label`(英語の短い記述。`tap (120, 340)`・`long press (5, 6) 0.8s`・`drag (1, 2) → (3, 4)`・`home` 等。ライブ操作は座標で撃つので要素名は持たない)/ `ok`(操作がドライバに通ったか。失敗した操作も残す)。**入力した文字列は残さない**(`type` は `type (N characters)` の文字数だけ)。run がそのデバイスを使用中の間の操作だけが台帳(`<リポジトリ>/.fleetest/human-ops/<UDID または serial>.ndjson`・24 時間で間引く)に載る。**1件も無ければ欄ごと省く**(古い記録・人が触らなかったシナリオ)。同じ内容は Markdown レポート(`reports/scenario-*.md`)の末尾の `## Human operations` 節(時刻はローカル時刻・失敗は `✗`)にも足される(**通常終了したシナリオだけ** —— タイムアウト・起動前の失敗では子がレポートを書かないので足せない。結果 JSON の欄はどの終わり方でも付く)。**iOS の `--port` 直指定で UDID が分からない実行は台帳を引かない**(欄は付かない) |
| lockWaitMs | Int? | **このシナリオが run 全体のロック(`withRunLock`)の待ちで止まっていた合計(ミリ秒)**。**0 より大きいときだけ書く**(欄が無い = 待った記録が無い = ロックを使わなかった・待たなかった・測っていない。古い記録も同じ。欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75。**移行は要らない**)。**`durationMs` に含まれる**(壁時計)。数えるのは行列に入って待った呼び出しだけ(すぐ渡された呼び出しの往復は数えない)。待った時間は `scenarioTimeout`・出力の無さの打ち切りからも外れている。**所要の見積り(LPT の並べ替え・動的な割り振り・残り時間・フリート分割)は `durationMs - (lockWaitMs ?? 0)` の中央値を使う**(`ScenarioRunRecord.estimateDurationMs`。ロックの待ちは同時に走る他のシナリオの数で決まり、シナリオ自身の仕事量ではないので、待ちの大きいシナリオを「長いシナリオ」として先頭に置かない)。タイムアウト・クラッシュで子が `scenarioFinished` を出せなかった記録は欄が無い(待ちを含む `durationMs` のまま見積りに入る) |
| hostNotices | [String]? | **親がそのシナリオの開始前にしたこと・決めたことの1行ずつ**(前のシナリオが残したシステムアラートを「許可しない」等で閉じた = そのアプリの権限を拒否に変えた・準備の結果・@RunInOrder の何番目か 等。事実の英文)。**あったときだけ書く**(欄が無い = 何もしなかった・古い記録・合成レコード・dry-run = DR-75)。同じ行は実行ログ(`events/<シナリオ>.ndjson`)と Markdown レポート(冒頭の並びの直後の `> ` の行)にも残る |
| appLossNotices | [String]? | **シナリオの途中でアプリが居なくなっていた(クラッシュ・外からの停止)のに、それを見たステップが無く合否に出なかった事実の1行ずつ**(緑・赤とも、iOS Simulator = このシナリオの開始以降の `.ips` / Android = crash バッファの `FATAL EXCEPTION`・`Fatal signal`。シナリオの終わりに1回だけ読む。**inapp-boost モードの Simulator は緑・赤とも**、このシナリオが起こして止めていないアプリが `launchApp()` の直前に居なかった事実も載せる = in-app ブリッジのポートが接続を断った回だけ。**`openURL()` が接続を断られて起こし直した回も同じ**(別のアプリが開きうる URL の回は載せない)。間に `installApp` があれば言わない。事実の英文)。合否は変えない(クラッシュを意図したシナリオがある)。**見つけたときだけ書く**(欄が無い = 見つからなかった・測っていない・`appCrash` が載った回・古い記録。欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75)。同じ行はシナリオのレポート(.md)と run の要約の ⚠️ にも出る。**xcuitest モード・実機・Android の、`.ips` や crash バッファに残らない消え方は、まだ載らない** |
| stubUsage | StubUsage? | **サーバーの代役(`stub` / `fake`)を使った事実**(DR-397)。欄は `stubs`(`stub` を宣言した数。`clearStubs` でやめた分も含む)・`fakes`(`fake` の名前。宣言の順)・`stubReplies`・`fakeReplies`(それぞれが応えた回数)・`realReplies`(本物のサーバーへ手を加えずに流した回数)。**宣言があったシナリオだけ書く**(欄が無い = 使っていない・子が `scenarioFinished` を出せなかった・古い記録。欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75)。合否は変えない。実行ログの結果の行の `[STUB]` / `[FAKE]` と、run の要約の「サーバーの代役」の行の材料。api の NDJSON の `scenarioFinished.stubUsage` も同じ形 |
| directSelectors | [{file, line, selector}]? | **書いたセレクタが修復なしでそのまま解決した場所**(重複なし)。自己修復の書き戻しが、同じ run の別の場所で同じ行・同じセレクタが通っていたら書き換えないために読む。**自己修復が有効な run で解決があったときだけ書く**(欄が無い = 解決が無い・自己修復が無効・古い記録。欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75) |
| orientationRestoreFailure | String? | **シナリオの終端で端末の向きを元へ戻せなかったときの失敗の文言**(事実だけ。合否は変えない = シナリオの手は意図どおりに通っている)。**戻せなかったときだけ書く**(欄が無い = 戻せた・向きを回していない・測っていない。古い記録も同じ。欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75。**移行は要らない**)。iOS はホストが同じ台の次のシナリオの前に縦向きへ戻し(`OrientationRestoreRequests`)、そのシナリオのログに1行残す。**次のシナリオが無い(その台の最後)ときは、ワーカーがレーンを離れる所でもう1回戻し**、その台のログに1行残す(中断中は撃たない)。前面がアプリでないと断られる(払いが通知センターを引き出したままのときなど)ので、断られたら次のシナリオのログに「戻せなかった」と出る。払いが覆いを引き出した事実は該当ステップの注記 `cover-opened-by-swipe` に残る。タイムアウト・クラッシュで子が `scenarioFinished` を出せなかった記録は欄が無い |
| orientationRestoreFacts | [String]? | **シナリオの終端の復元で、iOS のブリッジへ実際に撃った戻しの1行ずつ**(ブリッジのポート・控えていた元の向き・ブリッジが答えた向き。英文)。戻せたと答えたのに端末が横向きのまま残る形を切り分ける口で、合否にも判定にも使わない。**向きを回したシナリオだけ書く**(欄が無い = 回していない・Android・`--set` の向きを保つ経路・子が `scenarioFinished` を出せなかった・古い記録。欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75) |
| displaySettings | DisplaySettingsRecord? | **端末の表示条件(外観・文字サイズ)の期待と、シナリオの開始時の実測**(DR-220〜222)。親(`ScenarioHost.run`)が子を起こす前に端末を読み、期待(プロファイルの `appearance` / `textSize`・無ければライト・標準の文字サイズ)と違うキーだけ設定して読み返す。要素は `expected`(`appearance` = `light` / `dark`・`textSize` = `small` / `default` / `large` / `extraLarge` / `accessibility`。指定の無いキーは基準の値)/ `observed`(**開始時の処理の最後に読んだ値**。同じ2キー。語彙の名前に写せない値は OS の生の値 = iOS の段階名・Android の倍率・`auto` 等。**読めなかったキーは中で省く(最後の読み返しが全部失敗すると `{}`)。読んでいなければ欄ごと省く**)/ `changed`(**シナリオの開始前に設定したキーだけ**の一覧 = `appearance` / `textSize`。途中の `setAppearance` / `setTextSize`・終わりの戻しは入らない。読んだら既に合っていたキーは入らない。**空なら欄ごと省く**)。**欄ごと省く = 何もしなかった**: dry-run・片付けだけの子(tearDownDevice / afterAll)・宛先(iOS の udid・Android の serial)の無い接続・「基準へ合わせられない」印の付いた端末でどちらのキーにも指定が無いとき・この版より前の記録(欄が無いこと自体が意味を持つので互換の読み替えではない = DR-75)。指定のあるキーを合わせられなかったシナリオは失敗(子を起こさない)で、失敗のステップ1つ(説明 `display settings before the scenario (appearance=…, textSize=…)`・詳細は失敗の理由(終了コードと出力の末尾・時間切れ・遮断中・出力を解析できない・adb が見つからない・読み返した値)。`section` / `failureKind` / `command` は省く)と、そのときの `displaySettings` を持つ。終わりの戻しの結果はこの欄に入らない(実行ログに残る) |
| reportPath | String? | Markdown レポート(リポジトリルート相対。**gitignore なので他マシンからは開けない**) |

**ステップに到達しないまま落ちた run** では `failedSteps` が空になる(ブリッジ未接続・
デバイス消失など)。そのときの一次情報は `errorLogs` と `skipKind`、および run.json の
`workerAnomalies`。

**`fm`(`FMUsageRecord`)の欄**:

| 欄 | 型 | 意味 |
|---|---|---|
| calls / failures | Int | FM の論理要求数と、その最終結果が失敗だった数。同じ要求の撃ち直しを別の呼び出し・失敗に数えない |
| retries / retrySuccesses | Int | 実際に開始した追加試行数と、追加試行でFMの有効な応答を得た要求数。0でも必須。判定がfalseの応答もFMとしては成功。拒否・期限切れ・失敗になった追加試行も`retries`に残す |
| totalMs | Int | FM に費やした合計時間。撃ち直しがあれば初回と追加試行の両方を含む(直列化するため、実行全体の下限時間の見積もりに使う) |
| p50Ms / maxMs | Int | 1回あたりの所要の中央値と最大 |
| byKind | [String: FMKindUsage] | 用途別の実測(キーは `occlusion` / `screenLooksLike`。値は `calls` / `failures` / `retries` / `retrySuccesses` / `totalMs` / `p50Ms` / `maxMs`)。`fm.retries` / `fm.retrySuccesses`は用途別の合計 |
| firstError | String? | 最初の失敗の内容(以降は捨てる)。失敗が1件も無ければ省略 |
| gateWaitTotalMs / gateWaitP50Ms / gateWaitMaxMs | Int | `FMCallSlots` で実際に待たされた合計 / 中央値 / 最大(次の段落) |
| skipped | Int | FM の答えが無かった回数(下記) |

**`fm` の `gateWaitTotalMs` / `gateWaitP50Ms` / `gateWaitMaxMs`** は FM 呼び出しコスト
(`totalMs` 等)とは別軸で、`FMCallAdmission.enter()` が `FMCallSlots`(ホスト単位の許可枠。既定1)で実際に
待たされた時間。枠を絞る/広げる判断材料 —— 待ちがほぼ0なら広げても解放されるものが無い。

**`fm` の `skipped`** は FM の答えが無かった回数 —— `FMCallAdmission` で止められ FM を呼ばずに諦めた(ブレーカ作動中 or 枠の
待ちが timeout 超過)・FM の常駐プロセス(`fleetest api fm-serve`)に届かなかった・FM が安全判定で答えを拒んだ
(`Detected content likely to be unsafe`。FM は生きているので失敗に数えない = 死活の台帳とブレーカを動かさない)。`calls`/`failures`(呼んで失敗)とは別物 —— occlusion-guard・
screenLooksLike がこの回数ぶん静かに素通りしたことを事後に確認する材料(自己修復は FM を
呼ばないため対象外)。

撃ち直しの後に拒否された要求は従来どおり`skipped`に数え、`calls` / `failures`を増やさない。
その場合も`retries`は用途別と合計に残るため、`calls == 0`でも`byKind`に撃ち直しの実測を持ち得る。
追加試行の開始前に期限などの門で止めた場合は`retries == 0`。FMサーバーに届かず応答を失った要求では、
呼び手から追加試行の実施を確定できないため、この欄に推測を足さない。

<a id="fm-retry-recovery-rate"></a>

**撃ち直した要求の回復率**:

対象run・期間・実行ホストを揃え、`scenarios/*.json`の集計を次の式で合算する。
M1Ultraの負荷試験では、M1Ultraで実行したシナリオ記録だけを対象にする。

```text
回復率(%) = Σ fm.retrySuccesses / Σ fm.retries × 100
```

- 分母は、実際に追加試行を始め、呼び手がサーバー応答を受信できた要求数。追加試行は要求あたり最大1回。
  初回に2008が出ても期限不足・キャンセル・別要求のoverdueで追加試行を見送った要求と、
  追加試行を始めてもサーバー応答を受信できなかった要求は含まれない。
- 分子は、同じ対象のうち追加試行でFMの有効な回答を得た要求数。`screenLooksLike`の判定falseも含む。
  シナリオの合格率や、判定の正しさを測る率には使わない。
- 分母が0なら「未測定(追加試行なし)」とする。0%とは扱わない。
  用途別にも`fm.byKind.<用途>.retrySuccesses` / `retries`で同じ計算ができる。
  シナリオ別の率を平均せず件数を合算し、`fm`直下と`byKind`を二重に足さない。
- **2008全件に対する救済率は、このJSONだけでは求められない。** 2008の総発生数と再試行を見送った理由ごとの
  件数を持たない。`failures`は最終失敗数、`skipped`には拒否やゲート待ち切れ等も混ざるため、分母の補完に使わない。

ANE枯渇負荷での結果として報告するときは、負荷・起動時刻・採取時刻も保存し、fm-serveの要求ログと
kernelの`IODARTFamily` / `VM exhausted`を時刻で照合する。2008だけではANE枯渇が原因と確定できず、
上の率もANE仮想アドレス空間の枯渇が解消した割合を示さない。

**`steps.guarded` / `guardSkipped` / `guardStaleFrame`(occlusion-guard がどれだけ効いたか)**:
「緑の run」がどれだけ強い緑かを言うための欄。**分母は `guarded`(occlusionFlip に実際に入った
ステップ数)であって、FM の判定を得た数ではない** —— `visibilityGuardActive` が true でも tap 等の
アクションは `occlusionFlip` を通らないので数えない一方、足切り(型・ラベル・インク)で FM を
呼ばずに通過した回は `occlusionFlip` の入口ガードを通っているので `guarded` に含む。
`guardSkipped`(FM が判定を返せず素通り)と `guardStaleFrame`(絵が古く素通り)は、その中で
「ガードに入ったのに判定を得られなかった」回。**差(`guarded - guardSkipped - guardStaleFrame`)を
「可視性を判定できた回数」と読んではいけない** —— 足切りで FM を呼ばずに通過した回も同じ差に
入っており、この記録から両者は分けられない。差が言えるのは「素通りとして数えなかった回」まで。
言えるのは**下限**(`guardSkipped + guardStaleFrame` は確実に判定を得ていない)であって、
上限ではない。**この2つは `guarded` が1件以上あれば0件でも必ず書く**
(欄が無い=一度もガードに入っていない、0=入ったが素通りは起きなかった、を混ぜない)。

### FailedStepRecord

| フィールド | 型 | 意味 |
|---|---|---|
| index | Int | シナリオ内の通し番号 |
| scene / sceneTitle | Int? / String? | 所属シーン |
| section | String? | `condition` / `action` / `expectation` / `beforeAll` / `setUpDevice` / `beforeEach` / `afterEach` / `afterAll` / `tearDownDevice`。ブロック外は無し |
| description | String | 人間可読なステップ説明(group の前置を含む。注記は含まない = 下の `note`)。**コマンドのまま**(コメントには置き換えない) |
| comment | String? | ステップの直前(または行末)に書いたソースコメント(`@TestClass` がコンパイル時に集めた表から子が引く。group の前置付き)。利用者向けの画面(実行ログ・レポート・録画・ダッシュボード・エクスポート)はこちらだけを出し、`description` は出さない(決定: ユーザー 2026-12-06)。コメントの無いステップは省略 |
| command | String? | DSL のコマンド名。**`description` を割って作らないこと** |
| failureKind | String? | 上表 |
| notes | [String]? | `StepNote` の rawValue(`interruption-dismissed` / `settle-capped` / `visibility-guard-skipped` / `system-alert-present` / `modal-gone-after-scroll` / `frame-too-short-for-text-not-checked`(iOS で枠の高さが文字の1行に満たない要素の可視性検証を、文字を読まずに通した。率を見る) / `edge-cut-label-not-checked`(スクロール容器の縁・画面の端で切れている疑いのある押せる要素(ボタン等)の可視性検証を、文字を読まずに通した。合否は変えない警告で、縁に接しただけの要素にも立つ。率を見る) 等。全部の定義は `Sources/FTCore/StepNote.swift`。**この列挙は一部で、載らないコードの読み方は `Sources/FTCore/StepNote.swift` の各 case の doc コメント**。occlusion-guard・OCR の近道に関わる `guard-retaken` / `ocr-budget-exhausted` / `ocr-compile-waited` / `ocr-compile-capped` / `ocr-shortcut-not-ready` / `ocr-shortcut-busy` の読み方は下の §TimelineStepRecord(`guardMs` / `ocrMs` の段)。`visual-text-check-unsupported`(可視性照合が通ったが、文字を読む段が無かった = OCR は macOS 27+ だけで、FM の段も無効か使えない構成。幾何でしか落ちない = 領域が空白でも通る)。`blank-screenshot`(テキストの可視性検証のスクショが下端の帯を除いて真っ黒 = 絵が撮れていない・表示の凍結。判定せずに素通りした)。`screenshot-unreadable`(画像判定の絵が空か途中で切れた画像だった = 判定していない。可視性検証は素通りし、画像検索は撮り直す)。`webview-capture-blank`(テキストの可視性検証の対象が WebView の内側にあり、木の上では覆われていないのに、その文字の領域が絵では一色だった = iOS のスクショが WebView の層を取り逃した。判定せずに素通りした。木に載らない覆いは見逃すので**率を見る注記**)。`screen-blank` / `screen-textless`(描画の状態を公表した。アプリの領域が一色なのに木は文字を報告している・文字の要素が1つも描かれていない。事実だけ・判定は変えない。`DeviceScreenStateStore`)。`ocr-read-what-fm-missed` / `fm-read-what-ocr-missed`(テキストの可視性検証で OCR と FM の判定が割れ、見えていると読めた側を採って緑にした。前者は FM が見えないと言い OCR が読めた回・後者はその逆。**率を見る注記**)。`fm-empty-transcript-on-ink`(テキストの可視性検証で FM が見えないと答え、転写が空なのに要素の領域に構造があった。判定は変えない。空の転写は FM の失敗に数えられないので、**率が上がったら FM が読める文字を取りこぼしている**(OCR の近道が撃てない機械ではそのまま誤った赤になる)。文字の無い装飾だけが描かれた回でも立つ)。`fm-reasked-empty-transcript`(OCR の段がオフの構成で、上の空の転写の後に同じ絵を FM へ1回だけ訊き直したら読めて緑にした。`fm-empty-transcript-on-ink` と一緒に立つ = 取りこぼしの率は数え落とさない)。`description-only-label-not-checked`(Android で、ラベルが読み上げ用の説明(contentDescription)だけから来た要素(UI フレームワークが Flutter 以外と分かっていて、子孫に同じ文字の `text` が無い)の描かれた文字を、テキストの可視性検証が求めずに緑にした。**率を見る注記**: 上がったら、説明と同じ文字を描いているアプリで検証を省いている疑い。DR-230)。`visible-other-match-selected`(テキストの可視性検証で、同じセレクタの木の順で先頭の一致が描かれていなかったので、後ろの一致のうち描かれているものを採った。exist・text 系・value 系・select(`visibility: .visible`。select は撮り直しても先頭が描かれていなかったときだけ)。**率を見る注記**)。`occluder-naming-suppressed`(覆いの名指しを出す出口で、Android の Flutter の同じウィンドウの組なので相手を名指さなかった。Flutter の z は木の順で塗り順ではない。判定・撃ち方は変えない。事実だけ。DR-230)。`occluder-order-from-semantics`(上の名指しを抑える組を、Android の Flutter のアプリの VM サービス(debug / profile のビルドだけ)が答えた塗り順で名指した・覆いの疑いから外した。覆いが同じ段落の折り返した片(文中リンクの後ろの文字)だと答えから分かって外した回も含む。判定は変えない。撃つ前の断り(DR-262)は答えに従う(外した覆いでは断らない)。DR-235)。`semantics-order-unavailable`(同じ組で塗り順を聞いたが答えが無かった = release のビルド・旧ブリッジ・VM サービスが見つからない・木が撮り直された。理由は足跡 `semantics-order` の `reason`(ブリッジの語 = no-snapshot / no-virtual-nodes / multiple-hosts / no-pid / no-vm-service / dump-failed / timeout / empty-dump、ホストの語 = no-response(答えが返らない・旧ブリッジ)/ unusable-answer(答えの中心がこの木と合わない・ダンプに対応する要素が無い))。**率を見る注記**: debug のビルドで立ち続けるなら経路が効いていない。DR-235)。`scrolled-on-other-app`(Android で `scrollDown()` 等を送った後の前面が、起こしたアプリでも対象アプリでもなかった。合否は変えない)。`acted-on-other-app`(Android で対象を持たないジェスチャ・`flick`・`swipe`・`back()`・範囲なしの `waitForSettle` が通ったとき、既に読んだ木の持ち主が、起こしたアプリでも対象アプリでもなかった。操作は撃つ前の木で見る。座標の tap は撃つ前に木を読まないので付かない。合否は変えない)。`front-pressable-not-refused`(Android の Flutter で、触る対象の中心の上の押せる要素をアプリの VM サービスが手前と答えたが、対象が押せる部品でない・覆いがほぼ同じ枠・覆いが無効のいずれかなので断らずに撃った。合否は変えない。注記の本文が両者を名指す。DR-262)。`covered-by-front-element-from-semantics`(通った検証の要素の中心を覆う要素が、Android の Flutter のアプリの VM サービスの塗り順では手前だった。ラベルの無い覆いでも言える。合否は変えない。DR-235)。`absence-behind-flutter-dialog`(否定の検証が、Android の Flutter のアプリの VM サービスのダンプがダイアログの役割を申告している間に通った = 裏の画面が木から外れている間の「無い」。合否は変えない。DR-235・OI-200)。`selector-text-on-screen`(「無い」で通った notExist・countIs 0 の指定(`id=2` の形)と同じ文字のラベルが画面にあった = 指定は条件として読まれ、文字は確かめていない。合否は変えない)。`landscape-without-rotate`(ステップが失敗した時点で画面が横向きで、そのシナリオは一度も rotateTo していない = 前のセッション(MCP の ft_rotate・ライブ操作)が回したまま残した端末の疑い。失敗の文言にも添える)。`check-state-classified`(checkIsON / checkIsOFF の状態を CheckStateClassifier が要素の画像から判定した。a11y の報告ではない)。`check-state-classifier-failed`(見本画像はあるのに学習か読み込みに失敗し、a11y だけで判定した)。`vision-anomaly-retried`(findImage / findImages / existImage で Vision の異常を検知し、待って走査をやり直した。判定は変えない。**率が上がったら機械の GPU が混んでいる**)。`vision-helper-rescued`(同じ異常を検知した走査を、run が起こした長寿命の補助プロセスに特徴量を計算させてやり直し、補助の値が門を通って待たずに済んだ。**率が上がったら、シナリオのプロセスの Vision が負荷下の初期化で壊れる回が多い**)。`vision-helper-unavailable`(補助に頼もうとしたが無い・答えない・unhealthy で、既存の待ち直しへ落ちた。**立ち続けるなら補助が起動していない**)。`blank-screenshot-retaken`(findImage / findImages / existImage のスクショのアプリの領域が一色だったので、照合せずに待って撮り直した。戻らなければ失敗)。`settled-before-gesture`(flick・swipe・scroll の前に木の静止を待ち、待っている間に実際に木が動いた = 動いている最中か古い枠へ指を置いていた回)。`stale-ref-at-tap`(**`FT_STALE_TAP_PROBE=1` の測定のときだけ**: XCUITest の ref タップで、撃つ直前に撮り直した木に要素がもう控えた枠に居なかった。断らずに撃った = **判定は変えない**)。`stale-ref-retried`(ブリッジが ref の指す要素はもう同じ場所に居ないと撃たずに断り(422 `stale-ref`)、木を撮り直して引き直した。**判定は変えない**。緑の run でこの経路が働いた回を数える印)。`clipped-out-retried`(ブリッジが押す点は対象を切り取る祖先の描画域の外と撃たずに断り(422 `clipped-out`)、木を撮り直して引き直した。**判定は変えない**。木が古かったのではなく切り取りなので `stale-ref-retried` と別。恒久の切り取りは予算で尽きて失敗になる)。`edge-probed-gently`(scrollToTop の端の確かめを、全力の送りではなく 30pt・1 秒の短いドラッグで撃った。端を申告しない iOS の XCUITest で撃った送り(inapp-boost モードの in-app の送りは対象外)で、直前の送りの後に中身が枠の縁へ揃った・基準より動かなかった回。確かめの送りが上端で引っ張って更新に化けないようにする経路が働いた印)。`system-alert-retried`(XCUITest のタップがステップ開始の確認の後に出たシステムアラートに遮られ、ブリッジが届けずに断り(422 `system-alert-blocked`)、`iosAlertHandler` の登録で閉じてから撃ち直した)。`settled-after-launch`(起動直後の最初のロケータ操作の前に配置の静止を待ち、待っている間に実際に木が動いた = 待たなければずれる前の座標を撃っていた回)。`settled-after-keyboard`(直前の `type` がキーボードを出して画面が動いたので、次の操作の解決前に整定を待ち、**待っている間に実際に木が変わった**回だけ立つ。立たない = 待った時点で既に静止していた)。`found-in-xcuitest-tree`(inapp-boost の `exist` 等が in-app の木では見つからずに締め切りへ来たので、アプリの XCUITest の木を1回照会し、そこで見つかって可視性検証も通った。DR-199)。`xcuitest-tree-unread`(DR-199 の照会を撃とうとしたが、前面の確認が答えない・XCUITest の木を読めなかった。照会せずに赤のまま)。`acted-via-xcuitest-tree`(inapp-boost の tap・type 等の対象が in-app の木では見つからなかったので、キーボードを閉じる前にアプリの XCUITest の木を1回照会し、そこで見つかって XCUITest が押せる(`isHittable`)と答えたので XCUITest ブリッジで撃った。DR-202)。`count-in-scrolling-list`(`countIs` の一致が、中身が枠の外へ続くスクロール容器の中にあった = 見えている件数が画面の大きさ・向きで変わる。判定は変えない。DR-204)。`settle-ignored-caret`(`waitForSettle()` の画面全体の待ちで、変わり続けたのが入力欄のカーソルの点滅だけだったので止まったとみなした。最後の変化の矩形がカーソルの細さで、焦点の印のある欄(印が無ければキーボードが出ている間の入力欄)の中に収まる回だけ)。`settle-not-reached`(`waitForSettle(throwsException: false)` で、画面の画素か木が `waitSeconds` の上限まで止まらなかった。失敗にせず先へ進み、`false` を返した。注記の本文に、どちらの段で何秒変わり続けたかが載る。**`throwsException: true`(既定)の時間切れは注記でなくステップの失敗**で、`sel` の要素が見つからない失敗は `throwsException` によらず失敗。**率が上がったら、止まらない物(スピナー・シマー)が範囲に入っているか `quietSeconds` / `waitSeconds` が足りない**)。`keyboard-not-shown-after-type`(`type` の後(Android・iOS 両方)、ソフトキーボードが木に出るのを最大 1.5 秒待ったが出なかった。待ちをやめて従来どおり解決した。**率が上がったら上限不足かキーボードを出さない欄**)。`keyboard-not-shown-after-tap`(上と同じ待ちを、Android で入力欄を叩く tap の後に払ったが出なかった。type は撃っていない)。`type-focus-not-reported`(Android のセレクタなしの `type` の後、木に入力の焦点を申告する要素が無く、打った先を確かめられなかった。警告で合否は変えない。**率が上がったら焦点を申告しない欄・画面を通っている**)。`keyboard-appeared-late`(上の待ちを待ち切った後のロケータ操作の木でキーボードが出ていた = 上限不足の事例)。`acted-outside-container`(容器の外にあると判定した対象を、掴み直しと追加の送りを上限まで行っても外のまま操作した。**ステップは緑のまま**(設計どおり止めない)なので、後段の検証が無いシナリオではこれが「別の物に当たったかもしれない」唯一の痕跡)。`unchanged-tap-before-failure`(検証が失敗したとき、それより前のタップのうち画面を 1 ピクセルも変えなかったものを失敗文言で名指しした。**判定は変えない**。直前のタップだけでなく、tap が続いた場合は次のタップの時点で画面が変わっていなかった前のタップも名指しする。**iOS の木はアプリのプロセスだけ**なので、権限の要求など OS のアラートを出したタップも無変化に見える —— iOS の文言は「飲まれた」と言い切らずその可能性を併記する)。`inapp-tap-outside-hit-area`(iOS の in-app が ref タップで要素を直接撃ったが、撃った点 = 枠の中心で本物のタッチを受けるのは別の view だった。**判定は変えない**。XCUITest では同じタップが赤になり得る印)。`real-touch-after-inapp-hit-miss`(inapp-boost の tap で、in-app が押す前の当たり判定で「枠の中心の本物のタッチは別の view に当たる」と何も押さずに断り、同じ点へ XCUITest の本物のタッチで押した。結果は人がそこを押したのと同じ。**率を見る注記**)。`inapp-activation-point-off-centre`(iOS の in-app が SwiftUI / UIKit のアプリで UIView でない要素を activate で撃ったが、活性化の点が枠の外側 4 分の 1 にあり、枠の中心は押せる範囲の外だった。典型は文字の部分しか押せない SwiftUI の `.plain` の Button。**判定は変えない**)。`waited-for-presented-overlay`(React Native のアプリを XCUITest で押す前に、出てきたばかりのダイアログ・シートの表示の切り替え(0.55 秒)を待った。**判定は変えない**。払った回数を見る印)。`screenshot-omits-secure-keyboard`(失敗時の木でキーボードが出ていて焦点が secureTextField だった = OS が secure 入力の間キーボードとパスワードの中身を撮影から除くので、失敗時の絵に写らない。事実だけ。**ステップの `notes` ではなく失敗の記録(レポートの絵の直前・実行ログ)に載る** —— 絵は失敗したステップの記録の後に撮る)。`app-alive-inapp-bridge-silent`(inapp-boost モードの失敗で、アプリのプロセスは生きていたが中の in-app ブリッジが答えなかった。固まり・一時停止・ブリッジ側の詰まりは区別できない。run が不達として振り直すとき、理由の文にもこの事実が載る)。`absence-on-stopped-app`(iOS で、このシナリオが止めたアプリ(terminateApp・removeApp・clearAppData の後で起動し直していない)への否定の検証(notExist・countIs 0)を、読まずに「無い」で通した。止めたのはシナリオ自身なので「無い」は事実 = Android の `absence-checked-on-another-app`(別のアプリの画面を読んだ・対象については何も言っていない)とは意味が逆なので別のコード。合否は変えない。DR-297)。`open-url-sent-without-package`(Android の openURL を、対象アプリがその URL を受けられず package なしで配った。どのアプリが開いたかは OS が決める。合否は変えない。DR-303)。`opened-url-landed-on-another-app`(上の配送の後、前面が対象アプリに戻る前に、肯定の読み・操作が前面の別のアプリの画面で通った = 対象アプリについては何も言っていない。合否は変えない。DR-303)。`launch-activated-before-foreground`(xcuitest の高速起動で、起動させた後にランナーがアプリを前面と見ないまま activate を頼んだ。activate が通れば緑のまま。**ランナーごと落ちる手前**の印)。`launch-retried-after-unconfirmed-process`(inapp-boost の Simulator の起動で devicectl が起こしたプロセスを確かめられず(CoreDeviceError 10004)、アプリが居ず落ちた記録も無いと確かめてから simctl で1回起こし直した。緑のままでも立つ。**率を見る注記**。DR-260)。自己修復の注記は `heal-fingerprint-match`(指紋照合で解決)/ `heal-unwritable`(一致したが一意に書けるセレクタが無い)の2つ(2026-09-15 に FM ヒール関連の `heal-proposal-rejected` / `heal-answer-unresolved` / `heal-no-replacement` / `heal-confidence-injected` を撤去 → MN-22)) |
| trace | [StepTraceEntry]? | 判定の足跡(下の §判定の足跡)。無ければ欄ごと省略 = 測っていない |
| note | String? | ステップの注記(timeline の `note` と同じ値。DR-283)。JUnit は説明の後に、MCP の失敗の理由(`detail` か無ければ説明)は1行目の後に `(注記)` を付けて出す。無ければキーごと省略 |
| detail | String? | 失敗理由(英語・人間可読) |
| file / line | String? / Int? | ソース位置 |
| durationMs | Int? | 所要 |
| at | String? | 失敗確定時刻(録画の再生位置に使う) |

### TimelineStepRecord

全ステップを到着順に持つ(録画再生 UI のステップツリー用)。
`scene` / `sceneTitle` / `section` / `index` / `description` / `status` / `at` / `durationMs` / `notes`。
`section` は FailedStepRecord と同じ値(condition/action/expectation/beforeAll/setUpDevice/beforeEach/afterEach/afterAll/tearDownDevice。CAE ブロック外は省略)で、
拡張の「テスト結果をエクスポート」が列の振り分けに使う。2026-09-20 より前の記録には無い。
**run 横断で注記を数えるときは `description` の文言一致ではなく `notes` を見る**
(文言を変えた瞬間に集計が 0 件になる)。

`trace`(StepTraceEntry の配列。`FailedStepRecord` にも同じ形で載る)は**判定の足跡**: 判定が分かれた直後の一次情報
(数値・枠・id・Bool)を段ごとに1件残す。**事実だけ**(原因の推測・分類を書かない)。欄が無い = その段に入らなかったか測っていない
(互換の読み替えは置かず、プロトコル版も上げない)。`ScenarioEvent.trace` → `StepResult.trace` → 結果 JSON の経路で、`api results` の
パック(`trimmedForStorage`)は落とす。`StepTraceEntry` = `{ "stage": "<段>", "facts": { "<キー>": "<値>" } }`(facts はキー昇順・値は文字列)。
**時間切れで打ち切られたステップ(`failureKind` = 時間切れ)には `trace` が付かない** —— 打ち切りの時点では実行中のステップの累積器を安全に読めない(欄が無い = その回は測れていない)。

**上限**(`StepTraceLimits`): 1ステップ16件・1値240文字(末尾を `…` で切る)。16件を超えたら**古い方から**捨て(赤を決めたのは最後の試み)、先頭に `trace-truncated`(`dropped` = 捨てた最初の件数)を1件置く。**`ocr-near-miss` の facts は画面の文字(FM・OCR が読んだ文字)を含む** —— ステップの説明(`textIs "…"`)・失敗の文(actual)と同じく、結果 JSON は画面の文字を持つ前提で扱う。
枠は `x,y wxh`(ft_snapshot の単位。無いときは `none`)、Bool は `true` / `false`。

| stage | いつ残るか | facts のキー |
|---|---|---|
| `keyboard-cover-lift` | `liftCoveredTarget`(tap・type・clearInput・hold の前に、覆いの下の対象を容器を送って外す)が覆いと見て動いた回。覆われていない大多数のタップは残さない。1回の送りごとに1件 | `outcome`(`no-jump` = 送り量が出なかった / `no-drag-area` = 覆いを避けた指の置き場が無い / `slow-drag-refused` = 遅いドラッグを撃てなかった / `lost-after-lift` = 送った後の木で対象を引けない / `retaken-clear` / `retaken-still-covered` = 送って撮り直した木で再判定した結果)・`pass`(何回目の送りか。0 起点)・`coverKind`(`keyboard` = 申告の矩形 / `keyboard-chrome-inferred` = 申告が無く木の部品から推定した帯 / `overlay` / `overlay-outside-container` / `semantics-confirmed` = アプリの塗り順の答えで手前と言えた覆い(DR-262) / `pinned-band` / `pinned-band-drawn` = 塗り順の無い iOS の木で、貼り付く見出しの文字が対象の枠に描かれていると画素で読めた帯 / `bottom-edge-clip` / `top-edge-centre` / `bottom-edge-centre` = 入力欄の中心が容器の上端・下端の外)・`coverIsKeyboard`・`coverFrame`・`cover` / `coverType`(木に載る覆いのときだけ。id かラベルと型)・`target` / `targetFrame`・`container`・`containerIsOwn`(false = 対象を含む容器が無く画面の主たる縦の容器へ送った)・`jump`(送ろうとした量。pt/px)・`dragArea`・`movedFrame`・`stillCovered`・`retakenElements`(撮り直した木の要素数)|
| `container-outside` | 対象が容器の外と読まれた、掴み直しの救済が働いた、または先頭の一致が触れない形(容器の外・覆いの下)だったので別の一致へ替えた回(`ContainerGeometry.isOutsideContainer`)。外れていない回は残さない | `swappedFrom` / `swappedFromFrame`(替えたときだけ。元の先頭の一致)・`initiallyOutside` / `initialTargetFrame`(救済の前)・`outside`(救済の後・撃つ時点)・`target` / `targetFrame`・`container`(選ばれた容器。無ければ `none`)・`containerOffScreen`(容器が画面からはみ出していたか)・`retries`(掴み直し)・`swipes`(救済の送り)・`didNotMove`(送っても対象が動かなかった)|
| `modal-gate` | 探索の始めに iOS の in-app の木がモーダルを申告していた回(払う前の関所。申告の無い回は残さない) | `dropped`(モーダルの外で落とした要素の群の数)・`frames`(モーダルの枠。`;` 区切り)・`container`(名指した容器の枠。名指していなければ欄ごと無い)・`scrollables`(申告された送れる容器の枠。`;` 区切り)・`refused`(払わずに断ったか)・`behindProbe`(背面の容器へ届くかを聞いた点 `x,y`。聞いた回だけ)・`behindLands`(答えで届いた ref の一覧 `[..]` / `unresolved` = 引けない ref があった / `none` = 答えが無い)・`behindReached`(背面の容器に届くと言い切れて関所を外したか) |
| `ax-hit-at-centre` | 自前描画の iOS の inapp-boost で、撃つ前の AX の当たり判定が対象の系統の外の要素を答え、その枠が撃つ点を含んだ(注記 `ax-hit-other-element-at-centre`。測る口・OI-170 ①) | `action`(撃つ前の確かめを呼んだ操作・言えないときは欄ごと無い)・`axHit`(答えた要素)・`suspect`(同じ回に木から立てた覆いの疑い・無ければ `none`) |
| `modal-watch` | 探索の始めにモーダルが開いていたステップで、閉じたと読んだ木(申告が消え、もとの枠の外の要素が木に戻った)のモーダルの申告 | `at`(`search-read` = 探索がそこで止まった読み / `before-xcuitest-press` = XCUITest の木の救済が押さなかった読み)・`dropped`(申告が無ければ `none`)・`frames`。**探索でない送り(素の scroll / scrollToEdge / swipe / flick)の前に前面にあったダイアログ・シートが送った後に消えていた回**(DR-311)は `at` = `plain-scroll`・`cover`(送る前の覆い)・`dropped` |
| `scroll-search-end` | スクロール探索(scrollTo・exist / notExist の探索・tap 等の内蔵探索)が終わった回(1本も送らずに見つかった回は残さない) | `reason`(`found` / `content-unmoving` = 内容が動かなくなって打ち切り / `declared-top` = Android で先頭側へ探す最初の読みで容器が上端と申告し1本も送らずに止めた(上端で払うと引っ張って更新が走る) / `max-swipes` = 上限まで動いていた / `app-gone` = アプリが居なくなった / `scroll-frame-missing` = 申告した容器が木に無い / `refused-before-send` = 1本も送らずに断った / `refused` = 送った後に断った / `screen-resized`。言えないときは欄ごと無い)・`swipes`・`lastSend`(最後に撃った1本: `swipe` = 払い・`clip-recovery-drag` / `clip-recovery-swipe` / `leading-edge-nudge` / `bring-into-view-drag` / `sheet-expand-drag` / `container-redirect-swipe` / `refused-send-by-finger` / `hint-drag` = 見切れや縁の寄せなどの回復・`reverse-sweep-drag` = 行き過ぎた後の引き返し・`none`)・`hintJumps`・`reverseSweepDrags`・`contentEverMoved`・`settleCapped`・`element` / `elementFrame`(見つけた要素と止まった時点の枠)・`container`(内容が動いた容器。観測できなければ `none`)・`direction`(探索の指定の向き。指定が無ければ `up`)・`contentMovedRoot`(`contentEverMoved` を初めて立てた読み: `<読みの種類 found / swipe / last-round / confirm / container-redirect / refused-send-by-finger> <axis = 探索の軸に沿って共通の id の要素が動いた / other-axis = 別の軸にだけ動いた / display-change = 共通の要素は動かず署名だけが変わった(押した表示・要素の出入り)> moved=<軸に沿って動いた数> other=<別の軸に動いた数> common=<共通の数>`。逆走査だけで立てた回は `reverse-sweep`。立てなかった回は無い)・`skips`(飛び越し = 前後の読みに共通の行が無いと数えた読みの回数と最初の1件: `<回数> first=skip r<周> ids before=<前の識別子の数> after=<後> common=<共通の数> by=<replaced / no-common / past-window>(`past-window` = 動いた行は木に残っているが、一覧の窓を超えて動き、間に読んでいない行が入る空きがある)`。足跡の払いの行は件数の上限で `… N more` に切られるので終端にも載せる。飛び越しの無い探索には無い)・`containerSwitch`(飛び越しの後に払いを切り替えた容器の枠 `x,y wxh`。切り替えなかった探索には無い)・`overlap`(前向きの読みの組ごとの重なりをまとめた事実。逆走査の門の材料 = DR-337: `proven` = 動いた組の全部で、前の読みの行が2つ以上、同じだけ動いて容器の中に丸ごと残った / `thin` = 1組でも残らなかった(行が入れ替わった組を含む) / `unmeasured` = 1組でも量れなかった(窓にする申告された容器が無い・id の無い行だけが動いた 等。`thin` が優先)。1組も量らなかった探索には無い)・`targetSeenForward`(前向きのどこかの読みで対象を見た = `true`。逆走査の門の材料。見なかった探索には無い)・`reverseSweep`(`withheld-no-overshoot` = 端で見つからなかったが通り過ぎた根拠(飛び越し・対象を見た・`overlap` が `proven` でない)が無いので逆走査を撃たなかった。撃った・門に来なかった探索には無い)|
| `scroll-search-gestures` | スクロール探索が1本でも撃った回(`scroll-search-end` の直前に1件)。測る口で判定には使わない | `g01`…(時系列の行。払い = `[<scroll-search-end の lastSend と同じ語>] <swipe-<指の向き> / drag / drag-failed / drag-withheld-behind-modal(モーダルの関所を外したステップで撃たなかったドラッグ。撃っていない記録なので `[…]` の種類は付かない)> <始点x,y>><終点x,y>(座標の無い払いは `bridge-default`)<main = 主ドライバ / fallback = XCUITest へ回した> <所要>ms`・読み = `read r<周> +<探索の開始からの ms>ms top=<id>@<y> ids -<前の読みから消えた id の数> +<現れた数>[ moved=<両方の読みにある id のうち枠が変わった数>/max<最大の変化>][ text=<label・value が変わった数>]`(比べる領域の中で一番上の id の付いた要素(領域をほぼ覆う容器自身は除く)。領域は `SearchContentRegion.region`、逆走査は `read back<本目>` で容器の中)。40 行を超えたら先頭4行と後ろを残し間を `… N more` で省く)。払いの行の末尾: 経路があれば `len=<指の移動量>` と `in=<払った容器の枠 = FTSwipePath.region>`、経路が無い払い(ブリッジ既定)は `screen=<直前の読みの画面>` と、Android なら `span=<ブリッジの既定の距離(縦 0.4・横 0.6。ホストは distance を送らない)>` `~<ブリッジが撃つ座標>`(端送りは `edge-stroke` と `~<ドライバのストロークの座標。a11y のスクロール操作の宛先は始点>`)・ブリッジの swipe 応答の注記があれば `note="…"`。飛び越し(`contentSkipped`)と数えた読みは `skip r<周> ids before=<前の読みの識別子の数> after=<後> common=<共通> by=<replaced / no-common / past-window>` の行、続く払いを容器の大きさへ切り替えた回は `skip r<周> next swipes use container=<枠> height=<pt> spanScale=<縮み>` の行を添える)|
| `scroll-gestures` | 素の送り(scroll* と scrollToEdge。探索の外)が1本でも撃った回。測る口で判定には使わない | `g01`…(書式は `scroll-search-gestures` と同じ。読みは `read s<本数>`(scroll*)/ `read e<周>`(端送り)。端送りは周ごとに `e<周> signature=<first / same / changed / revisited> unchanged=<不変の連続数> declaredAtEdge=<端の申告> region=<比べた範囲> declared=<申告された容器の枠>` の行を添える)|
| `rotate-settled` | rotateTo が返った時点(向きが揃わず失敗した回を含む。アプリの窓で確かめられなかった回は残さない)。測る口で判定には使わない | `orientation`・`requests`(回転の要求の回数。2 = 向きが揃わず撃ち直した)・`reads`(向きが揃うまでの木の読みの回数)・`matched`・`rotateMs`(要求の所要)・`verifyMs`(向きの確認の所要)・`settleMs`(整定の所要。整定を飛ばした回・失敗した回は無い)・`totalMs`・`appSettleMs`(XCUITest で回した後、アプリの中の回転アニメーションの終わりを in-app ブリッジで待った時間。待たなかった回は無い)・`appSettleFailed`(その待ちが失敗した理由)・`layoutRereads`(配置が前の向きのままで読み直した回数。0 なら無い) |
| `after-rotate` | 直前の rotateTo の次のステップだけ(控えは使って捨てる)。測る口で判定には使わない | `sinceRotateMs`(rotateTo が返ってからそのステップの開始までの ms)・`orientation`(回した向き)|
| `settle-after-find` | 探索の終端の空打ちを撃った回の、その後の静止待ちの結果 | `found`(空打ちの直前の枠)・`lastFrame`(待ちの最後の枠)・`movingPolls`・`rested`・`secondDrag`(`considered` = 流れ続けたと読み2回目の空打ちを検討した / `not-flowing`)・`pass`(`1` / 戻した後の `2`)・`textLost`(`true` = 止まった行の枠は縮まずに申告されたまま、見つけた時点で見えていた文字の子が床 8 より薄く潰れた・木から消えた = 切られたと数える。その回だけ)・`clippedBack`(流れて進む側の縁で切られた(枠が縮んだか `textLost`)まま止まった行を見つけた位置へ戻す量。pt/px・符号は指が上 = +。その形の回だけ。`SettleDriftClip`)・`clippedBackSent`(実際に送った量 = 小さい量は広げる / 撃てなかった `refused`) |
| `slow-driver-calls` | シナリオの実行で、そのステップの間に 1 秒以上かかったドライバ呼び出しがあった回(ステップの最後の1件。測る口で判定には使わない) | `c01`…(`<包みの役 main / fallback / type / home>.<呼び出し> <所要>ms`。投げた呼び出しも含む。12 件を超えたら最後を `… N more`)|
| `stale-frame` | 可視性検証・画像照合が「絵が古い」(木は変わったのに絵が控えとバイト同一)と読んだ回。測る口で判定には使わない | `at`(`fresh` = 撮り直しても古いまま / `known` = 前に古いと読んだ絵のまま / `find-image` = 画像照合)・`baseline`(比べた控えを置いた段と絵の出どころ: `visibility main` / `visibility xcuitest` / `find-image` / `pre-launch main`。`cached-` が付けば 200ms 以内の使い回しの絵)・`shot` / `retake`(今回の絵・撮り直しの出どころ。`main` = 主ドライバ / `xcuitest` = 画面全体を XCUITest で)・`rescue`(`fresh` / `known` だけ。期待する文字が絵に描かれていれば通す救済の結果: 撃たなかった理由 `off` / `not-ready`(OCR の準備前)/ `abandoned-in-flight`、撃った結果 `text-visible`(通した = 注記 `stale-frame-text-visible`)/ `text-not-visible` / `unreadable` / `budget-exhausted`)|
| `visibility-transcript` | 可視性検証の FM が「見えない」と答えた回(失敗文の `observed=` の出どころ)。facts は画面の文字を含む | `source`(`fm` = 等倍の転写 / `fm-enlarged` = 拡大して読み直した転写)・`fmTranscript`(等倍の転写そのもの)・`fmEnlargedTranscript`(読み直したときだけ)|
| `visibility-no-verdict` | 可視性検証の FM の照会が判定を返さなかった回(FM を呼ぶ前に降りた出口を含む。判定は OCR だけへ落ち、注記 `visibility-guard-skipped` はその OCR も見えていると言えなかったときに立つ)。測る口で判定には使わない | `reason`(`png-unreadable` / `orientation-mismatch` = 絵と画面の縦横が違うので切らなかった / `crop-empty` / `os-unsupported` / `fm-not-admitted` = FM の死の記録か枠の待ちで呼ばなかった / `no-transcript` = 呼んだが転写が返らない)・`frame`・`screen`・`image`(絵の寸法 `<幅>x<高さ>` px。絵が読めなかった回は欄ごと無い)|
| `floating-window-start` | Android の枠なしの払いの始点が「前面の小さな窓(ダイアログ・メニュー)の外」と読んで注記した回。測る口で判定には使わない | `window`(ブリッジが申告した前面の窓の枠 `activeWindowFrame`)・`screen`・`start`(ブリッジ既定の始点 `x,y`)|
| `outer-clip-refusal` | 撃つ前に「外側の一覧に切り取られている」と断った回。測る口で判定には使わない(断った後に木を1回読み直す) | `outer`(切り取ると読んだ枠)・`target`・`screen`・`rereadOuter`(0.1 秒後に読み直した木での同じ判定の枠。切り取られていなければ `none`・読めなければ `unread`)・`rereadWidestScrollable`(読み直した木で最も幅の広い送れる容器)|
| `hit-point-part` | 覆いに中心を覆われた対象を、XCTest が覆いの外に選んだ押す点で押すか決めた回(点が覆いの外に出た回だけ)。測る口 | `outcome`(`used` = 点を押した / `dropped` = in-app の当たり判定が対象に届かないと答えたので使わなかった)・`point`・`target`(対象の ref)・`avoid`(避けた覆いの ref を `,` で連結)・`asked`(`yes` = in-app に点の届く先を聞いた / `no` = 聞かない構成)・`lands` / `unresolved`(聞いた回の答えの ref。答えが無ければ `lands` が `unanswered`)・`receiver`(タッチを受ける view のクラス名・無ければ `none`) |
| `empty-drag` | 探索の終端の空打ち(次のタッチを容器に吸わせないための短いドラッグ)を撃つ条件が揃った回 | `outcome`(`sent` = 撃った / `skipped-same-pressable` = 始点と終点が同じ押せる要素の中で、探索の軸に沿う移動がタッチの遊び(22pt)に満たないので撃たなかった)・`from` / `to`(始点・終点の座標)・`pass`(`1` = 1回目 / `2` = 流れ続けた後の2回目)|
| `ocr-near-miss` | テキストの可視性検証で、FM の転写が期待文字列に近い外れ(`TranscriptMatch.isNearMiss`)と読まれ、OCR の分岐へ入った回 | `expectedLength`・`fmTranscript`(等倍の転写)・`fmObserved`(判定に使った転写。拡大で読み直した側)・`nearMissFirst` / `nearMissObserved`・`ocr`(`read` / `unreadable` / `budget-exhausted`)・`ocrReadable`・`ocrText`・`ocrAttempts`(`ocr` が `read` のとき)・`rescued`(OCR が丸ごと読めて見えている側へ倒した)|
| `screen-state-publish` | テキストの可視性検証が `notRendered` の赤で終わり、白紙の公表(`publishScreenStateAfterNotRendered`)を呼んだ回。1回の赤につき1件 | `publisher`(`wired` / `none` = 公表の口が配線されていない)・`frame`(`kept` / `none` = 赤の絵を控えていない。`publisher` が `wired` のときだけ)・`finding`(判定の答え `blank-app-area(<文字の要素の数>)` / `whole-screen-blank(<数>)` / `no-text-drawn(<数>)` / `none`。`frame` が `kept` のときだけ)・`keyboard`(判定に渡したキーボードの枠 `x,y WxH` / `none`)・`systemBars`(判定用の絵がステータスバーの写る撮り方だったか `drawn` / `not-drawn` = iOS の in-app ブリッジの絵 / `unknown` = 直近に撮った判定用の絵と照合できない。`frame` が `kept` のときだけ。`not-drawn` の絵の全体の一色はアプリの面が一色として公表する) |
| `cover-drawn-check` | 撃つ前の「覆いの文字が描かれている」確かめ(`coverDrawnOver`)の分かれ目(覆いの候補が無い回・OCR の段を切った回は残さない) | `reason`(`ocr-not-ready` = 認識器の準備前 / `no-screenshot` / `budget-exhausted` / `unreadable` / `own-text-readable` = 対象の文字が読めた / `no-cover-text-readable` = 覆いの文字は読めなかった / `unexplained-line` = 枠に重なるどの要素の文字とも合わない行が混じり決めなかった / `cover-text-readable` = 手前と読んだ / `cover-text-readable-in-cover-frame` = 対象の枠では決まらず、覆いの枠を読んで手前と読んだ)・`lines`(読んだ行を ` \| ` で連結。`unexplained-line`・`cover-text-readable`・`cover-text-readable-in-cover-frame` だけ。最後の1つは覆いの枠から読んだ行)・`target` / `cover`(枠。`cover-text-readable`・`cover-text-readable-in-cover-frame` だけ)・`target` / `window`(対象の枠と容器の窓・窓が無ければ `none`。`unexplained-line` だけ。判定には使わない) |
| `covered-by-front` | 塗り順のある木の検証で注記 `covered-by-front-element` を立てた回 | `cover`(覆いの名指し)・`coverFrame` / `target`(枠) |
| `semantics-order` | 塗り順(ブリッジの `semanticsOrder`)を聞いた回(同じ木の2回目以降の控えの利用は残さない) | `outcome`(`answered` = 答えが返った / `unavailable` = 答えが無かった)・`reason`(`unavailable` のときだけ。語は注記 `semantics-order-unavailable` の説明のとおり) |
| `cover-suspect` | 撃つ前の判定が「覆いの疑い」(失敗時に名指す相手)を立てた回。測る口で判定には使わない | `path`(`advisory-overlay` / `other-layer-cover` / `pinned-band`)・`target`・`targetFrame`・`suspect`・`suspectType`・`suspectId`(無ければ `none`)・`suspectFrame`・`suppressed`(名指しを抑える組か) |
| `tap-point-stack` | DSL の tap が撃つ点を決めた木で、その点を含む要素(対象を除く)を木の順の後ろから最大5件。塗り順ではない。測る口で判定には使わない | `point`・`target`・`n`(含む要素の総数)・`c1`〜`c5`(`<型> <#id または -> <枠> "<ラベル先頭30字>"`) |
| `touch-settle-wait` | XCUITest ランナーが押す前(タップ・ダブルタップ・長押し)に、XCTest の静止の知らせが来ず、画面が止まるのを要素の木で待った回。押すたびに1つ。測る口で判定には使わない | `ms`(知らせを待った分も含む待ちの合計) |
| `coordinate-tap-receipt` | iOS の in-app ブリッジが座標の `tap` を届けた回。成功したのに画面が変わらない tap の届き先を測る口で判定には使わない | `point`・`window`(送った窓の型名)・`receiver`(その点の当たり判定が答えた view の型名。無ければ `none`)・`delivery`(`activate` / `syntheticTouch`) |
| `input-refused` | 入力の要求(`type`・`clearInput`・`pressEnter`)をブリッジが 409 / 422 で断った回。もう一方のブリッジで通った回にも残る。Flutter の in-app の消去は設計で毎回断る。測る口で判定には使わない | `route`(`/type` / `/clear` / `/pressEnter`)・`status`・`body`(断りの本文)・`diagnostics`(本文の末尾の診断。無ければ欄ごと無い) |
| `visibility-pass` | 可視性検証が注記の無いまま段の途中で緑(`.pass(.keep)`)に降りた回(段 `entry` = 照合が無効は残さない。同じステップで同じ段が続くときは1件)。測る口で判定には使わない | `stage`(降りた段の名。`VisibilityStage` の case 名)・`sd` `inkThreshold`(足切りが測った切り抜きの輝度の標準偏差と閾値。測っていない回は欄ごと無い) |
| `visibility-ink` | 可視性検証が赤で降りた回の足切りの材料(sd を測っていない回は残さない。同じ段・同じ値の繰り返しは1件)。判定には使わない | `stage`(赤の段)・`sd`・`inkThreshold` |
| `visibility-rounds` | `exist`・文字の検証が可視性の赤で終わった回の、待ちの中の評価の回数と最初・最後の赤。締め切りの延長(`guard-retaken`)が効かなかった理由を測る口で判定には使わない | `evaluations`・`firstRed`・`lastRed`(`#<何回目> <段> <所要>ms`。絵を見ずに決めた回は ` (no picture)`) |
| `typed-echo-ocr` | 打った後に欄を OCR で読んだ回の材料(DR-315 の確かめ)。打った文字が描かれていないと言った回の原因を測る口 | `lines`(読んだ行を ` \| ` で繋いだ先頭80文字・0行なら空)・`frame`(読んだ欄の枠)・`verdict`(`drawn` / `not-drawn` = 注記だけ / `nothing-drawn` = 赤 / `under-keyboard` = 欄がキーボードの下で読めないので言わない) |
| `other-field-emptied` | `type` の間に、指定していない別の入力欄が空と読めた回(注記 `other-field-emptied` と対。判定に使わない) | `after`(`clear` = 置き換えの消去の後の木 / `type` = 打った後の木)・`target`・`field`(空になった最初の欄)・`priorCount`(前の文字数)・`n`(欄の数)・`focused`(その木で焦点を持つ要素。無ければ `none`)。欄の値は載せない |
| `type-outside-change` | type の読み返しが「欄の外の画面の変化 = アプリが消費した」(`type-consumed-by-app`)と読んだ回の、欄の外の差の中身。別の入力欄の値が打った文字を含んで変わった差があれば `type-consumed-by-app` とは読まず、別の欄へ入ったと言って失敗にする(撃ち直さない)。それ以外では判定に使わない | `removed` / `added`(消えた・増えた要素の先頭5件を ` \| ` で繋いだ `<型> <id> "<ラベル先頭20字>"`。id 無しは `-`)・`removedCount` / `addedCount`(総数)・`keyboardBefore` / `keyboardAfter`(`true` / `false`。基準の木を撮った側が渡さない経路・分からないときは欄ごと無い)。(型, ラベル, 値)の多重集合の差(枠は見ない) |
| `press-enter-focus` | pressEnter が届いた回の、in-app ブリッジが撃つ前に読んだ焦点の受け口。測る口で判定には使わない | `note`(`in-app pressEnter: focused receiver <クラス> keyboardType=<値>`。読めなければ `unreadable`) |
| `keyboard-pinched-check` | 探索が `type` / `clearInput` の薄い対象(高さ 14pt 以下)を見つかったで返す回の、キーボードに押さえられた切れ端の判定の材料。測る口で判定には使わない | `type`・`textInput`(入力欄と読めたか)・`keyboardShown`・`keyboard`(キーボードの枠。無ければ `none`)・`frame`・`visible`(容器からキーボードの下を差し引いた枠)・`retryTried` / `startedOnOther` / `liftedModal`(判定を掛けない条件)・`retryBy`(1回だけの閉じ直しを先に使った経路と結果。`moving-list:closed` / `moving-list:not-closed(…)` / `unmoved-rescue:…` / `pinched:not-closed(…)`。使っていなければ省く) |
| `back-fired` | `back()` が実際に撃ったものと判断の材料。測る口で判定には使わない | `fired`(`tap-back-button` = 先に読んだ木の BackButton の中心を押した / `drag` = 左端のドラッグ / `none` = 戻る身振りが無い・ナビゲーションの積みの根の画面に居ると答えが出て撃たなかった)・`backButton`(押した BackButton の枠・押していなければ `none`)・`gate`(in-app の戻る身振りの照会の答え `present` / `absent` / `unknown`。戻るボタンがあって聞かなかった回は `not-asked`)・`stackAtRoot`(根の画面に居るので木の戻るボタンを押さなかった回だけ `true`)・`dragFrom` / `dragTo`(ドラッグのときだけ `x,y`)。ドライバが撃たなかった回(断り・Android 等で記録しない経路)は段ごと無い |
| `type-retype-clear` | type の読み返しが欄を全消去してから全文を打ち直す(in-app)ときの、消去の前後の値。打ち直しの type を撃ったかは `outcome` で分かる。測る口(DR-322) | `before`(消す前の値)・`afterClear`(消した後の値)・`via`(最後に消した側。`in-app` / `xcuitest` = in-app が消さず XCUITest へ回した)・`outcome`(`cleared` / `unverified` = 値を読めない欄(マスク)で検証せずに打った / `residual` = 消し切れず打ち直さなかった / `field-lost` = 消した後の木で欄を引き直せず打ち直さなかった)。値は先頭40文字 |
| `undelivered-retry` | 届けていないと確定した断り(古い参照・切り取り)を受けてステップをやり直した回の断り。やり直しが成功すると失敗文が残らないので、ここにだけ残る。測る口 | `reason`(注記のコード)・`detail`(ブリッジの本文の先頭) |
| `trace-truncated` | 上限を超えた回 | `dropped` |

`durationMs` の内訳として `snapshotMs` / `actionMs` / `waitMs`(Int?)も持つ。StepExecutor が
計測できたステップ(tap/exist 等)だけ非nil で、performCustom 経由(wait/procedure 等)は
durationMs のみ、skip・dry-run 等は3欄とも省略。**欄が無い=未計測であって0ではない**
(guarded 系と同じ規律)。2026-09-09 より前の記録には無い。

**締め切りの妥当性を測る2欄**(2026-09-10 以降): `scheduleDelayMs` = その async タスクを作ってから
**最初の1命令が走るまで**の順番待ち(協調スレッドプールの空き待ち)/ `cpuMs` = その間に
**プロセスが実際に貰えた CPU 時間**(user+sys の増分)。上限は壁時計なので、ホストが飽和していると
「仕事をしていないのに打ち切られた」が起こりうる —— この2欄があると
**「相手が固まっていた」「順番待ちだった」「飽和で進めなかった」**を記録だけで仕分けられる。
**`cpuMs` 単独でハングは判定できない**(ブリッジの応答待ちも CPU 0)。
発端は 2026-09-10 のフル E2E で、20 秒超のステップ 38 件の **99.7%** が
snapshot/action/wait のどれにも計上されない時間だった実測。

**その 99.7% の正体は occlusion-guard の OCR 段だった**(同日に決着)。切り分けに使った欄は4つ:

| 欄 | 意味 | 実測(120 秒で打ち切られたステップ) |
|---|---|---|
| `scheduleDelayMs` | 協調スレッドプールの順番待ち | 全件 0 = 入口は詰まっていない |
| `ioBlockedMs` | stdout/stderr の書き込みでブロックされた時間(プロセス全体) | 全件 0 = 出力経路ではない |
| `stallMs` | 専用 OS スレッドの心拍が遅れたぶん = **プロセス/機械ごと止まっていた時間** | 0 = 機械は止まっていない |
| `poolStallMs` | 協調スレッドプール上の心拍が遅れたぶん | 0 = プールは詰まっていない |
| `guardMs` | occlusion-guard の **Vision OCR 段と FM 照合段**(スクショは actionMs 側) | **所要の 99.7〜99.9%** |
| `ocrMs` | `guardMs` の内訳のうち **OCR 段だけ**(残りが FM 段)。注記 `ocr-budget-exhausted` と併せて読む | 修正後 p50 121 / p90 153 / max 456ms |
| `pacingMs` | ステップの減速(マシン設定 `hostLoadPacing`)で**実際に待った**ミリ秒。**`durationMs` に含まれない**(待ちは計時の前)。無い = 待っていない(設定が無効・CPU が段に届かない・CPU を測れない・画面を変える操作ではないステップ・`hold { }` の押している間・dry-run) | 段の `delayMs` 付近 |

シナリオ単位の集計は `steps.paced`(待ったステップ数)と `steps.pacedMs`(待ちの合計ミリ秒)。
1度も待たなかったシナリオは両方とも欄ごと無い(0 を書かない)。run.json の集計には載せない。

`guardMs > 0` のステップを1プロセス内で並べると、**最初にガードへ入った1ステップだけが
36〜108 秒を払い、以降は 100〜300ms** になる —— 仕事量ではなく**プロセスにつき 1 回の初期化**である
(正体は下の「36〜108 秒の正体」)。入っている対策は ①コンパイルは executor を作った時点で始め、
**別のコンパイル(`compile-ocr`)が走っていればその完了を待ってから読む** ②**モデルが載って実際に読めるまで
近道(OCR)は撃たない**(撃つとステップごとに予算を捨てるだけで、判定は結局 FM が下す)③**諦めた読みが
走っている間は積み増さない** ④載った後の劣化に備え OCR 段に予算
(`RegionText.occlusionBudget` = 1.3 秒 = 置き換える相手である FM 照合の実測下限)を持たせ、
超えたら FM へ落として注記 `ocr-budget-exhausted` を残す(設計は docs/design/visibility-check.md DS-24.2)。
**`ocr-budget-exhausted` の率が上がったら Vision が劣化している**(モデルが載っていない・OS 側の不調)。
**コンパイルが終わっていなければ、近道の直前で終わるまで待つ**。**最初のシナリオを起こす前に
`compile-ocr` の完了を待つ**(run のログに `waited Ns for the OCR model` が出る。その秒数はシナリオの所要に入らない)ので、
ステップ内の待ちは受け皿。待った回は `ocr-compile-waited`(待った時間は `ocrMs` と `guardMs` に入る。**ステップと
シナリオの締め切りからは差し引かれる** = 待ちで赤にならない)、上限(120 秒。正当なコンパイルの実測最大 108 秒
+ 1 割)に達した回は `ocr-compile-capped`(認識器のコンパイルがハングした形。FM に回る)。
待った後も近道を**撃たなかった**回は理由を分けて残す: `ocr-shortcut-not-ready`(コンパイルは終わったが読めない =
Vision が空を返す状態、または上限に達した)/ `ocr-shortcut-busy`(③のゲート = 予算切れで諦めた読みが
まだ走っている。こちらは待たない)。どちらも「FM に訊いた」事実であって失敗ではない。
**OCR が効くはずの薄いテキストで反転したら、まずこの 4 つの有無を見る**(近道が走っていれば `ocrMs > 0`。
OCR を実行プロファイルで切った run にはどれも付かない)。
**ビルドし直した直後の初回 run は、最初のシナリオが始まるまでが延びる**(認識器のコンパイルは実行ファイル
ごと。compile-ocr のコミットを最初のシナリオの前に待つ)。2 回目以降は各シナリオのコンパイル(0.2〜0.3 秒)が最初の
ガードまでに終わるので、ほぼ付かない。

**occlusion-guard の撮り直し(`guard-retaken`)**: 最初の絵の判定(FM の直列化待ち + 推論。先に枠だけで「画面の外」と決めた回があっても、最初の絵の判定として扱う)がステップの
timeout を跨いだまま「見えていない」と出たときだけ、締切を 1 度だけ延ばして**新しいスクリーンショット**で
評価し直す。付くのは**撮り直しで見えていると分かって通った**ステップだけ(2 回目も見えなければ
反転の失敗で、注記は付かない)。ガードの所要はアプリの応答ではなく FM の待ちなので、アサーションの待ち予算から
引かない、という規則(描画が木の更新に数百 ms 遅れる WebView で、1 枚目の古い絵が反転を確定させていた)。
**率が高いなら FM の直列化待ち(`fm.gateWait*`)が膨らんでいる**。timeout 0 のステップは延ばさない。

**36〜108 秒の正体(同日に確定)**: Vision の認識器の実体(Espresso)のコンパイルキャッシュは
**プロセス名と署名 ID ごと**(`~/Library/Caches/<プロセス名>/com.apple.e5rt.e5bundlecache`。SwiftPM の Debug ビルドは ID に
LC_UUID が入るので再ビルドでコールドに戻る。PT-3.33)で、コンパイル
(コールド 20〜45 秒 × 言語集合 2)が**そのプロセスの生存中に終わったときだけ**コミットされる。
シナリオ実行プロセス(1シナリオ=1プロセス)はほぼ終わる前に死んで `.tmp` を残すだけ
(E2E-CMP で完了 1 / 放置 53)なので、**全プロセスが毎回ゼロから払っていた**。対策は
`fleetest-scenarios-<project> compile-ocr` —— run の開始時に**同じプロセス名の待てる子**を背景で 1 本
起こしてコミットさせる(`ScenarioHost.listForRun`。dry-run / MCP では起こさない。親の死を生き延びる
= コミット前に殺さない。機械で同時に 1 本 = `OCRModelCompileLock`)。実測: シナリオ側のコンパイル
22,980ms → 216ms、実 crop の初回読み 21,830ms → 98〜122ms。

**コマンド上限(`FTSync.commandTimeout` = 120 秒)で打ち切られたステップも `durationMs` と `at` を
持つ**(2026-09-09 以降)。打ち切られた側は計時ごと失われるのでホストが測った実測値で、
**内訳の3欄は nil のまま**(外から測れないものを 0 で埋めない)。それ以前の記録では
**いちばん高いステップだけが時間ゼロ**で載り、`scenes[].durationMs` もその分を落としている ——
冷えた1周目の遅さを run 横断で比べるときは、この日を境に扱いが変わることに注意する。

**`command` と `response`**(どちらも省略可。**欄が無い=不明または測っていないのであって 0 でも失敗でもない**):

| キー | 型 | 意味 |
|---|---|---|
| command | String? | DSL のコマンド名(`ScenarioEvent.command`。`tap` / `exist` 等)。description から切り出さずに運ぶ。言えないステップは省略 |
| comment | String? | ソースコメント(意味は §FailedStepRecord の同名欄)。`timeline-cache` の保存形(`trimmedForStorage`)には残さない |
| note | String? | ステップの注記(`fell back to XCUITest` 等の警告。成功のステップが主で、失敗のステップにも付きうる。伏せ字を通した値)。`description` にも `comment` にも連結しない(DR-283)。画面は行の下に子の行(`⚠️ <注記>`)で出し、MCP の応答は説明の後に `(注記)` を付ける。`events/*.ndjson` の step イベントにも同じ名前の欄で載る。注記が無ければキーごと省略(`notes` の rawValue とは別物 = あちらは run 横断の集計用の符号) |
| continuesLine | Bool? | **直前のステップと同じソース行の続き**(コメントのある行で、その行でまだ出ていないコマンド = `select(...).textIs(...)` の `textIs`。1行のループで同じコマンドを繰り返したときは立たない)。画面(実行ログ・レポート・録画のステップ一覧)は、コメントで出すときに成功(`passed`)のこの行を前の行に畳む(決定: ユーザー 2026-12-06)。記録には全部のステップが残る(DR-22)。false は省略 |
| response | ResponseMeasurementRecord? | 応答時間計測(プロファイルの `responseMeasurement: true` の run で、**画面を動かす操作のステップ**だけ。検証・`select`・`findImages`・`waitForSettle`・`performCustom` 経由(launch / back / home / wait 等)は省略)。`StepExecutor` が操作の前に prepare(アプリが `responseQuietMs` の間フレームを出さなくなるまで最長 `responseQuietTimeoutMs` 待ち、最初の入力の記録を構える)、後に collect する。prepare / collect の所要は `actionMs` / `waitMs` に入れない(`durationMs` には入る)。失敗してもステップの結果は変わらない |

`response` の欄:

- **`busyBeforeAction`**(Bool): 操作の前から描画が止まらなかった(prepare の `quiet == false`)。true のとき `firstFrameMs` は出さない
- **`quietWaitMs`**(Int?): 描画の停止を待った時間。prepare が失敗したら省略(iOS はスクリーンショットの比較で静止を待つ)
- **`downTimeMs`**(Int?): ステップの最初の注入の時刻(端末の時計の ms。Android = `SystemClock.uptimeMillis`、iOS = `mach_absolute_time` を ms にした値)。記録どうしを突き合わせるための生の値で、端末を跨いで比べられない
- **`firstFrameMs`**(Int?): **ステップの最初に注入した入力**(スクロール探索のスワイプがあればタップより先のそのスワイプ)から、最初に提示されたフレームまでの遅れ。t1(反応)の確認済みの値ではない。**iOS は run の後に Instruments の記録(端末全体の「画面に出たフレーム」)から入る**(ランナーは注入の時刻だけ返す)。注入の時刻はランナーが XCTest の合成を呼ぶ直前なので、XCTest が入力を端末へ届けるまでの時間を含む
- **`firstFrameMissing`**(String?): `firstFrameMs` が無い理由。`busyBeforeAction`(操作の前から描画が続いていた)/ `noInjectedInput`(ブリッジが入力の注入を記録していない)/ `noFrame`(注入の後にフレームが出なかった)/ `frameHistoryIncomplete`(フレームの履歴が足りず判定できない)/ `noSessionApp`(対象アプリが無い)/ `bridgeError`(prepare / collect が失敗した。未対応のドライバの 501 を含む)。値があるときは省略。ブリッジが知らない理由を返したときも省略する(別の理由に丸めない)。`busyBeforeAction` は「描画が止まらなかった」ときだけで、ブリッジが判定できなかった(`noSessionApp` 等)ときはその理由になる
- `reactionMs` / `readyAfterObservationStartMs` / `observationStartMs`: 常に省略(t1 は画面の差での確認が要る。後者2つは「観測の遅れ」の方式を採らなかったので使わない)
- **t2(操作可能)の欄は、このステップの次の計測ステップが対象を解決した時点で後から入る**(ブリッジが記録した木の履歴を、次のステップが実際に操作した要素で判定する = RM-5「t2(操作可能)= 木の履歴で判定する」)。**次の計測ステップが無い(シナリオの最後の計測ステップ・失敗や中断で終わったシナリオ)ときと、次のステップが対象に着くまでに自分で画面を動かした(スクロール探索・寄せ)ときは判定されず、これらの欄は省略のまま**。結果 JSON への書き込みは `kind: "responseReady"` のイベント(`index` = 宛先のステップの添字・`readyUpdate`)を `ScenarioRecordBuilder` が `timeline[]` の該当ステップへ当てる(ライブの NDJSON(`fleetest api run`)には流さない)
  - **`readyMs`**(Int?): t2。**最初の注入**から、対象が操作可能(解決できる・有効・覆われていない・枠が次のステップの使った枠と等しい)になり、続く次の読みでも保たれた最初の読みの終わりまで
  - **`readyAfterLastInjectionMs`**(Int?): 最後の注入から t2 まで。**`injectionSpanMs`**(Int?): 最初から最後の注入まで。**`injections`**(Int?): 注入の回数(`readyMs` が無いときも、判定されたなら入る)
  - **`readyDecidedBy`**(String?): `tree`(木の条件で決めた。画素の静止は見ていない)
  - **`readyIdentity`**(String?): `locator`(同じ指定で解決した要素までしか照合していない。要素の同一性は比べない)
  - **`observationEndMs`**(Int?): このステップの観測が締まった端末時計の時刻(次の計測ステップの最初の注入・上限の期限・停止)。最初のフレームを探す範囲の終わり(iOS の xctrace の当て込みもこれを上限にする)。観測を取れなかったら無い
  - **`observedReads`**(Int?): 判定の材料になった木の読みの回数(最後の注入より後で読めた回)。t2 の分解能の目安(iOS は1回に数百 ms かかり、ステップの合間の読みはホストの木の取得が主 = 2〜4 回程度)
  - **`readyMissing`**(String?): t2 が無い理由(判定されたときだけ)。`notReadyBeforeNextAction`(条件が揃う前に次の操作が撃たれた)/ `observationTimeout`(`responseObserveMs` で観測が締まり、揃った回が無い)/ `observationTruncated`(記録の上限で途中から記録をやめ、それまでに揃った回が無い)/ `observationLost`(ブリッジに観測が無かった)/ `noTarget`(次のステップにセレクタで解決した要素が無い = 座標の操作等)/ `bridgeError`(観測の取得が失敗した)。観測の終わり方を言えないときは省略(丸めない)
- 判定に使う観測の上限 `responseObserveMs`(既定 10000ms)は `RunTunables`

対象は Android と iOS の実機(Android ブリッジ v106・iOS ブリッジ 193〜)。`api results` の出力キャッシュのパック(`RunRecordPack.trimmedForStorage`)は timeline を `notes` のあるステップの4欄に削るので、`command` / `response` はパック経由では見えない(`scenarios/*.json` の記録には載る)。

---

## デバイスの健全性(`fleetest api results` の `deviceHealth`)

2026-09-27 より、`fleetest api results` の出力の `devices`(`DevicesReport`。実行回数・成功率・
平均sec)は**削除**し、代わりに `deviceHealth: [DeviceHealthRow]` を返す(プロトコル版 27→28)。
**`fleetest results devices`(CLI サブコマンド)と `RunResultsQuery.deviceSummary` は変えていない**
——実行回数・成功率・平均sec を見たいときはこちらを使う。`deviceHealth` は事実の回数と値だけを
並べる(「不健全」「環境要因」等の判定・総合点・分類は置かない)。

| フィールド | 型 | 意味 |
|---|---|---|
| host | String | run.json の `host`(記録の鍵) |
| worker | String | `"<platform>:<デバイス論理名>"` |
| removed | Int | run から外された回数。**`workerAnomalies` の `kind == "degraded"` の件数**(cause の無い古い記録も数える) |
| removedByCause | [String: Int] | `removed` のうち `cause` を持つものだけの内訳(キーは `cause` の値。上表参照) |
| requeued | Int | このデバイスから振り直しに回したシナリオ数(`kind == "requeued"`) |
| preRunExcluded | Int | run 前の点検(blank 判定・Emulator のホストへの経路)で除外した回数(`kind == "preRunExcluded"`) |
| preRunRepaired | Int | run 前の点検(blank 判定・Emulator のホストへの経路)で修復して復帰させた回数(`kind == "preRunRepaired"`) |
| recovered | Int | run 中の回復操作を実行した回数(`kind == "recovered"`) |
| recoveredByKind | [String: Int] | `recovered` のうち `recovery` を持つものだけの内訳 |
| appCrashes | Int | `appCrash` を持つシナリオ記録の数 |
| lastEventAt | String? | 上の事象のうち最新の時刻(run.json / scenarios/\*.json の `startedAt`。イベント自体の時刻は
持たないので run 単位の近似)。一度も起きていなければ省略 |

**数えないもの**: 上の `degraded` / `requeued` / `preRunExcluded` / `preRunRepaired` / `recovered` の5種以外の kind。たとえば `kind == "retryLimit"`(離脱でも振り直しでもない = 最後の失敗記録がそのまま残る)・
`kind == "circuitHeld"`(明示的にレーンを保持 = 離脱していない)・`renderingHeld`(白紙・文字消えを報告したが、レーンを保持した)・`rebootAdvised`(マシンの再起動の案内)。いずれも `run.json` の
`workerAnomalies` には残るが、このスキーマには対応する欄が無いため集計に出てこない
(事実は消えていない。読みたいときは run.json を直接見る)。

**行は「どれか1つでも 0 でない」デバイスだけ**(全部 0 のデバイスは出さない。今の状態はダッシュボードが
モニターの `monitorDevices` から出す)。**`--since` の窓は `fleetest api results` の他の集計と同じ**
(呼び手が既に絞った `runs`/`records` を渡す。`deviceHealth` 自身は日付を見ない)。
**worker 欄の無い記録・host が空の記録は数えない**(古い記録・`--port` 等の非プロファイル経路。どのデバイスか言えない)。

## マシンの健全性(`fleetest api results` の `machineHealth`)

`machineHealth: [MachineHealthRow]`(必須欄。プロトコル版 49→50)。**1行 = 1台の Mac(host)**で、FM・OCR・Vision の
集計期間(`--since` の窓)の事実を並べる(判定・総合点は置かない)。**`--project` では絞らない** —— TestProjects/ の全プロジェクトの
`results/` を同じ窓で走査して数える(機械の健全性はプロジェクトに属さない。他の集計は `--project` のものだけ)。**窓に run.json か scenarios 記録が1つでもある host は、
事象が全部 0 でも出す**(`deviceHealth` と逆)。host 昇順。**欠けている値は 0 で埋めず null**。

| フィールド | 型 | 意味 |
|---|---|---|
| host | String | run.json / 記録の `host`(表示は `machines` で読み替える) |
| runs | Int | 窓内のその host の run.json の数 |
| lastRunAt | String? | その host の run の `startedAt` の最大。run が無ければ null |
| fmDeadRuns | Int | `fmDead` が非空の run の数 |
| lastFMDead | {at, paths, reason?}? | `fmDead` を持つ run のうち `startedAt` 最大のもの(`at` = run.startedAt・`paths` = fmDead・`reason` = fmDeadReason)。無ければ null |
| guarded / guardSkipped / guardStaleFrame | Int? | run.json の同名欄の合計。**どの run も欄を持たなければ null** |
| fm | MachineFMUsage? | scenarios 記録の `fm` の合算。**fm を持つ記録が1つも無ければ null** |
| notes | [String: Int] | 追跡する `StepNote` の rawValue → 出現したステップ数(0 のキーは入れない)。数え方: 記録の `timeline[].notes` に含まれるステップ1つにつき +1 |
| pacedSteps / pacedMs | Int? | 記録の `steps.paced` / `steps.pacedMs` の合計(どれも null なら null) |

`MachineFMUsage`: `scenarios`(fm を持つ記録の数)・`calls` / `failures` / `retries` / `retrySuccesses` / `skipped` / `totalMs` /
`gateWaitTotalMs`(合計)・`maxMs` / `gateWaitMaxMs`(記録ごとの最大)・`lastError`
(`{at, scenarioID, message}`。`firstError` を持つ記録のうち `startedAt` 最大のもの。無ければ null)。

**追跡する注記**(`FTCore.MachineHealthNotes`。`StepNote` の case から作る):
- OCR 群(`MachineHealthNotes.ocr`): `ocr-budget-exhausted` / `ocr-compile-capped` / `ocr-compile-waited` /
  `ocr-shortcut-not-ready` / `ocr-shortcut-busy` / `ocr-read-what-fm-missed` / `fm-read-what-ocr-missed` /
  `fm-empty-transcript-on-ink`
- Vision 群(`MachineHealthNotes.vision`): `vision-anomaly-retried` / `vision-helper-rescued` /
  `vision-helper-unavailable` / `vision-classifier-unavailable` / `check-state-classifier-failed`

ダッシュボードの「マシンの健全性」は、この集計(期間)とモニターの host-metrics(今)を1行にまとめる。

## `fleetest api results` の出力キャッシュ

ダッシュボード(VSCode 拡張)が叩く `fleetest api results` は、集計の入力が変わっていなければ
前回の出力を返す(`<project>/.fleetest/results-cache/api-results.json` と
`api-results-trend-index.json`。E2E-iOS 90 日分 1,092 run・2 万記録で 4.1s → 0.04s。2026-09-01 実測)。
定義元は `Sources/FTCore/ResultsOutputCache.swift`(有効判定・合成)と
`RunResultsStore.scanFingerprint`(入力の指紋)。

- **鍵**: 引数(project / `--since` の文字列 / limit / min-runs)+
  **シナリオソースの指紋**(`ScenarioFolders.directorySignature(scenariosDir:)`。TestProjects の
  `scenarios/` 配下の .swift のパス・mtime・size)+ 実行ファイルの
  mtime・size(ビルドし直せば必ず外れる = 集計や契約を変えたときにキャッシュの版を手で上げる規律に
  頼らない)+ 入力の指紋(**`results/` 側**。`machineHealth` が読む他プロジェクトの `results/` の指紋も名前つきで混ぜる。走査する run ごとに `run.json` と `scenarios/` ディレクトリの
  stat 2回。記録の追加・削除・finish の上書き・rsync 回収はどれもエントリの作成/rename/削除なので
  必ず動く)。**捕まえないのは rename 無しの in-place 書き換えだけ**(記録の規律の外)。
  **進行中の run は存在だけを鍵に入れる**(`scenarios/` の mtime が `run.json` より新しい run =
  finish() の上書きがまだ無い run。中身の stat を鍵に入れると、何かが走っている間はシナリオが
  終わるたびに鍵が変わり一度も命中しない —— 3,687 run のプロジェクトで毎回 15 秒払っていた)。
  だから**進行中 run の途中経過はキャッシュに反映されない**: その run の scenarios はキャッシュが
  作られた時点までのぶんだけ含まれ、完了(run.json の上書き)で鍵が変わってまとめて反映される。
  rsync で回収した run は転送順で「進行中」に見えることがあるが、回収後に中身は変わらないので
  鍵に入れないのと同義で害は無い。
  **シナリオソースの指紋が要る理由(C1)**: `insights` の `retiredScenarios` は結果 DB ではなく
  **ソース**(`definedScenarioClasses(of:)` → `classFileMap` の走査)で「今もあるシナリオか」を
  決めるので、上の「入力の指紋」(results/ の走査)だけではシナリオの削除・改名を検知できず、
  次の run が書かれるまで古い insights を返し続けていた(`--no-cache` と食い違う)
- **`--since 90d` は呼ぶたびに動く**ので鍵に入れず、「前回含めた最古の記録より手前に境界がある」
  条件で厳密に判定する(何も窓から落ちていない = 出力は同一)。落ちていれば計算し直す
- **`--scenario`(trend)は鍵に入れない**。scenarioID → 記録ファイルの索引を別ファイルに持ち、
  ヒット時はそのシナリオのファイルだけ読む(索引は同じ指紋の間だけ有効)
- 保存は1組だけ(引数が変わるたびに書き直す)。`fleetest results …`(人向け CLI)は使わない
- **`--no-cache`** = 読まずに計算する(書き直しは常に行う)。同じ入力で `--no-cache` の出力と
  一致すること(`generatedAt` 以外)が正しさの確認手段
- 書けない環境では毎回計算するだけ(失敗にしない)

### 出力キャッシュが外れたときの再計算そのものを速くする(`RunRecordPack`)

上の出力キャッシュは **run が1本進むだけで外れる**(scanDigest が動く)。外れたときの再計算は
`run.json`/`scenarios/*.json` 全件の opendir/open/decode が所要の大半(E2E-CMP 90 日分・
run 約 5,700・記録約 90,700 件で実測 15〜20 秒)なので、これを run 単位でキャッシュする。
定義元は `Sources/FTCore/RunRecordPack.swift`(パック本体)と
`Sources/FTCore/RunResultsStore.swift` の `scanRunsAndRecords`(scanRuns と
scanRecords(キャップ無し)を1回の走査に畳む。`fleetest api results` の非キャッシュ経路と MCP の `ft_results` が使う ——
2パスに分けると片方が先に書いたパックをもう片方が上書きしてしまう)。

- **置き場所**: `<project>/.fleetest/results-cache/record-packs/<実行ファイルの名前>/<YYYY-MM>/<runID>.json`
  (`results-cache/` の隣。1 run = 1 ファイル。run.json とシナリオ記録を1つに束ねる)。**実行ファイルの名前
  (`fleetest` = CLI / `fleetest-mcp` = MCP。`RunRecordPack.Program`)ごとに分ける** —— 鍵が実行ファイルの素性なので、
  同じ場所だと CLI と MCP が互いのパックを上書きし合い、交互に使うたびに全部を読み直す。素性(更新時刻)で分けると
  ビルドし直すたびに置き場所が増え続けるので名前で分ける。名前で分ける前の置き場所(`record-packs/<YYYY-MM>/`)は
  走査の入口で消す(プロセスごとに1回)
- **中身**: `run.json` の decode 結果(`RunMetaRecord`。読めない/版が対応外なら理由 `MetaSkipReason`)+
  その run の `scenarios/*.json` を decode した記録の配列(ファイル名付き)+
  読み飛ばし件数(decodeFailure / schemaTooNew)。**since/until には依存しない** —— 窓は
  パックを読んだ後に一律に掛ける(パック自体は窓ごとに作り直さない)
- **有効条件**(全部一致。1つでも既定値を置かない): パックの形式版 / 実行ファイルの素性
  (`ResultsOutputCache.executableFingerprint` と同じ形式 —— **型が変わったビルドの書いたパックを
  新しいビルドが読むと、元ファイルにある欄を黙って落とす**ため必須)/ `RunRecordSchema.current` /
  run ごとの stat 鍵(`RunResultsStore` 内部の `runStat(runDir:)` —— **`scanFingerprint` と同じ
  実装を共有する**。別々に stat を取ると「読む集合」とパックの鍵がずれる)。どれか1つでも
  食い違えば読み直して書き直す
- **進行中の run(`scenarios/` の mtime が `run.json` より新しい)はパックを作らない・読まない**
  (出力キャッシュの「進行中は鍵に中身を入れない」と同じ理由 —— 途中経過を束ねても finish() まで
  使われない)。常に直接 decode する
- **シナリオ記録は縮小して格納する**(`RunRecordPack.trimmedForStorage`)。記録のバイト数の
  84% を占めるのが `timeline` で、api results の集計(`RunResultsQuery`)がそこから読むのは
  `notes` だけ(`unsettledStepsInsight`)なので、`notes` を持たないステップは丸ごと落とし、
  残すステップも `index`/`description`/`status`/`notes` の4欄だけに縮める。
  **この縮小記録を使ってよいのは api results の集計だけ** —— `--scenario`(trend)は元記録全体
  (timeline の計時欄も含む)を返す契約なので、`RunResultsStore.fullRecords` が
  対象シナリオぶんだけ元ファイル(`entries.url`)を読み直す(キャッシュ経路の trend 索引と同じ
  「url から読み直す」方式)。**`RunResultsQuery` が timeline から読む欄が増えたら縮小規則も
  直すこと** —— `TimelineNotesOnlyScanTests` がソース走査で検出する
- **窓判定(since/until)の近道**: `startedAt` が `windowKey` と同じ正準形
  ("yyyy-MM-ddTHH:mm:ssZ"・ミリ秒無し)なら文字列比較で済ませ、`ISO8601DateFormatter.date(from:)`
  を呼ばない(`RunResultsStore.windowMatch`/`isCanonicalISO8601Z`。E2E-CMP の run.json 5,700 件で
  実測した所要の主要因だった)。正準形でないときだけ実際に Date へパースする。scanRuns と
  パック経由の run.json 判定はこの1つの実装を共有する(`WindowMatchFastPathTests` が近道と
  実パースの一致を固定)。集計(`RunResultsQuery`)の並べ替えも、正準形の startedAt / finishedAt は ICU を通さずに読む
  (`RunResultsStore.canonicalISO8601ZDate`。表で覚えた後に使う。E2E-CMP の非キャッシュ集計が 9.4 → 6.5 秒)
- **書き込みは atomic**(temp 作成 + rename)。**読み込み失敗(壊れている・無効)は黙って
  直接読みへ倒す**(誤った結果を返すより遅い方がよい)
- **掃除**: 対応する run ディレクトリが無くなったパックは `scanRunsAndRecords` のついでに掃く
  (`RunRecordPack.sweepOrphans`。デコードはせず opendir 経由の存在確認だけ)。月ディレクトリ自体が
  無い(月単位に手で消した間引き。§git での扱い参照)場合はパックの月ごと削除、
  月はあるが個々の run ディレクトリが無い場合はその run のパックだけ削除する。
  **保持容量の掃除(`RetentionSweeper`)は run.json/scenarios/ 自体を消さない**
  (消すのは recordings/ 等 —— docs 上部の §保持容量)ので、通常の掃除経路ではパックが孤児化
  しない。孤児化するのは上記の月単位の間引きのような手動操作のときだけ
- 適用範囲は `fleetest api results` の非キャッシュ経路と MCP の `ft_results`(どちらも `scanRunsAndRecords`)だけ。
  素の `scanRuns`/`scanRecords`(LPT 等の他の呼び手)は変えていない
  (パック無し・従来どおりの全件直接デコード)
- **MCP の `ft_results` はディスクのパック(`fleetest-mcp` の置き場所)と、同じ縮小記録のメモリの控えの両方を使う**
  (`RunRecordMemo`。`scanRunsAndRecords(packCacheDir:executableKey:memo:)`)。パックは**起動して初めて引く回**を速くする
  (無いと起動のたびに 90 日ぶんの全ファイルを解読し直す)。**パックの鍵はサーバの起動時に1回だけ決める**
  (`MCPResultsRequest.packExecutableKey`。呼ぶたびにディスクの実行ファイルを見ると、ビルドで差し替わった後も動き続ける
  古いプロセスが新しいビルドの鍵で古い型の記録を書く)。メモは同じプロセスの同じ型が書いて読むので素性の鍵が要らず、
  鍵は run の stat だけ。持つのは最後の走査で見た run だけ(プロジェクトごと)。
  プロセスの常駐メモリ(RSS)は変更前と同じ水準(どちらも約 2.4GB。1回目の全件デコードの山で決まる)。
  trend だけは CLI と同じく元ファイルを読み直す(`RunResultsStore.fullRecords`)
- 確認方法は出力キャッシュと同じ: `--no-cache` の出力(パックを作る回・パックから読む回のどちらも)
  と一致すること(`generatedAt` 以外。`--scenario` の trend は timeline を含めて一致すること)

### 他プロジェクトの machineHealth の部分結果(`MachineHealthPartialCache`)

`machineHealth` は `--project` で絞らないので、出力キャッシュが外れるたびに**他の全プロジェクトの束まで**
decode していた(E2E-Android の再計算 8.0 秒の大半。他の 18 プロジェクトの束 約 1.8 万)。他プロジェクトは
machineHealth の行しか要らないので、**プロジェクトごとの行**を置いて、そのプロジェクトの入力が変わったときだけ数え直す
(定義元は `Sources/FTCore/MachineHealthPartialCache.swift`)。同じ条件で 8.0 → 2.1 秒(18/18 が部分結果から。
残りはこのプロジェクト自身の束と指紋)。

- **置き場所**: `<other>/.fleetest/results-cache/machine-health-<since の引数の SHA-256>.json`(since の引数ごとに1つ =
  ダッシュボードの `16h` と CLI の `90d` が交互に呼んでも互いを追い出さない。ダッシュボードの期間は 12 通りなので
  1プロジェクトに最大その数・1つ数 KB)。名前を引数そのものにしないのは、長い `--since` でファイル名の上限を超えて
  黙って書けなくなるため。**窓に run も記録も無いプロジェクトには書かない**(読むものが無い・`.fleetest/` を作らない)
- **有効条件**: 出力キャッシュと**同じ式**(`ResultsOutputCache.validate` の欄ごとの版を共有)。鍵 = since の引数 +
  実行ファイルの素性・指紋 = そのプロジェクトの `scanFingerprint`(出力キャッシュの scanDigest に混ぜている値と同じ)・
  窓 = `cachedSinceKey <= requestedSinceKey <= oldestIncludedStartedAt`。進行中の run の扱いも同じ
- **合わせ方**: `RunResultsQuery.mergedMachineHealth`。和・最大・最新(`>` = 同時刻は先の側)なので、**このプロジェクト →
  他プロジェクトの列挙順**で渡せば、全プロジェクトを連結してまとめて数えた結果と一致する(`MachineHealthMergeTests` が
  乱数のデータ 200 通りで固定)。出力キャッシュの `oldestIncludedStartedAt` は各部分結果の最古も含める
- **`--no-cache` は部分結果も読まない**(書き直しは行う)。確認方法は同じ = `--no-cache` の出力と一致すること

## `--failed` の記録(`.fleetest/last-results/`)

`<project>/<profile>/<ID>` に `passed` / `failed`(`FTCore.LastResultsStore`。profile 無しの run は `_no-profile`)。バリアントのある run は
**単位ごとの記録を `<profile>/variants/<variant>/<ID>` に置き**(1行目 = `passed` / `failed`・2行目 = run の ID。**run の ID が分かるときだけ**書く)、**ID の記録はそのプロファイルの
宣言(run.json の `variants`)のバリアントの単位の記録から集約して作り直す**(1つでも `failed` なら `failed`。単位を書くたびに)。
同じ run の中で同じ単位を複数の端末が書いたとき(`--broadcast`)は `failed` を優先し、後の `passed` で上書きしない(run の ID で見分ける)。
`variants/` はディレクトリなので、ID の記録を読む側(拡張の `lastResults.ts`)はファイルだけを読む。`variants` を消したプロファイルは ID の記録が
今まで通り上書きされ、`variants/` の下は残っても読まない。バリアントの無い run は今のまま(`<profile>/<ID>` に `passed` / `failed` だけ)。
**ID の記録は必ず rename で置き換える** —— 拡張はプロファイルのディレクトリの更新時刻が同じなら前回の読みを使い回すので、その場で上書きした変更は映らない。

## git での扱い

**`results/` は .gitignore**(録画に画面の文字が写るため。`ProjectScaffold.ensureGitignore`)なので、結果は git では合流しない。
ただし **1 run = 1 ディレクトリ・1 シナリオ実行 = 1 ファイルの追加専用レイアウト**なので、**`run --runner` でディスパッチした run の結果は rsync で自動回収される**(RR-15)。
それ以外のマシン・ブランチの結果を手で取り込む(`results/runs/` の月ディレクトリを混ぜる)ときにパスが衝突しない(runID の乱数 8hex(2^32)で
同じパスに二人が書くことがない。旧形式はマシン名+乱数 4hex で同じ性質。`results/` を git 管理にしていた当時の
2ブランチ同時実行→マージでコンフリクト0の確認がある)。

- **上書きされるのは `run.json` の1回だけ**(実行完了時に `finishedAt` と集計を追記)。
  `scenarios/*.json` は追加専用 —— 同一 run 内の再実行は `~2` 連番で足す(振り直しで消した
  番号は**欠番のまま**。`--broadcast` では別のデバイスが同じ ID を同時に書くので、詰めると次の
  書き込みが残っている番号を上書きする)
- **間引き**は月ディレクトリごと(`rm -r '<project>/results/runs/2026-07'`)。月単位以外の部分削除はしない
- `reportPath` が指す Markdown レポート・PNG も gitignore なので他マシンからは開けない。
  失敗調査の一次情報は `failedSteps` / `errorLogs`(このページの欄)にする


### 描画の状態の手当て

シナリオの間に `screen-blank` / `screen-textless` の注記が出たレーンの扱い。**事実だけ**を残し、環境かアプリかの分類は記録しない。

- **切り離し**: 同じプラットフォームに他のレーンが居れば、シナリオの終わりでそのレーンを離脱させ(結果は捨てて振り直し。緑で終わった回も画素で確かめられていない検証を含むので捨てる)、残りのレーンへ回す。`requeued`/`degraded` の cause は `rendering`。振り直しの上限は他の離脱と同じで、上限の回は失敗として記録する
- **切り離さない**: ①他のレーンが居ない(全レーンが同時にその状態でも全滅させない) ②同じシナリオが別のレーンでも同じ状態を報告した(アプリ側の事実として結果を残す)。どちらも `renderingHeld`。broadcast の run は切り離さない
- **回復**: 離脱したデバイスへ、revive の前(テストしていない間)に既存の修復を1回撃つ(`recovered` + `recovery`。凍結の回復と同じ関数)。**1台につきマシンの1回の起動に1回**(`.fleetest/screen-recovery-<デバイス鍵>.json`。マシンの起動時刻より古い記録は数え直す = マシンの再起動で自然に消える)。実機は対象外(再起動も切り離しもしない)
- **効いたかの測定**: 回復の直後に OS 側の絵が全面一様でないことを確かめる。戻らなければ、または同じ状態を再び見つけたら撃たずに `rebootAdvised` を残す。アプリの白紙・文字消えそのものが消えたかは次の検出が決める
- **run の前**: 描画の状態が公表されたまま残る Simulator / Emulator は、使う前に同じ手順で1回回復する。戻らなかった台は使わず run を続ける(全台がそうなら使う)。撃った後の台は印が残っていても今の絵が描けていれば使い、印だけ消して案内は残す(消すのは緑の確かめかマシンの再起動。文字消えは絵で測れないのでこちらに入る)。回復の途中で消えたデバイスは `preRunExcluded`(cause `deviceGone`)で、回復済みとも案内とも記録しない。`preRunRepaired` は撃った段を `recovery` に持つ。`preRunExcluded`(reason「restarting the device did not bring the screen back」)と `rebootAdvised`
- **案内**: 戻らなかった台は `.fleetest/screen-unrecovered-<デバイス鍵>.json` に公表され(マシンの再起動かそのデバイスの緑の確かめで消える)、モニターの `devices[].rebootAdvised` で配られて拡張が上部に1行出す(クリックで閉じられる。閉じた台は、戻ったと観測した後にまた戻らなくなるまで出さない)。run の最後のログにも1行出る(この run のレーンに居なかった台は「前の run から残っている」と分けて言う)
