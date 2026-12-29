# サーバーを確認する

[in English](preparing_app_server.md)

SUT Store のサーバー(API サーバーと PostgreSQL)は、クイックスタートで fleetest に宣言済みです。宣言したサーバーは、
`fleetest run` のたびに自動で起動し、run が終わると止まります。run の前から `services up` で起動していた場合は、run がいったん止めて
自分で起動し直し、終わった後に元のように起動しておきます。詳しい仕様は[アプリが依存するサービス](../reference/writing/services_ja.md)にあります。

## 1. 宣言を見る

### AIへの指示文

```text
project1 で使用するサーバーの情報を教えて。
```

期待する結果:

- サービス `server` と `db` の情報が表示されます。

## 2. 起動して確認する

### AIへの指示文

```text
project1 で使用するサーバーを起動して。
公開ポートの /health が ok を返すことを確認して。
services down して、結果を報告して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest services up --project project1
curl http://127.0.0.1:8090/health     # 印字された公開ポートへ
../fleetest/.build/debug/fleetest services down --project project1
```

</details>
<br>

- MCP の許可ダイアログが表示された場合は許可してください。

期待する結果:

- `/health` が `{"status":"ok"}` を返したこと(公開ポートは 8090)と、`fleetest services down` でサーバーが止まったことが報告されます。

関連:

- [アプリが依存するサービス](../reference/writing/services_ja.md)
- [シナリオから外部へ通信する](../reference/writing/network_access_ja.md)
- [自分で機能を追加する](../reference/writing/extending_ja.md)

<br>

次へ: [テストを作る](creating_tests_ja.md)

### Link
- [index](../index_ja.md)
