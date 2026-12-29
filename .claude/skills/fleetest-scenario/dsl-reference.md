# fleetest シナリオの DSL リファレンス

fleetest-scenario スキル(SKILL.md)のステップ3「シナリオ .swift を書く」の直前に読む。正典は DS-10(記述: `docs/design/dsl-syntax.md` / 実行: `docs/design/dsl-execution.md`)。

### 構造

- `@TestClass` クラス → `@Test("説明")` メソッド(ID は `S0010` 形式)→ `scenario { }`
  → `scene(n, "題")` → **condition / action / expectation**(CAE)の3層。
  - `condition` = 前提(通常 `launchApp()`)、`action` = 操作、`expectation` = 検証。
  - チェーンで書く: `condition { … }.action { … }.expectation { … }`。不要な層は省略可。
- コマンドは**同期・非 throw のモジュールレベル関数**。`try`/`await`/`{ it in }` 不要。カレント
  コンテキストを暗黙参照する。
- 失敗セマンティクス: コマンド NG → **シナリオ中断**(以降のステップは scene を跨いですべてスキップ。
  throw しない。`afterEach` だけは失敗後でも実行される)。
- `@Deleted("理由")` をクラス/メソッドに付けると論理削除(一括実行から除外・完全一致 ID でのみ実行可)。
- `@Draft("理由")` は実装中(未完成)マーク。除外・実行可否の規則は `@Deleted` と同じで、意味だけが違う
  (Deleted=もう使わない / Draft=これから使う)。`fleetest draft-from-testbase` の生成物にはこちらが付く。

### コマンド

