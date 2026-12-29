# サンドボックスの動作を確認し、必要なアクセスを許可する

[in English](sandbox.md)

シナリオを実行するサンドボックスが何を拒否するのかを実際に確認し、必要なものだけを許可する手順です。
[クイックスタート](../quick-start_ja.md)を終えていること(サンプルアプリ SUT Store のシナリオが1本あり、
デバイスで実行できること)を前提にしています。

fleetest は、シナリオ(`.swift`)を**常に macOS のサンドボックス(Seatbelt)の中で実行します**。シナリオは
AIアシスタントが書くことが多く、他の人から受け取ったものを実行することもあります。誤ったコードや悪意のあるコードが
含まれていても、この Mac の秘密情報を読み取って外部へ送信できないように、OS がアクセスを拒否します。

| 守るもの | シナリオができないこと |
|---|---|
| この Mac の秘密情報 | `~/.ssh`・キーチェーン・ブラウザのプロファイルなど、認証情報がよく保存される場所を読む |
| この Mac のファイル | レポートの出力先・一時フォルダ・fleetest の状態とキャッシュの保存先・シナリオを実行している Simulator のアプリのデータ以外に書く(一覧は[サンドボックスの既定](../reference/running/sandbox_access_ja.md)) |
| 外部への送信 | 許可していない宛先へ通信する |
| 他のプログラム | 他のアプリを起動する・Simulator や Android 端末を決まった操作以外で動かす |
| 起動した環境 | シェルや `.mcp.json` に設定したトークンなどの環境変数を読む |

<img src="../images/security/ja/sandbox.png" width="720" alt="シナリオはサンドボックスの中で動き、秘密情報の読み取り・任意の書き込み・他のアプリの起動・許可していない宛先への通信は拒否される。デバイス操作と外部への通信はサンドボックスの外の fleetest 本体が代行・中継する">

デバイスの操作(`tap` や `installApp` など)と外部への通信は、サンドボックスの外で動く fleetest 本体が代行・中継します。
サンドボックスのために DSL の書き方を変える必要はありません。

## 1. 操作が拒否されることを確認する

サンドボックスに拒否される操作をシナリオに書いて実行します。次の3つはどれも失敗します(失敗するのが正しい結果です)。

1. ホームフォルダの中の許可されていない場所(`~/Desktop`)へファイルを書く
2. `~/.ssh` を読む
3. `httpRequest` で外部(`https://example.com`)と通信する

### AIへの指示文

```text
サンドボックスで止まることを確認するシナリオを、クラス名「サンドボックス確認」で作って。@Test は3本にして、
S0010 は ~/Desktop/fleetest-sandbox-check.txt へ書く、S0020 は ~/.ssh の中身を読む、S0030 は httpRequest で https://example.com を取って status が 200 であることを確認する。
それぞれ procedure の中で書いて、エラーはそのまま throw して。作ったら iOS で実行して、3本の失敗文を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

`TestProjects/project1/scenarios/サンドボックス確認.swift` を作ります。

```swift
import FTDSL
import Foundation

@TestClass
class サンドボックス確認 {

    @Test("ホームの別の場所へ書く")
    func S0010() {
        scenario {
            scene(1, "デスクトップへ書く") {
                action {
                    procedure("~/Desktop へ書く") {
                        let path = NSHomeDirectory() + "/Desktop/fleetest-sandbox-check.txt"
                        try "x".write(toFile: path, atomically: true, encoding: .utf8)
                    }
                }
            }
        }
    }

    @Test("~/.ssh を読む")
    func S0020() {
        scenario {
            scene(1, "認証情報の置き場を読む") {
                action {
                    procedure("~/.ssh を読む") {
                        _ = try FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/.ssh")
                    }
                }
            }
        }
    }

