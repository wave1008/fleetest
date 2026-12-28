# 指の操作(/catalog/gestures)

pointer events で作る(指とマウスの両方)。ジェスチャーには同じ結果になる押す手段を付ける(WCAG 2.5.7。見た目をそろえるため両方の版にある)。
「設定していない版」は `div` `span` だけ(role・aria・alt・キー操作を付けない)。

| #id | 見た目 | 操作と結果 | 代わりの手段 | 罠 |
|---|---|---|---|---|
| `gs_row_<asa\|yu\|haya>` `gs_del_*` | 左へ払う行 | 少し払うと裏の「削除」が出る。深く払うと消える。`delete:yu` | 「一覧を編集」(`gs_edit`)→「消す」(`gs_edit_del_*`) | 「削除」は行の裏にあって見えない間は押せない |
| `gs_grip_<部屋>` `gs_sort` | つまみを持って上下に運ぶ | `sort:洋室,和室,離れ,特別室` | `gs_up_<部屋>` `gs_down_<部屋>` | ↑ ↓ が行の数だけある(同名を試す形) |
| `gs_chip_<温泉\|朝食\|駐車場>` `gs_zone` | 札を枠へ運ぶ | `drop:温泉` | 札を押してから枠を押す | |
| `gs_hold` | 長押し(600ms) | `hold:done` | `gs_hold_alt` | 普通に押しても何も起きない |
| `gs_double` | 二度押し(400ms 以内) | `double:liked` | `gs_double_alt` | 1回押すだけでは何も起きない |
| `gs_press` `gs_secret` | 押している間だけ料金を表示 | `press:down` `press:up` | `gs_keep` | 指を離すと消える |
| `gs_carousel` `gs_prev` `gs_next` `gs_dot_1`〜`3` | 横送りの写真と点 | `slide:2` | 矢印と点 | 隣の写真は画面の外にある |
| `gs_pull` `gs_updated` | 引いて更新(自作) | 一覧の先頭で下へ引く。`refresh:1` | `gs_refresh` | 800ms 読み込む |
| `gs_sign` `gs_sign_state` `gs_sign_clear` | 署名の canvas | `sign:drawn` `sign:cleared` | `gs_sign_name` へ名前を打つ | 中身は画素だけ |
| `gs_compare` `gs_divider` | 2枚を中央の線で比べる | `compare:20` | `gs_compare_before` `half` `after` | |
| `gs_map` `gs_zoom_in` `gs_zoom_out` `gs_zoom_value` | 拡大縮小できる図 | 2本指か +/−。`zoom:2` | ボタン | 拡大中は1本指で動く |
| `gs_knob` | 右へ運んで確定 | `slide-book:done` | `gs_book_alt`(戻すのは `gs_book_reset`) | 途中で離すと戻る |
| `gs_own_list` `gs_own_1`〜`20` `gs_own_state` | 送りを自前で作る一覧(`touchmove` で中身を `transform` で動かす) | 末尾まで送ると `own-list:bottom` | なし(比較の相手が無い形を残す) | 枠は `overflow:hidden` で `scrollTop` は常に 0。送れる一覧として DOM からは見えない |