| 分類 | コマンド |
|---|---|
| タップ/入力 | `tap(sel, waitSeconds:)` / `tap(sel, holdSeconds:)`(長押し)/ **入力は `type(sel, text)` で書く**(探す・焦点を立てる・打つ・読み返すまで1ステップ。前に `tap(sel)` や `select(sel)` を置く `tap(sel); type(text)` / `tap(sel).type(text)` / `select(sel).type(text)` はステップが増えるだけなので生成しない)/ `type(text)`(フォーカス中の欄へ。セレクタで指せない欄だけ)/ `select(sel)`(掴むだけ。**掴めなければ空要素**を返し失敗しない)/ `lastElement`(直前に掴んだ要素。**値は掴んだ時点の凍結値**なので、掴んだ直後に読むときだけ使う。離れた場所で使うなら `let e = select(…)` で受ける) |
| スワイプ/スクロール | `swipe(.up/.down/.left/.right)`(**指の動き**。生のジェスチャ)/ 以下は**コンテンツ基準**(`.down` = 下に読み進める): `scrollTo(sel, direction:, scrollFrame:, maxSwipes:)`(`scrollFrame:` = 送る容器のセレクタ。画面にスクロール領域が複数あるとき・横の列を送るとき) / `scrollDown(repeat:)` `scrollUp` `scrollRight` `scrollLeft` / `scrollToBottom(maxSwipes:)` `scrollToTop` `scrollToRightEdge` `scrollToLeftEdge` / `flickCenterToTop/Bottom/Left/Right` `flickLeftToRight/RightToLeft` `flickBottomToTop/TopToBottom`(画面基点・8種。速い1ストロークの生ジェスチャ。**8種とも `scrollFrame:` を取る** = 容器の中で撃つなら `flickBottomToTop(scrollFrame: "#list")`) / `swipeElementToElement(from, to)`(要素間のドラッグ。**`from` と `to` は位置引数**で、`swipeElementToElement("#a", "#b")`。`from:`/`to:` のラベルは書かない。あとは名前付き `durationSeconds:` `waitSeconds:`。終点はヒール対象外) |
| スクロールしながら探す | `tap(sel, scroll: .down)` / `exist(sel, scroll: .down)`(**`tapWithScrollDown` のような関数名の別名は無い** = スクロールの指定は `scroll:` だけ)/ ブロックで囲む `withScrollDown { … }` と、打ち消し: 1コマンドだけなら `scroll: .noScroll`(`exist(sel, scroll: .noScroll)`)・ブロックなら `withoutScroll { … }`。**画像系(`findImage` / `existImage`)は別名が無く `scroll:` だけ** |
| 検証 | セレクタを取るのは `exist(sel)` / `notExist(sel)` / `countIs(sel, 個数)` だけ。`screenLooksLike(説明文)` は FM の見た目照合で、アサーションに数えない・MCP の既定では飛ぶ。**要素の属性検証は「掴んでから」書く**: `select(sel).enabledIsTrue()` / `.enabledIsFalse()` / `.checkIsON()` / `.checkIsOFF()` / `.idIs("…")` / `.imageIs("[ラベル]")`(要素の画像の分類。**プロジェクトの `vision/classifiers/DefaultClassifier/` に見本画像があるときだけ**書く = 無ければ必ず失敗する。見本は `ft_capture_element`(MCP)か `fleetest vision capture` で端末から採り、`fleetest vision check` で点検する)。`verify("説明") { … }` は複数アサーションを1ステップに集約(ブロック内0個なら inconclusive = passed でも failed でもない・シナリオは続行) |
| テキスト・値の検証 | **セレクタは取らない**(対象は直前に掴んだ要素)。`select(sel).textIs("期待値")` と書くか、`select(sel)` の次の行に `textIs("期待値")` を書く(**同義**。`lastElement.textIs(…)` も同じ)。種類は `textIs` `textContains` `textStartsWith` `textEndsWith` `textMatches`(正規表現)`textMatchesDateFormat` `textIsEmpty` `textIsNotEmpty` と、**それぞれの否定** `textIsNot` `textContainsNot` … / `value…` も同名で一式。**これらに `scroll:` は無い**(静止画面の検証用。画面外は先に `scrollTo`) |
| 画面に依らない値の検証 | `thisIs` `thisIsNot` `thisIsTrue` `thisContains` `thisMatchesDateFormat` `thisIsGreaterThan` …(API 応答・計算結果に直接生える。失敗は1ステップとして記録される) |
| アプリ制御 | `launchApp(bundleID?)` / `restartApp()` / `terminateApp()` / `home()` / `appSwitcher()` / `installApp(path?)` / `removeApp(id?)` / `clearAppData(id?)`(データと権限を消す。iOS 実機は入れ直し)/ `appIs(id, waitSeconds:)` / `tapAppIcon(name?)`(ホーム画面のアイコンをタップ。省略時はプロファイルの appName) / `setAppearance(.dark)` / `setTextSize(.extraLarge)`(**端末全体**の外観・文字サイズを変える。シナリオの終わりにツールが light / `.default` へ戻す。フック(`beforeAll` 等)の中では使えない。run 全体に効かせるなら実行プロファイルの `appearance` / `textSize`。Android は画面が作り直されうる) |
| 待機/分岐 | `wait(秒)` / `waitForDisplay(sel, waitSeconds:)`(表示まで待つ。スクロールしない)/ `waitForClose(sel, waitSeconds:)`(消えるまで待つ。スクロールしない)/ `ifCanSelect(sel, waitSeconds:) { … }.ifElse { … }` / `ios { }` / `android { }` / `procedure("名") { try … }`(同期・throws。`await` は書けない) |
| 反復 | `repeatWhileCanSelect(sel, maxLoopCount: n, waitSeconds: 秒) { … }`(解決できる限り繰り返す。上限到達は失敗にしない。`waitSeconds:` は各周で対象を探す待ち・既定0)/ `doUntilTrue("名", waitSeconds:) { 条件 }`(**アプリ・外部の状態待ち専用**。要素の出現待ちは各コマンドの `waitSeconds:`) |
| 割り込み | `irregularHandler("#promo_modal", dismiss: "#btn_close")` を beforeEach で宣言すると、出るか不定の**アプリ内メッセージ**を出た時点で自動的に閉じる。**iOS の OS アラート(権限・ATT・「"◯◯"で開きますか?」)は別プロセスで木に載らないので `irregularHandler` では閉じない** —— `iosAlertHandler(alert: "*写真*", button: "許可しない")` を beforeEach で予告する(`alert:` は必須。同じタイトルにボタン違いで複数登録してよく、出ているアラートのボタンに合うものが押される。宣言なしで自動で閉じるのは `openURL` の初回確認だけ)。**そのモーダル自体を検証・操作したい区間**では `suppressHandler { … }`(1つの CAE ブロックの内側)か `disableHandler()` … `enableHandler()`(**CAE を跨ぐとき**)で自動クローズを止める |
| まとまり | `procedure("ログインする") { … }`(中のステップを畳み、名前の1行で出る。`group` は廃止) |
| サーバーの応答の差し替え | `stub("GET /api/v1/orders", status: 500)` / `body: #"{…}"#` / `delaySeconds: 5` / `times: 1` / `disconnect: true`・本物の応答の加工 `stub("GET /api/v1/items/*") { request in var response = request.forward(); response.json["stock"] = 0; return response }`・`clearStubs()`(compose.yaml のサービスに `x-fleetest-stub: true` が必要。リクエストが出る操作より前に書く。失敗の後の再試行は `clearStubs()` してから。Simulator と Emulator だけ。JSON の無い項目を読む・無い項目へ代入するのは失敗で、足すのは `add("key", 値)`。詳細: `docs/user-docs/reference/commands/stub_ja.md`) |
| 状態を持つ代役のサーバー | `let shop = fake("/api/v1/cart*", state: Shop()) { f in f.on("POST /api/v1/cart") { request, state in …; return .status(204) } }`(範囲のリクエストは本物へ流れない。範囲で `f.on` の無いリクエストは 501 でシナリオの失敗。応答は `.json(…)` / `.text(…)` / `.status(…)` / `.disconnect`。`shop.state` で検証・`shop.update { $0.… }` で変更。WebSocket は `f.onConnect("/ws") { request, state in [.json(…)] }` と `f.onMessage("/ws") { message, state in [.text(…)] }`(送らないなら `[]`)で応え、シナリオからは `chat.send(.json(…))` で送る。複数の CAE ブロックで使うなら `condition` の前で宣言する。ブロックの中で DSL のコマンドは使えない。詳細: `docs/user-docs/reference/commands/fake_ja.md`) |
| 届いたリクエストの検証 | `recordRequests()`(`stub` / `fake` を使うなら不要)→ 操作 → 画面で結果を確認 → `let orders = receivedRequests("POST /api/v1/orders")`・`orders.count.thisIs(1)`・`orders.last.json["quantity"].int.thisIs(2)`(`first` / `last` は Optional でなく、0件で読むと失敗。詳細: `docs/user-docs/reference/commands/received_requests_ja.md`) |
| テストデータ・外部 API | `account("[user1].password")` / `data("[order1].item")`(値は `TestProjects/<proj>/dataset/accounts.json`・`data.json` に `{ "[user1]": { "id": "…", "password": "…" } }` の形で置き、その Mac の `~/.config/fleetest/dataset/<proj>/` の同名ファイルが属性単位で上書きする。dry-run はキーをそのまま返す)/ `dataFile("csv/users.csv")`(キーと値で表せない CSV・JSON・画像の `URL`。置き場は同じ `dataset/`・マシン側はファイル単位で差し替え)/ `addMedia("photo.png")`(データセットのフォルダの画像 jpg/jpeg/png/heic/gif・動画 mp4/mov を写真ライブラリへ入れる。iOS Simulator と Android だけ・iOS 実機は失敗・入れたものを消すコマンドは無い)/ `httpRequest(url, method:, headers:, body:, waitSeconds:)`(テストデータを API で準備する。応答の `status` / `text` / `json` を `thisIs` で検証。localhost へはそのまま届く・外部の宛先はその Mac の `sandbox.allowedDomains` に載っているものだけ) |
| 記録 | `screenshot(filename?)`(ファイル名はラベル無し)(現在の画面を撮り、このステップ直後にレポートへ埋め込む) |
| 前後処理 | テストクラスに `func beforeEach()` / `func afterEach()`(引数なし)を書くと各 `@Test` の前後で自動実行 |
| run 全体の準備・片付け | `import FTDSL` を書いた上で(無いと `unknown attribute 'RunHooks'`)`@RunHooks` を付けたクラス(プロジェクトに1つ・`@TestClass` と別)に `func beforeRun()` / `func afterRun()`(どちらか片方だけでもよい・書かなかった段は何もしない)を書くと、1回の run で1回だけ、どのシナリオより前(`beforeRun`)・全マシンの仕事の後(`afterRun`。テストが失敗した run でも走る・中断や異常終了では走らない)に走る。fleetest を起動したマシンで走る。**デバイスのコマンドと compose.yaml のサーバーは使えない**(run メモ・`httpRequest`(宛先は `allowedDomains` に要る。`status` を確かめる)・`data()` / `account()`・値の検証 `thisIs` 等だけ)。引数なし・非 async・非 throws。`beforeRun` と `afterRun` は別プロセスで、クラスの `var` では値を渡せない(run メモを使う)。デバッグ実行・プロファイルなしの run・dry-run では走らない。`run-setup.sh` の後に `beforeRun`・`afterRun` の後に `run-teardown.sh`(1台の run)。`beforeRun` の失敗は run を止める。`--fleet` では使えない。**run で使った値を最後に記録へ残すなら `afterRun` で `readRunMemo("キー")` を呼ぶだけ**(読んだ値がステップの行 `readRunMemo "キー" → "値"` としてログとレポートに残る。記録のためだけの値の検証は要らない)。run メモは run ごとに空から始まる(前の run の値は残らない)。**`beforeRun()` が走らない実行では、そこで書くはずのキーの `readRunMemo` は `""` を返す**(失敗にならない)ので、読んだ直後に `readRunMemo("token").thisIsNotEmpty()` で確かめる。`beforeAll()` から run メモへ書く値は、マシンをまたぐ run で別のマシンの `beforeAll()` に上書きされうるので、アプリやそのマシンが作る値は `@RunOnSingleMachine` のクラスだけで渡し、run 全体の値は `beforeRun()` に置く |