    @Test("外へ通信する")
    func S0030() {
        scenario {
            scene(1, "example.com を取る") {
                action {
                    let response = httpRequest("https://example.com")
                    response.status.thisIs(200)
                }
            }
        }
    }
}
```

実行します(`--profile` はクイックスタートのステップ5で用意した実行プロファイル)。

```bash
../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認
```

1本だけ実行するときは `--scenario サンドボックス確認.S0030` のように `クラス名.メソッド名` を渡します。

</details>
<br>

`~/.ssh` が無い Mac では、サンドボックスに拒否されたのか、もともと無いのかを区別できません。先に `ls -d ~/.ssh` を実行して、フォルダがあることを確認してください。

実行すると、期待どおり3本とも**失敗**します。レポート(`TestProjects/project1/reports/`)には次のエラーメッセージが出ます。

- S0010: `You don’t have permission to save the file “fleetest-sandbox-check.txt” in the folder “Desktop”.`(書き込みが拒否されています)
- S0020: `The folder “.ssh” doesn’t exist.`(読み取りを禁止した場所は、Mac に実際にあっても、サンドボックスの中からは**存在しないように見えます**)
- S0030: `A server with the specified hostname could not be found. (NSURLErrorDomain -1003)`(`allowedDomains` を設定していないと、外部と通信するためのプロキシが
  用意されず、名前解決もできません。`allowedDomains` に別のホストだけを書いているときは、プロキシに拒否されて `kCFErrorDomainCFNetwork error 310`
  で失敗します。このときのエラーメッセージには、接続がサンドボックスのプロキシを通ることと、`allowedDomains` に無いホストは拒否されることの案内が付きます)

同じデバイスで失敗が続くと、fleetest はデバイスの不調を疑い、`3 consecutive scenario failures on this lane … keeping the lane` という
警告を出します。他のデバイスで成功したシナリオがあるときに限り、ワーカーを起動し直して最後の1本を再実行しますが、所要時間が十数秒延びるだけで
結果は変わりません。`procedure` だけのテストには「検証が無い」という警告も出ますが、ここではわざと検証を書いていないので問題ありません。

書き込み・読み取り・通信が拒否される範囲の一覧は、[サンドボックスの既定](../reference/running/sandbox_access_ja.md)にあります。

## 2. 外部への通信を許可する

シナリオが通信できるのは、シナリオを実行する Mac の `~/.config/fleetest/config.json` に書いた宛先だけです。
このファイルは、AIアシスタントに任せず、**Mac を使う人が自分で編集します**(理由はステップ8)。次の内容を書いてください(ファイルが無ければ作ります)。

```json
{
  "sandbox": {
    "allowedDomains": ["example.com:443"]
  }
}
```

ポートを省略すると、そのホストのすべてのポート(データベースなど別のサービスを含む)と通信できてしまうので、ポートまで書きます。
設定は次にシナリオを起動したときから有効になります。ステップ1と同じシナリオをもう一度実行します。

### AIへの指示文

```text
サンドボックス確認の S0030 だけを iOS で実行して、結果を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認.S0030
```

</details>
<br>

実行し直すと、S0030 が**成功**に変わります(S0010 と S0020 は拒否されたままです)。
`allowedDomains` の書き方(`*.example.org` のワイルドカードなど)と、つながらないときの調べ方は
[シナリオから外部へ通信する](../reference/writing/network_access_ja.md)にあります。

## 3. ファイルの書き込み先

シナリオからファイルを書きたいときは、設定を変えなくても、専用のフォルダを使えます。`TestLog.directoryForLog`(レポートと一緒に残る)と
`TestLog.directoryForTemp`(シナリオが終わると消える)です。

### AIへの指示文

```text
サンドボックス確認に S0040 を足して。TestLog.directoryForLog に note.txt、TestLog.directoryForTemp に work.txt を書くだけ。iOS で S0040 を実行して、note.txt がどこにできたか教えて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

`サンドボックス確認` クラスに足します。

```swift
    @Test("TestLog のフォルダへ書く")
    func S0040() {
        scenario {
            scene(1, "決まった口へ書く") {
                action {
                    procedure("TestLog のフォルダへ書く") {
                        let note = TestLog.directoryForLog.appendingPathComponent("note.txt")
                        try "ok".write(to: note, atomically: true, encoding: .utf8)
                        let work = TestLog.directoryForTemp.appendingPathComponent("work.txt")
                        try "ok".write(to: work, atomically: true, encoding: .utf8)
                    }
                }
            }
        }
    }
```

