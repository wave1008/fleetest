#!/usr/bin/env python3
# テストの実行範囲を、Bash で撃つ前に検査する PreToolUse フック(.claude/settings.json の Bash に登録)。
# ユーザー方針(2026-10-11): 全体テストは作業の区切りにユーザーの運用で回す。修正の各ステップは、変更が通るテストクラスだけ。
# 断るもの:
#   - `swift test` に --filter が無い(全体)/ --filter の語がテストクラスの正確な名前でない(部分一致の語で無関係なクラスを拾う)
#   - `swift build --build-tests`(swift test が同じビルドをやり直す = 無変更でも約12秒の二重払い)
#   - 素の `npm test` / `npm run test`(全体)—— 1ファイルなら `node esbuild.mjs --tests && node --test out-test/<名前>.test.mjs`
#   - `Scripts/mutation-check.sh <json>` の各 filter がクラスの正確な名前でない / 同じ filter に向けた変異の数が、
#     その filter のテストファイルで新しく足したテスト関数の数を超える(新しいテストが無ければ 1 件まで)
#   - デバイス実行(E2E)の全体(ユーザー方針 2026-10-13「全実施を指示されたとき以外は範囲を絞る」):
#     `fleetest run` / `fleetest api run` に --scenario / --folder / --failed のどれも無い(--dry-run・--help は通す)/
#     `Scripts/e2e.sh` `e2ex.sh` `e2ey.sh` `e2ez.sh`(シナリオを絞る引数を持たない = 常に全体。何も回さない `--build-only` と
#     e2ez.sh の `--serve` は通す = `runs_no_suite`)/ `--scenario` の無い `e2e-devices.sh` /
#     `Scripts/e2e-negative.sh` に --project が無い / `Scripts/regress.py`(--dry-run を除く)/
#     `Scripts/unit-tests.py`(単体テストの全体ランナー。常に全体)
#   - **起動するスクリプトファイルの中身も同じ規則で見る**(`bash <file>`・`bash -c "<file> …"`・`nohup <file>`・実行権限の直接起動。
#     同じコマンドの中で heredoc に書いたスクリプトも本文を見る)。中身を見ないと、実行をファイルに書いて起こすだけで素通りする
#     (2026-10-13 に3回)。パスの `$VAR` は同じコマンドの `VAR=…` だけで展開し、展開できない `.sh` は断る。
#     `"$@"` で fleetest run を包む関数は、その関数を呼ぶ行を絞り込みの有無で見る
# 通す: 全体の実行はコマンドに FT_FULL_TEST=1(ユーザーが全体テストを頼んだときだけ書く)。**代入の語として**書いたときだけ数える
# (引数・コミットメッセージに現れるだけでは通さない)。
# 使い方: Scripts/test-scope-guard.py --hook(stdin の JSON の tool_input.command を見る)/ --check '<command>'(手で試す)
import glob, json, os, re, shlex, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLASS = re.compile(r"^\s*(?:final\s+)?(?:public\s+)?class\s+(\w+)\s*:\s*([\w.]+)", re.M)
NEW_TEST = re.compile(r"^\+\s*(?:@MainActor\s+)?(?:func|public func)\s+test\w*\s*\(", re.M)


def repo_root_for(path):
    """path を含む git 作業ツリーの最上位。**ROOT と同じリポジトリの作業ツリー(git worktree)だけ**を返し、それ以外は None
    (別のリポジトリの Tests でクラス名を集めると、名前を揃えるだけで検査を外せる)"""
    def git(where, *args):
        r = subprocess.run(["git", "-C", where, *args], capture_output=True, text=True)
        return r.stdout.strip() if r.returncode == 0 else None
    top = git(path, "rev-parse", "--show-toplevel")
    common = git(path, "rev-parse", "--path-format=absolute", "--git-common-dir")
    mine = git(ROOT, "rev-parse", "--path-format=absolute", "--git-common-dir")
    if not top or not common or not mine or os.path.realpath(common) != os.path.realpath(mine):
        return None
    return top


