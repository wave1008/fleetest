# UI フレームワーク別の差異(fleetest から見た)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 正典 | UI フレームワークごとの木の見え方と操作の効き方の差 | フレームワークで挙動が割れる変更を入れるとき(表に1行足す) | 部品ごとのシナリオの書き方(→ [user-docs/reference/writing/ui_component_patterns_ja.md](user-docs/reference/writing/ui_component_patterns_ja.md)) |

アプリの UI フレームワーク(Compose Multiplatform / Jetpack Compose・SwiftUI・UIKit・Android View/XML・
Flutter・React Native)によって、**木の見え方と操作の効き方が違う**。この文書は、その差を3つに分けて並べる。

| 区分 | 意味 | シナリオを書く人がすること |
|---|---|---|
| **A. 揃えている** | 素の挙動はフレームワークで違うが、ツールが吸収して同じ結果にしている | 何もしない(知っておくと、ログの注記や遅さの理由が読める) |
| **B. 揃っていない** | 原理的に揃えられない・揃えない判断をした。シナリオから違いが見える | 書き方で吸収する(`#id` で指す・echo の文字列で確かめる 等) |
| **C. 経路だけ違う** | 結果は同じだが、ツールの内部でフレームワークごとに別の手段を使う | 何もしない(性能・注記・フォールバックの理由として読む) |

正典は別にある: **型と `#id` の実測は各 SUT の `docs/ui-contract.md`**(母体は `E2EAppCMP/docs/ui-contract.md`)、
設計の根拠は `docs/design/`、性能の経緯は `docs/performance-tuning/`。ここは**横に並べて比べるための索引**で、
細部は各節から正典へたどる。

---

## FD-0 ツールはフレームワークをどう知るか

- **判定は `FTCore.AppUIFrameworkQuery` の1箇所**。順は「.app / .ipa / .apk の目印 → iOS シミュレータに入っている
  バンドル → bundle ID ごとの台帳 → in-app ブリッジの自己申告 → 不明」。目印の規則は `UIFrameworkMarkers`
  (ホストと in-app ブリッジが同じファイルを使う)。
  - iOS: `compose-resources` か実行ファイルの `SkikoUIView` → compose / `Flutter.framework` → flutter /
    `React.framework`・hermes・`RCTBridge` → reactNative / `SwiftUI.App.main()` → swiftUI / どれも無ければ uikit
  - Android: `AndroidPackageInspector`(ブリッジは申告しない)。**compose は「Compose を含む」**で、
    View/XML に Compose を混ぜたアプリ(E2EAppAndroid)も compose になる
- **分岐は「自前描画か」(`isSelfRendered` = compose / flutter)で書く**。個別の値で分けると、語彙を足した日に
  黙って外れる。
- 不明なときは**安全側**に倒す(空打ちを撃たない・撃ち直しをする・迂回しない 等。各節の「不明なら」)。
- 物理 iPhone ではアプリの中身が読めないので、材料が無ければ台帳、それも無ければ空打ちの判断だけ**要素の本当のクラス名と祖先**
  (主のドライバが XCUITest のとき。ランナーの `POST /renderer` = 非公開属性 `ElementType`。判定の表は `IOSRendererMarkers`・FD-0.1)、
  それも取れなければ**掴んだ要素の公開クラス名**(`AccessibilityClassHint`。Compose / Flutter の要素は `UIAccessibilityElement`、RN は `UIView`、
  SwiftUI は iOS 27 で `NSObject`・iOS 26 で `UIResponder`。UIKit の自前の要素(地図のピン等)も `UIAccessibilityElement` なので取り違える)。

### FD-0.1 要素単位の出どころ(実測 2026-11-24。使い方は DR-230)

アプリ単位の答えが不明になる場面(Android の標準アプリ・難読化した APK、iOS の App Store のアプリ)を、要素ごとの事実で補う材料。
規則に反する例は、下のどの確かめでも 0 件。

- **Android**(ブリッジの `AccessibilityNodeInfo`。どのアプリでも取れる)
  - `getSourceNodeId()`(隠し API のリフレクション。供給時の `hidden_api_policy=1` が前提で、設定できない端末では取れない)の上位32ビットが仮想 id。**-1 なら実体の View**(RN・AndroidComposeView / FlutterView / WebView の土台を含む)
  - 仮想 + `getAvailableExtraData()` に `androidx.compose.ui.semantics.id` → Compose
  - 仮想 + extras に `AccessibilityNodeInfo.unclipped*` / `chromeRole` → Web の中身(Chromium)
  - 仮想 + extras が `androidx.view.accessibility.AccessibilityNodeInfoCompat.*` だけ → ExploreByTouchHelper(古い Compose も同じ形になりうるので Compose とは言わない)
  - 仮想 + extras も availableExtraData も無い → Flutter が多いが、無いことからの判定なので申告しない
  - **実体の View で resource-id に `pkg:id/` が無い → RN の testID**(片方向。testID の無い RN は手がかりが出ない)。`pkg:id/` の無い ID は仮想の要素にも出る(Compose の testTag・Flutter の識別子・HTML の id)ので、実体の View と組でしか使えない
  - 確かめ: Pixel 4a・Pixel 3a・Emulator(Android 12・13・17)。起動画面 98 本・3,223 要素(答えは端末から取り出した APK)/ SUT 4 本の全画面とキーボード・ダイアログの状態 約 2,000 要素 / ID 付き約 10,000 要素(実体 + `pkg:id/` なしは RN の SUT 3 本だけ、RN 以外の実体 4,156 はすべて `pkg:id/`)
- **Android の Flutter の塗り順**(DR-235。debug / profile のビルドだけ = 拡張の登録が `if (!kReleaseMode)`。デバイスで確かめたのは debug だけ): アプリが logcat(タグ `flutter`)に出す VM サービスの URI へ、端末の中から素の HTTP GET で
  `ext.flutter.debugDumpSemanticsTreeInInverseHitTestOrder` を問う。ダンプはノードを前順(親 → 子・兄弟は奥 → 手前)で並べるので、後に現れるほど手前。
  仮想 id = `SemanticsNode.id`(flutter.jar の AccessibilityBridge が同じ番号で `setSource` する。65536 以上は埋め込みのプラットフォームビュー)。
  木の z が描画と逆になるのは、埋め込み層が子を読み上げの順(`childrenInTraversalOrder`)で足すため。費用は1回 約10ms(静止時の中央値 8ms・スクロールの最中の最大 50ms)。
  確かめ: Emulator(Android 17)の E2EY-Flutter の半分のシート・隠れるバー、E2EX-Flutter の FAB で全組が絵と一致(Tests/FTCoreTests/SemanticsPaintOrderTests.swift)。
  同じダンプで**同じ段落の文字の片**(RenderParagraph が認識器のある span のときに作る子。形は `FlutterSemanticsDump.textRunParents`)のうち、折り返した片(2行の外接矩形)が1行の片の中心を含む形は覆いと言わない(段落は字の位置で当たりを決めるので、1行の片の中心は自分の字の上)。release・答えの無い回は DR-230 の名指さない注意のまま
  hover の当たり判定(release でも効く候補)は端末のタッチ探索が有効でないと答えないので使えない
- **iOS**(XCUITest。注入不要)
  - 非公開の属性を名前で問う(`XCUIDevice.sharedDevice.accessibilityInterface` の `attributesForElement:attributes:error:`。番号では受け付けない)。`XC_kAXXCAttributeElementType` = **本当のクラス名**、`XC_kAXXCAttributeElementBaseType`(番号 5004)= 公開クラスの名前(今の `axClass`)、`XC_kAXXCAttributeViewControllerClassName`(番号 5042)= その View を持つ管理役のクラス名
  - XCUITest の木には土台の View(`FlutterView`・`RCTSurfaceView`・`ComposeContainer`・`_UIHostingView`)も節として入るので、要素から祖先へたどって**最初に当たった目印**で決められる(CMP の SUT は SwiftUI の中、WebView は各フレームワークの中、キーボードはアプリの上)
  - 公開クラスの名前(`axClass`)はフレームワークを言い当てない: `UIAccessibilityElement` は UIKit の自前の要素(地図のピン `VKPointFeatureAccessibilityElement`・キーボードのキー・カレンダーの時刻)にも出る。SwiftUI は iOS 26 で `UIResponder`、iOS 27 で `NSObject`
  - 費用: `ElementType` は要素ごとの問い合わせで 1 要素約 1ms。1 画面の全要素で Simulator 57〜271ms・物理 160〜700ms。名前の変化は Xcode の版で起こりうるが、テストでは検出できない(保存した JSON しか読まない)
  - 確かめ: Simulator(iOS 27.2)の標準アプリ 17 本 + SUT・物理 iPhone SE3(iOS 26.6.2)の標準アプリ 22 本 + SUT・SUT 4 本の全画面とキーボード・ダイアログ・WebView の状態

---

## FD-1 木の見え方(型・`#id`・ラベル)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

### FD-1.1 型の対照表(同じ `#id` を指したときの型。実測)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

| 要素 | CMP(iOS) | CMP(Android) | SwiftUI/UIKit | View/XML | Flutter(iOS) | Flutter(Android) | RN(iOS) | RN(Android) |
|---|---|---|---|---|---|---|---|---|
| ボタン | `button` | `button` | `button` | `button` | `button` | `button` | `button` | `button` |
| スイッチ | `switch` | `switch` | `switch` | `switch` | `switch` | `switch` | `switch` | `switch` |
| テキスト | `staticText` | `staticText` | `staticText` | `staticText` | `staticText` | `staticText` | `staticText` | `staticText` |
| パスワード欄 | `textView` | `secureTextField` | `secureTextField` | `secureTextField` | `textField` | `textField` | `secureTextField` | `secureTextField` |
| チェックボックス | `button` | `checkBox` | `button` | `checkBox` | `switch` | `checkBox` | `other` | `checkBox` |
| リスト行 | `button` | `clickable` | `clickable`(UITableView) | `clickable` | `button` | `button` | `button` | `button` |

- **A. 揃えている**: ボタン・スイッチ・テキストの3つは全フレームワークで同じ型になる(下の 1.3)。
- **B. 揃っていない**: 入力欄・チェックボックス・ラジオ・スライダー・リスト行は、iOS 側の a11y が役割を
  出さないので揃えられない → **これらは型ではなく `#id` で指す**。
  - 入力欄: CMP(iOS)は単一行・パスワード・複数行とも `textView`。Flutter(iOS)は `textField`。
    **マスクの有無は iOS の Compose / Flutter では型に出ない**
  - 複数行の入力欄: SwiftUI/UIKit と RN(iOS)は `textView`、Android は `textField`

### FD-1.2 `#id` の出し方(アプリ側の作法。守らないと `#id` が全滅する)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

| フレームワーク | 作法 | 罠 |
|---|---|---|
| Compose(Android) | `testTagsAsResourceId = true` をルートで立てる | **ダイアログは別ウィンドウ**なので、ダイアログにも付け直す(忘れると Android だけダイアログ内の `#id` が全滅) |
| Compose(iOS) | `testTag` がそのまま identifier | **Scaffold 等の容器の testTag は AX に出ない** → 着地判定は葉(Text/Button)で |
| SwiftUI / UIKit | `.accessibilityIdentifier` | **UIAlertController の title / message には効かない**(ボタンには効く)→ 見出しはラベルで指す |
| View/XML | `android:id` | **実行時に resource-id を作れない** → 動的リストは `res/values/ids.xml` に静的宣言。AlertDialog の既定ボタンは `android:id/button1` になる |
| Flutter | `Semantics(identifier:)` + `MergeSemantics` | **`ensureSemantics()` を呼ばないと木が空**。Slider を `MergeSemantics` で包むと **iOS の木が丸ごと空** |
| React Native | `testID` | RN 0.65 以降(それ以前は Android に出ない)。Modal 内にも届く |

### FD-1.3 ツールが揃えている木の違い(A)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

| フレームワーク | 素の挙動 | ツールの吸収 | 場所 |
|---|---|---|---|
| Compose(Android) | Button 等の役割が「同じ矩形の無名の子」として出る。見切れると親と子が別々に切れ、同じ要素が `button` と `clickable` を行き来する | 2辺以上が一致・面積3倍以内の子の役割を親へ引き上げる | `SnapshotBuilder.looksLikeRoleMarker` |
| Flutter(Android) | テキストが `android.view.View` のまま(contentDesc だけ) | 子を持たない葉 + contentDesc を `staticText` にする | `SnapshotBuilder.mappedType` |
| Flutter(Android) | `#id` が入力欄でなく外側の入れ物に付く(入れ物は editable でなく、欄は id を持たない) | 入れ物の今の枠に収まる editable を引き直す(座標で追うと、キーボードで欄が動いた後に見失う) | `InputInjector.editableInsideTagged` |
| Android(Emulator) | 撮れていないスクショに**ステータスバーだけ**が残る(本体は真っ黒)。下端だけ除く黒い絵の判定では黒と言えず、可視性検証が OCR だけで「描かれていない」の赤を出した | 可視性検証の素通りは上端の帯も除いて判定する(凍結の警告の判定は変えない) | `BlankFrameDetector.isBlackApartFromSystemBars` |
| Compose(Android) | ブリッジが送るタッチの「道具の種類」が不明だと、指と数えない部品がある(M3 の `TooltipBox` は長押ししても出なかった) | 送るタッチは指(`TOOL_TYPE_FINGER`)と明示する | `InputInjector.event` |
| Compose(iOS / Android) | 操作の直後、絵は既に新しい状態なのに、木(アクセシビリティ情報)のラベルが遅れて追いつくことがある。「絵が古い」の判定(絵は同じなのに木が変わった)と同じ形になり、最新の絵を古いと読み違えて撮り直しの予算いっぱい待っていた | 古いと判定した絵でも、期待する文字が丸ごと読めれば古くないとみなす(注記 `stale-frame-text-visible`)。本当に古い絵(期待する文字が無い)は従来どおり待つ | `StepExecutor.staleFrameShowsExpectedText` |
| Android(全般) | 自動でフォーカスを取る欄(ダイアログの autofocus)は、キーボードが上がる間に動く | 対象の欄が既にフォーカスを持っていれば、入力の前のタップを撃たない(id で引けた欄だけ) | `BridgeRouter.tapUnlessAlreadyFocused` |
| iOS(in-app) | 同上(Flutter の iOS でも同じ形で閉じた) | 入力の前のタップは、欄が形を変えずに動いていたら動いたぶんだけ追う(大きさが変わっていたら snapshot の座標のまま) | `InAppBridge.pointFollowingMove` |
| Android(全般) | アプリが切り替わった直後、スクショが前のアプリの最後の絵を返し続けることがある(配信中・負荷時) | 起動の直前の絵と木を控え、最初の可視性検証でも「木は変わったのに絵は同じ」を拾う(注記 `stale-screenshot`・赤にしない) | `StepExecutor.recordPreLaunchFrame` |
| Compose(iOS) | アクセシビリティの枠は「後から描かれる兄弟のタッチ範囲に覆われていない部分」で、一覧の上端で半分隠れた行のタッチ範囲は上端を越えて申告される。一覧の上に置いたテキストの枠が、画面では何も覆っていないのに下側を削られ(24pt → 8pt)、可視性検証が文字の上半分だけを切り抜いて誤反転した | テキストの下端が、一覧の上端より上へはみ出した行の上端と接していたら、切り抜きの枠だけを一覧の上端まで戻す(注記 `a11y-frame-restored`。木の枠は変えない) | `TouchOverhangFrameRestore` |
| SwiftUI | Toggle が同じ枠の `switch` を2つ出す。UIAlertController のボタンが同じ id で2つ | 何も足さない方を畳む | `SnapshotDedupe` |
| React Native(iOS) | `FlatList` の testID が非スクロールのラッパーに付き、実際にスクロールするノードが別に出る | 同じ枠の「id 付きラッパー + 匿名 scroll ノード」を1つに統合 | `SnapshotDedupe` |
| React Native(iOS in-app) | id 付き Text が「id 付き + 同じラベルの id 無し」の対で出る | uikit 系のときだけ畳む | `SnapshotDedupe`(`InAppDriver`) |
| React Native(Android) | Pressable の内側の Text が、ボタンと同じラベルの別ノードで残る | ボタンに内包される同ラベル・無 id の staticText を畳む | `SnapshotDedupe.dropLabelTwinsInsideButtons` |
| Compose / Flutter(iOS in-app) | 入力欄が UITextField ではない合成 AX 要素で、in-app だけ `other` になっていた | テキスト入力の trait と `UITextInput` 準拠で型を付け、XCUITest と揃える | `InAppSnapshot.elementType` |
| Flutter(iOS) | SnackBar の文言が「頻繁に更新される」特性だけのノードで、型が Other・id 無しのため木から落ちていた(中のボタンだけ出る) | ラベルを持つライブリージョンを `staticText` として出す(in-app・XCUITest とも) | `LiveRegionText.isLabelOnlyLiveRegion` |
| RN(iOS・in-app) | `Pressable` は既定でアクセシビリティ要素になり、名前も id も無いと木に出ない。その中の id つきの View(`pointerEvents="none"` の欄)まで消えていた(XCUITest の木には出る) | 木に出さなかったアクセシビリティ要素は葉にせず、中を辿る | `InAppSnapshot.collect` |
| iOS(XCUITest) | キーウィンドウにしない別 UIWindow(アプリ内メッセージ・上部バナー)は、中身は木に載るが窓の枠が載らない。窓の背景がタップを受け止める帯を木から言えず、バナーの下の要素への tap が done のまま外れた | 本体の窓より手前の窓の枠を `overlayWindowFrames` で申告し(キーボードの窓は除く)、中身に `inOverlayWindow` を付ける(Android と同じ契約。判定は `OverlayWindowOcclusion` の警告)。**キーボードの窓が出ている間は申告しない**(形が状態で変わり目印で拾い切れない = 見逃す側)。**in-app は `overlayWindowFrames` を申告しない**(タップは要素の activate で手前の窓に吸われない)。別の欄 `coveredByFrontWindow`(手前の窓に覆われて木から落とした要素の数と枠。v276)は失敗文の名指しにだけ使い、判定には使わない(`waitSeconds:` を伸ばす誤った直しをさせないため) | `BridgeRouter.overlayWindows` |
| UIKit / SwiftUI(iOS in-app) | 検索欄(`UISearchBar` の中身)が in-app だけ `textField` になり、`.SearchField` がブリッジで当たり外れした | 検索の trait か `UISearchTextField` なら `searchField`(XCUITest と同じ) | `InAppSnapshot.elementType` |
| Compose(iOS) | 容器の外の行(ghost)を、ラベル無しで木に残す | 見切れの判定を容器基準にし、画面端に積もった行の山は遮蔽物扱いしない | `clippingContainer` / `OcclusionSuspicion` |

