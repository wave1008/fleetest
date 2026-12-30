# home, back, appSwitcher, tapAppIcon, rotateTo, setAppearance, setTextSize, fold, unfold, hinge

[in English](navigation.md)

ホーム画面・戻る・アプリスイッチャー・ホーム画面のアイコン・画面回転・端末の外観と文字サイズ・折りたたみ端末の開閉など、OS レベルの操作です。

## 関数

| 関数 | 説明 |
|---|---|
| `home()` | ホーム画面へ移動します。 |
| `back(settle:)` | 前の画面へ戻ります(Android = 戻るキー / iOS = ナビゲーションバーの戻るボタン、無ければ左端エッジスワイプ)。 |
| `appSwitcher()` | アプリスイッチャーを開きます。ホームボタンのある iPhone(iPhone SE など)では、スイッチャーを開くためのハードウェアボタンの2度押しを送れません。そのため、失敗にはせず、このステップ以降を実行せずにシナリオを対象外(skipped)として記録します。 |
| `tapAppIcon(name?)` | ホーム画面のアプリアイコンを探してタップします。`name` はホーム画面のアイコンの下に出る名前と**完全一致**で照合します。省略時はアプリプロファイルのその OS の `appName`(`ios.appName` / `android.appName`)です。 |
| `rotateTo(.portrait, settle:)` / `rotateTo(.landscape, settle:)` | 画面をその向きへ回転します。値はこの2つだけです。シナリオに書かずに、すべてを横向きで実行するなら、[実行プロファイル](../project/run_profile_ja.md)の `orientation` を使います。 |
| `setAppearance(.light)` / `setAppearance(.dark)` | **端末の**外観を切り替えて読み返し、読み返した値が指定と違えば失敗します(既にその値なら成功)。シナリオの終わりに light へ戻ります。 |
| `setTextSize(.small / .default / .large / .extraLarge / .accessibility)` | **端末の**文字サイズを切り替えて読み返し、読み返した値が指定と違えば失敗します(既にその値なら成功)。シナリオの終わりに `.default` へ戻ります。 |
| `fold(waitSeconds:)` | 折りたたみ端末を折りたたんで外側の画面に切り替え、デバイスが切り替わったと報告するまで待ちます(上限は `waitSeconds` で、省略時は実行の既定タイムアウト)。切り替わらなければ失敗します。 |
| `unfold(waitSeconds:)` | 折りたたみ端末を開いて、内側の(大きい)画面に切り替えます。待ち方と失敗の条件は `fold` と同じです。 |
| `hinge(90)` | ヒンジ角を 0(閉じる)〜180(全開)で設定します。約 130 で、本のように半分開いた状態(ブック姿勢)になります。どちらの画面が出るかは確認しません。 |

## setTextSize の段階

名前ごとに、端末へ設定する値は次の表のとおりです。実際に文字がどれだけ大きく表示されるかはアプリ次第です。文字サイズの設定に追従しないアプリでは、見た目は変わりません。

| 名前 | iOS の段階(`devicectl` に渡す名前) | iOS の `UIContentSizeCategory`(アプリが受け取る値) | Android の `font_scale` |
|---|---|---|---|
| `.small` | `small` | `UICTContentSizeCategoryS` | 0.85 |
| `.default` | `large`(iOS の標準) | `UICTContentSizeCategoryL` | 1.0 |
| `.large` | `extra-large` | `UICTContentSizeCategoryXL` | 1.15 |
| `.extraLarge` | `extra-extra-extra-large` | `UICTContentSizeCategoryXXXL` | 1.3 |
| `.accessibility` | `accessibility-large`(「より大きな文字」も有効) | `UICTContentSizeCategoryAccessibilityL` | 2.0 |

## 例

```swift
launchApp()
tap("#settings")
back()                  // 前の画面へ戻る
home()
tapAppIcon()             // アプリプロファイルの名前でアイコンを探してタップ
appSwitcher()
rotateTo(.landscape)
rotateTo(.portrait)
setAppearance(.dark)    // ダークモード(シナリオの終わりに light へ戻る)
setTextSize(.extraLarge)
fold()                  // 折りたたみ端末のみ
unfold()
hinge(130)              // 半開きのブック姿勢(引数のラベルは書かない。hinge(degrees: 130) はコンパイルエラー)
```

## 注意点

