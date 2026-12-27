# ボタン(/catalog/buttons・/noa11y/catalog/buttons)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| btn_primary / btn_outline / btn_text / btn_danger / btn_gradient / btn_icontext | 塗り・枠・文字だけ・危険色・グラデーション・絵+文字 | `button:<primary\|outline\|text\|danger\|gradient\|icontext>` | |
| btn_share / btn_print / btn_phone / btn_mail / btn_map | 絵だけ(共有・印刷・電話・メール・地図) | `icon:<share\|print\|phone\|mail\|map>` | 名前の付け方が aria-label / title / aria-labelledby / 読み上げ専用の文字 / svg の aria-label |
| btn_bell | 絵と件数の札 | `icon:bell` | 札の数字は別の文字 |
| btn_fav | ハート+「お気に入り」 | `fav:true\|false` | 状態は色と aria-pressed だけ |
| btn_follow / btn_copy | 「宿をフォロー」⇔「フォロー中」・「予約番号をコピー」→「コピーしました」 | `follow:<bool>` / `copy:EZ-2048` | 文字が変わる |
| btn_expand | 「詳しい条件」+▼ | `expand:<bool>`、下に説明 | aria-expanded |
| seg_list / seg_map / seg_calendar | 区切りボタン | `segment:<key>` | 選択は見た目と aria-pressed。設定なしの非選択は背景の無い文字 |
| btn_prev / btn_now / btn_next | 隙間なく並ぶ | `month:<prev\|now\|next>` | |
| btn_split / btn_split_more / menu_draft / menu_pdf | 分割ボタンとメニュー | `split:<main\|draft\|pdf>` | メニュー項目は li role=menuitem |
| btn_disabled / btn_aria_disabled / btn_in_fieldset | 押せない | 何も起きない | disabled 属性 / aria-disabled / fieldset disabled の3通り |
| btn_busy | 「空室を確認」→くるくる「確認中…」→「空室がありました」 | 1500ms 後に `busy:done` | |
| btn_once | 「予約を確定」→「確定しました」(押せない) | `once:1` | 2度押し防止 |
| btn_long / btn_two | 折り返す長文・2行(主文+副文) | `long:pressed` / `two:pressed` | |
| btn_cart | 「カート」+札 3 | `cart:3` | |
| link_button / btn_linklike | ボタンの形のリンク・リンクの形のボタン | `link:price` / `linklike:pressed` | |
| chip_breakfast / chip_onsen / chip_nosmoke / chip_station | 絞り込みチップ(複数) | `filter:<key を + で連結\|none>` | 選択は色と aria-pressed |
| chip_remove_kyoto / chip_remove_two / chip_remove_night | ×で消えるチップ | `removed:<key>` | |
| btn_detail_1〜3 | 行ごとの「詳細」 | `detail:<1\|2\|3>` | 同じ名前を試す形 |
| card_nest / card_nest_title / btn_nest_fav | 押せるカードの中のハート | `card:open` / `saved:<bool>` | 入れ子の押せる物 |
| btn_submit / btn_input_button / btn_reset / btn_image | input の submit・button・button(書き直す)・image | `submit:sent` / `input:estimate` / `input:reset` / `image:zoom` | 名前は value / alt |
| summary_cancel | details の「キャンセル規定」 | `summary:<bool>` | summary |
| btn_close | 角の小さな× | `banner:closed` | 見た目 28px(当たりは 44px) |
| btn_minus / txt_guests / btn_plus | 人数の増減 | `guests:<n>` | 上限下限で disabled |
| btn_nopointer | 「口コミをもっと読み込む」 | `more:<件数>` | cursor:pointer が無い div(設定ありは role=button) |
| fab_chat | 右下に固定した丸いボタン | `fab:chat` | position: fixed |