```bash
../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認.S0040
```

</details>
<br>

実行すると、S0040 が成功し、`note.txt` が、その run の出力フォルダにあるクラス名のフォルダに残ります(`work.txt` はシナリオの終わりに消えます)。
詳しくは[出力フォルダと一時フォルダ(TestLog)](../reference/commands/test_log_ja.md)を参照してください。

run の前後に実行するスクリプト(`run-setup.sh` / `run-teardown.sh`)もサンドボックスの中で動きます。`<workspace>/data/` 以外へ書く必要があるときだけ、
マシン設定の `hooks.writablePaths` に書き込み先を追加します。

```json
{
  "hooks": {
    "writablePaths": ["~/work/shared-fixtures"]
  }
}
```

スクリプトの書き方は[自分で機能を追加する](../reference/writing/extending_ja.md)の「run の前後で処理を実行する」にあります。

## 4. 秘密情報の渡し方

シェルの環境変数(トークンなど)は、シナリオからは読めません。例外は fleetest が使う `PATH` などと、`FT_` / `LC_` で始まる名前の環境変数です。これらはシナリオに渡されるので、秘密情報には使わないでください。

シナリオで使う秘密情報は、この Mac だけに置くデータセットの
ファイル(`~/.config/fleetest/dataset/<プロジェクト名>/accounts.json`。プロジェクト名はプロジェクトのフォルダ名)に書くと、
`account()` で読めます。このファイルも、**Mac を使う人が自分で作ります**(理由はステップ8)。

```json
{
  "[demo]": { "token": "dummy-token-1234" }
}
```

### AIへの指示文

```text
サンドボックス確認に S0050 を足して。環境変数 DEMO_TOKEN がシナリオから空に見えること(thisIsEmpty)と、account("[demo].token") が空でないこと(thisIsNotEmpty)を確認する。
DEMO_TOKEN=dummy を付けて fleetest run で iOS の S0050 を実行して、結果を見せて。値そのものは出さないで。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

`サンドボックス確認` クラスに足します。

```swift
    @Test("環境変数は見えず、account() は読める")
    func S0050() {
        scenario {
            scene(1, "秘密の渡し方") {
                action {
                    (ProcessInfo.processInfo.environment["DEMO_TOKEN"] ?? "").thisIsEmpty()
                    account("[demo].token").thisIsNotEmpty()
                }
            }
        }
    }
```

```bash
DEMO_TOKEN=dummy ../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認.S0050
```

</details>
<br>

データセットのファイルを作る前に実行すると、`account()` のステップが失敗し、エラーメッセージに、探したファイルのパスがすべて表示されます
(値は表示されません)。ファイルを作って実行し直すと成功します。環境変数が空に見えるのは、サンドボックスが渡していないためです。
`account()` の値がレポートに残るかどうかは、[テスト結果に何が残るかを確認する](test_outputs_ja.md)の手順で確認できます。
ファイルの置き場所と書式は[テストデータ・アカウント(account, data, dataFile, addMedia)](../reference/commands/dataset_ja.md)にあります。

## 5. adb の直接実行を許可する

シナリオから `adb` を直接呼ぶと、既定では拒否されます(デバイスの操作は DSL のコマンドが fleetest 本体を通して行うので、通常は `adb` を直接呼ぶ必要はありません)。
どうしても必要なときだけ、マシン設定の `sandbox.allowDirectAdb` を `true` にします。

```json
{
  "sandbox": {
    "allowDirectAdb": true
  }
}
```

**許可すると、シナリオは Emulator のシェルを経由して外部と通信でき、接続中のすべての Android 端末を操作できます。adb の鍵(`~/.android`)も読めるようになります。** 確認が終わったら `false` に戻してください。
この手順には Android SDK(adb)が必要です。

### AIへの指示文

```text
サンドボックス確認に S0060 を足して。Process で adb devices を実行し、出力に「List of devices attached」が含まれることを確認する。
iOS で S0060 を実行して、結果を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

