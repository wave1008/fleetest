# 画像で探す(findImage, findImages, existImage)

[in English](find_image.md)

学習用画像に最も近い見た目の要素を、画面の中から探します。
id もラベルも持たないアイコンのように、セレクタで指定できない要素を取得するときに使います。
`existImage` は、同じ探し方で、画像が画面にあることを検証します。

## 関数

| 関数 | 説明 |
|---|---|
| `findImage(label, threshold:, aspectRatioTolerance:, waitSeconds:, scroll:, maxSwipes:)` | 学習用画像に最も近い要素を1つ取得します。見つからなくても失敗せず、空の要素を返します(`.isEmpty` で分岐します)。`waitSeconds` は既定 0 で、今の画面を1回だけ確認します。画像が出るのを待つときは `findImage` の `waitSeconds` に秒数を渡します(`findImages` には `waitSeconds` が無く、待ちません)。 |
| `findImages(label, threshold:, aspectRatioTolerance:)` | 距離が `threshold` を下回る要素を、近い順にすべて返します(`[FTElement]`)。今の画面を1回だけ確認します(待つことも、スクロールすることもありません)。`threshold: nil` を渡すと、距離で絞り込みません。 |
| `existImage(label, threshold:, aspectRatioTolerance:, waitSeconds:, scroll:, maxSwipes:)` | 学習用画像が画面にあることを検証します。探し方は `findImage` と同じで、**見つからなければ失敗**します。見つけた要素を返します。`waitSeconds` を省略すると、画像が出るのを実行プロファイルの既定の待ち時間まで待ちます(`exist` と同じです)。 |
| `element.tap(holdSeconds:, maxGestureSeconds:, settle:)` | 取得した要素をタップします。`findImage` / `findImages` で取得した要素は、見つけた枠の中心を座標でタップします。`holdSeconds` を 0 より大きくすると長押しになります(上限は既定 10 秒で、`maxGestureSeconds:` を渡すと、その1回だけ最大 60 秒まで延ばせます)。 |

## 例

```swift
findImage("[Camera Icon]").tap()

let icon = findImage("[Camera Icon]", waitSeconds: 3)
if icon.isEmpty {
    // 見つからなかったとき
}

findImage("[Share Icon]", scroll: .down).tap()

let stars = findImages("[Star Icon]")
stars.first?.tap()

existImage("[Camera Icon]")
existImage("[Share Icon]", scroll: .down).tap()
```

## 注意点

- 実行の記録には、距離と、比べた候補の数が出ます(見つからなかったときは、最も近かった候補の距離)。`threshold` を決めるときの目安にしてください。
- **文字だけが違う同じ形の部品(リストの行など)は見分けにくいです。** 距離が既定の `threshold`(0.15)を下回って
  別の行を取得することがあります。こうした部品を探すときは、記録に出た距離を参考に `threshold` を小さくしてください(例: `threshold: 0.03`)。
- **学習用画像は、テストを実行する端末の OS の版・画面の倍率ごとに用意してください。** 同じ行でも OS の版が違うと、文字の
  描き方の違いで距離が大きくなります(見た目では分からない差でも大きくなります)。同じ OS の版の端末どうしなら距離はほぼ0です。
  `findImage` / `existImage` はラベルのフォルダにある学習用画像をすべて試すので、版ごとの学習用画像を同じフォルダへ追加するだけで
  両方の端末で取得できます(`threshold` を小さくしたまま使えます)。`findImages` も同じです。
  オン / オフのように状態で見た目が変わる部品も、両方の学習用画像を置けば、どちらの状態の要素も返します。
- **画面の幅が違う機種では、距離が `threshold` を超えて見つからないことがあります。** 横幅いっぱいに広がる部品などは、
  電話とタブレット、縦向きと横向き、折りたたみ端末を開いたときと閉じたときで、大きさや形が変わります。
  テストを実行する機種や向きごとの学習用画像を、同じラベルのフォルダへ追加してください。
- **バリアントの run では、そのバリアントで撮った学習用画像も同じラベルのフォルダへ追加します。** 外観や文字サイズが変わると
  同じ部品の見た目も変わります。照合に使った学習用画像(見つからなければ最も近かったもの)のファイル名は、実行ログと結果の注記に出ます。
  バリアントの run で `existImage` が失敗したときは、「そのバリアントで撮った画像(ファイル名に `-variant-<名前>` が付いたもの)があるかどうか」がエラーメッセージに出ます。`findImage` / `findImages` では出ないので、記録の注記(`nearest template …`)で、使った学習用画像のファイル名を確認してください。
  そのバリアントの画像が無いときは、AI アシスタントが MCP の `ft_capture_element` に `variant` を付けて追加で撮れます(端末をそのバリアントの表示条件にして撮り、終わりに元へ戻します)。
  既に画像があるのに一致しないときは、追加で撮らず、画面が崩れていないかを確認してください(崩れた画面を正解として取り込まないためです)。
