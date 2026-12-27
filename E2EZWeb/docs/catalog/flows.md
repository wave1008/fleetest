# 遷移と通信のパターン(`/flows`)

画面は `src/flows/`、API とサーバーが組み立てるページは `server/flows.mjs`。どちらの版も同じ `#id`・文言・結果(設定していない版は `/noa11y/flows/...`)。
状態は各画面の `#txt_flow`(`flow=<状態>`)と `#txt_last`(`last=<名前>:<値>`。分類ごと。読み込み直すと `none`)。
サーバーの状態はセッションごと(`/api/reset` で消える)。遅延は固定の ms。

## 一覧 `/flows`

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `card_<move\|server\|history\|transition\|window\|auth\|status\|save\|live\|wizard>` | 分類のカード | 各分類へ | 設定していない版はカードの `#id` が読めない |

## 移動の基本 `/flows/move`(`flow=loaded:<navigate\|reload\|link>`)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `btn_push` | 詳しい案内へ進む | `/move/push`(`flow=push`)。`btn_back` で戻る | SPA の push |
| `btn_replace` | 置き換えて移る | `/move/replace`。`btn_back` は一覧の画面を飛ばす | replace |
| `btn_params` | 宿を順に見る | `/move/hotel/1`。`btn_prev` `btn_next` で `flow=hotel:<n>`・`txt_hotel_name` | パラメータだけ変わる(読み込み中は `loading`) |
| `btn_history_back` / `btn_history_forward` | ひとつ戻る/進む | `history.back()` / `forward()` | |
| `link_hash_<plan\|meal\|access>` | プランを見る 等 | `txt_hash_panel` が変わる。`last=hash:#/meal` | ハッシュルート |
| `link_to_bottom` / `link_to_top` | ページの下の注意事項へ / 上へ | ページ内移動。`last=hash:#sec_bottom` | # だけの移動 |
| `field_memo` / `txt_memo` | 書きかけのメモ | 入力すると `メモ:…` | 読み込み直すと消える |
| `link_reload_full` | 読み込み直すリンク | `flow=loaded:link` | 全体を読み直す |
| `btn_reload` | このページを再読み込み | `flow=loaded:reload` | |

## サーバーの移動 `/flows/server`(行き先は `/flows/srv/*`)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `link_redirect` | 2回の転送で開く | `flow=arrived:redirect` | 302 が2回 |
| `link_refresh` | 自動で切り替わる… | 1秒後に `flow=arrived:refresh` | meta refresh |
| `link_replace` | 履歴に残らず移る… | 0.5秒後に `flow=arrived:replace` | `location.replace` |
| `link_later` | 3秒後に移る… | `flow=waiting` → 3秒後 `arrived:later` | 既定の待ちより短いが遅い移動 |
| `link_form` | 問い合わせフォーム | `form_redirect_name`+`form_redirect_submit` = POST→303→結果。`form_direct_*` = POST の応答をそのまま表示(`flow=sent:<redirect\|direct>`・`txt_sent`) | 直接表示は再読み込みで再送 |
| `link_search` | サーバーで宿を探す | `field_q`+`btn_q`(GET)。`flow=found:<件数>` | |
| `btn_back` / `link_back_list` | 戻る / 移動の一覧へ戻る | `history.back()` / `/flows/server` | |

## 戻ると復元 `/flows/history`

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `btn_restore` → `field_filter` `btn_room_<01..30>` | 客室の一覧 | 詳細(`flow=room:<n>`)から `btn_back` で戻ると、送り位置と絞り込みが戻る | 戻ったときの位置 |
| `btn_area` → `btn_area_<n>` `btn_up` `btn_top` | 地域→県→宿 | `flow=depth:<0..3>`。`btn_top` は一気に先頭へ | 深い階層 |
| `btn_pane` → `btn_plan_<1..3>` | プランを見比べる | 右の `pane_detail` が変わる。`flow=plan:<n>` | 一覧と詳細の入れ子 |
| `btn_coupon` | クーポンを見る | `?coupon=1` のダイアログ。`btn_coupon_use`(`last=coupon:used`)/`btn_coupon_close`/端末の戻るで閉じる | URL に出るモーダル |

## 切り替えの動き `/flows/transition`

`/slide` と `/view` は `?ms=<長さ>` で切り替えを遅くできる(既定 300)。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `btn_slide` → `btn_slide_next_<n>` `btn_slide_prev_<n>` `btn_pick_<n>` | 横に滑る | `flow=moving` → `step:<n>`。`last=slide:pick<n>` | 滑る間は前後の面が DOM にある(どちらも押せる扱い) |
| `btn_vt` → `btn_vt_open` `btn_vt_close` | View Transitions | `flow=detail/list` | 切り替えの間は疑似要素が覆う |
| `btn_lazy` → `btn_guide_ok` | ご利用案内 | `flow=loading`(初回だけ1秒)→ `loaded` | React.lazy + Suspense |

