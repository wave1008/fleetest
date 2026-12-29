# キーボードの検証(keyboardIsShown, keyboardIsNotShown)

[in English](keyboard_assertion.md)

ソフトキーボードの表示/非表示を検証します。キーボードの開閉にはアニメーションがあるため、どちらのコマンドも `waitSeconds` までポーリングします。省略したときは、実行プロファイルの既定の待ち時間(標準 5 秒)になります。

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

- **「表示」「非表示」の決め方。** ブリッジが報告するキーボードの枠の位置で判定します。枠が画面の下端より外にあれば
  非表示(キーボードが隠れているか、最小化されている状態)、画面の中にあれば表示とみなします。枠の報告が無いときは、
  ブリッジが返す表示/非表示のフラグを使います。どちらも無ければ不明とします。誤って成功にしないように、不明を非表示とはみなさず、
  `keyboardIsNotShown` は「cannot determine the keyboard state」で失敗します。キーボードが見えている間は、
  「keyboard is still shown」で失敗します。iOS の xcuitest モードでは、非表示だと確定できる情報をブリッジが返さない
  ことがあり、その場合も `keyboardIsNotShown` は「cannot determine the keyboard state」で失敗します。
  キーボードが閉じたことを確認したいシナリオは、inapp-boost モード(または Android)で実行してください。
  iPad の数字の入力欄がテンキーを吹き出しで表示し、画面から吹き出しの情報しか取得できないとき(xcuitest モード)も、表示とみなします。

- **`keyboardIsNotShown` は、`notExist` と同じく「無い」ことの検証です。** シナリオがテスト対象のアプリを止めた後(`terminateApp()`・`removeApp()`・`clearAppData()`)は、止めたアプリにキーボードは無いので成功し、注記 `absence-on-stopped-app`(iOS)/ `absence-checked-on-another-app`(Android)が付きます。`home()` / `back()` / `appSwitcher()` でアプリを離れた後は、アプリが前面に戻るまで `The app under test is not in the foreground …` で失敗します(両 OS とも)。別の画面のキーボードの状態を、テスト対象のアプリの状態と取り違えないようにするためです。

### Link
- [index](../../index_ja.md)