- `findImage` の `waitSeconds` の既定は 0 で、今の画面を1回だけ確認します(実行プロファイルの既定の待ち時間には従いません)。`findImages` は待ちません。`existImage` は実行プロファイルの既定の待ち時間に従います。画面が切り替わった直後など、
  画像が出るのを待つときは `findImage` に `waitSeconds: 3` のように秒数を渡してください。スクロールしながら探すときは、位置ごとに1回だけ確認します。
- `existImage` が失敗したときは、エラーメッセージに最も近かった距離と `threshold` が出ます。判定に使ったスクリーンショットは、レポートの
  そのステップに添えられます。待っている間は、スクリーンショットを撮り直して比べます。
- `withScrollDown { }` などの中では、`findImage` も `existImage` もスクロールしながら探します。今の画面だけを確認するときは
  `scroll: .noScroll` を渡します(`existImage("[Icon]", scroll: .noScroll)`)。
- スクロールしながら探すときは `scroll:` を渡します(`findImage("[Icon]", scroll: .down)`)。`exist` や `select` と同じ書き方です。
  `findImageWithScrollDown` や `tapWithScrollDown` のような別名の関数は、どのコマンドにもありません(書くとコンパイルエラーになり、正しい書き方が示されます)。
- 学習用画像が1枚も無いときは、設定の誤りとして失敗します。画像の名前が空・空白・括弧(`[` `]`)だけのときも失敗します。
- まれに、Mac の画像処理(Vision)が一時的に誤った特徴量を返し、距離を信用できなくなることがあります
  (Mac の負荷が高いときに発生します)。この状態を検知すると、待ってから探し直します(デバイスへの操作は繰り返しません。
  ステップには注記 `vision-anomaly-retried` が残ります)。待っても元に戻らないときだけ失敗し、エラーメッセージは
  `Vision returned the same image feature print for different images` または
  `Vision returned a different image feature print for the same image` で始まります。
  run をやり直し、それでも続くなら Mac を再起動してください。
- スクリーンショットのアプリの部分が一色(真っ黒・真っ白)のときは、正しく撮れていないとみなして比べません。
  待ってから撮り直し(注記 `blank-screenshot-retaken`)、それでも一色なら失敗します。
- iOS の既定のモード(inapp-boost)では、比べる画像の撮り方はテキストの可視性検証と同じです(キーボードかシステムアラートが
  出ているときだけ画面全体を撮ります。[テキストの可視性検証の判定](../testclass/text_visibility_check_ja.md) の「制限」を参照してください)。
  画面全体の画像では、何かに覆われた要素は、覆っているものの画像で比べられます。画面全体の撮影に失敗したときはアプリ内の画像で判定し、注記 `judgment-capture-fell-back` を残します。
- 見つけた要素に、セレクタとして書けるもの(id か一意なラベル)があれば、`textIs` などの検証をつなげられます。
- 要素を見つけてから画面を動かすと、`tap()` は古い座標をタップします。見つけた直後にタップしてください。
- 候補は、アクセシビリティ要素の枠に合わせて切り出します。アクセシビリティに
  現れない部品は探せません。

## 探し方

1. DefaultClassifier の学習用画像から探します。ラベル(フォルダ)が `label` で終わるフォルダの画像を使い、
   `@i`(iOS)/ `@a`(Android)の付いた、実行中の OS 向けのものを先に試します。
2. 画面のアクセシビリティ要素を、要素の枠でスクリーンショットから切り出します。学習用画像と**アスペクト比が近い**要素
   (許容幅 `aspectRatioTolerance`、既定 0.2)だけを、近い順に候補にします。
3. 候補ごとに、学習用画像との**画像特徴量の距離**(Vision の FeaturePrint。小さいほど似ている)を測ります。
4. `findImage` は、最も近い1件の距離が `threshold`(既定 0.15)以下なら、その要素を取得します。超えたときは、その1件を
   DefaultClassifier で分類します([imageIs](image_assertion_ja.md) と同じ分類器です)。ラベルが一致し、さらにそのラベルの
   学習用画像のどれかとの距離が `threshold` 以下(または分類の確信度が `threshold` 以下)のときだけ取得します。
   分類器は必ず学習用画像のどれかのラベルを答えるので、ラベルの一致だけでは取得しません。

## 学習用画像の置き場所

[imageIs](image_assertion_ja.md) と同じ学習用画像を使います。

```
<プロジェクト>/vision/classifiers/DefaultClassifier/
  @i/Home/[Camera Icon]/   学習用画像(png / jpg)
  @a/Home/[Camera Icon]/
```

- 学習用画像には、探したい要素の**枠そのもの**を切り出した画像を置きます(`fleetest vision capture` で切り出せます。
  MCP からの使い方は [MCP サーバー](../tools/mcp_server_ja.md) を参照してください)。
- `findImages` でも、ラベルのフォルダにある学習用画像をすべて使います。同じ要素に複数の学習用画像が一致したときは、最も近い距離で1件にまとめます。

### Link
- [index](../../index_ja.md)