## 窓と外部リンク `/flows/window`

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `link_blank` | 利用規約を新しい窓で開く | `target=_blank` の窓(`/flows/srv/child`)。`btn_window_close` で閉じる(殻の戻るでも) | 窓 |
| `btn_window_open` | 地図の窓を開く | `window.open`。閉じると `last=window:closed` | |
| `link_download` `link_tel` `link_mail` `link_scheme` | ダウンロード・電話・メール・専用アプリ | 殻が扱わない = 何も変わらない | 緑のまま何も起きないことの確認用 |
| `frame_info` / `frame_next` | 施設の案内(同じ生成元の iframe) | 枠の中だけ大浴場⇔食事 | 同じ生成元の枠の中身は読み取れない |

## ログイン `/flows/auth`

会員 ID `guest`・パスワード `onsen123`・確認コード `135790`。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `btn_mypage` / `btn_stays` | マイページ / 宿泊の記録 | 未ログインは `/auth/login?next=` → コード → 開こうとした画面 | 2段階と元の画面へ戻す |
| `field_login_id` `field_login_password` `btn_login` | ログイン | 違うと `flow=error`(`txt_login_error`) | |
| `field_code` `btn_code` | 確認コード | 違うと `flow=error` | |
| `btn_points` | ポイントを確かめる | `txt_points` | |
| `btn_expire` | 期限を切らす | `flow=expire-set`。次の `btn_points` が 401 → ログイン(`flow=expired`) | 画面を開いた時点では切れて見えない |
| `btn_logout` | ログアウト | `/flows/auth`(`flow=signedout`) | |

## 通信の状態 `/flows/status`

結果は `flow_result` の `txt_result`。`flow=<idle\|loading\|done\|error\|notfound\|offline\|empty>`。

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `btn_slow` | 遅い応答を読む | 3秒後 | 読み込み中の表示 |
| `btn_flaky` → `btn_retry` | 一度失敗する読み込み | 1回目は失敗、もう一度で成功 | |
| `btn_404` `btn_500` `btn_offline` `btn_empty` | 404 / 500 / 接続エラー / 空 | 各文言 | |
| `btn_nopage` | 無い画面へ移る | 「ページがありません」 | |
| `btn_area_kyoto` `btn_area_okinawa` | 京都/沖縄の料金 | 京都2秒・沖縄0.3秒。後に押した方を表示し、古い応答は `last=stale:ignored` | 応答の順の入れ替わり |

## 保存と確認 `/flows/save`

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `btn_fav_ok` / `btn_fav_ng` | 嵐山の宿:未登録 等 | すぐ `登録中`。`ng` は0.8秒後に戻る(`txt_fav_ng_error`) | 楽観的な更新 |
| `btn_order_open` / `btn_order_guard` | 夜食/朝食の注文 | `txt_orders`。`open` は連打で件数が増え、`guard` は送信中無効 | 二重送信 |
| `area_memo` / `txt_autosave` | 旅のメモ | 0.5秒後 `保存中…` → `保存しました`。再読み込みで残る | 自動保存 |
| `chk_news` `sel_currency` `btn_settings_reload` | 覚える設定 | `txt_settings`。localStorage と cookie | |
| `btn_edit` → `field_nickname` `btn_save_profile` `btn_leave` | プロフィール | 未保存で `btn_leave` → `dlg_leave`(`btn_discard`/`btn_stay`) | 確認は自作。`beforeunload` は WebView で出ないことがある |
| `btn_notice` → `btn_notice_ok` `btn_vacancy` | お知らせ | 開いた直後にダイアログ | 直後の操作が覆われる |

## 自動で変わる `/flows/live`

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `txt_poll` | 残り n 室(更新中) | 1秒ごと 8→3 で停止(`last=poll:done`) | 開いた直後から勝手に変わる |
| `btn_events` | 通知の受け取りを始める | 0.7秒ごと3件(`txt_events`・`last=events:done`) | SSE |
| `btn_hold` `btn_confirm_hold` | 仮押さえ | `txt_hold` が10秒数え、失効(`last=hold:expired`)か確定(`hold:confirmed`) | 失効すると確定が無効 |
| `btn_job` `bar_job` | 見積書を作成 | 約3秒で `txt_job`(`last=job:done`) | 進み具合のバー |

## 段階の入力 `/flows/wizard`(入力はメモリだけ)

| #id | 見た目 | 操作と結果 | 罠 |
|---|---|---|---|
| `date_stay` / `field_leader` `field_leader_tel` / `radio_<none\|breakfast\|both>` / `sel_payment` | 1〜4段 | `btn_wizard_next`(空だと `txt_wizard_error`)・`btn_wizard_back`。`flow=step:<n>` | 戻ると入力が残る |
| `tbl_confirm` `btn_wizard_send` `btn_wizard_reset` | 確認 | `flow=done`(`last=wizard:sent`) | |
| `btn_wizard_again` | 完了 | 1段へ | 途中の URL を直接開くと1段へ戻る |
