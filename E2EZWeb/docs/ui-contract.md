# E2EZ の契約(Web アプリと5つの殻)

E2EZ は、殻(ネイティブアプリ)の WebView で `E2EZWeb/` を開いて操作する SUT。**画面の中身は Web だけに置く**(殻には足さない)。
画面は、部品と隠し方の試し(`/parts`・`/hidden`・決済)、予約サイトの流れ(検索・詳細・予約・予約一覧)、部品のカタログ(`/catalog/<分類>`。約160種)、
画面遷移と通信のパターン(`/flows/<分類>`)。カタログと遷移の `#id` と結果の表は [catalog/](catalog/README.md) にある。

## 2つの版: アクセシビリティを設定した版と、設定していない版

**fleetest は、アクセシビリティがまともに設定されていないアプリでもテストを作れることを目指す。** どちらの版でも同じ流れのシナリオが書けるのが合格。

| | 設定した版 | 設定していない版 |
|---|---|---|
| パス | `/parts` 等 | 先頭に `/noa11y`(`/noa11y/parts`。決済と iframe も) |
| `#txt_a11y` | `a11y=on` | `a11y=off` |
| 部品 | `src/a11y.jsx` | `src/plain.jsx`(同じ名前の部品の対。片方だけ変えない) |
| 押す物 | `<button>`・`<a>` | `div` / `span` に click だけ。無効は色だけ |
| 欄の名前 | `<label>`・`aria-label`・`aria-labelledby` | 隣の文字だけ(結び付いていない)。メール・カードは placeholder だけ |
| 選択・チェック・タブ | `select`・`input`・WAI-ARIA のタブ | `div`。状態は色だけ(DOM は class) |
| アイコン・写真 | `aria-label`・`alt` | ハートは `div`、地図は `<button>` で、どちらも**名前も `#id` も無い**・`alt` 無し |
| 「共有」 | 普通のボタン | **誤って `aria-hidden="true"`**(見えて押せる) |
| 見出し・領域・`lang`・題名・フォーカス・Esc・`inert` | あり | 無し |
| 文字の大きさ | 端末に追随 | px 固定(iOS では追随しない見込み) |

画面・文言・操作の結果は同じ。予約サイトの画面の `#id` は2つの版で同じ。`#id` の差は `#btn_favorite`・`#btn_map`・`#txt_sr_only`・`#field_arrival_name`(設定した版だけ)。切り替えは `#link_mode`(ホーム)かディープリンク。

## 殻

| 項目 | 契約 |
|---|---|
| 接続先 | iOS Simulator = `http://127.0.0.1:18090` / Android Emulator = `http://10.0.2.2:18090`。iframe は同じホストの `18091` |
| `#btn_shell_back` | 新しい窓が出ていれば閉じ、無ければページを1つ戻る |
| `#txt_shell_state` | 手前のページ(新しい窓があればそちら)の `shell=loading` / `loaded` / `failed`。不正なリンクを受けたら `bad-link`(次の正しいリンクまで残る) |
| ディープリンク | `<スキーム>://open?path=/parts`。スキームは殻ごとに固有(iOS = `fte2ezios`・Android = `fte2ezandroid`・CMP = `fte2ezcmp`・Flutter = `fte2ezflutter`・RN = `fte2ezrn`)。正しいリンクは新しいページとして開き、**履歴はそこから始まる**(起動中に受けても同じ)。不正なリンクは今のページのまま。出ているダイアログは、正しいリンクで取り消す |
| ダイアログ | `alert` / `confirm` をネイティブのダイアログで出す。ボタンは「OK」「キャンセル」(端末の言語で変えない。iOS は `WKUIDelegate` を実装しないと黙って無視される) |
| 新しい窓 | `target="_blank"` を2枚目の WebView で上に重ねる。窓の中からさらに開くと入れ替わる(閉じると本体へ戻る)。窓が出ている間、裏の本体は画面と読み上げの木から外す。**RN だけ**: 窓は URL で開き直す(react-native-webview の性質)ので、ページの「この窓を閉じる」(`window.close()`)が効かない → `#btn_shell_back` で閉じる |
| 設定の変更 | 回転・開閉・外観・文字サイズが変わってもページを読み直さない |
| 幅 | WebView の左右に余白を置かない(段階が WebView の幅で決まる) |

## 予約サイトの画面

