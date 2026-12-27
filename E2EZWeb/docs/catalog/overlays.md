# 重なる物(/catalog/overlays)

「設定していない版」は同じ見た目・文言・`id`・結果で、`div` `span` だけ(role・aria・フォーカス・Esc を扱わない)。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `ov_banner` `ov_banner_close` | 上の帯のお知らせ | × で消える。`banner:closed` | 設定した版の × は「お知らせを閉じる」という名前 |
| `ov_dialog_open` `ov_dialog_close` | 中央のダイアログ(`showModal`) | `dialog:closed` / Esc は `dialog:esc` | 設定していない版は自作の覆い |
| `ov_confirm_open` `ov_yes` `ov_no` | はい/いいえの確認 | `confirm:yes` `confirm:no` | 外側を押しても閉じない |
| `ov_custom_open` `ov_custom_ok` | 自作の覆いのダイアログ | `custom:ok` / 外側を押すと `custom:dismissed` | `showModal` ではない |
| `ov_stack_open` `ov_stack_next` `ov_stack2_back` `ov_stack2_ok` `ov_stack_close` | ダイアログの上のダイアログ | `stack2:back`(下が残る)/ `stack2:ok`(両方閉じる)/ `stack:closed` | 下のダイアログは覆われて押せない |
| `ov_anim_open` `ov_anim_ok` | 300ms かけて開く | `anim:ok` | 開き切る前は位置と大きさが動く |
| `ov_sheet_open` `ov_filter_1`〜`3` | 下から出るシート(300ms) | `sheet:温泉つき` / 背景を押すと `sheet:dismissed` | |
| `ov_panel_open` `ov_panel_1` `ov_panel_2` `ov_panel_close` | 右から出るパネル(300ms) | `panel:umi` `panel:yama` `panel:closed` | 背景を押しても閉じる |
| `ov_full_open` `ov_full_ok` | 全画面のモーダル | `full:agree` | 文字を大きくすると中が送れる |
| `ov_float_open` `ov_float_close` `ov_float_ask` | 背景を暗くしない小窓 | `float:ask` `float:closed` | 背面も押せる。下の部品を一部覆う |
| `ov_menu_btn` `ov_menu_*` `ov_sub_mail` `ov_sub_copy` | ドロップダウンと入れ子のメニュー | 「友だちに送る」で下の段が開く。`menu:mail` など | 「予定表に出す(準備中)」は押せない |
| `ov_context` `ov_context_btn` `ov_context_save` `ov_context_hide` `ov_context_close` | 右クリック・長押し(600ms)のメニュー | `context:save` `context:hide` | ボタンでも同じメニューが開く |
| `ov_tip_btn` `ov_tip` | 押して出る吹き出し | もう一度押すと消える | |
| `ov_hover` `ov_hover_tip` | ホバー/フォーカスで出る説明 | 表示だけ | 出ている説明は `pointer-events: none` |
| `ov_popover_btn` `ov_popover` `ov_popover_close` | `popover` 属性 | `popover:open` `popover:closed` | 外側を押すと閉じる |
| `ov_toast_btn` `ov_toast` `ov_undo` | 下の通知(元に戻す付き) | `saved:off` → `saved:on` | 10 秒で消える |
| `ov_loading_open` `ov_loading` | 画面を覆う読み込み中 | 2 秒後に `loading:done` | その間は何も押せない |
| `ov_cookie_open` `ov_cookie` `ov_cookie_yes` `ov_cookie_no` | 下に固定の Cookie の帯 | `cookie:all` `cookie:necessary` | 下の部品を覆う |
| `ov_photo_open` `ov_viewer` `ov_photo_next` `ov_photo_close` | 画像の拡大表示 | `photo:2` `photo:closed` | |
| `ov_bar_toggle` `ov_bar` `ov_bar_book` `ov_last` | 下に固定した帯と、その後ろの部品 | `bar:book` `last:policy` | 送る位置によって `ov_last` が帯に隠れる |
