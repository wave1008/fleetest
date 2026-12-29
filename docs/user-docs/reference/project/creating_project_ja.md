# テストプロジェクトの作成

[in English](creating_project.md)

テストプロジェクト(`TestProjects/<name>/`)は、1つのアプリに対するシナリオ・プロファイル・
レポートをまとめるフォルダです。このページでは、プロジェクトの構成と、プロジェクトを管理するコマンドを説明します。

## 構成

```
TestProjects/SampleApp/
├── profiles/
│   ├── apps/ios-app.json          # アプリプロファイル(/fleetest-profiles = `profile setup` が作る。create 直後は無い)
│   └── runs/ios-run.json          # 実行プロファイル(`profile setup` が作る。アプリ+各自マシンを名乗るデバイス一覧+実行時設定)
├── scenarios/                     # Swift DSL
│   ├── _Main.swift                # ランナーへの委譲(編集不要)
│   └── _disabled/                 # コンパイル対象外の退避場所(生成失敗コードの隔離先など)
├── reports/                       # シナリオごとの Markdown レポート
├── results/                       # 実行結果の JSON データベース(results_analysis_ja.md 参照)
└── .fleetest/                      # ロケータのフィンガープリント等(プロジェクト別の状態)
```

プロジェクトごとに専用の SPM ターゲット `fleetest-scenarios-<name>` があるため、あるプロジェクトで
コンパイルエラーが起きても、他のプロジェクトは影響を受けません。`_Main.swift` はターゲットとシナリオランナーを
つなぐだけのファイルで、通常は編集不要です。

## 2つのパッケージ構成

`Package.swift` から fleetest を参照する構成には、次の2種類があります。

- **外部パッケージ構成**(`/fleetest-setup` の既定): 作業フォルダに、
  fleetest のクローンへ SPM で依存する `Package.swift` を置く構成です(`fleetest init` で生成します)。
  `TestProjects/` の中身は作業フォルダ側にあり、ツールのクローンとは分かれているため、
  ツールを更新してもシナリオやプロファイルは変更されません。
- **クローン構成**: fleetest のクローンの中で直接作業し、`TestProjects/` もその中に
  置かれます。主にツール本体の開発時に使う構成です。

`fleetest init` は外部パッケージ構成(`Package.swift` + 最初のテストプロジェクト)を生成します。
`--no-project` を付けると、プロジェクトは作らず、`Package.swift` と空の `TestProjects/` だけを作ります。
fleetest のインストールではこの方法を使い、`project1` プロジェクトは後から `/fleetest-profiles` か VSCode 拡張が作ります。
`--no-project` は `--name` と併用できません。

依存先は、`--fleetest-path` ならローカルのクローン(`.package(path:)`)、`--fleetest-url` なら git の URL で指定します。
`--fleetest-url` を使うときは、追従するブランチを `--fleetest-branch` で指定できますが、既定の `main` は開発中の版です。
通常は、セットアップで作ったクローンを `--fleetest-path` で指定してください。

## プロジェクトの管理

| コマンド | 説明 |
|---|---|
| `fleetest project create <name>` | 新しいテストプロジェクトを作成し `Package.swift` に登録する(プロファイルは作らない。プロファイルは `/fleetest-profiles` で作る) |
| `fleetest project list` | テストプロジェクトの一覧と `Package.swift` への登録有無を表示する |
| `fleetest project sync` | `TestProjects/` を走査して `Package.swift` のマーカー区間を再生成する(手動コピーや `git pull` の後に実行する) |
| `fleetest project copy <source> <newName>` | プロジェクトを新しい名前で複製し `Package.swift` に登録する。実行結果とキャッシュ(`reports/`・`results/`・`.fleetest/`)は複製されないので、複製先には過去の実行の記録が無い |
| `fleetest project rename <oldName> <newName>` | プロジェクトのディレクトリを改名し `Package.swift` を更新する |
| `fleetest project lint-selectors [--project <project>] [--contract <contract>]` | シナリオ内の `#id` セレクタと契約(`ui-contract.md`)のずれを検査する(対象は `#id` だけで、ローカライズで変わるラベルは対象外)。`--contract` の既定は `TestProjects/<name>/docs/ui-contract.md`(無ければエラー) |
| `fleetest project delete <name> --yes` | プロジェクトのディレクトリをゴミ箱へ移し(完全には削除しない)、`Package.swift` から除く。`--yes` は必須で、付けなければ何も削除されない |

`Package.swift` のマーカー区間(`// === fleetest projects begin/end ===` の間)は
`create`/`sync` がすべて書き直すので、手動で編集しないでください。

## シナリオで使う依存パッケージを追加する

シナリオからは Foundation などのシステムのモジュールと `FTDSL` をそのまま import できます。
それ以外の Swift パッケージや、複数のプロジェクトで共有する自前のターゲットを使うときは、
`Package.swift` の2箇所に書きます。

1. パッケージ自体を `Package` の `dependencies:` に追加する(SwiftPM の通常の書き方)
2. 使うプロジェクトの名前をキーにして、`fleetestScenarioDependencies` に依存を追加する

```swift
let fleetestScenarioDependencies: [String: [Target.Dependency]] = [
    "myapp": [
        .product(name: "SwiftOTP", package: "SwiftOTP"),
        "SharedHelpers",                 // 同じ Package.swift で定義した自前のターゲット
    ],
]

let package = Package(
    ...
    dependencies: [
        .package(path: "../fleetest"),
        .package(url: "https://github.com/<owner>/SwiftOTP", from: "<version>"),
    ],
    ...
```

`fleetestScenarioDependencies` はマーカー区間の外にあるので、`create`/`sync` を実行しても書き換えられません
(宣言が無い `Package.swift` には、`create` / `sync` が空の宣言を追加します)。キーがプロジェクト名と一致しない
依存は使われないため、`sync` が警告を出します。

追加した依存パッケージのビルド(マクロやビルドプラグインを含む)は、シナリオのサンドボックスの外で動きます。
信頼できるパッケージだけを追加してください。

## プロジェクト名の制約

プロジェクト名は SPM ターゲット名になるため `^[A-Za-z0-9_][A-Za-z0-9_-]*$` に従う必要があります
(日本語は使えません)。この制約があるのはプロジェクト名だけです。シナリオ内の `@TestClass` のクラス名には、
このドキュメントの例のように日本語を使えます。

## `--project` の解決

多くのコマンドは `--project <name>` を受け付けます。省略時は次の順で解決されます。

1. `TestProjects/` にプロジェクトが1つだけならそれを使う
2. それ以外なら、設定済みのデフォルトプロジェクトを使う
3. それも無ければ、`project1` という名前のプロジェクトがあればそれを使う
4. どれも無ければ、候補一覧付きのエラーで停止する

## `project1` プロジェクト

VSCode 拡張は、起動時に `TestProjects/project1/` が無いか空の場合、`fleetest project create project1`
を実行して作成します。`fleetest.project` が空のときは、この `project1` が最初に選択されます。シナリオはすぐに置けますが、
作成直後はシナリオもプロファイルも無いので、プロファイルは `/fleetest-profiles` か `fleetest profile setup` で作ってください。
別の名前で作ったプロジェクトを使うときは、拡張の「プロジェクトを選択」か `fleetest.project` で切り替えます。

### Link
- [index](../../index_ja.md)