### FD-1.4 揃っていない木の違い(B)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。以前の確認(2026-10-02 最後に確かめた日の時点を git から復元): iOS ブリッジ v139・Android ブリッジ VERSION_CODE 85・Compose Multiplatform 1.11.0・Kotlin 2.4.10・React Native 0.86.2。macOS・Xcode・ランタイム・デバイスは未記録

| フレームワーク | 違い | シナリオでの扱い |
|---|---|---|
| 自作の部品(SwiftUI の Button で作ったチェックボックス・ラジオ等) | チェック状態を a11y に一切出さない(value も selected trait も無い) | **見本画像を `vision/classifiers/CheckStateClassifier/[ON]`・`[OFF]` に置けば画像で判定できる**(CheckStateClassifier。witness は E2E-iOS の `#cb_agree` / `#radio_*`)。見本が無いと `checkIsON` は「reports no check state」で落ちる。ほかの手段は **echo の文字列**(`agree=true` 等)か、アプリ側で公開する(SwiftUI なら `.accessibilityRepresentation { Toggle(...) }`) |
| Compose(iOS)の Checkbox/Radio・Flutter(iOS)の Radio | **オンだけ**報告する(オフと「状態を持たない」が同じ見え方) | 同じシナリオで一度オンを見た要素ならオフも確定する。見る前の `checkIsOFF` は通して警告。**見本画像を置けば、見る前のオフも画像で判定できる**(FD-2.6) |
| Flutter・Compose(iOS)・Android | indeterminate(一部だけ選択)をオフと区別して出さない(Flutter は `"0"`) | **`[INDETERMINATE]` の見本画像を置けば画像で判定できる**(FD-2.6)。ほかは echo の文字列で |
| WebKit の `<input type=radio>`(XCUITest 経路) | id の無い `other` 型(ラベル・value `"1"`/`"0"` 付き)で届き、木の規則(id の無い `other` は落とす)で**要素ごと消える** | in-app(DOM 経路)なら読める。XCUITest ではラベルのテキストを指す |
| 数字・電話のキーボードの欄への `type`(キーボードに無い文字を打つ) | 注記だけ付ける(合否は変えない・人が画面のキーボードで打てない文字)。**iOS の inapp-boost モードの UIKit・SwiftUI・RN・Compose・Flutter は数字パッド(NumberPad / ASCIICapableNumberPad の 0-9 以外)で付く**(電話・小数のパッドは見ない)。**Android は inputType が number / phone で本文に文字(`Character.isLetter`)があるとき**(View・RN で確認。Compose(CMP)と Flutter は inputType を申告しないので黙る)。iOS の xcuitest モードは keyboardType を読めないので黙る(Flutter(iOS)の受け口は keyboardType に答えるので付く) | 打てる文字かは欄の仕様(`inputType` / `keyboardType`)で確かめる |
| Compose(iOS) | `testTag` だけの Row/Column を子の無い葉で出し、中身は一番近いまとまり(semanticGroup・クリック可能な要素)の直下へ兄弟として繰り上げる(Android は同じ画面を入れ子で出す。CMP 1.11・sut-ec-mobile のカートの AX を lldb で直に読んで確認 2026-11-16)。`#行 >> #ボタン` が iOS だけ一致しない | スコープの祖先には中身を子に持つ容器を選ぶ。無ければ一意な `#id`・ラベル・相対セレクタで書く。失敗文が `the scope's container … has nothing under it` で知らせる(DR-181) |
| SwiftUI・Compose(iOS) | Slider の value が `"50%"` などパーセント表記 | 値は echo の文字列で確かめる |
| SwiftUI(UITableView) | 画面外の行ラベルが、id 無しで全行分木に残る | ラベルの部分一致で不在検証しない |
| React Native(iOS in-app) | Modal の中身と背景が同じ木に載りうる(XCUITest は Modal だけ)。in-app が背景を外すのは、`accessibilityViewIsModal` を立てた可視の view の手前の兄弟だけ(`InAppSnapshot.modalChildOnly`。FD-2.1)なので、RN の Modal がその旗を立てない形では外れない(旗の有無は未観測) | ダイアログ内は背景と衝突しない `#id` で指す |
| UIKit・React Native(iOS in-app)と Android / SwiftUI・CMP・Flutter(iOS)と XCUITest | 塗り順(`z`)を申告するのは前者だけ(in-app はビュー階層の前順 + `layer.zPosition`。木の全要素の番号が決まるときだけ = 全か無か。RN の Text の文字の断片は段落のビューの番号を継ぐ)。後者は木の順で手前を推定する | 固定のバーの裏へ回った要素への tap は、前者では覆いとして名指しされて見えている部分を押す・薄ければ撃たない。後者は木の順の推定なので外れうる |
| UIKit・React Native(iOS in-app)と SwiftUI・CMP・Flutter(iOS)・XCUITest モード・Android | ボタンが**タイトルとして描いている文字**(`ElementInfo.drawnTitle`)を申告するのは前者だけ(UIKit は `UIButton.titleLabel` の表示中の文字・RN はボタン配下の表示中の文字がちょうど1つのとき)。後者は申告が無く、ボタンの a11y ラベルが描かれた文字か説明文かを木で見分けられない | 前者のボタンはタイトルを textEquals 等で確かめると、タブバーの下・容器の縁で切れていれば赤(テキストの可視性検証の対象に入る)。後者のボタンは従来どおり検証の対象外なので、見えているかは押した後の結果で確かめる |
| Compose(Android)と iOS | Compose は商品画像のような画像を型 `staticText`・ラベル = 説明(contentDescription)で出すことがある(sut-ec-mobile の商品画像。2026-12-13 に Emulator で観測)。iOS の画像は型 `image` | 型を書かないラベル指定は、iOS では画像を外す(DR-270)が、Compose ではその画像にも当たり、木で先に来ると描かれた文字より先に選ばれる。描かれた文字を指す書き方(MCP の応答が示す代わりのセレクタ)で書く。説明だけの要素を候補から外す直しは採らない(DR-326) |
| UIKit / SwiftUI(iOS in-app) | スクロール容器を `other`(+ スクロールの印)で出す(XCUITest は `scrollView` / `table` / `collectionView`)。ピッカーのドラムを `pickerWheel` で出さない(調整の trait で `slider` になる) | 容器・ドラムは型セレクタでなく `#id` かラベルで指す |
| Flutter | ダイアログは Navigator のオーバーレイ = 普通の木なので、見出しにも `#id` が付く(SwiftUI は付かない) | 見出しは SUT ごとに id / ラベルを選ぶ |
| UIKit / SwiftUI(iOS in-app)と XCUITest | 部品の中の飾りの画像(アクセシビリティ要素でない。`UISearchTextField` の虫眼鏡 `#magnifyingglass` 等)を in-app は出さず、XCUITest は `image` で出す(E2EX-iOS の検索バーで両モードの木を採って確認) | 作成(xcuitest の MCP)で見えた飾りの画像を検証に使わず、部品そのもの(`searchField` 等)を指す |
| CMP(iOS)・Flutter(iOS)・RN(iOS / Android) | 入力欄の `text` が値ではなく**プレースホルダ**を返す(空欄で `"単一行"`。RN は入力後も)。他は空欄で空・入力後は nil。**`value` は全 SUT で値を返し、空欄は空**(2026-10-02 実測・5 SUT × 両 OS × 両モード) | 入力欄の値は `value*` で見る(空欄は `valueIsEmpty`)。入力欄に `text*` を当てない。witness は全 SUT の `24_空欄と否定形の検証.swift` |
| CMP(iOS)と SwiftUI / UIKit・RN・Flutter・WebView(XCUITest) | 空白だけが入った欄の `value` が、CMP だけ空と同じ nil になる(ほかは空白のまま読める)。placeholder と同じ文字列は SwiftUI・RN で nil、Flutter で値として読める(iOS 27.3 の Simulator で実測) | `type` の後に見えた余りの空白を、CMP では前の中身、ほかでは本文の前後に増えただけならアプリが足したものと読む(`TypeReadback.whitespaceOnlyValueIsReadable`・DR-375) |

---

## FD-2 操作

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

### FD-2.1 タップ

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。この節の 2026-11-03 の行は Simulator iPhone 18 Pro / iOS 27.2・Emulator Pixel 10 Pro / Android 17・iOS ブリッジ v246・Android ブリッジ VERSION_CODE 123 で確かめた。この節の 2026-11-07 の行(`modalScope`・`coveredByFrontWindow`)は iOS ブリッジ v278・Android ブリッジ VERSION_CODE 127 で確かめた(Simulator / Emulator の版は未記録)

| フレームワーク | 違い | 区分 | ツールの動き |
|---|---|---|---|
| 全部(Android の `openURL` / `launchApp(url:)`) | iOS は URL のスキームを持つアプリへ届く。Android は am start に対象アプリの package を付けるので、別のアプリのスキームの URL は届かず am の出力で赤だった | A | 撃つ前に `cmd package resolve-activity` で対象アプリがその URL を受けられるかを照会し(終了コードを見る)、受けられないときは package なしで配る。照会が失敗したら従来どおり package 付き。失敗文は1行目が事実 |
| 全部(iOS in-app) | 要素の既定動作(`accessibilityActivate`)が効く要素と効かない要素がある。RN の Pressable は tap の 96% が効かない | C | 効かなければ合成タッチに落ちる(注記 `activate did not fire -> synthetic touch`) |
| Compose(iOS in-app) | 画面遷移の直後、要素は木にあるのに activate がまだ効かない瞬間がある | A | **自前描画のアプリだけ**、整定を待って要素を取り直し activate を撃ち直す(`retriesUnfiredActivate`)。他のフレームワークでは撃ち直しても効いた実績が無いので、合成タッチの前に整定を待つだけ(v110) |
| Compose(iOS in-app) | 画面の差し替えが CA のアニメを伴わず数フレームに分かれて進む(①見出しだけ次の画面・本文は前の画面 → ②本文が空 → ③次の画面)。重いフレーム(初回の画面の合成)で CA の整定が①で返り、直後の `exist` / `ifCanSelect` が前の画面の要素を在ると答えた(2026-12-08 の探索。M4Max で 4/16) | A | **自前描画のアプリだけ**、操作の後の CA の整定に続けて a11y の木の指紋が 100ms 変わらないまで待つ(上限 500ms・尽きたら `settle capped`。`settlesA11yTreeAfterAction`・`InAppSettle.waitForTreeQuiet`。v342)。遷移のアニメの完了は待たない(クロスフェードの間、木は動かない)。Flutter は測っていない |
| React Native(iOS in-app) | コールドラウンチ直後にレイアウトが確定し、保存時の座標が1要素ずれる | A | 合成タッチの直前に要素を1回取り直して、今の座標で撃つ |
| SwiftUI(iOS in-app) | 合成タッチでは Button のジェスチャが発火しない | C | activate を最優先。座標指定も「その点を含む最小の要素」を activate する |
| UIKit / SwiftUI / RN(iOS in-app) | 長押しで開いたメニューは、指を離した後に CA のアニメを伴わずに動く間、合成タッチを捨てる(整定は「アニメ無し」で抜ける)。E2EX-iOS の長押しメニューで 8 台同時に 15/24 が空振り | A | 合成タッチの直前に、整定に続けて**押す要素の枠の**絵が止まる(1 フレームあけた画素の指紋が一致する)まで待つ(`InAppSettle.waitForStillFrame`・上限 800ms・v223)。直した後は 24/24。窓全体で見た版(v222)はプルダウンメニューの項目が窓の別の場所の動きで毎回 0.5〜0.8 秒待った。項目そのものが約 0.7 秒動くプルダウンメニュー(E2EX-iOS の2項目)は今も待つ —— 動いている間に撃っても効く部品と効かない部品(長押しメニュー)を見分ける根拠がまだ無い |
| Compose(iOS) | 画面外の要素の枠がクランプされ、`isHittable` も壊れている | C | 座標タップを維持(`.tap()`・`isHittable` を使わない) |
| 全部(DSL の座標の `tap(x:y:)` / `doubleTap(x:y:)`) | 画面の外の点を撃つ前に断る範囲が割れる。iOS の inapp-boost の自前描画(Compose・Flutter・判定不明)は撃つ経路を決めるのに木を読むので画面の大きさまで断る。UIKit・SwiftUI・RN・Android は負の座標だけ断る | B | 往復を足さないため、木を読む経路だけで画面の大きさを見る(判定は MCP と共有の `isPointOnScreen`)。正の画面外はブリッジの判定に任せる(in-app は画面外を失敗にする)。画面の外を指す座標を書かない |
| 全部(iOS in-app) | activate も合成タッチ(要素の窓へ直接送る)も、手前の窓・重なった view を素通りして要素に届く(本物の指では押せない要素も押せる) | C | 撃つ点で UIView の hitTest を1回行い、別の view が受けるなら、inapp-boost モードの `tap` は in-app で押さずに XCUITest の本物のタッチへ回す(注記 `real-touch-after-inapp-hit-miss`・DR-306。XCUITest ブリッジが居ないときは押して注記 `inapp-tap-outside-hit-area`)。**判定できるのは UIKit と、UIView に辿れる SwiftUI の要素**(重なった view・別の窓)。**SwiftUI の `.contentShape` 抜けは hitTest に出ない**(AX の当たり判定も「届く」)ので、活性化の点が枠の外側 4 分の 1 にあれば別の注記 `inapp-activation-point-off-centre`(SwiftUI / UIKit のアプリだけ。**RN は活性化の点が押せる範囲と無関係なので使わない**)。**Flutter は判定できない**(当たるのは常に FlutterView)(v159・v160。MN-77)。**UIKit / SwiftUI の一覧でスワイプのボタンを出したままの行**は撃つ点が行自身でも in-app で押さず XCUITest へ回す(v354) |
| 全部(iOS in-app) | 確認ダイアログ(iOS 27 は popover 形式で hitTest が背面のボタンに当たる)・全画面カバー・アラート・メニューの間、背面の要素が木に残って exist / tap / notExist が XCUITest と逆になった | A | 木の走査が `accessibilityViewIsModal` の可視の view を持つ階層で、その view と手前の兄弟だけを残す(`BridgeAPI.visibleModalChildStart`・UIKit / VoiceOver / XCUITest と同じ規則。v239。旗の実測は E2EX-iOS の4形)。背面への tap は XCUITest と同じ「cannot resolve」で赤になる。**外した兄弟の数と旗付きの view の枠は `modalScope` で申告する**(v278・`modalChildOnly` が `CoverTally.recordModal` へ渡す)。解決できない失敗文はキーボードでなくそのモーダルを名指し、閉じる tap(キーボードを閉じるための背景タップ)は撃たない |
| React Native(Android) | ボトムシートの部品はシートの面を名前つきの SeekBar(「Bottom Sheet」)として a11y に出し、id は無い | A | 名前のある Slider は id が無くても木に残す(`SnapshotBuilder.shouldInclude`・Android ブリッジ 153)= 見出しの帯の下の行への tap はシートの面を名指して撃たずに断る(2026-11-26 実測) |
| Compose(iOS in-app) | ダイアログ・ドロップダウンメニューは本体と別の UIKit の層(`UIKitComposeSceneLayerView` を直接の子に持つ入れ物)に描かれ、開いている間は本体の `AccessibilityRoot` が空になる(背面が木から消える)。`accessibilityViewIsModal` はどの要素も立てない | A | 層があり本体の根が空のときだけ `modalScope`(外した数 1・層の要素の枠)を申告する(v319)。背面への `notExist` に `absence-behind-modal`、背面への tap の失敗文は「先に閉じる」。層が無い画面・インラインのパネルでは申告しない(2026-11-26 実測) |
| Flutter(iOS in-app・Android) | ダイアログは同じ FlutterView の中のセマンティクスのノードで、別の層も modal の旗も無い(全面の「Dismiss」の要素だけ) | C(既知の制約) | 名前・形からダイアログと推測しない(DR-3)= 背面への `notExist` は注記の無い緑のまま(OI-200)。**Android の debug / profile のビルドだけ**、アプリの VM サービスのダンプがダイアログの役割(`role: alertDialog` 等)を申告している間の否定の検証に `absence-behind-flutter-dialog`(DR-235) |
| React Native(iOS XCUITest・MCP の `ft_batch` を含む) | Modal(`animationType="fade"` = UIKit のクロスディゾルブ。RN は長さを指定しない)が開く 約 0.52 秒の間に届いた tap は UIKit に捨てられ、何も起きない(本物の指と同じ経路。in-app は合成タッチを窓へ直接送るので起きない)。E2E-RN の xcuitest でダイアログの3本が 16 本中 10 本赤 | A | **出てきたばかりのダイアログ・シートの中の要素を押す前だけ** 0.55 秒待つ(`PresentedOverlayTapWait`。条件: RN・XCUITest で押す・前の tap の木に無かった要素・木が画面の 30% 以上を空けている。注記 `waited-for-presented-overlay`)。**打ち直さない**(実験で、画面を変えないのが正しい「交互にダイアログ」を二重に押した)・**画素を撮らない**(負荷)。長さの実測: iOS 27 Simulator の描画プローブで開く 516〜517ms・閉じる 500ms(5 回)。全画面で開く Modal は拾えない |
| SwiftUI・Compose・Flutter(iOS in-app) | 木に塗り順が無い(FD-1.4)ので、シート・隠れたバー・縮んだヘッダの裏の要素(描かれていない・覆われている)を、木の上では「覆われている」と言い切れない。12周目の探索(2026-11-04)で、全開・半分のシートの裏の行・隠れたバーのボタン・縮んだヘッダの「フォロー」を in-app が直接押して ok になった(SwiftUI・Flutter・CMP。RN・UIKit は z で断る) | C(既知の制約) | **木の順で手前を推測して撃ち方を変えない**(`PaintOrder.isReal` が false の木では、覆いを外す送り・見えている部分を押す・薄ければ断る・別の一致へ替える・1回の送りで外せない覆い・縁のバーを働かせない。推測を足すたびに別の縁で誤った赤が出た = 9〜11周目)。中心を撃ち、後続が赤になったときだけ失敗の文言が直前の手の覆いの疑いと直し方を言う(`coveredTouchHint`)。材料で決まる形は残す: 外側の一覧に切り取られた(容器の窓)・キーボードと別ウィンドウ(申告)・**撃つ点に別のスクロール容器の押せる要素が重なるときだけ XCUITest の `isHittable` を聞き、`false` と答えたら撃たずに断る**(`TapTargetGeometry.otherLayerCoverSuspect`。半分のシートの裏の行 = CMP・Flutter・RN、隠れたバーのボタン・縮んだヘッダの裏の行 = CMP・SwiftUI。`false` は SwiftUI で送って戻した FAB だけ誤った = 本物のタッチは FAB に届く。inapp-boost モードは in-app の当たり判定 `/touchlands` で「対象に届き、覆いの候補のどれにも届かない」と言えたときだけ撃つ = `TapTargetGeometry.touchClearsCovers`・注記 `touch-reaches-target-despite-hit-test`。自前描画は全要素が同じ view なので断るまま・xcuitest モードは聞けないので断るまま。自前描画で AX の当たり判定が系統の外の要素を答え、その枠が撃つ点を含んだ回は注記 `ax-hit-other-element-at-centre` だけ = 測る口・OI-170 ①)。**`true` は誤ることがあるので「押せる」の根拠にしない**(SwiftUI の半分のシートの裏の行は全部 `true`・CMP の縮んだヘッダでナビゲーションバーの裏の `#btn_follow` が `true`)。inapp-boost モードでは `true` のときも `/touchlands` を聞き、**全部の view を引けて、対象に届かず覆いの候補に届く**と言い切れたときだけ断る(`TapTargetGeometry.touchLandsOnCoverInstead`。2026-11-25: E2EY-iOS の半分のシートの裏の `#row_main_08` を断り、見えている背面の行・シートの行・E2EY の CMP・Flutter・RN のシート・E2EX-iOS の FAB は従来どおり撃つ。自前描画は対象にも届くので断らない)= 残るのは xcuitest モードと自前描画(CMP の `#btn_follow`)。**候補が空でも、対象の中心に容器の窓の外へ出た(送り残しと読まれる)別の層の押せる要素が重なるときは `isHittable` を聞き(`TapTargetGeometry.outsideWindowOverlapProbe`)、`false` のときだけ断る**(隠れたバーのボタンは木に元の位置のまま残り、一覧の行が窓の上端の外から重なる。手前とは言えないので名指さない。inapp-boost モードは同じく `/touchlands`)。シナリオ側は押した後の画面を必ず確かめる(user-docs「覆われた要素を押した後は結果を確かめる」) |
| SwiftUI / CMP・UIKit(iOS inapp-boost の `tap(sel, linkText:)`) | 文中のリンクの位置の決め方が割れる。SwiftUI の `AttributedString` のリンクは in-app の木に子として出ないが XCUITest の木には出る。CMP・UIKit の文中のリンクはどちらの木にも子が無い | A | in-app の木 → アプリの XCUITest の木 → OCR の順(DR-253。OCR の有無に関わらず)= SwiftUI は XCUITest の木の子の位置(注記 `located by the app's XCUITest tree`)、CMP・UIKit は OCR(`located by ocr`。OCR の無い macOS 26 では赤 = OI-425)。2026-12-02 に M2Ultra の E2EY-iOS / E2EY-CMP の文中リンクで確かめた |
| Flutter / SwiftUI(折り返した文中リンク・大きい文字サイズ。SwiftUI は iOS だけ) | 折り返したリンクの子の枠(2行の外接矩形)に XCTest が返す押す点が割れる。SwiftUI は字の上の点を返し、Flutter は外接矩形の中心をそのまま返す | A | 押す点が中心から外れていればそれを押す(DR-257)・中心と同じなら段落の前後の文字の片を引いた1行目の片を押す(DR-257 の追補・`LinkTextLocator.uncoveredPoint`)。2026-12-03 に M2Ultra の E2EY-Flutter の iOS で hitPoint = 中心を測った。Android の Flutter も子の枠が2行の外接矩形で、押す点の照会が無いので、段落の片を引いた残りが決まればそこを押す(`LinkTextLocator.androidWrappedPoint`) |
| Flutter(Android の折り返した文中リンク) | 折り返した後ろの文字の片の枠(2行の外接矩形)がリンクの中心を含み、塗り順でも手前と出る。debug / profile のビルドだけ VM サービスのダンプで同じ段落の片と分かる | B | debug / profile で、名指しを抑える組(Android の Flutter と分かっている・同じ仮想の描画ホスト)のときは、同じ段落の折り返した片が1行の片を覆う形を覆いと言わない(段落は字の位置で当たりを決める。1行の高さは他の片から取るので、片が2つだけの段落は従来どおり。DR-235・`PaintRankAnswer.coverIsWrappedTextOfSameRun`)。release・答えの無い回は DR-230 の名指さない注意(合否は変えない) |
| React Native(iOS。寄せのドラッグが XCUITest へ回る経路) | 容器の縁をまたいだ行へのタップの前の寄せ(押して 0.15 秒 → ゆっくり送るドラッグ)を、押せる行の上から始めると、その行の押下になって遷移することがある(2026-11-03 E2E-RN の横向き: 始点が隣の「WebView」の行に乗り 3/3 で遷移) | A | 寄せの始点が押せる要素(ボタン・行・入力欄)に乗るなら、行と行の隙間へずらす(`TapTargetGeometry.dragStartOffPressables`。隙間が無い一覧では今までどおり)。直した後は 8/8 で押せた。寄せの後に対象を引けなければ撃たずに失敗にする(全フレームワーク)。寄せが収まりきらなかった回の次の画面の最初のタップが飲まれる形は残る(OI-146) |
| View/XML(Android) | 送れる容器の無い画面で払うと、始点の下の押せる行がそれを押下として受ける(E2EY-Android の横向き・Pixel 3a: 縁で 4px 切れた行への寄せで別の行が押された 5/5) | A | 木が実体の View だけで、スクロールする容器・WebView・伸縮するパネルの申告が1つも無ければ寄せず、見えている部分を押す(`NothingToScroll`)。Compose・Flutter・出どころの申告が無い木は従来どおり寄せる |