- **iOS の inapp-boost モード(既定)と Android では、`home()`・`appSwitcher()`・`tapAppIcon()`・`openURL()`・`launchApp(url:)`・`back()` の後は、アプリを前面へ戻してから操作します。** iOS では、テスト対象のアプリが前面に無い間(ホーム画面・別のアプリ・アプリスイッチャーが出ている間)は、アプリの画面を読むステップや操作するステップ(`back()` を含む)は、
  通常の待ち時間の間、アプリが前面に戻るのを待ちます。戻らなければ、見えないアプリへ操作を送らずに失敗します。
  Android のツリーは前面の画面そのものなので、同じ扱いになるのは、要素が無いことで成功してしまう `notExist`・`countIs(0)`・`select`・条件の判定(`ifCanSelect` など)と、
  別のアプリに届いてしまうスクロールだけです。それ以外の読み取りや操作は、前面の画面に対して行われます(ホーム画面のアイコンを押したり読み取ったりすることもできます)。この理由で失敗したときの `failureKind` は `app-in-background`、アプリスイッチャーが開いている間は
  `system-ui-covered` です。`tapAppIcon()` か `launchApp()` で戻してください。
  `home()` 自体も、アプリが前面から外れたことを確認してから終わります(外れなければホームへの操作をやり直し、3回行っても前面のままなら失敗します)。
- **`back(settle:)` で確実に戻れるかどうかは、画面によります。** iOS では、システムのナビゲーションバーがある画面なら
  確実に戻れます。フレームワーク独自のナビゲーション(独自に描画したナビゲーションバーなど)を使う画面では、
  左端からのエッジスワイプで代用します。エッジスワイプで戻れるのは、interactive pop に対応している画面だけです。
  戻れない画面では `back(settle:)` を使わず、代わりにアプリ内の戻るボタンを `tap()` してください。
  Android では、ソフトキーボードが開いていると、1回目の `back(settle:)` ではキーボードが閉じるだけで、
  画面は戻りません(OS の仕様)。入力欄にフォーカスが残っている可能性があるときは2回呼んでください。
- **Android の `back()` は、アプリ内に戻れる画面が無いと、アプリから抜けます。** ブラウザの新しいタブ(履歴が無い)で `back()` を呼ぶと、
  タブが閉じるのではなく直前に使っていたアプリへ移ります。タブを閉じる検証では、タブの一覧にある閉じるボタンを使ってください。
- `back()` の前後で画面が変わらなかったときは、ステップに注記(`the tree is identical to the one before back …`)が付きます。アプリ独自のナビゲーションが
  システムの戻る操作を無視しているときに起こります。ステップは失敗しません(注記が付くだけです)。
  対処するには、アプリ自身の戻るボタンを `tap` するか、`back()` をもう一度呼びます。