メニューの「宿を探す」(`#top_search` / `#drawer_search`)と「予約一覧」(`#top_bookings` / `#drawer_bookings`)から入る。宿のデータは固定(`server/hotels.mjs`。45件)。
**予約を作る・数えるシナリオは `clearAppData()` から始める**(予約はセッションに残る。番号はセッションごとに 1 から)。

遅延と失敗は、ページの URL の `delay=<ms>` / `fail=1` だけで起こす(ディープリンクの `path` の値は URL エンコードする。例: `open?path=/search%3Fdelay%3D3000`)。
効く先は、そのページを開いている間の読み込み・予約の送信・取消(予約の入力の検査には効かない。予約の画面の宿の読み込みにも効かない)。

### `/search` 宿を探す

| `#id` | 中身 |
|---|---|
| `field_keyword` | 「キーワード」。宿名の部分一致 |
| `date_checkin` / `sel_guests` | 「日付」(結果は変わらない。詳細と予約へ引き継ぐ) / 「人数」1名〜4名 |
| `chk_bath` / `chk_breakfast` | 「大浴場あり」「朝食付き」。切り替えた時点で反映 |
| `sel_sort` | 「並べ替え」=「おすすめ順」「料金が安い順」「評価が高い順」。選んだ時点で反映 |
| `btn_search` | 「検索」。キーワード・日付・人数を反映 |
| `txt_search` | `search=loading` / `loaded:<出ている数>/<全体>` / `empty` / `error` |
| `txt_count` | `45件の宿` |
| `txt_loading` / `txt_empty` / `txt_error` | 「読み込み中…」「条件に合う宿がありません」「宿を取得できませんでした」 |
| `list_hotels` | 結果の一覧(20件ずつ) |
| `row_hotel<番号>` | カード。全体を押すと詳細へ。写真・宿名・料金・「評価 3.0」・「残り1室」(残り3室以下だけ) |
| `price_hotel<番号>` | `12,000円`(数字と「円」は大きさが違う) |
| `btn_more` | 「もっと見る」(全部出ると消える) |

条件は URL に残る(詳細から戻っても同じ条件。出ている数は20件に戻る)。1件目は「京都旅館 01」12,000円。「該当なし」のような語で0件になる。

### `/rooms/<番号>` 宿の詳細

| `#id` | 中身 |
|---|---|
| `txt_room` | `room=loading` / `loaded` / `missing`(「宿が見つかりません」) / `error` |
| `txt_hotel` / `price_room` | 宿名 / 料金 |
| `list_photos` | 写真の横送り。`img_photo1`〜`3` と「1/3 客室」「2/3 大浴場」「3/3 眺め」 |
| `tab_overview` / `tab_facility` / `tab_reviews` | タブ「概要」「設備」「口コミ」。中身は `tab_panel` |
| `txt_notice` | 「予約の前に利用規約と取消料をお読みください。前日と当日の取消は有料です。」(後ろの文は太字) |
| `link_terms` / `link_fee` | 文の途中のリンク。ダイアログ `dlg_info`(題「利用規約」「取消料」)を開き、`btn_info_close`「閉じる」で閉じる |
| `tbl_price` | 料金の表「平日」「休前日」「子供」 |
| `btn_to_book` | 「予約へ進む」(画面の下に貼り付く) |

### `/book/<番号>` 予約

| `#id` | 中身 | 誤りの文(欄の下の `<#id>_error`) |
|---|---|---|
| `field_name` | 「名前」 | 「名前を入力してください」 |
| `field_tel` | 「電話」(ハイフンは任意。10桁か11桁) | 「電話番号を入力してください」「電話番号は10桁か11桁の数字で入力してください」 |
| `field_email` | 「メール」 | 「メールアドレスを入力してください」「メールアドレスの形が正しくありません」 |
| `date_checkin` | 「日付」(過去の日付も通る) | 「日付を選んでください」 |
| `sel_guests` | 「人数」 | 「この宿は2名までです」(定員は宿ごとに2〜4名) |
| `area_note` | 「要望」(任意) | なし |
| `chk_agree` | 「利用規約に同意する」 | 「利用規約への同意が必要です」 |

- `btn_submit`「内容を確認する」。誤りがあれば `txt_book` が `book=invalid:<数>`(設定した版は最初の誤りの欄へフォーカス)。欄を直すとその欄の文が消え、全部消えると `book=idle`
- 誤りが無ければ確認のダイアログ `dlg_book`(`book=confirm`。`txt_confirm` = `京都旅館 01 / 2027-01-10 / 1名 / 山田 様`)。`btn_book_ok`「予約する」/ `btn_book_back`「戻る」
- 送信中は `book=sending`。2つのボタンは無効(`btn_book_ok` は「送信中…」)
- 成功すると予約一覧へ移り、通知「予約しました」。「戻る」は入力の画面へ戻らない。失敗は `book=error` と「予約を送れませんでした」

