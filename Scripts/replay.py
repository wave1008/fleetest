#!/usr/bin/env python3
# 修正の関門: 所見の再現手順(Scripts/replay-cases/*.json)を fleetest-mcp へ撃ち、SUT の表示で答え合わせする。
# 手順と規律は docs/verification/testing.md「修正の関門」。ケースの形は Scripts/replay-cases/README.md。
#   Scripts/replay.py --udid [<機械名>:]<iOS の udid> ... | --serial [<機械名>:]<Android の serial> ...
#                     [--case <id>] [--rounds N] [--mcp <path>] [--suite baseline] [--record <ndjson>]
# --suite baseline は回をまたいで比べる固定の課題(既定は再生ケース)。--record は形ごとの結果を1行ずつ足す(比較の元データ)。
# 宛先は --udid / --serial を繰り返して複数取れる。<機械名>: は登録簿(fleetest remote machines list)の machine(local = 手元。省くと手元)。
#   例: --udid M1Max:<udid> --serial emulator-5554 --serial M4Max:emulator-5554
#   宛先ごとに MCP を1本ずつ起こし(リモートは ssh 越しに向こうのクローンの fleetest-mcp を stdio で)、空いた宛先が自分の OS に合う
#   未着手のケースを1つずつ取る(1つの宛先の中は順)。結果の表と --record は全宛先ぶんで、複数宛先のときは各行に宛先が付く。
#   リモートはアライン済みが前提(Scripts/align.sh <機>)。食い違っていれば始めずに案内して終わる。
# 終了コード: 0 = 全部通った / 1 = 通らない形がある / 2 = 回せなかった(宛先・ケース・MCP・アラインの問題。1つでもあれば 2)
# 宛先は明示だけ(自動選択しない = 他の run の端末へ向かわせない)。MCP はこのプロセスの子で、終わるときに必ず止める(使用中の印を残さない)。
import argparse, functools, glob, http.server, json, os, re, select, shlex, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remote_fleet  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CASES = os.path.join(ROOT, "Scripts", "replay-cases")
DEFAULT_MCP = os.path.join(ROOT, ".build", "out", "Products", "Debug", "fleetest-mcp")
REMOTE_MCP = remote_fleet.REMOTE_CLONE + "/.build/out/Products/Debug/fleetest-mcp"
PERSONAL_DEVICES = ("iPhone wave", "iPhone snb")   # 個人の端末の登録名。操作しない(ft_status の device は実機だと機種名だけなので ft_list_devices で引く)
WEB_ROOT = os.path.join(CASES, "www")
WEB_DEVICE_PORT = 18799   # 端末の側から見る口(ケースの URL に書く)。手元の口は空いている番号(複数の宛先が同時に出しても重ならない)
CALL_TIMEOUT = 180   # 秒。ft_launch の起こし直しの上限より長く。尽きたら「回せなかった」
REF = re.compile(r"^\$ref:(.+)$")


class CannotRun(Exception):
    pass


class Target:
    """宛先1台。host = ssh の宛先(None = 手元)。args = 各ツール呼び出しへ足す platform と udid / serial"""
    def __init__(self, machine, host, platform, key, ident):
        self.machine, self.host, self.platform, self.key, self.ident = machine, host, platform, key, ident
        self.args = {"platform": platform, key: ident}
        self.label = ident if host is None else f"{machine}:{ident}"
        self.mcp = None
        self.error = None


