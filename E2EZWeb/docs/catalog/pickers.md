# 日付と数(/catalog/pickers)

「設定していない版」は同じ見た目・文言・`id`・結果で、`div` `span` だけ(role・aria・label を付けない)。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `pk_date` `pk_time` `pk_datetime` `pk_month` `pk_week` | 端末の日付・時刻の欄 | 選ぶと `date:` `time:` `datetime:` `month:` `week:` | OS ごとに選ぶ画面が違う。欄の名前は `<label>` だけで付けている |
| `pk_cal_prev` `pk_cal_next` `pk_cal_month` `pk_day_YYYY-MM-DD` | 2027年3月から始まる月めくり | 日を押すと `day:2027-03-18`。前後の月のうすい日は、押すとその月へ移る | 6・13・20・27日は満室で押せない。うすい日と当月の日で同じ数字が並ぶ(同名を試す形)。設定していない版の満室は色と文字だけ |
| `pk_stay_5`〜`pk_stay_18` `pk_range_text` | 4月の2週間の期間選択 | 1回目で `checkin:4/7`、2回目で `stay:4/7-4/10` | 選んだ区間は色だけでも示す |
| `pk_vac_<washitsu\|youshitsu\|hanare>_1`〜`5` | 部屋×日付の空き表(○△×) | `vacancy:洋室/5/2` | 同じ記号が何個も並ぶ(同名を試す形)。× は押せない |
| `pk_slot_1000`〜`pk_slot_1500` | 時間帯の枠 | `slot:13:00` | 設定した版は透明の radio が文字の上に重なる。11:30・14:00 は満 |
| `pk_adult_minus` `pk_adult_value` `pk_adult_plus` `pk_child_*` | − 2 + の増減 | `adult:3` `child:1` | − と + が2組ある(同名を試す形)。下限・上限で押せなくなる |
| `pk_slider` | つまみ(標準) | `size:30` | |
| `pk_cslider` `pk_cslider_value` | 自作のつまみ | 押す・引く・矢印キー。`distance:50` | `input` ではない |
| `pk_min` `pk_max` `pk_dual_value` | つまみ2つの幅 | `price:8000-30000` | `input` 2本を重ね、本体は `pointer-events: none` で、つまみだけ触れる |
| `pk_tick` `pk_tick_value` | 目盛り付き | `rating:3.5以上` | 値は数字ではなく文言で見せる |
| `pk_price` `pk_price_range` | 直接入力とつまみの連動 | `budget:15000` | 片方を変えるともう片方が変わる |
| `pk_drum_hour` `pk_drum_min`(行は `<id>_0`〜) | 縦に回す列(scroll-snap) | 回すか行を押す。中央の行が `hour:20時` `minute:15分` | 止まってから値が決まる |
| `pk_year` `pk_mon` `pk_dayno` | 年・月・日の3つの選択 | `year:` `mon:` `dayno:` | 設定していない版は `div` の一覧 |
| `pk_pop` `pk_pop_list` | 読み取り専用の欄を押すと候補 | `shuttle:午後4時の便` | 打てない欄 |
