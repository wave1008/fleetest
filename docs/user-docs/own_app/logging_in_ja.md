# ログインが必要なアプリをテストする

[in English](logging_in.md)

自分のアプリ(例: テストプロジェクト myshop)のテスト用アカウントを登録し、ログインの手順をまとめます。

## 1. パスワードを保存する(自分で書く)

パスワードはリポジトリに入れず、この Mac のファイルに保存します。AIアシスタントには書かせず、自分で書きます。

`~/.config/fleetest/dataset/<テストプロジェクト名>/accounts.json` に書きます。テストプロジェクト `myshop` なら次の場所です。

`~/.config/fleetest/dataset/myshop/accounts.json`:

```json
{
  "[account1]": { "id": "alice@example.com", "password": "..." }
}
```

## 2. アカウントを登録し、ログインをまとめる

### AIへの指示文

```text
fleetest のテストプロジェクト myshop に、自分のアプリのテスト用アカウントを [account1] として登録して(ID とパスワードは書かず、この Mac の ~/.config/fleetest/dataset/myshop/accounts.json に置いてある)。
ログインの手順を独自コマンド login にまとめて、ログイン ID は account("[account1].id")、パスワードは account("[account1].password") で読んで。ログイン後に残る状態は、各テストの afterEach で元に戻して。
```

期待する結果:

- `scenarios/` に `login` 関数(`@FTCommand` 付き)が追加されます。

## 3. テストごとにアカウントを分ける

同じアカウントを複数のデバイスで同時に使うと、カートや注文履歴など、サーバー側の状態が混ざってテストが失敗します。

### AIへの指示文

```text
fleetest のテストプロジェクト myshop で、サーバー側の状態を変えるシナリオが、同じアカウントを使っていないか確認して。
使っていたら、シナリオごとに別のアカウントを使うように直して。足りないアカウントは一覧にして報告して(パスワードは私が置く)。
```

## パスワードをレポートに残さない(任意)

既定では、入力したパスワードがレポート・実行ログ・結果 JSON にそのまま残ります。この Mac の `~/.config/fleetest/config.json` に
`"redactAccountValues": true` を自分で書くと、レポート・実行ログ・結果 JSON の中の `account()` の値が `***` に置き換えられます(スクリーンショットに写った文字は隠せません)。

詳しく:

- [テストデータ・アカウント](../reference/commands/dataset_ja.md)
- [独自コマンド](../reference/testclass/custom_commands_ja.md)
- [テストコードを書くときの便利機能](../reference/writing/helpers_ja.md)

<br>

次へ: [テストを作って実行する](creating_and_running_ja.md)

### Link
- [index](../index_ja.md)
