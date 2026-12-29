# 実機を追加する

[in English](adding_physical_devices.md)

このページの `fleetest` は、作業フォルダで `../fleetest/.build/debug/fleetest` と読み替えてください([呼び方](../reference/tools/cli_ja.md#呼び方))。

本物の iPhone / Android(実機)をフリートに追加して、テストに使えるようにする手順です。実機は、USB でつないだ
Mac のデバイスとしてフリートに加わります。つなぐ先は、手元の Mac でもランナー機でもかまいません
(全体像は[フリートの考え方](concepts_ja.md))。

| ステップ | iOS | Android |
|---|---|---|
| 1. Mac を準備する(Mac ごとに1回) | 署名の設定・USB トンネル | adb の確認 |
| 2. 端末を準備する(端末ごとに1回) | デベロッパモード・自動ロック | USB デバッグ・画面ロック |
| 3. 実機用のアプリを用意する | 署名済みのビルド | ふだん使っている APK |
| 4. 実行プロファイルに入れる | 共通 | 共通 |
| 5. テストを実行する | 初回は端末で許可を3つ | — |

AIアシスタントへ指示するときは、つないだ端末を機種名で伝えてください(例:「USB でつないだ iPhone 15 を、fleetest の
実行プロファイル ios-physical に登録して」)。人の操作が必要なステップ(端末の設定・Xcode へのサインイン)は、
AIアシスタントには任せられません。自分で行ってください。

## 始める前に

| 必要なもの | 確認方法 |
|---|---|
| Xcode と、サインイン済みの Apple ID(iOS だけ) | `xcodebuild -version` |
| Apple Developer Program のチーム(iOS だけ)。無料の Personal Team では、約7日で署名の期限が切れます | Xcode → Settings → Accounts |
| Homebrew(iOS だけ。`libimobiledevice` のインストールに使います) | `brew --version` |
| Android SDK(adb)(Android だけ) | `adb version` |

## iOS

### 1. Mac を準備する

👉 **実機をつなぐ Mac で、1回だけ作業します。**

1. **USB トンネルを入れる**:
   ```bash
   brew install libimobiledevice
   ```
   `libimobiledevice` を入れないと、USB でつないでいても Wi-Fi(LAN)経由で通信します。LAN 経由では1往復の通信が約 10 倍遅くなり、
   途中で接続が切れることもあります。また、画面の内容とトークンが暗号化されずに LAN を流れます([ネットワークの露出とセキュリティ](../security/network_security_ja.md))。
2. **Xcode に Apple ID でサインインする**: Xcode → Settings → Accounts。テスト用のブリッジを実機に入れるために、
   開発用の署名が必要です。
3. **Team ID と bundle ID の接頭辞を設定する**: `~/.config/fleetest/config.json` に書きます。
   ```json
   {
     "developmentTeam": "ABCDE12345",
     "bundleIDPrefix": "io.github.yourname"
   }
   ```
   - `developmentTeam` は Apple Developer の Team ID(10 文字)です。署名証明書の OU の値で、次のコマンドで確認できます。
     `security find-identity` の括弧の中の値は証明書の ID で、Team ID ではありません。
     ```bash
     security find-certificate -c "Apple Development: <あなたの名前>" -p | openssl x509 -noout -subject
     ```
   - `bundleIDPrefix` は、自分のドメインか `io.github.<ユーザー名>` のような、他のチームと重ならない値にします。
     既定の `com.example` のままだと、他のチームの App ID と重複して署名に失敗することがあります。
     同じチームで複数の Mac を使うときは、同じ値に揃えます。
   - 環境変数 `FT_DEVELOPMENT_TEAM` / `FT_BUNDLE_ID_PREFIX` でも指定でき、設定ファイルより優先されます。
   - 署名の設定を Xcode の Signing & Capabilities で変えても反映されません。fleetest がビルドのたびに、ここで設定した値で上書きします。

期待する結果:

- `brew install libimobiledevice` が成功する
- `~/.config/fleetest/config.json` に `developmentTeam` と `bundleIDPrefix` が書かれている

### 2. 端末を準備する

👉 **端末ごとに1回だけ作業します。**

1. **USB で Mac につなぎ、「このコンピュータを信頼」で「信頼」を選びます。**
2. **デベロッパモードを ON にする**: 設定 → プライバシーとセキュリティ → デベロッパモード。端末が再起動します。
3. **自動ロックを無効にする**: 設定 → 画面表示と明るさ → 自動ロック → なし。画面が消えてスリープした端末を、fleetest から復帰させることはできません。
   待ち時間の長いステップの途中で画面が消えると、それ以降はアプリの起動が拒否されて実行が止まります。

期待する結果:

- 端末が USB でつながり、「信頼」済みで、デベロッパモードが ON、自動ロックが「なし」になっている

### 3. 実機用のアプリを用意する

実機には、**実機向けに署名したビルド**(`.ipa` または `.app`)が必要です。Simulator 向けのビルドはインストールできません
(`The executable contains an invalid signature` というエラーで失敗します)。

アプリプロファイルの `appPathPhysical` に、実機用のビルドのパスを書きます(VSCode 拡張では「実機用パッケージパス」)。
Simulator 用の `appPath` と両方を書いておけます([プロファイル](../reference/project/profiles_ja.md))。

#### AIへの指示文

```text
My Shop を iOS の実機向けに署名してビルドして(Team ID は <あなたの Team ID>)。できたら、アプリプロファイル ios-app の appPathPhysical にそのパスを書いて。
```

接続先のサーバーのアドレスをビルド時にアプリへ埋め込んでいる場合、実機から見た `127.0.0.1` は端末自身を指します。
Mac で動くサーバーに接続させるには、Mac の LAN のアドレスを埋め込んだビルドを使います。

そのサーバーが `compose.yaml` で宣言したサービスなら、実機を含む run では、サービスがこの Mac の全インターフェースに公開されます。
設定 `services.publishForPhysicalDevices` に Mac の LAN アドレスを書くと、この公開に同意したことになり、実機はそのアドレスでサービスに接続できます。
Android の実機に対しては、公開した TCP ポートごとに fleetest が `adb reverse` で転送を設定します。
設定する前に `adb reverse --list` で端末の転送を確認し、同じ宛先の転送があればそのまま使い、別の宛先の転送があれば run を止めます。
転送を設定できなかったときは状態を読み直し、転送が無いと確認できたときだけ警告します。端末が応答しなければ run を止めます。
詳しくは[アプリが依存するサービス](../reference/writing/services_ja.md)を参照してください。

期待する結果:

- アプリプロファイルの `appPathPhysical` に、実機向けに署名したビルドのパスが書かれている

## Android

### 1. Mac を準備する

Android SDK(adb)があれば、追加の準備は必要ありません。`adb devices` が動くことを確認します。

期待する結果:

- `adb devices` が動く

### 2. 端末を準備する

1. **USB デバッグを ON にする**: 設定 → デバイス情報 → ビルド番号 を7回タップして開発者向けオプションを表示し、
   設定 → システム → 開発者向けオプション → USB デバッグ を ON にします(項目の場所は機種によって違います)。
2. **USB で Mac につなぎ、「USB デバッグを許可しますか?」で「このパソコンからの USB デバッグを常に許可する」に
   チェックを入れて「許可」します。**
3. **`adb devices` で、端末が `device` と表示されることを確認します**(`unauthorized` と表示されるときは、2 の許可がまだ済んでいません)。
   ```
   List of devices attached
   R5CT1234ABC    device
   ```
4. **画面ロックを「なし」にする**: PIN やパターンのロックは adb から解除できません。画面が消えるまでの時間も十分に長くします。
   fleetest は、実行の前と各シナリオの前に画面を点灯してロック画面を閉じますが、PIN やパターンのロックは解除できません。

- fleetest は、テストを安定させるために端末の設定を変えます(アニメーションをオフにする、クラッシュ・ANR のダイアログを出さない、など)。
  **実機ではこの変更が残ります**。元に戻すときは、開発者向けオプションで設定し直してください。
- Play Protect の「アプリをセキュリティ確認のために送信しますか?」が出ないように、インストールの間だけ Play Protect の確認を無効にします。
  アプリが Google へ送られることはありません([installApp](../reference/commands/install_app_ja.md))。
- Wi-Fi で adb 接続した端末も、`adb devices` で `device` と表示されていれば、その識別子(`192.168.1.23:5555` など)を
  そのまま使えます。

期待する結果:

- `adb devices` に端末が `device` と表示される

### 3. 実機用のアプリを用意する

ふだん使っている APK をそのまま使えます。release 署名の APK もインストールできます。

期待する結果:

- 実機に入れる APK のパスが分かる

## 4. 実行プロファイルに入れる

### AIへの指示文

iOS の場合:

```text
USB でつないだ iPhone 15 を、fleetest の実行プロファイル ios-physical に登録して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

### VSCode 拡張で入れる

1. デバイスモニターの「プロファイル」タブで実行プロファイルを開き、「デバイスを追加」の「+」を押します。
2. 「デバイスを選択」の一覧に、**つながっている実機**が並びます(iOS は「機種 / 接続経路 / UDID」の形式)。
   ランナー機につないだ実機を使うときは、上部の「マシン:」でそのマシンを選びます。
3. 使う実機にチェックを入れて「OK」を押します。

### 実行プロファイルを直接編集する

実行プロファイルの `devices` に、`"kind": "physical"` と端末の識別子を書きます。

```jsonc
{ "devices": [
    { "platform": "ios", "machine": "local", "name": "iPhone 15", "kind": "physical",
      "udid": "00008130-000A1B2C3D4E5678" },
    { "platform": "android", "machine": "local", "name": "Galaxy S24", "kind": "physical",
      "serial": "R5CT1234ABC" } ] }
```

- **iOS の `udid`** は、`xcrun devicectl list devices` の詳細(`hardwareProperties.udid`)にある `00008130-…` の形の値です。
  同じ一覧の Identifier 列(`XXXXXXXX-XXXX-…` の形)は別の値なので、使えません。
- **Android の `serial`** は、`adb devices` の左の列です。
- つながっている実機とその識別子の一覧は、`fleetest api installed-devices` でも確認できます(`ios.physicalDevices` / `android.physicalDevices`)。
- `machine` は、実機をつないだ Mac のマシン名です(手元なら `"local"`)。

</details>
<br>

Android の場合:

```text
USB でつないだ Android の実機を、fleetest の実行プロファイル android-physical に登録して。
```

AIアシスタントは、つながっている実機から UDID(iOS)や serial(Android)を調べて登録します。ステップ3で用意した実機用のアプリのパス
(iOS は実機向けに署名したビルド)も、あわせて伝えてください。ランナー機につないだ実機を使うときは、
マシン名も伝えます。

期待する結果:

- 実行プロファイルの `devices` に、`"kind": "physical"` のデバイスが入っている

## 5. テストを実行する

### AIへの指示文

```text
実行プロファイル ios-physical で、シナリオ <シナリオ名> を実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
fleetest run --profile <実行プロファイル> --scenario <シナリオID>
```

</details>
<br>

デバイスモニターでは、実機のタイルに「実機」のバッジが付きます。タイルを右クリックして「ブリッジを起動」を選ぶと、テストを
実行せずにブリッジだけを起動することもできます。

期待する結果:

- シナリオが実機で実行される
- デバイスモニターの実機のタイルに「実機」のバッジが付く

### iOS の初回の許可

最初にブリッジを起動するとき、端末で次の確認が順に必要になります。**端末のロックを解除し、画面を見ながら**許可してください。

1. **開発元の証明書を信頼する**: 設定 → 一般 → VPN とデバイス管理 で、デベロッパ App の証明書を「信頼」します。
   証明書を作り直したときは、もう一度必要です。
2. **UI オートメーションを許可する**: ブリッジの起動中に Touch ID / パスコードの確認が出るので、認証してください。
   確認が出ないまま `Timed out while enabling automation mode` で止まるときは、設定 → デベロッパ → UI オートメーション が
   ON になっているかを確認し、端末を再起動してからもう一度起動します。
3. **ローカルネットワークの許可**: 「ローカルネットワーク上のデバイスを見つけることを許可しますか?」が出たら「許可」します。

- **端末をチームに登録した直後の1回は、署名に失敗することがあります**。もう一度起動すれば成功します。
- 無料の Personal Team で署名した場合、署名の期限は約7日で切れます。継続して使う Mac では、Apple Developer Program のチームで署名してください。

## ランナー機に実機をつなぐとき

ランナー機につないだ実機も、上と同じ手順で使えます。ただし、**ステップ1と2はランナー機の上で行います**
(ランナー機を直接操作するか、画面共有を使います)。iOS では、さらに次の3つの作業が必要です。

1. **Xcode へのサインインは、ランナー機の画面で行います。** SSH 経由ではできません。
   `developmentTeam` と `bundleIDPrefix` も、ランナー機の `~/.config/fleetest/config.json` に書きます。
2. **端末をチームに登録するために、ランナー機の画面から1回実行します。** 登録には Apple との通信が必要で、SSH 経由ではできません。
   画面共有でランナー機のターミナルを開き、その実機を使うテストを1回実行してください。1回目は署名に失敗することがありますが、
   もう一度実行すれば成功します。端末を別のものに替えたときも、この作業がもう一度必要です。
   先に手元の Mac から1回実行しておいてください(ステップ5)。プロジェクト・実行プロファイル・アプリは、
   この実行でランナー機へ送られます(署名で失敗してもかまいません)。実行プロファイルを変えたとき
   (`udid` を書き換えたときなど)も、同じように手元から実行し直します。
   ```bash
   cd ~/fleetest-runner/users/<あなたの issuerId>/work
   ~/fleetest-runner/fleetest/.build/debug/fleetest run --profile <実行プロファイル> --scenario <シナリオID>
   ```
   `issuerId` は、手元の `~/.config/fleetest/config.json` に書いた名前です。書いていない場合は、手元の Mac の
   `<ユーザー名>@<ホスト名>` になります。ランナー機で `ls ~/fleetest-runner/users/` を実行しても確認できます。
3. **署名の鍵を、SSH からでも使えるキーチェーンに置きます。** SSH で接続した直後はキーチェーンがロックされていて、
   ランナー機の画面でロックを解除しても、SSH の接続には反映されません。fleetest はビルドの前に、空のパスワードでキーチェーンのロック解除を試みます。
   そのため、署名の鍵をパスワードの無い専用のキーチェーンへ移し、そのキーチェーンを検索リストに追加します。次の作業はランナー機で行います。
   1. ランナー機の「キーチェーンアクセス」で、ログインキーチェーンの「自分の証明書」から
      「Apple Development: <あなたの名前>」を選び、「書き出す」で `.p12` ファイルに保存します。このとき、一時的なパスワードを付けます。
   2. ランナー機のターミナルで、専用のキーチェーンを作って取り込みます。
      ```bash
      KC=~/Library/Keychains/fleetest-signing.keychain-db
      security create-keychain -p "" "$KC"
      security import ~/Desktop/dev.p12 -k "$KC" -P "<1で付けたパスワード>" -T /usr/bin/codesign
      security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$KC"
      security set-keychain-settings "$KC"            # 引数なし = 自動ロックしない
      security list-keychains -d user -s "$KC" ~/Library/Keychains/login.keychain-db
      rm ~/Desktop/dev.p12                            # 書き出したファイルは消す
      ```
   移すのは開発用(Apple Development)の署名 ID だけにしてください。この運用が認められていない場合は、実機を使う
   テストをランナー機の画面(画面共有)から実行します。

- Wi-Fi でつないだ iPhone を使うときは、ランナー機と端末を同じサブネットに置き、アクセスポイントのクライアント隔離
  (プライバシーセパレータ)を無効にする必要があります。関係するのはランナー機側の LAN で、手元の Mac のネットワークは関係しません。
- 実機を使うランナー機でも `brew install libimobiledevice` を実行してください。
- サービス(compose.yaml)を使うアプリなら、ランナー機のマシン設定にも `services.publishForPhysicalDevices`(ランナー機の LAN アドレス)を書きます。run は、ランナー機のマシン設定を読み込みます。
- inapp-boost モードでアプリへ注入する in-app ブリッジは、実行を指示した側の Mac がアプリの証明書で署名し、テストと一緒にランナー機へ送ります。
  そのため、ランナー機のキーチェーンにアプリの署名の鍵が無くても inapp-boost モードで動きます(上の3の鍵は、XCUITest ブリッジのビルドに必要です)。

## 仮想デバイスとの違い

| 機能 | iOS 実機 | Android 実機 |
|---|---|---|
| 写真・動画を入れる(`addMedia`) | できません。Simulator で実行するか、端末に手動で入れます | できます |
| アプリのデータを消す(`clearAppData`) | アプリを入れ直して消します。許可した権限も消えます。`appPathPhysical` が必要です | できます |
| 録画 | 操作の前後に撮った画面のコマ送りになります(撮影1回に約 50ms) | 通常どおり録画できます |
| モード | inapp-boost モードは USB でつないだ実機だけで使えます。Wi-Fi だけでつないだ実機は、run の開始前に `needs a USB connection` で失敗します。その場合は、USB でつなぐか、xcuitest モードのプロファイルを使います。また、アプリが開発署名のもの(Xcode からビルドして入れたもの)である必要があります。注入するブリッジには、fleetest がアプリと同じ証明書で署名します。TestFlight・App Store 版のように inapp-boost モードを使えないアプリは xcuitest モードで実行され、run の終わりに `⚠️ … ran in xcuitest mode instead of inapp-boost mode — <理由>` の行が出ます | — |
| 端末の設定 | 自動ロックを「なし」にします | 画面ロックを「なし」にします。fleetest が変えた設定は残ります |
| 押すボタンの無いシステムアラート | 画面に残ることがあります(Simulator と違って、fleetest が起動し直して消すことはできません) | — |
| Safari の中の要素を読む | 端末で 設定 → Safari → 詳細 → Web インスペクタ を ON にします | — |

## うまくいかないとき

| メッセージ・症状 | 原因と対処 |
|---|---|
| `requires an Apple Developer Team ID` | `developmentTeam` が未設定です(iOS のステップ1の3) |
| `Cannot code-sign the bridge runner for a physical device` | 署名の設定が足りません。メッセージに続く `Detected:` に、不足しているもの(Xcode のアカウント・チーム・証明書・端末の登録 など)が表示されます |
| `No Account for Team` | Xcode に、`developmentTeam` のチームのアカウントがありません。Team ID を取り違えて、`security find-identity` の括弧の中の値を書いた場合にも、このエラーになります |
| `the keychain holding the signing key is locked` | ランナー機の署名の鍵を、SSH 経由では使えない状態です。「ランナー機に実機をつなぐとき」の3の手順で設定します |
| `Developer Mode is off on the device` | デベロッパモードを ON にします(iOS のステップ2) |
| `Developer App Certificate is not trusted` | 設定 → 一般 → VPN とデバイス管理 で証明書を信頼します |
| `Timed out while enabling automation mode` | 端末のロックを解除し、画面に出る確認で認証してから、もう一度起動します。確認が出ないときは 設定 → デベロッパ → UI オートメーション を確認し、端末を再起動します |
| `the iPhone is locked` | 端末のロックを解除し、自動ロックを「なし」にします |
| `no physical iOS device with that UDID` | USB の接続・「このコンピュータを信頼」・デベロッパモードを確認します。`udid` に Identifier 列の値を書いていないかも確認します |
| `Failed to read socket ID from device` | 端末の中でアプリの起動処理が止まっています。端末を手動で再起動してください |
| `The executable contains an invalid signature` | Simulator 向けのビルドをインストールしようとしています。`appPathPhysical` に実機向けのビルドを書きます |
| `is not visible to adb` | Android の USB の接続と、USB デバッグの許可を確認します。`adb devices` で `device` になっている必要があります |
| `could not unlock the lock screen` | Android の画面ロックを「なし」にします |
| `the in-app bridge (inapp-boost, port <ポート>) on a physical device needs a USB connection` | 実機が Wi-Fi だけでつながっています。USB ケーブルでつなぐか、xcuitest モードの実行プロファイルを使います |
| `Connection to the driver was refused`(iPhone) | 通信が途中で切断されました。Wi-Fi(LAN)経由のときに起きやすい問題です。`brew install libimobiledevice` を実行して USB 経由で通信できるようにし、`fleetest bridge down --port <ポート>` でブリッジを止めてから、もう一度テストを実行します。ブリッジは実行時に自動で起動し直されます |

### Link
- [index](../index_ja.md)
