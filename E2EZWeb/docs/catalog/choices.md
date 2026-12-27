# 選ぶ部品(/catalog/choices・/noa11y/catalog/choices)

設定していない版の状態は class(色)だけ。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| chk_mail / chk_done / chk_locked / chk_parking | チェック(通常・済みで無効・無効・丸い枠の中) | `mail:<bool>` / `parking:<bool>` | |
| chk_all / chk_breakfast / chk_dinner / chk_shuttle | 3状態の「すべて選ぶ」 | `extras:<key を + で連結\|none>` | 一部だけは indeterminate |
| sw_push / sw_sms / sw_quiet | 設定の行(名前が左・スイッチが右) | `switch:<push\|sms\|quiet>:<bool>` | label で包む input / button role=switch + aria-labelledby / 見えない input + 見た目 |
| sw_dark | 「OFF｜画面を暗くする」 | `switch:dark:<bool>` | 文字が ON/OFF に変わる |
| radio_none / radio_breakfast / radio_both | ラジオ | `meal:<value>` | |
| plan_std / plan_view / plan_suite | カード型ラジオ | `plan:<key>` | input は 1px に隠す |
| smoke_no / smoke_yes | 区切り形のラジオ | `smoke:<key>` | input は 1px に隠す |
| bed_twin / bed_double | ARIA の div role=radio | `bed:<key>` | |
| sel_area / sel_night / sel_services | select(optgroup・aria-label・multiple) | `area:<値>` / `night:<値>` / `services:<値を + で連結\|none>` | |
| lb_arrival / opt_15〜opt_18 | 自作の選択リスト | `arrival:<時刻>` | aria-haspopup=listbox |
| combo_station / combo_list | 絞り込める選択(combobox) | `station:<駅名>` | |
| (id 無し。文字で指す) | 旅の目的のタグ(複数)と選んだタグの × | `tags:<値を + で連結\|none>` | role=option + aria-selected |
| star_1〜star_5 | 清潔さの星 | `clean:<n>` | 見えないラジオ+読み上げ専用の文字 |
| food_1〜food_5 | お料理の星 | `food:<n>` | button + aria-pressed |
| yukata_ai / yukata_matsu / yukata_shu / yukata_koji | 色見本(radio) | `yukata:<key>` | 名前は aria-label |
| towel_ai / towel_matsu / towel_shu / towel_koji | 色見本(button) | `towel:<key>` | 選択は aria-pressed だけ |
| vote_good / vote_bad | 役に立った/立たなかった | `vote:<good\|bad\|none>` | もう一度押すと取り消し |
| chk_agree / link_terms | 同意文の途中にリンク | `agree:<bool>` / `terms:open` | リンクを押してもチェックは変わらない |
| chk_early / chk_late | 隠した input + 見た目の label | `chk_early:<bool>` / `chk_late:<bool>` | early は opacity:0、late は display:none(設定ありでも) |
