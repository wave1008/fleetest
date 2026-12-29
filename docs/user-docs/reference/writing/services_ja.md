# アプリが依存するサービス(compose.yaml)

[in English](services.md)

テスト対象のアプリが DB・API・スタブサーバーなどを必要とするときは、
`TestProjects/<プロジェクト>/workspace/scripts/compose.yaml`(`run-setup.sh` と同じ `scripts/`)に宣言します。
fleetest が **run ごとにサービスを起動し、run が終わると停止します**。サービスの起動が完了する(`healthcheck` が成功する)のを待って `run-setup.sh` を実行し、
`run-teardown.sh` の後にサービスを停止します。ファイルが無ければ何もしません。

サービスが起動するのは、`fleetest run`・VS Code 拡張からの実行・MCP の `ft_start_run` のときです。`ft_run_scenario`(シナリオを1本だけ実行)と `--dry-run`
では起動しません。探索のためにサービスを起動しておくには、`fleetest services up` を使います
([手動で起動・停止する](#手動で起動停止する))。[リモートランナー](../../fleet/remote_runners_ja.md)へ送った run では、
サービスは**ランナー機で**、そのマシンのランタイムと設定を使って起動します。

## ランタイム

Docker(Rancher Desktop・Docker Desktop など。unix ソケット経由)か、Apple Container(`container` コマンド)を使います。
どちらを使うかを固定するには、この Mac の `~/.config/fleetest/config.json` に書きます。

```json
{
  "services": { "runtime": "docker" }
}
```

`runtime` は `"docker"` か `"apple"` です。未設定なら Docker → Apple Container の順に探し、**使えるものがちょうど1つ**ならそれを
使います。両方が使えるとき(Docker が動いていて、Apple Container のシステムサービスも起動しているとき)は自動では選ばず、
`runtime` での指定を求めるエラーで止まります。Apple Container のシステムサービスを自動で起動するのは、Docker が使えないときだけです。

## 例

```yaml
services:
  db:
    image: postgres:16
    environment:
      POSTGRES_PASSWORD: ${DB_PASSWORD}
      # Apple Container のボリュームは根に lost+found があり initdb が拒否するので、サブディレクトリを使う
      PGDATA: /var/lib/postgresql/data/pgdata
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "postgres"]
      interval: 2s
      retries: 30
    volumes:
      - dbdata:/var/lib/postgresql/data
  api:
    image: example/api:latest
    depends_on:
      db:
        condition: service_healthy
    ports: ["127.0.0.1:8080:8080"]
    environment:
      API_TOKEN: ${API_TOKEN}

volumes:
  dbdata:
```

アプリとシナリオは、`127.0.0.1:8080` で `api` に接続できます(Android Emulator のアプリからは `10.0.2.2:8080`)。

## 書けるもの

書き方は Compose と同じです。

- `services.<name>` の下: `image` または `build`・`command`・`entrypoint`・`environment`・`env_file`・`ports`・`expose`・`volumes`・
  `depends_on`(`condition`: `service_started` / `service_healthy` / `service_completed_successfully`)・`healthcheck`・
  `stop_grace_period`・`working_dir`・`user`・`mem_limit`・`cpus`・`tmpfs`・`init`・`platform`・`labels`・`networks`。
- `services.<name>` の下の `x-fleetest-stub: true`(fleetest 独自): そのサービスの応答を、シナリオの
  [`stub`](../commands/stub_ja.md) や [`fake`](../commands/fake_ja.md) で差し替えたり、
  [アプリが送ったリクエスト](../commands/received_requests_ja.md)を確認したりできるようにします。TCP のポートを `ports` で公開している必要があります。
- トップレベルの `x-fleetest-fakes`(fleetest 独自): 本物のサーバーを用意できないサービスを、フェイクだけで動かします。`payment: "127.0.0.1:9090"` のように
  サービスの名前とアドレスを書きます。コンテナは起動せず、fleetest がそのアドレスでリクエストを受け取ります
  ([本物のサーバーが無い場合](../commands/fake_ja.md#本物のサーバーが無い場合))。`{port: "127.0.0.1:9090", forwardTo: "https://staging.example.com"}` のように書くと、
  差し替えていないリクエストを外部のサーバーに送ります。書き込みのリクエストは、`forwardWrites` に書いたものだけを送ります([外部のサーバーを使う場合](../commands/stub_ja.md#外部のサーバーを使う場合))。
- トップレベル: `networks` と `volumes`。`version` と、`x-fleetest-` で始まらない `x-*` は無視し、無視したことを1行で知らせます。`x-fleetest-` で始まるキーのうち、トップレベルに書けるのは `x-fleetest-fakes` だけです。`x-fleetest-stub` などを書くとエラーになります。
- **書けないもの**: `restart`・`privileged`・`cap_add`・`network_mode`・`extra_hosts`・外部ネットワークと、ホストの任意のパスの bind マウントです。
  bind マウントできるのは、`scripts/` とその下(`:ro` を付けて読み取り専用にする必要があります)か、`data/` フォルダそのものだけです(`data/` の下のファイルやフォルダは指定できません)。Apple Container では、追加のネットワーク(`networks`)も書けません。未知のキーや型があると、
  問題の箇所を示すエラーになり、run は始まりません。
- **相対パス**(bind マウントの元・`env_file`・`build.context`)は、`workspace/`(`scripts/` の親)を基準にします。
  Docker Compose と違い、compose.yaml のあるフォルダが基準ではありません。`build: ./scripts/api`・`./scripts/init:/init:ro`・
  `./data:/data` のように書きます(`dockerfile` は build の context が基準です)。
- **値の読み方**: クォートの無い値が真偽値になるのは `true` / `false` だけです。`yes`・`no`・`on`・`off` や `33:33` は、書いたとおりの文字列として読みます。
  `stop_grace_period` は `30s` や `1m30s` のように単位を付けて書きます。
- **`build.network`** は `none` だけを書けます(ビルド中の通信を切ります)。Apple Container ではビルド中の通信を切れないので、書くとエラーになります。
- **使えない名前**: サービス名の `relay`・`udpcheck` と、ネットワーク名の `egress` は、fleetest が内部で使うので指定できません。

## 規則

- **実行中のコンテナは、外部ネットワークと通信できません。** 例外は、この Mac の設定 `sandbox.allowedDomains` に書いたドメインで、
  fleetest のプロキシを通して通信できます(コンテナには環境変数 `HTTP_PROXY` / `HTTPS_PROXY` / `NO_PROXY` が設定されます)。
  書き方は[シナリオから外部へ通信する](network_access_ja.md)にあります。この制限は `build:` のビルドには適用されず、ビルド中は外部と通信できます。
  閉域網では、事前にビルドしたイメージを `image:` に指定してください。
- **公開ポート(`ports`)は、`127.0.0.1` だけで接続を受け付けます**(実機を使う場合は、下の「実機」の節を参照してください)。`"127.0.0.1:8080:8080"` のように `127.0.0.1:` まで書いてください。省略すると拒否されます。
- **イメージは、手元に無いときだけ取得します。** 取得はランタイムが直接行うので、初回は外部ネットワークへの接続が必要です。自分で `container build` / `docker build` したイメージも、同じ名前を `image:` に書けば、取得せずにそのまま使います。手順は[アプリが依存するサーバーを用意する](../../own_app/preparing_server_ja.md)にあります。
- **`build:`** の context は、`scripts/` の下か、この Mac の設定 `"services": {"buildSources": ["<dir>", …]}` に書いた
  場所に置きます(読み取り専用でマウントしてビルドします)。Apple Container では、`/private/` で始まるパスは使えません。ビルドの入力が変わっていなければ、再ビルドしません。
  **Apple Container のビルドは、既定で 2 CPU・メモリ 2 GB のビルダー VM の中で動きます。** この割り当てでは、Gradle や Maven のビルドが
  極端に遅くなったり止まったりします。run の前に一度だけ、次のコマンドで増やしてください:
  `container builder stop && container builder start --cpus 6 --memory 8g`(fleetest はこの割り当てを変更しません)。
- **`healthcheck` を書いてください。** 書かないと、コンテナが起動した時点で、サービスを使えるとみなします。
- **`service_completed_successfully` で完了を待つ対象のサービス**(初期化用のコンテナ)はフォアグラウンドで実行され、終了コードで成否を判定します。
  0 以外なら run は始まりません。このサービスに書けるネットワークは1つまでです。
- **名前付きボリュームは run をまたいで残ります。** 削除するには `fleetest services reset` を使います。残ったデータには頼らず、テストごとに、自分が使うデータを用意してください([テストデータの置き方](test_data_placement_ja.md))。
- **起動や healthcheck に失敗すると、run はシナリオを1本も実行せずに止まり**、失敗したサービスのログの末尾を表示します。
- **`run-setup.sh` が失敗したときと、run が失敗で終わったときは、各サービスのログの末尾を保存します**(保存先は、run の結果の
  ディレクトリの `results/runs/<月>/<runID>/services/<service>.log`)。
- **Docker の API を TCP で公開しないでください**(`0.0.0.0:2375` / `2376`)。コンテナがその API に接続できると、この Mac の
  ファイルをマウントできてしまいます。公開した状態では、サービスの起動は拒否され、`fleetest doctor` が警告を出します。

## 秘密情報

秘密情報は、この Mac の `~/.config/fleetest/secrets/<プロジェクト>.env` に `KEY=value` の形で1行ずつ書き、compose.yaml の
`environment` の値から `${NAME}` で参照します(参照できるのは `environment` の値からだけです)。参照した名前の変数だけが、
`run-setup.sh` / `run-teardown.sh` にも環境変数として渡されます。値は、fleetest の出力(コンソール・ログ)では伏せ字になります。
シナリオとスクリプトから、このファイルを読むことはできません。

秘密情報ではない値は、`scripts/.env` に書きます。同じ `${NAME}` の記法で参照できます。

## 実機

実機(物理端末)を使う run では、この Mac に次の設定が必要です。

```json
{
  "services": { "publishForPhysicalDevices": "<この Mac の LAN の IPv4 アドレス>" }
}
```

この設定が無いと run は始まらず、書き方を示すメッセージが出ます。

- **実機を使う run では、どちらのランタイムも、公開ポートへの接続を全インターフェース(0.0.0.0)で受け付けます。** この Mac の
  Simulator は `127.0.0.1` で、実機は LAN アドレスで接続します。全インターフェースにするのは、Apple Container では 1 つのホストポートを 2 つのアドレスに割り当てられず、
  Docker では 1 つの IP だけに割り当てられないためです。この設定は、LAN に公開することへの同意と、実機の接続先の指定を兼ねています。実機を使わない run では、
  `127.0.0.1` だけで接続を受け付けます。
- **Android の実機**: 公開した TCP ポートごとに、fleetest が `adb reverse tcp:<port> tcp:<port>` で転送を設定します。端末の
  アプリは `127.0.0.1:<port>` でサービスに接続できます。端末に同じポートの転送が既にある場合、宛先が同じ(`tcp:<port>` →
  `tcp:<port>`)なら変更せず、`down` でも解除しません。宛先が違うなら run を止めます。アプリが別のサーバーに接続し、意図しないものを
  検証してしまうためです。転送を設定できなかったときは、理由を問わず、端末の転送の状態を読み直します。転送が無いと確認できたときだけ、
  警告を出して run を続けます(その端末のアプリはサービスに接続できません)。端末が見えない・応答しないなどで状態を読めないときは、run を止めます。fleetest が設定した転送は終了時に解除しますが、
  adb が応答しないなどで解除できなかったときは、端末に残ります。残った転送は、宛先が同じなら次の run でも変更しません。公開ポートを変えた場合も、古い転送についての
  メッセージは出ません。`adb -s <serial> reverse --list` で確認し、`adb -s <serial> reverse --remove tcp:<port>` で解除してください。
- **iOS の実機**: 接続先として LAN アドレスを埋め込んだビルドを使います([実機を追加する](../../fleet/adding_physical_devices_ja.md))。
  1つのビルドに埋め込めるのは1台の Mac のアドレスだけなので、1回の run で使う iOS の実機は1台の Mac にまとめてください
  (fleetest はこの条件を確認しません)。アプリが実行時に接続先を選べる場合は、まとめる必要はありません。
- **公開範囲の注意**: ポートを LAN に公開している間は、同じ LAN の誰でもそのサービスに接続できます。サービス側で認証を
  設定し、公開するのは run の間(と `services up --physical` から `down` まで)だけにしてください。

## UDP

`ports` に `/udp` を書くと、fleetest は、サービスの起動後に UDP で通信できるかを一度確認します(エコー、1 秒 × 3 回)。届かなければ、
**run はシナリオを 1 本も実行せずに止まり**、理由を表示します。UDP が届かないまま実行すると、アプリの不具合のように見える失敗になるためです。
Rancher Desktop のポート転送方式が SSH のときは UDP で通信できないので、その設定名と切り替え方もメッセージに
表示します。run を止めない警告(`adb reverse` を設定できなかったときの警告)は、その run の `run.json` に `servicesWarnings` として
記録されます。

## レジストリに接続できないマシンでのイメージ

イメージが手元に無いときはランタイムが取得するので、初回の run ではレジストリとの通信が必要です。イメージを先に用意しておくときや、レジストリに
接続できないマシンで使うときは、次のコマンドを使います。

| コマンド | 内容 |
|---|---|
| `fleetest services pull [--project <p>] [--profile <pf>] [--refresh]` | compose.yaml に宣言したイメージを取得します(初回は fleetest の中継のイメージもビルドします)。サービスは起動しません。`--refresh` を付けると、手元にあっても取得し直します |
| `fleetest services load <file>` | `docker save` / `container image save` で作った tar アーカイブのイメージを、この Mac のランタイムへ読み込みます |

## スクリプトからコンテナを操作する

`run-setup.sh` / `run-teardown.sh` からコンテナを操作できるのは、中継コマンド `fleetest-services` だけです(PATH に入っています)。
操作の対象になるのは、compose.yaml に宣言したサービスだけです。

```sh
fleetest-services exec db -- psql -U app < "$FT_WORKSPACE/data/seed.sql"   # 標準入力も渡せる
fleetest-services logs api --tail 100
fleetest-services status
fleetest-services port api 8080            # 公開先の host:port を印字(UDP は /udp)
```

| コマンド | 内容 |
|---|---|
| `fleetest-services exec <service> -- <command…>` | サービスのコンテナの中でコマンドを実行する |
| `fleetest-services logs <service> [--tail N]` | ログを表示する |
| `fleetest-services status` | サービスの状態を表示する |
| `fleetest-services port <service> <containerPort>[/udp]` | 公開先の `host:port` を表示する |

スクリプト自体は、専用のサンドボックスの中で動きます([run の前後で処理を実行する](extending_ja.md#run-の前後で処理を実行する))。

## 手動で起動・停止する

探索・ライブ操作・シナリオ作成のために、run の前にサービスを手動で起動できます。

| コマンド | 内容 |
|---|---|
| `fleetest services up [--project <p>] [--profile <pf>] [--physical] [--serial <adb serial>…]` | サービスを起動し、**使える状態になるまで待って**から、公開ポートを表示して終了します。サービスはその後も動き続けます(常駐プロセスが管理します。ログは `.fleetest/services/<prefix>.log`) |
| `fleetest services down [--project <p>] [--profile <pf>]` | サービスを停止します |
| `fleetest services status [--project <p>] [--profile <pf>]` | 起動の記録・ロック・ランタイム上のリソースを表示します。名前付きボリュームと、fleetest がビルドしたイメージ(このワークスペースの `build:` と中継のイメージ)は、サイズも表示します。どちらも自動では削除されません。ボリュームは `reset` で削除できます。イメージは `reset` では削除されないので、`docker image rm` / `container image rm` で削除してください |
| `fleetest services reset [--project <p>] [--profile <pf>] [--force]` | このワークスペースのコンテナ・ネットワーク・**ボリューム**・起動の記録をすべて削除します。`up` で起動したサービスが動いている間は `--force` が必要です(先にその `up` を止めてから削除します)。run が使っている間は、`--force` を付けても削除しません(run の終了を待ってください) |

`--profile` は、サービスを宣言したワークスペースを特定するためだけに使います。`up` / `down` / `status` / `reset` では、すべての実行プロファイルが同じワークスペースを使うなら `--profile` を省略できます(どれを指定しても同じサービスになります)。ワークスペースが分かれているときに省略すると、`--profile is required` というエラーで止まります。`--project` を省略すると `project1` が選ばれます。

`up` で起動したサービスがあると、VSCode 拡張のモニターの run ボードで、そのマシンの行に「サーバー稼働中」と表示されます。

**`fleetest run` / `ft_start_run` を実行すると、`up` で起動したサービスは run に引き継がれます。** run は警告を出して既存のサービスを停止し、
起動し直して使い、終わったら停止します(同じ条件で結果を再現できるようにするためです)。その後、run の前と同じ指定で `services up` を
実行し直します。run はサーバーが使える状態に戻るまで待たないので、`fleetest services status` で確認してください。
run を中断した場合は起動し直さないので、`fleetest services up` をもう一度実行してください。run がサービスを使っている間は、`services down` は拒否されます。

MCP では、`ft_services` で同じ操作ができます。`action` には `up` / `down` / `status` を指定します。`profile` は、すべての実行プロファイルが同じワークスペースを使うなら省略できます。
`project`・`physical`・`androidSerials`(文字列の配列)は任意です。`ft_start_run` と同じように、実行の前に承認を求めます
([MCP サーバー](../tools/mcp_server_ja.md#サンドボックスと承認))。

## run が途中で異常終了したとき

ssh の切断や SIGKILL などで、run が後片付けをできないまま終了することがあります。その場合は、そのマシンで次に実行した run か `fleetest hooks reap` が、
記録しておいた ID をもとに、コンテナとネットワークを削除します。ランナー機では `fleetest remote clean` を使います。

### Link
- [index](../../index_ja.md)
