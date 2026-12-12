---
name: fleetest-scenario
description: セットアップ済みのプロジェクトに、Swift DSL のテストシナリオ(.swift)を1本作成する。テスト対象アプリをデバイス(Simulator・Emulator・実機)で実際に操作しながら画面スナップショットから実セレクタを採取し、@TestClass/@Test/scene(CAE)の形に落として、コンパイル検証まで通す。「シナリオを書いて」「テストコードを作って」「〇〇のテストを追加して」「この画面遷移をテストにして」等の依頼で使う。まだセットアップ前なら /fleetest-setup、対象アプリ/デバイスの登録が無ければ /fleetest-profiles。
---

# fleetest シナリオ作成 runbook

> **ユーザーへの質問・報告・チェックポイントはユーザーの言語で行う**。
> この手順書は日本語だが、読者はエージェントであり利用者の言語とは独立している
> (英語話者にはダイアログ・報告文をすべて英語で出す)。


> **スキルの呼び出し記法はエージェントごとに違う**(Claude Code は `/fleetest-setup`)。
> 以下は `/` 形で書くので、別の記法のエージェントではそちらへ読み替える。

既存プロジェクト(`fleetest init` / `fleetest project create` 済み・アプリ/デバイス/実行プロファイルが
ある)に、**1本のテストシナリオ .swift** を作る。DSL の正典は DS-10「Swift DSL」(記述: `docs/design/dsl-syntax.md` / 実行: `docs/design/dsl-execution.md`)と
docs/commands.md・docs/user-docs/reference/(testclass/・selector/)。ここはエージェントが順に実行するための手順書。

未セットアップなら `/fleetest-setup`、対象アプリ・デバイス・実行プロファイルが無ければ `/fleetest-profiles`。

## 進め方の原則

- **人に何かを聞くときは必ず選択ダイアログ（Claude Code なら AskUserQuestion）を使う**。チャットに質問文を書いて
  答えを待たない（テキストで聞くと見落とされ、フローが止まる）。自由入力は Other で受ける。
- **コマンドも推測しない**。`ft_dsl_commands` が名前と署名の索引を返す(デバイス不要・引数なしで
  一覧、`name:` / `category:` で要約つき)。**`project:` にこのプロジェクト名を渡すと、
  そのプロジェクトが `@FTCommand("summary")` で公開した独自のヘルパー関数(`login(user:password:)`
  のような素の Swift 関数や `extension FTElement` のメソッド)も `[project: file:line]` 付きで
  一緒に返る** —— これはチームが書いた実物なので、流れに合うなら組み込みより優先して使う。
  **組み込み・project どちらの索引にも無い名前は存在しない**(コンパイルエラーになる)。
  project のヘルパーは `ft_batch` では実行できない(シナリオの .swift に直接書く)。
- **ソースコードは読まない**(実務のテスト担当者と同じ立場で書く)。fleetest 本体のソース(`Sources/`)・ユニットテスト(`Tests/`)も、
  **テスト対象アプリのソースも**読まない。**例外は fleetest のテストプロジェクトのテストコード**(`TestProjects/<プロジェクト>/scenarios/` のシナリオ)で、
  既存のテストに足す・書き方を合わせるときは読む。アプリの振る舞いは、画面(`ft_snapshot` / `ft_screenshot`)・依頼文・
  プロジェクトの仕様書(`TestProjects/<プロジェクト>/docs/testbases/`)から得て、それでも決まらないことは人に聞く(選択ダイアログ)。
  fleetest の仕様は docs から得る。docs はクローン(`.fleetest/state.json` の TOOL_ROOT。外部構成なら作業フォルダの隣の
  `../fleetest`)にある。**この手順書に出る `docs/…` のパスはすべてそのクローンのルートからの相対**(スキルのフォルダ
  `.claude/skills/fleetest-scenario/` の下には無い):

  | 知りたいこと | 読む場所 |
  |---|---|
  | コマンドの名前・署名・掴んだ要素から読める値 | `ft_dsl_commands`(値は `category: "property"` = `exist(sel).text` 等、読んだ値の検証は `category: "this"`) |
  | コマンドの引数・挙動 | `docs/commands.md`・`docs/user-docs/reference/commands/` |
  | テストクラスの構造(`beforeEach` / `setUpDevice` 等) | `docs/user-docs/reference/testclass/testcode_structure_ja.md`・`docs/user-docs/reference/testclass/creating_testclass_ja.md`・`docs/user-docs/reference/commands/descriptors_ja.md` |
  | セレクタの書き方 | `docs/user-docs/reference/selector/` |

  docs で答えが見つからなければ、ソースを読みに行かず、完了報告で「docs に無かったこと」として挙げる
  (docs の不足を直す材料になる)。