### `/bookings` 予約一覧

| `#id` | 中身 |
|---|---|
| `txt_bookings` | `bookings=loading` / `<件数>` / `error` |
| `txt_empty` | 「予約はありません」 |
| `list_bookings` / `row_booking<番号>` | 予約の行(宿名と `2027-01-10 / 1名 / 山田 様`)。行は押せない |
| `btn_cancel<番号>` | 「取り消す」。確認のダイアログ `dlg_cancel` を開く |
| `btn_cancel_ok` / `btn_cancel_no` | 「取り消しを確定」/「やめる」 |
| `txt_toast` | 通知「予約しました」「予約を取り消しました」。**4秒で消える**。空のときは読み取りに載らない |

## 幅の段階

`#txt_layout` = `layout=narrow`(〜599)/ `medium`(600〜1023)/ `wide`(1024〜)。`#txt_width` は実際の CSS 幅。
境界は `src/Layout.jsx` の `tierNow` と `src/app.css` の2か所(片方だけ変えない)。

- 罠: 狭い幅でも上部メニュー(`#top_*`)は DOM に残る。引き出し(`#drawer_*`)と同じ名前のリンクが2組ある
- 罠: 閉じた引き出しは画面の外へ動かしてあるだけで、大きさは残る(`inert` なのでフォーカスは入らない)
- 罠: `#chk_parking` は透明な `input` を見た目の上に重ねてある(載って押せるのが正しい)
- 開いた引き出しは `#btn_menu_close`・Esc・リンク(今いる画面の物も)で閉じる。開いている間、背面は `inert`

## サーバー

状態(決済・予約)は Cookie のセッションごと(アプリを再起動しても残る)。**決済・予約を使うシナリオは `clearAppData()` から始める**。`POST /api/reset` は呼んだセッションだけを初期化する。
「戻る」で復元されたページは読み直す(iOS と Android をそろえる)。`delay=<ms>`(上限 15000)と `fail=1` だけが遅延と失敗を起こす。

| API | 中身 |
|---|---|
| `GET /api/hotels?q=&guests=&bath=1&breakfast=1&sort=price_asc\|rating_desc&offset=` | `{total, hotels}`(20件ずつ) |
| `GET /api/hotels/<番号>` | 詳細。無ければ 404 |
| `POST /api/bookings`(JSON) | 201。誤りは 422 `{errors}`。`?check=1` は検査だけ |
| `GET /api/bookings` / `DELETE /api/bookings/<番号>` | 一覧 / 取消 |

## アクセシビリティ

設定した版の通常の画面は WCAG 2.2 AA(`scripts/probe-dom.sh` が axe-core で幅 320 / 402 / 834 / 1210 を見る)。準拠しない形は「隠し方」のページと、設定していない版だけに置く。設定していない版は、不備が残っていること(`unsetRules`)を確かめる。隠し方の
除外は `probe-dom.swift` の `intended` に書く。画面を移ると題名が変わり、見出しへフォーカスが移る。観点は [test-viewpoints.md](test-viewpoints.md)。

## 読み取りの確かめ方と、残っている食い違い

`scripts/probe-dom.sh` が本番の読み取り JS を macOS の WebKit に流し、まとまり・名前・状態・見えている物だけが載ることを確かめる(規則は docs/design/webview.md)。
Android の Chromium はシナリオで確かめる。決まっている食い違いは次だけで、`probe-dom.swift` の `known` が持つ(直ったら `known` から消す)。

| 形 | 画面 | 読み取り | 扱い |
|---|---|---|---|
| 開いた引き出しの背面(`inert`)で、引き出しに**覆われていない**物(`#btn_rooms_fail`) | 見えるが押せない | 載る | 見えているので載せる。引き出しの中だけを検証する |
| 誤って `aria-hidden` が付いた「共有」(設定していない版) | 見えて押せる | 載らない | アプリで支援技術から隠した物と同じ扱い(DR-390) |
| 文字も名前も無いアイコン(設定していない版のハート) | 絵だけ | 名前の無い `button` | 隣の文字からの位置(`花霞の離れ:rightButton`)か `findImage` で指す |
| 状態(設定していない版のチェック・ラジオ・スイッチ) | 色と印 | 状態は無い | `checkIsON(prefer: .classifier)` |