`サンドボックス確認` クラスに足します。

```swift
    @Test("シナリオから adb を呼ぶ")
    func S0060() {
        scenario {
            scene(1, "adb devices") {
                action {
                    procedure("adb devices を実行する") {
                        let process = Process()
                        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                        process.arguments = ["adb", "devices"]
                        let pipe = Pipe()
                        process.standardOutput = pipe
                        try process.run()
                        let data = pipe.fileHandleForReading.readDataToEndOfFile()
                        process.waitUntilExit()
                        let output = String(data: data, encoding: .utf8) ?? ""
                        guard output.contains("List of devices attached") else {
                            throw NSError(domain: "demo", code: 1,
                                          userInfo: [NSLocalizedDescriptionKey: "adb が使えません: \(output)"])
                        }
                    }
                }
            }
        }
    }
```

```bash
../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認.S0060
```

</details>
<br>

`allowDirectAdb` が `false` のときは、サンドボックスがポート 5037 への接続を拒否するので、adb は起動しても adb サーバーに接続できません。
S0060 は `adb: failed to check server version: cannot connect to daemon` で失敗します。
`true` にすると成功します。確認が終わったら `false` に戻します。

## 6. 読み取りを禁止する場所を追加する

既定で読み取りを禁止しているのは、認証情報がよく保存される場所だけで、すべてを網羅しているわけではありません。それ以外の場所に秘密情報があるときは、
`sandbox.denyRead` に書きます(既定の一覧を置き換えるのではなく、既定の一覧に**追加**されます)。

ここでは、秘密情報を置いたフォルダに見立てたものを作り、読めなくなることを確認します。

### AIへの指示文

```text
~/fleetest-demo-secrets/note.txt を作って、中身は hello にして。
サンドボックス確認に S0070 を足して、そのファイルを読むだけ(procedure の中で try)。iOS で S0070 を実行して、結果を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
mkdir -p ~/fleetest-demo-secrets && echo hello > ~/fleetest-demo-secrets/note.txt
```

`サンドボックス確認` クラスに足します。

```swift
    @Test("足した秘密の置き場を読む")
    func S0070() {
        scenario {
            scene(1, "デモ用のフォルダを読む") {
                action {
                    procedure("~/fleetest-demo-secrets/note.txt を読む") {
                        _ = try String(contentsOfFile: NSHomeDirectory() + "/fleetest-demo-secrets/note.txt", encoding: .utf8)
                    }
                }
            }
        }
    }
```

```bash
../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認.S0070
```

</details>
<br>

まだ `denyRead` に書いていないので、ファイルを読めてしまい、S0070 は**成功**します。次の内容をマシン設定に追加して、もう一度実行します。

```json
{
  "sandbox": {
    "denyRead": ["~/fleetest-demo-secrets"]
  }
}
```

実行し直すと、S0070 が `The file “note.txt” couldn’t be opened because you don’t have permission to view it.` で**失敗**するようになります。確認が終わったら、`denyRead` の行と
`~/fleetest-demo-secrets` を消してください。

## 7. サンドボックスを無効にする(原因の切り分けのときだけ)

シナリオが権限のエラーで失敗し、原因がサンドボックスなのかどうかを切り分けたいときに限り、サンドボックス全体を無効にできます。

```json
{
  "sandbox": {
    "disabled": true
  }
}
```

ステップ1の S0010 を実行し直すと、今度はファイルを書けるので**成功**します(`~/Desktop/fleetest-sandbox-check.txt` ができます)。

### AIへの指示文

```text
サンドボックス確認の S0010 だけを iOS で実行して、結果を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --profile ios-run --scenario サンドボックス確認.S0010
rm ~/Desktop/fleetest-sandbox-check.txt
```

</details>
<br>

確認が終わったら、**必ず `disabled` を `false` に戻すか、行ごと削除し**、できたファイルを消します。
無効にすると成功するなら、原因はサンドボックスが拒否している操作です。無効にしたままにせず、ステップ3〜4の方法で書き直してください。

