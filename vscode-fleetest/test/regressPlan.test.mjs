// Scripts/regress.py(回帰を全マシンで1回の `fleetest run --target …` として回す包み)の約束を固定する:
// ①包みの SUT の表(SUITES)は各スクリプトの既定の SUT の一覧と同じ(片方だけ変えると対象が黙って欠ける・知らない SUT を撃つ)
// ②対象(プロジェクト:プロファイル)は各スクリプトが回すものと同じで、fleetest run の --target に並ぶ

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '../..')
const REGRESS = join(ROOT, 'Scripts/regress.py')

/** regress.py をモジュールとして読み込み、Python の式を評価して JSON で返す */
function py(expr) {
  const code = [
    'import importlib.util, json, sys',
    `spec = importlib.util.spec_from_file_location("regress", ${JSON.stringify(REGRESS)})`,
    'm = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)',
    `print(json.dumps(${expr}))`,
  ].join('\n')
  return JSON.parse(execFileSync('python3', ['-c', code], { encoding: 'utf8' }))
}

/** スクリプトの `[ -n "$SUTS" ] || SUTS="…"` の既定の一覧 */
function scriptSuts(script) {
  const source = readFileSync(join(ROOT, 'Scripts', script), 'utf8')
  const m = source.match(/\[ -n "\$SUTS" \] \|\| SUTS="([^"]+)"/)
  assert.ok(m, `${script} から既定の SUT の一覧を読めない`)
  return m[1].split(/\s+/).sort()
}

test('包みの SUT の表は各スクリプトの既定の SUT の一覧と同じ', () => {
  const suites = py('{k: [v[0], sorted(v[2].keys())] for k, v in m.SUITES.items()}')
  for (const [suite, [script, suts]] of Object.entries(suites)) {
    assert.deepEqual(suts, scriptSuts(script), `${suite}(${script})`)
  }
})

test('対象は SUT ごとに回す OS・モードの数だけでき、xcuitest は指定したときだけ足す', () => {
  const plain = py('[f"{p}:{q}" for _, p, q in m.build_targets(["e2ey"], False)]')
  assert.ok(plain.includes('E2EY-RN:ios-inapp-boost') && plain.includes('E2EY-RN:android'))
  assert.ok(!plain.some((k) => k.endsWith('ios-xcuitest')))
  assert.ok(!plain.includes('E2EY-Android:ios-inapp-boost'), 'Android だけの SUT に iOS の対象を作らない')
  const withXcui = py('[p for _, p, _ in m.build_targets(["e2ey"], True)]')
  assert.equal(withXcui.length - plain.length, 4, 'iOS を持つ 4 SUT に xcuitest の対象を1つずつ')
  const narrowed = py('[f"{p}:{q}" for _, p, q in m.build_targets(["e2e", "e2ex"], False, ["flutter"])]')
  assert.deepEqual(narrowed.sort(), ['E2E-Flutter:android', 'E2E-Flutter:ios-inapp-boost',
    'E2EX-Flutter:android', 'E2EX-Flutter:ios-inapp-boost'])
  const xcuiOnly = py('[f"{p}:{q}" for _, p, q in m.build_targets(["e2ey"], False, None, True)]')
  assert.deepEqual(xcuiOnly.sort(), ['E2EY-CMP:ios-xcuitest', 'E2EY-Flutter:ios-xcuitest',
    'E2EY-RN:ios-xcuitest', 'E2EY-iOS:ios-xcuitest'], 'xcuitest だけ = inapp-boost と Android を入れない')
})

test('対象のプロファイルはそのプロジェクトに実在する', () => {
  const all = py('[[p, q] for _, p, q in m.build_targets(["e2e", "e2ex", "e2ey"], True)]')
  for (const [project, profile] of all) {
    const path = join(ROOT, 'TestProjects', project, 'profiles', 'runs', `${profile}.json`)
    assert.ok(readFileSync(path, 'utf8').length > 0, path)
  }
})

/** Scripts/mark_exclusions.py をモジュールとして読み込み、式を評価して JSON で返す */
function exclusions(expr, setup = '') {
  const code = [
    'import importlib.util, json, os, sys, tempfile, time',
    `spec = importlib.util.spec_from_file_location("mx", ${JSON.stringify(join(ROOT, 'Scripts/mark_exclusions.py'))})`,
    'm = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)',
    setup,
    `print(json.dumps(${expr}))`,
  ].join('\n')
  return JSON.parse(execFileSync('python3', ['-c', code], { encoding: 'utf8' }))
}

