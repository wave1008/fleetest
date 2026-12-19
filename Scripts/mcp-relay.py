#!/usr/bin/env python3
# 初見のエージェントに、Bash 経由で fleetest-mcp を叩かせる中継(MCP の版を差し替えて比べたいとき用)。
# **第一の手段は Scripts/mcp-bench.sh**(本物の MCP 接続 = ツールの定義がクライアントの読み込みで渡る)。これはそれで回せない
# 課題・版の比較のときだけ使う。
#
# **ツールの定義(説明・引数の定義)を見せない中継は、説明文の変更を測れない**(2026-12-19: 手作りの中継が定義を渡さず、
# 説明文に足した注意が届かないまま「書き間違いが減らない」と測っていた)。なので:
#   - `schema <tool>` が tools/list の定義をそのまま見せる(クライアントがツールを読み込むのと同じ)
#   - **定義を読む前の呼び出しは中継が断る**(サーバへ送らない)。断りの1行が読み方を言う = 指示文に書き忘れても定義は必ず届く
#   - **サーバの説明(initialize の instructions)も同じ**: 本物のクライアントは接続時に必ず読ませる。`instructions` で見せ、
#     読む前の呼び出しは断る(見せない中継では、説明に足した注意の効き目を測れない)
#
# 使い方:
#   Scripts/mcp-relay.py serve <fleetest-mcp の実体> [--schemas F] [--instructions F] [--dir D]   # 常駐(1プロセス = 1回の計測。回ごとに起こし直す)
#     --schemas F = 見せる定義を F(tools/list の名前 → 定義)に差し替える。説明文だけを A/B するとき(挙動は同じサーバ)
#     --instructions F = 見せるサーバの説明を F(素のテキスト)に差し替える。同上
#   Scripts/mcp-relay.py instructions [--dir D]                     # サーバの説明を読む(呼び出しの前に1回)
#   Scripts/mcp-relay.py schema [<tool>] [--dir D]                  # 定義を読む(tool 無し = 一覧)
#   Scripts/mcp-relay.py call <tool> '<json>' [--dir D]             # 呼ぶ。出力は "[tool 秒 isError=…]" + 応答の文
#   Scripts/mcp-relay.py stop [--dir D]
# D の既定は .fleetest/mcp-relay(git 管理外)。同時に2つの call を撃たない(要求は1本の FIFO)。
import json, os, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def parse(argv):
    d = os.path.join(ROOT, ".fleetest", "mcp-relay")
    rest = []
    i = 0
    while i < len(argv):
        if argv[i] == "--dir":
            d = argv[i + 1]; i += 2
        else:
            rest.append(argv[i]); i += 1
    return d, rest


STATE = ("ready", "schemas.json", "schemas-read", "instructions.txt", "instructions-read")


