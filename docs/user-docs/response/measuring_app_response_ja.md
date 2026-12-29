# アプリの反応の速さを測る

[in English](measuring_app_response.md)

[クイックスタート](../quick-start_ja.md)の続きとして、サンプルアプリ(SUT Store)を **Android の実機**で動かし、
レスポンス計測を試す最短の手順です。クイックスタートのステップ 8 まで(シナリオを1本作って
実行する)を終えていることを前提にしています。

レスポンス計測は、作成済みのシナリオをそのまま実機で実行し、操作ごとに**アプリが反応するまで**の時間と**次の操作が
できるようになるまで**の時間を測る機能です。シナリオの書き換えは必要ありません。測る値の定義、すべての設定項目、
値が出ない理由の一覧は、リファレンスの[レスポンス計測](../reference/running/response_measurement_ja.md)にあります。

> 計測できるのは **Android か iOS の実機 1 台**だけです(Simulator・Emulator は対象外)。このページでは、準備の手順が短い
> Android を使います。iOS で測る場合は、末尾の「iOS で測るとき」を参照してください。

## 1. 実機をつなぐ

Android の端末で USB デバッグを ON にし、USB で Mac につないで、`adb devices` に `device` と出ることを確認します。
画面ロックは「なし」にします。詳しい手順は[実機を追加する](../fleet/adding_physical_devices_ja.md)の「Android」にあります。

```
List of devices attached
R5CT1234ABC    device
```

左の列が端末の識別子(serial)です。ステップ 4 で使います。

### AIへの指示文

```text
USB でつないだ Android の実機が adb に device として見えているか確認して、識別子(serial)を教えて。
```

期待する結果:

- `adb devices` に端末が `device` と出る
- 識別子(serial)が分かる

## 2. Mac の LAN アドレスをマシン設定に書く

サンプルアプリのサーバー(compose.yaml で宣言したサービス)は、通常は Mac の中(`127.0.0.1`)だけに公開されます。
実機からは Mac の LAN アドレスで接続する必要があるので、そのアドレスでの公開に同意することをマシン設定に書きます。
この設定が無いと、実機を含む run は始まりません。

マシン設定(`~/.config/fleetest/config.json`)は、**この Mac を使う人が自分で書きます**。AIアシスタントは書けません。
マシン設定ではサンドボックスの制限を緩められるため、Claude Code では、導入時にこのフォルダの編集を拒否する設定が入ります。
アドレスを調べるところまでは AI に頼めます。

### AIへの指示文

```text
この Mac の LAN の IPv4 アドレスを教えて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
ipconfig getifaddr en0        # 例: 192.168.1.10(Wi-Fi は en0、有線は en1 など)
```

</details>
<br>

期待する結果:

- LAN の IPv4 アドレスが分かる

次に、`~/.config/fleetest/config.json` に次の内容を自分で書きます(ファイルが無ければ作ります)。

```json
{ "services": { "publishForPhysicalDevices": "192.168.1.10" } }
```

以降の例では、アドレスを `192.168.1.10` と書きます。自分の Mac のアドレスに読み替えてください。

期待する結果:

- `~/.config/fleetest/config.json` に `services.publishForPhysicalDevices` が書かれている

## 3. 実機用のアプリをビルドする

サンプルアプリでは、サーバーの接続先をビルド時に埋め込みます。クイックスタートで作った APK の接続先は Emulator 向け
(`10.0.2.2`)なので、実機からはサーバーに接続できません。接続先を Mac の LAN アドレスにしてビルドし直し、
Emulator 用とは別の場所に置きます。

### AIへの指示文

