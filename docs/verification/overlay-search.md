# 検証: 前面の覆いと探索の払い(形の表)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 前面にダイアログ・シート・メニューがあるときの `scroll:` 付きの探索(`tap` / `exist` / `notExist` / `scrollTo`)が、どの形で誰に守られ、何で確かめたか | 探索の払い・モーダルの関所・覆いの断りを足す/直すとき・探索の周の重点を決めるとき | 関所の仕組みそのもの(→ docs/commands.md の探索の段落・各型の doc) |

**この表を埋めずに覆いの関所を閉じない**。12/04〜12/06 に iOS の in-app の申告だけで関所(背面の容器に届くかを聞いて外す仕組み)を作り込んだ結果、Android のダイアログ
(払いがダイアログを閉じて裏のタブを押す誤った成功 = 2026-12-06 の探索)・横向きのシート・暗幕が抜けていた。関所を足す・直すときは
全部の行について効くか効かないかを書き、効かない欄には OI を名指す。

- 欄の値は次のどれか(`vscode-fleetest/test/overlaySearchMatrix.test.mjs` が行・列の揃いと参照の実在を落とす):
  - `replay:<id>` = `Scripts/replay-cases/` の再生ケース(MCP で撃つ = iOS は XCUITest の経路。`ft_batch` の DSL の行も通る)
  - `e2e:<パス>` = シナリオのファイル(`_disabled/` は陽性対照 = 落ちるのが正しい形)
  - `OI-<n>` = 台帳(open-issues.md・open-issues-waiting.md・open-issues-deferred.md・open-issues-no-material.md)の項目(未対処・据え置きの形)
  - `未確認` = 誰も確かめていない形。**探索の周はこの欄を毎回突く**(手引きの常設の重点)
- 1つの欄に複数を `・` で並べてよい。どのモードの証拠かは欄の中に括弧で書く

表の形とは別に、iOS の申告の無い木(XCUITest)では、型 `sheet`(アプリのアクションシート・確認ダイアログ)が前面にあって対象がその外なら払う前に断る
(`FrontSheetGate`。docs/commands.md の探索の段落)。

Web ページの縁からの払い直し(`WebPageLane`)も、前面に開いた面(引き出し・メニュー・島の形のダイアログ)があって始点がその外に出る形と、
前面の面を外して背面を送っている探索では撃たない(容器の中の払い直しと同じ `ContainerRedirect.startsOutsideOpenSurface`。iOS だけの判定)。

| 覆いの形 | 向き | iOS | Android |
|---|---|---|---|
| アプリのダイアログ | 縦 | replay:r-oi487-modal-outside-scroll-start(CMP)・replay:r60-imax-F5(入力つき)・replay:oi583-cmp-dialog-swipe-start-ios(xcuitest・CMP・払いの始点をダイアログの中にする) | replay:r-dialog-scroll-search-android・replay:oi613(時刻ピッカーの文字盤の上の始点。CMP・Flutter)・OI-609(RN の画面いっぱいの窓は関所の外 = 払う。失敗文が窓を名指すだけ) |
| アプリのダイアログ | 横 | OI-200(Flutter) | replay:r-landscape-dialog-and-sheet-android |
| 背面を操作できる半分のシート | 縦 | e2e:TestProjects/E2EY-iOS/scenarios/_disabled/90_半分のシートの裏の行.swift(inapp-boost)・replay:oi170-cmp-sheet-ios・replay:r-oi979-cmp-sheet-undrawn-row-ipad(xcuitest・CMP) | replay:r-oi195-half-sheet・e2e:TestProjects/E2EY-Flutter/scenarios/_disabled/91_半分のシートの裏の行の名指し.swift・OI-58 |
| 背面を操作できる半分のシート | 横 | OI-879(xcuitest は見つけられず赤。inapp-boost は Flutter が断る・CMP と RN は押せる・SwiftUI は横でシートが全面に広がる) | e2e:TestProjects/E2EY-Flutter/scenarios/_disabled/91_半分のシートの裏の行の名指し.swift(S0020)・OI-58 |
| 暗幕つきのモーダルのシート | 縦 | e2e:TestProjects/E2EY-iOS/scenarios/_disabled/91_はみ出すシートの見切れた行.swift(inapp-boost)・replay:oi786-cmp-sheet-scrim-gone-ios(xcuitest・CMP・暗幕が消えたら止める)・replay:oi983-cmp-panel-swipe-start-ios(CMP・幅の広い画面・両モード)・replay:x1228-ilocal-r2F2-flutter・replay:x1228-ilocal-r2F2-rn・replay:oi1040-cmp-sheet-scrim-row-inside-ios(xcuitest・CMP・送った行が暗幕の枠に丸ごと入る) | replay:r-landscape-dialog-and-sheet-android(View)・replay:oi612(CMP・scroll:.up)・replay:oi582(CMP・戻しの払いが閉じた・畳んだ)・replay:x1228-pand-r2F3(Flutter・3ボタンのナビゲーションバー) |
| 暗幕つきのモーダルのシート | 横 | replay:oi786-cmp-sheet-scrim-gone-ios(xcuitest・CMP・暗幕が消えたら止める。inapp-boost は押さずに赤になることを 2026-12-30 の探索で確認) | replay:r-landscape-dialog-and-sheet-android(View)・replay:oi612(Flutter・scroll:.up) |
| メニュー・ポップアップ | 縦 | replay:oi852-uimenu-swipe-start-ios(xcuitest・OS のメニュー)・replay:oi923-cmp-menu-swipe-start-ios(xcuitest・CMP) | replay:oi612(RN・暗幕つきのメニュー)・OI-434 |
| メニュー・ポップアップ | 横 | replay:x1228-iultra-F1(xcuitest・CMP。inapp-boost は押さずに赤になることを 2026-12-30 の探索で確認) | replay:oi502 |