class MCP:
    def __init__(self, path, host=None):
        self.host = host
        if host is None:
            if not os.path.exists(path):
                raise CannotRun(f"fleetest-mcp がありません: {path}")
            command = [path]
        else:   # -tt を付けない: stdio の JSON-RPC のバイト列を端末の変換で壊さない。終わりは stdin の EOF(close)
            command = remote_fleet.ssh_command(host, f"exec {REMOTE_MCP}")
        self.process = subprocess.Popen(command, cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.DEVNULL, bufsize=0)
        self.buffer = b""
        self.next_id = 0
        try:
            self.request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                        "clientInfo": {"name": "replay", "version": "1"}})
            self.write({"jsonrpc": "2.0", "method": "notifications/initialized"})
        except BaseException:
            self.close()
            raise

    def write(self, message):
        self.process.stdin.write((json.dumps(message) + "\n").encode())

    def request(self, method, params):
        self.next_id += 1
        self.write({"jsonrpc": "2.0", "id": self.next_id, "method": method, "params": params})
        deadline = time.time() + CALL_TIMEOUT
        while True:
            while b"\n" in self.buffer:
                line, self.buffer = self.buffer.split(b"\n", 1)
                try:
                    reply = json.loads(line)
                except ValueError:
                    continue
                if reply.get("id") == self.next_id:
                    return reply
            ready, _, _ = select.select([self.process.stdout], [], [], max(0, deadline - time.time()))
            if not ready:
                raise CannotRun(f"{method} が {CALL_TIMEOUT} 秒返りません")
            chunk = os.read(self.process.stdout.fileno(), 1 << 22)
            if not chunk:
                raise CannotRun("fleetest-mcp が終了しました" + (
                    f"(ssh {self.host}。ランナーのクローンの .build/out/Products/Debug/fleetest-mcp が無い・ssh が通らない)" if self.host else ""))
            self.buffer += chunk

    def tool(self, name, arguments):
        result = self.request("tools/call", {"name": name, "arguments": arguments}).get("result", {})
        text = "\n".join(c.get("text", "") for c in result.get("content", []))
        return text, bool(result.get("isError"))

    def close(self):
        if self.host is not None:   # MCP は stdin の EOF で終わる(向こうの使用中の印を自分で消させる)。効かなければ止める
            try:
                self.process.stdin.close()
                self.process.wait(timeout=10)
                return
            except (OSError, subprocess.TimeoutExpired):
                pass
        self.process.terminate()
        try:
            self.process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.process.kill()


def resolve_refs(arguments, tree):
    """`$ref:<id>` を直近の ft_snapshot の木の ref 番号へ置き換える(ref は木ごとに振り直される)。id の無い要素は `$ref:label=<ラベル>`"""
    resolved = {}
    for key, value in arguments.items():
        match = REF.match(value) if isinstance(value, str) else None
        if match:
            label = match.group(1).removeprefix("label=")
            found = re.search(rf"\[(\d+)\] button \"{re.escape(label)}\"", tree) if label != match.group(1) \
                else re.search(rf"\[(\d+)\][^\n]*id={re.escape(match.group(1))}\b", tree)
            if not found:
                raise ValueError(f"木に id={match.group(1)} がありません")
            value = int(found.group(1))
        resolved[key] = value
    return resolved


def refuse_unless_test_device(mcp, identifier):
    """確かめられない宛先には撃たない。行に名前と識別子が並ぶ ft_list_devices の本文を引く"""
    listing, is_error = mcp.tool("ft_list_devices", {})
    if is_error:
        raise CannotRun(f"端末の一覧を読めません: {listing[:240]}")
    lines = [line for line in listing.splitlines() if identifier in line]
    if not lines:
        raise CannotRun(f"端末の一覧に {identifier} がありません(個人の端末でないと確かめられない)")
    if any(name in line for line in lines for name in PERSONAL_DEVICES):
        raise CannotRun("個人の端末なので回しません")


def upper_bound(rounds):
    """失敗 0/rounds のときの失敗率の 95% 信頼の上限"""
    return 1 - 0.05 ** (1 / rounds)


def host_command(target, argv):
    """宛先の機械で撃つ argv。リモートは ssh 越し(故障の注入は宛先の端末を持つ機械の simctl / adb に撃つ)"""
    if target.host is None:
        return argv
    return remote_fleet.ssh_command(target.host, " ".join(shlex.quote(a) for a in argv))


def kill_app(target, bundle_id):
    """故障の注入: 宛先の1台のアプリだけを止める(ツールの ft_terminate を通すと印が残って別の経路になる)"""
    if target.key == "udid":
        cmd = ["xcrun", "simctl", "terminate", target.ident, bundle_id]
    else:
        cmd = ["adb", "-s", target.ident, "shell", "am", "force-stop", bundle_id]
    done = subprocess.run(host_command(target, cmd), capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)
    if done.returncode != 0:
        raise CannotRun(f"故障の注入が失敗: {done.stderr.strip()[-200:]}")