```text
sut-ec-mobile の Android アプリを、接続先サーバーを 192.168.1.10 にして(-Psutec.server.host.android)ビルドし直し、できた APK を ../sut-ec-mobile/build/android-physical/ にコピーして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

sut-ec-mobile のフォルダで実行します。

```bash
./gradlew :androidApp:assembleDebug -Psutec.server.host.android=192.168.1.10
mkdir -p build/android-physical
cp androidApp/build/outputs/apk/debug/androidApp-debug.apk build/android-physical/
```

</details>
<br>

Emulator 用の APK をあとでまた使うときは、`-P` を付けずにビルドし直します(実機用のコピーは残ります)。

期待する結果:

- ビルドが成功する
- `build/android-physical/androidApp-debug.apk` ができている

## 4. 計測用の実行プロファイルを作る

実機と実機用の APK を使う実行プロファイル `android-response` を作り、計測を有効にします。
合否を判定するテストに使う `android-run` とは別のプロファイルにします。計測では録画やテキストの可視性検証を使えず、
それらを有効にしたプロファイルでは run を始められないためです。デバイスも1台に固定します。

### AIへの指示文

```text
fleetest に、USB でつないでいる Android の実機を使う実行プロファイル android-response を作って。アプリプロファイルは android-physical-app で、APK は ../sut-ec-mobile/build/android-physical/androidApp-debug.apk、アプリ ID は com.sutec.mobile.android、表示名は「SUT Store」。実行プロファイルに responseMeasurement: true と responseRepeat: 5 を書いて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

作業フォルダで実行します(`--serial` はステップ 1 の識別子)。

```bash
../fleetest/.build/debug/fleetest profile setup --platform android --app-id com.sutec.mobile.android \
  --app-name "SUT Store" --app-ref android-physical-app --run android-response \
  --serial R5CT1234ABC --device-name "Pixel 8" \
  --app-path ../sut-ec-mobile/build/android-physical/androidApp-debug.apk
```

できた `TestProjects/project1/profiles/runs/android-response.json` に `responseMeasurement` と `responseRepeat` を追加します
(拡張のフォームで保存したプロファイルなどで `fmTextVisibilityCheck: true` が書かれている場合は、`false` に変えます)。

```json
{
  "app": "android-physical-app",
  "devices": [
    { "platform": "android", "machine": "local", "name": "Pixel 8", "kind": "physical", "serial": "R5CT1234ABC" }
  ],
  "responseMeasurement": true,
  "responseRepeat": 5
}
```

</details>
<br>

`responseRepeat` は、同じシナリオを続けて実行する回数です(既定 5・最大 50)。回数が多いほど中央値が安定します。

期待する結果:

- `profiles/runs/android-response.json` に `responseMeasurement: true` と `responseRepeat: 5` がある
- `fmTextVisibilityCheck: true` が書かれていない

## 5. 計測する

### AIへの指示文

```text
fleetest の android-response プロファイルで、クイックスタートで作った「商品詳細を開く」のシナリオを実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --profile android-response --scenario <クラス名>
```

`<クラス名>` はシナリオのクラス名(`TestProjects/project1/scenarios/` 配下の Swift ファイルの中にあります)です。

</details>
<br>

<img src="../images/response_measurement/ja/quickstart_run.png" width="720" alt="計測の run では、実機用の APK を端末に入れ、サーバーを起動し、同じシナリオを 5 回続けて回し、レポートに値が付く。操作のたびに描画が止まるのを待ち、アニメーションは残す。run の間デバイスモニターは止まる">

計測の run は次のように進みます。

- 実機用の APK を端末にインストールし、サーバーを起動します(クイックスタートの実行と同じです)。
- 同じシナリオを 5 回続けて実行します。操作のたびにアプリの描画が止まるのを待つ(最長 10 秒)ので、
  1回あたりの時間は通常の実行より長くなります。
- 端末のアニメーションは**有効のままにします**(通常の実行では止めます)。利用者が感じる時間を測るためです。
- run の間、デバイスモニターによる状態の確認と画面の配信は止まります。タイルが更新されなくても正常です。
- 合否は通常の実行と同じように判定します。シナリオが失敗した場合、失敗より後のステップは測れません。

期待する結果:

- 同じシナリオが 5 回続けて実行され、終了する

## 6. 結果を見る

シナリオのレポート(`TestProjects/project1/reports/`)の各ステップに、値が付きます。

```
- tap "商品A" · first frame 213 ms · ready 283 ms
```

- `first frame` = **最初のフレームまで**(タップしてから、アプリが最初に画面を描き直すまで)
- `ready` = **操作可能まで**(タップしてから、シナリオが次に操作する要素を押せるようになるまで)
- `ready` が数 ms の行があっても異常ではありません。次に押す部品が画面遷移の間も同じ位置にある場合は、遷移の最初から押せるためです。