- **書く前に必ずクローンの docs/user-docs/reference/writing/known_caveats_ja.md(注意事項の一覧)を読む**(スキルのフォルダにも作業フォルダにも無い。
  `<クローン>/docs/user-docs/reference/writing/known_caveats_ja.md` と、上の TOOL_ROOT のルートからのパスで Read する)。
  コマンドと UI 部品の注意事項(黙って誤る操作を含む)が1行ずつ並んでいる。使うコマンド・画面の部品に当てはまる行があれば、
  リンク先の節を読み、そこに書いた書き方で書く。完了報告では、当てはまった注意事項とどう書いたかを挙げる
- **画面に Material3 の定番部品(ページャ・ボトムシート・メニュー・日付ピッカー・ドロワー・
  引っ張って更新・スナックバー・検索バー・オートコンプリート 等)があるなら、書く前に
  docs/user-docs/reference/writing/ui_component_patterns_ja.md の該当節を読む**。モーダルの間は背後が木から
  消える・入力欄の値は `.value` に出る・横の容器は `scrollFrame:` が要る、といった部品固有の書き方と、
  ツールの現時点の制約(黙って誤る操作)の回避策がある。そこに書いた回避策で書く
- **セレクタは推測せず、実画面から採取する**。id / ラベル / 型は `ft_snapshot`(または拡張のグリッドビューの
  要素一覧)が返す実物だけを使う。想像で `#login_btn` 等を書かない — セレクタの取り違えは DS-10 が
  列挙する通り「たまに緑」の切り分け不能バグになる。
- **探索と実行は同じデバイスで行う**。`ft_*` は `profile` を渡さないと稼働中のブリッジ/デバイスを
  自力で探す(1つに決まらなければ候補を列挙してエラー)ため、
  ブリッジが複数立っているマシンでは**探索した画面と実行するデバイスが食い違う**。そうなると
  上の「実画面から採取する」原則が**静かに崩れる**(採取した id は実在するのに、実行機には無い)。
  **`ft_status` / `ft_snapshot` / `ft_tap` / `ft_type` / `ft_swipe` / `ft_launch` すべてに、
  後で `ft_run_scenario` へ渡すのと同じ `profile` を渡すこと**。
- **マップ・キャンバス系の画面は `ft_pinch` / `ft_double_tap` / `ft_drag` で実際に試してから書く**
  (`profile` は上の原則どおり渡す = 同じデバイス)。**MCP の iOS は `profile` を渡しても常に XCUITest
  ブリッジで動く**ので、Compose のダブルタップや Flutter のピンチのように、モードで結果が割れる操作は
  MCP では本番(既定の inapp-boost モード)と違いうる(理由と実測は docs/commands.md)。そうした手が
  効いたかどうかは、`ft_start_run`(プロファイルのモードで走る)で確かめる。
- **人間チェックポイント(🧑)では停止**して、テストの意図・期待結果を確認する。何をテストしたいのかは
  エージェントが勝手に決めない。ただし確認は**推奨案を1つ出して短く承認を取る**形にする(多肢の重い
  設問で意思決定を丸投げしない。セレクタ・経路・後始末など既定で決められることは決めて進める)。
- **各書き込みの後にコンパイル検証ゲートを通す**(`ft_list_scenarios` の自動ビルド、または
  `swift build --product fleetest-scenarios-<proj>`)。緑になるまで次へ進まない。
  **緑になったら実行の前に dry-run**(ステップ4.5)。デバイスを1台も使わずに「コンパイルは通るが
  何も検証していない」を落とせるので、デバイスで1回試してから気付くより安い。
- **報告での呼び方**: Simulator・Emulator を「実機」と呼ばない。「実機」は USB でつないだ本物の iPhone /
  Android だけ(実行プロファイルの `kind: "physical"`)。どちらか分からなければ「デバイス」と書く
- TestProjects/ 配下のシナリオはユーザー資産。**既存 .swift を勝手に上書き・整形しない**。追記か新規ファイル。

## 前提の確定(最初に1回)

- **プロジェクトと WORK_DIR**: シナリオは `WORK_DIR/TestProjects/<プロジェクト>/scenarios/` に住む。
  TestProjects/ が1つならそれ。複数なら🧑どれかを確認する。
- **fleetest CLI の在り処**: clone 構成は `swift run fleetest ...`、外部パッケージ構成は
  `../fleetest/.build/debug/fleetest ...`(判定は `Sources/FTScenarioRunner/` の有無)。
  以降 `fleetest` はこれを指す。MCP(`ft_*`)が使えるならそちらを優先。
