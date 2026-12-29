# テスト対象アプリを用意する

[in English](preparing_app.md)

自分のアプリを fleetest に登録します。登録先は、サンプルアプリ(SUT Store)の `project1` とは別の、新しいテストプロジェクトにします
(`project1` に登録すると、サンプルの登録が上書きされます)。

用意するもの:

- アプリの表示名
- iOS の bundle ID と Android の applicationId
- アプリのソース、または Simulator・Emulator 向けにビルド済みの `.app`・`.apk`

## 1. アプリを登録する

### AIへの指示文

```text
fleetest のテストプロジェクト myshop を新しく作り、自分のアプリを登録して。
アプリの表示名は「My Shop」。アプリ ID は iOS が com.example.myshop、Android が com.example.myshop.android。
アプリのソースは ~/src/myshop にある。iOS Simulator 向けと Android Emulator 向けにビルドして使って
(React Native のアプリなら Release 構成でビルドして)。
デバイスには、この Mac で使える最新 OS の Simulator / Emulator を選んで。
作成した実行プロファイルの名前を報告したら終わりにして。テストは実行しなくてよい。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

先にアプリをビルドします。iOS Simulator 向けなら、`xcodebuild -scheme <スキーム> -sdk iphonesimulator -configuration Debug -derivedDataPath build build` を実行すると、
`build/Build/Products/Debug-iphonesimulator/<アプリ名>.app` ができます。React Native では `-configuration Release` でビルドすると、`Release-iphonesimulator` に出力されます。CocoaPods を使う構成なら `-workspace <名>.xcworkspace` を指定します。
続いて、作業フォルダで次のコマンドを実行します。`--app-path` には、できた .app のパスを渡します。

```bash
../fleetest/.build/debug/fleetest project create myshop
../fleetest/.build/debug/fleetest profile setup --project myshop --platform ios --app-id com.example.myshop \
  --app-name "My Shop" --auto-device --app-path ~/builds/MyShop.app
../fleetest/.build/debug/fleetest profile setup --project myshop --platform android --app-id com.example.myshop.android \
  --app-name "My Shop" --auto-device --app-path ~/builds/myshop-debug.apk
```

Android のシステムイメージが未導入なら、`profile setup` に `--accept-licenses` を付けます。

</details>
<br>

- 表示名には、ホーム画面でアイコンの下に出る名前をそのまま指定します。
- ビルド済みのアプリがあるなら、ソースの代わりにそのパス(`.app` / `.apk`)を伝えます。
- 以降の指示にも、テストプロジェクト名(`myshop`)を添えます。

期待する結果:

- AIアシスタントが実行プロファイル名(`ios-run` など)を報告します。
- VSCode では、コマンドパレットの `fleetest: プロジェクトを選択` で `myshop` に切り替えると、デバイスモニターの「プロファイル」タブに実行プロファイルが表示されます。

## 2. アプリを作り直したとき

アプリをビルドし直しても、パスが同じなら何もする必要はありません(テストを実行するたびに確認し、アプリが変わっていればインストールし直します)。
パスやファイル名が変わったときだけ、次のように指示します。

### AIへの指示文

```text
fleetest のテストプロジェクト myshop のアプリプロファイルにある iOS のアプリのパスを、~/builds/MyShop-2.0.app に変えて。
```

期待する結果:

- アプリプロファイルの iOS のアプリのパスが `~/builds/MyShop-2.0.app` になります。

設定できる項目:

- [プロファイル](../reference/project/profiles_ja.md)
- [実行プロファイルの設定項目](../reference/project/run_profile_ja.md)

<br>

次へ: [アプリが依存するサーバーを用意する](preparing_server_ja.md)

### Link
- [index](../index_ja.md)