期待する結果:

- レポートの操作のステップに `first frame` と `ready` の値が付いている

次に、5 回分の結果をまとめて確認します。

### AIへの指示文

```text
fleetest のレスポンス計測の結果を、ステップごとに中央値と前回との差で一覧にして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest results response
```

</details>
<br>

次の例のように、ステップごとに1行で表示されます。

```
scenario              step                                   device       host    n  median ms  p90 ms  busy  ready n  ready median ms  ready p90 ms  prev median ms  delta
--------------------  -------------------------------------  -----------  ------  -  ---------  ------  ----  -------  ---------------  ------------  --------------  -----
商品詳細を開く.S0010  s1 action tap tap "商品A" #1           R5CT1234ABC  my-mac  5  212        230     0     5        279              301           -               -
商品詳細を開く.S0010  s2 action tap tap "カートに入れる" #1  R5CT1234ABC  my-mac  5  177        190     0     5        10               15            -               -
商品詳細を開く.S0010  s2 action tap tap "戻る" #1            R5CT1234ABC  my-mac  5  91         98      0     0        -                -             -               -
```

列の読み方は、リファレンスの[レスポンス計測](../reference/running/response_measurement_ja.md)の「結果を見る」を参照してください。

期待する結果:

- ステップごとに 1 行ずつ、`n` が 5 の行が表示される

## 7. もう1度測って、差を見る

同じプロファイルでもう1度実行すると、`prev median ms` と `delta` に値が入ります。

```text
fleetest の android-response プロファイルで同じシナリオをもう1度実行して、前回との差を一覧にして。
```

```
... prev median ms  delta
... 212             +4 (+2%)
... 177             -3 (-2%)
```

- 比較の対象は、**同じ Mac・同じ端末**の run どうしだけです。
- `delta` は差を示すだけで、合否の判定には使いません。遅くなったかどうかは人が判断します。
- **計測の回数が少ないと、実際の差なのか、ばらつきなのかを区別できません。** 差が気になるときは `responseRepeat` を増やします
  (`--set responseRepeat=10` を付けると、その run だけ値を上書きできます)。
- アプリを変更した後に測るときは、ステップ 3 と同じ場所に APK をビルドし直してから実行します。

期待する結果:

- `prev median ms` と `delta` に値が入る

## iOS で測るとき

- [実機を追加する](../fleet/adding_physical_devices_ja.md)の「iOS」の手順(署名・`appPathPhysical`)を済ませ、ステップ 4 で iOS の実機を
  使うプロファイルを作ります。iOS のサンプルアプリは、`gradle.properties` の `sutec.server.host.ios` を Mac の LAN アドレスに書き換えてビルドします(このファイルの値が優先されるので、環境変数は使われません)。Simulator で使うときは `127.0.0.1` に戻します。
- 「最初のフレームまで」は Xcode の Instruments で記録するので、その端末を Instruments で記録できる状態にしておく必要があります。
- iOS では画面の要素を1回読むのに数百 ms かかるため、「操作可能まで」の値が**約 0.7 秒より短くなることはありません**。Android の数 ms という値と直接比べないでください。

## 次へ

- **自分のアプリで測る**: 実機を追加し([実機を追加する](../fleet/adding_physical_devices_ja.md))、アプリの接続先を実機から接続できるアドレスにして
  ([アプリが依存するサーバーを用意する](../own_app/preparing_server_ja.md)の「アプリの接続先を合わせる」)、ステップ 4〜7 を同じように行います。
- **定期的に測る**: 比較できるのは同じ Mac・同じ端末の結果だけです。実機をつなぐランナー機を1台決め、計測用プロファイルのデバイスの `machine` にそのマシン名を書きます([リモート実行](../fleet/remote_runners_ja.md))。
- **仕様**: [レスポンス計測](../reference/running/response_measurement_ja.md)・[実行プロファイルの設定項目](../reference/project/run_profile_ja.md)

### Link
- [index](../index_ja.md)