- **要素が見つからなければ失敗**(シナリオ中断)。**唯一の例外は `select`**(空要素を返す。`.isEmpty` で分岐。ただし Android と iOS の inapp-boost モードでアプリが前面に無い間と、画面を読めない・探索できない(`scrollFrame:` が引けない・スワイプできる余地が無い)ときは失敗する)。
  「出るか不定」を表す引数は無いので、アプリ内メッセージは `irregularHandler`、その場限りの分岐は
  `ifCanSelect(sel) { … }` で書く。`waitSeconds:` = ロケータ再試行の上限秒(0=即諦め)で、
  `ifCanSelect` / `select` の空振り短縮に使う。省略時の待ちは3値: 操作(`tap` / `type` / `clearInput`)は約0.7秒・`select` / `exist` / `textIs` 系は
  実行プロファイルの `defaultTimeout`(既定5秒)・`ifCanSelect` / `repeatWhileCanSelect` は0。
- **`wait(秒)` は原則不要**。`tap` はロケータ解決を約0.7秒(`waitSeconds:` でその秒数)まで再試行し、
  `exist`/`textIs`/`valueIs` は既定タイムアウト(5秒・実行プロファイルの `defaultTimeout`。`--set defaultTimeout=N` で1回だけ上書き)まで
  ポーリング再判定する。要素の**出現待ち**はこれらが暗黙にこなすので、遷移後の `exist` 直前などに
  `wait` を入れても冗長。待ちが足りなければ `exist(sel, waitSeconds:)` / `tap(sel, waitSeconds:)` を上げる。
- **`ifCanSelect` だけは既定で即時判定**(`waitSeconds:0`)。遷移直後に分岐条件を待ちたいときは
  先行 `wait` ではなく `ifCanSelect(sel, waitSeconds:)` を使う(解決できたら即進む)。
