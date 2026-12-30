---
paths:
  - "E2EApp*/**"
  - "E2EAppCMP/docs/ui-contract.md"
  - "E2EAppCMP/scripts/build-ios-device.sh"
  - "E2EAppIOS/Sources/UI/OverlayWindow.swift"
  - "E2EAppIOS/scripts/build-ios-device.sh"
  - "Scripts/e2e.sh"
  - "Scripts/e2e-negative.sh"
  - "Scripts/negative-controls.json"
  - "Scripts/negative_controls_judge.py"
  - "TestProjects/E2E-*/**"
  - "E2E*AppIOS/**/project.xcproj"
  - "E2E*AppCMP/**/project.xcproj"
  - "E2EXApp*/**"
  - "TestProjects/E2EX-*/**"
  - "Scripts/e2ex.sh"
  - "E2EYApp*/**"
  - "TestProjects/E2EY-*/**"
  - "Scripts/e2ey.sh"
  - "E2EZ*/**"
  - "TestProjects/E2EZ-*/**"
  - "Scripts/e2ez.sh"
  - "Tests/FleetestTests/DeepLinkSchemeSyncTests.swift"
---

# fleetest 自身の E2E(SUT) の規律

**UI フレームワークごとに SUT が5つ**ある(画面・`#id`・ラベルは全 SUT 共通契約):

| SUT | 実装 | プロジェクト | 対象 OS |
|---|---|---|---|
| `E2EAppCMP/` | Compose Multiplatform | TestProjects/E2E-CMP | ios + android |
| `E2EAppIOS/` | SwiftUI + 一部 UIKit | TestProjects/E2E-iOS | ios |
| `E2EAppAndroid/` | View/XML + 一部 Compose | TestProjects/E2E-Android | android |
| `E2EAppFlutter/` | Flutter | TestProjects/E2E-Flutter | ios + android |
| `E2EAppRN/` | React Native | TestProjects/E2E-RN | ios + android |

**共通契約に載らない定番部品の SUT が別に5つ**(`E2EXAppCMP/`・`E2EXAppFlutter/`・`E2EXAppRN/`・`E2EXAppAndroid/`・
`E2EXAppIOS/` → TestProjects/E2EX-*。回すのは `Scripts/e2ex.sh`・`e2e.sh` の対象外)。契約は `E2EXAppCMP/docs/ui-contract.md` と
`ui-contract-wave2.md`、書き方と癖は docs/user-docs/reference/writing/ui_component_patterns_ja.md、差の索引は FD-5.1

**実アプリで頻出しツールの判定を直撃する作りの SUT がさらに5つ**(`E2EYAppCMP/` 等 → TestProjects/E2EY-*。
入れ子スクロール・反転チャット・読み込み中の骨組み・途中まで払うスワイプ 等。画面は A1〜A18 のうち iOS が 17・CMP が 15・他は 14。回すのは `Scripts/e2ey.sh`)。
契約は `E2EYAppCMP/docs/ui-contract.md`(各画面の「罠」は意図して残す性質 = SUT 側で回避しない。下の E2EY の項)

**WebView の中の本物の Web アプリを操作する SUT がさらに5つ**(`E2EZAppCMP/` 等の殻 + `E2EZWeb/` の予約サイト → TestProjects/E2EZ-*。回すのは
`Scripts/e2ez.sh` = サーバーを起こして回し、終わったら止める。`--serve` はサーバーだけ)。画面は Web にだけある。契約は `E2EZWeb/docs/ui-contract.md`・
部品と遷移のカタログは `E2EZWeb/docs/catalog/`。
- **同じ画面を2つの版で持つ**(`/…` = アクセシビリティを正しく設定・`/noa11y/…` = `div` にクリックを付けただけ)。文言・`#id`・結果は同じで、マークアップだけが違う
- **シナリオは画面に見えている文字だけで書く**(`#id` は結果の表示 `#txt_*` を読むときだけ)。書けない・外れる形は、シナリオで避けずにツールの側を疑う(DR-389〜391)
- 読み取りの JS を変えたら `E2EZWeb/scripts/probe-dom.sh`(期待値つき・デバイス不要)。1ページを見るのは `scripts/read-dom.sh <パス> <画像.png>`