### FD-2.2 スクロール探索の直後のタップ(空打ち)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。以前の確認(2026-10-11 最後に確かめた日の時点を git から復元): iOS ブリッジ v175・Android ブリッジ VERSION_CODE 100・Compose Multiplatform 1.11.0・Kotlin 2.4.10・React Native 0.86.2。macOS・Xcode・ランタイム・デバイスは未記録

- **Compose / Flutter(iOS)**: スクロール容器が**次の1タッチを消費する** → 探索の終わりに、クリックにならない
  ドラッグ(空打ち)で肩代わりする。**A**(利用者は意識しない)
  - 指を離す点は要素の矩形の外へ横に抜く(矩形の中で離すとクリックが成立して行が選ばれる)
  - **RN・SwiftUI・UIKit・Android では撃たない**(RN は横4pt の抜きが `pressRetentionOffset` 内でクリックになり、
    Android は 2pt ドラッグがクリックとして発火する)。**不明なら撃たない**
  - 殺しスイッチ `FT_EMPTY_DRAG=off`(保守者向け)
  - **探索がゆっくりのドラッグ(見切れ・先頭・画面へ入れる寄せ)で終わったときも撃たない**(止まってから離す形で慣性が無い。DR-347。xcuitest モードの Compose の見切れ・上端の寄せの後だけは撃つ)
  - **Flutter の in-app の送り(inapp-boost モード)だけで見つけたときは撃たない**(`StepExecutor.swipeLeavesNoInertia`)。
    in-app ブリッジは Flutter をセマンティクスの scroll で送り、Flutter はそれを速度 0 のドラッグとして処理する = 吸う慣性が無い。
    撃つと空打ち(本物の合成ドラッグ)自身が慣性を作り、流れている間 Flutter は一覧の中の操作を全部塞ぐ(Scrollable の
    IgnorePointer)ので、2pt のしきい値で「止まった」と読んだ直後のタップが activate も合成タッチも効かずに ✅ になった
    (2026-10-27 E2EY-Flutter の折りたたみヘッダ: 撃つと 16 本中 6 本赤・探索の後に 0.5 秒待つだけで 12/12)。
    最後の送りが XCUITest へ落ちた送り・ヒントの跳躍(速いドラッグ)なら撃つ
  - **Compose の in-app の送り(inapp-boost モード)で見つけたときも撃たない**(アクセシビリティの scroll で指を使わない = 吸う慣性が無い。
    `StepExecutor.searchSendLeavesNoInertia`)。ただし送りが一覧の枠ごと動かした回(シートを途中まで引っ張った)は撃ってシートを確定させる
    (E2EY-CMP のシート S0020。DR-349。確かめた環境: 2026-12-20・Simulator iPhone 18 Pro / iOS 27.3・CMP の 26 シナリオ × 新旧3周)
  - **WebView の中の部品には撃たない**(どのフレームワークの殻でも)。指は WebKit が受け、横の短いドラッグはリンクのクリックになる。
    Web の中かは `web` の印でなく `WebContent.contains` で決める(xcuitest モードの木には印が付かない。2026-12-30 E2EZ の xcuitest で
    リンクが先に押され、直しの後は該当の 8 本が緑。払いの直後のタップは Simulator の E2EZ-CMP で 64/64 届いた)
  - **整定(探索の後・署名)は Flutter では完全に止まるまで待つ**(`StepExecutor.restsWithinThreshold`)。Compose の尾の這い
    (1 周 2pt 以内)は中心を撃てば届くので止まったとみなすが、Flutter は這っている間も操作を塞ぐ(XCUITest へ落ちた送りの後の空打ちで
    568.2 → 564.2pt と這う最中に撃って同じ赤になった)
  - **吸われる原因は「慣性が残っている間にタッチが届くこと」**(2026-10-11 実測: 空打ちを止めた E2E-CMP の `ios-xcuitest` で、
    `scrollTo` → `tap` は 3 回とも吸われ、間に `waitForSettle` を挟むと 3 回とも届いた。待ちは 2.3〜2.6 秒 = 探索が見つけた後に残る慣性)。
    木を見る整定では CMP の木が慣性の間に凍るので止まったと誤り、「待っても解けない」ように見えていた。既定は空打ち(約 0.3 秒)のまま
    —— `waitForSettle` は利用者が自分で払った直後のタップ向け

### FD-2.3 スクロール

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。この節の 2026-11-03 の行は Simulator iPhone 18 Pro / iOS 27.2・Emulator Pixel 10 Pro / Android 17・iOS ブリッジ v246・Android ブリッジ VERSION_CODE 123 で確かめた

| フレームワーク | 素の制約 | ツールの手段(iOS in-app) | 区分 |
|---|---|---|---|
| SwiftUI / UIKit / RN | 合成タッチのドラッグをジェスチャ認識器が受理しない | `contentOffset` を直接動かす。端送りは1回で端へ寄せる | C |
| Compose / Flutter | `UIScrollView` を持たず、合成ドラッグも受理されない | UIAccessibility の scroll(VoiceOver と同じ経路)で送る。**1回 = 1ページで刻み幅は選べない** | C |
| Flutter(縮むヘッダの下の一覧・横向き) | 途中の位置でも AX の scroll を受け付けず、「もう端」と区別できない(Compose は端でも受理する) | `scrollToBottom(scrollFrame:)` の「もう端」は、確定の前に XCUITest の本物の指へ切り替えて確かめる(本当に端なら最大2本。動いたら残りも指で送る)。先頭側は引っ張って更新が走るので確かめない。探索(`scroll:`・`scrollTo`)も、断られて打ち切る前に末尾側だけ1回、指の払いで確かめる(足跡 `refused-send-by-finger`) | C |
| 自前描画の WebView | interop がタッチと入力を横取りする | 中の `WKScrollView` の `contentOffset` を動かす | C |
| 全部(ゆっくりのドラッグ = 探索の寄せ・切れの回復・逆走査 等。両 OS・両モード) | 慣性を残さずに終える形の短さの限界が割れる(PT-22): 速い区間 0.1 秒で Compose は従来と同じだけ動き、RN・SwiftUI は移動量が 0.66 まで落ちる回があった。Android は遅い尾がタッチのしきい値(22px)より短いと、一覧の端に当たる寄せで View/XML が端の手前で止まった | 「スワイプを高速化する」(`fastSwipe`・既定 ON)の間、形をフレームワークと OS で選ぶ(`RestingDrag.Shape.fast(for:android:)`: 速い区間 Compose 0.2 秒・他 0.3 秒、遅い尾 iOS 10pt を 60pt/s・Android 40px を 120px/s。UIKit・不明は従来の形。DR-348。確かめた環境: 2026-12-20・Simulator iPhone 18 Pro / iOS 27.3(in-app とランナーの両方の送り)・Emulator の 4 台・E2E の各 SUT) | C |

**揃えている点(A)**:
- **`scrollFrame` を付けたスクロール**: Compose / Flutter でも、指定した要素がスクロール容器(枠が一致する)なら
  in-app で送る。容器でない要素(固定ヘッダ等)を指定したら XCUITest に回して、指定どおり「何も動かない」
  にする。UIKit 系も、指定領域の下にスクロールビューが無ければ何もしない(画面のどこかの最大の
  スクロールビューへは落とさない)。witness = `05_スクロール` S0091 scene 4 と、固定ヘッダの scene
- **`scrollFrame` を付けないスクロール**: 「画面中央を払う」に揃える。XCUITest・Android は実際に画面中央を
  払う。in-app も**画面中央の下にあるスクロール容器だけ**を動かす(画面下のカルーセルは動かさない)。witness = S0091 scene 5。**画面の根の全体を覆う要素には受理させない**
  (`ScrollPointReach.mayAccept`。Flutter の意味木の根の入れ物 `SemanticsObjectContainer` が、画面中央に縦リストしか無いのに
  横の scroll を受理してカルーセルを動かしていた。受理する容器が無ければ 501 → XCUITest が画面中央を払う = 何も動かない)。
  「不可」のラッチは path の有無と press で分ける(共有すると、path 付きの 501 の後の path 無しの払いが
  XCUITest で撃たれ、scene 5 が in-app を確かめなくなる)
- **横方向の向き**: UIAccessibility の scroll の向きは「縦 = スクロールバーの向き(指と逆)・横 = 指の向き」。
  横も反転させると、Compose / Flutter の横カルーセルが逆へ送られる
- **端の判定**: 「受理した容器が断った = その向きの端」と読む(Flutter は端で断る。Compose は端でも受理を返すので
  木の変化で端を知る)。witness = S0091 scene 2・3