- **速く回る書き方**(同じことを書けるときの選び方。DR-336。E2E-Android(View・Emulator)と E2E-iOS(SwiftUI・Simulator・inapp-boost)で
  各5回測った。Bench/measurements.md):
  - **`type(sel, text)` の前に `tap(sel)` を置かない** —— `type` は打つ前に自分で欄をタップする。`tap` を挟むと1か所あたり約400〜460ms 増える
    (E2E の5つの SUT で、Android でも先の `tap` 無しで通った)
  - **`tap` / `type` の前に `exist(sel)` を置かない** —— 見つからなければ `tap` 自体が失敗する。`exist` を挟むと1回あたり Android で約220ms・iOS で約330ms
    増える。出るまで時間がかかる要素なら `tap(sel, waitSeconds:)` を上げる
  - **出るか不定のアプリ内メッセージは、操作ごとの `ifCanSelect` でなく `irregularHandler` の宣言で閉じる** —— 出ていないときの費用は
    `ifCanSelect` が1回あたり約60〜80ms、`irregularHandler` はほぼ0
  - **速さに差が出ない組は、ステップの少ない方で書く**: 書き換えは `type(sel, text)`(既定が置き換え。`clearInput(sel)` + `type(sel, text)` にしない。足すときだけ `replace: false`。欄が空と読めた回は消去を省く = 実行プロファイルの `fastReplace`。1手だけ必ず消すなら `fastReplace: false`)/
    画面外の要素を押すのは `tap(sel, scroll: .down)`(`scrollTo(sel)` + `tap(sel)` にしない)/ 起動し直しは `restartApp()`
    (`terminateApp()` + `launchApp()` にしない)。3組とも測って差は1〜3%。**下端で続きを読み込む一覧**(下端まで送ると「読み込み中」等が出て行が足される)を
    探すときだけ `tap(sel, waitSeconds: 5, scroll: .down)` のように `waitSeconds:` を書く(書かないと、送って端に着いた時点で待たずに失敗する。
    作成中に下端まで送った画面で見分ける)。画面を開いた直後の読み込み中は、書かなくても既定で待つ(DR-291)
  - ここに無い組は、推測で速いと決めない(測っていない組もステップの少ない方で書く)
- **`type` は Compose Multiplatform / Flutter 等(UIKit の入力欄を持たないアプリ)でもそのまま書いてよい**。
  iOS の既定の inapp-boost モードが Compose を自動判定し、type だけ XCUITest ブリッジ実行に切り替える(tap/exist は
  高速な in-app ブリッジのまま)。Android はモードの選択肢が無く、常に type できる。`type` は打つ前に対象を自分でタップするので、前に `tap` を置かない。
- **パスワード・アカウントをシナリオに直書きしない**。`account()` で受け取り、値は `dataset/accounts.json` に置く
  (本物のパスワードを git に入れたくないなら、🧑 にその Mac の `~/.config/fleetest/dataset/<proj>/accounts.json` へ
  置いてもらう)。データセットファイルが無ければ、作る前に 🧑 に値を聞く(推測した値を置かない)。
  `account()` の値をレポートで `***` に伏せるのはマシン側の `redactAccountValues` で、**既定は伏せない**。
  `~/.config/fleetest/` はエージェントが書かない(🧑 が書く)
- **`currentVariant`**(`String?`): 実行プロファイルの `variants` のうちこのシナリオが走っているバリアントの名前(バリアントの無い run は `nil`)。期待値をバリアントで切り替える(`currentVariant == "dark" ? "dark" : "light"`)・run メモのキーに含めて値を分ける(run メモは全バリアントで共有)ときに使う。バリアントの run で画像のテンプレートが合わないときは SKILL.md ステップ3の画像の項
- **ファイル直下に `var` を書かない**(Swift 6 で `is not concurrency-safe` のコンパイルエラー)。各 `@Test` は
  別プロセスで動くので値は持ち越せない。変えない値は `let`、テスト間の受け渡しは `writeRunMemo` / `readRunMemo`(`writeMemo` / `readMemo` はテスト関数の中だけ。`--fleet` の run では run メモはマシンごとに分かれる)