- **プラットフォーム**: iOS か Android か。**両対応なら platform は書かない**(同じコードが
  `--profile ios-run` と `--profile android-run` の両方で走る)。片方の OS でしか意味を持たないときだけ
  `@TestClass(platform: "ios")` / `@Test(..., platform: "android")` を書く ——
  宣言した OS を回さない run では skipped(対象外)として記録され、失敗にならない。
  **プロファイルの登録状況は、アプリが片方専用だという根拠にならない** —— 実行プロファイルもアプリ
  プロファイルの ios / android 欄も、まだ片方しか登録していないだけのことが多い。**利用者が片方専用だと
  言ったときだけ** platform を書き、分からなければ書かない(書かなくても、登録した OS の run でだけ走る)

## 手順

### 1. 🧑 対象アプリ(アプリプロファイル)を確認

**bundle ID を推測・探索で決めない。プロジェクトに登録済みのアプリプロファイルから選ばせる。**

1. `TestProjects/<proj>/profiles/apps/*.json` を列挙する(または `fleetest profile list`)。各ファイルの
   `ios.appName`/`android.appName`(表示名)と `ios.app` / `android.app`(bundle ID・パッケージ名)を読む。
2. 🧑 **どのアプリプロファイルを対象にするかをユーザーに確認**する(選択ダイアログ。候補が
   1つでも確認する)。**確認した bundle ID をコードに書いてはいけない** —— 対象アプリは
   実行プロファイル(`profiles/runs/<name>.json` → アプリプロファイル → 実行中 platform の
   `ios.app` / `android.app`)から解決される。ここで確認するのは、**実行時にどの実行プロファイルを
   使うか**と、スナップショット採取をどのアプリに対して行うかを決めるため。
3. アプリプロファイルが1つも無い、または対象アプリが未登録なら**ここで停止**し、`/fleetest-profiles`
   でプロファイルを作るよう案内する(bundle ID を勝手に発明しない)。

続けて確認する:

- **プラットフォーム**(ios / android / 両対応)。選んだアプリプロファイルに ios/android の
  どちらのセクションがあるかとも突き合わせる。
- **テストしたい振る舞い**:どの画面から始め、何を操作し、何が見えれば成功か。
  1シナリオ=1つの意味あるフロー。長すぎるなら @Test を複数に分ける相談をする。
- 既存クラスに @Test を足すのか、新規クラス(新規ファイル)なのか。

### 2. デバイスを用意してライブ探索(セレクタ採取)

**相乗り禁止**: ライブモニターが対象デバイスで稼働中なら、その機に `ft_*` を相乗りさせるとデモが凍る。
別デバイスを使うか、モニターを止めてから行う。

**以下すべての `ft_*` に `profile=<実行プロファイル名>` を渡す**(上の原則。渡さないと既定ポートの
別デバイスを見てしまう)。初回はブリッジのコールドスタートで分単位かかることがある。

1. `TestProjects/<プロジェクト>/workspace/scripts/compose.yaml` にサービスの宣言があれば(コメントだけの雛形は除く)、探索の前に
   `ft_services`(`action: up`・同じ `profile`)で起こす。終わっても `down` しない(`ft_start_run` が引き取って起こし直す)。
   `ft_run_scenario` はサービスを起こさないので、書いている途中の確認もこの `up` が前提。
2. `ft_status`(profile 指定)で接続を確認。未起動なら実行プロファイルのデバイスを起動しておく。
3. `ft_launch`(bundleId=対象アプリ・profile 指定)で先頭画面へ。
4. **画面ごとに `ft_snapshot`** を撮り、各行 `[ref] Type "label" id=... (x,y WxH)` から
   **セレクタに使う id / ラベル / 型を控える**。`ft_tap` / `ft_type` / `ft_long_press` は **`selector:`(`#id`・ラベル)で撃つのを基本**にし(再描画・アラートで ref が古くなっても外れず、通った手がそのままシナリオの行になる。渡すセレクタも、対象を1つに決める一番短い形で選ぶ。データの状態で変わる番号を含む id と画面に見えない要素は避ける = 全文はステップ3で読む `dsl-reference.md` の「セレクタの規約」)、
   ラベルも id も無い部品だけ ref / 座標を使って、フローを1手ずつ進め、遷移の各画面でまた snapshot する。これが CAE の action と expectation の素になる。
   **最初の `ft_snapshot` に `interactiveOnly: true` を渡す**(以後の木を返す呼び出しにも引き継がれる)。レイアウトだけの行
   (ラベルも値も無く、操作もスクロールもしない行)を省くので木が半分〜3分の1になり、ラベル・値を持つ行(検証に使う文字)は残る。
   **通った画面は撮っておく** —— 木を返す `ft_*`(`ft_snapshot`・操作の `snapshotAfter`・`ft_scroll_to`・`ft_batch` 等)は返した木の `#id` をプロジェクトの台帳に貯め、
   ステップ4.5 の dry-run が綴り誤りの照合に使う(撮っていない画面の id は照合できない)。
   **長いリストは `ft_swipe` を繰り返さず `ft_scroll_to`(selector 指定)を使う** —— 要素の上で
   止まったうえで撮り直した一覧を返すので、送りすぎ・古い ref のまま叩く事故が起きない。
   スクロールする領域が画面に複数あるなら `scrollFrame`(容器の `#id`)も渡す ——
   **どれが容器かは行末の `scroll` 印**で分かり、2つ以上あるときは snapshot の先頭でも名指しされる
   (印が無い = スクロールしない、ではない。Compose / Flutter の in-app は申告できないので、
   その場合は `scrollFrame` 無しで試してから考える)。
   **`⚠️scroll-leftover` が付いた行は、その座標に別のものが描かれていることがある**
   (スクロールで容器の外へ出た残り)。タップは通るが警告が返るので、**セレクタとして採る前に
   `ft_scroll_to` で可視域へ入れ直す**(採ったセレクタ自体は正しいので、慌てて別の `#id` を探さない)。