def run_directive(target, name, arguments):
    """`$` で始まる手(故障の注入・待ち)を撃つ。撃ったら True(ツールの手ではない)"""
    if name == "$wait":   # 画面の動き(通知センターの出現等)が終わるのを待つ。短いと面が出る前に判定して別の理由で赤になる
        time.sleep(arguments["seconds"])
        return True
    if name == "$killApp":
        kill_app(target, arguments["bundleId"])
        time.sleep(arguments.get("seconds", 1))
        return True
    if name == "$adb":   # 宛先の1台へ adb を直接撃つ故障の注入(ロック・ヘッズアップ等。Android だけ)
        if target.key != "serial":
            raise CannotRun("$adb は Android のケースだけ")
        done = subprocess.run(host_command(target, ["adb", "-s", target.ident, *arguments["args"]]), capture_output=True,
                              text=True, timeout=60, stdin=subprocess.DEVNULL)
        if done.returncode != 0:
            raise CannotRun(f"故障の注入 adb {' '.join(arguments['args'])} が失敗: {done.stderr.strip()[-200:]}")
        time.sleep(arguments.get("seconds", 1))
        return True
    if name == "$adbLater":   # 次の手の最中に差す故障の注入: after 秒後に adb を撃つ(待たずに次の手へ進む。探索の途中で前面を奪う形)
        if target.key != "serial":
            raise CannotRun("$adbLater は Android のケースだけ")
        adb = host_command(target, ["adb", "-s", target.ident, *arguments["args"]])
        command = "sleep {}; {}".format(arguments["after"], " ".join(shlex.quote(a) for a in adb) if target.host else
                                        " ".join(adb))
        subprocess.Popen(["bash", "-c", command], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
        return True
    return False


def round_problems(mcp, target, form):
    """1周撃って、答え合わせの食い違いを返す(空 = 通った)"""
    problems, tree, reply = [], "", ""
    for step in form["steps"]:
        name, arguments = step
        if run_directive(target, name, arguments):
            continue
        try:
            arguments = resolve_refs(arguments, tree)
        except ValueError as error:
            return [str(error)]
        text, is_error = mcp.tool(name, {**arguments, **target.args})
        reply = text
        if name == "ft_snapshot":
            tree = text
        if is_error and not form.get("allowErrors"):
            return [f"{name} が失敗: {text[:240]}"]
    problems += [f"応答にあってはいけない: {s}" for s in form.get("replyReject", []) if s in reply]
    problems += [f"応答に無い: {s}" for s in form.get("replyExpect", []) if s not in reply]
    if form.get("replyOnly"):
        return problems
    time.sleep(form.get("settleSeconds", 1))
    final, is_error = mcp.tool("ft_snapshot", target.args)
    if is_error:
        return [f"答え合わせの ft_snapshot が失敗: {final[:240]}"]
    problems += [f"無い: {s}" for s in form.get("expect", []) if s not in final]
    problems += [f"あってはいけない: {s}" for s in form.get("reject", []) if s in final]
    return problems


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def serve_web(target):
    """`"serveWeb": true` のケース: replay-cases/www を、端末から http://127.0.0.1:18799/ で読めるようにする。止める関数を返す"""
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(QuietHandler, directory=WEB_ROOT))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    adb = ["adb", "-s", target.ident, "reverse"]

    def stop():
        subprocess.run([*adb, "--remove", f"tcp:{WEB_DEVICE_PORT}"], capture_output=True, timeout=60, stdin=subprocess.DEVNULL)
        server.shutdown()
        server.server_close()
    done = subprocess.run([*adb, f"tcp:{WEB_DEVICE_PORT}", f"tcp:{server.server_address[1]}"], capture_output=True, text=True,
                          timeout=60, stdin=subprocess.DEVNULL)
    if done.returncode != 0:
        stop()
        raise CannotRun(f"端末から手元の頁を読む口を開けません: {done.stderr.strip()[-200:]}")
    return stop