- **run 全体のロック** `withRunLock("キー", ...) { }`(ブロック形のみ・キーは文字列。`waitSeconds:` 任意)。
  主な用途は、1つしかない資源(例: OTP の受信箱)をデバイスの操作をまたいで占有すること: `withRunLock("otp-inbox") { tap("#send_otp"); let otp = readOtpFromInbox() /* 利用者が書く関数 */; type("#otp_input", otp) }`。
  データだけの排他(カウンタ等)はテスト用サーバーの DB でもできる。クラス単位で直列にすれば足りるなら `@RunOnSingleDevice` / `@RunInOrder`(`@RunInOrder` のクラスのテストは1台のデバイスで順に走るので、後のテストが `launchApp()` / `clearAppData()` をしなければ前のテストが残した画面の状態が持ち越される)。画面から読む値を run で1回だけ読み全マシンで共有するなら(`beforeRun()` はデバイス不可)各テストの先頭で `withRunLock("shop") { if readRunMemo("shop").isEmpty { select("#shop_name").runMemoTextAs("shop") } }`。run メモのカウンタ: `withRunLock("counter") { let n = Int(readRunMemo("count")) ?? 0; writeRunMemo("count", String(n + 1)) }`
  - 複数キーは1回の呼び出しで名前の順(UTF-8 バイト)に取る。**入れ子は全面禁止**(ロックの中でロックを呼ぶとキーが同じでも別でも・競合が無くても・dry-run でもエラー。要るキーは全部1回の呼び出しで渡す。ロックを取るヘルパー関数をロックの中から呼ぶ書き方もできない(入れ子)。ロックの外から呼ぶのは可)
  - 待ちは `scenarioTimeout` に数えず、1回の待ちの上限はその run の最長の `scenarioTimeout`(台数が多く激しく取り合うと当たる。重い排他・run をまたぐ排他はテスト用サーバーの DB)。他のテストの完了待ちに使わない。`waitSeconds:` は省略すると上限まで待ち、0 より大きい値だけ(0 や負はエラーで「1回だけ試す」にはならない)・上限を短くするだけで延ばせない
  - キーは1個以上・空白だけは不可・制御文字は不可
  - **ロックはプロジェクトの `scenarios/` の下(`_disabled/`・コメント・文字列を除く)に `withRunLock` の呼び出しがあるときだけ使える**。無いと呼んだ時点で理由つきの失敗(Package.swift で足した別のターゲット・パッケージにだけ書いても失敗する)。共通のヘルパーに切り出すときも、呼び出しを `scenarios/` の下に置く
  - `beforeRun()` / `afterRun()` の中とデバッグ実行ではロックは待たずにすぐ通る(排他は効かない)
  - ロックの中の `readRunMemo` は最新の値・書き込みはロックを外す前に確定。**ロックで守るキーはロックの中でだけ書く**(ロックの外の書き込みは順序が決まらず、中で書いた値を上書きすることがある)。ロックの外では従来どおり書ける。run メモの1つの値が大きすぎる(エンコード後 約 1.4 MB)と、ロックの中ではエラー・外ではそのマシンに留まり警告が1行出る
  - 再実行されたシナリオはブロックをもう一度実行する。ブロックの中で失敗したら残りの DSL は飛ばされ、ロックはブロックを抜けたとき外れる
  - 効くのは1台のマシンの run と、マシンをまたぐ run の全マシン(ssh 越しのリモートを含む)。`--fleet` では呼ぶと即エラー(マシンをまたいで排他したいなら、実行プロファイルのデバイスにマシンを書いて1つの run にする)。リモートの接続が切れたキーは向こうの run の終わりを確かめるまで取れず、外れた後の最初の取得のステップには注記が付く。MCP `ft_run_scenario` は可・`ft_batch` は不可・dry-run は取らずに通す
- 同じ手順を関数に切り出して使い回してよい(private func。例: 不定ダイアログの `dismiss…IfAny()`)。
- `procedure` は任意 Swift(データ準備等)を1ステップとして記録。throw すると NG 扱いでシナリオ中断。

### コメントの規約(DR-269)

目的: テストを書いていない人が読んでも、画面で何をして何を確かめているかが分かるようにする。
**利用者のリポジトリ(AGENTS.md 等)に別の規約があれば、そちらを優先する**。

- **DSL のコマンド1行ごとに、その直前の行へ `//` のコメントを書く**。`setUpDevice()` 等のフックの中も対象。
  行末コメントにはしない。`condition` / `action` / `expectation` のブロック自体には付けない(意図は scene の題で示す)
- **画面に出ている文言・部品の名前で書く**(「「カートに追加」ボタン」「商品カード」)。セレクタ(`#btn_…`)を
  言い換えるだけのコメントにしない。**名前は撮った木の label / value から取り、id から推測しない**
  (`#btn_goto_signup` の表示は「アカウントを作成」、`#chip_years_3` の表示は「3」だった)。文字の無いアイコンは
  木のラベル(読み上げ名)か位置で呼ぶ(「右上のカートのアイコン」)。木を撮っていない画面の名前が要るときは撮る
- **文末をそろえる**(コメントは利用者の言語で書く。以下は日本語の場合):
  - 操作(`tap`・`type`・`launchApp` 等)は必ず「〜する」で終える。行う操作の名前で書き、「開く」「戻る」で終えない
    (「アカウントタブを開く」ではなく「アカウントタブをタップする」)
  - 確認(`exist`・`textIs` 等)は必ず「〜こと」で終える(「「カートに追加」ボタンが表示されていること」)
  - 補足は文末の後ろに括弧で置く(「商品名が表示されていること(下にスクロールして探す)」)
- **`if` / `ifCanSelect` の前にもコメントを書く**(分岐の見出しの行が `<コメント> → true|false` で出る。無いと `if <条件> → …` の形。「〜があれば」「〜のとき」で終える。見出し・コメント・ステップの行が出るのは condition / action / expectation の中だけ。DR-284)
- **`scroll:` 等のオプションやセレクタの絞り込みに意味があるときは、その理由を括弧で書き添える**
- 既存のシナリオを直したときは、**手を入れた scene だけ**コメントをこの規約に合わせる(触っていない scene は整形しない)

**コメントは実行ログにそのまま出る**(コマンドの代わりにそのステップの表示になる)。そのため次も守る:

- **1つのコマンドのコメントは1行で書く**(複数行は空白でつないで出るので、日本語では不自然になる)
- **つないだ呼び出しは1行に書くのが読みやすい**(`select("#r").textIs("OK")`。改行して `.textIs(...)` を次の行に置いても、同じ文は
  コメントの範囲に入るので1行で出る)
