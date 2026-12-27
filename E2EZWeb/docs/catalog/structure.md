# 特殊な作り(/catalog/structure)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| box_outer / box_inner / book_<n> / box_vh / rail_<季節> | 入れ子のスクロール | `book:<n>`・`dish:<季節>:<品>` | 枠の外の行が DOM に在る |
| frame_same / btn_coupon(枠の中) | 同じオリジンの iframe | `frame:coupon` | 中は別の文書 |
| shadow_adult / shadow_child | 開いた・閉じた shadow DOM | `shadow_<名>:<人数>` | |
| box_tate / btn_tate / box_rtl / rtl_first..third | 縦書き・右から左 | `tate:order`・`rtl:<名>` | |
| btn_scaled / rotated / upright / big | 縮めた・回した物 | `scale`・`rotate`・`quarter`・`big` | |
| box_columns | 段組み | 表示だけ | 段を跨ぐ段落の枠は2段分 |
| box_band / btn_band / btn_band_bottom / btn_fixed / btn_fixed_close | sticky と fixed の帯 | `band:top/bottom`・`fixed:on/off` | |
| stack_a / b / c | 重なったカード | `stack:<名>` | 奥の物は中心が隠れる |
| order_1..3 / box_contents / btn_contents_a / b | order と display: contents | `order:<n>`・`contents:<名>` | 見た目と DOM の順が逆 |
| btn_portal / pop_portal / btn_portal_close | body の末尾の小窓 | `portal:close` | |
| img_map / area_west / area_east / hot_north / hot_south | 画像の地図と透明な領域 | `area:west/east`・`hot:north/south` | 文字の上に透明な物・pointer-events: none の文字 |
| txt_split / btn_split / head_chars / txt_gap / txt_wide_space / btn_lig | 分かれた文字と合字のアイコン | `split`・`lig:button` | |
| dup_target / box_long | 重なる id・長い1行 | `dup:first/second` | |
| tbl_inputs / cell_count_1,2 / cell_name_1,2 | 表の中の入力欄 | `count<n>:<値>`・`name<n>:<値>` | |