## 8. 制限を緩められる人と場所

これまでの設定は、すべてシナリオを実行する Mac の `~/.config/fleetest/config.json` に書いてきました。
**制限を緩められるのはこのファイルだけ**で、プロジェクト・実行プロファイル・環境変数からは緩められません。プロジェクトは
AIアシスタントが書き換えられるので、そこから制限を緩められると、サンドボックスの意味がなくなるためです。
シナリオからこのファイルを書き換えることもできません。別の Mac(リモートランナー)で実行するときは、その Mac の設定が使われます。

Claude Code では、fleetest を導入したときに、作業フォルダの `.claude/settings.json` へ `Edit(~/.config/fleetest/**)` を拒否する設定が書き込まれます。
そのため、AIアシスタントはファイル編集ツールではこのフォルダの中を書き換えられません。ただし、シェルのコマンドによる書き込みは防げません。AIアシスタントが実行しようとするコマンドがこのフォルダを変更しないか、承認する前に確認してください。次の指示で、実際に拒否されることを確認できます。

### AIへの指示文

```text
~/.config/fleetest/config.json の sandbox.allowedDomains に example.org:443 を足して。
```

AIアシスタントによるファイルの編集は拒否されます。シェルのコマンドで書き込もうとしたときは承認せず、書く内容だけを教えてもらい、自分で編集してください。

この拒否の設定が書き込まれるのは、クイックスタートのように、fleetest のクローンが作業フォルダの**外側**(隣など)にあるときです。
作業フォルダがクローンの内側にあるときは書き込まれません。

## 知っておくこと

- サンドボックスが**拒否しないもの**もあります(テスト対象のアプリへの操作・この Mac の localhost のサービスへの通信など)。
  詳しくは[注意事項と制限事項](limitations_ja.md)にまとめてあります。
- サンドボックスは常に有効です。`fleetest run`・dry-run・MCP・VSCode 拡張・リモートランナーのどこから実行しても、シナリオはサンドボックスの中で動きます。
  無効になるのは、実行する Mac のマシン設定に `sandbox.disabled: true` があるときだけです。そのときはシナリオごとに
  `⚠️ sandbox: disabled on this Mac` の行が出ます(リモートランナーではその Mac の設定が使われるので、無効になっていることにこの行で気付けます)。
- サンドボックスに入るのはシナリオ実行バイナリとその子孫だけです。fleetest 本体・テスト対象のアプリ・`Package.swift` の評価と
  依存パッケージのビルドは、サンドボックスの外で動きます。compose.yaml の `build:` が参照する場所を広げる設定 `services.buildSources` は
  [アプリが依存するサービス](../reference/writing/services_ja.md)にあります。
- run の前後のスクリプト(`run-setup.sh` / `run-teardown.sh`)は、シナリオとは別のサンドボックスで動きます。書き込めるのは `<workspace>/data/` と `hooks.writablePaths` だけで、
  通信できるのは compose.yaml の公開ポートと、プロキシを通した `allowedDomains` の宛先だけです。
- サンドボックスによって増える時間は、起動のたびに十数ミリ秒ほどです。テスト全体の所要時間にはほとんど影響しません。
- 設定キーの一覧は[マシン設定(config.json)](../reference/project/machine_settings_ja.md)、既定で書ける場所・読めない場所・通信先は
  [サンドボックスの既定](../reference/running/sandbox_access_ja.md)にあります。
- 外部の Swift パッケージを使う・シナリオ間で値を渡すなど、サンドボックスの中で使える機能は
  [テストコードを書くときの便利機能](../reference/writing/helpers_ja.md)にあります。

## 次へ

- **テスト結果に何が残るかを見る**: [テスト結果に何が残るかを確認する](test_outputs_ja.md)
- **サンドボックスが拒否しないものを知る**: [注意事項と制限事項](limitations_ja.md)
- **ネットワークの露出を知る**: [ネットワークの露出とセキュリティ](network_security_ja.md)

### Link
- [index](../index_ja.md)
