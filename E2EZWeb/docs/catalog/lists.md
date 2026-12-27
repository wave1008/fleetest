# 一覧と表(/catalog/lists)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| sort_name / price / score / tbl_sort | 並べ替えできる表 | `sort:<列>:asc/desc` | 向きは矢印だけ |
| box_wide | 横に長い表(1列目固定) | 横に送る | |
| chk_all / chk_sato / suzuki / tanaka / btn_bulk / txt_picked | 行を選ぶ表 | `select:<名+名>`・`bulk:<名+名>` | |
| row_r101 / r102 / cancel_<名> | 押すと開く行 | `row:<名>:open/close`・`cancel:<名>` | |
| box_infinite / review_<n> | 送ると読み足す(20件ずつ、60件まで) | `infinite:<件数>`・`review:<n>` | |
| photo_<n> / btn_load_more | ボタンで読み足す | `more:<件数>`・`photo:<n>` | |
| box_virtual / vrow_<n> | 1000行の仮想化 | `vrow:<n>` | 見えている分しか DOM に無い |
| box_kana / index_1..5 | 五十音の一覧と索引 | `index:<字>`・`kana:<名>` | 見出しが貼り付く |
| tile_<地名> | 絵のタイル | `tile:<地名>` | |
| note_1..5 | 段組みの覚え書き | `note:<n>` | 並びが DOM 順と違う |
| box_chat / btn_send | 下から積む会話 | `chat:sent` | DOM の順は見た目の逆 |
| (id 無し) | 時系列 | 表示だけ | |
| value_<名> / pen_<名> / edit_<名> / save_<名> / quit_<名> | その場で直す行 | `edit:<名>:<値>` | |
| box_zero / btn_clear_filter | 0件 | `zero:clear` | |
| same_east / west / annex | 同じ名前の行(わざと) | `same:<名>` | 「予約する」が3つ |