- **iOS のプロジェクトは `project.xcproj`(Xcode 27.2 の JSON 形式)を直接編集する**(DR-152。Runner + `E2EAppIOS` / `E2EXAppIOS` / `E2EYAppIOS` +
  `E2EAppCMP` / `E2EXAppCMP` / `E2EYAppCMP`)。**手書きで作り直さず既存を編集する**(xcodegen が暗黙に足していた既定値
  `CODE_SIGN_IDENTITY` / `TARGETED_DEVICE_FAMILY` 等が抜け、実機の署名に効く)・ターゲットの `id` は共有スキームの `BlueprintIdentifier` と一致させる。
  `Info.plist` もコミットするソース。**Flutter / RN の SUT は pbxproj のまま**(CocoaPods・flutter ツールが pbxproj を要る)。
  旧い `project.pbxproj` が同じ `.xcodeproj` に残ると xcodebuild が「Unable to read project」で落ちる → MN-102
- **iOS だけが持つ witness**: `E2EAppIOS/Sources/UI/OverlayWindow.swift` = **キーウィンドウに
  しない別 UIWindow のモーダル**(全画面 / 上部バナーの2形)と、診断画面の `#btn_request_photos`
  = **OS(SpringBoard)の権限アラートがアプリを覆う形**(別プロセスなので in-app の木に載らない。
  緑の回帰は `scenarios/16_システムアラート.swift`・**陽性対照は `_disabled/94_システムアラート.swift`**)。
  覆い・別ウィンドウに関わる変更は `TestProjects/E2E-iOS/scenarios/15_別ウィンドウのモーダル.swift`
  の5本で対照を取る(docs/verification/)。**条件判定の1本**(`ifCanSelect`)は ——
  **perform を通らないので操作・検証を直しても守られない**
- **要素の testTag/`#id`/ラベルの唯一の正は `E2EAppCMP/docs/ui-contract.md`**(全 SUT とシナリオが
  これを参照。片方だけ変えない。`uiContractSync.test.mjs` が E2E / E2EX / E2EY の各系統で
  契約ファイルの一覧と「SUT 側の `#id` が母体に実在するか」を検出)。**型語彙・OS/フレームワーク固有の罠だけ**は各 SUT の `<SUT>/docs/ui-contract.md` に置く
  (同じ `#id` でも型は SUT ごとに違う。例: ボタンは CMP/Android で `Cell`、View/XML なら `Button`)
- **シナリオは画面の解像度に依存しない形で書く**(DR-81)。**背の高い
  シミュレータで緑になっても、背の低い実機では落ちる** —— 逆向き(小さい画面で通したら
  大きい画面が落ちる)も同じだけ起きるので、**どちらか片方だけで判定しない**。
  判定は「その手順が窓の高さに依存していないか」の1点で、具体的には5つ:
  **①折り返しの下にある要素は `tap(..., scroll:)` / `scrollTo` で到達させる**
  (見えている前提で `tap` を書かない)/ **②送りの始点・終点は「その画面で確実に窓の中に
  居る要素」だけを使う** —— 見切れた要素はクランプされた座標を返すので、そこから払うと
  容器に当たらず1pt も動かない / **③1回の送りで届く距離を前提にしない**。慣性の量は
  窓の高さで変わる(実測: 3行×2回 < 4行×1回)/ **④`notExist` を「画面外へ出た」の観測に
  使わない** —— リストの再利用窓に残るかは窓の高さ次第(実測: 短い画面で4行・高い画面で5〜6行)。
  距離で担保するなら**両方の画面で実測してから**書く / **⑤対にして検証する2要素**
  (上端の結果表示と下端のボタン等)は、**最小サポート画面で同時にツリーへ載る**ことを
  SUT 側で保証する(`E2EAppCMP/docs/ui-contract.md` 全体規約)。載らないなら
  シナリオ側で回避せず SUT の配置を直す —— 送ってから読み返す形にすると `:above()` の
  相手がクランプされた残骸になり、検証そのものが成立しない。
  **確かめ方**: 変更したシナリオは**背の低い画面(iPhone SE (3rd generation) の Simulator)と背の高い画面の両方**で回す
  (片方だけの緑は根拠にならない)。**実機は `Scripts/e2e-devices.sh`**(全実機へ --broadcast。docs/verification/)。**iOS の実機は SUT の成果物が別**(各 SUT の `dist/ios-device`)—— `e2e.sh` は実機用を一度作ってある機械ならソースの鮮度と SDK(Flutter・Xcode)の版で作り直すが(判定は `Scripts/sut-rebuild.sh` の1か所。RN の依存は各ビルドスクリプトが `Scripts/rn-deps.sh` で lock に揃える)、
  `e2e.sh` を通さずに SUT を変えたら各 SUT の `scripts/build-ios-device.sh` を先に打つ(古いアプリのまま足した `#id` が not found で赤になる)。
  **実機の有無は物理端末だけに絞った一覧を全行見て決める**(`xcrun devicectl list devices | grep -i physical` /
  `adb devices -l`。`head` で切った一覧から「つながっていない」と言わない)
