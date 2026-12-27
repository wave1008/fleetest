# 移動と開閉(/catalog/navigation)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| crumb_home / crumb_kyoto / crumb_higashiyama | パンくず | 押すと `crumb:<名>` | 現在地は押せない |
| page_prev / page_1..9 / page_next / txt_page | ページ番号と前へ・次へ | `page:<n>` | 端では押せない。省略記号は番号でない |
| htab_<名> | 横に送る10個のタブ | `htab:<名>` | 右の方は画面の外 |
| vtab_basic / access / fee / cancel | 縦のタブ | `vtab:<名>` | |
| step_1..3 / step_back / step_next | 手順の表示 | `step:<n>` | |
| det_pet / det_park | 開閉する質問(設定した版は details) | `details:<名>:open/close` | 閉じた中身が DOM に在る |
| single_in / out / pay | 1つだけ開く質問 | `single:<名>:open/close` | 開くと他が閉じる |
| multi_bath / meal | いくつも開ける案内 | `multi:<名>:open/close` | |
| tree_<名> | 木の一覧 | 枝は `tree:<名>:open/close`、葉は `tree:<名>:pick` | |
| txt_story / btn_more_text | 3行で畳んだ文 | `readmore:open/close` | 切れた行も DOM に在る |
| btn_tabbar / bar_home / heart / cal / user | 画面の下に固定のタブバー | `tabbar:show/hide`・`bar:<名>` | 下の中身を覆う |
| jump_mega / jump_crumb / btn_top / btn_float_top | ページ内の移動と先頭へ戻る | `jump:<名>`・`top:button/float` | 浮くボタンは 600px 送ると出る |
| mega_area / mega_theme / mega_<行き先> | 大きなメニュー | `mega:<名>:open/close`・`mega:<行き先>` | 開くまで中身は無い |