- **コメントとコマンドの間に空行を挟まない**(挟むとそのコメントは使われず、コマンドのまま出る)
- **`//` は空行までの続くコマンドをまとめて覆う**(範囲の最後のコマンドのところで1回だけ出る。途中で失敗したらその場で ❌)。
  1つの確認にまとめたいコマンドは空行を挟まずに並べ、別のコメントで出したいコマンドの前には自分の `//` を書くか空行を挟む。
  ループ(`for` / `while`)は範囲に入らない = ループの中の各コマンドに `//` を書く(周ごとに出る)
- **使われるのは `//` と `///` だけ**。`/* */`・`/** */` は使われない(直前にあるとそこで打ち切る)
- **実行ログに出さない説明(設計の理由・経緯・不具合メモ)は `/* */` で書く**(`//` と `///` は表示に使われる)。
  関数・`@Test`・scene の上やファイルの冒頭なら `//` でもよい(ステップの直前ではないので使われない)。コマンドのそばに
  置くなら、`/* */` を**表示用のコメントの上**に置く。空行は要らない(`/* */` でたどるのが止まるので、メモは混ざらない):

  ```swift
  /* おすすめは表示の後に読み込まれ、既定の待ちでは空振りした */
  // おすすめの「ミニマルデザイン腕時計」をタップする(読み込みを5秒まで待つ)
  tap("ミニマルデザイン腕時計", waitSeconds: 5)
  ```

  実行ログに出るのは2行目だけ。**表示用のコメントとコマンドの間に `/* */` を挟むと、表示用のコメントが使われず
  コマンドのまま出る**。Markdown(`**` 等)は書かない
- **括弧の補足も実行ログに出る**。ツールの内部の語(ブリッジ名・`inapp`・`ACTION_SET_TEXT`・id・「正規化」等)を書かず、
  画面で起きることで書く(「(前回の続きの画面から始まった場合に戻すため)」「(一覧の読み込みが遅い画面なので5秒まで待つため)」)
- **`ifCanSelect("#x") { tap("#x") }` のように1行に2つのコマンドを書かない**(行で引くので中のコマンドにも外のコメントが付く)。
  改行して中のコマンドにもコメントを書く
- **`procedure("名前") { }` の名前は実行ログの1行になる**(中のステップは名前の1行にまとまり、中のコメントは出ない)。
  名前は操作のコメントと同じく「〜する」で書く(「ログインする」)。中のコマンドにもこの規約どおりコメントを書く
- **ブロックの中のステップは実行ログで1段下がる**(Swift の if / for 等と ifCanSelect 等のブロック。`withScrollDown` 等の中の動かし方だけを変えるブロックと `verify` は下げない)。ブロックの頭の行
  (`ifCanSelect(...)` 等)には「〜があれば」と条件を書き、中のステップがその下にぶら下がって読めるようにする
- **説明に実行時の値(ループの変数・引数)を入れるときだけ `describeCommand("説明")`** を直前に書く(次のステップの表示がその文字列になり、
  `//` より優先する)。値の入らない説明は `//` で書く。1ステップの説明のために `procedure` で包まない
- **クラスの外(別のファイルの共通関数・extension の中の関数)のコメントは、関数ごとに `@DescribeCommands` を付けたときだけ出る**
  (付けないとコマンドのまま出る)。extension そのものには付けられない。同じ型の中の同名の関数2つにも付けられない

```swift
scene(1, "ホームからミニマルデザイン腕時計を開く") {
    condition {
        // ホーム画面が表示されていること
        exist("#screen_home")
    }.action {
        // 商品カードの商品名「ミニマルデザイン腕時計」をタップする(下にスクロールして探す)
        tap("ミニマルデザイン腕時計", scroll: .down)
    }.expectation {
        // 商品詳細画面の「カートに追加」ボタンが表示されていること
        exist("#btn_add_to_cart")
    }
}
```

### セレクタの規約(DR-269)

- **データの状態で変わる値に頼らない**。登録順・並び順で振られた番号を含む id(`#product_card_fashion_5`)は使わず、
  商品名など画面に出ている文言で指す(データが変わると番号が別の物を指す)。番号の意味が分からなければ、
  別の項目の id と見比べて並びの番号かを確かめる
- **ユーザーに見えているものを押す・確かめる**。画像のラベルのような、読み上げ用で画面に文字として出ないものに当てない。
  型を書かないラベルは画像に当たらない(DR-270)ので、商品画像と商品名のテキストが同じラベルでも `tap("商品名")` で文字を押す。
  画像しかそのラベルを持たないアイコンを押すときだけ `.image&&ラベル` と書く
- **対象を1つに特定できる一番短い形で書く**。念のための絞り込み(id の併記・`||` の代替・型の指定)は付けない
- **絞り込みは必要なときだけ付ける**。短い形が実際の画面で複数の要素や別の要素に当たることを `ft_snapshot` /
  `ft_scroll_to` で確かめたときに限り、付けた理由をコメントの括弧に書く(下の `||英語` のロケール対策・
  WebView の `#id||#placeholder` も、必要と確かめたときの絞り込み・代替として同じ扱い)

### セレクタ式(文字列1本・`||` は候補の和)