- **端へ飛んだ後に続きを描き足すリスト(RN の FlatList)**: in-app は端まで一度に飛ぶので、描き足し(実測 0.4〜0.7 秒)の
  前に「余地が無い」になる。しかも飛ぶたびにセルが同じ座標に並ぶので、木の署名では動いたと読めない。
  → 端の確定は最後に動いてから 1.0 秒後・ブリッジは `contentOffset` を動かしたら `atEdge: false`。
  witness = RN の S0091 scene 2(開いた直後の `scrollToRightEdge`。直す前は #tag_13 で止まった)。
  **Compose / Flutter の AX の scroll は「受理 = 動いた」と言わない**(Compose は端でも受理するので、言うと
  端を確定できず maxSwipes まで送る)

- **Android の枠を指定した払いのタッチの遊び**(2026-11-03): Android は指がタッチの遊び(`ViewConfiguration` の 8dp)を越えるまで
  中身が動かず、払いの刻みからその分が欠ける(Pixel 10 Pro・480dpi の実測: ゆっくり 200/100/60px 引いて 176/75/36px。Compose・View・Flutter で同じ。
  RN は未測定)。低い一覧(横向きの高さ 104px)では刻みの半分が消えていた → 終点を 8dp × 密度だけ先へ延ばす
  (`ScrollGeometry.compensatingTouchSlop`。始点は動かさない)。速い払いでは慣性が少し乗り、狙いの刻みを 6% ほど超える(536px の一覧で 322 → 340px)
**揃っていない点(B)**:
- 1回の送りで進む距離はブリッジ・フレームワークで違う(Compose / Flutter の in-app ブリッジは1ページ、XCUITest ブリッジは慣性つき
  約1.1画面、Android はフリング)。**1回で届く距離を前提にシナリオを書かない**(`scrollTo` / `withScroll*` の探索で届かせる)
- Compose の in-app は、**容器そのもの**(scroll 印の要素)は scroll を断り、受理するのは内側の要素(ツールは容器を
  根に内側を走査する。C)
- **前面のダイアログ・アクションシートを出したままの素の送り(`scrollDown()` / `scrollToBottom()` 等)は、撃つ(断らない)。送った後に消えていたら注記
  `modal-gone-after-scroll`**(DR-311)。閉じるのは Compose(ダイアログの外の触れ)・SwiftUI のアクションシート(xcuitest で
  実測)で、RN・Flutter のダイアログは閉じない。**注記を言えるのは材料のある構成だけ**: inapp-boost = ブリッジの `modalScope` / Android =
  前面の浮いた窓 / xcuitest = 木の alert・`sheet`。**xcuitest の Compose のダイアログは木に型が無く言えない**(材料なし。C)

### FD-2.4 文字入力・Enter・消去(iOS in-app の受け口の違い。すべて C)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。この節の 2026-11-07 の行(Android の `pressEnter` の断り・押せるだけの要素への `type`)は Android ブリッジ VERSION_CODE 126 で確かめた(Emulator の版は未記録)

| フレームワーク | `type` | `pressEnter` | `clearInput` |
|---|---|---|---|
| Compose | 別ウィンドウにある本物の受け口(`IntermediateTextInputUIView`)を探して `insertText`。同じ大きさの欄が横に並ぶとき(1桁ずつの欄)は先頭の1文字を入れて整定を待ち、受け口が隣の欄へ移った間だけ1文字ずつ入れる | `insertText("\n")` が IME アクションになる(完全一致の `"\n"` だけ。keyboardType を読めないので Return の無いキーボードの断りは無い = 数字だけの欄に改行が入る) | 全範囲を空に置換 → 残れば deleteBackward |
| UIKit / SwiftUI / RN | `insertText` | `textFieldShouldReturn:` + EditingDidEndOnExit を再現(SwiftUI の `onSubmit` もこの経路)。**Return の無いキーボード(数字・電話・小数のパッド)の欄には撃たず 422 で断る**(keyboardType を読める UITextField / UITextView だけ) | 置換後に EditingChanged と通知を補う |
| Flutter | `insertText` | Flutter engine の私有 API(`flutterTextInputView:performAction:withClient:`)へ配送。欠けていれば 409 | **in-app では非対応** → XCUITest へ |

- **Flutter(iOS in-app)の焦点**(2026-11-03): in-app の木に焦点の印が出ないので、キーボードの下の欄への `type` / `clearInput` の免除(焦点のある欄)が効かず、横向きの `tap(欄)` → `type(欄)` が「キーボードの下で閉じられない」で断られていた(7/7)。直前のステップの `tap` がその欄を叩いていて、木のどこにも別の場所の焦点の申告が無ければ、焦点のある欄として閉じずに打つ(`InputFocusRescue.tapFocusedIt`。区分 A。直した後は 8/8 で打てた)

- **Compose(iOS in-app)も焦点を木に出さない**(実測 2026-12-28 E2EY-CMP の A18)。1文字ごとに焦点が次の欄へ移る画面で、欄を指定しない 2回目の `type` が
  「どこにも焦点が無い」と読んで叩いた欄へ戻っていた。Compose・Flutter の in-app は、1度打った後でキーボードが出ていれば欄を名指さずに打つ
  (`InputFocusRescue.FocusPlace.unreported`)。焦点を申告する構成(SwiftUI・UIKit・XCUITest・Android)は、進んだ先の欄を見て従う

- **Compose(iOS)の複数行は、別の欄を挟んで焦点を取り戻すとカーソルが先頭へ戻り、叩く位置を変えても動かない**(実測 2026-11-01 E2E-CMP・
  XCUITest: `type(欄,"L3"); type(別の欄,"p"); type(欄,"x")` が `xL3`・右端を2回叩いても `yL3`。読み返しは文字の集合しか見ず通っていた。
  clearInput は先頭への delete が空振りして4周で不発)。**XCUITest ランナーは、叩いて焦点を取り戻した値のある複数行の欄(型 `textView`)で、
  焦点が立ってから Cmd+↓ を続けて2回送ってカーソルを末尾へ送る**(`TypeReadback.needsCursorAtEndAfterRefocus`・v240。1行の欄は送らない = Web の number・候補の出る欄では下向きのキーが値や候補を動かす。代わりに、欄を叩いた回の文字が値の途中へ入っていれば 422 = `landedInsideLine`、途中の一続きと入れ替わっていれば 422 = `replacedInsideLine`(RN の普通の欄で観測)。2回送るのと、打った文字が末尾より前に入っていれば 422 で失敗にするのは v396 = 仮想のキーボードをつないだ直後の1回目はアプリへ届かないことがある)。iPad の clearInput だけは先に送らず、消え残ったときに送る(`CursorKeyPolicy`・v394。送ると以後の数字の欄が吹き出しになる = OI-982)。
  in-app の type / clear はこの形に手を入れていない(UIKit の受け口で別経路)
- **Flutter(iOS in-app)の値入りの欄は、木で `other`・木の枠が欄の箱より小さくずれ、受け口は動かない 1x1**。`tap(A); tap(B); type("x")` の救済(ref 付き
  /type)が「焦点は別の欄」と断られていた。**直前の ref の tap が受け口を動かし、いま叩き直す要素がその tap の対象の中にあるときだけ着地と読む**
  (`FocusLanding.priorTapLanded`・v240)
- **入力欄でない対象(ボタン等)への `type` / `clearInput` は、フレームワークを問わず撃つ前に失敗させる**(ドライバは打つ・
  消す前に対象をタップするので、撃つと押してしまう。`StepExecutor.nonTextInputPreflightRefusal`。入力欄をちょうど1つ包む容器と、
  役割の確定しない `clickable` は撃つ)。編集できる要素は全経路で入力型を名乗る(iOS in-app = テキスト入力の trait、XCUITest =
  elementType、Android = Compose / Flutter とも EditText)ので、ボタン等の型は自前描画でも入力欄ではない。**A**(MCP の ft_type と揃う)。
  **例外は Android の ref 付き `type` が押せるだけの要素(OTP の箱など)に当たるとき**: 撃つ前に断らず、焦点が移る猶予の後に焦点の入力接続へ打ち、注記で残す(Android v126。AndroidDriver が注記を運ぶ)
  in-app の 409 からの XCUITest への撃ち直しを止めるのは、自前描画でないと確定しているとき(UIKit / SwiftUI / RN / Android View)
  だけのまま(`TypeReadback.isPositivelyNonTextInput`)
- **`\n` を含む `type` は、フレームワークを問わず XCUITest へ回す**(改行の意味を iOS の Return キーに揃えるため。
  in-app の `insertText("\n")` はフレームワークによって改行になったり、アクションになったり、握り潰されたりする)。
  **A**(結果を揃える)。tap の直後なら、先に焦点が立つのを待つ
- **Android の Enter**: View/XML の EditText には、ソフトキーボードが出ていると `keyevent 66` が届かない(IME が
  消費する)。Compose は届く → 既定を a11y の `ACTION_IME_ENTER` にして揃えている(A)。
  **複数行の欄だけは keyevent 66(改行)へ回す** —— `ACTION_IME_ENTER` は複数行の RN / Compose で改行にもアクションにもならないのに
  成功を返していた(実機 Pixel 3a。Flutter は改行になっていた)。iOS の Return と揃える(A)。複数行かは a11y の `isMultiLine`、
  それを申告しない Compose は IME の今の欄(`dumpsys input_method` の `mInputEditorInfo`)で、ソフトキーボードの Enter と同じ規則
  (inputType が MULTI_LINE で、imeOptions が IME_FLAG_NO_ENTER_ACTION かアクション無し)で見る —— 複数行でも「次へ」等のアクションを
  持つ欄はアクション(E2EX-CMP の「姓」= 0x28001・次へ)。
  **Compose を一律に keyevent へ回さない**(keyevent 66 は単一行の ImeAction.Next を起こさない = E2EX-CMP 入力の種類 S0020)
- **Android の `pressEnter`**: 焦点の欄が無い・入力接続が閉じた欄(Flutter の2回目の Enter が届かずに ok になっていた)へは、撃たずに 409 `no-input-focus` で断る(v126。DSL の失敗文が理由を言う)。木に焦点の欄が無くても、前面のアプリの欄の入力接続が生きていれば(横向きの Flutter のダイアログがキーボードに押し潰された欄を木から落とす)、断らずにキーイベントの Enter へ回す(v159)。ただし Enter が改行になる欄(EditorInfo の複数行・アクション無し)は回さず 409 `multi-line-not-in-tree` で止める(View の欄は改行が入らず焦点が別の部品へ移った。v161)。**A**
- **Android の読み取り専用の欄への `type`**: `ACTION_SET_TEXT` は inputType を見ずに書くので、View の読み取り専用のドロップダウン
  (Material の `ExposedDropdownMenu` = inputType none・a11y では `android.widget.Spinner` を名乗る)へも書けて ✅ になる(人は打てない)。
  **注記で残す**(Android v134・合否は変えない): inputType が none・EditText を名乗らない・IME が入力接続を持たない、の3つが揃うときだけ。
  Compose は inputType を申告しないが接続はあり、Flutter は EditText を名乗るが書いた直後は接続が無いと読める(どちらも人は打てる)
  入力接続は `dumpsys input_method` の欄で読み、**欄の名前が OS で違う**(実測: Android 17 の Emulator は `mServedInputConnection=` / Android 12 の Pixel 3a は
  `mServedInputConnectionWrapper=`。13〜16 は未確認。v134 は前者だけ探して Android 12 の Pixel 3a で「不明」= 注記が黙って出なかった → v135 で両方を読む)
- **Android の Flutter の `ACTION_SET_TEXT`**: アプリ側に受け手が無くても、エンジンは true を返して木の値だけを書いた文字列へ差し替える
  (エンジンの AccessibilityBridge の performSetText)。焦点も、外れた後の欄を焦点と答え続ける(`inputFocusedSemanticsNode` を消さない)。受け手が無いのは、
  焦点を失った欄と、焦点が戻っても欄を作り直さない部品(pinput 7.0.0 が自動送信した後)。受け手の有無は欄の `ACTION_SET_TEXT` の申告に出る
  → 申告が無い間は書かない。空の欄で入力接続が生きていればキー入力で1回打ち、注記で言う(`UnofferedSetText.java`。他のフレームワークも、書ける欄は申告する = 端末では未測定。無効・読み取り専用の欄は申告しない)。**A**
- **Android の入力**: Flutter は `findFocus` が半分の確率で入れ物(FlutterView)を返す → 木から編集可能な欄を探し直す(A)。
  Compose は焦点の無い欄への `ACTION_SET_TEXT` が true を返して反映しない → 焦点が立つまで撃たない(A)

### FD-2.5 ジェスチャ(iOS in-app)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。以前の確認(2026-09-24 最後に確かめた日の時点を git から復元): iOS ブリッジ v127・Android ブリッジ VERSION_CODE 73・Compose Multiplatform 1.11.0・Kotlin 2.4.10・React Native 0.86.2。macOS・Xcode・ランタイム・デバイスは未記録。この節の 2026-11-07 の行(RN の `hideKeyboard` の resign・Android の寄せのドラッグ)は iOS ブリッジ v276・Android ブリッジ VERSION_CODE 127 で確かめた(Simulator / Emulator の版は未記録)

| 操作 | Compose / Flutter | SwiftUI / UIKit / RN | 区分 |
|---|---|---|---|
| doubleTap(RN は実機 iPhone SE3・xcuitest で `Pressable` のボタンに1回ぶんしか届かない回が多い = OI-922) | in-app で撃つ(**Compose は XCTest の合成タッチをダブルタップとして一度も数えない** —— 2回の独立したタッチで間隔を 0.1〜0.25 秒にしても同じ。2026-09-24 実測。ios-xcuitest の設定では Compose のダブルタップは成立しない) | XCUITest へ回す(ランナーは非公開 API で2回の独立したタッチを送る。XCTest の `doubleTap()` = 1回のタッチに tapCount=2 は RN が単タップと読む) | C |
| pinch | host の `FTCore.PinchGesture` が組んだ指の経路を in-app が再生 | XCUITest へ(同じ経路を非公開 API で再生。API が無い Xcode だけ要素ピンチへ縮退) | A |
| pinch の指の置き方 | **iOS**: 領域の長辺に沿って横に2本並べ、両端の 0.8 内側・両端で 20% 保持。**Android**: 領域の短辺の 90% から幅を決め中心に置く(最小 16px)。だから**対象未指定のピンチで領域を絞るのは iOS だけ**(Android は狭い領域だと最小スケール幅 27mm に届かない)。決めるのは `FTCore.PinchGesture`(指の座標)・対象領域は `FTCore.PinchRegion` | B |
| 長押し | — | SwiftUI は in-app で発火しない → XCUITest へ | C |
| ジェスチャ目的の `swipe` | XCUITest へ(AX の scroll に流すと、パッドの上でもスクロール可能な親が受理して空振りする) | XCUITest へ | C |
| 座標ドラッグ(`swipeBy` / `swipeElementToElement` / `swipePointToPoint`・探索の寄せ・空打ち) | **Compose・Flutter は in-app の `/drag`**(実時間 60Hz で move を処理させ、終点の後に1刻み待って同じ点で離す = 位置も離す瞬間の速度も届く)。XCUITest の合成では Compose の行が払った距離どおりに動かないことがあった(E2EY-CMP の行払いが負荷下で 24 回中 11 回 Actions で止まった → in-app で 24/24。撃った要求は赤緑で同一。仕組みは推測 = 最後の移動が離す操作と同着になり Compose の drag() が捨てる)。終点で止めてから離す案は速度で決まる部品(Flutter のパッド・Compose の `SwipeToDismissBox`)を壊したので不採用。**xcuitest モードで直接合成(XCPointerEventPath)に替え、離す操作だけを最後の移動の 1/60 秒後ろへ置く案も不採用** —— 同じ 8 台で交互に測ると行払いは悪化した(赤 9/24 対 従来 3/24。パッド・`SwipeToDismissBox` は両方 24/24。直接合成は 50ms より細かく刻めない = in-app の 60Hz と同じ効果は出せない。2026-10-26)。SwiftUI・UIKit・RN は 501 → XCUITest | Android は注入器が終点の MOVE を UP の前に撃つ。Emulator の gRPC ドラッグは、等速だとタッチの遊びを長押しのしきい値の半分より後に越える遅く短いドラッグの最初の区間を 150ms で進める(`EmulatorGrpcSession.leadInPlan`・総距離・総時間・終点は変えない。寄せが長押し=選択モードに化けた) | B |
| `gesture`(多点・時刻つき経路) | XCUITest へ(in-app にこの経路自体が無い) | XCUITest へ | A(フレームワークを問わず同じ結果。座標ピンチと同じ非公開 API でフォールバック無し = 使えない Xcode では 422) |
| `hideKeyboard`(iOS) | 背景タップで閉じるのは Compose(E2E-CMP で実測)。ただし Compose の複数行の欄(E2EY-CMP の `#field_title`)は背景タップでは閉じず、Enter は改行を入れるだけで閉じない。**Compose の iOS の欄は1行でも複数行でも型が `textView` で出るので、型では見分けられない**(E2E-CMP の `#field_single` も `textView`。DR-185 を取り消した理由)。SwiftUI(E2E-iOS)と Flutter は背景タップでは閉じず、続けて送る Enter で閉じる(1行の欄。複数行の欄は Enter が改行を入れて閉じない = E2E-Flutter の `#field_multiline`)。Flutter の受け口のリターンキー(`returnKeyType`)は動作をそのまま写す(E2E-Flutter で実測: 検索の `#field_single` = Search・動作の無い1行の `#field_password` = Done(Flutter の既定)・`#field_multiline` = Default)。Compose の受け口(ComposeTextInputView)も答えるが、動作の無い1行の `#field_password` と `#field_multiline` が同じ Default(E2E-CMP で実測)。React Native は自前 SUT では背景タップでも Enter でも閉じなかったが、焦点の欄(`RCTUITextField` / `RCTUITextView`)の resign では閉じる(E2EY-RN で 4/4)。Flutter の受け口(`FlutterTextInputView`)も resign で閉じ、検索の動作は走らない(E2E-Flutter の `#field_single` で `ime=0` のまま・`#field_multiline` も閉じる。4/4)。sut-ec-mobile の Compose の住所フォームは背景タップで閉じず Enter で閉じる(iOS Simulator で実測) | React Native と Flutter は先に in-app ブリッジの resign(ブリッジ版 276・Flutter は 360。**inapp-boost モードだけ** —— XCUITest ランナーの `/hidekeyboard` は常に 501 なので xcuitest モードでは resign の段が無い)、次に背景タップと Enter の順で試す(どれも閉じなければ失敗)。inapp-boost モードの Flutter は resign でも閉じず焦点の欄のリターンキーが Default なら Enter を送らずに失敗する(ブリッジ版 336。Compose は見分けられないので Enter を送る = OI-245) | B |
| `hideKeyboard`(iOS・WebView の欄) | WKWebView の欄はキーボードの上に OS の入力補助バー(識別子 `Toolbar` の Previous / Next / Done)を出し、バーは XCUITest の `keyboardFrame` に含まれない(in-app ブリッジはブリッジ版 341 から含めて申告し、ホストは XCUITest の木のバーを `KeyboardOcclusion` の実効矩形に足す = どちらの木でも、バーの下に描かれた Web の要素を「キーボードに潜った」と読み、容器を送ってから押す)。ページが押せる部品で埋まっていると背景タップの空きが無い(E2E-iOS の WebView で実測) iPad はバーの Done が出ず、外側のタップでも Enter でも欄が焦点を失わない(E2EZ-iOS の iPad Pro・iPad Air で実測) | inapp-boost モードは先に in-app ブリッジが Web の欄を resign して閉じる(ブリッジ版 418。Enter を送らない)。xcuitest モードと MCP は、空きが無い・叩いても閉じないときに Enter の前にバーの Done を押す(アプリ独自のバーは押さない。iPad では閉じられない = DR-187) | B |
| 戻る | Compose / Flutter には BackButton が無い → エッジスワイプ | 戻るボタンがあれば押す | C |
| 戻る(戻るボタンの無い最初の画面) | Compose は左端の自前の認識器が無効なら撃たない(`back-no-gesture`)・**Flutter は申告できない**(戻る身振りを UIKit の外で裁く)ので撃つ | SwiftUI・RN(native-stack)はスタックの深さが 1 なら撃たない(`back-no-gesture`)。xcuitest モードは in-app の申告が無いので撃つ(DR-294) | B |
| 戻る(前面のメニュー・シートを閉じただけ) | Compose・Flutter は UIKit のナビゲーションの積みを持たない(または申告できない)ので注記しない(CMP は1回の back でメニューを閉じて画面も戻る) | inapp-boost モードで前にモーダルの申告があり後に消え、段数 2 以上の積みの段数が前後で同じなら `back-closed-layer`(`BackEffect.closedModalOnly`)。SwiftUI のメニューは閉じるアニメの間(約 1.2 秒)申告が残ったまま要素 0 個で、back の直後の1回の読みでは黙る(待たない)。アクションシートは付く。xcuitest モードは申告が無いので付かない | B |

**`setPickerValue`(ピッカーのホイールを値で合わせる)は OS で経路が割れる**(B。結果は同じ・往復数が違う): **iOS**(UIDatePicker・UIPickerView の pickerWheel)は XCUITest ランナーの `adjust(toPickerWheelValue:)` を1回。
行の文字と value の文字が違う(日本語の Simulator は value `14時`・行の文字は `14`)ので、現在値から作った候補を順に渡す。inapp-boost モードでも ref でなく frame で XCUITest ブリッジへ回る。
**Android**(NumberPicker = 型 `pickerWheel`)は a11y の scroll を1段ずつ送って中の EditText を読み直す(`ACTION_SET_TEXT` は true を返すが値は変わらない)。時と分の EditText は同じ id なので親の NumberPicker から読み、
循環するので「一致・値が動かない・一周」で止める(`FTCore.PickerValueLoop`)

**`setSliderValue`(スライダーを値で合わせる)はフレームワークで経路が割れる**(B。結果は同じ・経路が違う): 値は木の value の数で比べる
(iOS の UIKit・SwiftUI・RN = 割合の `75%`・iOS の Compose = `75.0`・Android = 範囲の単位 `75`・Flutter の Android = ラベル `75%` で、id は外側の入れ物 = 中のスライダーへ寄せる)。
実測(E2E の5 SUT・2026-11-13): **Android** の View・CMP は `ACTION_SET_PROGRESS` で直接置く・Flutter は `ACTION_SCROLL_FORWARD/BACKWARD` で1段ずつ・RN の SUT(`accessibilityRole="adjustable"` の自前の View)は
フォーカスと選択の操作しか持たず帯の上のタップで合わせる。**iOS** の Compose は in-app の `accessibilityIncrement/Decrement`・SwiftUI は in-app の1段目で値が動かず XCUITest の
`adjust(toNormalizedSliderPosition:)`・Flutter は in-app の1段ずつ(in-app の木で入れ物と中のスライダーが親子で並ばない = 枠で寄せる)・RN の SUT は in-app でも動かず XCUITest の木で `other`
(adjust は slider 型だけ)なので帯の上のタップ。**xcuitest モード**では CMP・RN も帯の上のタップで合い、**Flutter は XCUITest の木に値が出ないので合わせられない**(タップせずに断る)

---

### FD-2.6 チェック状態(`checkIsON` / `checkIsOFF` / `checked=`)

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認。以前の確認(2026-09-19 最後に確かめた日の時点を git から復元): iOS ブリッジ v119・Android ブリッジ VERSION_CODE 68・Compose Multiplatform 1.11.0・Kotlin 2.4.10・React Native 0.86.2。macOS・Xcode・ランタイム・デバイスは未記録

iOS は実装ごとに状態の出し方が違う(2026-09-18 実測・両モード同値)。**A. 揃えている** ——
`FTCore.CheckStateReading` が全部を読み、オン / オフ / indeterminate / 不明に畳む。

| 実装(iOS) | オン | オフ |
|---|---|---|
| Flutter の Checkbox/Switch・SwiftUI の Toggle・RN の role=switch | value `"1"`(型 switch) | value `"0"` |
| RN の role=checkbox / radio | value `"checkbox, checked"` 等 | `"checkbox, unchecked"` 等 |
| Compose の Checkbox/Radio・Flutter の Radio | selected trait | 何も出さない(→ 1.4 の B) |
| Compose の Switch | selected trait | 何も出さない(型 switch なのでオフと読める) |
| WebKit(XCUITest)/ DOM 経路 | value `"1"` | value `"0"`(indeterminate は `"2"`。ARIA / RN の語は `mixed`) |

Android はどのフレームワークも `isChecked`(checkable なら value `"1"`/`"0"`)で出す。
**B. 揃っていない**ものは 1.4 の表(状態を出さない自作の部品・オンだけ報告・indeterminate)。

**画像での判定(CheckStateClassifier。Shirates Vision の移植)** —— a11y が状態を出さない部品を救う経路。
プロジェクトの `vision/classifiers/CheckStateClassifier/[ON]`・`[OFF]` に見本画像があれば、要素の枠で
切ったスクリーンショットを Create ML の画像分類器に掛け、1位のラベルで判定する(フレームワークを問わない)。

| 設定 `preferCheckStateClassifier` | 分類器を使う要素 |
|---|---|
| `true`(**既定**) | 見本があれば全部(a11y が状態を報告していても分類器が勝つ) |
| `false` | a11y が状態を報告しない要素だけ(自作の部品・オンを見る前の Compose の Checkbox 等) |

1コマンドだけ変えるのは `checkIsON(prefer: .classifier / .accessibility)`(`checkIsOFF` も同じ)。**全 SUT の
`21_チェック状態の判定元.swift` が同じ要素を両方の優先で読む**。`.accessibility` を指定しても分類器が判定した組み合わせ
(2026-09-19 実測・結果 JSON の注記 `check-state-classified` で確認)= a11y が状態を報告しない所:
Compose iOS の Checkbox / Radio の**オフ**、Flutter iOS の Radio の**オフ**、E2E-iOS の自作ボタン(常に)。
Android の4 SUT と RN iOS は、どの部品もオン/オフとも a11y が判定した。

見本は**推論と同じ a11y の枠で切る**(witness は E2E-iOS の scenario 08 = `#cb_agree` / `#radio_*` / `#sw_notify`)。
画像で判定したステップには注記 `check-state-classified`。
**`[INDETERMINATE]` のラベル(fleetest 独自)** に見本を置くと indeterminate も判定でき、`checkIsON` / `checkIsOFF` の
両方が「indeterminate」と言って落ちる(Shirates はこのラベルをどちらにも当てないので結果は同じで、理由を言えるだけ違う)。
同じ学習・推論(`FTCore.VisionClassifier`)を `imageIs`(DefaultClassifier。`vision/classifiers/DefaultClassifier/` の見本で
要素の画像のラベルを検証)も使う。どちらも要素の枠で切ったスクリーンショットを見るので、**フレームワークの違いに
左右されない**(差が出るのは a11y の枠の取り方だけ = 見本も同じ枠で切る)。
`findImage` / `findImages`(同じ見本をテンプレートに使う)も候補は a11y 要素の枠なので、**アイコンが a11y に1要素として
載らない実装では探せない**(フレームワークごとの実測はまだ無い。確かめたのは E2E-iOS の SwiftUI だけ)。

**それでも救えない形**(a11y・分類器のどちらにも根拠が無い):

| 形 | 理由 | 扱い |
|---|---|---|
| 要素が木に出ない(a11y から隠した部品・XCUITest 経路の WebKit のラジオ) | 分類器は「掴んだ要素の枠」を切るので、掴めなければ使えない | ラベルの文字を指す / in-app(DOM 経路)で読む |
| indeterminate の見本を置いていない画面の indeterminate | 分類器は見本のラベル(`[ON]`/`[OFF]`)のどちらかを必ず答える。a11y も Flutter・Compose(iOS)・Android は区別しない | `[INDETERMINATE]` に見本を置く。**置かないまま既定(分類器を優先)だと、a11y が indeterminate を正しく出す WebKit・RN でも分類器がオン/オフに振る** |
| 見本に無い見た目(ダークモード・テーマ・サイズ・無効・押下中・フォーカスリング・枠に入るラベルの文字や言語・切替アニメーション中) | 分類器は必ず見本のラベルのどれかを答える = 見本外の見た目は誤りうる | 回す条件ごとの見本を置く(Shirates の見本も bright / dark を持つ) |
| 状態を持たない要素(ただのボタン)を指した checkIsON/OFF | 既定(分類器を優先)では、画像からどちらかの判定が付いてしまう(以前は「報告なし」で落ちるか素通り) | 状態を持つ部品だけを指す |
| 見切れた要素(枠が画面外にはみ出す) | 切り出せないので a11y の判定に戻る(a11y も不明なら不明) | 画面内へ送ってから検証する |

### FD-2.7 端末の外観・文字サイズ(`setAppearance` / `setTextSize`)

確認環境: 2026-11-22 の E2E(この Mac・5 SUT・両 OS・iOS は inapp-boost モード)で「表示条件を切り替えられること」の2本が全部通った環境: macOS 27.2.1・Xcode 27.2・Simulator iPhone 18 Pro / iOS 27.2・iOS 実機 SE3 / iOS 26.6.2(E2E-iOS だけ)・Emulator Pixel 10 Pro / Android 17(API 37)・iOS ブリッジ v301・Android ブリッジ VERSION_CODE 144。xcuitest モードは未確認(SUT の画面は `E2EAppCMP/docs/ui-contract.md` の表示条件画面。シナリオは各 E2E プロジェクトの「表示条件を切り替える」)。

| フレームワーク | 違い | 区分 | ツールの動き |
|---|---|---|---|
| Flutter(Android) | `uiMode` も `fontScale` も `configChanges` に持つので、外観・文字サイズのどちらを変えても Activity を作り直さない | B | 何もしない(待ちは他の操作と同じ整定だけ) |
| React Native・Compose Multiplatform(Android) | 外観は作り直さない・**文字サイズだけ Activity が作り直される**(CMP はナビ状態を `rememberSaveable` で引き継ぐ。**RN の SUT はホームへ戻る** = 画面の状態を持たないアプリは文字サイズの変更で最初の画面に戻る) | B | 何もしない。メモリだけの状態は文字サイズの変更で失われる |
| View/XML(E2EAppAndroid) | 外観も文字サイズも Activity が作り直される(ナビ状態は引き継ぐ) | B | 何もしない |
| Compose Multiplatform(iOS) | アプリが配色を外観に追従させていないと、ダークにしたとき背景だけ黒になり、テーマの既定色の文字(黒)が読めなくなる(E2E の SUT は2つの表示を白地・黒の文字に固定している) | B | テキストの可視性検証が「木にはあるが描かれていない」と赤にする(正しい赤) |
| 全部(iOS) | `#txt_text_size` の値の形が割れる: ネイティブ・CMP は `UIContentSizeCategory` の rawValue・Flutter・RN は倍率 | B | シナリオは生の値を決め打ちせず、開始時の値から変わったことで比べる |
| iOS の inapp-boost モードとそれ以外 | in-app ブリッジは `/status` で、アプリが受け取っている外観・文字サイズを申告する(`screenAppearance` / `contentSizeCategory`)。xcuitest モードのランナー・Android は申告しない(Android は設定値の読み返しだけ) | C | inapp-boost の iOS は launchApp / restartApp / setAppearance / setTextSize の後に申告が期待と一致するまで最大 5 秒待ち、届かなければ `display-not-applied` で失敗(Simulator は次のシナリオの前に SpringBoard を起こし直す)。それ以外は端末の設定値だけを確かめる |

## FD-3 待ちと鮮度

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

| フレームワーク | 違い | 区分 | ツールの動き |
|---|---|---|---|
| Compose・Flutter(Android) | 新しく出た要素を a11y のキャッシュへ 800ms 以上出さない。まばらに読むと出現の検出が1周期遅れる(50ms 刻みで読み続けると遅れは出ない) | A | 待つ間の**2回目以降の読みだけ**キャッシュを迂回する(`repollBypassesCache`)。1秒遅延の出現待ちが CMP で 2.9 → 1.1 秒。**迂回はキャッシュを更新しない**ので、迂回の周で待ちが成立したら**次の操作の解決の1枚も迂回する**(`nextResolveBypassesCache`。素取得だと兄弟の古い位置を叩く = E2E-CMP 09 S0010 が実機 Android で 8/9 赤) |
| Compose(Android) | スクロールした後に古い木が返る | A | 自分で画面を動かした直後の1枚はキャッシュを迂回して撮る |
| Android の WebView(全フレームワーク) | DOM の変更が a11y へ 4〜8 秒遅れる | A | WebView の中のノードだけ `refresh()` してから読む |
| Compose(iOS) | 縁のぼかし(scroll edge effect)のアニメーションが終わらず、整定が上限に張り付く | A | `filters.*` のアニメーションを動きとして数えない |
| Compose・Flutter(iOS Simulator) | アプリのプロセスの描画が壊れ、起動し直すまで戻らない(木は正常)。**一色**(白・黒)になるのは Compose・Flutter、**図形だけで文字が一つも無い**形は Compose でだけ観測 | B | 通った検証が画素で文字を確認していない区間の終わりで「描画崩壊の検査」を1回撃ち、見つかったら失敗にする(iOS Simulator のみ・docs/design/dsl-execution.md「描画崩壊の検査」) |
| Android Emulator・iOS Simulator の自前描画以外 | 同じ検査を公表だけ行う(赤にしない)。白紙は Emulator の RN で観測(adb screencap でも白紙)。`RenderCollapse.checks` は iOS Simulator の自前描画だけ・`RenderCollapse.publishesScreenState` は Simulator / Emulator の全部 | B | モニターの ○ / T と結果の注記 `screen-blank` / `screen-textless`(docs/design/dsl-execution.md「描画崩壊の検査」) |
| 白紙・文字消えを報告したレーンの手当て(切り離し・回復・案内) | Simulator / Emulator だけ(実機は再起動も切り離しもしない)。回復の操作は OS で違う(iOS = backboardd(全面一様のときだけ)→ shutdown/boot・Android = sleep/wake→ ゲストの再起動 → 停止と起動) | B | `workerAnomalies` の `rendering`・`renderingHeld`・`rebootAdvised`(docs/results-json.md「描画の状態の手当て」) |
| Flutter(iOS) | 慣性が 800ms でも収束しない | C | XCUITest ランナーの整定予算を固定(待ち切らない) |
| Compose・Flutter(iOS・in-app) | 画面を切り替えた直後、a11y の木は新しい画面なのに絵(自前の Metal 描画)が追いつかない。CMP は起動後の初回訪問でタップが返ってから 0.27〜0.45 秒のあいだ**切り替え前の絵**をバイト同一で返す(2回目の訪問・SwiftUI では起きない) | A | 操作の直前に低解像度の画素と木の指紋を控え、**木が変わったのに画素が操作前のままの間だけ**待ってから撮る(`InAppRenderCatchUp`・v117)。遷移の完了は待たない。操作1回あたり約 12ms、待つのは追いついていない回だけ(初回訪問で約 0.3〜0.4 秒) |
| Compose(iOS・xcuitest モード) | 上と同じ遅れが XCUITest のスクリーンショットでも起きる。タブを切り替えた直後の 0.3 秒以上、**切り替え前の画面**が返る(木は新しい画面)。ただし絵はバイト同一ではなく、押したタブの強調が載っている | B | **既知の制約**。待たずに1回だけ見る `findImage` / `findImages`(既定 `waitSeconds` 0)は別の画面を切って「無い」と答える。待つ `existImage` と、`waitSeconds` を渡した `findImage` は通る。in-app の v117 を移しても直らない(押した強調で画素が変わるので「画素が操作前のまま」の判定が発火しない)ので入れていない。fleetest 自身の E2E は、待つ版を E2E-CMP 20 S0020 に、待たない版(in-app の証人)を 23 に分け、後者は `Scripts/e2e.sh` が in-app のときだけ回す |
| Flutter / Compose / SwiftUI / RN | 起動直後の白い画面(blank)の長さが描画の重さに比例する(誤った再起動は Flutter 10・Compose 3・SwiftUI/RN 0) | C | blank の判定窓を約10秒にする |
| React Native | JS が listener を登録する前に届いた warm な URL を捨てる | A | `launchApp(url:)` は最初の画面が描かれてから URL を配送する |
| Flutter(Android 12 の実機) | 入力欄の外を叩いて IME が閉じ始めると、dumpsys は即「非表示」なのに a11y の木は**約 5.4 秒**キーボードを申告し続け、下端のタブバーを `isVisibleToUser = false` で落とす(`refresh` しても同じ。Pixel 3a で実測・Pixel 4a の Android 13 は 0.32 秒) | A | `hideKeyboard` の後、次のロケータ操作の最初の解決で木がキーボードを申告していれば消えるまで待ってから整定を見る(`pendingHideKeyboardWait`。上限 5 秒 = `FlowStep.defaultWaitSeconds`(実測の 5.4 秒は IME が閉じ始めた時刻から。hideKeyboard の時点では残り約 4.7 秒)。Android だけ・消えていれば費用ゼロ) |
| Android(全般・OS で割れる) | `type` は焦点を要求して文字を書き込むとすぐ返り、ソフトキーボードの表示を待たない(表示要求から表示完了まで中央値 0.2 秒・最大 0.89 秒)。次の解決の木にまだ無いと、後で出てダイアログが動き古い座標を撃つ。iOS の `type` も同じ待ちを持つ(`KeyboardWait`・注記 `keyboard-not-shown-after-type` は iOS でも立つ)。Android だけなのは tap の後の `keyboard-not-shown-after-tap` | A | 打つ前も次の木にもキーボードが無く改行で終わらない `type` の後、次のロケータ操作の解決の前に最大 1.5 秒(`KeyboardWait.appearSeconds`)、出現を待ってから整定を見る。出なければ注記 `keyboard-not-shown-after-type`・以降の木で出たら `keyboard-appeared-late` |
| Flutter(Android) | 起動直後の数百 ms はタップを取りこぼす。タップ直後は入力接続が未確立 | B | SUT のシナリオは起動直後・タップ直後に `exist` を1往復挟む |
| iOS(全フレームワーク・inapp-boost モード) | `waitForSettle` の画素の撮影。in-app のスクリーンショットはアプリ自身の描画しか写さず(キーボード・システムアラート・他プロセスが無い)、アプリのプロセスの中で撮り続けるとメインスレッドを塞ぐ | C | inapp-boost モード(既定)でも撮影は常に XCUITest ランナー(判定はブリッジの中で完結し、画像はホストへ出ない)。木の段は次のステップを解決するドライバ(inapp-boost モードなら in-app ブリッジの木)。Android は instrumentation ブリッジの中で撮る |
| Compose Multiplatform(iOS) ほか(`waitForSettle`) | 慣性の終わりの描画間隔の最大がフレームワークで違う(iOS の Compose は 1px ずつの這いで 650ms・SwiftUI 368ms・Android は負荷時 385ms)。窓が短いと這いの途中で「止まった」と誤る | A | `quietSeconds` の既定を分ける: iOS の Compose(とフレームワーク不明)= 0.8 秒・それ以外の iOS と Android = 0.5 秒(実測の最大 × 約 1.2。`WaitForSettleDefaults`)。実測は PT-3.34 |

---

## FD-4 WebView

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

| 構成 | 木の出どころ | 操作 | 区分 |
|---|---|---|---|
| iOS in-app・SwiftUI/UIKit ホスト | DOM を JS で読む(in-app から WebView の a11y は見えない) | 合成タッチ | C |
| iOS in-app・Compose / Flutter / RN ホスト | DOM を JS で読む | **ref を座標に直して XCUITest の実タッチ**(interop が合成タッチと入力を横取りする)。スクロールだけは in-app | C |
| iOS XCUITest | a11y(中身が出るまで約2.3秒) | 実タッチ | C |
| Android | a11y + debuggable なら CDP で DOM | 実タッチ | C |

- interop かどうかは **WKWebView ごとに祖先のクラス名で**決める(アプリ単位で決めない。add-to-app で混ざるため)
- iOS in-app の改行キー: `insertText("\n")` ではページの `keydown` が動かず、Enter で検索・送信する欄が反応しない → ページへキーのイベントを送る(`ftWebPressReturn`)。キーのイベントだけでは複数行の欄に改行が入らないので、ページが断らず書かれてもいないと答えたときだけ改行を1回入れる(`finishReturn`)。Enter を断らずに自分で段落を足す編集器があるので、キーの後は整定を待たずに聞き、中身が変わっていたら入れない。1行の欄は先頭の1文字だけを入れて焦点が次の欄へ進むかを見て、進む欄(確認コード)だけ続きも同じように分けて入れる(`typingRoomJavaScript`)。maxlength まで埋まった欄と、続きで焦点がどこにも無い間(欄を作り直す・焦点を外してから遅れて移すページ)は、焦点が移るのを `FocusWait` の上限まで待ち、焦点が戻らなければ残りを入れずに 422。欄から欄へ移った回は、入れ終えた後に受けた欄の値をつなぎ、余りを捨てていれば 422(`droppedText`。月・日の先頭の 0 だけを落とすページでは言わない)。欄から欄へ移った回は最後の1片の後に WebKit がページを先頭へ動かすので、焦点の欄が見えなくなっていれば、Enter を送る前に元の位置へ戻す(`keepTypedFieldOnScreen`。先頭以外の位置はページが自分で送った先なので触らない)。叩いてから打つ回は、WKContentView が文書の範囲を返さないので、ページの側で焦点の欄のカーソルを末尾へ寄せる(`moveCursorToEndJavaScript`。email / number は setSelectionRange が例外になるので選択の移動)。Compose・Flutter・RNCWebView の Web の欄は XCUITest が座標で叩いて打つので、`/pagefocus` の `cursorToEnd` で、焦点が移ったのを確かめた後に同じ寄せをする。Flutter の普通の欄は寄せない(`ftMoveCursorToEnd` が Flutter を除く)ので、途中へ入ったらホストの読み返しが失敗にする
- Web のつまみ(`input type=range`): DOM の番号はブリッジの番号ではないので値の口に渡せない → 帯の上のタップで合わせる(両 OS)
- Web の書式の付く欄(contenteditable): Android の `SET_TEXT` は input イベントを出さない → CDP で打つ(debuggable な WebView だけ)。iOS は in-app の入力で届く
- iOS の Web の二度押し・つまみ: XCUITest の二度押しは WebKit が click 1回にし、`adjust` はつまみを掴まない → 二度押しは in-app、つまみはランナーが引く
- Android の実タッチは、払いを自分で受け取る部品(`touch-action: none`)の上から始まるとページが動かない。iOS in-app はページの位置を直接動かすので影響しない
- **React Native(react-native-webview 13)**: ① iOS は、iframe の `srcDoc` を `about:srcdoc` への移動として届け、既定の `originWhitelist`(http / https だけ)が弾く = 枠が空のまま(Android は出る)→ アプリの設定。② `window.open` の窓は URL を受け取って別の WebView で開き直す形なので、開いた側とつながらず、窓の中の `window.close()` が効かない(両 OS)→ シナリオは殻の「戻る」で閉じる(`E2EZWeb/docs/ui-contract.md`)
- iOS 27 の WebKit は、ページの中の送れる枠が窓の上端にあるときに枠の中身が増えると、ページまで枠の送りの量だけ戻す(指の送りでも同じ。実測 2026-12-28: 1465 → 805、in-app の送りは 1465 → 724)→ アプリの作り。枠に `overflow-anchor: none` を付けると起きない
- iOS の xcuitest モードの Web は OS の木なので、`#id`・内側の送れる枠・見た目に合わせた文字のまとめ・`isPutAway` 等の DOM の補正が1つも無い(E2EZ-CMP の `/noa11y` を画面の文字だけで確かめる形に変えて回し、23 本中 6 本だけ合格・2026-12-27)→ Web の画面は inapp-boost で回す
- **B**: WebView の中の `#id` は経路で出たり出なかったりする(DOM 経路は出る・WebView 124 は placeholder だけ・150 は id だけ)
  → 入力欄は `#wv_input||#WebView 入力` のように**2つ並べて書く**。初回表示は SUT で 0〜8 秒違う(ネイティブ Android は即時・
  Flutter Android は約8秒)→ `waitSeconds:` を長めに

---

## FD-5 起動の速さ

確認環境: 2026-10-25 の E2E(この Mac の全 SUT・両 OS・iOS は inapp-boost モード)で、この節の witness を含むシナリオが全部通った環境: macOS 27.2(26B118)・Xcode 27.2(27B48)・Simulator iPhone 17 Pro / iOS 27.0・Emulator Pixel 9 / Android 15・Compose Multiplatform 1.12.1・Kotlin 2.4.21・Flutter 3.47.7・React Native 0.87.1・iOS ブリッジ v214・Android ブリッジ VERSION_CODE 109。xcuitest モードでの差は未確認

- **CMP(iOS)は SwiftUI より起動が約 0.8 秒遅い**(B・アプリ自身の性質)。in-app の launch の待ちは「アプリのメインスレッドが
  空いてブリッジが答えるまで」で、差はそこにだけ出る。仕組みの違う XCUITest の launch でも同じ差(PT-6)
- Android でも CMP の起動は他より遅め。ツールの待ち方(80ms 間隔の問い合わせ)は全フレームワーク共通

---

## FD-5.1 各フレームワークの固有部品(E2EX で実測)

確認環境(2026-10-08 最後に確かめた日の時点を git から復元): iOS ブリッジ v158・Android ブリッジ VERSION_CODE 88・Compose Multiplatform 1.11.0・Kotlin 2.4.10・React Native 0.86.2。本文に記載のある環境: API 34・Pixel 3a・Pixel 9。2026-10-25 時点では未確認(E2EX は M1Ultra で回す運用で、アラインの指示が要るため今回は回していない)

共通契約の SUT に載らない**定番部品**は、別の5 SUT(`E2EXAppCMP/`・`E2EXAppFlutter/`・`E2EXAppRN/`・`E2EXAppAndroid/`・
`E2EXAppIOS/`。画面・`#id`・echo の契約は `E2EXAppCMP/docs/ui-contract.md` と `ui-contract-wave2.md`、SUT ごとの差分は
各 `docs/ui-contract.md`)と `TestProjects/E2EX-*` で確かめる。回すのは `Scripts/e2ex.sh`。
**利用者向けの書き方は `docs/user-docs/reference/writing/ui_component_patterns_ja.md` が正典**(ここは結論だけ)。
既知の制約に当たるシナリオは `@Draft("既知の制約: …" / "調査中: …")` で既定の実行から外してある(名指しで回すと再現する)。

| 部品 | 違い | 区分 |
|---|---|---|
| モーダル(ドロワー・メニュー・シート) | 開いている間、背後の画面が木から消える(CMP 両 OS・SwiftUI) | B |
| 選択式の欄 | 値の置き場が違う: CMP = `value`(iOS の .text はラベル・Android は nil)/ SwiftUI `Picker(.menu)` = **ラベル**(`果物, バナナ`)/ Flutter `DropdownMenu` = 内側の要素の value(iOS)・Android は木に無い / Android `MaterialAutoCompleteTextView` = 木に無い | B |
| Flutter のオートコンプリート(Android) | 候補の a11y の枠が描画より上(実測 222〜718px。キーボードの開閉の前後とも)にずれ、時間で直らない。木の中心を撃つと欄などに当たり、候補を選ばずに tap が緑になる。木だけからは正しい位置が分からないので、ツールは吸収しない(撃つ前に、重なる要素があるときだけ候補の枠を OCR で読み、別の文字が描かれていれば注記 `tap-target-drawn-over` を付ける。合否は変えない = DR-233) | B(選んだ値を echo で確かめる) |
| CMP のオートコンプリート(iOS) | `ExposedDropdownMenu` の候補をソフトキーボードを避けずに欄の下へ出す。下のほうの欄では候補がキーボードの裏に入り、XCUITest の tap はキーボードに当たる(in-app は要素を起動するので通る)。送ると候補が閉じるので送って外せない | B(E2EX-CMP は欄を先頭に置く) |
| SwiftUI `Stepper` | 増減ボタンが `#<id>-Increment` / `#<id>-Decrement` | B |
| iOS のシステムの戻る | UIKit・SwiftUI・RN native-stack は `#BackButton`(ラベルは前の画面のタイトル) | A |
| 引っ張って更新(iOS) | SwiftUI `.refreshable`・RN の `RefreshControl` は長く引かないと始まらない(約 260pt では走らず約 470pt で走る) | B |
| タブのラベル | Flutter `Tab`・RN material-top-tabs はラベルに「Tab 3 of 3」「tab, 2 of 3」が付く | B |
| ドロワーを払って開く | Flutter `Drawer`・Android `DrawerLayout`・react-navigation drawer は端からの払いだけ。端は Android の戻るの帯 | B |
| Flutter の戻る(iOS) | go_router + MaterialPage で、合成したエッジスワイプでは戻らない(始点 x=1〜19・0.25〜0.8 秒)。原因未特定 | B |
| Flutter の iOS のオーバーレイ | オーバーレイ(Tooltip・Dialog)を一度出すと、次の画面遷移までその画面の a11y の矩形が 1/画面倍率に縮む(ルートのノードが「FlutterView ÷ 倍率」を申告し、その下が同じ比で縮む)。**in-app も XCUITest も同じ = Flutter 側の申告**。in-app ブリッジは補正する(`AXFrameRescale`・v132)。XCUITest ランナーも補正する(v155。縮むのは各容器の先頭の子 = 容器自身のノードと葉で、容器は FlutterView の枠のまま) |
| Flutter `SearchAnchor` | バーを押すと別の入力欄(`#id` 無し)が開く。ツールは焦点の移った欄への type を断る(重複入力の安全策) | B |
| CMP の iOS | 既定の `OnFocusBehavior.FocusableAboveKeyboard` がキーボードの高さぶん画面全体を押し上げる | B |
| RN の iOS | `accessible` な祖先が子を1要素へ畳む(paper Tooltip・gorhom BottomSheetModal の既定)/ 1画面に Navigator を2つ置くと落ちる / paper Menu は Android の戻るを消費しない | B |
| Android BottomAppBar | FAB の切り欠きで幅が足りないと項目が「その他のオプション」へ畳まれる | B |
| 並べ替え・ピンチ | 同じドラッグ量でも着地が ±1 行ずれる / 指示した倍率に届かない(Android `ScaleGestureDetector` で 2.0 → 1.2) | B |
| TooltipBox(Compose・Android) | 押している間だけ出て指を離すと消える。表示中も文字は別ウィンドウ | B |

**ツール側で見つけて直した不具合(回帰テストは各 `90_不具合の回帰.swift` と `15_検索バー.swift`)**:

| 症状 → 直し方 | 起きた構成 |
|---|---|
| M3 SearchBar(iOS)で `type` が入力を重複(`apapapapap`)→ 値が1文字も動かなければ OCR で画面を見る(コンパイルを待つ・キリル同形異字を `OCRHomoglyphs` で畳む)・追送は1回まで | iOS inapp-boost モード |
| HorizontalPager の `scrollToLeftEdge` が端の手前で止まる → 端の署名に id とラベル(**送っている容器の中だけ**。容器の外の表示は送りの副作用で変わる = `edgeContentRegion`) | 全モード |
| 上端で状態が行き来する一覧(RefreshIndicator)で上限まで送る → **一度見た署名へ戻ったら進んでいない**(ドライバが動いたと申告した直後は数えない) | Flutter iOS |
| in-app の `tap(x:y:)` が Popup の外側に届かないのに緑 → 自前描画(か不明)で要素の無い点は XCUITest | iOS inapp-boost モード |
| `swipeBy` の始点が Android の戻るの帯 → 帯の幅を SystemUI の dump から読んで経路を寄せる / 比率 >0.9 は注記 | Android |
| 画面の最下端から始まる座標ドラッグ(`swipeElementToElement` / `swipePointToPoint` / `swipeBy`)が Android のホーム操作に取られアプリが離脱する → 下端のジェスチャ帯(dump の `mBottomGestureHeight`。Pixel 9 の Emulator・ジェスチャーナビで 84px = 32dp を実測。読めなければ 48dp × 密度 = 3 ボタンの高さを上限とした見積り)の中なら始点を帯の上へ寄せて注記(`ScrollGeometry.clearingBottomGestureBand`)。`gesture` の多点は寄せない | Android |
| 画面の最下端の要素への `tap` / 長押し / `doubleTap` が Android のホーム操作に取られアプリが離脱する(E2EY-Flutter のミニプレーヤー `#txt_mini_title` = 中心 y=2340 が帯 2340〜2424 の上端ちょうど。負荷下でランチャーへ抜けた)→ 要素の中心が帯の中で要素が帯より上へ出ていれば、上に出ている部分の中心を座標で撃って注記(判定は `BottomGestureBandTap` = DSL・MCP の ft_tap / ft_long_press / ft_double_tap・ライブ操作の ref の tap / doubleTap が共有。中心が下端の 48dp より上なら帯を問い合わせない)。全体が帯の中なら中心のまま押し、警告の注記(`the element lies entirely inside the Android bottom gesture band`。断らない・`BottomGestureBandTap.placement` の `.entirelyInBand`)を付ける。帯の上端ちょうども帯の中(半開区間)。失敗時はアプリの窓が見えず別アプリが前面ならその名前を「Another window is in front」に載せる(`AndroidForegroundWindows.frontAppWhileHidden`) | Android |
| スクロール探索が、画面の端から少しだけ出た要素で止まり、その細い部分(Android の端の戻るの帯の中)を撃って押下が飲まれる → **Flutter(Android)は画面の外にはみ出した要素の枠を見えている部分へ切り詰めて報告する**ので見切れと分からない(E2EY-Flutter の `#card_0_14` が 368px 幅のところ 18px)。進む先の縁にぴったり付き、見えている厚みが指で押せる大きさ(44pt/dp)未満の要素は、容器の半分の距離を慣性の出ない遅いドラッグで1回だけ送り直してから見つかったとする(`ScrollGeometry.touchesLeadingEdge`。in-app の1ページ送りは除く)。横の探索の枠そのものが画面の上端・下端に付いているとき(同じ切り詰め)も、外側の縦の一覧を先に送る(`ScrollGeometry.bringIntoView`) | Flutter(Android) |
| 半開きシートを広げるドラッグの始点が Android の下端のジェスチャ帯の中でランチャーへ抜ける → 始点の床を iOS の空白帯(48)と Android の帯の高さの大きいほうに(`SheetGeometry.sheetExpandDrag`) | Android |
| 横の探索の scrollFrame が画面に半分未満しか見えず(縦の一覧の中の横の一覧が下端で切れる)払いが画面の縁に乗って数枚しか進まない → 探索の前に外側の縦の容器を送って枠を窓へ入れる(`ScrollGeometry.bringIntoView`・上限2回)。Compose の iOS の木は枠を見えている分だけに詰めて報告するので、同じ一覧の同じ幅の棚の半分に満たない高さで一覧の下端に付いた枠も送る(`clampedFrameJump`。上端は一覧がまだ戻せると申告したときだけ) | iOS(E2EY-iOS)・Flutter・CMP |
| `scrollToTop` の確認の払いが更新を撃つ → Android ブリッジ(v74)の `scrollActions` で送らずに端を確定(`DeclaredScrollEdge.declaredAtEdge`。**scrollToEdge と、探索の上端(`searchStartsAtDeclaredTop` = 先頭側へ探す最初の読みで、行が読みの順に増える3行以上の容器だけ)が使う** —— RN の反転チャットが上端の一覧と同じ申告を出し、申告だけで止めた版は過去の行を1本も払わずに赤になった(0c4d59381。反転チャットは行が降順で外れる)。探索の上端で払うと引っ張って更新が走っていた = Android の 4 SUT で 14/14。払わずに止めた回の文言は「動かなかった」と言わない)。**容器は画面中央を含む最小のもの**(入れ子の SwipeRefreshLayout で効かなかった)。端と申告した容器の**直接の子**に、同じ列でその向きへ送れる一覧があれば端と言わない(`nestedScrollableMoves`。枠の中の全要素で見ると FAB で列が崩れた)。ブリッジ側の対は `/scrollAction` の `nestedSenderInColumn`(v127) | Android |
| スクロール探索が、末尾で続きを読み込む一覧を途中で打ち切る → 探索の打ち切りにも `edgeClaimGraceAfterMove` | 全モード |
| フォーカスを取らない別ウィンドウ(ExposedDropdown・Spinner の候補)の中身が木に無い → Android ブリッジ(v75)が同じアプリの手前の窓の中身を足す(`inOverlayWindow`。覆いの判定から除外) | Android |
| 横の探索(ページャ)で見つけた直後にページが前へ戻り、対象が消える → 探索後の空打ち(自前描画の容器が吸う1タッチの肩代わり)を**探索の軸と直交する向き**へ抜く(`EmptyDragGeometry.emptyDragEnd`。横へ抜くとページャがページ送りとして受けていた) | iOS(Compose・Flutter) |
| 探索で見つけた Flutter の行への tap が、activate も合成タッチも効かずに緑(次の検証で赤)→ Flutter は一覧が動いている間(慣性の這いを含む)中の操作を全部塞ぐ(Scrollable の IgnorePointer)。①整定の 2pt のしきい値を Flutter には使わず完全に止まるまで待つ(`StepExecutor.restsWithinThreshold`。Android と同じ扱い)②in-app の送りだけで見つけたときは空打ちを撃たない(空打ち自身が慣性を作る。FD-2.2)。E2EY-Flutter の折りたたみヘッダ | iOS(Flutter) |
| 探索で見つけた要素が容器の縁を浮動小数で割っただけ(Flutter は見切れた要素の枠を見えている部分へ切り詰め、その縁が容器の縁を 1e-5 割る)なのに見切れと読み、極小の戻しが全力の送りへ落ちて飛び越し、流れて消える → はみ出し 0.5 以下は見切れと数えない(`TapTargetGeometry.clipTolerance`。MCP と共有の判定の中核。in-app だけにあった縁ぴったりの許容を置き換えた)。E2EX-Flutter のグリッド(xcuitest モード)で 3/48 → 0/48 | iOS(Flutter・CMP) |
| RN の PagerView(`UIPageViewController`)を in-app で送れず探索が「何も動かない」で打ち切る → 指の下が `UIPageViewController` のスクロールビューなら 501 で XCUITest へ回す(v133) | iOS in-app |
| XCUITest の探索が見つけた直後の tap が Compose の全幅の行(ListItem)で吸われて遷移せず、緑のまま次で赤 → ①フリングの尾(1pt/周で 1 秒以上這う)を止まったとみなす(`SettleMotion.restThresholdPt` = 2pt。1 点比較の減速判定は撮る間隔のぶれで「増加」に見えて打ち切っていたので 2 点ずつの和で比べる)②横に抜けられない全幅の行の空打ちは画面の中心へ寄る向きに縦へ抜く(`EmptyDragGeometry.emptyDragEnd`。インセットの行は従来どおり横) | iOS(Compose・Flutter) |
| Wipe Data の直後・作りたての AVD で、最初のテキスト入力に Gboard の「入力レイアウトの選択」シートが出てキーボードと画面の下半分を覆う(1度出たら次からは出ない = Wipe した台の最初の1本だけ赤)→ ブリッジがアプリを起動する前に、自前の空の画面でキーボードを出して閉じておく(v80 `ImeOnboarding.primeOnce`・言語ごとに1回。Gboard の IME ウィンドウに Button が2つ同じ行に並ぶ形だけ・左を押す。**入力の経路では閉じない** = 待つ間に欄が動いて Flutter で欄を見失う) | Android |
| 貼り付く見出し(操作不能のテキストの帯)に潜った行を押すと見出しに当たる → 撃つ前に送って外す対象を「容器の縁に揃った名前つきの帯」へ広げる(`TapTargetGeometry.isPinnedTextBand`。名前の無い暗幕・縁から浮いたラベルは従来どおり外さない) | 全モード |
| Flutter の iOS でオーバーレイを出した画面の a11y の矩形が 1/画面倍率に縮み、タップが全部ずれる → in-app ブリッジが「FlutterView ÷ 倍率」を申告するセマンティクスの容器を見つけ、その下を実の枠へ写す(`FTCore.AXFrameRescale`・v132。PlatformView の中身は実の枠なので掛けない) | iOS in-app |
| 上端へ戻す最後の1本のドラッグが、端を越えた余りで入れ子の親(SwipeRefreshLayout・RefreshControl)を引っ張り更新を走らせる → 端送りは a11y のスクロール操作で送る(ブリッジ v78 `POST /scrollAction`。軸の合う最小の容器・軸が分からなければ従来のドラッグ・送れない向きなら、点の列を通る内側の容器(同じ軸でその向きを申告するもの)を送り、それも無ければ「もう端」。v127 `nestedSenderInColumn`) | Android |
| 反転したリスト(RN の `inverted`・transform で上下反転した UITableView のチャット)を in-app で送れず、最新の位置で「もう端」と判定して探索が1回も送らない → contentOffset 経路が容器の座標の反転を見て指の向きを裏返す(`FTSwipeDirection.inContentSpace`・v144。E2EY の反転チャット) | iOS in-app(UIKit 系) |
| 一覧に浮いた FAB を、包むビューが木に出ない(RN の iOS の `Animated.View`)ために深さでたどると上部バーが親に見え、容器の外へはみ出た要素(ghost)と読んで一覧を送り、FAB を隠していた → 祖先にスクロール容器が見つからないときは、中心を含む最小の申告スクロール容器で代えて浮いた物と読む(`ContainerGeometry.isFloatingOverDeclaredScroller`。E2EY-RN の隠れるバー) | iOS(RN)・Android |
| キーボード側の窓に載る `inputAccessoryView` の入力バー(Signal の会話画面の形)が in-app の木に出ない(キーのために窓ごと除いていた)→ first responder と first responder である VC の accessory の部分木だけを木に足す(`inputAccessoryRoots`・v144。E2EY-iOS の反転チャット) | iOS in-app |
| SwiftUI の `Text` + `onTapGesture`・ミニプレーヤー・OTP の箱を in-app で押すと、activate が不発のあと合成タッチ(UIGestureRecognizer が受理しない)に落ちて 200 のまま空振りする → SwiftUI の a11y ノード(UIView でない要素)だけ 501 を返し、ホストが XCUITest で今の枠の中心を座標タップする(`AppUIFramework.rejectsSyntheticTap(nodeIsView:)`・v146。**SwiftUI のアプリでも UIView の要素 = `.alert` の UIAlertController のボタン・UIKit 部品は合成タッチのまま** —— v145 は SwiftUI 全体を回して、XCUITest のランナーが「アラートが手前」で断りダイアログの E2E が退行した。RN・Compose・Flutter・UIKit も従来の合成タッチ。E2EY-iOS) | iOS in-app |
| 上と同じ空振りが座標の経路に残っていた(行の中のリンクの脇・覆われていない部分・キーボードの外の点)→ activate が不発の点が SwiftUI の a11y ノードなら 501 を返し、ホストが同じ点を XCUITest でタップする(`CoordinateActivation.notActivated`・`StepExecutor.tapPoint`・v432。注記は `fell back to XCUITest`。撮った後に解放された ref の要素も同じく断る) | iOS in-app |
| アプリが `isScrollEnabled = false` で止めた一覧を contentOffset で送っていた(人の指では動かないのに中身が動く。引いて更新の間・自前のスワイプ部品)→ 止めた一覧は送る相手にしない。指の下にそれしか無ければ 501 で XCUITest の実際の指へ回す(`isHeldWithHiddenContent`・v432。E2E-iOS の36番) | iOS in-app(UIKit の `UIScrollView` を持つもの = SwiftUI・UIKit・RN・WebView) |
| WebView の DOM から読んだ要素に、手前の別ウィンドウに覆われた物が残っていた(ネイティブの要素は落とす)→ 中心を覆われた DOM の要素も落として `coveredByFrontWindow` に数え、ref での操作の直前にも手前のウィンドウ・別の WebView がタッチを受けないか確かめる(`droppingCovered`・`pageTapWindow`・v432。E2E-iOS の15番 S0060)。WebView の中心ごと覆われて WebView が木から消えたページは、文字を `coveredWebTexts` に申告して、XCUITest の木から採って裏の要素を押すのを断る(`textsBehindFrontWindows`)。落としたネイティブの要素も `coveredByFrontWindow.elements` に申告し、同じく断る(`FrontWindowCoverMatch`)。文中リンクの点は `/touchlands` の `behindWindow` で断る | iOS in-app(WebView・別ウィンドウ) |
| `scrollViewDidEndDragging` 等の「止まった」で位置を確定する UIKit アプリ(反転チャットの `at_bottom`・ページ送り・末尾の追加読み込み)が、in-app の contentOffset 送りで反応しない(`scrollViewDidScroll` しか呼ばれない)→ アプリ自身の delegate へ WillBeginDragging → WillEndDragging → DidEndDragging(減速なし)を合成する。SwiftUI の内部 delegate・WKScrollView は呼ばない(`ScrollDelegateNotification`・v145。E2EY-iOS) | iOS in-app |
| SwiftUI のページ単位で止まる `ScrollView`(`.scrollTargetBehavior(.paging)`)を in-app の contentOffset で送ると、画面は次のページになるのに `scrollPosition(id:)` で同期した状態が前のまま残り、タブを押しても戻れない(E2EY-iOS の「折りたたみヘッダとタブ」)→ 動かす前に 501 で断り、その払いだけ XCUITest の本物の指へ回す(`SwiftUIScrollFinger`)。対象は `HostingScrollView` の `isPagingEnabled` だけ(縦横とも)。普通の横の列と `.viewAligned` は UIScrollView の公開の値から見分けられず、全部を指へ回すと慣性で1本が約2倍進み所要も数倍になるので in-app のまま = `scrollPosition(id:)` に同期する画面では状態が残りうる(user-docs は flick を案内する)。端に着いた後の払いは in-app が「端」と答える | iOS in-app(SwiftUI の `ScrollView`。`List`・`TabView(.page)` は従来どおり) |
| 段に吸着する容器(gorhom の半分のシート)の中の探索が Android で「1度も動かなかった」で落ちる(ブリッジの払いは ACTION_UP を実時計で送り離す瞬間の速度 ≒ 0 = 伸ばした分を元の段へ戻される)→ **探索がまだ1度も動かせず、直前の1本も何も動かさなかったときだけ**次の1本を fling 付きで撃つ(`FTSwipeIntent.searchFling`。一度でも動いた後は掛けない = 木の公開の遅れで慣性を足すと飛び越す。E2EY-RN) | Android |
| scrollToTop が1本も払わずに終わり、縮んだヘッダが開かない(同じ枠に横のページャ「forward・right」と縦の一覧が重なり、ホストがページャの申告を縦の端と読んだ。RN は汎用の forward だけの容器が先頭)→ 端の判定の容器は**軸の違う向きだけを申告した容器を外し、同じ大きさなら軸の向きを申告した容器を採る**(`scrollContainerElement(vertical:)`。ブリッジの `smallestScrollableOnAxis` と同じ考え方。E2EY-CMP・RN) | Android |
| 探索の直後のタップが払う前の座標を撃つ(縮むヘッダのタブ・一覧の行。読み直しの `refresh()` はキャッシュを更新せず、Compose は親の配置だけがずれた変化をイベントで知らせない = 次の素取得が払う前の木を返し続けた)→ 読み直しのときに `UiAutomation.clearCache()`(API 34+・Android ブリッジ v86)。34 未満はホストが、読み直しの後の素取得を直近の読み直しと比べ、食い違えば読み直して確かめる(`A11yCacheStalenessGuard`。Pixel 3a で直す前 0/4 → 4/4。E2EY-CMP) | Android |
| 一部しか見えていない段を scrollFrame に指した横の探索で、外側の縦の容器を先に送る `bringIntoView` が効かない(枠の中心が外側の一覧の下端の外 = 中心で外側を探していた)→ 縦に重なっていれば外側とみなす(E2EY-iOS の `#shelf_9`。末尾のカードは既定の 8 本で届かない距離なのでシナリオが `maxSwipes: 12`) | 共通(ホスト) |
| 見つけた行が容器の縁で見切れたときの戻しが、in-app の Compose / Flutter では1ページ送りになり逆側へ飛び越して往復する(反転チャットで 8 本を使い切った)→ この経路では戻しを**必ず距離どおりのドラッグ**で撃ち(小さい量は 60pt へ広げる)、1pt 未満のはみ出し(浮動小数の差)は見つかったとする。SwiftUI は従来の容器基準の払い(E2EY-CMP の iOS) | iOS in-app(Compose・Flutter) |

**残っている制約(`@Draft` の理由と対応)**: **E2EY**: 自前描画(Compose・Flutter)の木には塗り順が無く、行の中心を覆う浮いたボタンが手前だと言えないので見えている部分を選んで押せない(A13 の半分覆われた行。iOS は撃つ前の文字の読み取りがボタンの文字を読めればボタンの外に残る行の帯を押して緑 = DR-333、Android は中心を押してボタンに当たる。UIKit・RN・Android の View は見えている部分を押す)/ RN の collapsible-tab-view でタブを替えた直後、iOS では行がヘッダの裏に居る(in-app の木に覆っている物が出ないので名指しも回避もできない。XCUITest の木には `#Toolbar` として出る)/ iOS で半分開いた gorhom のシートが一覧の上からの払いで伸びない(XCUITest の本物の払いでも同じ・見出しからなら伸びる。木にグラバーが出ないので伸ばす場所を決められない。Android は直した)/ SwiftUI で隠れたバーを戻した直後の `tap("#fab_hiding")` が、XCUITest では「#row_h_11 is drawn over it」と撃たずに断られる(`isHittable` の答えの誤り。xcuitest モードには届き先を確かめる材料が無い = OI-211。in-app は押せる)。なお隠した FAB・バー(offset + 不透明度 0)は XCUITest の木に残る(`.accessibilityHidden` を付けても残った。in-app は外す)ので XCUITest では `notExist` で確かめられない —— 対応は `@Draft` でなくモードごとのテスト(XCUITest は中心が画面外へ出る FAB に `exist(visibility: .hidden)`)/ Android の Flutter で FlexibleSpaceBar(`CollapseMode.pin`)の背景に置いた部品は、ヘッダを縮め切って描かれなくなってもセマンティクスの木に残り当たり判定も生きている(押すとアプリが受け取る)ので、`tap(…, scroll: .up)` は送らずにその場を押して緑・`exist` も緑(木に「描かれていない」の材料が無い。RN・CMP は木から外れて上へ送る。OI-555)/ SwiftUI のシートが半分以上開いている間は、iOS が背面をアクセシビリティから外すので XCUITest の木に背面が出ない(in-app は読める)(以上 E2EY の `@Draft`)/ Flutter の iOS で scrollToTop が引っ張って更新になる/ Android の一部の欄で
ACTION_SET_TEXT が拒まれる / Android のツールチップ・一部のオートコンプリートの候補が木に出ない / Flutter iOS の
スナックバーが見つからない(FM が止まった Mac で観測。帰属未確定)。
**xcuitest モードだけで赤(既定の in-app は緑・`Scripts/e2ex.sh --ios-xcuitest`)**: 決まって赤のものは 2026-10-08 に 13 → 1(CMP の 90_不具合の回帰 S0020 = 上端の確かめの1本が引っ張って更新になる。未修正と明記した証人)。**この1本は 2026-10-26 に直した**(端を申告しない iOS の構成の `scrollToTop` で、送りを XCUITest で撃ったとき(inapp-boost モードの in-app の送りは対象外)は、送りの後に中身の先頭が動かない枠の縁へ揃った・基準より動かなかったら、端の確かめを 30pt・1 秒の短いドラッグで撃つ = `FTCore.EdgeProbe`。4 台 × 3 回で S0020 と逆向きの「引っ張って更新できること」が 24/24。行に `#id` が無い・揃わない一覧には残る)。
断続的に赤: CMP の sticky(13 回中 1 回・原因未特定。docs/open-issues.md)/ Flutter の dialogs S0020(4 回中 1 回・欄の焦点が立つ前の打鍵)。
この日に直したもの: CMP の refresh S0010(端の署名で固有 id の文字表示のラベルを比べない)/ Flutter の tooltip・menu(XCUITest の
縮んだ木の補正・木の取得の 2 秒の待ちの解消)/ RN の sticky(貼り付く見出しの下の行を撃つ前に送る)・date(英語ロケールのセレクタ)/
SwiftUI の pinch(SUT が枠で切り取っていなかった)・inputs S0030/40(送りの始点を入力欄から外す・探索でキーボードの下を見えていないと数える)。
それ以前に緑になったもの: CMP の inputs S0030/40(見切れた欄の送り・補完欄を先頭へ)・SwiftUI の sheet の探索・inputs S0020。

**同じ型**: テキストの可視性検証の OCR 段(`RegionText.resolve`・`OCROnlyVisibility`)も畳んで照合する(`OCRHomoglyphs.linesForMatching`。
語ごとに、同形でないキリル・ギリシャ文字を含む語は畳まない = 行ごとに畳む type の読み返しより狭い。固定コーパス `Tests/Fixtures/OcclusionCrops/` にキリル・ギリシャ文字の読みは無い)。

---

## FD-6 ツールの変更で差を詰めた履歴(新しい順)

| 版・コミット | 内容 |
|---|---|
| iOS v418 | in-app ブリッジの `/hidekeyboard` が、焦点のある Web の欄(WKWebView の受け口)も resign で閉じる(FD-2.5。iPad は入力補助バーの Done が出ず、外側のタップでも Enter でも閉じなかった)。負荷の高い機械で送った直後に、`position: fixed` / `sticky` の要素が送る前の位置で読める状態(WKWebView。最長 4 秒残った)を、今と同じ位置への `scrollTo` で解いてから読む。Web の部品のオフ(`checked: false`)を省かずに送る |
| iOS v402 | XCUITest ランナーは、打鍵の間に XCTest が失敗(キーボードのフォーカスが無い等)を記録した入力・Enter を失敗にする(Flutter の横向きで、欄が画面の外へ出た後の打鍵が成功で返っていた)。末尾へ置くためのタップは、キーボードの上の予測変換の帯を避けた欄の見えている部分に当てる(`CursorKeyPolicy.coveredTop`) |
| iOS v398・Android v184 | XCUITest ランナーは、空と読めた伏せ字の欄へ当て推量の削除キー8本を送らない(打鍵はアプリの入力先へ届くので、Flutter で入力先がまだ前の欄のときに前の欄の8文字が消えたと見られる。伏せ字の欄は空白も `•` で値に出ると4つの UI フレームワークで実測。プレースホルダ自体が伏せ字の並びの欄だけ従来どおり送る)/ Android の `doubleTap` は `tap` と同じく、注入の直前に相手がまだその点に居るかを確かめ、居なければ押さずに引き直す |
| — | React Native(iOS・inapp-boost)で、in-app の合成タップから約 0.54 秒以内に XCUITest の長押しを送ると、iPad・iPhone Duo でアプリの `onLongPress` が呼ばれない。ホストが前のタップから 0.75 秒空けてから送る(全フレームワーク共通・足りない分だけ待つ) |
| iOS v396 | 値のある複数行の欄(SwiftUI で観測)への打ち足しと消去で、カーソルを末尾へ送る Cmd+↓ を2回続けて送り、文字が末尾より前に入ったら 422 で失敗にする(1回だけではアプリへ届かず、途中の行に入って成功していた) |
| iOS v393・Android v181 | iOS の両ブリッジは、`#id` の付いた `other` の面を枠が画面全体と同じときだけ木から落とす(無名の面は従来どおり面積の割合。割合で切ると帯の高さが固定の画面で iPad だけ閾値を超え、電話で指せた `#id` が消えた)/ Android のフローティングのキーボードは、画面の幅いっぱいの窓の枠でなく浮いた面の枠を `keyboardFrame` に載せる(API 33 以上。Pixel Tablet の Gboard で実測) |
| iOS v392 | XCUITest ランナーが、直前のタッチから 0.35 秒空けてからダブルタップを送る(詰まると iOS が2・3打目と数え、SwiftUI の `TapGesture(count: 2)` が認めなかった) |
| iOS v362 | XCUITest ランナーが大きさ0で出る文字(UILabel。Apple マップの経路一覧の運賃で実測)を木に入れず `framelessTexts`(文字と最寄りの残った祖先の ref・上限 20)で申告し、MCP が注記で名指す(見えているか確かめられないので `exist` / タップの相手にしない)。in-app ブリッジ・Android は申告しない |
| — | Compose(iOS・幅の広い画面)のシート・ドロワーを開いたままの枠なしの縦の探索は、払いの始点を面の側へ移す(既定の始点 = 画面の中心が暗幕に乗り、最初の払いが面を閉じていた。iPad Pro 13 で観測。電話の幅では始点がもともとシートの上なので変わらない。`SheetScrim.openPanelRegion`・DR-331) |
| — | Compose(iOS xcuitest モード)のボトムシートを開いたままの `scroll:` の探索で、払いの後にシートの暗幕(「シートを閉じる」の押せる要素)が木から消えたら押さずに止める(xcuitest の CMP の木はシートの裏の要素を外し sheet の型も無いので、払いがシートを閉じて裏を押す緑になっていた。暗幕は幾何だけで決める = `SheetScrim`・DR-331)。ダイアログ・メニューの形は木に暗幕が無いので、縦の払いの始点を中身の上へ移して閉じない(`SheetScrim.contentIsland` / `edgeMenuItems`・`PopupMenuSwipe`) |
| Android v163・v164 | 木に `scrollAxis`(送れる容器の軸 = 向きつきの scroll 操作・CollectionInfo(行 1 は、見えている子が容器の上か下の縁に届き、かつ列の数 × 子の1列ぶんの最大幅が容器の幅を越えない = 縦に送れる1行の縦のグリッドの形のときだけ横と言わない。v164)・ScrollView の型)・`stateActions`(expand / collapse / dismiss)・`activeWindowFrame`(木の根の窓の枠)を載せる。ホストは `scrollFrame:` が申告で別の軸にしか動かない送り・探索を撃たずに断り(縦の払いが View・CMP・RN の横のカルーセルの項目を選んでいた。Flutter は touch slop で外れて選ばれない)、枠なしの払いの始点が状態を変える操作を申告する要素(CMP のシートの取っ手)の上なら注記し、「前面の小さな窓の外」の注記は木の要素を囲む矩形でなく申告の窓の枠で決める(横向きで全幅の要素が木から消える画面に誤って付いていた)。RN は `stateActions` を申告しない |
| Android v155 | `POST /semanticsorder` の HTTP に締め切り 1.5 秒(最悪は約 2.5 秒 + shell。ブリッジは要求を1本ずつ処理する = 長引くと次の tap が待つ)・isolate は main だけを試す(DR-235) |
| Android v154 | `POST /semanticsorder`: Android の Flutter のアプリ(debug / profile のビルド)の VM サービスからセマンティクスのダンプを読み、直近の木の仮想の要素の id と中心を添えて返す。DR-230 で名指しを止めた組だけ、ホストがダンプの前順で前後を決める(覆いが手前なら名指し・奥なら名指さない注意も出さない。DR-235)。DSL と MCP の両方。E2EX-Flutter の FAB の tap に出ていた外れた注意が消えた。release のビルド・答えの無い回は DR-230 のまま(注記 `semantics-order-unavailable`)。検証の側にも注記だけ: 覆いが手前なら `covered-by-front-element-from-semantics`、ダイアログの役割の間の否定の検証に `absence-behind-flutter-dialog`(FD-2.1 の Flutter の Android のダイアログ) |
| — | 塗り順の z が本物の木(Android の View/Compose/RN・iOS の z のある木)では、対象より z が大きい要素を祖先と数えない(RN の Android のボトムシートの全画面の幕が depth だけで背面の要素の祖先に化け、背面への tap が注記なしで幕に当たっていた)。DSL と MCP の覆いの判定が共有 |
| — | CMP の iOS(inapp-boost)で、`>>` のスコープの容器が in-app の木で見つかって下が空のとき、`notExist` / `waitForClose` は「無い」と結論する前に、`countIs` / `select` / 肯定の検証(`exist`・`textIs` 等・`enabled`・`checked`)/ 送りの探索は解決のために XCUITest の木に照会する(DR-199。ScrollableTabRow・PullToRefreshBox の中が in-app の木で空になる) |
| — | 名指しを止めた出口(Android の Flutter の同じ土台・同じウィンドウの組)でも、覆いの疑いそのものは相手を名指さない注意で言う(DR-230。常駐シートの裏の行への tap が警告なしの ✅ でシートの行に当たった = OI-387) |
| iOS v311 | XCUITest ランナーが上端の帯の高さ(`safeAreaTop`)を SpringBoard のステータスバーの枠の下端から申告する(画面の大きさごとに1回・約 90ms)。キーボードで中身が上へ寄り戻るボタンの中心が帯へ入った形で、帯の下の見えている部分を押す(xcuitest モードでも inapp-boost・Android と同じ寄せが効く) |
| iOS v310 | XCUITest ランナーの `/appstate` は SpringBoard を、ホーム画面のアイコンが木にあるときだけ前面と答える(SpringBoard の state は他のアプリが前面でも runningForeground = `appIs("com.apple.springboard")` が誤って緑だった) |
| iOS v309 | XCUITest ランナーも `keptDepth`(木に出した祖先の数)を全要素に送る。ホストの `>>` のスコープは depth でなくこれで子孫を引く(間引かれた入れ物の中身が直前の葉の子孫に見え、中身を持たない要素を容器にした tap が別の要素を押して ✅ になっていた = MCP と xcuitest モード)。Flutter の容器(`SemanticsObjectContainer`。木に出ない)は、「先頭の子が子の無い other で子が2つ以上」の木に出さないノードに限って本当のクラス名を問い、後ろの兄弟を先頭の子の中身として数える(in-app と同じ規則)。問いの失敗は木の親子のまま |
| iOS v308 | in-app ブリッジが、UIKit の `UIButton` と RN のボタンについて、タイトルとして描いている文字を要素ごとに申告する(`ElementInfo.drawnTitle`。読めたときだけ)。申告のあるボタンはテキストの可視性検証の対象に入り、タブバーの下・縁で切れたボタンが赤になる。申告の無い構成は従来どおり対象外 |
| iOS v306 | XCUITest ランナーの `POST /renderer`: 直近の木の ref の要素の出どころ(flutter / compose / reactNative / swiftUI / uikit / keyboard / web / uikitCustom)を、非公開属性の本当のクラス名と祖先から答える(古い ref・取れないときは不明)。iOS でアプリが不明・主のドライバが XCUITest のとき、空打ちの判断に公開クラス名より先に使う(地図のピンを自前描画と取り違えない)。`/status` の `elementClassQuery` が取れたかを申告する(DR-230) |
| — | Android の Flutter と分かるアプリで、木の順で後ろの要素(一覧の行)を「覆い」と名指さない(z が木の順で塗り順でないため。DR-230)。名指す文言の出口(緑の tap の注記・失敗の文言・失敗後の案内・MCP の見本保存の断りと残像の警告)だけで止め、判定と撃ち方は変えない。抑えた事実は注記 `occluder-naming-suppressed`。別ウィンドウの組は名指す |
| Android v134 | 読み取り専用の欄(inputType none・EditText を名乗らない・入力接続なし)への `type` に注記を付ける(FD-2.4) |
| iOS v280 | in-app ブリッジの `POST /touchlands`: 点への本物のタッチ(UIKit の当たり判定)が各 ref の要素の view(かその子孫)に届くか。XCUITest の `isHittable` の `false` を inapp-boost モードで確かめる材料(FD-1.4 の行) |
| Android v135 | 入力接続の有無を Android 12 の欄名(`mServedInputConnectionWrapper=`)でも読む(読み取り専用の欄の注記・閉じた接続への IME Enter の拒否が Android 12 でも効く。FD-2.4) |
| Android v129 | ブリッジが押せるノードに `clickable` を載せる(setOnClickListener を付けた TextView は `staticText` に写る)。塗り順のある Android の View・RN で、この申告のある覆いの下への触る操作は覆いが押せる型でなくても撃つ前に断る(シートの裏の行への tap が手前のキューの行を押して ✅ だった)。iOS は送らない(型が役割を語る) |
| iOS v278 | in-app ブリッジが `accessibilityViewIsModal` で木から外した兄弟の数と旗付きの view の枠を `SnapshotResponse.modalScope` で申告する。解決できない失敗文はキーボードでなくモーダルを名指し、閉じる tap を撃たない(FD-2.1) |
| iOS v277 | `/home` の対象アプリを要求の入口で消す(`handleHome` の `defer` で消していたため、出た後に組む 422 の名指しが読めずアプリ自身のアラートを「system alert」と言っていた) |
| iOS v289・Android v140 | `POST /sliderStep`(in-app・Android)・`POST /sliderSet`(Android)・`POST /sliderPosition`(XCUITest ランナー)を足し、DSL `setSliderValue` / MCP `ft_set_slider_value` でスライダーを値で合わせる(FD-2.5) |
| iOS v285・Android v137 | `POST /pickerValue`(XCUITest ランナー)と `POST /pickerStep`(Android)を足し、DSL `setPickerValue` / MCP `ft_set_picker_value` でピッカーのホイールを値で合わせる(FD-2.5)。Android の `NumberPicker` を型 `pickerWheel`(値は中の EditText の文字)として木に出す |
| iOS v276・Android v126 | iOS: in-app ブリッジの `/hidekeyboard` が RN の焦点の欄(`RCTUITextField` / `RCTUITextView`)を resign で閉じる(FD-2.5)/ 手前の窓に覆われて落とした要素の数と枠を `SnapshotResponse.coveredByFrontWindow` で申告し、失敗文がその窓を名指す(FD-1.3)。Android: 入力接続の閉じた欄への `pressEnter` を `no-input-focus` で断る・押せるだけの要素への ref 付き `type` を焦点の接続へ打つ(FD-2.4) |
| Android v127 | `/scrollAction` が、端と申告した容器の内側の同じ列にその向きへ送れる一覧があればそちらを送る(`nestedSenderInColumn`。FD-2.3)。ホスト側の対は `nestedScrollableMoves` |
| iOS v269 | XCUITest ランナーの `GET /hittable` が、ref の代わりに `identifier`・`label`・`x`・`y`・`w`・`h` でも要素を引き当てる(inapp-boost モードの木の番号は in-app のもので ref では聞けない)。塗り順の無い iOS の木で、別のスクロール容器の押せる要素が中心に重なる対象だけ、撃つ前にこの照会をして `false` なら撃たずに断る(FD-1.4) |
| iOS v266・Android v125 | in-app ブリッジが UIKit と RN の塗り順 `z` を送る(FD-1.4)/ Android の ref なしの type / clear の前に焦点の欄を押すのを Flutter のアプリだけにする(ホストが要求の `focusTapWhenImeHidden` で渡す。不明は従来どおり押す) |
| — | Flutter の iOS の in-app で、直前の tap が叩いた欄をキーボードの下でも焦点のある欄として打つ(FD-2.4) |
| `519f468e` | Android の枠を指定した払いの終点をタッチの遊び(8dp × 密度)だけ延ばす(FD-2.3) |
| — | 縁をまたいだ行の寄せのドラッグを、押せる要素の上から始めない(FD-2.1。RN の iOS で寄せが行の押下になっていた) |
| iOS v220 | in-app ブリッジの `/tap` `/type` `/clear`(と ref 付きの `/doubleTap`)も、要求の `expect`(identifier・型)が自分の直近の `/snapshot` の控えと食い違えば、撃たずに 422 `stale-ref` で断る(XCUITest ランナーと同じ。`/press` は in-app では常に 501 で撃たない)。`expect` を送らない呼び手は従来どおり |
| Android v115 | `/tap` `/press` `/type` `/clear` の ref 付き要求の `expect`(identifier・型)が直近の `/snapshot` の控えと食い違えば、撃たずに 422 `stale-ref` で断る(エラー JSON に `reason` を載せる)。ホストの `AndroidDriver` は `tap` / `press` を座標で送るので、効くのは ref を送る `type` / `clearInput` |
| iOS v219 | 押さずに済ませるのはライブの焦点の欄が ref の欄のときだけ(控えだけでは決めない)・`clearInput` の後の `type` も押し直さない・消去の右端の押下は2周目の1回だけで、中心を押した直後なら 1 秒空ける |
| Android v114 | `pressEnter` の改行の判定を View/XML の複数行の欄にも同じ規則で当てる(複数行でも送信・次へ等のアクションを持つ欄はアクション)。IME の欄の情報は必要な塊を読んだところで読みを打ち切る(実機 Pixel 3a で 0.4〜1 秒 → 0.15〜0.3 秒) |
| iOS v440 | XCUITest ランナーの `type`(既定の置き換え)は、`/clear` が焦点を移した欄を、続く `/snapshot` の時点でキーボードがまだ画面に出ていなくても押し直さない。キーボードの出るのが遅い端末(実機 iPhone 13・かな)では、出る前の木を読むたびに欄をもう一度押し、CMP で編集メニューが残っていた(同じ端末の SwiftUI・Flutter・RN と、Simulator の CMP では出ていない) |
| iOS v218 | XCUITest ランナーの `type` / `clearInput` は、直前の読みで焦点があった欄を押し直さない・消去の右端の押下は2周目から。焦点のある欄を短い間隔で2回押すと編集メニュー(Paste / Select All)が出て画面に残っていた(CMP で再現・SwiftUI では出ない。証人: E2E の各 SUT のテキスト入力の `notExist(".menuItem")`。**inapp-boost モードでは編集メニューが in-app の木に載らないので、この行は出ていても緑 = 見張れるのは xcuitest モード(と Android)だけ**) |
| Android v113 | 複数行の欄の `pressEnter` を keyevent 66(改行)へ回す(Compose は IME の今の欄の inputType で複数行を見る)。`ACTION_IME_ENTER` が複数行の RN / Compose で何もせずに成功を返していた(証人: E2EX の `入力の種類` S0010 場面4) |
| — | React Native の XCUITest で、出てきたばかりのダイアログ・シートの中の要素を押す前だけ表示の切り替え(0.55 秒)を待つ(`PresentedOverlayTapWait`)。fade の最中の tap が捨てられていた |
| `9bbf17dd` | 入力系(`type` / `pressEnter` / `clearInput`)の 409 を、MCP・ライブ操作でも XCUITest へ回す(`DriverError.isTextInputFallback` / `isClearInputFallback`)。この表の「→ XCUITest へ」は DSL でしか成り立っておらず、**同じ構成の同じ操作が `ft_type`(`pressEnter: true` を含む) / `ft_clear_input` では落ちていた** |
| v117 | in-app のスクリーンショットは、自前描画(Compose / Flutter)で木が絵より先に進んでいる間は撮らない(`InAppRenderCatchUp`。findImage / imageIs / 分類器 / occlusion-guard が別の画面の画素を切り出していた) |
| — | チェック状態を見本画像から判定する CheckStateClassifier(Shirates Vision の移植。実行プロファイル `preferCheckStateClassifier`・既定 true) |
| v114 | チェック状態を value からも読む(Flutter・SwiftUI Toggle・RN・WebKit で `checkIsON` が落ちていた)。DOM 経路で `aria-checked`・`indeterminate` を読む |
| `e83c9ba2` | tap の直後の改行入り `type` は、XCUITest へ回す前に焦点を待つ |
| v113 `46c188f5` | `scrollFrame` 無しのスクロールを、in-app でも画面中央の下の容器に揃える |
| v112 `075ca1af` | Compose / Flutter の `scrollFrame` を in-app で送る。横の向きの修正。UIKit 系の領域指定で最大のビューへ落とさない |
| `8726f1ff` | Android の自前描画で、待つ間の読み直しだけキャッシュを迂回する |
| v110 `e9f90818` | in-app の activate の撃ち直しを自前描画に限る(整定待ちは全フレームワークで残す) |
| v102〜v103 | フレームワーク判定を `AppUIFrameworkQuery` / `UIFrameworkMarkers` に一本化(RN・SwiftUI・Android も判定) |

---

## FD-7 この文書を直すとき

- フレームワークで挙動が割れる変更を入れたら、該当節の表に1行足す(区分 A / B / C を必ず付ける)。
  **B を A に変えた**ときは、witness(赤になるシナリオ)を併記する
- 型・`#id` の実測値そのものは各 SUT の `docs/ui-contract.md` が正典。ここへは結論だけ写す
- 各節の冒頭の `確認環境:` の行に、最後に確かめたときの UI フレームワークとブリッジの版を書く。行を足す・直すたびに更新する
  (分からない項目は「未記録」。フレームワークの版を上げたら、この行が古い節から見直す)
- 利用者向けの書き方の指針(`#id` で指す・echo で確かめる等)は `docs/user-docs/` と
  `E2EAppCMP/docs/ui-contract.md` の全体規約が正典