5. 出るか不定なダイアログ(権限・初回オンボーディング等)があれば、出た/出ないの両方を観察して
   `ifCanSelect` で無害化する対象を把握する。
6. **コントロールが期待通り動かない**とき(タップしても遷移しない等)は snapshot 往復で粘らず
   `ft_screenshot` を1枚撮って地の状態を確認する(選択中タブ・実際の着地画面が即分かり、tree の
   取り違えか実挙動かを切り分けられる)。
7. **探索は原因特定に足る最小手数で切る**。SUT 側の不具合(操作が効かない・別画面へ遷移する等)は
   **再現が2-3回取れたら深追いせず**、その経路を諦めて別経路へ回す。ここは🧑ポイント: 見つけた不具合を
   伝え、**回り込み経路を1つ推奨**して承認を取る(不具合の扱い=報告のみ/バグ再現シナリオ化 も一言添える)。

**探索が終わったら `ft_draft_scenario` で雛形を得る**(`commentLanguage:` を必ず渡す = ユーザーが書いている言語、または既存のシナリオのコメントの言語。`ja` / `en`)。直前の `ft_launch` 以降に `ft_*` で行った操作を、
`selector:` で撃った手は渡したセレクタのまま、ref・座標で撃った手はその時点で推奨されたセレクタで Swift に起こして**文字列で返す**(ファイルは書かない = ステップ3で置く)。
安定したセレクタが無かった手は TODO コメントで残る。返ってきた番号付きの手順一覧を読み、寄り道・
やり直しを `drop:` / `lastN:` で落として撃ち直す。**expectation は必ず空で返る**(アサーションを推測しない)
ので、次の規則で自分で埋める(ステップ2の探索で見た値をそのまま写さない)。
**下書きの各コマンド行には、画面の名前をもとにしたコメントが機械的に付く**ので、ステップ3で規約に沿って読み直し、
画面と合っていなければ直す(セレクタをそのまま言い換えただけの行・名前が取れず `#id` が入った行は、画面の文字に直す)。
**`TODO` の行(番号入りの `#id`・セレクタが決まらなかった手・効かなかった警告)は必ず解消してから先へ進む**。
ref・座標で撃った手のセレクタはツールの推奨のままなので、見直す(連番入りの id・見えない要素に当たる形は置き換える)。

**期待値(`textIs` の文字・`checkIsON` 等の状態)も推測しない**。取るのは次のどちらかだけ:
- 仕様書(testbase)・依頼文に書いてある値
- **シナリオと同じ手順を `ft_batch` で流した直後**に読んだ値。`ft_batch` は DSL と同じ実行器で撃つ(iOS は `ft_run_scenario` と同じく XCUITest)。
  `launch:` で起動から始め、`steps` にシナリオの action と同じ操作を `ft_batch` の書式(括弧なし・引数は引用符で区切る)で並べ、
  返った最後の画面の木から読む。探索の別の時点で見た値(画面を開いた直後の初期値・別の操作の後の値)を写さない ——
  探索の `ft_scroll_to` 等とシナリオの命令は同じ状態に着くとは限らない(`ft_scroll_to` で大きく動かした一覧が、
  相手がもう見えている `scrollTo` では動かない 等)
  - **`launch:` はデータを消さない**。シナリオが `clearAppData()` から始まるなら、先に `ft_clear_app_data` を撃つ
    (`ft_batch` はアプリの命令 = `clearAppData`・`launchApp`・`setAppearance` 等を受けない)
  - `ft_batch` は1回 20 手まで。長い手順は分けて続けて撃つ(2回目からは `launch:` を付けない)。
    プロジェクトのヘルパー・表示条件の命令を挟む手順は `ft_batch` で流せないので、仮の期待値で `ft_run_scenario` を回し、
    赤のときに返る失敗した瞬間の要素一覧から読む

