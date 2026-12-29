#!/usr/bin/env bash
# 変異テストを git worktree で並列実行する(2026-08-10 ユーザー指示)。
#
# 本線の作業ツリーには1バイトも書かない —— 変異は worktree 側にだけ適用するので、
# 「復元し忘れた変異がバイナリに残る」型の事故(rebuild-after-mutation-testing)が
# 構造的に起きない。worktree は使い回す(.build が温まっていれば増分ビルドで走る。
# 初回だけはコールドビルドで数分かかる)。
#
# **worktree に運ぶのは git が無視していない物だけ**。本線で無視されている未追跡物
# (SUT のビルド成果物・results/・録画・.fleetest の台帳と xcresult・.vsix)は運ばず、借りた
# worktree からも `.build` 以外を毎回消す —— 放置すると worktree の中で走ったテストの副産物が
# 保持容量の掃除(本線の場所しか見ない)に一度も映らないまま積もる(2026-09-16: 4 本で 65GB)。
# `swift test` は無視された物を読まない(同日 Tests/ を走査して確認)。
#
# 使い方:
#   Scripts/mutation-check.sh <mutations.json>
#   Scripts/mutation-check.sh --purge      # 全 worktree と、リモートの作業場の無視物(.build 以外)を消すだけ
#   Scripts/mutation-check.sh --warm-remotes  # リモートの作業場を作って同期し `swift build --build-tests` を1回撃つ(変異はしない)
#
#   mutations.json: [
#     {"label": "paren-reject off",          # 表示名
#      "file":  "Sources/…/Foo.swift",       # 変異するファイル(リポジトリ相対)
#      "old":   "…",                         # 置換前(ちょうど1回出現すること)
#      "new":   "…",                         # 置換後
#      "filter": "FooTests|BarTests"},       # swift test --filter に渡す(密閉された
#     …                                      # テストだけを指定する。ホスト共有資源に
#   ]                                        # 触るテストは並列で走らせない)
#
# 判定: 変異でテストが落ちれば OK(検出)、緑のまま通れば SURVIVED(そのテストは
# その変異を殺せていない = テストを境界へ寄せるか、変異の置き場所を疑う)。
# SURVIVED か適用エラーが1件でもあれば exit 1。
# **変異の前に同じ --filter を無変異で1回回し、赤なら ERROR(baseline red)** —— これが無いと、
# 壊れた worktree やシナリオの製品を要するテスト(下)で全変異が「検出した」と数えられる。
#
# **worktree の Package.swift からはシナリオのターゲット(`=== fleetest projects begin`〜`end`)を外す**:
# `swift test` は --filter に関係なく全ターゲットを作るので、追いつきのビルドの大半が TestProjects の
# シナリオ十数本に消えていた(2026-11-03 の4件の回: 各 worktree 約 261 秒)。シナリオの型チェックは本線の役目
#
# **リモートのランナー機(M1Ultra 等)も作業場に加えて変異を分担させる**。作業場は各機の `~/fleetest-runner/mutwt/wt<N>`
# (ランナーのクローンの中には書かない = アラインの照合が食い違う。git は要らず、手元から rsync で中身を送るだけ)。
# 変異を当てたファイルは同期の後に ssh の stdin で向こうへ書く(アンカーの1回出現の確認は手元の本線のファイルで行う)。
# 加えるのは **変異の数が手元の枠(MUT_JOBS)を超えるときだけ**。次の機械はその回は外し、理由を1行出す: 届かない /
# `swift --version` の1行目が手元と違う(結果が割れうる)/ `~/.fleetest/dispatch.lock` がある(その機で run 中)・取れない
# (使う間はこのプロセスが握る = `fleetest remote lock`。DR-280。手元も握り、取れなければ止める)/
# 作業場に `.build` が無い(初回のコールドビルドは数分かかり、少ない変異ではかえって遅い。`--warm-remotes` で先に温める)。
# swift の実行は `ssh -tt`(手元が切れたら向こうへ HUP が届く)+ `zsh -lc`(ログインシェルの PATH)。結果の表に作業場(local / 機械名)を出す。
#
# 変異を当てた回は、同じ作業場・filter の無変異の確認の所要の3倍 + 900 秒で打ち切って ERROR にする(止まるテストを作る変異で
# 全体が止まらないように)。打ち切りと中断(Ctrl-C / SIGTERM)は子プロセスの木ごと止める。
#
# 環境変数: MUT_REMOTES(既定 = 登録簿 `fleetest remote machines list --json` の enabled な全ホスト / `none` で無効 /
# 機械名のカンマ区切りで指定)/ MUT_REMOTE_JOBS(機械ごとの作業場の数。既定 1 = swift build 1 本で全コアを使う)/ MUT_JOBS(同時実行数。既定 4 = 用意した worktree の本数。swift build 1 本で全コアを使うので増やしても総所要はほぼ変わらない・2026-09-15 実測)/ MUT_WORKTREE_ROOT(worktree の置き場。
# 既定はリポジトリの隣の <repo名>-mutwt)
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
exec python3 - "$@" <<'PYEOF'
import atexit, fcntl, glob, json, os, re, shlex, shutil, signal, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from queue import Queue

