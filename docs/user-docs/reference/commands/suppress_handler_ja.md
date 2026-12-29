# suppressHandler, useHandler, disableHandler, enableHandler

[in English](suppress_handler.md)

宣言済みの [`irregularHandler`](./irregular_handler_ja.md) と [`iosAlertHandler`](./ios_alert_handler_ja.md) による自動クローズを一時的に止め、
シナリオ自身がモーダルやアラートを操作できる区間を作ります。

## 関数

| 関数 | 説明 |
|---|---|
| `suppressHandler { }` | ブロックの中では、宣言済みの割り込みを自動で閉じません。シナリオ自身がモーダルを検証・操作できるようになります。**ブロック形**なので、途中で失敗しても、ブロックを抜けるときに必ず自動クローズが再開します。 |
| `useHandler { }` | `suppressHandler`(または `disableHandler()`/`enableHandler()` の間)の内側で、そのブロックの中だけ自動クローズを再開します。 |
| `disableHandler()` | `enableHandler()` まで宣言済みの割り込みを自動で閉じなくします。`suppressHandler` と違い、`condition` / `action` / `expectation` のブロックをまたいで使えます。 |
| `enableHandler()` | `disableHandler()` が止めていたものを再開します。 |

## 例

```swift
func beforeEach() {
    irregularHandler("#promo_modal", dismiss: "#btn_promo_close")   // 宣言は beforeEach のままでよい
}

suppressHandler {
    exist("#promo_modal")          // 出たことを検証する
    tap("#btn_promo_detail")       // 自分で操作する
}                                   // 抜けたら自動クローズが戻る
```

`condition` / `action` / `expectation` をまたいで自動クローズを止めるときは、`disableHandler()` / `enableHandler()` を使います
(`suppressHandler { }` は1つのブロックの内側にしか書けません)。

```swift
condition {
    disableHandler()
    exist("#promo_modal")       // 出たことだけ確認しておく
}.action {
    tap("#btn_promo_detail")    // 別のブロックでも止まったまま
}.expectation {
    exist("#detail_screen")
    enableHandler()             // ここから自動クローズが戻る
}
```

## 注意点

- **`suppressHandler { }` はブロック形**なので、途中で失敗しても、抜けるときに自動クローズが
  再開します。モーダルの検証や操作が1つのブロックに収まるときは、こちらを使ってください。
- **`condition` / `action` / `expectation` をまたいで使えるのは `disableHandler()` / `enableHandler()`
  だけ**です。`condition {}` でモーダルの存在を確認し、`action {}` で操作したいときなどに
  使います。
- **`useHandler { }` は、そのブロックの中だけ自動クローズを再開します**。外側の抑止(`suppressHandler`
  または `disableHandler()`)は続いているので、`useHandler { }` のブロックを抜けると、再び自動クローズが止まります。
- **自動クローズを抑止しても、アプリが割り込みを出すこと自体は止められません。** 止まるのは、ツールが割り込みを
  閉じる動作だけです。モーダルが出ている間に送ったタップは、割り込みに遮られることが
  あります。遮られた操作の扱いは [irregularHandler](./irregular_handler_ja.md) を参照して
  ください。
- 抑止している間にステップが失敗すると、失敗の注記に
  「a declared interruption was on screen but automatic closing is suppressed here」が
  追加されます。成功したステップには何も追加されません。
- **`disableHandler()` の後に `enableHandler()` を呼び忘れると、抑止はシナリオの終わりまで
  続きます。** シナリオが中断した場合も、その後に実行される `afterEach()` まで抑止が続くので、
  片付けの最中に出た割り込みは自動では閉じられません。これを避けたい場合は、ブロック形の `suppressHandler { }` を
  使ってください。
- **iOS のシステムアラート([iosAlertHandler](./ios_alert_handler_ja.md) の登録)も、抑止中は閉じません。** ただし、アラートがアプリを
  覆っているかどうかの確認は続きます。覆われたままアプリを操作・検証するステップは、アラートが消えるのを待ち、消えなければ失敗します
  (失敗メッセージに「Automatic closing is suppressed here」と出ます)。アラートのボタンを指定する `tap("許可")` などは、抑止中もそのまま使えます。

### Link
- [index](../../index_ja.md)