どちらも無ければ埋めずに🧑で聞く。仕様の値と画面の値が違えば、仕様の値で書いてステップ6で起票する。

### 3. シナリオ .swift を書く

**書く直前に、この SKILL.md と同じフォルダの `dsl-reference.md` を Read で読む**(構造・コマンドの表・
セレクタ式・セレクタ選定の罠。作業フォルダの `.claude/skills/fleetest-scenario/` にも写してある。無ければ
`<クローン>/.claude/skills/fleetest-scenario/dsl-reference.md` = 外部構成なら作業フォルダの隣の `../fleetest`、
クローン構成ならリポジトリの直下)。探索の段では要らないので、ここで初めて読む。
`TestProjects/<proj>/scenarios/<日本語可のファイル名>.swift` に、そのリファレンスに従って書く。
命名: クラス名は日本語可、@Test メソッドは `S0010`, `S0020`, …(10刻み)。@Test の説明は「〜できる」。

```swift
// <ファイル名>.swift
import FTDSL

@TestClass
class ログインできること {

    @Test("メールとパスワードでログインできる")
    func S0010() {
        scenario {
            scene(1, "ログイン画面を開く") {
                condition {
                    // アプリを起動する
                    launchApp()
                }.expectation {
                    // メールアドレスの入力欄が表示されていること
                    exist("#email")
                    // パスワードの入力欄が表示されていること
                    exist("#password")
                }
            }
            scene(2, "資格情報を入れて送信する") {
                action {
                    // メールアドレスの入力欄に user1 のメールアドレスを入力する
                    type("#email", account("[user1].id"))
                    // パスワードの入力欄に user1 のパスワードを入力する
                    type("#password", account("[user1].password"))
                    // 「ログイン」ボタンをタップする
                    tap("#login_btn")
                }.expectation {
                    // 「ようこそ」が表示されていること
                    exist("ようこそ")
                }
            }
        }
    }
}
```

- `@TestClass` に `app:` は書かない(対象アプリは実行プロファイルが決める)。その OS でしか意味を持たないときだけ `@TestClass(platform: "ios")`
- `launchApp()` は引数を省く(実行プロファイルが決めた対象アプリ)。入力は `type(sel, text)`、資格情報は直書きせず `account(...)`
- セレクタは実際のスナップショットの id・ラベルだけを使う

**コメントとセレクタは `dsl-reference.md` の「コメントの規約」「セレクタの規約」に従う**(コマンド1行ごとに直前の `//` で、
画面の文言を使い、操作は「〜する」・確認は「〜こと」で終える。セレクタは対象を1つに決める一番短い形で、データの状態で変わる番号を含む id と
画面に見えない要素は避ける)。利用者のリポジトリ(AGENTS.md 等)に別の規約があればそちらを優先する。
**`if` / `ifCanSelect` の前にも必ずコメントを書く**(書くと実行ログ・レポートに `<コメント> → true|false` の見出しで出る。無いと条件の形で出る。実行ログ・レポートに出るのは condition / action / expectation のブロックの中のステップだけ(外は失敗したときだけ出る)。DR-284)。
既存のシナリオを直したときは、手を入れた scene のコメントも規約に合わせる。

**画面の解像度に依存しない形で書く**(必須)。採取したときの端末で緑でも、**背の低い端末では
落ちる**(逆向きも同じだけ起きる)。守るのは5つ:

- **折り返しの下にある要素は `tap("#id", scroll: .down)` か `scrollTo` で到達させる**。
  探索時に見えていたからといって `tap` だけで書かない —— 画面が短いと**木にすら載らない**
- **送りの始点・終点は、その画面で確実に窓の中に居る要素だけ**を使う。見切れた要素は
  クランプされた座標を返すので、そこから払っても容器に当たらず1pt も動かない
- **`notExist` を「画面外へ出た」の観測に使わない**。リストは画面外の行を数行ぶん木に残す
  (残す数は窓の高さで変わる)。不在で確かめたいなら、**確かめたい端末の実測**で距離を決める
- **上端の表示と下端のボタンのように対で検証する2要素**は、狭い画面で同時に見えるか探索時に
  確かめる。同時に出せないなら、送って読み返す形にせず**検証の組み立てを変える**
  (送ると `:above()` / `:below()` の相手がクランプされた残骸になり、判定が成立しない)
- **件数(`countIs` 等)は画面に見えている数で数えない**。一覧の木に載る行の数は窓の高さで変わる。数えるなら
  アプリが出す件数の表示か、`scroll:` で1件ずつ確かめる形にする

**別の端末・別のマシンでも同じ状態から始まる形で書く**(必須):