- **5 SUT のシナリオはほぼ同内容だが共通化しない**(DR-82・可読性優先)。DSL 変更のたび
  5箇所を編集することになるが、共通化すると SUT 固有の差(型語彙・フレームワーク固有の罠)が
  表現しにくくなる。**共通化を再提案しない**
- **ディープリンクの URL スキームは SUT ごとに固有**(`fte2ecmp`/`fte2eios`/`fte2eandroid`/
  `fte2eflutter`/`fte2ern`。契約は `E2EAppCMP/docs/ui-contract.md` §ディープリンク)。
  iOS は同一スキームを複数アプリが登録していても解決先を1つしか選ばず、E2E のシミュレータには
  iOS の SUT が4つ同居するため共有スキームでは配送先が端末ごとに揺れる。
  `Tests/FleetestTests/DeepLinkSchemeSyncTests.swift` が契約表との一致と SUT 間の重複を検出する
- **陽性対照(落ちるのが正常なシナリオ)は `_disabled/` に置き、`Scripts/negative-controls.json` に載せる**
  (`Scripts/e2e-negative.sh` が回す)。**`e2e.sh` は呼ばない**(`--negative` で明示)。回すのはユーザーの指示があるときで、
  実行は**機械ごとに1レーンの並列**(`negative_controls_dispatch.py`。既定でリモートも使う・`--local-only` で手元だけ・開始前にアラインを確かめる)。
  対照ごとの監視対象(表の `watches`)が前回 ✅ から変わったら `e2e.sh` の終わりに推奨が出るので、それを報告して指示を待つ。
  指紋照合 `heal-verify.sh`・FM 経路 `fm-verify.sh` も推奨だけ(単独でも回せる)で、**stale のときは e2e-negative.sh が同じ回の手元のレーンに入れる**
  (`--with-heal` / `--with-fm` / `--no-heal` / `--no-fm`)。対照を足したら `watches` も書く。
  期待値は**実測から**書き、
  落ちた `command`・`failureKind`・文言の断片・注記・`appCrash` まで固定する(赤なら何でも ✅ にしない)。
  iOS の権限アラートはボタンで答えるまで消えない(アプリを止めても権限をリセットしても残る)ので、アラートを出す対照には
  `resetPhotos` を付ける(前後で補助シナリオ `98_写真の権限アラートを閉じる` が閉じる。リモートのレーンでもその機械の台で閉じる)。
  run 全体・他のシナリオに効く対照(クラッシュ・打ち切り・前面を離れる)は表に `"batch": false` を付ける(同じ機械へ配る対照を1回の run にまとめないため。
  判断がつかなければ false)。長い対照は `"split": true` でシナリオごとに別のレーンへ配れる。表の順序も崩さない。
  載せ忘れは `vscode-fleetest/test/negativeControls.test.mjs` が落とす。経緯は docs/verification/testing.md「陽性対照スイート」

- **E2EY(`E2EYApp*` / `TestProjects/E2EY-*`)の SUT の「罠」は意図して残す性質で、SUT 側で回避しない**
  (契約 `E2EYAppCMP/docs/ui-contract.md` の各画面の「罠」)。赤を消すために罠を消す直し(離した速さを見ない
  `draggable` への書き換え・最寄りのアンカーへ落とす `FlingBehavior` 等)は**取り消す** —— 直すのはシナリオ(払う速さ等)
  かツール。ツールの限界と分かった赤は `@Draft("既知の制約: …")` で外し、FD-5.1 の
  「残っている制約」に並べる。委譲するときは指示書にこれと、**ツールの限界の候補の一覧**(シナリオを座標や別の書き方に
  替えて隠さない)を書く → MN-69.4

- **SUT の UI フレームワーク(Flutter・RN・Compose Multiplatform)の版を上げるときは docs/sut-framework-upgrade.md の手順で**
  (最新の安定版の調べ方・SUT をビルドする全機の SDK・3系統そろえて上げる・RN のひな形の差分と Pods の罠・回す範囲)