def serve(binp, d, schemas_file=None, instructions_file=None):
    os.makedirs(d, exist_ok=True)
    for name in os.listdir(d):
        if name.startswith("out-") or name == "counter" or name in STATE:
            os.remove(os.path.join(d, name))
    fifo = os.path.join(d, "in")
    if not os.path.exists(fifo):
        os.mkfifo(fifo)
    p = subprocess.Popen([binp], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=open(os.path.join(d, "server.err"), "w"), text=True, bufsize=1)

    def send(o):
        p.stdin.write(json.dumps(o, ensure_ascii=False) + "\n"); p.stdin.flush()

    def recv(i):
        while True:
            line = p.stdout.readline()
            if not line:
                raise SystemExit("server closed")
            o = json.loads(line)
            if o.get("id") == i:
                return o

    send({"jsonrpc": "2.0", "id": 0, "method": "initialize", "params": {
        "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "mcp-relay", "version": "0"}}})
    instructions = recv(0)["result"].get("instructions") or ""
    if instructions_file:
        instructions = open(instructions_file).read()
    with open(os.path.join(d, "instructions.txt"), "w") as f:
        f.write(instructions)
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    # 定義は今のサーバが返したもの(差し替えた版の説明文がそのまま届く)
    send({"jsonrpc": "2.0", "id": -1, "method": "tools/list"})
    defs = {t["name"]: t for t in recv(-1)["result"]["tools"]}
    if schemas_file:
        shown = json.load(open(schemas_file))
        if set(shown) != set(defs):   # 道具の集合がずれた定義を見せると、呼べない道具・見えない道具が出る
            raise SystemExit(f"--schemas tools differ from the server's: {sorted(set(shown) ^ set(defs))}")
        defs = shown
    with open(os.path.join(d, "schemas.json"), "w") as f:
        json.dump(defs, f, ensure_ascii=False)
    open(os.path.join(d, "ready"), "w").close()
    while True:
        with open(fifo) as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                req = json.loads(line)
                if req.get("tool") == "__stop__":
                    p.stdin.close(); p.wait(timeout=30); return
                n = req["id"]; t = time.time()
                send({"jsonrpc": "2.0", "id": n, "method": "tools/call",
                      "params": {"name": req["tool"], "arguments": req.get("args", {})}})
                o = recv(n)
                res = o.get("result", {})
                texts = [c.get("text", "") for c in res.get("content", []) if c.get("type") == "text"]
                if "error" in o:
                    texts.append("JSON-RPC error: " + json.dumps(o["error"], ensure_ascii=False))
                out = {"isError": res.get("isError"), "seconds": round(time.time() - t, 2), "text": "\n".join(texts)}
                tmp = os.path.join(d, f"out-{n}.tmp")
                with open(tmp, "w") as w:
                    json.dump(out, w, ensure_ascii=False)
                os.rename(tmp, os.path.join(d, f"out-{n}.json"))


def schemas(d):
    path = os.path.join(d, "schemas.json")
    if not os.path.exists(path):
        sys.exit(f"relay is not running in {d} (start it with: Scripts/mcp-relay.py serve <fleetest-mcp>)")
    return json.load(open(path))


def read_set(d):
    path = os.path.join(d, "schemas-read")
    return set(open(path).read().split()) if os.path.exists(path) else set()


def schema(d, tool):
    defs = schemas(d)
    if tool is None:
        print("tools: " + ", ".join(sorted(defs)))
        return 0
    if tool not in defs:
        print(f"unknown tool {tool}. tools: " + ", ".join(sorted(defs)))
        return 1
    with open(os.path.join(d, "schemas-read"), "a") as f:
        f.write(tool + "\n")
    print(json.dumps(defs[tool], ensure_ascii=False, indent=1))
    return 0


def show_instructions(d):
    schemas(d)   # 起きていなければここで止まる
    print(open(os.path.join(d, "instructions.txt")).read())
    open(os.path.join(d, "instructions-read"), "w").close()
    return 0


def call(d, tool, raw):
    defs = schemas(d)
    if not os.path.exists(os.path.join(d, "instructions-read")):
        print(f"[relay] not sent: read the server's instructions first — {sys.argv[0]} instructions")
        return 2
    if tool not in read_set(d):
        # 本物のクライアントでは定義を読み込まずに呼べない。読まずに組んだ引数を送らない(サーバには何も届いていない)
        print(f"[relay] not sent: read the definition of {tool} first — {sys.argv[0]} schema {tool}"
              + ("" if tool in defs else f" (unknown tool; tools: {', '.join(sorted(defs))})"))
        return 2
    args = json.loads(raw) if raw else {}
    counter = os.path.join(d, "counter")
    n = int(open(counter).read()) + 1 if os.path.exists(counter) else 1
    open(counter, "w").write(str(n))
    with open(os.path.join(d, "in"), "w") as f:
        f.write(json.dumps({"id": n, "tool": tool, "args": args}, ensure_ascii=False) + "\n")
    out = os.path.join(d, f"out-{n}.json")
    deadline = time.time() + 600
    while not os.path.exists(out):
        if time.time() > deadline:
            sys.exit("timed out waiting for the reply")
        time.sleep(0.1)
    o = json.load(open(out))
    print(f"[{tool} {o['seconds']}s isError={o['isError']}]")
    print(o["text"])
    return 0


def main():
    d, rest = parse(sys.argv[1:])
    if not rest:
        sys.exit(__doc__ or "usage: mcp-relay.py serve|schema|call|stop")
    cmd = rest[0]
    if cmd == "serve" and len(rest) >= 2:
        opts, extra = {}, rest[2:]
        while extra:
            if len(extra) < 2 or extra[0] not in ("--schemas", "--instructions"):
                sys.exit(f"unknown serve option: {extra[0]}")
            opts[extra[0]] = extra[1]; extra = extra[2:]
        serve(rest[1], d, opts.get("--schemas"), opts.get("--instructions")); return 0
    if cmd == "instructions":
        return show_instructions(d)
    if cmd == "schema":
        return schema(d, rest[1] if len(rest) > 1 else None)
    if cmd == "call" and len(rest) in (2, 3):
        return call(d, rest[1], rest[2] if len(rest) == 3 else "")
    if cmd == "stop":
        # 次の serve を待つ側が古い ready を「起きた」と読まないように先に消す
        for name in STATE:
            if os.path.exists(os.path.join(d, name)):
                os.remove(os.path.join(d, name))
        with open(os.path.join(d, "in"), "w") as f:
            f.write(json.dumps({"tool": "__stop__"}) + "\n")
        return 0
    sys.exit("usage: mcp-relay.py serve <bin> [--schemas F] [--instructions F] | instructions | schema [<tool>]"
             " | call <tool> '<json>' | stop  [--dir D]")


if __name__ == "__main__":
    sys.exit(main())