- **探索中に手で作ったデータ(アカウント・住所・カートの中身)に頼らない**。シナリオの中で作るか、
  サーバーの初期データにある物を使う。サーバーは別のマシンでは初期データから起こし直される
- **起動すると前の画面を復元するアプリ**(OS の標準アプリの連絡先・メモ等)は、`launchApp()` の直後に一覧へ戻す手順
  (`ifCanSelect` で戻るボタンを押す等)を置き、どの画面から始まっても同じ所から進める
- **OS の言語・アプリの版で変わる表記に頼らない**(標準アプリの地名 `London, UK` / `London, イギリス`・時刻の書式・ボタンの文言)。`#id` で指し、
  値は言語に依らない部分(数字だけ等)で確かめる。英語の実機で書いた時計アプリのシナリオが、日本語の Emulator で 0/2 になった
- **画面の幅・向きで見える範囲が変わる**。横向きの実機・幅の広い画面で見えていた横の列の項目(カルーセルのタグ等)も、
  縦の端末では画面の外にある。横に送る容器の中の項目は `scroll:` を付けるか `scrollTo(…, scrollFrame:)` で送ってから押す
  (横向きの Pixel 4a で書いた `countIs("項目", 2)`・`tap("#tag_05")` が、縦の Emulator で赤になった)
- **探索で変えたアプリの永続の設定は、次の run にも残る**(`launchApp()` はデータを消さない)。探索で切り替えた
  スイッチ(起動時にダイアログを出す等)が次の run の起動を覆う。探索で押した結果の表示(`overlay=action` 等)も残り、
  初期値を確かめる検証が赤になる。永続の状態に触れる画面・初期値を確かめるシナリオは `clearAppData()` から始めるか、
  シナリオの最後で元へ戻す
- **バリアントの run で`existImage` / `imageIs` が合わず、失敗文が「このバリアントで撮った画像が無い」と言ったら、`ft_capture_element` に `variant`(`profile` と `selector` が必須)を付けて撮る**。`classifier` は既存の分類器(`findImage` のテンプレートは `DefaultClassifier`)、`label` は失敗文に出たラベルの既存のフォルダ(`vision/classifiers/<分類器>/@i/<場所>/[ラベル]/` の `[ラベル]`)。`findImage` / `findImages` の失敗文はこれを言わないので、記録の注記(`nearest template …`)の使ったテンプレート画像のファイル名を見る。既にあって合わないと言われたときは撮り足さず、画面が崩れていないかを確かめて報告する(崩れた画面を正解として取り込まないため)
- **開いた直後に自動で終わる途中の状態**(読み込み中の骨組み等)を検証しない。速い端末では検証の前に終わっている。
  途中の状態を確かめたいなら、アプリの「読み込み直す」等の操作でその状態を作ってから読む

**折りたたみ端末・物理端末・ホームボタン機などの特定のデバイスが要るシナリオは、`ios { }` / `android { }` や実行時の分岐で逃がさず、`@RequiresDevice(.foldable)` / `@RequiresDevice(.physical)` / `@RequiresDevice(.homeButton)`(外すなら `@ExcludesDevice(...)`)をクラスか `@Test` に宣言する**(条件に合うデバイスにだけ配られ、合う台が無ければ対象外で記録される。`.minOS(ios: "18")`・`.model("…*")`・`.os("iOS 27*")`・`.iosMode(.inappBoost)` / `.iosMode(.xcuitest)`(iOS のモード)も書ける。`.tag(...)` はまだ使えない)。詳細: `docs/user-docs/reference/testclass/creating_testclass_ja.md`

**クラスに属性(`@RunOnSingleMachine` / `@RunOnSingleDevice` / `@RunInOrder` + `@Order`)を付ける前に、テストを独立させられないかを先に考える**:

- テストデータは自分の範囲で用意する(書き換えるデータは `beforeEach()` / `condition` で、自分専用のアカウント・一意な名前を使う。他のテストが作ったデータに頼らない。
  `run-setup.sh` / `beforeAll()` は何度走っても・同時に走っても壊れない形で書き、片付けを合否の前提にしない)
- 順番が要る流れは、まず1つの `@Test` にまとめる。属性は必要な場合だけ(`@RunInOrder` は並列化を妨げ、失敗すると残りは実行されず、再テストもクラスの最初から。
  `@RunOnSingleDevice` は順番を決めず、防ぐのはそのクラスの中の同時実行だけ。`@RunOnSingleMachine` はマシン間の負荷分散を失う)
