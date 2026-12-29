# スモークと回帰を分けて実行する

[in English](smoke_and_regression.md)

テストを、毎回実行する短い一式(スモーク)と、すべてのテストを実行する一式(回帰)に分けます。シナリオの書き換えは必要ありません。
ここでは、クイックスタートで作った「商品詳細を開くテスト」をスモーク、すべてのテストを回帰とします。

## 1. フォルダに分ける

### AIへの指示文

```text
project1 の scenarios/ の下に smoke フォルダを作って、商品詳細を開く.swift を移して。カートに追加する.swift は移さないで。
移したらコンパイルが通ることを確認して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
mkdir TestProjects/project1/scenarios/smoke
mv TestProjects/project1/scenarios/商品詳細を開く.swift TestProjects/project1/scenarios/smoke/
```

シナリオの ID(`クラス名.メソッド名`)は、フォルダを移しても変わりません。

</details>
<br>

期待する結果:

- `scenarios/smoke/` に `商品詳細を開く.swift` が入ります。
- `カートに追加する.swift` は `scenarios/` 直下に残ります。

## 2. フォルダ単位で実行する(スモーク)・すべて実行する(回帰)

### AIへの指示文

```text
project1 の ios-run プロファイルで、smoke フォルダのシナリオだけを実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --project project1 --profile ios-run --folder smoke
```

`--folder` には `scenarios/` 直下のサブフォルダの名前を渡します。`--folder` は複数回指定でき、`--scenario` や `--failed` とも併用できます。
フォルダを指定しなければ、すべてのシナリオを実行します。

</details>
<br>

期待する結果:

- `smoke` の中の1本(商品詳細を開くテスト)だけが実行されます。

続けて、フォルダを指定せずにすべてのシナリオを実行し(回帰)、本数の違いを確認します。

### AIへの指示文

```text
project1 の ios-run プロファイルで、全部のシナリオを実行して。
```

期待する結果:

- 3本(商品詳細を開くテストの1本 + カートに追加するテストの2本)が実行されます。

<br>

次へ: [VSCode で見る](watching_in_vscode_ja.md)

### Link
- [index](../index_ja.md)