def run_case(mcp, target, case, *args, **kwargs):
    if not case.get("serveWeb"):
        return run_forms(mcp, target, case, *args, **kwargs)
    stop = serve_web(target)
    try:
        return run_forms(mcp, target, case, *args, **kwargs)
    finally:
        stop()


def teardown_steps(case):
    """ケースの後に必ず撃つ手。`teardown` の欄に、横向きにするケースなら縦へ戻す手を足す(端末の向きは起動し直しても残り、
    同じ宛先の後ろのケースが横向きで回る)"""
    steps = list(case.get("teardown", []))
    if "landscape" in json.dumps([case.get("setup"), case.get("reset"), case.get("forms")], ensure_ascii=False):
        steps.append(["ft_rotate", {"orientation": "portrait"}])
    return steps


def run_teardown(mcp, target, case, emit):
    """1手が失敗しても残りを撃つ。失敗の一覧を返す"""
    errors = []
    for name, arguments in teardown_steps(case):
        try:
            if run_directive(target, name, arguments):
                continue
            text, is_error = mcp.tool(name, {**arguments, **target.args})
            if is_error:
                errors.append(f"{name}: {text[:240]}")
        except Exception as error:
            errors.append(f"{name}: {error}")
    for error in errors:
        emit(f"   ⚠️ {case['id']} の後始末が失敗(端末の設定が残っている): {error}")
    return errors


def run_forms(mcp, target, case, rounds_override, emit, record=None, tag=""):
    """tag = 複数宛先のときの " @<宛先>"(行の見分け)。emit = 1行ずつ出す関数"""
    try:
        failed_forms = run_rounds(mcp, target, case, rounds_override, emit, record, tag)
    except BaseException:
        run_teardown(mcp, target, case, emit)
        raise
    if run_teardown(mcp, target, case, emit):
        raise CannotRun(f"{case['id']} の後始末が失敗(後ろのケースが違う条件で回るので、この宛先は止める)")
    return failed_forms


def run_rounds(mcp, target, case, rounds_override, emit, record, tag):
    failed_forms = 0
    for name, arguments in case.get("setup", []):
        if run_directive(target, name, arguments):
            continue
        text, is_error = mcp.tool(name, {**arguments, **target.args})
        if is_error:
            raise CannotRun(f"{case['id']} の準備 {name} が失敗: {text[:240]}")
    for form in case["forms"]:
        rounds = rounds_override or case.get("rounds", 10)
        failures = []
        for i in range(rounds):
            for name, arguments in case.get("reset", []):
                if run_directive(target, name, arguments):
                    continue
                text, is_error = mcp.tool(name, {**arguments, **target.args})
                if is_error:
                    raise CannotRun(f"{case['id']} の戻し {name} が失敗: {text[:240]}")
            time.sleep(case.get("resetSeconds", 0.3))
            problems = round_problems(mcp, target, form)
            if problems:
                failures.append((i + 1, problems))
        label = f"{case['id']} / {form['name']}{tag}"
        if record:
            record({"case": case["id"], "form": form["name"], "rounds": rounds, "failures": len(failures)})
        if failures:
            failed_forms += 1
            emit(f"❌ {label}: {len(failures)}/{rounds} 周で食い違い")
            for i, problems in failures[:3]:
                emit(f"   周 {i}: {'; '.join(problems)}")
        else:
            emit(f"✅ {label}: 0/{rounds}(95% 上限 {upper_bound(rounds):.1%})")
            if not case.get("redConfirmed") and case.get("suite") != "baseline":
                emit(f"   ⚠️ 直しを外した版で赤を確かめていないケース: この緑は直った証拠にならない。{case.get('redNote', '')}")
    return failed_forms


def machine_state(target):
    """--record の行へ添えるマシンの状態(Scripts/machine-state.py)。リモートの宛先はその機械で読む。読めなければ None"""
    argv = [sys.executable, os.path.join(ROOT, "Scripts", "machine-state.py")]
    if target.host is not None:
        argv = remote_fleet.ssh_command(target.host, f"cd {remote_fleet.REMOTE_CLONE} && python3 Scripts/machine-state.py")
    try:
        out = subprocess.run(argv, capture_output=True, text=True, errors="replace", timeout=60, stdin=subprocess.DEVNULL)
        line = next((l for l in reversed(out.stdout.splitlines()) if l.strip().startswith("{")), "")
        return json.loads(line) if line and out.returncode == 0 else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


