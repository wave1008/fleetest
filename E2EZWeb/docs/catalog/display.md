# 表示(/catalog/display)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| bar_form / bar_photo / bar_wait / spin_only | 進み具合の棒とくるくる | 表示だけ | 割合の文字が無い棒がある |
| btn_skeleton / box_skeleton / box_loaded | 仮の表示から本物 | 1.5秒後に `skeleton:loaded` | |
| meter_room / star_review | 量の棒と星 3.5 | 表示だけ | 星は絵だけ |
| avatar_sato / dot_only / btn_bell | 丸い絵・状態の点・件数つきの鈴 | 表示だけ | |
| dl_stay / code_ref / txt_clip1 / txt_clip3 | 説明リスト・引用・コード・省略した文 | 表示だけ | 切れた部分も DOM に在る |
| txt_rich / txt_sup / txt_ruby / txt_abbr | 文の中の飾り | 表示だけ | ルビで文が分かれる |
| link_terms / link_privacy | 文の途中のリンク | `terms:open`・`privacy:open` | |
| txt_price / txt_sale / txt_tax | 大きさの違う料金・取り消し線 | 表示だけ | |
| txt_required / txt_cssyen / txt_upper | CSS が足す文字・大文字化 | 表示だけ | 見える文字が DOM の文字と違う |
| hero_bg / svg_ticket / svg_chart / cv_coupon | 背景画像の上の文字・SVG・canvas | 表示だけ | canvas の文字は画素だけ |
| img_alt / img_noalt / img_fig | 画像と figure | 表示だけ | |
| video_tour / btn_play / txt_video | 音の無い動画の枠 | `video:play/pause` | |
| btn_countdown / txt_countdown | 残り時間(5秒) | 終わると `countdown:done` | |
| btn_empty / txt_address / txt_nbsp / txt_zenkaku / txt_d1..3 | 空の状態・並び・住所・空白・小さい数字 | `empty:search` | |