- `#id` — id 完全一致(頑健。データの状態で変わる番号を含まなければ第一候補 = 上の規約)
- `ラベル` — label(**完全一致のみ**。完全形 `text=ラベル`)
- `*語*` / `語*` / `*語` — 部分一致 / 前方一致 / 後方一致。**部分一致は必ずこの記法で明示する**
  (素の文字列は完全一致しかしない)。正規表現は `textMatches=^…$`(部分一致。全体一致は `^…$`)
- `.型` / `.型[2]` — 型(+順番、**1 オリジン**。1番目は [1] 省略可)。
  **型名は先頭小文字**(`.button` / `.staticText`)。スナップショットが返す綴りと同じ。
  先頭大文字で書くと実行前に構文エラーになる
- `.型#id` — 型で絞った id(`&&` 合成の短縮形)。型とラベルの併用は `.型&&ラベル`
- `A&&B&&…` — **AND 合成**。属性は `text` `value` `placeholder` `id` `type` `pos` `checked` `enabled`
  (`*語*` 等の一致方法は `textContains=` のように接尾辞で書ける)。
  例: `.textField&&value=太郎` / `.switch&&checked=true` / `*保存*&&.button&&enabled=true`
- `.input` / `.widget` — 型エイリアス(`.input` = textField|secureTextField /
  `.widget` = OS 共通の役割型5つ。役割不明の `clickable` は含まない)
- `祖先 >> 子孫` — **スコープ**。`#list >> .clickable[2]` = `#list` の子孫だけを候補にし、序数もその中で数える
  (画面クロム・スクロール位置で `.型[n]` がずれる問題の対処。多段可)。
  **容器がアプリ側で a11y ツリーに公開されている必要がある**(`#id` と同じ性質の要件で、
  フレームワークの差ではない)。公開されていない/畳まれている容器はスコープに使えないので、
  実スナップショットで「容器が要素として出ている」「行がその子になっている」を確認してから書く
- `基準:rightSwitch` — **相対セレクタ(基準が先・対象が後)**。基準から見てその方向にある候補だけに
  絞る。**id が無い要素を隣のラベルから指す**ための記法(`通知:rightSwitch` = ラベル `通知` と
  同じ行にあるスイッチ)。方向は `right` / `left` / `above` / `below`、型別接尾辞は
  `Button` / `Input` / `Label` / `Image` / `Switch` / `Widget`。
  引数で序数(`数量:right(2)` = 近い順2番目)や任意フィルタ(`#a:below(.button&&項目)`)も書け、
  `見出し:right:belowButton` と連鎖もできる。基準は `<...>` で囲んでもよい(
  `<変更&&.button>:right(数量)`。囲みは任意で、パース結果は囲まない形と同じ)。
  規則は3つだけ:
  ①候補の中心が基準の帯(right/left なら y 範囲、above/below なら x 範囲)に入る
  ②候補の中心が基準の中心よりその方向 ③その中で近い順(同距離はツリー順先頭)。
  **該当が無ければ失敗**する(近いものを勝手に選ばない)。可視要素にのみ有効。
  スコープと併用すると**基準も対象も容器の中**で解決する(`#row >> 数量:rightButton`)
- `=ラベル` — `#` や `.` で始まる**生ラベル**を label として扱うエスケープ
  (`>>` `&&` `:right` `*` を含むラベルもこれで書く)
- **`:名前(` の形の未知のマーカー・既知のフィルタ名と紛らわしい綴り(`textContans=`)・型名の `=`・`[abc]`・
  閉じない括弧は実行前にエラー**になる。ただし既知名と紛らわしくない `名前=値`(`notify=off`)や括弧の無い
  `通知:near` はラベルとして扱われる(見つからないだけでエラーにならない)ので、通っても綴りが正しいとは
  限らない
- `A||B` — **候補の和集合**。`tap` は節の順で最初の候補に着地する。`countIs` は**和の総数**(同じ要素が複数の節に
  当たっても1度だけ)。念のための代替には使わない(上の規約)。例: `tap("保存||Save")`(ロケールで文言が変わるとき)
- `(a|b)` — **フィルタ内 OR**。`保存||OK` と等価(`.button&&(許可|項目)` のように型と併用できる)。
  相対の引数では括弧を自分で書く(`:right((保存|OK))`)
- `!値` / `属性!=値` — **否定**(`.button&&!キャンセル` = キャンセル以外のボタン)。
  `!#id` `!.型` も可。**否定だけの節は書けない**(「〇〇以外の全要素」は容器まで掴むため)

### セレクタ選定の罠(そのまま踏む。DS-10 実測 = `docs/design/dsl-syntax.md`)

- **部分一致を安易に使うと誤マッチする**。`"*許可*"` は `"通知を許可"` にも当たる。素の文字列は
  完全一致なので、まず**実 UI の完全ラベル**をスナップショットから採って素で書く。
  部分一致(`*語*`)は動的な文字列を含むときだけにし、一意になる部分文字列を選ぶ。
- **`||英語` フォールバックは英語ロケール機でのみ発火**。ja-JP フリートでは日本語プライマリが唯一の
  頼り。プライマリを対象 OS/ロケールの実ラベルに合わせて維持する(OS 改名で即ハード失敗)。