class Recorder:
    """--record の先へ足す。行にコミットとマシンの状態を添える(同じ条件の回だけを比べるため)。全宛先で1ファイルを共有するのでロックで直列にする"""
    def __init__(self, path):
        self.path = path
        self.lock = threading.Lock()
        self.head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True,
                                   text=True).stdout.strip()

    def writer(self, target, with_target):
        """宛先ごとの書き込み関数。with_target = 行へ宛先(機械・udid/serial)を足す(複数宛先・リモートのとき)"""
        state = machine_state(target)

        def write(row):
            extra = {"targetMachine": target.machine, target.key: target.ident} if with_target else {}
            with self.lock, open(self.path, "a") as f:
                f.write(json.dumps({**row, **extra, "commit": self.head, "machine": state}, ensure_ascii=False) + "\n")
        return write


class CaseQueue:
    """未着手のケース。空いた宛先が自分の OS に合う先頭を取る"""
    def __init__(self, cases):
        self.cases = list(cases)
        self.lock = threading.Lock()

    def take(self, target):
        """serveWeb のケースは手元の Android の宛先だけが取る(頁を出すのは手元の口)"""
        with self.lock:
            for i, case in enumerate(self.cases):
                if case["platform"] == target.platform and not (case.get("serveWeb") and (target.host or target.key != "serial")):
                    return self.cases.pop(i)
        return None


def load_cases(selected, platforms, suite=None):
    cases = []
    for path in sorted(glob.glob(os.path.join(CASES, "*.json"))):
        with open(path) as f:
            case = json.load(f)
        if selected and case["id"] not in selected:
            continue
        if case["platform"] in platforms and case.get("suite") == suite:
            cases.append(case)
    missing = set(selected or []) - {c["id"] for c in cases}
    if missing:
        raise CannotRun(f"この OS のケースにありません: {sorted(missing)}")
    return cases


def parse_targets(options, names):
    """--udid / --serial の指定 → [Target]。`<機械名>:<id>` の機械名は登録簿の名前のときだけ(adb の serial `192.168.0.5:5555` の `:` と区別する)"""
    targets = []
    for key, platform, specs in (("udid", "ios", options.udid or []), ("serial", "android", options.serial or [])):
        for spec in specs:
            machine, _, rest = spec.partition(":")
            if rest and machine in names:
                host = names[machine]
                if machine == "local":
                    host = None
                elif host is False:
                    raise CannotRun(f"{machine} は登録簿で無効です(fleetest remote machines)")
                targets.append(Target(machine, host, platform, key, rest))
            else:
                targets.append(Target("local", None, platform, key, spec))
    seen = set()
    for t in targets:
        if (t.machine, t.ident) in seen:
            raise CannotRun(f"宛先が重複しています: {t.label}")
        seen.add((t.machine, t.ident))
    return targets


def serve(target, mcp_path, queue, options, record, multi, emit_block, stop):
    """宛先1台のワーカー: MCP を起こして、取れるケースが尽きるまで回す。失敗の本数を返す(回せなければ target.error)"""
    failed = 0
    emit = print
    try:
        target.mcp = mcp = MCP(mcp_path, target.host)
        refuse_unless_test_device(mcp, target.ident)
        status, is_error = mcp.tool("ft_status", target.args)
        if is_error:
            raise CannotRun(f"宛先に届きません: {status[:240]}")
        write = record.writer(target, multi) if record else None
        while not stop.is_set():
            case = queue.take(target)
            if case is None:
                break
            if multi:
                lines = []
                try:
                    failed += run_case(mcp, target, case, options.rounds, lines.append, write, f" @{target.label}")
                finally:
                    emit_block(lines)   # 途中で回せなくなっても、そこまでの形の結果は出す
            else:
                failed += run_case(mcp, target, case, options.rounds, emit, write)
    except (CannotRun, OSError, ValueError) as error:   # 子の死(BrokenPipe)・壊れた応答も「回せなかった」= 赤と区別する
        target.error = error
    except Exception as error:   # 想定外でもこの宛先だけの「回せなかった」にする(黙って緑にしない)
        target.error = CannotRun(f"想定外の例外: {error!r}")
    return failed


