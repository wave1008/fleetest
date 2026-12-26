# キーボードの検証(keyboardIsShown, keyboardIsNotShown)

[in English](keyboard_assertion.md)

ソフトキーボードの表示/非表示を検証します。開閉はアニメーションを伴うため、どちらも `waitSeconds` までポーリングします。省略すると実行プロファイルの既定の待ち時間(標準 5 秒)です。

## 関数

| 関数 | 説明 |
|---|---|
| `keyboardIsShown(waitSeconds:)` | ソフトキーボードが表示されていることを検証します。 |
| `keyboardIsNotShown(waitSeconds:)` | ソフトキーボードが非表示であることを検証します。 |

## 例

```swift
tap("#email")
keyboardIsShown()
tap("#login_btn")
keyboardIsNotShown()
```

## 注意点

- **「表示」「非表示」の決め方。** ブリッジが申告するキーボードの枠で決めます。枠が画面の下端の外にある
  (隠れた・最小化したキーボード)なら非表示、枠が画面の中にあれば表示と読みます。枠の申告が無いときは、
  ブリッジの表示/非表示のフラグを使います。どちらも無ければ不明で、不明を非表示と読んで嘘の成功にはしません:
  `keyboardIsNotShown` は「cannot determine the keyboard state」で失敗し、キーボードが見えている間は
  「keyboard is still shown」で失敗します。iOS の xcuitest モードでは、ブリッジが非表示を確定できる答えを返さない
  ことがあり、その場合 `keyboardIsNotShown` は「cannot determine the keyboard state」で失敗します。
  キーボードが閉じたことを確認したいシナリオは、inapp-boost モード(または Android)で書いてください。
  iPad の数字の欄がテンキーを吹き出しで出していて、画面から吹き出ししか読めないとき(xcuitest モード)も、表示と読みます。

- **`keyboardIsNotShown` は `notExist` と同じ「無い」の検証です。** シナリオがテスト対象のアプリを止めた後(`terminateApp()`・`removeApp()`・`clearAppData()`)は、止めたアプリにキーボードは無いので、注記 `absence-on-stopped-app`(iOS)/ `absence-checked-on-another-app`(Android)付きで通ります。`home()` / `back()` / `appSwitcher()` でアプリを離れた後は、別の画面のキーボードをテスト対象のアプリの答えにしないため、アプリが前面に戻るまで失敗にします(`The app under test is not in the foreground …`。両 OS とも)。

### Link
- [index](../../index_ja.md)
