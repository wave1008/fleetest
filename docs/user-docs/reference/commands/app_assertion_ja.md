# アプリの検証(appIs)

[in English](app_assertion.md)

フォアグラウンドのアプリを検証します。

## 関数

| 関数 | 説明 |
|---|---|
| `appIs(id, waitSeconds: 15)` | フォアグラウンドのアプリが `id`(iOS は bundle ID、Android は package 名)と一致することを、`waitSeconds` までポーリングしながら検証します。 |

## 例

```swift
tap("#open_maps_btn")
appIs("com.example.maps")
```

## 注意点

- アプリに別名を付ける機能はないので、bundle ID / package 名を直接書きます。
- Android では、失敗メッセージに、実際にフォアグラウンドにあるアプリの package 名が含まれます。iOS では、前面にあるアプリの
  bundle ID を取得する手段が無いため、失敗メッセージに含まれません。
- Android で前面のアプリを取得できない間は、`waitSeconds` まで待ちます。それでも取得できなければ、「読めなかった」という理由で失敗します。

### Link
- [index](../../index_ja.md)