def main():
    parser = argparse.ArgumentParser(description="所見の再現手順を撃って答え合わせする")
    parser.add_argument("--udid", action="append", help="iOS の宛先 [<機械名>:]<udid>(繰り返し可。他の OS の --serial と併用可)")
    parser.add_argument("--serial", action="append", help="Android の宛先 [<機械名>:]<serial>(繰り返し可)")
    parser.add_argument("--case", action="append", help="ケースの id(繰り返し可。省くとその OS の全ケース)")
    parser.add_argument("--rounds", type=int, help="形ごとの周回(省くとケースの rounds)")
    parser.add_argument("--mcp", help="手元の宛先で使う fleetest-mcp(省くと .build/out/Products/Debug/fleetest-mcp。リモートの宛先には使えない)")
    parser.add_argument("--suite", choices=["baseline"], help="baseline = 回をまたいで比べる固定の課題")
    parser.add_argument("--record", help="形ごとの結果を足す ndjson")
    options = parser.parse_args()
    if not (options.udid or options.serial):
        parser.error("--udid か --serial が要ります(宛先は明示だけ)")
    stop = threading.Event()
    threads = []
    try:
        targets = []
        if any(":" in spec for spec in (options.udid or []) + (options.serial or [])):
            try:
                registered = remote_fleet.registry()
            except (remote_fleet.RegistryError, ValueError) as error:
                raise CannotRun(str(error))
            names = {m: (h if enabled else False) for m, h, enabled in registered}
        else:
            names = {}
        targets = parse_targets(options, names)
        remotes = [t for t in targets if t.host is not None]
        if remotes and options.mcp:
            raise CannotRun("--mcp は手元の宛先だけに効きます(リモートの宛先は向こうのクローンの fleetest-mcp を使う)")
        cases = load_cases(options.case, {t.platform for t in targets}, options.suite)
        if not cases:
            raise CannotRun(f"{'・'.join(sorted({t.platform for t in targets}))} のケースがありません")
        if remotes:
            fleet = sorted({(t.machine, t.host) for t in remotes})
            report = remote_fleet.misalignment_report(fleet)
            if report:
                raise CannotRun("リモートが手元と揃っていません(始めません)\n" + "\n".join(report))
        multi = len(targets) > 1 or bool(remotes)
        record = Recorder(options.record) if options.record else None
        queue = CaseQueue(cases)
        print_lock = threading.Lock()

        def emit_block(lines):
            with print_lock:
                for line in lines:
                    print(line, flush=True)

        failures = [0] * len(targets)

        def work(index, target):
            failures[index] = serve(target, options.mcp or DEFAULT_MCP, queue, options, record, multi, emit_block, stop)

        for index, target in enumerate(targets):
            thread = threading.Thread(target=work, args=(index, target), daemon=True)
            threads.append(thread)
            thread.start()
        while any(t.is_alive() for t in threads):
            for t in threads:
                t.join(0.2)
        errors = [t for t in targets if t.error]
        for t in errors:
            print(f"⚠️ 回せませんでした{f' [{t.label}]' if multi else ''}: {t.error}")
        if errors:
            return 2
        failed = sum(failures)
        left = queue.cases
        if left:   # 宛先が無い OS のケースが残った(例: --case で選んだ Android のケースに --serial が無い)
            print(f"⚠️ 回せませんでした: 取る宛先が無いケース {[c['id'] for c in left]}(serveWeb のケースは手元の宛先だけ)")
            return 2
    except (CannotRun, OSError, ValueError) as error:
        print(f"⚠️ 回せませんでした: {error}")
        return 2
    finally:
        stop.set()
        for t in targets:
            if t.mcp:
                t.mcp.close()
    print("✅ 全部通りました" if not failed else f"❌ {failed} 形が通りません")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
