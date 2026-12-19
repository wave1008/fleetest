#!/usr/bin/env python3
# リポジトリのファイル(Sources・docs・Scripts 等)を読むテストだけを回す。git の pre-push フック
# (Scripts/git-hooks/pre-push)と release.sh の最初の段が呼ぶ。
# なぜ: 呼び出しの本数・形を表で固定する走査テストは、全体テスト(作業の区切りにだけ回す)まで赤が溜まり、
#   リリースで7件まとめて見つかった(うち1件は表の漏れでなく本物の漏れ)。崩したコミットの直後に捕まえる。
#   **赤のとき表を自動で今のソースに合わせない** —— 表が見張っている漏れまで黙って通る(ユーザー決定)。
# 選び方: テストのメソッド単位。本文がソース・docs のパスの文字列(READS。Tests/Fixtures のコーパスは数えない =
#   重い実アプリの木の照合まで入る)に当たるか、同じファイルの中で読む印に当たる
#   関数・欄(推移的に)の名前を使うメソッド。クラス単位で選ぶと機能テストを抱えたクラスまで入り、全体テストと
#   ほぼ同じ所要になる(実測: クラス単位 729 クラス・和 1,333 秒 / メソッド単位で和 約 190 秒)。
#   印に当たらない形で読むテストは漏れる(その赤は全体テストが拾う)。
# 使い方: Scripts/source-scan-tests.py [--jobs N] [--skip-build] [--list]
import argparse, concurrent.futures as cf, glob, importlib.util, os, re, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOG_DIR = os.path.join(ROOT, ".fleetest", "source-scan-tests")
READS = re.compile(r'"(Sources|docs|Scripts|TestProjects|vscode-fleetest|Runner|AndroidRunner|InAppBridge|Bench|E2E\w*App\w*|third_party|\.claude|CLAUDE\.md|AGENTS\.md|README)[/".]')
DECL = re.compile(r'\b(?:func|var|let)\s+(\w+)')
TEST_FUNC = re.compile(r'\bfunc\s+(test\w*)\s*\(')
CLASS_DECL = re.compile(r'^\s*(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase', re.M)

spec = importlib.util.spec_from_file_location("unit_tests", os.path.join(ROOT, "Scripts", "unit-tests.py"))
unit_tests = importlib.util.module_from_spec(spec)
spec.loader.exec_module(unit_tests)


def block_after(text, start):
    """start 以降の宣言の本文: 括弧({[)の釣り合いが取れた行末まで(`func … {` の本体・`let x = [` の複数行の値を含む)。
    文字列の中の括弧は数えない粗い走査なので、釣り合いが崩れても次の宣言までに止まらないだけ(選びすぎる側に倒れる)"""
    depth, i, opened = 0, start, False
    while i < len(text):
        c = text[i]
        if c in "{[(":
            depth += 1
            opened = True
        elif c in "}])":
            depth -= 1
        elif c == "\n" and depth <= 0 and (opened or not text[start:i].rstrip().endswith("=")):
            return text[start:i]
        i += 1
    return text[start:]