- **`back()` の注記は他にもあります。** 宣言済みの割り込み(`irregularHandler`)やモーダルが手前にあって `back()` で画面が戻らなかったときは、注記にその名前も出ます。`back()` は宣言済みの割り込みを閉じないので、先に閉じてください。iOS で、戻るボタンが無いため `back()` が左端のスワイプで代用し、操作後の画面にある識別子の組が操作前と同じだったときは、ステップに注記 `back-stayed-on-screen` が付きます。スワイプが画面自身の中身に届いた可能性があるので、どの画面に着いたかを確認してください。失敗にはなりません。また、識別子が3個未満の画面では、別の画面と見分けられないので付きません。Android で、`back()` の後に前面のアプリがテスト対象のアプリでなくなったとき(アプリの最初の画面で戻るキーを押してランチャーへ抜けた場合など)は、注記 `back-left-app` が付きます。これも失敗にはなりませんが、続くステップは、そのとき前面にあるものに対して実行されます。シナリオを続けるなら `launchApp()` か `tapAppIcon()` でアプリを前面に戻してください。続くステップが「別の窓がアプリの手前にある」という警告つきで失敗したときは、直前の `back()` でアプリから抜けたことがログに添えられます。iOS で、メニューやポップアップが手前にあり、`back()` がそれを閉じただけ(画面の他の部分の識別子は同じ)のときは、注記 `back-closed-layer` が付きます。メニューなどの層が閉じただけで、画面は戻っていない可能性があります。もう一度 `back()` を呼ぶ前に画面を確認してください。既定のモード(inapp-boost)では、画面の他の部分を隠していたメニューやシートが閉じ、アプリの UIKit のナビゲーションスタック(2段以上)が1段も戻っていないとアプリが申告したときにも、同じ注記が付きます。Compose Multiplatform と Flutter の画面、xcuitest モードの実行では、この申告が得られないので付きません。`back()` の後に画面を読んだ時点で、層がまだ閉じている途中だったときも付きません(SwiftUI のメニューは閉じるのに1秒ほどかかります)。戻るボタンが無く、どの高さで左端からスワイプしても押せる要素に掛かってしまうときは、`back()` は画面の真ん中の高さでスワイプし、注記 `back-crossed-tappables` が付きます。ただし、`back()` の前後で画面が同じだったときは、代わりに `back-ineffective`(iOS は `back-stayed-on-screen`)が付きます。どちらも失敗にはなりません。画面に戻る操作が無いと、スワイプが押せる要素を押している可能性があります。どの画面に着いたかを確認し、画面自身に戻る操作があれば `tap` してください。既定のモード(inapp-boost)の iOS で、戻るボタンが無く、アプリが「この画面には戻るジェスチャが無い」と申告した画面(最初の画面)では、`back()` はスワイプせず、注記 `back-no-gesture` が付きます(失敗にはなりません。画面の何にも触れていません)。最初の画面にいるとアプリが申告していて、要素ツリーに残っている戻るボタンが閉じたばかりの画面のものだったときも同じで、そのボタンは押しません。Flutter の画面と xcuitest モードの実行では、この申告が得られないので、上のとおりスワイプします。Android で、ソフトキーボードが出ていて、`back()` がそれを閉じただけ(画面はそのまま)のときは、注記 `back-closed-keyboard` が付きます。画面を戻すには、もう一度 `back()` を呼んでください。
- **`tapAppIcon` の探索順**: まず現在の画面を探し、見つからなければ、Android ではアプリドロワーを
  開いて `flickCenterToTop` で最大8回スクロールし、iOS では `flickRightToLeft` で最大5ページ先まで送ります
  (2回続けて画面が変わらなければ打ち切ります)。iOS で、ホームのページにアイコンが無いとき(App ライブラリにだけ入っている
  アプリ)は、最後のページの先にある App ライブラリで検索欄を押し、名前順の一覧から開きます(一覧は行が見えるまでスクロールします)。iOS は、アプリの名前を欠いたまま一覧の行を描くことがあります。一覧に名前の無い行があるときは、App ライブラリの見えているカテゴリのフォルダも順に開いて探します。最後まで見つからなければ `"App icon not found.(name)"` で
  失敗します。アイコンは、位置が連続2回の画面読み取りで同じになってからタップします(ドロワーやページが
  動いている間は、タップが反応しないことがあるため)。アイコンがテスト対象のアプリのものなら、その後アプリが前面に
  来るまで待ち、来なければ(再試行せずに)失敗します。
- **iOS の `tapAppIcon` は、ホーム画面の手前にシステムアラートが出ていると、その名前を示して失敗します。** アラートが出ている間は、ツリーにアラートの中の要素しか含まれないので、アイコンは見つかりません。そのため、アイコンがツリーに無く、アラートが手前に出ているときは、ページを送り続けずに失敗します(`App icon not found.(name) — … is in front of the home screen, so the icons are not in the element list and the search was not run`)。シナリオの中でアラートのボタンを押すか、アラートが出るステップの前に [`iosAlertHandler`](./ios_alert_handler_ja.md) を登録してください。
- **`tapAppIcon` は、ホーム画面のツリーが表示中の画面と一致しないときは実行しません。** iPhone Duo の Simulator と Xcode 27.2 RC の組み合わせで、内側の画面の配置がツリーに混ざる事象を確認しています。内蔵画面が2枚ある Simulator では、ツリーの画面の大きさを表示中の画面と照合し、違っていれば `the home screen tree reports a … screen but the shown display is …` で失敗します。ツリー上でアイコンの中心が画面の外にあるときは、画面の待ち時間まで読み直し、直らなければ `the home screen reports the icon outside the screen …` で失敗します(アイコンに当たらない位置をタップすることはありません)。
- **Android の `tapAppIcon` は、中心が覆われたアイコンや枠が切れたアイコンを押さず、ホーム画面を離れたかも確認します。** 名前が一致する要素のうち、中心が別の要素(ランチャーの検索バーなど)の下に無く、枠がリストの縁で切れていないものだけを押します。そのため、同名のアイコンが重複して出ても、見えているほうを押します。条件を満たすものが無ければドロワーをスクロールして探し続け、最後まで無ければ、別の物は押さずに `App icon not found.(name) (an icon with this name was on screen but its centre was covered …, so it was not tapped)` で失敗します。テスト対象以外のアプリでは、画面待ちの上限まで、ランチャーが前面から外れるのを待ち、外れなければ `the home screen (<package>) stayed in the foreground … the tap did not start another app` で失敗します(iOS では固定で 1.5 秒待ちます)。
- **`terminateApp()`・`removeApp()`・`clearAppData()` で止めた後(アプリが動いていないとき)の iOS の扱い**: アプリが動いているかを確認できるのは Simulator だけです。実機では確認できないので、止めた後に、アプリを起動する可能性のある操作を挟んでいないときだけ次の扱いになります。止めた後は `launchApp()` で起動するのが確実です。`back()` は、実行せずに失敗します(`back()` を実行するとアプリが起動してしまいますが、人は動いていないアプリで「戻る」操作はできないためです)。`launchApp()` か `tapAppIcon()` で起動してください。inapp-boost モードの `tapAppIcon()` は、アイコンを見つけた後、押す代わりにアプリを起動し、ステップに注記(`the app was not running, so after finding its icon this launched the app …`)が付きます。アイコンから起動したアプリには inapp-boost モードの操作に必要な部品が読み込まれず、後の手順がすべて届かなくなるためです。アプリが背面で動いているだけなら、アイコンを押します。inapp-boost モードでは、他の操作も、止めたアプリを起動せずに `The app under test (…) is not running — this scenario stopped it — so this step was not sent` で失敗します。
- **`rotateTo` が保証するのはアプリの UI の向き**であって、実機の傾きではありません。
  シナリオで取得する frame はアプリ座標系で、iOS / Android のどの UI フレームワークでも同じ意味に
  なります。値は `.portrait` / `.landscape` の2つだけです(左右の区別はありません)。
