# アンインストール

[in English](uninstall.md)

fleetest のアンインストールの手順です。

## AIアシスタントに依頼する

AIアシスタントへ次のように指示すると、下の手順をまとめて実行してくれます。

```text
../fleetest/docs/user-docs/uninstall_ja.md の手順で fleetest をアンインストールして。
```

## 0. ランナー機(使っている場合)

リモートのランナー機を使っているときは、手元の fleetest を削除する前に、ランナー機に作られた fleetest 用のフォルダを削除します。

```bash
../fleetest/.build/debug/fleetest remote teardown <マシン名>
```

このコマンドは、ランナー機のベースディレクトリ(既定は `~/fleetest-runner/`)を完全に削除します。削除の前に確認を求めるため、確認に答えられない環境(AIアシスタントからの実行など)では中止されます。その場合は、削除してよいことを確認してから `--yes` を付けて実行します。

iOS 実機を使うために、ランナー機に署名用のキーチェーンを作った場合は、ランナー機でそのキーチェーンも削除します
(署名の鍵が入っています)。

```bash
security delete-keychain ~/Library/Keychains/fleetest-signing.keychain-db
```

## 1. VSCode 拡張

VSCode の拡張ビューからアンインストールし、`Developer: Reload Window` を実行して拡張を止めます
(拡張が動いていると、fleetest のプロセスを止めても、拡張が起動し直してしまいます)。

## 2. fleetest のプロセスを止める

`scripts/compose.yaml` のサービスを使っていた場合は、先にサービスを止めて削除します。プロセスを止める前の、作業フォルダとクローンが残っているうちに行ってください。

```bash
../fleetest/.build/debug/fleetest services down     # 作業フォルダのサービスを止める
../fleetest/.build/debug/fleetest services reset    # コンテナ・ネットワーク・名前付きボリューム・控えを消す
```

`services up` で常駐させたサービスが残っている場合は、`services reset --force` を実行します。
プロジェクトが複数あるときは、`--project <名前>` を付けてプロジェクトごとに実行します。

自分でビルドしたイメージと取得したイメージはコンテナランタイム側に残るので、不要なら `container image rm <名前>` /
`docker image rm <名前>` で削除します(例: `ghcr.io/wave1008/sut-ec-mobile-server:latest`・`postgres:16-alpine`)。

次に、この Mac で動いている fleetest のプロセスをすべて止めます。作業フォルダは区別しないので、他の作業フォルダで
使っている fleetest も止まります。

```bash
pgrep -fl 'fleetest-mcp|/fleetest (api|run|bridge|devices)|fleetest-(simstream|androidstream|devicepoll)|xcodebuild.*FleetestRunner'
pkill  -f 'fleetest-mcp|/fleetest (api|run|bridge|devices)|fleetest-(simstream|androidstream|devicepoll)|xcodebuild.*FleetestRunner'
```

## 3. 作業フォルダとクローン

VSCode を終了してから、作業フォルダと fleetest のクローンを Finder や `rm` で削除します。
クローンは、既定では作業フォルダの隣の `fleetest` にあり、ビルドフォルダを含めて数 GB あります。
削除しても `.build` がまた作られる場合は、fleetest のプロセスが残っています。手順2に戻って止めてください。

## 4. 残るファイル

- `~/.fleetest`(この Mac での実行の記録など)、`~/Library/Logs/fleetest`(ログ)、`~/Library/Caches/fleetest` が残ります。不要なら削除します。
- `~/.config/fleetest/`(設定と、この Mac だけのテストデータ)が残ります。**`dataset/` や `secrets/<プロジェクト>.env`(compose.yaml が参照する秘密情報)にパスワードなどの秘密情報を書いている場合は、
  必ず削除してください**。
- VSCode のユーザー設定 `fleetest.language` が残ります(拡張を削除していれば、残っていても影響はありません)。
- fleetest のために作った仮想デバイスも残ります。不要なら、Xcode の「Devices and Simulators」や Android Studio の
  Device Manager から削除します。

## 5. AIアシスタントの MCP 登録

Claude Code の登録(`.mcp.json`)は、作業フォルダを削除すると一緒に消えます。Codex など、AIアシスタント自身の設定に
登録した場合は、その登録も削除します。Codex では次のコマンドを実行します。

```bash
codex mcp remove fleetest
```

### Link
- [index](index_ja.md)