if len(sys.argv) != 2:
    sys.exit("usage: mutation-check.sh <mutations.json> | --purge | --warm-remotes")
purge_only = sys.argv[1] == "--purge"
warm_only = sys.argv[1] == "--warm-remotes"

repo = os.getcwd()
name = os.path.basename(repo)
root = os.environ.get("MUT_WORKTREE_ROOT", os.path.join(os.path.dirname(repo), f"{name}-mutwt"))

# リモートの作業場の置き場($HOME からの相対)。ランナーのクローン(~/fleetest-runner/fleetest)の外
REMOTE_BASE = "fleetest-runner/mutwt"
SSH_PROBE_TIMEOUT = 90  # 秒。届くかの確認 + swift --version(ログインシェルの起動込み)に十分な値。尽きたら「届かない」として外す

def sh(args, **kw):
    return subprocess.run(args, capture_output=True, text=True, **kw)

def ssh_cmd(host, script, tty=False, connect_timeout=None):
    """`zsh -lc` = ログインシェルの PATH(Scripts/regress.py の command と同じ)。script にグロブを書かない"""
    # キープアライブの値は Sources/FTRemote/SSHOptions.swift と同じ
    opts = ["-o", "BatchMode=yes", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=4"]
    if connect_timeout:
        opts += ["-o", f"ConnectTimeout={connect_timeout}"]
    return ["ssh"] + (["-tt"] if tty else []) + opts + [host, f"zsh -lc {shlex.quote(script)}"]

def swift_version_of(text):
    m = re.search(r"Apple Swift version [^\n]*", text or "")
    return m.group(0).strip() if m else (text or "").strip()

class Workspace:
    """作業場。host が None = 手元の git worktree(path は絶対パス)/ あれば host の $HOME からの相対パス"""
    def __init__(self, label, path, host=None):
        self.label, self.path, self.host = label, path, host

def ignored_paths(tree):
    """tree で git が無視している未追跡物(`--directory` = 無視されたディレクトリは中を辿らず1行)"""
    r = sh(["git", "-C", tree, "ls-files", "-z", "-o", "-i", "--exclude-standard", "--directory"])
    if r.returncode != 0:
        sys.exit(f"git ls-files failed in {tree}: {r.stderr.strip()}")
    return [p for p in r.stdout.split("\0") if p]

def purge_ignored(wt):
    """worktree の無視物を消す。**`.build` だけ残す**(温かいキャッシュが並列化の前提)。消した量(KB)を返す"""
    freed = 0
    for rel in ignored_paths(wt):
        if rel.rstrip("/") == ".build":
            continue
        path = os.path.join(wt, rel.rstrip("/"))
        du = sh(["du", "-sk", path])
        freed += int(du.stdout.split()[0]) if du.returncode == 0 and du.stdout else 0
        if os.path.isdir(path) and not os.path.islink(path):
            shutil.rmtree(path, ignore_errors=True)
        elif os.path.lexists(path):
            os.remove(path)
    return freed

_main_ignored = None
def main_ignored():
    global _main_ignored
    if _main_ignored is None:
        _main_ignored = ignored_paths(repo)
    return _main_ignored

def remote_purge_script(path):
    """リモートで撃つ掃除のスクリプト(消す相対パスを stdin で1行ずつ受ける)。**消す対象は作業場からの絶対パスだけで書く**
    (cd と `.` に頼ると、作業場へ入れなかったときに $HOME の中身を消す)。find -H = 作業場が symlink でも中を見る"""
    ws = f"~/{path}"
    return (f"mkdir -p {ws} || exit 1; "
            f"while IFS= read -r p; do [ -n \"$p\" ] && rm -rf -- {ws}/\"$p\"; done; "
            f"find -H {ws} -path {ws}/.build -prune -o \\( -name results -o -name reports -o -name node_modules -o -name .fleetest \\)"
            " -prune -exec rm -rf {} +")

def remote_purge(host, path):
    """リモートの作業場の無視物を消す(`.build` は残す)。消す対象は手元の本線の無視物の一覧(固定のパス。ssh にグロブを渡さない)+
    除外した名前(results / reports / node_modules / .fleetest)の find。作業場が無ければ作る。エラー文 or None"""
    rels = []
    for rel in main_ignored():
        rel = rel.rstrip("/")
        if rel == ".build" or rel.startswith("/") or ".." in rel.split("/") or "\n" in rel:
            continue
        rels.append(rel)
    r = subprocess.run(ssh_cmd(host, remote_purge_script(path)), input="\n".join(rels) + "\n", capture_output=True, text=True)
    return None if r.returncode == 0 else f"remote purge failed on {host}: {(r.stderr or r.stdout).strip()[:200]}"

# ---- リモートの登録簿・作業場の選別 ----
def registry():
    """登録簿の enabled なホスト → [(機械名, ssh の宛先)]。読めなければ理由を1行出して空"""
    fleetest = os.path.join(repo, ".build", "debug", "fleetest")
    if not os.path.exists(fleetest):
        print("note: remotes skipped (.build/debug/fleetest is missing, so the machine registry cannot be read)", file=sys.stderr)
        return []
    r = sh([fleetest, "remote", "machines", "list", "--json"])
    try:
        if r.returncode != 0:
            raise ValueError(r.stderr.strip()[:200])
        return [(h["machine"], h["host"]) for h in json.loads(r.stdout).get("hosts", []) if h.get("enabled")]
    except (ValueError, KeyError, AttributeError) as e:
        print(f"note: remotes skipped (cannot read the machine registry: {e})", file=sys.stderr)
        return []

def selected_remotes():
    """MUT_REMOTES で選んだ [(機械名, 宛先)]。`none` なら空"""
    want = os.environ.get("MUT_REMOTES", "").strip()
    if want.lower() == "none":
        return []
    found = registry()
    if not want:
        return found
    names = [n.strip() for n in want.split(",") if n.strip()]
    for n in names:
        if not any(n in (m, h) for m, h in found):
            print(f"note: MUT_REMOTES names {n}, which is not an enabled machine in the registry", file=sys.stderr)
    return [(m, h) for m, h in found if m in names or h in names]

remote_jobs = max(1, int(os.environ.get("MUT_REMOTE_JOBS", "1")))

def probe_remote(host):
    """(swift --version の1行目 or None, dispatch.lock があるか, 温かい作業場の番号の集合) / 届かなければ (None, None, None)"""
    script = ("printf 'VER:%s\\n' \"$(swift --version 2>&1 | head -1)\"; "
              "if test -e ~/.fleetest/dispatch.lock; then echo LOCK; else echo NOLOCK; fi; "
              f"for n in {' '.join(str(n) for n in range(remote_jobs))}; do test -d ~/{REMOTE_BASE}/wt$n/.build && echo WARM$n; done; true")
    try:
        r = subprocess.run(ssh_cmd(host, script, connect_timeout=15), capture_output=True, text=True,
                           stdin=subprocess.DEVNULL, timeout=SSH_PROBE_TIMEOUT)
    except subprocess.TimeoutExpired:
        return None, None, None
    if r.returncode != 0:
        return None, None, None
    lines = r.stdout.splitlines()
    version = next((l[4:].strip() for l in lines if l.startswith("VER:")), None)
    return version, any(l.strip() == "LOCK" for l in lines), {int(m.group(1)) for l in lines if (m := re.fullmatch(r"WARM(\d+)\s*", l))}

def remote_workspaces(need_warm, cap=None):
    """加えるリモートの作業場。使えない機械は理由を1行出して外す(need_warm = `.build` の無い作業場は外す)"""
    machines = selected_remotes()
    if not machines:
        return []
    # 比べるのは「Apple Swift version …」の部分だけ(swift-driver の行は stderr に出るので、2>&1 の向こうと stdout だけの手元で1行目が割れる)
    local_version = swift_version_of(sh(["swift", "--version"]).stdout + sh(["swift", "--version"]).stderr)
    with ThreadPoolExecutor(max_workers=len(machines)) as ex:
        probes = list(ex.map(lambda m: probe_remote(m[1]), machines))
    per_machine = []
    for (machine, host), (version, locked, warm) in zip(machines, probes):
        if version is None and locked is None:
            print(f"note: {machine} skipped (unreachable over ssh)", file=sys.stderr)
        elif swift_version_of(version) != local_version:
            print(f"note: {machine} skipped (swift differs: '{version}' vs local '{local_version}')", file=sys.stderr)
        elif locked:
            print(f"note: {machine} skipped (a run is in progress: ~/.fleetest/dispatch.lock exists)", file=sys.stderr)
        else:
            ns = sorted(warm) if need_warm else list(range(remote_jobs))
            if not ns:
                print(f"note: {machine} skipped (workspace not warm: no .build in ~/{REMOTE_BASE}/wt0 — "
                      "run Scripts/mutation-check.sh --warm-remotes first)", file=sys.stderr)
            else:
                per_machine.append([Workspace(machine, f"{REMOTE_BASE}/wt{n}", host) for n in ns])
    slots = []
    for i in range(max((len(l) for l in per_machine), default=0)):  # 機械を交互に(1台に偏らせない)
        slots += [l[i] for l in per_machine if i < len(l)]
    return lock_machines(slots if cap is None else slots[:max(cap, 0)])

# **使う機械の dispatch.lock をこのプロセスが握る**(DR-280。1マシンで重い処理は1本 = DR-97)。始める時点で空いていても、
# 握らないと途中から配られた run が swift build / test と CPU を取り合う。取得は `fleetest remote lock`(待機列を1回だけ通し、
# 取れなければ待たずに断る = その機械は外す)。解放は終了時(atexit。SIGTERM / SIGHUP も終了へ変える)。kill -9 で残ったロックは
# 持ち主の pid が死んでいるので、次の自分の run・`fleetest remote unlock` が回収する
held_locks = []

def lock_machines(slots):
    machines = sorted({ws.label for ws in slots})
    if not machines:
        return slots
    fleetest = os.path.join(repo, ".build", "debug", "fleetest")
    def take(machine):
        r = sh([fleetest, "remote", "lock", machine, "--holder-pid", str(os.getpid())])
        return machine, r.returncode == 0, (r.stdout + r.stderr).strip().splitlines()[-1:] or [f"exit {r.returncode}"]
    with ThreadPoolExecutor(max_workers=len(machines)) as ex:
        results = list(ex.map(take, machines))
    taken = set()
    for machine, ok, last in results:
        if ok:
            taken.add(machine)
            held_locks.append(machine)
        else:
            print(f"note: {machine} skipped (its dispatch lock was not taken: {last[0]})", file=sys.stderr)
    return [ws for ws in slots if ws.label in taken]

def release_locks():
    fleetest = os.path.join(repo, ".build", "debug", "fleetest")
    for machine in held_locks:
        r = sh([fleetest, "remote", "lock", machine, "--holder-pid", str(os.getpid()), "--release"])
        if r.returncode != 0 or not r.stdout.strip().startswith("released"):
            print(f"note: {machine}: the dispatch lock was not released ({(r.stdout + r.stderr).strip()[:200]})", file=sys.stderr)

atexit.register(release_locks)

# ---- 打ち切りと中断 ----
# 変異を当てた回の上限 = 無変異の確認の所要 × 3 + この秒数。共通の型を変える変異の作り直しはコールドビルド並み(数分)かかりうる。
# 尽きたら ERROR "timed out"。無変異の確認には上限を置かない(所要の基準がまだ無い)
MUTATION_GRACE_SECONDS = 900

class TimedOut(Exception):
    pass

class Stopped(Exception):
    pass

stopping = threading.Event()
live_runs = {}  # Popen → 止め方

def kill_tree_script(pid):
    """pid と子孫を止める sh / zsh のスクリプト。プロセスグループは使わない(SwiftPM の子は自分のグループを作る)"""
    return ("k() { kill -STOP $1 2>/dev/null; for c in $(pgrep -P $1); do k $c; done; kill -9 $1 2>/dev/null; }; "
            f"k {pid}")

def stop_local(proc):
    subprocess.run(["sh", "-c", kill_tree_script(proc.pid)], capture_output=True)

def run_limited(argv, stop, timeout, **popen_kwargs):
    """argv を撃って終了コードを返す。timeout 秒を超えたら stop(proc) で止めて TimedOut。中断が始まっていたら撃たない"""
    if stopping.is_set():
        raise Stopped()
    proc = subprocess.Popen(argv, **popen_kwargs)
    live_runs[proc] = stop
    try:
        if stopping.is_set():
            stop(proc)
        return proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        stop(proc)
        proc.wait()
        raise TimedOut()
    finally:
        live_runs.pop(proc, None)

def interrupted(signum, frame):
    stopping.set()
    for proc, stop in list(live_runs.items()):
        stop(proc)
    sys.exit(128 + signum)

for _sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
    signal.signal(_sig, interrupted)
# ---- /打ち切りと中断 ----

# **同じ worktree を2本で触らない**(変異の同期・--purge の削除が、走っている swift test の足元を消す)
os.makedirs(root, exist_ok=True)
lock_file = open(os.path.join(root, ".mutation-check.lock"), "w")
try:
    fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    sys.exit(f"another mutation-check is using {root}. Wait for it to finish.")

if purge_only:
    total = 0
    for wt in sorted(glob.glob(os.path.join(root, "wt*"))):
        if not os.path.exists(os.path.join(wt, "Package.swift")):
            continue
        freed = purge_ignored(wt)
        total += freed
        print(f"{wt}: freed {freed / 1048576:.1f} GB")
    print(f"total freed {total / 1048576:.1f} GB (.build kept)")
    for machine, host in selected_remotes():
        listing = subprocess.run(ssh_cmd(host, f"find ~/{REMOTE_BASE} -maxdepth 1 -name 'wt*'", connect_timeout=15),
                                 capture_output=True, text=True, stdin=subprocess.DEVNULL)
        if listing.returncode != 0:
            print(f"{machine}: skipped (unreachable over ssh)")
            continue
        for line in sorted(l.strip() for l in listing.stdout.splitlines() if re.search(r"/wt\d+$", l.strip())):
            err = remote_purge(host, f"{REMOTE_BASE}/{os.path.basename(line)}")
            print(f"{machine} {os.path.basename(line)}: {err or 'purged (.build kept)'}")
    sys.exit(0)

log_dir = os.path.join(repo, ".fleetest", "mutation", datetime.now().strftime("%Y%m%d-%H%M%S"))
os.makedirs(log_dir, exist_ok=True)

# 本線の無視物は運ばない(先頭 `/` = 転送の根に固定。rsync のワイルドカード文字は逃がす)。
# -F(dir-merge)は使わない: openrsync では --delete から受け側を守らない(MN-3.4)。
# 除外した物は受け側でも --delete の対象外なので、残骸は purge_ignored / remote_purge が消す
exclude_file = os.path.join(log_dir, "rsync-exclude.txt")
with open(exclude_file, "w") as f:
    for rel in main_ignored():
        f.write("/" + re.sub(r"([*?\[\\])", r"\\\1", rel) + "\n")

SCENARIO_BLOCK = re.compile(
    r"^[ \t]*// === fleetest projects begin.*?^[ \t]*// === fleetest projects end ===[^\n]*\n",
    re.MULTILINE | re.DOTALL)

def manifest_without_scenarios():
    src = open(os.path.join(repo, "Package.swift")).read()
    stripped, n = SCENARIO_BLOCK.subn("", src)
    if n != 1:
        # 印が変わったら外さずに進む(全部ビルドに戻るだけで、誤った判定にはならない)
        print(f"note: scenario block markers found {n} times in Package.swift (expected 1);"
              " building the scenario targets too", file=sys.stderr)
        return src
    return stripped

manifest = manifest_without_scenarios()
safe = lambda s: re.sub(r"[^A-Za-z0-9._-]", "_", s)

def sync(ws):
    """本線の作業ツリーの現状(未コミット含む)を作業場へ同期。.build は消さない(温かいキャッシュが並列化の前提)。
    --delete は「本線で消したファイルの残留」を防ぐ。前の変異のテストが残した無視物は先に消す。
    Package.swift は rsync で運ばず別に書く(毎回上書きすると mtime が動き、マニフェストを読み直す)。エラー文 or None"""
    rsync = ["rsync", "-a", "--delete",
             "--exclude=.git", "--exclude=.build", "--exclude=.fleetest",
             "--exclude=node_modules", "--exclude=results", "--exclude=reports",
             "--exclude=/Package.swift", f"--exclude-from={exclude_file}"]
    if ws.host is None:
        purge_ignored(ws.path)
        r = sh(rsync + [f"{repo}/", f"{ws.path}/"])
        if r.returncode != 0:
            return f"rsync failed: {r.stderr.strip()[:200]}"
        wt_manifest = os.path.join(ws.path, "Package.swift")
        if not os.path.exists(wt_manifest) or open(wt_manifest).read() != manifest:
            open(wt_manifest, "w").write(manifest)
        return None
    err = remote_purge(ws.host, ws.path)
    if err:
        return err
    r = sh(rsync + ["-e", "ssh -o BatchMode=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=4", f"{repo}/", f"{ws.host}:{ws.path}/"])
    if r.returncode != 0:
        return f"rsync to {ws.label} failed: {r.stderr.strip()[:200]}"
    current = sh(ssh_cmd(ws.host, f"cat ~/{ws.path}/Package.swift 2>/dev/null"), stdin=subprocess.DEVNULL)
    if current.returncode != 0 or current.stdout != manifest:
        w = subprocess.run(ssh_cmd(ws.host, f"cat > ~/{ws.path}/Package.swift"),
                           input=manifest.encode("utf-8"), capture_output=True)
        if w.returncode != 0:
            return f"writing Package.swift on {ws.label} failed: {w.stderr.decode(errors='replace').strip()[:200]}"
    return None

def exec_in(ws, args, out, deadline=None):
    """作業場の中で args を撃ち、出力を out へ。終了コードを返す。deadline(time.monotonic)を過ぎたら止めて TimedOut"""
    timeout = None if deadline is None else max(0.0, deadline - time.monotonic())
    if ws.host is None:
        return run_limited(args, stop_local, timeout, cwd=ws.path, stdout=out, stderr=subprocess.STDOUT)
    # pid を控える = ssh を切っても向こうの swift は走り切るので、打ち切りと中断は向こうの木を止める
    pid_file = f"~/{ws.path}.pid"
    # 印を添える = 新しい pid を書く前に中断した回が、前の実行の pid(再利用されうる)を止めない
    token = f"{os.getpid()}-{time.monotonic_ns()}"
    script = f"cd ~/{ws.path} && echo {token} $$ > {pid_file} && exec " + " ".join(shlex.quote(a) for a in args)

    def stop_remote(proc):
        kill = f"read t p < {pid_file} 2>/dev/null; [ \"$t\" = {token} ] && [ -n \"$p\" ] || exit 0; " + kill_tree_script("$p")
        try:
            subprocess.run(ssh_cmd(ws.host, kill, connect_timeout=15), capture_output=True,
                           stdin=subprocess.DEVNULL, timeout=SSH_PROBE_TIMEOUT)
        except subprocess.TimeoutExpired:
            print(f"note: {ws.label}: could not stop the remote process (ssh timed out)", file=sys.stderr)
        proc.kill()

    # -tt を付けない: 端末だと swift の出力が CRLF と進捗の書き換えになり、失敗の行・件数の正規表現が割れる
    return run_limited(ssh_cmd(ws.host, script, tty=False), stop_remote, timeout, stdin=subprocess.DEVNULL,
                       stdout=out, stderr=subprocess.STDOUT)

SSH_FAILED = 255  # ssh 自身の失敗(届かない・切れた)。テストの結果ではない

if warm_only:
    slots = remote_workspaces(need_warm=False)
    if not slots:
        sys.exit("no remote workspace to warm")
    def warm(ws):
        err = sync(ws)
        if err:
            return f"{ws.label} {os.path.basename(ws.path)}: ERROR {err}"
        log = os.path.join(log_dir, f"warm-{safe(ws.label)}-{os.path.basename(ws.path)}.log")
        with open(log, "w") as out:
            code = exec_in(ws, ["swift", "build", "--build-tests"], out)
        return f"{ws.label} {os.path.basename(ws.path)}: {'warm' if code == 0 else f'ERROR build failed (exit {code})'} — {log}"
    with ThreadPoolExecutor(max_workers=len(slots)) as ex:
        lines = list(ex.map(warm, slots))
    print("\n".join(lines))
    sys.exit(1 if any(": ERROR" in l for l in lines) else 0)

mutations = json.load(open(sys.argv[1]))
if not isinstance(mutations, list) or not mutations:
    sys.exit("mutations.json must be a non-empty array")

def bad_mutation_files(mutations, repo):
    """"file" がリポジトリの外(絶対パス・`..`・外を指すシンボリックリンク)を指す変異の "file" の一覧"""
    top = os.path.realpath(repo)
    bad = []
    for mutation in mutations:
        given = mutation["file"]
        rel = os.path.normpath(given)
        if (os.path.isabs(rel) or rel == ".." or rel.startswith("../")
                or not os.path.realpath(os.path.join(top, rel)).startswith(top + os.sep)):
            bad.append(given)
    return bad

# 作業場へ書く前に全件を断る(絶対パスは作業場との結合を素通りして、本物のファイルを書き換える)
outside = bad_mutation_files(mutations, repo)
if outside:
    sys.exit("mutation file must be repo-relative (nothing was run): " + ", ".join(outside))

# **デバイス実行の最中は走らせない**(2026-08-20)。変異自体は worktree(専用の .build)で
# 隔離されているが、同じ機械の CPU とシミュレータ/エミュレータを取り合うと、走っている
# run の所要が伸びて計測が濁る。**本線の swift test/build は論外**(実行中のバイナリが
# 差し替わって run のプロセスが SIGKILL される。CLAUDE.md の実害)。
# 承知のうえで重ねるときだけ MUT_ALLOW_DURING_RUN=1。(リモートの run は probe_remote が dispatch.lock で見る)
def device_run_in_progress():
    # 自分のコマンドラインにこの文字列は載らないので自己一致しない(pgrep の罠は CLAUDE.md)
    for pattern in ("Scripts/e2e.sh", "fleetest run ", "fleetest api run"):
        if subprocess.run(["pgrep", "-f", pattern], capture_output=True).returncode == 0:
            return pattern
    return None

if os.environ.get("MUT_ALLOW_DURING_RUN") != "1":
    busy = device_run_in_progress()
    if busy:
        sys.exit(f"device run in progress ({busy}). Wait for it, or set MUT_ALLOW_DURING_RUN=1"
                 " if you know the two will not compete for the same devices.")

jobs = int(os.environ.get("MUT_JOBS", "4"))

# **手元の dispatch.lock も握る**(DR-280。手元の作業場は必ず使うので、取れなければ外すのでなく止める)。
# 上のデバイス実行の確認は始める時点だけ = 途中から始まった run と CPU を取り合うのを止めるのはこのロック。
# 親が手元を握っている(`FT_DISPATCH_LOCK_HELD=local`。regress.py の段1)ときは取りも外しもしない
if os.environ.get("FT_DISPATCH_LOCK_HELD") != "local":
    r = sh([os.path.join(repo, ".build", "debug", "fleetest"), "remote", "lock", "local", "--holder-pid", str(os.getpid())])
    if r.returncode != 0:
        last = (r.stdout + r.stderr).strip().splitlines()[-1:] or [f"exit {r.returncode}"]
        sys.exit(f"this Mac's dispatch lock was not taken ({last[0]}). Wait for the run on this Mac to finish.")
    held_locks.append("local")

# worktree プールを確保(既存なら使い回す。--detach なのでブランチは汚さない)
pool = []
for i in range(min(jobs, len(mutations))):
    wt = os.path.join(root, f"wt{i}")
    if not os.path.exists(os.path.join(wt, "Package.swift")):
        r = sh(["git", "worktree", "add", "--detach", wt, "HEAD"])
        if r.returncode != 0:
            sys.exit(f"git worktree add failed: {r.stderr.strip()}")
    pool.append(Workspace("local", wt))

# リモートは手元の枠で足りない分だけ(変異の数が手元の枠以下なら使わない)
remote_pool = remote_workspaces(need_warm=True, cap=len(mutations) - jobs) if len(mutations) > jobs else []
pool += remote_pool

# 作業場は「空いたものを借りて返す」(手元・リモートを区別しない。index の丸め当てだと、変異数がプール数を
# 超えたとき実行中の作業場に次の変異が重なる)
free_workspaces = Queue()
green_baselines = {}  # 鍵 → 無変異の確認の所要(秒)
for ws in pool:
    free_workspaces.put(ws)

def run_one(index, mutation):
    ws = free_workspaces.get()
    try:
        return run_in(ws, index, mutation)
    finally:
        free_workspaces.put(ws)

def source_state():
    """本線の作業ツリーの状態の指紋(HEAD・追跡ファイルの差分・未追跡のファイルとその更新時刻)。作業場へ運ぶ物と同じ範囲"""
    import hashlib
    h = hashlib.sha1()
    for args in (["git", "rev-parse", "HEAD"], ["git", "diff", "HEAD", "--binary"]):
        h.update(subprocess.run(args, cwd=repo, capture_output=True).stdout)
    untracked = sh(["git", "-C", repo, "ls-files", "-z", "-o", "--exclude-standard"]).stdout
    for rel in sorted(p for p in untracked.split("\0") if p):
        try:
            h.update(f"{rel}:{os.stat(os.path.join(repo, rel)).st_mtime_ns}".encode())
        except OSError:
            h.update(rel.encode())
    return h.hexdigest()

# ---- 変異が通るテストのターゲットだけをビルドする ----
# `swift test --filter` は --filter に関係なくパッケージのほぼ全部(他のテストのターゲット・ヘルパー・FTBridgeClient 等)を
# ビルドする。`swift build --product <テストのターゲット>` → `swift test --skip-build` なら持ち主のターゲットとその依存だけで済む
# (FTCore を1行変えた直後の追いつき + 実行が 56.7 → 26.3 秒・定常の増分 22 → 17 秒。PT-3.41)。
# 守ること: フィルタのクラス名が素の識別子でない・Tests/ に見つからないときは全体ビルドに戻す / 変異を当てたファイルが
# 実行ファイルのターゲットにあれば、その製品もビルドする(テストが起こす実行ファイルが古いままになると、変異が誤って
# 「生き残った」と出る)/ ビルドの失敗はビルドの終了コードで見る(複数回呼ぶので "Build complete!" の有無では決まらない)
def _test_class_owners():
    owners = {}
    for path in glob.glob(os.path.join(repo, "Tests", "*", "**", "*.swift"), recursive=True):
        target = os.path.relpath(path, os.path.join(repo, "Tests")).split(os.sep)[0]
        for cls in re.findall(r"\bclass\s+([A-Za-z_]\w*)\s*:", open(path, errors="replace").read()):
            owners.setdefault(cls, set()).add(target)
    return owners

def _executable_targets():
    src = SCENARIO_BLOCK.sub("", open(os.path.join(repo, "Package.swift")).read())
    return set(re.findall(r'\.executableTarget\(\s*name:\s*"([^"]+)"', src))

test_class_owners = _test_class_owners()
executable_targets = _executable_targets()

def build_products_for(mutation):
    """ビルドする製品の一覧。決められなければ None(= 全体ビルドの `swift test`)"""
    targets = set()
    for token in mutation["filter"].split("|"):
        name = token.strip().split("/")[0]
        target, _, cls = name.rpartition(".")
        if not re.fullmatch(r"[A-Za-z_]\w*", cls) or (target and not re.fullmatch(r"[A-Za-z_]\w*", target)):
            return None
        # `--filter` は「<ターゲット>.<クラス>/<テスト>」への**部分一致の正規表現**なので、名前が一致するクラスだけでなく
        # **名前を含むクラス**も走る(`AccessibilityOutageHintTests` は別ターゲットの `ApiLiveAccessibilityOutageHintTests` にも当たる)。
        # 当たるクラスの持ち主を全部ビルドする —— 1つでも漏らすと `--skip-build` が前の変異の入った古いバンドルを走らせ、
        # 変異の前の確認が赤になる(2026-12-17 に踏んだ)。前の確認の緑を覚えた後なら、変異していないのに「検出した」と数えうる
        pattern = re.compile(name)
        owners = {t for c, ts in test_class_owners.items() for t in ts if pattern.search(f"{t}.{c}")}
        if target:
            owners &= {target}
        if not owners or any(not os.path.isdir(os.path.join(repo, "Tests", t)) for t in owners):
            return None
        targets |= owners
    parts = os.path.normpath(mutation["file"]).split(os.sep)
    if len(parts) > 2 and parts[0] == "Sources" and parts[1] in executable_targets:
        targets.add(parts[1])
    return sorted(targets)

def executed_count(body):
    """走ったテストの件数。`--parallel` は緑のとき "Executed N tests" を出さず `[i/N] Testing …` だけを出すので両方を見る"""
    counts = [int(n) for n in re.findall(r"Executed (\d+) tests?", body)]
    counts += [int(n) for n in re.findall(r"^\[\d+/(\d+)\] Testing ", body, re.MULTILINE)]
    return max(counts or [0])

def run_tests(ws, log, filt, products, deadline=None):
    """(終了コード, 出力, ビルドが失敗したか)。deadline を過ぎたら TimedOut"""
    with open(log, "w") as out:
        if products is None:
            code, build_failed = exec_in(ws, ["swift", "test", "--parallel", "--filter", filt], out, deadline), None
        else:
            build_failed = False
            for product in products:
                out.write(f"==> swift build --product {product}\n")
                out.flush()
                b = exec_in(ws, ["swift", "build", "--product", product], out, deadline)
                if b != 0:
                    build_failed = True
                    code = b
                    break
            if not build_failed:
                out.write(f"==> swift test --skip-build --filter {filt}\n")
                out.flush()
                code = exec_in(ws, ["swift", "test", "--skip-build", "--parallel", "--filter", filt], out, deadline)
                # `--skip-build` はパッケージの全テストのバンドルがある前提で走る。新しい worktree では他のバンドルが無く
                # 「xctest doesn't exist」で落ちる(変異の前から赤 = 判定できない)ので、その回だけ全体ビルドの swift test へ戻す
                if code != 0 and re.search(r"\.xctest\b.*(doesn't exist|does not exist)", open(log, errors="replace").read()):
                    out.write(f"==> swift test --filter {filt} (a test bundle was missing — building them all)\n")
                    out.flush()
                    code = exec_in(ws, ["swift", "test", "--parallel", "--filter", filt], out, deadline)
                    build_failed = None  # 全体ビルドの失敗は下で出力から判定する(テストの失敗と数えない)
    body = open(log, errors="replace").read()
    if build_failed is None:
        # 戻りの全体ビルドの節だけで判定する(前の `--skip-build` の節にも "Build complete!" が出うる)
        tail = body.split("(a test bundle was missing — building them all)")[-1]
        build_failed = code != 0 and "Build complete!" not in tail
    return code, body, build_failed

def run_in(ws, index, mutation):
    label = mutation.get("label", f"mutation {index + 1}")
    where = ws.label
    if stopping.is_set():
        return (label, "ERROR", "interrupted", None, where)
    err = sync(ws)
    if err:
        return (label, "ERROR", err, None, where)
    # 無変異の確認は (作業場, filter, 本線の状態) ごとに1回だけ。**本線の状態を鍵に含める** —— 回している間に
    # 本線を直すと作業場の中身が変わり、古い緑の確認のまま「検出した」と数える。赤は覚えない
    products = build_products_for(mutation)
    baseline_key = (ws.label, ws.path, mutation["filter"], source_state())
    if baseline_key not in green_baselines:
        base_log = os.path.join(log_dir, f"{index + 1}-{safe(label)}.baseline.log")
        started = time.monotonic()
        code, body, _ = run_tests(ws, base_log, mutation["filter"], products)
        seconds = time.monotonic() - started
        if code == SSH_FAILED and ws.host:
            return (label, "ERROR", "ssh failed (not a test result) — see log", base_log, where)
        if code != 0:
            return (label, "ERROR", "baseline red (the filter fails without the mutation) — see log", base_log, where)
        if executed_count(body) == 0:
            return (label, "ERROR", "no test matched the filter — see log", base_log, where)
        green_baselines[baseline_key] = seconds
    # アンカーの確認は手元のファイルで行う(リモートの作業場の中身は同期した本線と同じ)
    path = os.path.join(ws.path if ws.host is None else repo, mutation["file"])
    try:
        src = open(path).read()
    except OSError as e:
        return (label, "ERROR", str(e), None, where)
    if src.count(mutation["old"]) != 1:
        return (label, "ERROR",
                f"anchor found {src.count(mutation['old'])} times (must be exactly 1)", None, where)
    mutated = src.replace(mutation["old"], mutation["new"], 1)
    if ws.host is None:
        open(path, "w").write(mutated)
    else:
        rel = os.path.normpath(mutation["file"])
        w = subprocess.run(ssh_cmd(ws.host, f"cd ~/{ws.path} && cat > {shlex.quote(rel)}"),
                           input=mutated.encode("utf-8"), capture_output=True)
        if w.returncode != 0:
            return (label, "ERROR", f"writing the mutated file on {where} failed: {w.stderr.decode(errors='replace').strip()[:200]}", None, where)
    log = os.path.join(log_dir, f"{index + 1}-{safe(label)}.log")
    limit = green_baselines[baseline_key] * 3 + MUTATION_GRACE_SECONDS
    try:
        code, body, build_failed = run_tests(ws, log, mutation["filter"], products, time.monotonic() + limit)
    except TimedOut:
        print(f"note: {label}: timed out after {limit:.0f}s — {log}", file=sys.stderr)
        return (label, "ERROR", f"timed out (limit {limit:.0f}s) — see log", log, where)
    if code == SSH_FAILED and ws.host:
        return (label, "ERROR", "ssh failed (not a test result) — see log", log, where)
    failed = sorted(set(re.findall(r"\[\w+\.\w+ (test\w+)\]' failed", body)))
    # ビルドの失敗は run_tests が見分ける("error:" だけで見ると、検査が落ちた後にテストがクラッシュして
    # failed の行が出なかった回 = 検出した変異を「コンパイルできない」と誤って数える)
    if build_failed:
        return (label, "ERROR", "build failed (mutation does not compile) — see log", log, where)
    if code == 0 and executed_count(body) == 0:
        return (label, "ERROR", "no test matched the filter — see log", log, where)
    if code != 0 and not failed:
        return (label, "OK", "test process crashed after a failure — see log", log, where)
    return (label, "OK" if code != 0 else "SURVIVED",
            ", ".join(failed) if failed else "-", log, where)

with ThreadPoolExecutor(max_workers=len(pool)) as executor:
    results = list(executor.map(lambda t: run_one(*t), enumerate(mutations)))

width = max(len(r[0]) for r in results)
show_where = bool(remote_pool)
bad = 0
for label, verdict, detail, log, where in results:
    print(f"{label.ljust(width)}  {verdict:9}  {(where + '  ') if show_where else ''}{detail}")
    if verdict != "OK":
        bad += 1
        if log:
            print(f"{''.ljust(width)}  {'':9}  log: {log}")
print(f"\n{len(results) - bad}/{len(results)} mutations detected. logs: {log_dir}")
if bad:
    print("SURVIVED = そのテストはその変異を殺せていない / ERROR = 変異を適用できていない"
          "(baseline red = 変異の前から --filter が赤 = 判定できない)")
sys.exit(1 if bad else 0)
PYEOF