- `rotateTo` は向きが実際に変わるまで待ってから、次のステップへ進みます。
- **iOS の `rotateTo` は、アプリが止まっている間やホーム画面が前面にある間(`home()` や `terminateApp()` の後)も失敗しません。** アプリが止まっていても背面にあっても、人は端末を回転できるので、端末の向きだけを変えます(背面のアプリを前面へ戻しません)。このとき、アプリの画面が向きに追従したかは確認しないので、ステップに注記(`the device was rotated, but the app under test was not in the foreground, so whether its UI followed the rotation was not checked`)が付きます。アプリを起動してから向きを確認したいときは、`launchApp()` の後に `rotateTo` を書きます。
- **回転を使ったシナリオは終了時に元の向きへ自動で戻ります**(Android は自動回転の設定も
  戻します)。Android のシナリオが時間切れなどで途中で止められたときも、自動回転の設定を次のシナリオの前か run の終わりに戻します。
- **アプリがその向きを許可していないと回転しません**(iOS の
  `UISupportedInterfaceOrientations`、Android の `screenOrientation`)。
  Android では、前面のアプリがその向きを禁止していれば待たずに失敗し、理由としてアプリの宣言を示します。
- このコマンドで回転している間、Android では自動回転をオフにします(オフにしないと向きが保持されません)。
- **`settle: false`** を渡すと、このコマンドの操作後の「画面が落ち着くまでの待ち」を省きます(次のステップは動いている最中の画面を見ることがあります)。詳細は [tap](./tap_ja.md) を参照してください。
- **`setAppearance` / `setTextSize` は端末全体の設定を変え、各シナリオの終わりに元へ戻ります。** 各シナリオの終わりに、fleetest が端末をライト・標準の文字サイズ(`.default`)へ戻します(戻せなければ実行ログに警告を出します)。`@RunInOrder` のクラスのテストの間は戻さず、次のテストの開始時に実行プロファイルの値へ合わせます。全シナリオをダークモードや大きい文字で実行するなら、代わりに[実行プロファイル](../project/run_profile_ja.md)の `appearance` / `textSize` を使います。
- **`beforeRun()` / `afterRun()` / `setUpDevice()` / `tearDownDevice()` / `beforeAll()` / `afterAll()` の中では使えません。** 各シナリオの後に基準の状態(ライト・標準の文字サイズ)へ戻すので、そこで変えても最初のテストにしか反映されません。ステップはその旨のメッセージで失敗します。run 全体に反映するなら実行プロファイルの `appearance` / `textSize` を使います。dry-run では端末を変えません。
- **`beforeEach()` / `afterEach()` の中では使えます。** テストごとに実行されるので、クラスの全テストに反映されます。
- **画面が作り直されることがあります(多くは Android)。** アプリが `configChanges` に `uiMode`(`setAppearance`)や `fontScale`(`setTextSize`)を宣言していないと、表示中の Activity が破棄されて作り直され、メモリにだけ保持している状態は失われます。シナリオの終わりに戻すときも同じです。画面の状態を保存しないアプリは、そのとき最初の画面に戻ります。外観や文字サイズは、シナリオの最初(目的の画面へ移る前)に変えるか、変えた後にアプリを起動し直して目的の画面を開き直してください。**この現象は Android に限りません。** React Native の iOS(iPad)でも、`setAppearance` / `setTextSize` の後にアプリがホームへ戻ったことがあります(観測1件)。OS・フレームワークを問わず、目的の画面へ移った後に変えた場合は、続けて `launchApp()` で開き直してください。
- **MCP(`ft_run_scenario`)での確認では、アプリに外観の設定が届かない状態になっても回復しません。** `profile` を渡さないと xcuitest モードで実行され、端末は dark なのにアプリが light のままという Simulator の状態を検出しません。`profile` を渡すとプロファイルのモードで実行され、inapp-boost モードならステップが `display-not-applied` で失敗しますが、Simulator の回復は行いません。本番の run(`inapp-boost`)は検出して回復します(次の項目)。
- **ステップが確認するのは端末の設定値で、アプリの表示ではありません。** 配色を外観に追従させないアプリは、ダークにすると背景だけ暗くなって文字が読めなくなり、テキストの可視性検証がステップを失敗にします(正しい失敗です。アプリの配色を確認してください)。
- **iOS の `inapp-boost` モードでは、アプリが設定を受け取ったかも確認します。** `launchApp()` / `restartApp()` の直後と `setAppearance` / `setTextSize` の後に、アプリが受け取っている外観と文字サイズを in-app ブリッジに問い合わせ、一致するまで最大 5 秒待ちます。一致しなければそのステップは `failureKind=display-not-applied` で失敗し、次のシナリオの前にその Simulator の SpringBoard を再起動します(動いていたアプリと XCUITest ブリッジも一緒に再起動します)。再起動したことは実行ログに残ります。`fleetest run` では、失敗したシナリオの結果を破棄して1回だけ再実行します(同じ Simulator で再実行する場合は、再起動の後になります)。再実行しても設定が届かなければ、失敗のまま残ります。実機の iPhone は再起動せず、ステップが失敗するだけです。`xcuitest` モードと Android では、端末の設定値だけを確認します。
- **文字サイズの名前は各 OS の段階に対応します(表は上の「setTextSize の段階」)。** iOS: `.small` = `small`・`.default` = `large`(iOS の標準)・`.large` = `extra-large`・`.extraLarge` = `extra-extra-extra-large`・`.accessibility` = `accessibility-large`(「より大きな文字」も有効にし、シナリオの終わりに元の値へ戻します)。Android: `font_scale` は 0.85 / 1.0 / 1.15 / 1.3 / 2.0 です。Android 14 以降は OS が文字を非線形に拡大するので、見た目の大きさの比は倍率と一致しません。確認した環境は iPhone の実機(iOS 26.6.2)・iOS 27.2 の Simulator・Android の Emulator と実機です。
- **`fold` / `unfold` / `hinge` には折りたたみ端末が必要です。**
  - iOS: iPhone Duo の **Simulator**(Xcode 27.2 以降)。XCUITest ブリッジ経由で送るので、どちらの iOS モードでも使えます。
  - Android: 折りたたみの **Emulator**(ヒンジセンサー付きの AVD。Pixel 9 Pro Fold など)。
  - iOS の実機には開閉の操作を送れず、状態も読み取れないので、そのシナリオを対象外(skipped)として記録します(理由は `fold / unfold / hinge cannot drive a physical iPhone (fold it by hand); they run on the iPhone Duo simulator`)。
  - Android の実機は、折りたためない機種なら、次の項目のとおり対象外になります。折りたたみの機種なら、非対応なので手で畳むように促すメッセージでステップが失敗します。
