# 性能: 実測の記録

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 記録 | 個別の実測(ブラウザ DOM・実機 iOS の tap・xcuitest のスクロール探索)とドライバ改良の A/B 再計測・表示設定と devicectl / simctl の所要・シナリオ1本あたりの固定費の内訳ほか(PT-9〜20) | 過去の実測を確かめるとき | 調整ノブと現在の既定(→ [guide.md](guide.md)) |

現在の仕様ではない。日付はその時点のもの。

## PT-9 ブラウザ DOM の snapshot が 9.5 秒だった(2026-08-14)

**凍った背面タブに評価と同じ締切を払っていた。** Chrome は背面タブの JS を止めるので、
その相手は**待っても絶対に答えない**。にもかかわらず候補ごとに 3 秒(`evaluateTimeout`)を
使い切っており、上限3候補で最悪 9 秒を捨てていた。

実測(同一ページ・同一端末・DOM の on/off を交互に3ブロック × 各5回。
Android はセッション内で劣化するのでドリフトを相殺する並べ方にした):

| | 修正前 | 修正後 |
|---|---|---|
| DOM オン | **中央値 9481ms** | **中央値 1430ms** |
| DOM オフ(a11y のみ) | 126ms | 126ms |

**直し方は「生死の判定を評価から分ける」だけ**。`1+1` を `livenessTimeout`(0.4 秒)で撃ち、
答えたタブにだけ本命の JS を撃つ。タブごとの実測は **生きている1つが 11ms・
凍った 18 個が 3005ms** で、生死の判定に 3 秒は要らない。

**残る 1.3 秒の内訳は未測定**(adb forward の張り直し・`/json`・WebSocket 接続・
生死の1往復)。測る前に切らない。

## PT-10 実機 iOS の tap の内訳と起動時注入(2026-10-21 実測・iPhone SE3 / iOS 26.6.2)

**XCUITest の1操作の往復**(ホストから USB 経由・各30回の中央値・ランナーを起動し直した直後):
`/status` 5.8ms・`/snapshot` 54.6ms・**`/tap` 415.0ms**。所要のほとんどは tap。
起動から1時間44分たったランナーでは tap 476.6ms・snapshot 64.2ms(1回の観測。プロセスの寿命との関係は未確認)。

**tap の直接合成**(`XCSynthesizedEventRecord` を `eventSynthesizer` で送る。`XCUICoordinate.tap()` を経由しない):
接触 0.05s で 295.4ms(−29%)・**0.01s で 243.6ms(−41%)**。接触時間を 40ms 縮めると 52ms 縮むので、
残りの約 230ms は合成の往復そのもの(デーモン側の固定費。ツールからは削れない)。**採用は 0.05s**。
0.01s の接触は SwiftUI・Compose Multiplatform・Flutter・React Native の4 SUT すべてでボタンの押下と画面遷移として
拾われたが、**実機の SwiftUI の `Toggle`(UISwitch)を反転させない回があった**(E2E-iOS の `画像で要素を探す.S0010` を
XCUITest で各6回: 0.01s で SE3 4/6・iPhone 13 5/6 が赤 → 0.05s で両機 6/6 緑。`coordinate.tap()` に戻すと SE3 6/6 緑。
Simulator の E2E は in-app で回るのでこの経路を通らず、実機を回すまで出なかった)。下の v200・v204 の正味は 0.01s での値。
**直接合成は XCTest の割り込み監視を通らない** —— 写真の権限アラートの「許可しない」の座標へ撃つと、
`coordinate.tap()` は 422 で触れないのに対し、直接合成(既存の `/doubletap` を含む)は 200 でボタンを押した
(Simulator で実測)。直接合成の送る口ではシステムアラートを自分で確かめる(`SystemAlertProbe`)。
**採用した形の正味**(同じビルドを環境変数で切り替え、ランナーを毎回起動し直し、他の SUT を止めた同じ状態で ABAB):
- v200(直接合成 + アラートの確認。向きは `app.frame`): `coordinate.tap()` 411.7 / 413.4ms → 363.5 / 366.5ms(−11.5%)。
  ハンドラの中の内訳(SE3・12回): アラートの確認 100〜130ms(1回目。続けて撃つと 2回目は 60〜80ms = quiescence を飛ばしても
  変わらない)・`app.frame` 20〜45ms・`app.state` 0ms(取得済みの値)・`XCUIDevice.orientation` 1〜5ms・合成 約 190ms。
  **アラートの確認は `coordinate.tap()` の中の割り込みの確認と同じ仕事なので、直接合成で浮いた分の大半はここで払い直している**
- v204(向きは非公開の `interfaceOrientation`・操作の前の待ちを両方の経路に足した形): `coordinate.tap()` 448.4 / 458.8ms →
  377.8 / 379.4ms(−16〜17%)。**main(v199)の tap 412ms に対する正味は約 −8%**(操作の前の待ちの分だけ両方が重くなった)

**直接合成の座標は主画面の本来の向き(portrait)**: `XCSynthesizedEventRecord` の `interfaceOrientation` を
どの値にしても点は回らない(横向きの木の座標をそのまま送ると1〜4のどれでも外れた)。木の座標をアプリの
インターフェースの向き(XCUIApplication の非公開 `interfaceOrientation`)で portrait へ回してから送る
(`CoordinatePinch.nativePoint(_:interface:)`。landscapeRight = (幅 − y, x) を非対称な的で確かめた。
landscapeLeft・upsideDown の式は対称性からで未実測 = /rotate はデバイスを landscapeLeft にしか回さない)。
それまで横向きの doubleTap・長押し・ピンチ・`gesture` は点がずれていたことになる(main では再現していない)。
**計測の罠**: 他の SUT を起動したまま背面に残すと tap が約 45ms 遅くなり(v200 が 409.9ms)、差が消えて見えた。
A/B は端末の状態を揃えてから測る。

**実機の起動時注入は成立する**: 開発署名(`get-task-allow`)の SUT に、**同じチームの証明書で署名した dylib** を
`devicectl device copy to --domain-type appDataContainer` でアプリのデータコンテナ(`tmp/`)へ置き、
`devicectl device process launch --environment-variables '{"DYLD_INSERT_LIBRARIES":"<コンテナの絶対パス>/tmp/<dylib>"}'`
で起動すると、constructor が走ってマーカーを書いた(書いた pid = 動いているアプリの pid)。環境変数なしの起動では書かれない(陰性対照)。
**アプリのビルドし直しも再署名も要らない**。コンテナの絶対パスは `device copy to --json-output` の `destination` から得られる。
**本実装済み(2026-10-22・開発署名のアプリのみ)**: inapp-boost モードを実機でも選べる(
docs/design/ の該当節)。署名は `InAppCodeSign`・配置と起動は `InAppLauncher` の physical 経路・到達は
XCUITest 実機と同じ `IOSDeviceTransport`。プロセス内のタッチ合成も実機で効くことを SE3 で確認(タップ・ジェスチャ・型入力)。

## PT-11 xcuitest のスクロール探索スループット(2026-08-08 実測・未着手の較正候補)

