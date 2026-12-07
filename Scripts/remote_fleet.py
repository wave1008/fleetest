# replay.py / soak.py が共有する登録簿の読みとアラインの照合(regress.py の machines() / misaligned() と同じ見方)。
# ssh の組み立てはここの1箇所: -o BatchMode=yes(対話で止まらない)・ログインシェル zsh -lc(~/.zprofile の PATH)。
# -tt は付けない(stdio の JSON-RPC のバイト列を端末の変換で壊さない。付けるのは終了を向こうへ HUP で届けたい長い run だけ)。
import json, os, shlex, subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FLEETEST = os.environ.get("FLEETEST") or os.path.join(ROOT, ".build", "debug", "fleetest")
REMOTE_CLONE = "~/fleetest-runner/fleetest"
# Sources/FTRemote/SSHOptions.swift と同じ値(接続 10 秒・15 秒 × 4 回の無応答で切る)
SSH_OPTIONS = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=4"]


class RegistryError(Exception):
    pass


def registry():
    """登録簿 → [(machine, host, enabled)]。手元は ("local", None, True/False)。host は ssh の宛先(user@ip)"""
    out = subprocess.run([FLEETEST, "remote", "machines", "list", "--json"], capture_output=True, text=True,
                         stdin=subprocess.DEVNULL)
    if out.returncode != 0:
        raise RegistryError(f"fleetest remote machines list --json が失敗しました: {out.stderr.strip()}")
    doc = json.loads(out.stdout)
    found = [("local", None, bool(doc.get("local", {}).get("enabled", True)))]
    found += [(h["machine"], h["host"], bool(h.get("enabled"))) for h in doc.get("hosts", [])]
    return found


def machines():
    """使える機械 → [(machine, host)]。手元 + enabled なホスト"""
    return [(m, h) for m, h, enabled in registry() if enabled]


def ssh_command(host, remote_shell):
    """host で `zsh -lc <remote_shell>` を撃つ argv(-tt なし)"""
    return ["ssh", *SSH_OPTIONS, host, f"zsh -lc {shlex.quote(remote_shell)}"]


def misaligned(fleet):
    """リモート → (理由, アラインで直るか)。ディスパッチの整合チェックが断る条件(届く・道具の中身・ツールチェーン)を
    `fleetest remote status --json` の欄で見る。空 = 全部揃っている"""
    remotes = [(m, h) for m, h in fleet if h is not None]
    if not remotes:
        return {}
    cmd = [FLEETEST, "remote", "status", "--json"]
    for m, _ in remotes:
        cmd += ["--runner", m]
    # cwd = ROOT: 手元の中身の要約は作業ディレクトリのクローンから取る(ディスパッチと同じ木と比べる)
    out = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, stdin=subprocess.DEVNULL)
    # 食い違い・届かないマシンがあっても JSON を出したうえで exit 1 = 終了コードでなく中身で見る
    try:
        rows = json.loads(out.stdout).get("hosts", [])
    except (ValueError, AttributeError):
        return {m: (f"fleetest remote status の答えを読めません(exit {out.returncode})", False) for m, _ in remotes}
    by_key = {r.get("host"): r for r in rows}   # 名前を引けなかった行は host 欄が別名のまま来る = 両方で引く
    found = {}
    for m, host in remotes:
        h = by_key.get(host) or by_key.get(m)
        if h is None:
            found[m] = ("remote status の答えに含まれていません", False)
        elif not h.get("reachable"):
            found[m] = (f"届きません({h.get('error') or '理由の申告なし'})", False)
        elif h.get("xcodeSelectionError") or not h.get("toolchainCompatible", True):
            found[m] = (f"ツールチェーンが手元と合いません({h.get('xcodeSelectionError') or h.get('toolchain')})", False)
        elif not h.get("revisionCompatible"):
            why = ("前回のアラインのビルドが完了していません" if h.get("built") is False
                   else f"道具の中身が手元と食い違います(リモート {str(h.get('digest') or '読めず')[:7]})")
            found[m] = (why, True)
    return found


def misalignment_report(fleet):
    """揃っていないリモートの案内文の行(空 = 揃っている)"""
    lines = []
    for m, (why, fixable) in misaligned(fleet).items():
        lines.append(f"❌ {m}: {why}" + (f" → Scripts/align.sh {m} を先に" if fixable else ""))
    return lines