def test_classes(root=ROOT):
    """{クラス名: ファイル}。XCTestCase の子孫(名前が …Tests / …TestCase の基底も含む)。
    root は swift test を撃つ作業ツリー(別の git worktree で足したテストクラスは本線の Tests に無い)"""
    found = {}
    for path in glob.glob(os.path.join(root, "Tests", "**", "*.swift"), recursive=True):
        try:
            text = open(path, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        for name, base in CLASS.findall(text):
            if base.endswith("XCTestCase") or base.endswith("TestCase") or name.endswith("Tests"):
                found[name] = os.path.relpath(path, root)
    return found


def filter_problems(value, classes):
    """--filter の値の各語がクラスの正確な名前か。不正な語の一覧を返す"""
    bad = []
    for raw in value.split("|"):
        term = raw.strip().lstrip("^").rstrip("$")
        if not term:
            bad.append(raw)
            continue
        head = term.split("/", 1)[0]
        head = head.rsplit(".", 1)[-1]  # Module.Class
        if re.search(r"[^\w]", head) or head not in classes:
            bad.append(raw)
    return bad


def newlines_to_semicolons(command):
    """引用の外の改行を ; にする(shlex は改行を空白として扱うので、複数行のコマンドの2行目以降が1つの語の並びに混ざり、
    words[0] 判定をすり抜けた)。行末の `\\` + 改行は継続行として空白にする"""
    out, quote, i = [], None, 0
    while i < len(command):
        c = command[i]
        if c == "\\" and quote != "'" and i + 1 < len(command):
            if command[i + 1] == "\n" and quote is None:
                out.append(" ")
            else:
                out.append(command[i:i + 2])
            i += 2
            continue
        if quote:
            if c == quote:
                quote = None
        elif c in "'\"":
            quote = c
        elif c == "#" and (not out or out[-1] in " \t;"):
            # コメントは次の改行の手前まで落とす。改行を ; に変えた後に shlex のコメントに任せると、
            # 改行が無いので文字列の残り全部(後続の行のコマンドごと)を飲み、検査から消える
            j = command.find("\n", i)
            if j == -1:
                break
            i = j
            continue
        elif c == "\n":
            c = ";"
        out.append(c)
        i += 1
    return "".join(out)


class Words(list):
    """単純コマンドの語の並び。masked = サブシェルを開閉しない括弧(引用の中・`case` の `a)`)を `_` に替えた同じ並び"""
    masked = None


def mask_inert_parens(command):
    out, quote, i = [], None, 0
    while i < len(command):
        c = command[i]
        if c == "\\" and quote != "'" and i + 1 < len(command):
            out.append(c + ("_" if command[i + 1] in "()" else command[i + 1]))
            i += 2
            continue
        if quote:
            quote = None if c == quote else quote
            c = "_" if c in "()" else c
        elif c in "'\"":
            quote = c
        out.append(c)
        i += 1
    return re.sub(r"\bcase\s.*?\besac\b",
                  lambda span: re.sub(r"((?:\sin|;;)[\s;]*)([^()\s;]+)\)", r"\1\2_", span.group(0)),
                  "".join(out), flags=re.S)


def segments(command):
    """; && || | 改行で区切った単純コマンドの語の並び(引用の中の | と改行は区切らない)"""
    parts = [Words(words) for words in split_commands(command)]
    masked = split_commands(mask_inert_parens(newlines_to_semicolons(command)))  # コメントの中の引用符を数えない
    if [len(p) for p in parts] == [len(m) for m in masked]:
        for part, mask in zip(parts, masked):
            part.masked = mask
    return parts


def split_commands(command):
    original = command
    command = newlines_to_semicolons(command)
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|")
    lexer.whitespace_split = True
    out, cur = [], []
    try:
        for tok in lexer:
            if tok and set(tok) <= set(";&|"):
                if cur:
                    out.append(cur)
                cur = []
            else:
                cur.append(tok)
    except ValueError:
        # shlex が読めなくても bash は読める形がある($'…\'…' 等)。判定を丸ごとやめると素通りするので区切りだけで分ける
        return [w for w in (part.split() for part in re.split(r"[;&|\n]+", original)) if w]
    if cur:
        out.append(cur)
    return out


def unwrap(words):
    """サブシェル・コマンド置換・グループの括弧を外す(`(cd x` / `npm test)` / `out=$(swift test`)"""
    words = list(words)
    if words:
        words[0] = re.sub(r"^(\w+=)?\$\(", "", words[0])
    while words and words[0][:1] in ("(", "{", ""):
        words[0] = words[0][1:]
        if not words[0]:
            words.pop(0)
    while words and (not words[-1] or (words[-1][-1] in ")}" and "(" not in words[-1] and "{" not in words[-1])):
        words[-1] = words[-1][:-1]
        if not words[-1]:
            words.pop()
    return words


# 後ろのコマンドをそのまま起こす語と、値を取るそのオプション
PREFIXES = {"nohup": (), "env": ("-u",), "time": (), "nice": ("-n",), "caffeinate": ("-t", "-w"), "command": (),
            "xcrun": ("--sdk", "--toolchain"), "exec": (), "sudo": ("-u",), "export": (), "!": (),
            "timeout": ("-s", "-k", "--signal", "--kill-after"),
            "if": (), "then": (), "else": (), "elif": (), "while": (), "until": (), "do": ()}


def strip_prefixes(words):
    """先頭の `VAR=value` と前置きの語を外す。(残りの語, 外した代入)を返す"""
    assigned = []
    while words:
        if re.match(r"^\w+=", words[0]):
            assigned.append(words[0])
            words = words[1:]
            continue
        name = os.path.basename(words[0])
        if name not in PREFIXES:
            break
        words = words[1:]
        while words and words[0].startswith("-"):
            flag, words = words[0], words[1:]
            if flag in PREFIXES[name]:
                words = words[1:]
        if name == "timeout":
            words = words[1:]  # 時間の引数
    return words, assigned


def script_words(words):
    """`bash -x x.sh …` / `python3 -u x.py …` は x から後ろを返す。-c / -m とそれ以外のコマンドはそのまま"""
    if not words:
        return words
    head = os.path.basename(words[0])
    shell = head in SHELLS
    if not shell and not head.startswith("python"):
        return words
    j = 1
    while j < len(words) and words[j].startswith("-"):
        # python の `-` は標準入力が本体で、後ろの語はその引数(シェルの `-` はフラグの終わり = 次の語がスクリプト)
        if words[j] in ("-c", "-m") or (not shell and words[j] == "-") or (shell and re.fullmatch(r"-[a-z]*c", words[j])):
            return words
        j += 2 if words[j] in ("-o", "-W", "-X") else 1
    return words[j:] if j < len(words) else words


def after_cd(words, env, cwd):
    """words が `cd <dir>` なら移った先、そうでなければ cwd のまま(展開できない先は追わない)"""
    if len(words) >= 2 and words[0] == "cd":
        target = os.path.expanduser(expand(words[1], env))
        if "$" not in target:
            return os.path.normpath(os.path.join(cwd, target))
    return cwd


def subshell_depths(raw):
    """括弧を外す前の語の並びが開くサブシェルの数と、閉じる数(中の `cd` は閉じたら効かない。`{ }` は効き続ける)"""
    text = " ".join(getattr(raw, "masked", None) or raw)
    head = re.match(r"^(?:\w+=)?[$({ ]*", text).group(0)
    inner = closes = 0
    for ch in text[len(head):]:
        if ch == "(":
            inner += 1
        elif ch == ")" and inner:
            inner -= 1
        elif ch == ")":
            closes += 1
    return head.count("(") + inner, closes


def walk_cwd(raw, env, cwd, outer):
    """raw を撃つ場所と、その後の場所を返す。outer = 開いているサブシェルの外の場所の積み(書き換える)"""
    opens, closes = subshell_depths(raw)
    outer.extend([cwd] * opens)
    here = after_cd(strip_prefixes(unwrap(raw))[0], env, cwd)
    after = here
    for _ in range(closes):
        if outer:
            after = outer.pop()
    return here, after


def option_value(tokens, name):
    for i, tok in enumerate(tokens):
        if tok == name and i + 1 < len(tokens):
            return tokens[i + 1]
        if tok.startswith(name + "="):
            return tok[len(name) + 1:]
    return None


def option_values(tokens, name):
    """name の全ての値(--filter は繰り返しで和になる)"""
    out = []
    for i, tok in enumerate(tokens):
        if tok == name and i + 1 < len(tokens):
            out.append(tokens[i + 1])
        elif tok.startswith(name + "="):
            out.append(tok[len(name) + 1:])
    return out


def branch_start(root=ROOT):
    """main から枝分かれした点(枝でまとまりごとにコミットした分も、まだ変異を回していない新しいテストに数える)。
    main の上・main が無いクローンでは HEAD = 未コミットの差分だけ"""
    base = subprocess.run(["git", "-C", root, "merge-base", "main", "HEAD"], capture_output=True, text=True)
    return base.stdout.strip() if base.returncode == 0 and base.stdout.strip() else "HEAD"


def new_tests_in(files, root=ROOT):
    """枝分かれの後の差分(コミット済み + 未コミット + 未追跡)で、その files に新しく足したテスト関数の数。root = 変異を撃つ作業ツリー"""
    base = branch_start(root)
    count = 0
    for f in files:
        full = os.path.join(root, f)
        tracked = subprocess.run(["git", "-C", root, "ls-files", "--error-unmatch", f],
                                 capture_output=True).returncode == 0
        if tracked:
            diff = subprocess.run(["git", "-C", root, "diff", base, "-U0", "--", f],
                                  capture_output=True, text=True).stdout
        else:
            try:
                diff = "".join("+" + line for line in open(full, encoding="utf-8", errors="replace"))
            except OSError:
                diff = ""
        count += len(NEW_TEST.findall(diff))
    return count


def mutation_problems(json_path, classes, root=ROOT, cwd=None):
    # **読めなければ断る**(通さない)。フックはシェルを通る前の文字列を見るので、`$S/mut.json` のような変数のパスは
    # 開けない —— 「読めなければ判定しない」にしていた間、変数で書いた変異テストは1度も検査されなかった(2026-10-11)
    if "$" in json_path:
        return [f"変異の JSON のパスにシェル変数がある({json_path})。フックは展開前の文字列しか見られないので、絶対パスで直接書く"]
    path = json_path if os.path.isabs(json_path) else os.path.join(cwd or os.getcwd(), json_path)
    try:
        mutations = json.load(open(path, encoding="utf-8"))
    except (OSError, ValueError) as error:
        return [f"変異の JSON を読めない({json_path}: {error})。範囲を検査できないので撃たない"]
    problems, groups = [], {}
    for m in mutations:
        value = m.get("filter", "")
        bad = filter_problems(value, classes)
        if bad:
            problems.append(f"変異「{m.get('label')}」の filter に、テストクラスの正確な名前でない語がある: {bad}")
            continue
        key = frozenset(t.strip().lstrip("^").rstrip("$").split("/", 1)[0].rsplit(".", 1)[-1]
                        for t in value.split("|"))
        groups.setdefault(key, []).append(m.get("label"))
    for key, labels in groups.items():
        files = sorted({classes[c] for c in key})
        allowed = max(new_tests_in(files, root), 1)
        if len(labels) > allowed:
            problems.append(
                f"filter {'|'.join(sorted(key))} に向けた変異が {len(labels)} 件ある({labels})が、そのテストファイルで"
                f"新しく足したテスト関数は {allowed if allowed > 1 else '0〜1'} 本。変異は新しいテスト1本につき1件"
                "(新しいテストが無ければ1件)")
    return problems


NARROWING = ("--scenario", "--folder", "--failed")
FULL_SUITE_SCRIPTS = ("e2e.sh", "e2ex.sh", "e2ey.sh", "e2ez.sh", "e2e-devices.sh")
SHELLS = ("bash", "sh", "zsh")
MAX_DEPTH = 3
# --build-only / --serve と並べてよい引数(対象の絞り込みと作り直しだけ)。載せないもの: --align・--performance・--negative 等(ほかの仕事を起こす)
NO_SUITE_COMPANIONS = ("--build-only", "--rebuild", "--ios", "--android", "--ios-inapp-boost", "--ios-xcuitest",
                       "--cmp", "--flutter", "--rn", "--android-native", "--ios-native")


def drop_redirections(words):
    """`> log` / `2>` / `</dev/null` を行き先ごと外す。行き先の `--build-only` を引数と数えないため。(残り, 読めたか)"""
    # ヒア文字列・ヒアドキュメント・読み書き両用は行き先の取り方が違う = 読めない側に倒す。
    # `&>`・`>&`・`>|` は segments が & と | で切るので、行き先は同じ並びに来ない(指定を数え落とす = 断る側)
    if any("<<" in w or "<>" in w for w in words):
        return words, False
    out, i = [], 0
    while i < len(words):
        m = re.fullmatch(r"\d*(?:>>?|<)(.*)", words[i], re.S)
        if not m:
            out.append(words[i])
            i += 1
            continue
        i += 1
        target = m.group(1)
        if not target and i < len(words):
            target = words[i]
            i += 1
        if re.search(r"[()`]", target):  # コマンド置換・プロセス置換
            return out, False
    return out, True


def runs_no_suite(raw_words, env, cwd):
    """e2e*.sh がスイートを回さない指定か(SUT のビルドだけ・サーバーだけ)。
    引数は**書かれた文字のまま**で見る(変数の展開は同じコマンドの最後の代入を拾うので、撃つ時点の値と食い違いうる)。
    知らない引数が1つでもあれば回す側に倒す"""
    words = strip_prefixes(raw_words)[0]
    words = script_words(words)
    if not words:
        return False
    path = expand(words[0], env)
    full = path if os.path.isabs(path) else os.path.join(cwd, path)
    # 同じ名前の別のスクリプトは中身を検査していない = 通さない(作業ツリーごとの Scripts/ は通す)
    if not os.path.isfile(full) or not os.path.isfile(os.path.join(os.path.dirname(full), "test-scope-guard.py")):
        return False
    name = os.path.basename(path)
    args, readable = drop_redirections(words[1:])
    if not readable:
        return False
    if name != "e2e.sh" and args[:1] == ["--on"]:
        if len(args) < 2 or not re.fullmatch(r"\w[\w.-]*", args[1]):
            return False
        args = args[2:]
    allowed = NO_SUITE_COMPANIONS + {"e2e.sh": ("--local",), "e2ez.sh": ("--serve",)}.get(name, ())
    return all(a in allowed for a in args) and ("--build-only" in args or (name == "e2ez.sh" and "--serve" in args))


def has_flag(words, names):
    return any(w == n or w.startswith(n + "=") for w in words for n in names)


def expand(text, env):
    """`$VAR` / `${VAR}` を env(同じコマンドの代入)→ フックの環境変数の順で展開する。知らない名前はそのまま残す"""
    return re.sub(r"\$\{?(\w+)\}?",
                  lambda m: env.get(m.group(1), os.environ.get(m.group(1), m.group(0))), text)


def assignments(text):
    """`NAME=value` の代入(行頭・; && の後)。値は引用を外す"""
    env = {}
    for m in re.finditer(r"(?:^|[;&|\s])(\w+)=(\"[^\"]*\"|'[^']*'|[^\s;&|]+)", text, re.M):
        value = m.group(2).strip("\"'")
        if "$(" in value or "`" in value:
            env.pop(m.group(1), None)  # コマンド置換は展開できない = 知らない名前として扱う
            continue
        env[m.group(1)] = value
    return env


def logical_lines(text):
    """行末の \\ を繋いだ論理行"""
    out, cur = [], ""
    for line in text.splitlines():
        if line.rstrip().endswith("\\"):
            cur += line.rstrip()[:-1] + " "
            continue
        out.append(cur + line)
        cur = ""
    if cur:
        out.append(cur)
    return out


HEREDOC = re.compile(r"^([^\n]*?)<<-?\s*['\"]?(\w+)['\"]?([^\n]*)\n(.*?)\n\2\s*$", re.S | re.M)


def strip_heredocs(command):
    """heredoc の本文を外したコマンド(本文は別のスクリプト = 外側の変数や区切りに混ぜない)"""
    return HEREDOC.sub(lambda m: m.group(1) + m.group(3), command)


def heredoc_scripts(command):
    """heredoc でシェルスクリプトとして書かれた本文(`cat > x.sh <<EOF` / `cat <<EOF > x.sh` / `bash <<EOF`)"""
    out = []
    for m in HEREDOC.finditer(command):
        head = m.group(1)
        if re.search(r"\.sh\b", head) or re.search(r"(^|[\s;&|])(bash|sh|zsh)\s*$", head.rstrip()) \
                or re.search(r"(>|\btee\b(\s+-a)?)\s*[\"']?[^\s;&|<>]*\.sh\b", m.group(3)):
            out.append(m.group(4))
    return out


def script_text_problems(text, env, full_ok, depth, cwd):
    """スクリプトの本文を論理行ごとに見る。`"$@"` で fleetest run を包む関数は呼び出し行で見る"""
    env = {**env, **assignments(text)}
    reasons = []
    wrappers = set()
    lines = logical_lines(text)
    for i, line in enumerate(lines):
        if re.search(r"fleetest\"?\s+(api\s+)?run\b", expand(line, env)) and re.search(r"\$[@*]", line) \
                and not has_flag(line.split(), NARROWING + ("--dry-run",)):  # 本体で絞っていれば呼び出し行は見ない
            for back in reversed(lines[:i + 1]):
                m = re.match(r"\s*(?:function\s+)?(\w+)\s*\(\)", back)
                if m:
                    wrappers.add(m.group(1))
                    break
    outer = []
    for line in lines:
        reasons.extend(check(line, env, full_ok, depth, cwd))
        for part in segments(line):
            cwd = walk_cwd(part, env, cwd, outer)[1]
        words = line.split()
        if words and words[0] in wrappers and not has_flag(words, NARROWING + ("--dry-run", "--help")) and not full_ok:
            reasons.append(f"fleetest run を包む関数 {words[0]} の呼び出しに --scenario / --folder / --failed が無い: {line.strip()[:120]}")
    return reasons


def file_problems(path_word, env, full_ok, depth, cwd):
    """起動するファイルの中身を見る。リポジトリの Scripts/ は名前の規則で見るので中身は読まない"""
    path = expand(path_word, env)
    if "$" in path:
        # 断るのは利用者が打った一番外のコマンドだけ。スクリプトの中の `$(dirname "$0")` / `$1` は補助スクリプトの普通の書き方
        if depth == 0 and re.fullmatch(r"\S+\.sh", path):
            return [f"起動するスクリプトのパスに展開できない変数がある({path_word})。フックは中身を検査できないので、"
                    "同じコマンドで代入するか絶対パスで書く"]
        return []
    full = path if os.path.isabs(path) else os.path.join(cwd, path)
    if not os.path.isfile(full) or os.path.commonpath([os.path.realpath(full), os.path.join(ROOT, "Scripts")]) == \
            os.path.join(ROOT, "Scripts"):
        return []
    try:
        if os.path.getsize(full) > 512 * 1024:
            return []
        text = open(full, encoding="utf-8").read()
    except (OSError, UnicodeDecodeError):
        return []
    return script_text_problems(text, env, full_ok, depth + 1, cwd)


def device_run_problems(words, env, full_ok, depth, cwd, has_args=True):
    """E2E の全体と、起動するスクリプトの中身"""
    reasons = []
    raw_words = words
    words = strip_prefixes([expand(w, env) for w in words])[0]
    if not words:
        return reasons
    # `bash Scripts/e2e.sh`・`python3 -u Scripts/regress.py` は先頭をスクリプト名に読み替えて、名前の規則を同じに通す
    # (file_problems はリポジトリの Scripts/ の中身を読まないので、これが無いと名前の規則がどちらにも掛からない)
    shell_script = None
    script = script_words(words)
    if script is not words:
        if os.path.basename(script[0]) in FULL_SUITE_SCRIPTS + ("e2e-negative.sh", "regress.py", "unit-tests.py"):
            words = script
        elif os.path.basename(words[0]) in SHELLS:
            shell_script = script[0]
    head = os.path.basename(words[0])
    # `$@` / `$*` で引数を受け渡すだけの行は判定しない(包む関数の呼び出し行で見る = script_text_problems)。
    # 受け渡す引数が無い所(打ったコマンドの一番外)では空に展開されるだけなので、書いてあっても判定する
    passes_args = has_args and any(w in ("$@", "$*") for w in words)
    if not full_ok and not passes_args and not has_flag(words, ("--help", "-h")):
        if head == "fleetest":
            rest = words[1:]
            if rest[:1] == ["api"]:
                rest = rest[1:]
            if rest[:1] == ["run"] and not has_flag(rest, NARROWING + ("--dry-run",)):
                reasons.append("fleetest run に --scenario / --folder / --failed が無い(プロジェクトの全シナリオ)。"
                               "全実施を指示されたとき以外は、変更が通るシナリオを --scenario で名指しする"
                               "(全実施を頼まれたときだけ FT_FULL_TEST=1 を書く)")
        if head == "e2e-devices.sh" and not has_flag(words, ("--scenario",)):
            reasons.append("e2e-devices.sh に --scenario が無い(実機の全シナリオ)。全実施を指示されたとき以外は"
                           " --scenario で絞る(全実施を頼まれたときだけ FT_FULL_TEST=1 を書く)")
        elif head in FULL_SUITE_SCRIPTS and head != "e2e-devices.sh" and not runs_no_suite(raw_words, env, cwd):
            reasons.append(f"{head} はシナリオを絞る引数を持たない(常にスイート全体)。全実施を指示されたとき以外は"
                           " fleetest run --scenario で絞る(全実施を頼まれたときだけ FT_FULL_TEST=1 を書く)")
        # 回帰の包み(Scripts/regress.py。python3 経由でも)は常に全体。--dry-run は対象と撃つコマンドを出すだけ。
        # **パス付きの起動だけ数える**(PATH に無いので素の名前では起動できない。素の名前で数えると、本文の行頭に
        # 「regress.py の…」と書いたコミットメッセージの行を起動と読んで断った)
        invoked = words[0]
        if os.path.basename(invoked) == "regress.py" and "/" in invoked and not has_flag(words, ("--dry-run",)):
            reasons.append("regress.py は回帰の全体(E2E / E2EX / E2EY を全マシンで)。全実施を指示されたとき以外は"
                           " fleetest run --scenario で絞る(全実施を頼まれたときだけ FT_FULL_TEST=1 を書く)")
        # 単体テストの全体ランナー(Scripts/unit-tests.py)は絞る引数を持たない = 常に全体
        if os.path.basename(invoked) == "unit-tests.py" and "/" in invoked:
            reasons.append("unit-tests.py は単体テストの全体。全体テストは作業の区切りにユーザーが回す運用 ——"
                           " 変更が通るテストクラスを swift test --filter '<Class>' で名指しする"
                           "(ユーザーが全体テストを頼んだときだけ FT_FULL_TEST=1 を書く)")
        if head == "e2e-negative.sh" and not has_flag(words, ("--project",)):
            reasons.append("e2e-negative.sh に --project が無い(陽性対照の全体)。--project で絞る"
                           "(全実施を頼まれたときだけ FT_FULL_TEST=1 を書く)")
    if depth >= MAX_DEPTH:
        return reasons
    if shell_script is not None:
        reasons.extend(file_problems(shell_script, env, full_ok, depth, cwd))
    elif "/" in words[0] and head not in SHELLS and head != "fleetest" and head not in FULL_SUITE_SCRIPTS:
        reasons.extend(file_problems(words[0], env, full_ok, depth, cwd))
    return reasons


def pkill_problems(text):
    """`pkill -f` がエディタに当たるなら断る(heredoc・スクリプトの本文も行ごとに見る)。パターンは正規表現でコマンドライン全体に当たる:
    `c.py` が `--enable-zero-copy` の copy に一致した。**BSD の pkill は最初のパターンより後ろをオプションと読まない**ので
    `pkill -f X -n` の `-n` は2つ目のパターンになり、`--num-raster-threads` の VS Code と `-no-window` の Emulator まで落とした。
    今のプロセス一覧で見るので長さの定数を置かない。パターンの中の `$VAR` は何にでも当たるものとして見る"""
    reasons = []
    for line in logical_lines(text):
        for found in re.finditer(r"(?:^|[\s;&|(\"'])pkill\s+([^;&|\n]*)", line):
            try:
                args = shlex.split(found.group(1))
            except ValueError:
                continue
            patterns = []
            full = False
            while args and args[0].startswith("-") and args[0] != "--":   # 最初のパターンまでがオプション
                flag = args.pop(0)
                full = full or (not flag.startswith("--") and "f" in flag)
                if flag in ("-t", "-u", "-g", "-G", "-P", "-U", "-s", "-F") and args:
                    args.pop(0)
            patterns = [a for a in args if a != "--"]
            if not full or not patterns:
                continue
            for pattern in patterns:
                probe = re.sub(r"\$\{?\w+\}?", ".*", pattern)
                r = subprocess.run(["pgrep", "-fl", "--", probe], capture_output=True, text=True)
                hits = [l for l in r.stdout.splitlines()
                        if re.search(r"Visual Studio Code|claude-code|\.vscode/extensions|qemu-system", l)
                        and not re.search(r"test-scope-guard|/bin/zsh -c", l)]
                if hits:
                    reasons.append(f"`pkill -f` のパターン `{pattern}` は VS Code / Claude Code / Emulator の {len(hits)} 個のプロセスにも当たる"
                                   "(パターンは正規表現でコマンドライン全体に当たる。パターンの後ろのオプションも別のパターンになる)。"
                                   "自分が起こした PID か、完全な文字列で止める")
    return reasons


def takes_args(command):
    """打ったコマンドの中に `$@` へ値が入る形(関数の定義・`set -- …`)があるか"""
    return re.search(r"\w\s*\(\)\s*[{(]|\bfunction\s+\w|\bset\s+--\s", command) is not None


def check(command, env=None, full_ok=None, depth=0, cwd=None, has_args=False):
    """断る理由の一覧(空 = 通す)。cwd = コマンドを撃つ場所(フックの入力の cwd)。`cd <dir>` を追ってテストクラスを集める作業ツリーを決める"""
    outer = strip_heredocs(command)
    raws = segments(outer)
    segs = [unwrap(t) for t in raws]
    full_ok = full_ok or any("FT_FULL_TEST=1" in strip_prefixes(t)[1] for t in segs)
    env = {**(env or {}), **assignments(outer)}
    cwd = cwd or os.getcwd()
    class_cache = {}

    def root_here():
        return (repo_root_for(cwd) if os.path.isdir(cwd) else None) or ROOT

    def classes_here():
        root = root_here()
        if root not in class_cache:
            class_cache[root] = test_classes(root)
        return class_cache[root]

    reasons = pkill_problems(command)
    subshells, after = [], cwd
    for raw, tokens in zip(raws, segs):
        words = strip_prefixes([t for t in tokens if not re.match(r"^\w+=", t)])[0]  # 代入と前置きの語を飛ばす
        cwd, after = walk_cwd(raw, env, after, subshells)
        # **`bash -c '<コマンド>'` の中も検査する**(引用の中は1つの語に見えるので、そのままだと素通りする)
        for i, tok in enumerate(words[:-1]):
            if os.path.basename(tok) in SHELLS and re.fullmatch(r"-[a-z]*c", words[i + 1]) and i + 2 < len(words):
                # 中身は打ったコマンドそのもの = 同じ深さ。`bash -c '…' 名前 引数…` の引数は中の `$@` へ入る
                reasons.extend(check(words[i + 2], env, full_ok, depth, cwd, has_args=len(words) > i + 4))
        reasons.extend(device_run_problems(tokens, env, full_ok, depth, cwd,
                                           has_args or depth > 0 or takes_args(outer)))
        if len(words) >= 2 and os.path.basename(words[0]) == "swift" and words[1] == "test":
            if "--help" in words or "-h" in words:
                continue
            values = [expand(v, env) for v in option_values(words, "--filter")]  # 同じコマンドの `T=Class; swift test --filter $T` を通す
            if not values:
                if not full_ok:
                    reasons.append("swift test に --filter が無い(全体)。全体テストは作業の区切りにユーザーが回す運用 ——"
                                   "変更が通るテストクラスを --filter '<Class>|<Class>' で名指しする"
                                   "(ユーザーが全体テストを頼んだときだけ FT_FULL_TEST=1 を書く)")
            for value in values:  # 繰り返した --filter は和として効く = 全部見る
                if "$" in value:
                    reasons.append(f"--filter の値に展開できない変数がある({value})。フックは同じコマンドの代入しか読めないので、"
                                   "同じコマンドで代入するかクラス名を直接書く")
                    continue
                bad = filter_problems(value, classes_here())
                if bad:
                    reasons.append(f"--filter の語がテストクラスの正確な名前でない: {bad}。部分一致の語は無関係なクラスまで拾う"
                                   "—— クラス名(または Class/testMethod)を正確に書く")
        if len(words) >= 2 and os.path.basename(words[0]) == "swift" and words[1] == "build" \
                and "--build-tests" in words:
            reasons.append("swift build --build-tests は打たない(swift test が同じビルドをやり直す = 無変更でも約12秒の二重払い)。swift test --filter <Class> だけを打つ")
        if len(words) >= 2 and words[0] == "npm" and (words[1] == "test" or words[1:3] == ["run", "test"]) \
                and not full_ok:
            reasons.append("npm test は全体(2000 件超)。1ファイルなら vscode-fleetest で"
                           " `node esbuild.mjs --tests && node --test out-test/<名前>.test.mjs`"
                           "(ユーザーが全体テストを頼んだときだけ FT_FULL_TEST=1 を書く)")
        # 起動している形だけ見る(行頭 / 前置きの語・bash・sh・zsh・python の直後)。引数に名前が現れるだけ(wc・git add・cat 等)は見ない
        script = script_words(words)
        if len(script) >= 2 and os.path.basename(script[0]) == "mutation-check.sh" \
                and script[1] not in ("--purge", "--warm-remotes"):
            reasons.extend(mutation_problems(script[1], classes_here(), root_here(), cwd))
    cwd = after
    if depth < MAX_DEPTH:
        for body in heredoc_scripts(command):
            reasons.extend(script_text_problems(body, env, full_ok, depth + 1, cwd))
    return list(dict.fromkeys(reasons))


if __name__ == "__main__":
    if sys.argv[1:2] == ["--check"]:
        print("\n".join(check(" ".join(sys.argv[2:]))) or "ok")
        sys.exit(0)
    if sys.argv[1:] != ["--hook"]:
        print(__doc__ or "usage: test-scope-guard.py --hook | --check '<command>'")
        sys.exit(0)
    data = json.load(sys.stdin)
    reasons = check((data.get("tool_input") or {}).get("command", ""), cwd=data.get("cwd"))
    if reasons:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": "テストの範囲が広い(Scripts/test-scope-guard.py): " + " / ".join(reasons)}},
            ensure_ascii=False))
    sys.exit(0)