- **id を一切公開しないアプリ**では label/型でしか指せず、戻る/アイコンボタン等の**無ラベル要素は
  `.型[n]`(順序依存で脆い)でしか指せない**。position で採取し、指定にコメントを添える。id があれば
  頑健なので、テスト容易性の改善提案(主要導線への accessibilityIdentifier 付与)も併せて伝えてよい。
  - **`.型[n]` は画面状態で指す要素が変わる**(一覧では削除ボタン、空表示では別ボタン/タブ 等)。
    容器の id があるなら `#容器 >> .型[n]` でスコープを付けると画面クロムやスクロール位置の影響を切れる。
    破壊的・index 指定の tap は、**意図した状態のみ出るマーカーで `ifCanSelect` ガード**してから撃つ。
  - **件数不定の一括操作は `repeatWhileCanSelect(sel, maxLoopCount: n) { … }`** を使う(セレクタが解決
    できる限り繰り返す。上限到達は失敗にしない)。上限は想定最大件数に合わせる。
- **既定は現在画面のみ**(非スクロール)。折り返しの下にある項目は `tap(sel, scroll: .down)` /
  `exist(sel, scroll: .down)` で探索するか、先に `scrollTo(sel, maxSwipes:)` で送る。
  **テキスト検証(`textIs` 等)は自動でスクロールしない**ので、先に送ってから確認する。
- **`wait` が要るのはアニメーション整定だけ**。要素は在るのにタップ座標がアニメ中でずれる場合
  (メニュー展開・シート表示・表示切替の直後の `tap` 等)に限って `wait(1)` を挟む。**要素の出現待ちには
  使わない**(上記の暗黙ポーリングで足りる。`exist` 前の `wait` は削る)。
- **出るか不定なダイアログは `ifCanSelect` で無害化**(素で tap すると出ない環境で失敗する)。
- **状態を変える操作(表示切替・トグル等)は同一 @Test 内で元に戻す**(他シナリオへ副作用を残さない)。
  特に**実行を跨いで残る保存状態**(登録・作成・変更したデータ等)は、戻さないと次回実行の誤った緑の原因になる
  (冒頭でリセット、または末尾で削除する)。
- **誤った緑を避ける**: expectation は「その action が起きなければ落ちる」ものにする。実行を跨いで残る状態を
  presence だけで確認すると、前回の残留で緑になり action の失敗を見逃す。**基準化→action→検証**の形にする
  (例: 空にする→空マーカーを確認→追加→存在確認、または件数/合計の**差分**)。**基準化の直後に基準到達を
  必ずアサート**してから action する(リセットが黙って失敗すると誤った緑に戻る)。データを初期状態へ
  戻すのは `clearAppData()`(`launchApp()` / `terminateApp()` はプロセスを止めるだけでデータは消さない)。
  キーチェーン / Keystore の値は消えないので、そこに状態を置くアプリはアプリ内のリセット手段を確かめてから使う。
- **状態依存の入口はガードする**: 空状態のみ出る CTA・初回だけの導線・不定の再開画面は `ifCanSelect` で
  分岐して吸収する。前提をコメントで断るだけにしない(条件が崩れると不可解に落ちる)。
- **launchApp が直前画面から再開する**アプリは、一覧/先頭画面へ正規化してから進める
  (`ifCanSelect("#詳細ビュー") { tap("#BackButton") }` 等)。
- **WebView(Web コンテンツ)内は規約が違う**(スナップショットに `.webView` 型が出たらこの画面):
  **`#id`(HTML の `id`)が使えるかは読み取り経路で決まる**。DOM を読める経路(iOS の inapp-boost モード /
  Android のアプリ内 WebView・ブラウザ)と、a11y が id を出す構成(Android WebView 150 以降)では
  使える。**iOS の xcuitest モードでは出ない**(WebKit が HTML id を a11y へ渡さない)。MCP でシミュレータを操作するときは、
  アプリが検査を許可していれば(デバッグ版の `webView.isInspectable = true`)実行と同じ一覧が出る。許可が無いと応答の注記がそう言う ——
  そのときは `#id` や空の日付欄が一覧に無くても、`profile` を渡した `ft_run_scenario` で確かめる。
  id が使えない構成では表示テキスト・`aria-label`・型で指す。**リンクは `.link` と `.staticText` の
  2要素で重複して出る**ので `.link&&ラベル` と型で絞る。**入力欄は `#id||#placeholder の値` の
  2節で書く**のが確実(Android は WebView の版で id と placeholder が入れ替わるため)。
  中身が現れるまで初回は数秒かかることがあるため、**遷移直後の検証は `waitSeconds:` を長めに**
  (実測: 内蔵 HTML で 2〜8 秒。実ページ+通信ならさらに延びる)。id を採取しようとして
  スナップショットに無くても、アプリ側の不備ではなく仕様(改善提案の対象にしない)。

### 命名・配置

- ファイル: `TestProjects/<proj>/scenarios/<日本語可>.swift`(`_Main.swift` は触らない = エントリポイント)。
- クラス名は日本語可。@Test メソッド名 `S0010`/`S0020`/…(10刻み)。実行 ID は `クラス名.メソッド名`。
- 深い階層に置いてよい(`scenarios/Demo/…`)。objc 走査で自動発見される。

### Swift の注意

- シナリオで `Date` / `DateFormatter` / `Calendar` 等を使うなら、ファイルの先頭に `import Foundation` が要る(fleetest の import には含まれない。無いと `cannot find 'Date' in scope`)。