- `@RunInOrder` のクラスは全 `@Test` に `@Order(整数)` が必須(整数をそのまま書く・重複不可)。途中の1本だけは流せないので、確かめるときはクラスごと流し、まだ書いていない後ろは `@Draft`
- メモ(`writeMemo` 等)の範囲はテスト関数の中だけで、テスト関数の外(`beforeAll()`・`setUpDevice()`・`tearDownDevice()`・`afterAll()`・`beforeRun()`・`afterRun()`)では読み書きとも失敗になる。run 全体で共有する値は `writeRunMemo` / `readRunMemo`(マシンをまたいで1つ・排他なし・同じキーへ書くのは1か所)で、確実なのは `@RunHooks` クラスの `beforeRun()`(run 全体で1回・全シナリオより前。デバイスと compose.yaml のサーバーは使えない)で書いて各テストで読む形(`beforeAll()` はクラスごと・マシンをまたぐ run ではマシンごとに走り、別のマシンの `beforeAll()` の書き込みで値が上書きされうる。アプリやそのマシンが作る値を `beforeAll()` から渡すのは `@RunOnSingleMachine` のクラスだけにして、run 全体の値は `beforeRun()` に置く)。`beforeRun()` が走らない実行(デバッグ実行・プロファイルなしの run・dry-run)では `readRunMemo` は `""` を返す(失敗にならない)ので、読んだ直後に `thisIsNotEmpty()` で確かめる。`setUpDevice()` / `tearDownDevice()` / `afterAll()` / `afterRun()` では run メモも書けない。テスト間で値を渡せるのは `@RunInOrder` のクラスで `writeRunMemo` した場合だけ。run メモの「読んで書く」の排他は `withRunLock`(dsl-reference.md)

- 属性のコンパイルエラーが出たら、属性を足して黙らせる前に、まず属性を外してテストを独立させられないか考える

詳細: `docs/user-docs/reference/testclass/creating_testclass_ja.md`・`reference/writing/test_data_placement_ja.md`

### 4. コンパイル検証ゲート

- MCP: `ft_list_scenarios`(project 指定)を呼ぶ。自動ビルドされ、**コンパイルエラーはそのまま返る**。
  緑なら新シナリオ ID(`クラス名.S0010`)が一覧に出る。エディタ(SourceKit)の `No such module 'FTDSL'`・`Loading the standard library failed` はビルドの結果ではない。`ft_list_scenarios` / `ft_dry_run` の結果を信じる。
- CLI: `swift build --product fleetest-scenarios-<proj>`(exit code で判定。`--target` は不可 = リンクしない)。

エラーが出たら直して再検証。緑になるまで次へ進まない。

- ビルドが `Could not find target 'fleetest-scenarios-<proj>...'` で落ちたら、そのプロジェクトが
  Package.swift に未登録(手動 clone / git pull 後にありがち)。**`fleetest project sync`** でマーカー
  区間を再生成してから再検証する(Package.swift のマーカー区間は自動生成・手編集しない)。
- **コマンド名の当てずっぽうを避ける**: 存在しない名前はコンパイルエラーになるが、`fleetest api
  dsl-commands`(デバイス不要・JSON)で名前・引数・`exist` へのチェーン可否を先に引ける
  (`--name tap` / `--category scroll` で絞る)。他ツールの名前(`assertExists` `waitFor` `click`
  `sleep` `swipeUp` 等)を書くと、コンパイラが fleetest での書き方を指して落ちる。

### 4.5. dry-run ゲート(デバイス不要・数秒)

**コンパイルの次・デバイス実行の前に必ず1回**。デバイスを1台も使わずに、セレクタの構文誤りを
失敗として落とし、**アサーションが0個の expectation** と台帳に無い `#id` を ⚠️ 行で言う(どれも
コンパイルは通り、デバイス実行では「なぜか緑」になって気付けない類)。**⚠️ 行は失敗扱いではない**
(結果は passed のまま)が、放置してよい意味ではない。

- MCP: `ft_dry_run`(id=`クラス名.S0010`, project 指定)
- CLI: `fleetest run --project <proj> --dry-run --scenario <クラス名.S0010>`

⚠️ 行が出たら直してから次へ進む:

| 出る警告 | 意味 | 直し方 |
|---|---|---|
| `contains no assertions` / `no assertions at all` | 操作しただけで何も検証していない | expectation に `exist` / `textIs` / `thisIs` 等を足す |
| `no snapshot taken for this project contains this id` | その `#id` は、**ステップ2で撮ったスナップショットのどれにも無い** = 綴り誤りの疑い | スナップショットの実物と突き合わせる。まだ木を見ていない画面のものなら `ft_snapshot` を撮る(木を返した時点で台帳に入る) |

**CLI の dry-run の出力は、実行ログと同じくステップをコメントで表示する**(`ft_dry_run` の応答はコマンドで出るので、
この確認は CLI で行う)。各行を読み、1文として読めるか確かめる —— `//` で書いたメモが表示用のコメントにつながった行・
コマンドのまま出た行(コメントの書き忘れ・コメントとの間の空行や `/* */`)・ツールの内部の語が出た行があれば、`dsl-reference.md` の
「コメントの規約」に沿って直す。

