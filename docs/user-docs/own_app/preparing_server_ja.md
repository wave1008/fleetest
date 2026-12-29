# アプリが依存するサーバーを用意する

[in English](preparing_server.md)

自分のアプリ(例: テストプロジェクト myshop)が使うサーバー・DB・スタブサーバー・フェイクサーバーを、コンテナにして fleetest に宣言します。
既存のサーバーへそのまま接続するだけなら必要ありません。宣言の読み方と起動の流れは、サンプルアプリでの[チュートリアル](../tutorial/preparing_app_server_ja.md)にあります。

## 1. サーバーを宣言して確認する

### AIへの指示文

```text
<サーバーのフォルダ> の Dockerfile からイメージ myapp-server:local をビルドし、fleetest のテストプロジェクト myshop の
TestProjects/myshop/workspace/scripts/compose.yaml に宣言して。Dockerfile が無ければ作って(ビルド段と実行段を分け、
実行段には healthcheck で /health を読むコマンド(curl か wget)を入れる)。公開ポートは 127.0.0.1:8080。healthcheck を書いて。
Apple Container を使うなら、先に `container builder stop && container builder start --cpus 6 --memory 8g` でビルダー VM を増やして。
アプリの接続先は、iOS Simulator 向けのビルドでは http://127.0.0.1:8080、Android Emulator 向けでは http://10.0.2.2:8080 に
なるようビルド設定で切り替えられるようにして、両方ビルドし直してアプリプロファイルのパスを更新して。
fleetest services up --project myshop で起動して、/health が ok を返すことを確認したら services down して、結果を報告して。
```

期待する結果:

- `services up` が公開ポートを印字し、`/health` が ok を返します。
- `services down` の後は、`services status` に `leases: none` と出て、コンテナが並ばなくなります(名前付きボリュームとイメージは残ります。消すのは `services reset`)。

サーバーのエラーや遅延をシナリオで検証したいときは、そのサービスに `x-fleetest-stub: true` を足してください。シナリオの
`stub` で応答を差し替えられるようになり、アプリは変更しません([サーバーの応答の差し替え](../reference/commands/stub_ja.md))。

フェイクサーバーは、コンテナを用意せずに、シナリオの中に書くこともできます。登録した内容が一覧に表示されるような、状態のある動作も
再現できます([状態を持つフェイクサーバー](../reference/commands/fake_ja.md))。決済サービスのように、テスト環境に本物を用意できない
サーバーの場合は、compose.yaml の `x-fleetest-fakes` にアドレスを書き、アプリの接続先をそのアドレスに変更します
([本物のサーバーが無い場合](../reference/commands/fake_ja.md#本物のサーバーが無い場合))。

## 2. アプリの接続先を合わせる

iOS Simulator 向けは 127.0.0.1、Android Emulator 向けは 10.0.2.2 を向けます(上の指示文に含めてあります)。
実機は OS で分かれます。

- iOS の実機: この Mac の LAN アドレスを焼き込んだビルドにします(マシン設定 `services.publishForPhysicalDevices` も必要です。
  [アプリの反応の速さを測る](../response/measuring_app_response_ja.md)のステップ 2〜3 に実例)。
- Android の実機: マシン設定 `services.publishForPhysicalDevices` が必要です(実機を含む run は、これが無いと始まりません)。`adb reverse` が張られるので、接続先は 127.0.0.1(iOS Simulator 向けと同じアドレス)を焼き込んだ Android のビルドで届きます。Emulator 向けの 10.0.2.2 のビルドでは届きません(LAN アドレスでも可)。

## 3. 自分で書く必要があるもの

AIアシスタントには書かせません。

- パスワード・トークンなどの秘密は `~/.config/fleetest/secrets/<プロジェクト>.env` に置きます。
- コンテナは外部ネットワークへ出られません。出す先のドメインはマシン設定の `sandbox.allowedDomains` に書きます。

サーバーを直したら、同じ名前でイメージをビルドし直すよう指示します。

関連:

- [アプリが依存するサービス](../reference/writing/services_ja.md)
- [シナリオから外部へ通信する](../reference/writing/network_access_ja.md)
- [自分で機能を足す](../reference/writing/extending_ja.md)

<br>

次へ: [ログインが必要なアプリをテストする](logging_in_ja.md)

### Link
- [index](../index_ja.md)