def selected_tests():
    """{"Mod.Class": [testName, ...]}"""
    picked = {}
    for path in sorted(glob.glob(os.path.join(ROOT, "Tests", "*", "**", "*.swift"), recursive=True)):
        text = open(path, encoding="utf-8", errors="replace").read()
        module = os.path.relpath(path, os.path.join(ROOT, "Tests")).split(os.sep)[0]
        decls = [(m.group(1), block_after(text, m.start())) for m in DECL.finditer(text)]
        readers = {name for name, body in decls if READS.search(body)}
        while True:  # 読む関数・欄を使う関数・欄も読む(同じファイルの中で推移的に)
            grown = {name for name, body in decls if name not in readers
                     and any(re.search(r'\b' + re.escape(r) + r'\b', body) for r in readers)}
            if not grown:
                break
            readers |= grown
        classes = [(m.start(), m.group(1)) for m in CLASS_DECL.finditer(text)]
        for m in TEST_FUNC.finditer(text):
            owner = [c for s, c in classes if s < m.start()]
            if not owner:
                continue
            body = block_after(text, m.start())
            if READS.search(body) or any(re.search(r'\b' + re.escape(r) + r'\b', body) for r in readers - {m.group(1)}):
                picked.setdefault(f"{module}.{owner[-1]}", []).append(m.group(1))
    return picked


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 1) - 2))
    ap.add_argument("--skip-build", action="store_true")
    ap.add_argument("--list", action="store_true", help="選んだテストを並べるだけ(ビルドも実行もしない)")
    args = ap.parse_args()

    picked = selected_tests()
    if args.list:
        for k in sorted(picked):
            for t in picked[k]:
                print(f"{k}/{t}")
        return
    t0 = time.time()
    if not args.skip_build and unit_tests.run(["swift", "build", "--build-tests"]).returncode != 0:
        sys.exit("build failed")
    debug = os.path.realpath(os.path.join(ROOT, ".build", "debug"))
    os.makedirs(LOG_DIR, exist_ok=True)
    for old in glob.glob(os.path.join(LOG_DIR, "*")):
        os.remove(old)
    helper = unit_tests.toolchain_path("../libexec/swift/pm/swiftpm-xctest-helper")
    xctest = unit_tests.run(["xcrun", "-f", "xctest"], capture_output=True, text=True, check=True).stdout.strip()
    listed, bundle_of = {}, {}
    for b in sorted(glob.glob(os.path.join(debug, "*.xctest"))):
        for k, tests in unit_tests.list_bundle(helper, b, LOG_DIR).items():
            listed[k], bundle_of[k] = set(tests), b
    # 一覧に無い名前(#if で外れた・入れ子の型の中)は落とす。xctest に無い名前を渡すと何も回らずに緑に見える
    jobs = [(k, sorted(set(ts) & listed[k])) for k, ts in picked.items() if k in listed and set(ts) & listed[k]]
    expected = {f"{k}/{t}" for k, ts in jobs for t in ts}

    def execute(job):
        k, tests = job
        proc = subprocess.run([xctest, "-XCTest", ",".join(f"{k}/{t}" for t in tests), bundle_of[k]], cwd=ROOT,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                              timeout=unit_tests.PROCESS_TIMEOUT_SECONDS)
        return k, proc.returncode, proc.stdout

    seen, failed, bad_logs, failed_outputs = set(), [], [], []
    with cf.ThreadPoolExecutor(args.jobs) as pool:
        for k, rc, out in pool.map(execute, jobs):
            ends = unit_tests.CASE_END.findall(out)
            seen |= {f"{m}.{c}/{n}" for m, c, n, _, _ in ends}
            bad = [f"{m}.{c}/{n}" for m, c, n, s, _ in ends if s == "failed"]
            if bad or rc != 0:
                log = os.path.join(LOG_DIR, k + ".log")
                open(log, "w").write(out)
                failed_outputs.append(out)
                failed += bad or [k]
                bad_logs.append(os.path.relpath(log, ROOT))
    missing = sorted(expected - seen)
    print(f"source-scan tests: {len(expected)} tests in {len(jobs)} classes, {len(failed)} failed,"
          f" {len(missing)} did not finish ({time.time() - t0:.1f}s)")
    for f in sorted(failed):
        print(f"  FAILED {f}")
    for m in missing[:20]:
        print(f"  DID NOT FINISH {m}")
    for log in bad_logs:
        print(f"  log: {log}")
    hint = unit_tests.vision_anomaly_hint(failed_outputs)
    if hint:
        print(hint)
    if failed or missing:
        print("A test that pins the shape of the source is red. Read it before changing its table: if the source"
              " skipped the shared path, fix the source, not the table.")
        sys.exit(1)


if __name__ == "__main__":
    main()