id の照合は**ステップ2で木を返させた画面ぶんだけ**効く(木を返す `ft_*` が
`<プロジェクト>/.fleetest/selector-inventory.json` に貯める)。**撮らずに書いたシナリオでは
何も言わない**ので、セレクタを推測で書かない原則は変わらない。**撮った画面が一部だけでも、シナリオが使う `#id` の 3 分の 1 を超えて台帳に無いと、全部について黙る**(撮っていない画面の id を一斉に誤りと言わないため)= **警告が無いことは id が正しい証拠にならない**。ラベルとワイルドカード
(`#row_*`)は照合対象外。

### 5. 🧑 実行して意図通りか確認

ユーザーに実行してよいか確認してから(聞くときもデバイスは名前と種類で呼ぶ —「iPhone 17 Pro の Simulator で
実行してよいですか」。**Simulator・Emulator を「実機」と書かない**。報告も同じ):

- MCP: `ft_run_scenario`(id=`クラス名.S0010`, profile=実行プロファイル)。失敗すると結果が
  isError になり、失敗したステップのエラー・**失敗した瞬間の要素一覧とスクリーンショット**・
  レポートパスが返る。**直すときはまず要素一覧を読む**(画像からは `#id` を読めない)。
  そこに無いものが画面にあるなら、別ウィンドウ・システムアラートの覆いを疑う。
  **緑にするために場面・検証を削らない**。ツールやデバイスの都合で通せない場面は、その場面を別の `@Test` に分けて
  `@Draft("理由")` を付けるか(`@Draft` はクラスか `@Test` に付き、付けたテストは一括実行から外れる = 通る場面ごと外さない)、
  削った場面とその理由(失敗文)を完了報告に書く(黙って削ると、利用者には範囲の狭いテストの緑だけが見える)。
  ロケータの指紋照合による自己修復は既定で有効(`--profile` の run)。止めるときだけ `heal: false`(FM は使わない)。
  `ft_run_scenario` は iOS では常に XCUITest ブリッジで走り、既定では FM と Vision を使わない(テキストの
  可視性検証なし・`screenLooksLike` は飛ばす)。本番(`fleetest run` / `ft_start_run`)の既定は inapp-boost
  モードで可視性検証もあるので、**完了と報告する前に必ず `ft_start_run` で1回回す**(`ft_run_scenario` の緑は
  可視性検証なしの緑。開いたドロワーの下の文字・画面外の要素の検証は、ここで初めて赤になる)。
  **`ft_start_run` も MCP なので既定では FM と Vision を使わない** —— 本番と同じ可視性検証をさせるには `fmAndVision: true` を渡す。
  1台の Mac で run は同時に1本なので、同じ Mac で別の run が走っていると断られる。待つなら `waitLockSeconds` を渡す。
  `ft_start_run` はすぐ返るので、**`ft_run_status` で結果が出るまで確かめてから報告する**(結果を見ずに完了と言わない)。
  待つときは `ft_run_status` に `waitSeconds: 50` を渡す(終わった時点で返る。`sleep` や短い間隔の呼び直しで待たない)。
- 実行プロファイルに `variants`(表示条件の名前付きの一覧。外観・文字サイズ・向き)があるときは、`ft_run_scenario` に
  `variant: "<名前>"` を足して、もう一方の表示条件(ダーク・大きい文字など)でも1回確かめる。省くと宣言した最初の
  バリアントで回る。`variants` の無いプロファイルでは `variant` はエラーになる。MCP の確認は外観がアプリへ届いたかを
  確かめない(端末は dark でアプリは light のままでも緑・赤の判定は端末の値だけ)ので、本番の run でも確かめる
  (docs/user-docs/reference/project/run_profile_ja.md のバリアントの節)。
- 利用者に全部の実行を頼まれたら `ft_start_run`(profile=実行プロファイル。`fleetest run --profile` と同じで
  結果の履歴・録画が残る)。裏で始まってすぐ返るので、`ft_run_status` で進み具合と結果を引く(`waitSeconds: 50` で待つ)。

レポートで期待通りか確認する。セレクタが自己修復で通っている場合、run の終わりに修正はソースへ自動で書き戻される。
`git diff` を利用者に見せてコミットの判断を取る(DS-10「ロケータの指紋」= `docs/design/dsl-execution.md`)。

### 6. 仕様違反のバグ起票(testbase を根拠に書いたときだけ)

testbase(SC/TC 等の仕様書)を根拠に書いたシナリオが仕様どおりに動かなかったら、この SKILL.md と同じフォルダの **`defects.md`** を読んで、その手順で起票する(仕様違反を緑で隠さない)。