E2E の 07 S0060(scrollFrame 指定で #row_40 到達 + 行タップ3回)の実測:
**CMP 25.5s / Flutter 38.6s / RN 56.2s(±0.2, n=3)/ SwiftUI 72.0s**。
RN 固有ではなく xcuitest モード一般の構造で、内訳は「1周(スワイプ+整定+snapshot)≈2s ×
周回数」。周回数は 移動距離 ÷ 刻み(容器×マージン 0.2/0.2 ≈ 0.6 掛け)で決まる。

較正候補(どちらもグローバルノブ = **全 SUT の実測を添えてからでないと回さない**):
1. scrollFrame の刻みマージンを 0.2/0.2 → 0.15/0.15(1周の移動 +17%)。飛び越しは
   travelCeiling の自己補正が受けるが、見切れ発見率が上がる(= clipRecoveryJump の
   出番が増える)ため相殺量は要実測
2. 探索周回の settle を「木の署名が動いた周だけ」二段待ちにする(現在は毎周)

なお 2026-08-08 の飛び越しフレーク3レバー(横逆走査・clipRecoveryJump・弾切れ時逆走査)は
失敗経路の追加であり、上の正常系スループットには影響しない(S0060 は前後とも 56s)。

## PT-12 ドライバ改良の効果の A/B 再計測(2026-07-21)


実施日: 2026-07-21 / 対象: main(PR #1 マージ後の HEAD)

### 目的

Appium 比較 PoC 由来のドライバ改良(PR #1)が main 上で期待どおりの効果を出しているかを、
マージ後のバイナリで再計測して確認する。

### 計測条件

- 専用シミュレータ iPhone 17 Pro(iOS 27.0 / 24A5390f)を新規作成・単独使用
  (フリート6台は起動中だがアイドル。負荷は全系統に等しく乗る)
- シナリオ4本(タブナビ25step・カート追加15step・検索絞り込み8step・ログイン3テスト29step)
- 各系統 warmup 1 + 計測 2。計測は wall(ハーネス側)と step NDJSON(FT_EVENT_LOG_PATH)
- **全36ラン失敗ゼロ**・計測ばらつき ±0.3s 以内
- 改良オフ側は `FT_NO_FAST_LAUNCH=1`(fast launch 無効)で同一バイナリ内 A/B

### 結果1: シナリオ全体(wall 中央値・秒)

| シナリオ | inapp-boost | xcuitest(改良on=既定) | xcuitest(改良off) | 改良効果 |
| タブナビ | 7.5 | **11.5** | 13.3 | **−14%** |
| カート追加 | 7.2 | **9.6** | 11.3 | **−15%** |
| 検索絞り込み | 4.5 | **6.8** | 8.6 | **−21%** |
| ログイン(launch×3) | 15.2 | **23.5** | 28.6 | **−18%** |

- xcuitest の改良効果(fast launch)は同一バイナリ A/B で **−14〜21%** を再現
- inapp-boost モードのログイン 15.2s は改良前ベースライン(bench-6: 18.9s)比 **−20%**
  (inapp type の Compose 対応の効果。同一ランタイム・専用シミュレータ条件)

### 結果2: 操作単位(step 中央値・ms)

| 操作 | inapp-boost | xcuitest(改良on) | xcuitest(改良off) |
| launch(アプリ再起動) | 2,480 | **3,467** | 5,208(fast launch で −33%) |
| type | **266**(in-app 直接挿入) | 1,176 | 1,172 |
| tap | 126 | 406 | 416 |
| exist | 6 | 36 | 36 |

- **inapp-boost モードの type 266ms** = inapp の Compose 対応が main で機能している実証
  (従来は XCUITest attach 経由で 1.0〜1.3s だった)
- tap/exist は改良対象外のため on/off で一致(計測系の公平性の傍証)

### 判定

**マージされた改良は main 上で期待どおり機能・効果を再現している。**

| 改良項目 | 期待(改良ブランチでの実測) | 検証結果 |
|---|---|---|
| fast launch 既定化 | シナリオ −14〜19% | ✅ −14〜21% |
| inapp type の Compose 対応 | ログイン系 −19%・type 約1/4 | ✅ −20%・266ms |
| 安定性 | 失敗ゼロ | ✅ 36/36 成功 |

### 再現手順

```bash
# 専用シミュレータ+verify 用の実行プロファイル(runs/ios-verify-xcuitest.json 等)を用意して
FT_EVENT_LOG_PATH=<file> fleetest run --project sut-ec-mobile \
  --profile <ios-verify-xcuitest|ios-verify-inapp-boost> --scenario <シナリオ> --skip-build
# 改良オフ側: FT_NO_FAST_LAUNCH=1 を前置
```

計測口の詳細は PT-4、改良の経緯・不採用判断は同 PT-6/PT-7 と
`poc/appium-driver-benchmark` ブランチの docs/poc-appium-benchmark.md を参照。

## PT-13 端末の表示設定と、iOS Simulator での devicectl と simctl の所要(2026-11-22 実測)

確認環境: macOS 27.2.1・Xcode 27.2・M2 Ultra・iOS Simulator(iPhone 17・iOS 27.2 のランタイム)・iOS 実機 SE3(iOS 26.6.2・USB)・
Android Emulator(API 37)・Pixel 4a(API 33・USB)。**静かな機械で1台ずつ**(他の run・負荷なし)。5回(一部3回)の値。

**Xcode 27.2 の `devicectl` は iOS Simulator にも使え、同じ操作の `simctl` より約3倍速い。** 並列の run(E2E)の最中は未計測。8台へ同時に呼んだときは下の追試(`devicectl` はほとんど伸びない)。

| 操作(Simulator) | simctl | devicectl |
|---|---|---|
| 外観 + 文字サイズの設定 | 1.3 秒(`ui appearance` と `ui content_size` が各 0.6。同じ値でも 0.55。起動直後の1回目は 6.2) | 0.2〜0.3 秒(`device settings appearance` の1コマンド) |
| 外観の読み取り | 0.5 秒(`ui appearance`) | 0.26 秒(`device info appearance`) |
| 入っているアプリの一覧 | 0.5〜0.6 秒(`listapps`。初回 2.1) | 0.16〜0.21 秒(`device info apps`。初回 0.59) |
| プロセスの一覧 | 0.7〜0.9 秒(`spawn launchctl list`) | 0.26〜0.29 秒(`device info processes`) |
| スクリーンショット | 0.82〜0.89 秒(`io screenshot`) | 0.53〜0.55 秒(`device capture screenshot`) |
| URL を開く | 0.6〜0.9 秒(`openurl`。1回 3.1) | 0.19〜0.32 秒(`device process openURL`) |
| 向きの読み取り | — | 0.15 秒(`device orientation get`。初回 0.46) |
| データコンテナの場所 | 0.6〜0.9 秒(`get_app_container`) | (対応する口なし) |
| アプリを止める | 0.47〜0.61 秒(`terminate`) | `device process terminate` は pid が要る(一覧と合わせると差が無い) |

表示設定(外観・文字サイズ)の実地:

- iOS の実機・Simulator とも `devicectl device settings appearance --device <udid> --mode <light|dark> --text-size <段階名>` で、
  前面のアプリがその場で反映した。実機 SE3 は 0.27〜0.32 秒。
- iOS で accessibility の段階(`accessibility-large` 等)を設定するには `--larger-accessibility-sizes on` が要る。無いと
  「Enable Larger Accessibility Sizes on the device before setting an accessibility text size」(CoreDeviceError 21063)で失敗する。
  同じコマンドで `--larger-accessibility-sizes on --text-size accessibility-large` を渡すと 0.31 秒で効いた(SE3)。
- `devicectl device settings appearance` のヘルプは対応の条件を「(if supported)」としか書かない。効く最低の iOS の版は不明。
- Liquid Glass の項目は版で変わる: SE3(iOS 26.6.2)は「Clear / Tinted Liquid Glass」の2種類、Simulator(iOS 27.2)は
  「Liquid Glass」1種類と不透明度(50%)。
- Android は `cmd uimode night yes|no` と `settings put system font_scale <倍率>` の2つで、Emulator 0.08〜0.16 秒・
  Pixel 4a 0.15〜0.30 秒。Android 13(Pixel 4a)でも `font_scale 2.0` が効いた(設定画面の上限は 1.3)。
  `am get-config` の構成の文字列には倍率が出ない(画面で確かめた)。

同時に呼んだとき(2026-11-22 追試。同じ機械・iPhone 18 Pro の Simulator 8台・iOS 27.2・ブリッジなし。8台へ同じ操作を同時に撃つのを
5ラウンド。1台あたりの所要の中央値 / 最大):

| 条件 | devicectl 読み取り | devicectl 設定 | simctl ui 読み取り | simctl ui 設定(外観 + 文字サイズ) |
|---|---|---|---|---|
| モニター停止(`monitor pause`) | 0.27 / 0.34 | 0.39〜0.46 / 0.67 | 3.63 / 3.80 | 1.60〜4.43 / 5.39 |
| モニターが8台を配信中(load average 約 500) | 0.97 / 2.08 | 0.45〜0.65 / 1.42 | 8.71 / 21.83 | 17〜20 / 31.94 |
| 実機 SE3 + Simulator 8台を同時(モニター停止) | 0.22 / 1.20 | 0.57〜0.72 / 1.44 | — | — |

- **`devicectl` は同時に呼んでもほとんど伸びない。`simctl ui` は同時に呼ぶと桁で伸びる**(1台 0.5〜0.6 秒 → 8台同時で数秒〜30 秒)。
- 同時に設定した直後に `simctl ui` で読み返すと、4回とも8台すべて設定どおり(`devicectl` が反映を待たずに返っているのではない)。
- 繰り返し切り替えても PosterBoard の落ちた記録(.ips)は 0 件。
- `devicectl` の `--timeout` は整数の秒だけ(0.1 などは「invalid」で終了コード 64)。
- `devicectl` を途中で強制終了した場合: 要求が届く前(0.03・0.08 秒)なら反映されず、届いた後(0.15 秒)なら止めた時点で反映済み。
  3 秒後に遅れて反映されることは無かった。
- CoreDevice が詰まった状態は人工的に起こせなかった(過去の記録では SE3 で 60〜170 秒応答しなかった = MN-50.4 の周辺)。
- 並列の run(E2E)の最中には測っていない。上の「モニターが8台を配信中」は、負荷の高い状態の代わりとして読む。

`simctl` を `devicectl` に置き換える候補(2026-11-22 時点で未着手。並列の run の最中の計測が先。8台同時の単独の計測では `devicectl` は伸びなかった):

- 速くする余地がある経路: DSL の `openURL` / `launchApp(url:)` の Simulator 側(実機は既に `devicectl`)・凍結の監視
  (`DisplayFreezeWatch`)とモニターのブリッジの無い Simulator の撮影(`io screenshot`)・アプリの生死の照会
  (`SimulatorAppProcess` の `launchctl list`。失敗の切り分けと回復の経路)・`ft_list_apps`(`listapps`)。
- 置き換えても速くならない経路: 起動・起動前の検査は既に CoreSimulator を直接呼んでいる(`simctl get_app_container` 703ms → ほぼ 0ms。
  launch の内訳は PT-3)。止める操作は pid が要るので差が無い。
- 撮影は `SimulatorActiveDisplay` が画面の選択(iPhone Duo の複数の画面)を `simctl io` の引数で渡しているので、`devicectl` で同じ
  選択ができるかを先に確かめる。

**追試(2026-12-03。M2 Ultra・Xcode 27.2・iPhone 18 Pro の Simulator・iOS 27.2・モニター停止・回帰の直後で load 7〜26)**。
同じ台へ置き換え前と置き換え先を**交互に**撃ち(1回目は捨てる)、1台 = 10 回ずつ / 7台同時 = 各台 6 回ずつ(計 42)。中央値(7台同時は p90・最大も):

| 操作 | 置き換え前 | 置き換え先 | 1台 | 7台同時 |
|---|---|---|---|---|
| 撮影 | `simctl io screenshot` | `devicectl device capture screenshot --destination` | 0.75 → 0.47 | 0.83 / 0.89 / 0.94 → 0.50 / 0.53 / 0.53 |
| アプリの生死 | `simctl spawn launchctl list` | Mac の `ps -axo pid=,comm=`(パスに udid と `.app/`) | 0.66 → 0.18 | 0.78 / 0.81 / 0.84 → 0.28 / 0.30 / 0.30 |
| インストール済みか | `simctl get_app_container` | `devicectl device info apps --include-all-apps --bundle-id` | 0.49 → 0.14 | 0.57 / 0.58 / 0.62 → 0.16 / 0.17 / 0.17 |
| アプリの一覧 | `simctl listapps` | `devicectl device info apps` | 0.48 → 0.14 | — |
| in-app 注入の起動(コマンド) | `simctl launch --terminate-running-process`(`SIMCTL_CHILD_*`) | `devicectl device process launch --terminate-existing -e <JSON>` | 0.58 → 0.23 | 1.05 / 1.24 / 1.35 → 0.54 / 0.64 / 0.72 |
| 同上(撃ってから `/status` が ready まで) | | | 2.68 → 2.35 | 3.31 → 2.81 |
| URL を開く | `simctl openurl` | `devicectl device process openURL` | 0.45 → 0.14 | 0.57 / 0.60 / 1.00 → 0.18 / 0.19 / 0.20 |

- **`devicectl` の注入起動は Simulator で効く**: `-e` の JSON で渡した `DYLD_INSERT_LIBRARIES` / `FT_PORT` / `FT_OWNER_REPO` が届き、
  in-app ブリッジが ready・`ownerRepo` も一致した(42 回すべて)。
- **Simulator に対する `devicectl device info processes` は使えない**: Mac 全体の pid だけ(名前・実行ファイル無し。約 3,900 件)を返し、
  どのアプリが生きているかを言えない(所要も `launchctl list` と同等)。上の表(11/22)の 0.27 秒は所要だけで中身を見ていなかった。
  生死の置き換え先は Mac の `ps`(Simulator のアプリは Mac のプロセス)。止める操作の pid もここからは取れない。
- **`devicectl list devices` は Simulator を全部は返さない**(`simctl` の 30 台に対し、実機を含めて 26 件)。一覧は置き換えない。
- 置き換え前の「起動・起動前の検査は既に CoreSimulator を直接呼んでいる」は**シナリオの子では成り立たない**: サンドボックスの子は
  `FT_SIMULATOR_CONTROL=simctl`(`ScenarioHost+Sandbox`)で直叩きを止め、broker が親で `xcrun simctl` を起こす。
  inapp-boost モードの子は起動のたびに注入起動(`InAppLauncher`)を1回払う。xcuitest モード(と inapp-boost で別のアプリを駆る分岐)の子は、
  高速起動(`FastLaunchDriver`)に加えて起動前のインストール確認(`LaunchPreflightDriver`。子のプロセスの中でしか覚えない)を
  シナリオごとに1回払う(コード上。inapp-boost の run で `get_app_container` が子から出ないことは下の陽性対照で確かめた)。
- `devicectl device info apps --bundle-id <bid> --json-output -` は、入っていれば `result.apps` が1件・入っていなければ0件で、どちらも exit 0。
  **`--include-all-apps` が無いと開発者が入れたアプリしか返さない**(設定 `com.apple.Preferences`・Safari が0件 = 「入っていない」と誤る。
  2回目のレビューで見つかった)。置き換えには `--include-all-apps` を付ける。付けても所要は同じ(1台・load 10・交互に10回の中央値:
  `simctl get_app_container` 0.54 / `--include-all-apps` 付き 0.14 / 無し 0.14)。
- devicectl が知らない Simulator を指定すると、`launch` も `capture screenshot` も exit 1 で
  `ERROR: The specified device was not found. … (com.apple.dt.CoreDeviceError error 1000 (0x3E8))`。知らないのは一度も起動していない
  既定の Simulator 8台(全部 Shutdown)で、起動中の台は全部載っていた。
- **空の環境変数 `--environment-variables '{}'` は断られる**(exit 64・`Unable to decode environment variables`)。渡す変数が無い起動
  (xcuitest モードの高速起動)は欄ごと省く。置き換えた版で xcuitest モードを回したとき4本すべてがこれで赤になり、省く形にして
  4/4 → 3/3 が緑。子から `devicectl device process launch … --terminate-existing <bid> -q` が5回・`info apps --bundle-id` が2回出て(この時点では `--include-all-apps` 無し)、
  子からの `simctl launch` / `get_app_container` は出なかった(`pgrep` を休まず回した陽性対照。`get_app_container` は親の供給時の分だけ)。
  起動のコマンドの所要(結果の `actionMs`)は 1台ずつ・負荷なしで 0.17〜0.21 秒。
- **回帰(2026-12-03 14:17。全マシン・`--ios-xcuitest` 付き・iOS の起動 約1,000回)での効果と、戻したもの**:
  - 起動のコマンドの所要(結果の `actionMs`・全マシンの中央値 / p90)。置き換え前の回帰3回(12/2 23:12・12/3 10:42・12:59)と比べて:
    inapp-boost 0.79〜0.88 / 1.09〜1.17 → 0.38 / 0.45、xcuitest 0.73 / 1.05 → 0.36 / 0.45。
    launchApp 全体(起動後の準備の待ちを含む)は inapp-boost 3.11〜3.51 → 3.00、xcuitest 3.94 → 3.21(xcuitest の比較元は1回)。
  - 回帰全体の所要は縮まなかった(段2 1,863 秒。`--ios-xcuitest` 付きの過去3回は 1,574〜1,631 秒)。この回は手元の E2EY-CMP の
    xcuitest で6台が真っ白の画面で外れて起こし直しを待ち、手元の load が 137〜158 まで上がった。所要の差を置き換えに帰せない。
  - **xcuitest モードの高速起動(環境変数なし)で `CoreDeviceError 10004`**(`The process identifier of the launched application could not
    be determined. It may have already terminated.`)が2回出て、そのシナリオが起動で赤(E2E-RN・E2EY-Flutter。失敗時の絵はホーム画面 =
    アプリは動いていない)。simctl の頃の回帰13回(12/1〜12/3)では起動の赤は0回。inapp-boost の注入起動(同じ回で約1,000回)には出ていない。
    SwiftUI の SUT へ9台同時に20回ずつ(計180回)起こし直しても再現せず、原因は分からない。**高速起動だけ simctl に戻した**
    (注入起動・インストール確認・撮影は devicectl のまま)。
  - 戻した版の回帰(同日 15:04。同じ条件): 起動のコマンドは inapp-boost 0.37 / 0.68(p90)・xcuitest 0.74 / 0.90(simctl に戻った)。
    launchApp 全体は inapp-boost 2.92・xcuitest 3.47。`CoreDeviceError 10004` は0回。シナリオの所要の合計は置き換え前の
    `--ios-xcuitest` 付きの回(12/2 23:12)と比べて inapp-boost 6,570 → 6,308 秒・xcuitest 9,889 → 9,410 秒・Android 6,225 → 6,544 秒。
    段2は 1,868 秒で縮まなかった: 開始時に Android の Emulator 18台と Simulator 6台が止まっていて起こし直し(過去の回帰では0台)、
    対象ごとの最初のシナリオまでの準備の合計が 495 → 1,128 秒。止まっていたのは、手元・M1Ultra・M1Max がこの回帰の約6分前に
    再起動していたため(回帰の開始時の稼働時間 0.1 時間。regress.py の `start <機械>: 起動 …h` の行)。
  - **同じ条件での比較(同日 15:40。`--ios-xcuitest` なし・端末は起動済み・再起動から 0.7 時間)**: 全 26 対象が緑、段2 874 秒(全体 15.1 分)。
    置き換え前の同じ形の回(12/2 13:56・12/3 00:51・09:47・10:41・12:58)は 900〜1,118 秒。

    | | 置き換え前(10:41 / 12:58) | 置き換え後(15:40) |
    |---|---|---|
    | iOS の起動コマンド(中央値) | 0.84 / 0.79 秒 | 0.36 秒 |
    | iOS の launchApp 全体(中央値) | 3.51 / 3.11 秒 | 2.73 秒 |
    | iOS のシナリオの境目(前の終了 → 次の子の起動・中央値 / p90) | 2.16 / 2.73・2.12 / 2.61 秒 | 1.60 / 2.11 秒 |
    | iOS のシナリオ 598 本の所要の合計 | 6,309 / 6,425 秒 | 5,924 秒 |
    | Android のシナリオ 596 本の所要の合計(変えていない側 = 対照) | 6,229 / 6,418 秒 | 6,051 秒 |
    | 対象ごとの準備の合計 | 292 / 305 秒 | 270 秒 |
    | 真っ白の画面で外れた台 | 2 / 10 | 0 |

    - 境目が約 0.5 秒縮んだのは、境目で毎回撮る凍結の確認の撮影(`DisplayFreezeWatch`)が devicectl になった分と読める(PT-14 の内訳)。
    - 段2の差(874 秒 対 945〜952 秒)は全部を置き換えに帰せない: 対照の Android も 3〜6% 縮み、比較元の回には真っ白の画面で外れた台がある。
      iOS の合計の縮み(6〜8%)は Android より大きい。
  - **回帰の所要を比べるときに揃えるもの**(この日の取り違えから): ①対象の集合(`--ios-xcuitest` で 12〜14 対象増え、段2が約 10 分延びる。
    付けない回は 15〜19 分・付けた回は 26〜27 分)②機械が再起動の直後でないこと(端末の起こし直しで準備が倍以上)③真っ白の画面で外れた台の数。
    差を見るなら、変えていない側(Android)の合計を対照に並べる。
- devicectl で起こしたアプリも `simctl spawn launchctl list` に `UIKitApplication:<bundleID>[…]` の行で載る(simctl で起こしたときと同じ)。
- `devicectl device capture screenshot` には画面を指定する `--display-unique-id` がある(iPhone Duo で使えるかは未確認)。
- 未確認: iPhone Duo での撮影・iOS 27.2 より古い Simulator のランタイム。

## PT-14 シナリオ1本あたりの固定費の内訳(2026-12-03 実測)

**材料**: 2026-12-03 10:41 開始の `Scripts/regress.py`(4台の機械・24 対象・約 951 秒・runGroup `20261203-014222Z-8a284a28`)の結果 JSON
(`scenarios/*.json`)とイベントログ(`events/*.ndjson`)。時刻の取れた 1166 本(iOS 585・Android 581。全部 inapp-boost / android)。

**区間ごとの所要**(中央値・秒。「前の終了 → 次の起動」は同じワーカーで 60 秒未満の間隔だけ):

| 区間 | 端の時刻 | iOS | Android |
|---|---|---|---|
| 前のシナリオの終了 → 次の子プロセスの起動 | `scenarioFinished` → サンドボックスの通知行 | **2.18**(平均 2.09・p90 2.73) | 0.36 |
| 子の起動 → 表示条件の確認 → `scenarioStarted` | | 0.27 | 0.27 |
| `scenarioStarted` → 最初のステップ | | 0.02 | 0.02 |
| 冒頭の `launchApp` / `restartApp` | ステップの `durationMs` | **3.52**(p90 4.17) | 1.89 |
| ペースの待ち(`deadlineExclusion`) | | 0(平均 0.49) | 0.20(平均 0.85) |
| 最後のステップ → `scenarioFinished` | | 0.01 | 0.01 |

- シナリオ1本の所要(`durationMs`)の中央値は 8.5 秒(iOS 8.9・Android 8.0)で、1本あたり約 5 秒が上の固定費。
- 1194 本のうち 1114 本が `launchApp` で始まり、`launchApp` の合計は 3265 秒(全シナリオの所要の合計 12538 秒の 27%)。
- 同じ回帰の run ごとの所要は、シナリオの区間の前(供給)が iOS で 7〜29 秒・Android で 3〜4 秒。

**iOS だけがシナリオの境目で撃つもの**(`RunOrchestrator.runWorker` のループ。コード上):

- シナリオの後: 表示の凍結の確認(`DisplayFreezeWatch.check` = `simctl io screenshot` を毎回1枚)。
- 次のシナリオの前: ソフトキーボードの設定の書き直し(`keepSoftwareKeyboardShown` = `simctl spawn … defaults write`)と、残ったシステムアラートの照会
  (XCUITest ブリッジの `GET /systemalert`)。
- ランナーの測り直し(`RunnerMidRunRecheck`)は xcuitest モードだけで、inapp-boost では撃たない。

**上の処理の単発の所要**(別のセッションの回帰の最中 = load average 17〜20。回帰が使っていない iPad Air 11-inch (M4) の Simulator・10 回):

| 処理 | 中央値の目安 |
|---|---|
| `xcrun simctl io <udid> screenshot` | 2.0〜2.3 秒(xcrun を介さず simctl を直に起こしても 1.3〜2.1 秒) |
| `xcrun simctl spawn <udid> defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool false` | 0.9〜1.1 秒 |
| `GET /systemalert`(XCUITest ブリッジ) | 0.03 秒 |
| 何もしない `xcrun simctl help` | 0.6〜0.8 秒 |
| `simctl getenv`(spawn の固定費の目安) | 0.7 秒 |

- iPad の画面の大きさと負荷が回帰と違うので、上の2つの合計(約 3 秒)は回帰の境目の 2.18 秒と合わない。内訳の比率は推定に留まる。
- 負荷の下では simctl を1回起こすだけで 0.6 秒以上かかる。
- 10/6(サンドボックスの導入)より前の結果は保持期間で消えていて、導入の前後の `launchApp` の比較はできなかった
- 2026-12-03 に凍結の確認の撮影を devicectl にした後(PT-13)、同じ形の回帰で iOS の境目は 2.12〜2.16 → 1.60 秒(中央値)。
  (残っている 10/18 以降の iOS inapp-boost の `launchApp` の日ごとの中央値は 2.9〜4.6 秒)。

## PT-15 シナリオの合間の準備を前のシナリオの後に重ねる(2026-12-03 実測)

**変更**: iOS の「次のシナリオの前」のソフトキーボードの設定の書き直し(`keepSoftwareKeyboardShown` = `simctl spawn … defaults write`)を、
前のシナリオが終わった直後に裏で始め、表示の凍結の確認(撮影)と重ねる(`RunOrchestrator.prepareBeforeScenario`)。
次のシナリオの前ではその結果を待つだけ。凍結の確認でランナーを起こし直した・ホームを押した(`.nudged`)ときは裏の分を捨てて撃ち直す。
最後のシナリオの後・中断・停止の後は始めない。書き直しには 15 秒の上限を置いた(`IOSSoftwareKeyboard.writeTimeoutSeconds`)。

**計測**(E2E-CMP・`ios-inapp-boost`・-01 の1台・8本・静かな機械。同じワーカーの前のシナリオの最後のイベント → 次のシナリオの最初のイベント、合間7回の中央値):

| 版 | 合間の中央値 |
|---|---|
| HEAD(重ねない) | 1.29 秒 |
| 重ねる(2回) | 0.82 秒 / 0.91 秒 |

**副次の観測**:

- 設定がシナリオの途中で true に戻る事象は再現できなかった(xcuitest モードの RN の S0010 で Enter を 8 回、CMP で Enter を押しても 0 のまま)。
  戻らない根拠は無いので、毎回の書き直しは残した(材料不足で据え置き)。
- ホームを押しても戻らなかった(3/3。陽性対照なし)。
- 凍結の確認の撮影は devicectl と simctl で PNG のバイト列が同一だった(撮り方を変えても凍結の判定の比較は変わらない)。

**負荷下の回帰での確かめ**(4台の機械・24 対象の `Scripts/regress.py`。同じ run・同じワーカーで前のシナリオの最後のイベント → 次の最初のイベント、60 秒未満):

| 回(runGroup) | iOS の合間 中央値 / p90 | iOS の合間の合計 | Android の合間の中央値(変えていない側) |
|---|---|---|---|
| 10:41・12:58(devicectl へ置き換える前) | 2.16 / 2.72 秒・2.12 / 2.59 秒 | 1,113 / 1,070 秒 | 0.35 / 0.36 秒 |
| 15:40(置き換えた後・重ねる前。`20261203-064059Z-3affb8a8`) | 1.60 / 2.10 秒 | 858 秒 | 0.34 秒 |
| 22:44・23:28(重ねた後。`20261203-134507Z-f9e96d4a`・`20261203-142825Z-d4df7de1`) | 1.23 / 1.65 秒・1.20 / 1.63 秒 | 632 / 624 秒 | 0.32 / 0.30 秒 |

- 負荷下でも合間の中央値は約 0.38 秒・合計は約 230 秒(全レーンの延べ)縮んだ。対照の Android はほぼ横ばい。

## PT-16 iOS の注入起動の待ち(launchApp の waitMs)の内訳と、生死の照会を並行にする案(2026-12-03 実測・不採用)

**材料**: 2026-12-03 23:28 開始の `Scripts/regress.py`(4台の機械・24 対象・runGroup `20261203-142825Z-d4df7de1`)の結果 JSON

| | 本数 | 中央値 | p90 | 合計 | シナリオの所要の合計に占める割合 |
|---|---|---|---|---|---|
| iOS `launchApp` 全体 | 595 | 2.70 秒 | 3.90 秒 | 1,808 秒 | 29% |
| うち起動のコマンド(`actionMs`) | | 0.37 秒 | 0.44 秒 | 212 秒 | |
| うちブリッジの ready 待ち(`waitMs` = `InAppLauncher.waitUntilReady`) | | 2.26 秒 | 3.06 秒 | 1,490 秒 | 24% |
| Android `launchApp` 全体(内訳の欄なし) | 591 | 1.81 秒 | 2.58 秒 | 1,121 秒 | 20% |

**試した案**: ready 待ちのループは 80ms ごとに /status を聞くが、1 秒ごとのアプリの生死の照会(`simctl spawn … launchctl list`)を
同じ周で同期に撃つので、照会の間は ready に気づけない(照会は静かな機械で1回 0.62〜0.67 秒・6回)。照会を別のタスクへ移して並行にした。

**計測**(手元の Simulator 8台・E2E-iOS の起動の多い 8 クラス 31 本・`ios-inapp-boost`・各1回・どちらも全部緑):

| 版 | 起動の回数 | waitMs 中央値 | p90 | 平均 | launchApp 中央値 |
|---|---|---|---|---|---|
| HEAD(同じ周で照会) | 33 | 2.17 秒 | 2.28 秒 | 2.19 秒 | 2.67 秒 |
| 並行に照会 | 33 | 2.22 秒 | 2.34 秒 | 2.22 秒 | 2.69 秒 |

- 差は誤差の範囲(並行の側がわずかに遅い)で、**照会が ready の検知を遅らせているという仮説は支えられなかった**。案は入れていない。
- waitMs は 2.2 秒前後にそろい(p90 との差 0.1 秒)、アプリの立ち上がりから in-app ブリッジが答え始めるまでで決まっているとみられる
  (推測。プロセスの起動・注入の読み込み・待受の開始の各時点は分けて測っていない)。縮めるなら次はこの内訳を測る。
- **内訳を測った(2026-12-04・手元の Simulator 1台・iPhone 18 Pro(iOS 27.2)・devicectl で注入起動・各3回の中央値)**: 起動のコマンドが返る 0.17〜0.18 秒 →
  アプリのプロセスが現れる 0.37〜0.38 秒 → in-app ブリッジの待受の開始(dylib の構成子)0.52〜0.55 秒 → `/status` の応答 SwiftUI 2.24・RN 2.16・Flutter 2.34・CMP 3.02 秒。
  `/status` はメインスレッドで作る(`handleStatus` の `mainSync`)ので、応答はアプリの起動処理が終わってメインのランループが回り出すまで返らない。
  OS のログ(SpringBoard の `contentState:ready`)で「起動の要求 → 画面の描き上がり」を比べると、注入なし 2.05 / 2.13 秒・注入あり 2.13 / 2.11 秒(E2E-iOS)=
  **待ちはアプリ自身の起動時間で、注入は遅くしていない**。準備完了を待受の開始へ前倒ししても、次の操作がメインの空きを待つだけで総時間は減らない。
  縮めるには起動の回数を減らすしかなく、シナリオごとにまっさらな状態から始める前提と引き換えになるので入れない

## PT-17 iOS の対象の切り替えの供給の内訳と、ポートの持ち主の照会をまとめる直し(2026-12-04 実測)

**材料**: 2026-12-03〜04 の回帰4回で、iOS の対象を始めてから iOS のワーカーが合流するまで(`🚀 Starting (iOS joins …)` →
`N iOS worker(s) joined`)は 53 件・中央値 18.4 秒・p90 22.4 秒、手元(Simulator 8台)は中央値 22 秒。このうち in-app ブリッジの
入れ直し(2台ずつ = `launchSlotWidth`)は手元で 13.4 秒で、残りは枠と関係の無い前後の処理だった。

**計測の口**: `FT_PHASE_LOG=1` の計測点を供給の中(`provision-*`)と iOS のレーンの後段(`ios-workers-*`)に足した
(`PhaseLog` を FTCore へ移した)。

**内訳**(手元の Simulator 8台・E2EX-iOS ⇄ E2E-iOS を 8 クラスずつ交互に回して in-app ブリッジを入れ直させる・`ios-inapp-boost`・`--runner local`):

| 段 | 直す前 | 直した後 |
|---|---|---|
| ブリッジを失ったトンネルの掃除(`sweepTunnelOnlyPorts`) | 2.6 秒 | 0.16 秒 |
| 台帳のポートごとの確認(`sweepStaleLedgers` の後半) | 1.3 秒 | 0.17 秒 |
| 計画(1台 0.15 秒 × 8 = 採番の「別のデバイスが待受しているか」) | 1.2 秒 | 0.17 秒 |
| Simulator の設定の書き込み(視差効果・キーボード) | 1.7 秒 | 1.2 秒 |
| アプリが最新かの確認 / in-app ソースの要約 / 録画の確認 | 0.6 / 0.5 / 1.0 秒 | (触っていない) |
| 供給の開始 → 準備完了 | 24.6 秒 | 19.4 秒 |

- **原因**: ポートの持ち主をポートごとに `lsof` + `ps`(1組 約 0.16 秒)で引いていて、in-app ブリッジのポート(`.inapp` あり・
  `.pid` なし・待受あり)では1つのポートに台帳の確認で1回・トンネルの掃除で2回(`describe` と `isHeldByTunnelOnly`)払い、加えて採番が台ごとに候補のポートへ1回払っていた。
  窓全体を `lsof -iTCP:<窓> -sTCP:LISTEN -F pn` 1回 + `ps` 1回で読むと 0.16 + 0.02 秒。
- **直し**: `PortHolder.ListenerTable`(1回の判定の間だけ持つ表。最初に要ったときに読む = `LazyListenerTable`)を3か所の判定に使う。
  **止める操作は撃つ直前の生の照会のまま**。表が読めなければポートごとの照会へ戻る。
- 設定の書き込みは1台の中の2回を別々のタスクにした(1回の観測で 0.5 秒。CoreSimulator 側で競るので半分にはならない)。
- 上の表は各1回の観測。

**回帰での効き目**(`Scripts/regress.py`・4台の機械・24 対象。直した後は 2026-12-04 01:20 開始の1回、前は同じ構成の直前3回):

| | 前(3回) | 後(1回) |
|---|---|---|
| iOS の対象の開始 → 合流 中央値(回帰1回の件数 14) | 18.2〜19.6 秒 | 12.8 秒 |
| 同 p90 | 22.0〜22.6 秒 | 17.6 秒 |
| 同 回帰1回の合計 | 229〜236 秒 | 162 秒 |
| 機械ごとの中央値(手元 / M1Ultra / M1Max / M4Max) | 22.1 / 17.9 / 8.8 / 5.7 秒 | 16.9 / 16.0 / 7.8 / 3.0 秒 |
| 段2の終わり | 908〜932 秒 | 852 秒 |

- 手元の開始 → 最初の入れ直しは 6.3 → 1.6 秒(中央値)。縮み幅は台数(in-app のポートの数)の多い機械ほど大きい。
- 直した後は1回だけ。段2の終わりは対象の割り振り・負荷でも揺れる(PT-15)ので、短縮の全部をこの直しに帰さない。

## PT-18 Simulator を軽くした(`slimSimulator`・DR-299)効果と、iOS の台数を増やす試し(2026-12-09 実測)

**材料**: `Scripts/regress.py`(4台の機械・24 対象)を 2026-12-09 に7回。Simulator 1台のメモリは起動中の各台の `footprint` の合計(Summary Footprint)、
機械のメモリは `vm_stat` の圧縮メモリと `memory_pressure -Q`、起動の所要は `launchd_sim` の起動時刻 → その台の `bridge-<port>.ready` の更新時刻。

**Simulator 1台のメモリ**(機械ごとの平均):

| | 軽くしていない | 軽くした |
|---|---|---|
| 同じ回帰・同じ起動からの時間(1.3〜1.5 時間)で並べた比較 | 11.9〜12.4 GB・278〜293 プロセス | 9.3〜9.7 GB・239〜250 プロセス |
| 全台を軽くした後(起動から 16〜40 分) | — | 8.3〜9.0 GB・約 220 プロセス |

- 効果の見積もりは同じ起動時間で並べた比較の **−22〜23%(1台 約 2.8 GB)**。起動からの時間が短い台ほど軽く出るので、起動時間の違う回どうしの差はこれより大きく見える。
- 機械の圧縮メモリ(回帰の途中): 手元(Simulator 8台)35 GB → 1.0〜5.3 GB、M1Ultra(6台)14〜17 GB → 0.3〜8.2 GB、M1Max(4台)29 GB → 19〜24 GB。
- M4Max(36 GB・2台)は回帰4で 7.0 GB・154 プロセスまで下がった回がある(回帰3は 8.8 GB・214)。下がった理由は測っていない。

**起動から XCUITest ブリッジの準備完了まで**:

| 機械 | 軽くする前(過去の回帰の段2で起動した台) | 軽くした後(全台を一から起動した回・20台) |
|---|---|---|
| 手元 | 中央値 87 秒(36〜126・41 回) | 中央値 38 秒(32〜43・8台) |
| M1Ultra | 中央値 60 秒(36〜110・16 回) | 中央値 39 秒(30〜46・6台) |
| M1Max | 中央値 105 秒(73〜138・4 回) | 中央値 52 秒(46〜57・4台) |
| M4Max | (記録なし) | 106〜107 秒(2台。回帰の間ずっとスワップ 5〜11 GB) |

- 測り方が揃っていない(前は段2の途中の起動をログの行で、後は開始時の起動をプロセスの起動時刻で)。起動したときの混み具合も違う。
- 使い捨ての Simulator 1台で軽くした/していないを3回ずつ交互に起動した比較では、`simctl boot` が返るまで 2.6 → 2.4 秒・起動後4分の CPU 426 → 383 秒(−10%)・
  落ち着くまで約 42 → 38 秒で、ほとんど差が無い。回帰で縮んだ分の多くは、同時に起動する台どうしの CPU の取り合いが減った分と見ている(直接は測っていない)。
- 初めて書き込む回だけ、起動し直しの約 20 秒が1台ごとに1回上乗せされる。

**回帰の所要**: 起動済みの台で回した回は 15.1 分(一部だけ軽い)と 15.2 分(全台が軽い)で変わらない。全台を一から起動した回は 17.3 分・17.6 分(先に用意する iOS が 161〜167 秒)。
軽くしたことによる赤は7回で1件も無い(赤は全部、M4Max の検索バーの消し残り(1台だけ・再実行で吸収として台帳から外した)・Android の Emulator の画面の消失・時刻ピッカー・機械の再起動)。

**iOS の台数を増やす試し**(手元 8 → 10・M1Ultra 6 → 8。Android とほかの機械は据え置き):

| | 8 / 6 台(回帰2・回帰4) | 10 / 8 台(回帰7) |
|---|---|---|
| 全体の所要 | 15.1 分・15.2 分 | 15.7 分 |
| 稼働(手元 / M1Max / M1Ultra / M4Max) | 850〜855 / 852〜854 / 852〜854 / 659〜672 秒 | 879 / 840 / 877 / 665 秒 |
| 手元の圧縮メモリ(平均 / 最大)・スワップ | 約 5 GB・0 | 26.7 / 31.3 GB・0(空き 70% 以上) |
| M1Ultra の圧縮メモリ(平均 / 最大)・スワップ | 約 7 GB・0 | 25.4 / 25.9 GB・0(空き 66% 以上) |
| FM の死(`~/.fleetest/fm-history.ndjson`) | — | 0 件 |

- **台数を増やしても回帰は短くならない**。対象は丸ごと1台の機械へ渡り、iOS の対象は1本 1〜3.5 分で終わるので、全体は機械ごとの受け持ちの合計(台数を増やしていない Android を含む)で決まる。
- メモリは持つ(2026-11-28 に手元で iOS・Android を +2 ずつ足したときは FM が jetsam で死んだ。今回は iOS だけ・軽くした台で死は0件)。
- 測った後、プロファイルを 8 / 6 台へ戻し、M1Ultra に作った -07・-08 は消した(ユーザー判断)。回帰を短くする手は iOS の台数ではなく、Android の台数か対象の割り振りの単位。
- M1Max(64 GB・10 コア)は軽くしても負荷がコア数を超える(回帰中の平均 14・最大 25)ので台数を増やす対象にならない。M4Max(36 GB)は2台でスワップする。

**落とし穴**: 回帰の開始の数分前に全機が再起動していた回(回帰6)は、M1Max の負荷が 260 で ssh がつながらず、段1の dispatch.lock を外せないまま段2へ進み、
M1Max の受け持ちが全部「another dispatch is already running」で断られて 23/24 が赤になった。機械の再起動の直後は回帰を始めない(`start <機械>: 起動 0.1h` の行で分かる)。

## PT-19 Android Emulator のアプリを止めて1台のメモリを減らす試し(不採用・DR-300。2026-12-09 実測)

**材料**: 手元(M2 Ultra・192 GB)で、-01 と同じ config.ini の使い捨て AVD(Pixel 10 Pro・android-37.1 google_apis_ps16k)を作って測った。
メモリは qemu のプロセスの `footprint`、ゲストの中は `/proc/meminfo`。ほかのセッションの Emulator(8台)には触っていない。

**割り当ては減らせない**: config の `hw.ramSize=2048` でも、起動時に Emulator が `Increasing RAM size to 4096MB` と言ってゲストを 4 GB にする
(ゲストの MemTotal 4,062,416 kB)。`-memory 2048` を付けても同じ。このイメージでは 4 GB が下限。回帰で使い続けた台は 3958〜4192 MB で、ほぼ割り当てに張り付いている。

**待機中**(起動して6分後):

| | footprint | `boot_completed` まで |
|---|---|---|
| 作った直後の初回起動 | 3715 MB | 16 秒 |
| 2回目以降・全部有効(2回) | 2806 MB / 2743 MB | 9 秒 |
| 2回目以降・26個を止めた | 2045 MB | 9 秒 |

**負荷をかけた比較**(2台を同時に起動し、Android の E2E の8クラスを `fleetest run --broadcast` で20分に3周。1分ごとの footprint):

| 止めたもの | 1分 | 10分 | 20分 | 合否 |
|---|---|---|---|---|
| 26個(下の表の全部) | 3282 / 2473 MB | 3516 / 2741 MB | 3589 / 2702 MB(−25%) | 3周とも全部緑 |
| ほかのアプリから呼ばれない14個だけ | 3237 / 3086 MB | 3581 / 3454 MB | 3586 / 3489 MB(−3%) | 止めた側は全部緑(全部有効の側に WebView の文字の見え方の赤が1件) |

(値は 全部有効 / 止めた の順)

- 26個で減る約 0.85 GB のほぼ全部は、ほかのアプリが公開 API やインテントで呼ぶ先から来る: Google 検索(`googlequicksearchbox`。音声入力・アシスト)・
  Android System Intelligence(`as`・`as.oss`。テキストの選択候補 = TextClassifier)・フォト・読み上げ(`tts`)・ファイル選択(`documentsui`)・写真選択(`photopicker`)・
  カレンダーのプロバイダ(`providers.calendar`)・電話・SMS・地図・メールの呼び出し先。
- 呼ばれない14個(ウェルビーイング・復元・パートナー設定・Android Auto・設定の検索候補・SDK の初期設定・緊急速報・IMS の資格確認・壁紙・YouTube・YouTube Music・
  ドキュメント・Gmail・カレンダーのアプリ。Google TV と Meet は入っていなかった)では約 0.1 GB しか減らない。
- 2台とも20分では割り当ての 4 GB に届かず、伸び方はほぼ同じ(全部有効 +307 MB・26個を止めた +229 MB)。

**落とし穴**: `pm disable-user` は止めたその場で効く(プロセスが終わる。起動し直しは要らない)が、状態の書き込みが遅れるので、
止めてすぐ `emu kill` や `adb reboot` をすると元に戻る(30 秒待って `sync` してからなら残った)。

## PT-20 Android のゆっくりのドラッグを減速の形にした(`RestingDrag`)DSL での効果(2026-12-19 実測)

**材料**: 手元(M2 Ultra)の Emulator 1台(Pixel 10 Pro(Android 17)-01)で、`fleetest run --runner local --device <-01>`。
新しい版(HEAD = 56d6a8d09)と、`AndroidDriver.drag` の `comesToRest` だけを `false` にした版(別の worktree でビルド)を、
周ごとに順番を入れ替えて(ABBA)交互に回した。モニターは止めた。各シナリオ 9〜10 回ずつ・両方とも全部緑。
値は結果 JSON の `durationMs` と、足跡の段 `scroll-search-gestures` / `scroll-gestures` の払いの所要。

**対象の選び方**: 12月の結果 JSON(Android・緑)から、所要 1.3 秒超の `slowDrag` の払い(`leading-edge-nudge`・`reverse-sweep-drag` 等)を
撃ったシナリオを数えた。20 回以上回った Android のシナリオ 605 本のうち **45 本**。そのうち1回あたりの節約が大きい4本を選んだ。
`clip-recovery-drag` は大半が1秒弱の短いドラッグで、減速の形は一定の遅さより短くならないので効かない(`RestingDrag.points` が nil)。
E2EY-Android のスクロール系 7 クラス(21 本)は緑の経路で `slowDrag` を1本も撃たなかった(全部ふつうの払い)。

**シナリオ全体**(中央値):

| シナリオ | 切った版 | 新しい版 | 差 |
|---|---|---|---|
| E2E-CMP スクロール探索が要素を飛び越す現象を再現できること.S0020 | 18.03 秒 | 13.31 秒 | −4.72 秒(−26%) |
| E2EX-Android ナビゲーションが正しく働くこと.S0010 | 8.81 秒 | 6.66 秒 | −2.15 秒(−24%) |
| E2EX-Android Androidの固有部品を操作できること.S0040 | 10.18 秒 | 8.10 秒 | −2.09 秒(−21%) |
| E2E-CMP スクロールで折り返し下の要素に到達できること.S0010 | 26.76 秒 | 24.78 秒 | −1.97 秒(−7%) |

各側の最小〜最大の幅は 0.2〜0.9 秒で、差より小さい。

**払い1本**(中央値): `leading-edge-nudge` 3.38 秒 → 1.33 秒(各 28 本)・`reverse-sweep-drag` 2.36 秒 → 1.20 秒(各 40 本)。

**読み方**: 速くなるのは長いゆっくりのドラッグを撃つシナリオ(上の 45 本)だけで、1本あたり 1〜5 秒。撃たないシナリオは変わらない。
iOS は PT-21。MCP の固定手順の計測(E2E の操作 16.1 → 13.2 秒)は別の経路。

## PT-21 iOS のゆっくりのドラッグを減速の形にした(`DragRequest.path`)DSL での効果(2026-12-19〜20 実測)

**材料**: 手元(M2 Ultra)の Simulator(iPhone 18 Pro(iOS 27.3)-01・iPad Pro 11 (M5))と実機 iPhone SE3。新しい版(作業ツリー)と、
`BridgeClient` が経路を載せない(`comesToRest: false`)だけの版(別の worktree でビルド。ブリッジは同じ版)を、周ごとに順番を
入れ替えて(ABBA)交互に回した。各 3 周・モニターは止めた。値は結果 JSON の `durationMs` と、足跡の段 `scroll-search-gestures` /
`scroll-gestures` の払いの所要。

**経路**: inapp-boost モードでは自前で描く Compose・Flutter が in-app ブリッジの `/drag`(経路を一定の刻みに切り直して送る)、
SwiftUI・RN は in-app が断って XCUITest ランナーの `/drag`(経路の点と時刻のとおりに座標合成)へ回る。xcuitest モードは全部ランナー。

**iPhone・縦・inapp-boost**(中央値・24 本全部緑):

| シナリオ | 経路 | 切った版 | 新しい版 | 差 |
|---|---|---|---|---|
| E2EY-iOS 入れ子のスクロールで画面外のカードを押せること.S0020 | SwiftUI・ランナー | 14.41 秒 | 12.24 秒 | −2.17 秒 |
| E2EY-Flutter 高さの揃わないグリッドのタイルへ届くこと.S0010 | Flutter・in-app | 18.80 秒 | 17.32 秒 | −1.48 秒 |
| E2EX-RN グリッドを操作できること.S0010 | RN・ランナー | 13.13 秒 | 12.13 秒 | −1.00 秒 |
| E2E-CMP スクロールで折り返し下の要素に到達できること.S0130 | CMP・in-app | 8.98 秒 | 8.25 秒 | −0.73 秒 |

払い1本(中央値): `bring-into-view-drag` 4.00 秒 → 1.56 秒・`clip-recovery-drag` 1.68 秒 → 1.42 秒。

**横向き**(`--set orientation=landscape`): SwiftUI 10.05 → 9.48 秒・RN 13.52 → 13.33 秒・Flutter 21.90 → 21.95 秒
(`bring-into-view-drag` 2.26 → 1.34 秒)。E2E-CMP S0130 は両方の版で毎周、ドラッグの前の `tap "#nav_scroll"` で赤(横では画面外)。

**xcuitest モード**(iPhone・縦・24 本全部緑): 差は ±0.4 秒以内。このモードの探索は長いゆっくりのドラッグをほとんど撃たない
(撃ったのは 1.2 秒前後の `clip-recovery-drag` だけ)。

**iPad**: E2E-iOS のスクロール 7 本・アラート・OCR、E2EY-iOS S0020 は長いゆっくりのドラッグを撃たず、差なし(25.31 → 25.41 秒)。
慣性は `ft_gesture` で直接確かめた: 減速の形で指 500pt → 中身は 480pt 動いて止まり、読み直しても動かない。速く動かして 0.1 秒止める
対照は指 300pt で 565pt 流れた。

**慣性の確認(iPhone の Simulator・`ft_gesture` で 300pt)**: 減速の形は CMP 290・RN 288・Flutter 258・SwiftUI 287pt で止まった。
速く動かして止めるだけの対照は RN・SwiftUI で 545pt 流れた(Android と同じく遅い尾が要る)。

**実機**: iPhone SE3 で E2E-CMP S0130(xcuitest モード = ランナーの合成)と E2E-iOS のスクロール 7 本(inapp-boost)が緑。
SE3 の `clip-recovery-drag` は 1.14 秒。iPhone 13(M1Ultra)は ssh のセッションで鍵束がロックされていて実機用ランナーに署名できず、未確認。

**ランナーの待ち**: 座標合成は XCUICoordinate の操作が中で呼ぶ XCTest の前後の待ちを呼ばないので、`dragQuiescence` の中で
`QuiescenceWait.waitPreEvent` を前後に明示的に呼ぶ(送った後の待ちに頼る PT-8 のシナリオ = E2E-iOS・E2E-RN のスクロールが緑)。
足した後の E2EY-iOS S0020 は 12.41 秒(`bring-into-view-drag` 1.98 秒)。

**読み方**: 速くなるのは長いゆっくりのドラッグを撃つシナリオだけで、1本あたり 0.7〜2.2 秒。iOS は Android(PT-20)より
撃つ場面が少ない(iPad・xcuitest モードではほぼ撃たない)。

**回帰(全マシン・inapp-boost と xcuitest モード・iOS 約 1,230 本)**: 前の2回の回帰と比べて、`bring-into-view-drag` 4.05 秒 → 1.55 秒・`leading-edge-nudge` 中央値 2.3〜3.3 秒 → 1.48 秒。本数の大半を占める `clip-recovery-drag`(約 150 本・中央値 約 1.16 秒)は短いドラッグで減速の形が一定の遅さより短くならず(`RestingDrag.points` が nil)変わらない。ゆっくりのドラッグの合計は回帰1回あたり 226〜237 秒 → 216 秒。赤は M1Ultra の devicectl が Simulator を見つけない機械の状態(外観の切り替え・折りたたみ)と、回し直しで緑に戻った起動直後の時間切れだけ。

## PT-22 ゆっくりのドラッグの形をフレームワークごとに短くする(`fastSwipe`・DR-348)の形の決め方と効果(2026-12-20 実測)

**材料**: 手元(M2 Ultra)の Simulator(iPhone 18 Pro(iOS 27.3)-01)と Android Emulator 4 台(-01〜-04)。SUT は各フレームワークの E2E の
スクロール画面の縦の一覧。形はブリッジへ直接送った(iOS: in-app `/drag` か XCUITest ランナーの `/drag` に経路を載せる・Android: `/gesture`)。
1 回ごとに「先頭へ」で戻し、送った直後と 1 秒後の位置を読んだ。位置は iOS が `scrollExtent.offsetY`(CMP は px = 3 倍)、Android は切れていない行の位置から求めた
(**上端で切れた行は y が一覧の上端のまま高さだけ縮んで載る** —— 高さで篩うと行1本ぶん(168px)の誤差が出たり入ったりし、移動量が二つに割れて見えた)。

**慣性**: 72 通りの形を 1 回ずつ流した後、候補を各 5 回 × 3 距離(iOS 100 / 300 / 一覧の長さ pt・Android 300 / 900 / 一覧の長さ px)で確かめた。
1 秒後に動いた回(慣性)は**どの候補でも 0**(iOS の CMP / Flutter は in-app とランナーの両方の送り・RN / SwiftUI はランナー)。
慣性を出したのは遅い尾を外した形(止まってから離すだけ = RN・SwiftUI)と、iOS Flutter で尾を 120pt/s に上げた形。

**移動量**(指の移動に対する割合・5 回の最小〜最大。今の形 = 従来の形):

| | 今の形 | 速い区間 0.1 秒 | 0.2 秒 | 0.25 秒 | 0.3 秒 |
|---|---|---|---|---|---|
| iOS CMP | 0.67 / 0.94 | 同じ | 同じ | – | – |
| Android CMP | 0.92〜0.98 | 同じ | 同じ | – | – |
| iOS Flutter | 0.75〜0.91 | 0.54〜0.84 | 0.70〜0.92 | 0.76〜0.93 | 0.75〜0.89 |
| Android Flutter | 0.91〜0.95 | 0.84 | 0.85〜0.92 | 0.88〜0.94 | 0.90〜0.95 |
| iOS RN | 0.90〜0.97 | 0.66 | 0.84〜0.93 | 0.90〜0.94 | 0.90〜0.97 |
| Android RN | 0.90〜0.93 | 0.76 | 0.88 | 0.86〜0.91 | 0.87〜0.92 |
| iOS SwiftUI | 0.90〜0.91 | 0.66 | 0.84〜0.93 | 0.90〜0.94 | 0.90〜0.95 |
| Android View | 0.89〜0.93 | 0.76 | 0.84〜0.88 | 0.86〜0.91 | 0.87〜0.92 |

(遅い尾はどれも 10 を 60/s。iOS CMP の 100pt の 0.67 は触れ始めの遊びで、形に依らない。)
選んだ形は「今の形と同じだけ動く最速」の1段遅い側 = Compose 0.2 秒・他 0.3 秒。

**Android の一覧の端**: A/B で E2EX-Android `Androidの固有部品を操作できること` の 7 本が毎回 0.4〜0.6 秒遅くなった。先頭の寄せ
(`leading-edge-nudge`・指 1,097px)が一覧の端に当たる画面で、短い形は端の 12px 手前で止まり(読み直しても同じ)、対象が見切れて払いが1本増えていた。
`/gesture` で直接再現し、形の部分を1つずつ変えた: 尾 10px → 12px 手前・尾 10px + 止まり 0.1 秒 → 12px 手前・尾 20px → 2px 手前・尾 40px → 端・
減速の区間あり → 端。**遅い尾の長さだけで決まり、不足は約 22px − 尾**(この端末のタッチのしきい値 8dp ≒ 22px)。尾 40px を 120 / 200px/s に速めても
端に届き、一覧の途中で慣性 0・移動量は今の形と同じ(Android 4 フレームワーク × 3 距離 × 5 回)。200px/s の1段下の 120px/s を採った。
iOS の A/B では払いの本数が変わったステップは無かった。

**試作の A/B**(新旧を同じビルドの環境変数で切り替え・新旧旧新を 2 周・手元・モニターは止めた。値は中央値の合計):

| | シナリオ | 速くなった本数 | 試作 | 従来 | 差 |
|---|---|---|---|---|---|
| iOS(inapp-boost・CMP / Flutter / RN / SwiftUI) | 31 | 27 | 339.6 秒 | 355.2 秒 | −15.6 秒(−4.4%) |
| Android(尾 10px の試作) | 19 | 11 | 201.4 秒 | 202.6 秒 | −1.2 秒(−0.6%。上の端の 7 本の +0.4〜0.6 秒を含む) |

ゆっくりのドラッグ1本(中央値): iOS 1.13〜1.50 秒 → 0.74〜0.98 秒・Android 1.29〜1.35 秒 → 0.71〜0.85 秒。赤は 0 本。

**本実装の A/B**(同じシナリオ・同じビルドで実行プロファイルの `--set fastSwipe=false` と既定を新旧旧新で 2 周・手元・モニターは止めた。
両方に DR-347 / DR-349 が入った版。Android の尾は 40px / 120px/s・iOS は xcuitest モードも足した):

| | シナリオ | 速くなった本数 | 有効 | 無効 | 差 | ゆっくりのドラッグの本数(有効 / 無効・4 周の計) |
|---|---|---|---|---|---|---|
| iOS inapp-boost | 31 | 22 | 336.75 秒 | 346.34 秒 | −9.59 秒(−2.8%) | 92 / 92 |
| iOS xcuitest | 31 | 24 | 967.15 秒 | 982.07 秒 | −14.92 秒(−1.5%) | 121 / 120 |
| Android | 19 | 12 | 197.97 秒 | 200.45 秒 | −2.48 秒(−1.2%) | 43 / 43 |

- 赤は 0 本(各 4 周 × 有効・無効)。試作で遅くなった E2EX-Android `Androidの固有部品を操作できること` の 7 本は全部 0.2〜0.5 秒速くなった(端の不足が消えた)
- 遅くなった最大は E2EX-Android `貼り付く見出しのリストを扱えること` S0010 の +1.66 秒。このシナリオのステップはゆっくりのドラッグを1本も撃たず、
  払い(`swipe`)だけで探す。差は 7 本目の払いの慣性の止まり方で、対象が一覧の下端(y=2600)で見つかるか1本足すかに割れた(8 本目の払いが要った回が有効 4/4・無効 1/4)。
  スイッチは `slowDrag` の形だけを変えるので、この差はスイッチに由来しない(払いの揺れ)。除くと Android は −4.1 秒
- iOS inapp-boost の差が試作(−4.4%)より小さいのは、DR-349(Compose の in-app の送りの後の空打ちを省く)が両方に入り、
  空打ちに続いていた分が無効の側からも消えたため(ゆっくりのドラッグの本数は同じ)

