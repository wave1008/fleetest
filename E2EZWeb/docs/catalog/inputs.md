# 入力欄(/catalog/inputs・/noa11y/catalog/inputs)

設定していない版は欄の名前が隣の文字だけ(結び付いていない)。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| in_late_code / in_late_word | 招待コード・合言葉 | `<id>:<値>` | 罠: 合言葉は押して 0.5 秒後に焦点が移る(それまで前の欄に残る) |
| in_name / in_sei / in_mei / in_tel / in_mail / in_url / in_num | 1行・姓名の横並び・電話・メール・URL・数 | `<id>:<値>` | 姓と名は横に2欄 |
| in_search / btn_search_clear | 検索と × | `search:<値>` / `search:cleared` | × は入力がある時だけ出る |
| in_keyword / txt_keyword | 改行キーで検索 | `enter:<値>`、下に「…」の検索結果 | |
| in_pass / btn_pass_show | パスワードと表示の切り替え | `pass:<文字数>文字` / `show:<bool>` | |
| in_request / txt_length | 複数行と文字数(100まで) | `request:<値>` | |
| in_review / in_memo | contenteditable(空・書きかけ) | `review:<値>` / `memo:<値>` | input ではない |
| in_company | 浮き上がる名前 | `company:<値>` | 名前が欄の中にある |
| in_area | 絵と placeholder だけ | `area:<値>` | 欄の名前が画面の別の場所に無い |
| in_budget / in_nights | 欄の中の「円」・欄の外の「泊」 | `<id>:<値>` | |
| in_code_1〜in_code_6 | 確認コード6欄(打つと次へ) | `code:<打った数字>` | |
| in_pin | 見えない欄1つ+升目 | `pin:<数字>` | 欄は opacity:0 |
| in_slow_1〜in_slow_4 | 受付番号4欄(打つと 0.3 秒後に次へ) | `slow:<打った数字>` | 罠: maxlength=1 で、満杯の欄に焦点が残る間がある |
| in_card | カード番号 | `card:<4桁ごとに空白>` | 打った値と表示が違う |
| in_half | 全角を半角の大文字へ | `code_half:<整えた値>` | 変換中は直さない |
| in_nick | 8文字まで | `nick:<値>` | maxlength |
| in_dest / list_dest | 候補(入力の 300ms 後) | `dest_text:<値>` / 選ぶと `dest:<候補>` | 打つと遅れて出る |
| in_station | datalist | `station:<値>` | 設定なしは datalist 無し |
| in_readonly / in_disabled / in_draft / in_confirm | 読み取り専用・無効・下書き・入力中の誤り | `subject:<値>` / `confirm:<値>` | in_confirm は形が違うと赤い文(in_confirm_error) |
| in_coupon / btn_coupon / txt_coupon | 欄の横の「適用」 | `coupon:<値\|none>` | |
| in_zip / in_address | 郵便番号→住所(1000001 固定) | `zip:filled` / `address:<値>` | |
| in_file / btn_upload / in_photo / txt_file | file(ブラウザの形・作り直した形) | `file:<ファイル名\|none>` | in_photo は隠した input |
