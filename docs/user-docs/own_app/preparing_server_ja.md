# アプリが依存するサーバーを用意する

[in English](preparing_server.md)

自分のアプリ(例: テストプロジェクト myshop)が使うサーバー・DB・スタブサーバー・フェイクサーバーを、コンテナにして fleetest に宣言します。
既存のサーバーへそのまま接続するだけなら、この手順は必要ありません。宣言の確認方法と起動の流れは、サンプルアプリを使った[チュートリアル](../tutorial/preparing_app_server_ja.md)にあります。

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

- `services up` で公開ポートが表示され、`/health` が ok を返します。
- `services down` の後は、`services status` に `leases: none` と出て、コンテナが表示されなくなります(名前付きボリュームとイメージは残ります)。ボリューム(中のデータを含む)は `services reset` で削除します。イメージは `reset` では削除されないので、`container image rm` / `docker image rm` で削除してください。

サーバーのエラーや遅延を再現したいときや、決済サービスのようにテスト環境に本物を用意できないサーバーがあるときは、
[サーバーのエラーや特別な状態を再現する](simulating_server_ja.md)を参照してください。

## 2. アプリの接続先を合わせる

アプリの接続先は、iOS Simulator 向けのビルドでは 127.0.0.1、Android Emulator 向けのビルドでは 10.0.2.2 にします(上の指示文に含めてあります)。
実機の場合は OS によって異なります。

- iOS の実機: この Mac の LAN アドレスを接続先としてビルドに埋め込みます。マシン設定 `services.publishForPhysicalDevices` も必要です
  (実例は[アプリの反応の速さを測る](../response/measuring_app_response_ja.md)のステップ 2〜3 にあります)。
- Android の実機: マシン設定 `services.publishForPhysicalDevices` が必要です(実機を含む run は、この設定が無いと始まりません)。`adb reverse` が設定されるので、127.0.0.1(iOS Simulator 向けと同じアドレス)を接続先として埋め込んだ Android のビルドなら、サーバーに接続できます。LAN アドレスを埋め込んでも構いません。Emulator 向けの 10.0.2.2 のビルドでは接続できません。

## 3. 自分で書く必要があるもの

次のものは AIアシスタントに書かせず、自分で書きます。

- パスワード・トークンなどの秘密情報は `~/.config/fleetest/secrets/<プロジェクト>.env` に書きます。
- コンテナは、許可したドメイン以外の外部ネットワークとは通信できません。許可するドメインは、マシン設定の `sandbox.allowedDomains` に書きます。

サーバーのプログラムを直したときは、同じ名前でイメージをビルドし直すよう AIアシスタントに指示します。

関連:

- [アプリが依存するサービス](../reference/writing/services_ja.md)
- [シナリオから外部へ通信する](../reference/writing/network_access_ja.md)
- [自分で機能を追加する](../reference/writing/extending_ja.md)

<br>

次へ: [ログインが必要なアプリをテストする](logging_in_ja.md)

### Link
- [index](../index_ja.md)