- **折りたためないデバイスでは、失敗にはせず、このステップ以降を実行せずにシナリオを対象外(skipped)として記録します**(ホームボタンのある iPhone での `appSwitcher()` と同じ扱い)。理由は `fold / unfold / hinge need a foldable device (the iPhone Duo simulator or a foldable Android Emulator)` です。`setUpDevice()` の中で対象外になったときは、同じデバイスで実行される同じクラスの残りのテストも、同じ理由で対象外になります。
- **対象外になったシナリオは、同じ run のまだ試していないデバイスで再実行されます。** シナリオが対象外になっても(折りたためないデバイスでの `fold()`・ホームボタンのある iPhone での `appSwitcher()`)、その結果はすぐには確定しません。同じ run の同じ OS のデバイス(同じマシンの別のデバイスか別のマシンのデバイス)のうち、まだ試していないもので再実行されます。対象外(skipped)として記録されるのは、その OS のすべてのデバイスで試して対象外だった場合と、その run に同じ OS の他のデバイスが最初から無かった場合だけです。試していないデバイスが run から外れた(合流できなかった・離脱した)ときは、何も実行しないまま成功扱いにはせず、**失敗**(`not run: …`)として記録します。1台のデバイスで実行するクラス(`@RunInOrder` / `@RunOnSingleDevice`)は別のデバイスでは再実行せず、`@RunOnSingleMachine` は同じマシンの中だけで再実行します。破棄した試行は、run の再実行の一覧に表示されます。
- **`beforeAll()` の中では、対象外にならず失敗します。** `beforeAll()` は run に1回、そのクラスの最初のシナリオを受け取ったデバイスで実行され、別のデバイスでは再実行されないためです。`fold()` / `unfold()` / `appSwitcher()` のようにデバイスで結果が変わる準備は `setUpDevice()` に書きます(デバイスごとに実行され、対象外なら、そのデバイスで実行する同じクラスのシナリオが対象外になります)。
- **折りたたみ状態はシナリオ終了時に自動で元へ戻ります**(`rotateTo` の向きと同じ)。戻すのはシナリオで最初に `fold` / `unfold` / `hinge` を呼ぶ前の状態です。
- **`fold()` / `unfold()` は、既にその状態のときに呼んでも失敗しません。** 呼ぶ前に状態を読み取り、同じ状態でもそのまま開閉の信号を送ります。その状態になっていることを確認できれば成功です。
- **`setUpDevice()` で `unfold()` した状態は、クラスの2本目以降のテストには残りません。** `setUpDevice()` は、デバイスで最初に実行されるテストのプロセスの中で実行されます。シナリオの終わりには開閉状態を元へ戻すので、最初のテストが終わると元の状態に戻ります(2本目以降は元の状態で始まります)。全テストを開いた画面で始めるなら `beforeEach()` に `unfold()` を書きます。
- **Android の折りたたみ端末では、閉じるとアプリの上にロック画面(「上にスワイプで続行」)が出ます。** `fold()` は、ロック画面を解除してアプリを外側の画面に出してから次へ進みます(画面ロックの解除と同じ操作です。PIN やパターンのロックは解除できません)。
- **`hinge` はどちらの画面が出るかを確認しません。** iPhone Duo の Simulator では、画面が切り替わる角度が直前の状態に依存します(実測では、開く方向は 120° と 150° の間、閉じる方向は 20° と 10° の間で切り替わりました)。折りたたみの Android Emulator では、姿勢が角度の範囲で決まります(Pixel 9 Pro Fold の AVD: 0〜30 が閉じ・30〜150 が半開き・150〜180 が開き)。特定の画面が必要なシナリオは `fold()` / `unfold()` を使ってください。
- **iOS の仕組み**: Simulator を畳む公開 API は Apple にありません。fleetest は Xcode の DeviceHub と同じ非公開のヒンジイベントを送ります。将来の Xcode では受け付けられなくなる可能性があります。`fold` / `unfold` は切り替わったことを確認するので、その場合も誤って成功にはならず、失敗になります。
- **iPhone Duo の Simulator では、開くとクラッシュが続くことがあります**: `unfold()` の後に、Simulator のホーム画面(SpringBoard)とキーボードのプロセスが、十数秒おきにクラッシュと再起動を繰り返すことがあります(iOS 27.2 の Simulator の不具合)。再起動している間は、アプリが背面に回り、キーボードも消えます。その間のステップは、本来の表示がそろっていない画面に対して実行されます(例: キーボードが無いので、`hideKeyboard()` が何もせずに成功します)。クラッシュが起きたシナリオのレポートには、クラッシュの回数・時刻・報告ファイルが記載されます。開いた画面で検証するときは、操作の後に `keyboardIsNotShown()` などで結果を確認してください。クラッシュが続いて Simulator が応答しなくなったときは、その Simulator を停止し、残りのデバイスで run を続けます(停止した Simulator は次の run で起動し直します)。

### Link
- [index](../../index_ja.md)