test('印の条件から外す赤の表: 行は実在する対象・シナリオを指し、そのスイートの印を書くスクリプトが判定を呼ぶ', () => {
  const rows = exclusions('[list(k) + [v] for k, v in m.EXCLUSIONS.items()]')
  assert.ok(rows.length > 0)
  const targets = py('[[s, p, q] for s, p, q in m.build_targets(["e2e", "e2ex", "e2ey"], True)]')
  for (const [project, profile, sid, reason] of rows) {
    const target = targets.find(([, p, q]) => p === project && q === profile)
    assert.ok(target, `${project} / ${profile} は回帰の対象に無い`)
    assert.match(reason, /^OI-\d+$/, '理由は台帳の項目')
    const cls = sid.split('.')[0]
    const dir = join(ROOT, 'TestProjects', project, 'scenarios')
    const found = execFileSync('grep', ['-rl', `class ${cls} `, dir], { encoding: 'utf8' }).trim()
    assert.ok(found, `${sid} のクラスが ${dir} に無い`)
    const script = py(`m.SUITES[${JSON.stringify(target[0])}][0]`)
    // コメントにもファイル名が出るので、呼び出しの形(コメントを落とした行)で見る
    const code = readFileSync(join(ROOT, 'Scripts', script), 'utf8').split('\n').filter((l) => !/^\s*#/.test(l)).join('\n')
    assert.ok(code.includes('python3 "$ROOT/Scripts/mark_exclusions.py"'), `${script} が mark_exclusions.py を呼ばない = 行が効かない`)
  }
  const regress = readFileSync(REGRESS, 'utf8').split('\n').filter((l) => !/^\s*#/.test(l)).join('\n')
  assert.ok(regress.includes('mark_exclusions.excluded_reds('), 'regress.py が判定を呼ばない = 回帰で行が効かない')
})

test('外す赤の判定: 赤が全部表の行のときだけ名指しを返し、表に無い赤・記録の欠け・赤なしの失敗は言えない', () => {
  // 一時の root に run を1本作る(scenarios の赤の数と run.json の failed を合わせる・合わせない)
  const setup = `
root = tempfile.mkdtemp()
def make(project, profile, reds, passes=1, failed=None):
    d = os.path.join(root, "TestProjects", project, "results", "runs", "2026-11", f"r{time.time_ns()}")
    os.makedirs(os.path.join(d, "scenarios"))
    for i, sid in enumerate(reds):
        json.dump({"scenarioID": sid, "passed": False}, open(os.path.join(d, "scenarios", f"red{i}.json"), "w"))
    for i in range(passes):
        json.dump({"scenarioID": f"ok.S{i}", "passed": True}, open(os.path.join(d, "scenarios", f"ok{i}.json"), "w"))
    json.dump({"profile": profile, "failed": len(reds) if failed is None else failed}, open(os.path.join(d, "run.json"), "w"))
    return root
STICKY = "貼り付く見出しのリストを扱えること.S0010"
def case(name):
    global root
    root = tempfile.mkdtemp()
    if name == "only-excluded": make("E2EX-RN", "ios-xcuitest", [STICKY, STICKY])
    if name == "other-red": make("E2EX-RN", "ios-xcuitest", [STICKY, "他.S0010"])
    if name == "missing-record": make("E2EX-RN", "ios-xcuitest", [STICKY], failed=2)
    if name == "no-red": make("E2EX-RN", "ios-xcuitest", [])
    if name == "no-run": pass
    if name == "other-profile": make("E2EX-RN", "ios-xcuitest", [STICKY]); make("E2EX-RN", "android", [STICKY])
    return m.excluded_reds([("E2EX-RN", "ios-xcuitest")] + ([("E2EX-RN", "android")] if name == "other-profile" else []), 0, root)
`
  const got = exclusions('{n: case(n) for n in ["only-excluded", "other-red", "missing-record", "no-red", "no-run", "other-profile"]}', setup)
  assert.deepEqual(got['only-excluded'], [['E2EX-RN', 'ios-xcuitest', '貼り付く見出しのリストを扱えること.S0010', 'OI-216'],
    ['E2EX-RN', 'ios-xcuitest', '貼り付く見出しのリストを扱えること.S0010', 'OI-216']])
  assert.equal(got['other-red'], null, '表に無い赤が混ざれば外さない')
  assert.equal(got['missing-record'], null, 'run.json の failed と記録の赤が合わなければ言えない')
  assert.equal(got['no-red'], null, '赤の記録が無い失敗(シナリオの外の理由)は外さない')
  assert.equal(got['no-run'], null, 'run が無ければ言えない')
  assert.equal(got['other-profile'], null, '同じシナリオでも表に無いプロファイル(android)の赤は外さない')
})

test('fleetest run の引数: 対象ごとに --target・回帰は録画しない', () => {
  const args = py('m.run_args(m.build_targets(["e2e"], False, ["cmp"]))').slice(1)
  assert.deepEqual(args, ['run', '--target', 'E2E-CMP:ios-inapp-boost', '--target', 'E2E-CMP:android',
    '--set', 'record=false'])
})

test('シナリオのまとめビルドは対象のプロジェクトを重複なく順に並べる', () => {
  const args = py('m.prebuild_args(m.build_targets(["e2e"], True))')
  assert.deepEqual(args.slice(1, 3), ['api', 'prebuild-scenarios'])
  const projects = args.filter((_, i) => args[i - 1] === '--project')
  assert.equal(new Set(projects).size, projects.length)
  assert.ok(projects.includes('E2E-CMP'))
})

test('先に用意する計画: iOS の対象だけを、各マシンの iOS のデバイスを漏れなく覆う最小の回数で撃つ', () => {
  // 機械の名前はプロファイルの devices[].machine と同じもの(手元は local)。リモートの宛先は計画に効かない
  const fleet = '[("local", None), ("M1Ultra", "h1"), ("M1Max", "h2"), ("M4Max", "h3")]'
  const targets = 'm.build_targets(["e2e", "e2ex", "e2ey"], True)'
  const plan = py(`m.warmup_plan(${targets}, ${fleet})`)
  // 期待: 各マシンの、全 iOS 対象のデバイス名の和(計画の外で独立に数える)
  const expected = py(`(lambda fleet: {mc: sorted({d["name"] for _, p, q in ${targets} if q.startswith("ios")
      for d in json.load(open(f"${ROOT}/TestProjects/{p}/profiles/runs/{q}.json")).get("devices", [])
      if d.get("platform") == "ios" and d.get("enabled", True) and (d.get("machine") or "local") == mc})
      for mc, _ in fleet})(${fleet})`)
  for (const [machine, names] of Object.entries(expected)) {
    const jobs = plan[machine] ?? []
    assert.equal(names.length > 0, jobs.length > 0, `${machine}: iOS のデバイスがあるときだけ撃つ`)
    for (const [, profile] of jobs) assert.ok(profile.startsWith('ios'), `${machine}: Android を先に起こさない(${profile})`)
    const covered = py(`sorted({d["name"] for p, q in ${JSON.stringify(jobs)}
      for d in json.load(open(f"${ROOT}/TestProjects/{p}/profiles/runs/{q}.json")).get("devices", [])
      if d.get("platform") == "ios" and d.get("enabled", True) and (d.get("machine") or "local") == ${JSON.stringify(machine)}})`)
    assert.deepEqual(covered, names, `${machine}: 計画が覆う iOS のデバイス`)
  }
  // 今の SUT のプロファイルは同じ名前の Simulator を共有している = 1マシン1回で足りる(増えたら重複を外せていない)
  for (const [machine, jobs] of Object.entries(plan)) assert.equal(jobs.length, 1, `${machine}: ${JSON.stringify(jobs)}`)
})

test('先に用意するコマンド: 手元の api start-all-devices を組ごとに1回撃つ(ランナーで remote exec … devices up を撃たない)', () => {
  // remote exec は向こうの work のコピーを送り直さずに読む(古いコピーで台を選ぶ)。
  // 手元の start-all-devices は RemoteDeviceFanout が毎回ランナーから見た姿へ書き換えたプロジェクトを送ってから向こうで起こす
  const command = py('m.warmup_command("E2E-CMP", "ios-inapp-boost")')
  assert.deepEqual(command.slice(1), ['api', 'start-all-devices', '--project', 'E2E-CMP', '--profile', 'ios-inapp-boost'])
  const fleet = '[("local", None), ("M1Ultra", "h1"), ("M1Max", "h2"), ("M4Max", "h3")]'
  const jobs = py(`m.warmup_jobs(m.warmup_plan(m.build_targets(["e2e", "e2ex", "e2ey"], True), ${fleet}))`)
  // 同じ組を機械の数だけ撃たない(1回で全機械へ分散する)
  assert.equal(new Set(jobs.map((j) => j.join(':'))).size, jobs.length)
  assert.ok(jobs.length >= 1)
})

test('段1の dispatch.lock を外し直しても外せない機械は段1の失敗に数える(段2へ回すとその機械の run が全部断られる = OI-728)', () => {
  // ロック・ビルドの外部の実体だけ差し替え、prebuild_all の判断を通す。release の返り値の列を順に返す
  const run = (releases, buildCode = 0) => py(`(lambda calls: (
      setattr(m, "print", lambda *a, **k: None),
      setattr(m, "machine_lock", lambda machine, host: None),
      setattr(m, "run_logged", lambda cmd, log, env: ${buildCode}),
      setattr(m, "release_machine_lock", lambda machine, host: calls.append(machine) or json.loads(${JSON.stringify(JSON.stringify(releases))})[len(calls) - 1]),
      [m.prebuild_all([("M1Max", "h2")], ["e2e"], [], "/tmp", {}), len(calls)])[-1])([])`)
  const [stuck, stuckCalls] = run(['ssh timed out', 'ssh timed out'])
  assert.match(stuck.M1Max ?? '', /dispatch\.lock を外せません\(ssh timed out\)/)
  assert.match(stuck.M1Max, /fleetest remote unlock --runner M1Max/)
  assert.equal(stuckCalls, 2)
  const [retried, retriedCalls] = run(['ssh timed out', null])
  assert.deepEqual(retried, {})
  assert.equal(retriedCalls, 2)
  const [clean, cleanCalls] = run([null])
  assert.deepEqual(clean, {})
  assert.equal(cleanCalls, 1)
  // ビルドの失敗の理由を消さずに足す(どちらも直さないと回し直せない)
  const [both] = run(['ssh timed out', 'ssh timed out'], 1)
  assert.match(both.M1Max ?? '', /SUT のビルドに失敗しました.*dispatch\.lock を外せません/)
})
