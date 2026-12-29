// Scripts/test-scope-guard.py(テストの範囲を撃つ前に検査するフック)の、通す形と断る形を固定する。
// 前置きの語・括弧・インタプリタのフラグを付けても同じ判定になること、`cd` の後の相対パスと
// heredoc で書くスクリプトも中身を見ることを、check() を直接呼んで確かめる(何も実行しない)

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '../..')
const GUARD = join(ROOT, 'Scripts/test-scope-guard.py')

function check(command, cwd = ROOT) {
  const code = [
    'import importlib.util, json, sys',
    `spec = importlib.util.spec_from_file_location("guard", ${JSON.stringify(GUARD)})`,
    'm = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)',
    'd = json.loads(sys.stdin.read())',
    'print(json.dumps(m.check(d["command"], cwd=d["cwd"])))',
  ].join('\n')
  return JSON.parse(execFileSync('python3', ['-B', '-c', code], { input: JSON.stringify({ command, cwd }), encoding: 'utf8' }))
}

test('前置きの語・括弧・フラグを付けた全体の実行も断る', () => {
  for (const command of [
    '(cd vscode-fleetest && npm test)',
    '(swift test)',
    'out=$(swift test)',
    'env swift test',
    'nohup swift test',
    'xcrun --sdk macosx swift test',
    'time swift test',
    'bash -lc "swift test"',
    'python3 -u Scripts/regress.py',
    'bash -x Scripts/e2e.sh',
    "echo $'it\\'s'; swift test",
  ]) {
    assert.notDeepEqual(check(command), [], command)
  }
})

test('FT_FULL_TEST=1 は代入の語のときだけ通す', () => {
  for (const command of ['FT_FULL_TEST=1 swift test', 'export FT_FULL_TEST=1; swift test', 'env FT_FULL_TEST=1 swift test']) {
    assert.deepEqual(check(command), [], command)
  }
  assert.notDeepEqual(check("echo 'FT_FULL_TEST=1'; swift test"), [])
  assert.notDeepEqual(check('swift test # FT_FULL_TEST=1'), [])
})

test('全体を起こさないコマンドは通す', () => {
  for (const command of [
    '(cd vscode-fleetest && node --test out-test/a.test.mjs)',
    "git commit -m 'swift test (全体)を直す'",
    'python3 -u Scripts/regress.py --dry-run',
    'command -v swift',
    'python3 - Scripts/regress.py',
  ]) {
    assert.deepEqual(check(command), [], command)
  }
})

test('cd の後の相対パスと、heredoc で書くスクリプトの中身を見る', () => {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), 'ft-guard-')))
  try {
    writeFileSync(join(dir, 'run.sh'), 'fleetest run --project P --profile android\n')
    writeFileSync(join(dir, 'm.json'), JSON.stringify([{ label: 'a', filter: 'SweepHarnessTests' }]))
    assert.notDeepEqual(check(`cd ${dir} && bash run.sh`), [])
    assert.notDeepEqual(check(`cd ${dir} && ./run.sh`), [])
    // 括弧の中の cd は外へ効かない({ } は効く)
    assert.notDeepEqual(check('(cd /usr && ls); bash run.sh', dir), [])
    assert.notDeepEqual(check('out=$(cd /usr && ls); bash run.sh', dir), [])
    assert.notDeepEqual(check('(cd /usr; ls) > /tmp/x; bash run.sh', dir), [])
    assert.notDeepEqual(check('(cd /usr; ls) 2>&1 | cat; bash run.sh', dir), [])
    assert.notDeepEqual(check('D=$(cd /usr && pwd)/a; bash run.sh', dir), [])
    assert.notDeepEqual(check("(cd /usr\n# don't stop\nls)\nbash run.sh", dir), [])
    // 引用の中と case の括弧はサブシェルを開閉しない
    assert.notDeepEqual(check('(cd /usr; grep "(" f; ls); bash run.sh', dir), [])
    assert.notDeepEqual(check(`(cd ${dir}; grep ")" f; bash run.sh)`), [])
    assert.notDeepEqual(check(`(cd ${dir}; case x in a) ls;; b) pwd;; esac; bash run.sh)`), [])
    assert.deepEqual(check(`(cd ${dir} && ls); bash run.sh`), [])
    assert.notDeepEqual(check(`(cd ${dir} && bash run.sh)`), [])
    assert.notDeepEqual(check(`{ cd ${dir}; }; bash run.sh`), [])
    const heredoc = `cat <<'EOF' > ${dir}/later.sh\nfleetest run --project P --profile android\nEOF\nbash ${dir}/later.sh`
    assert.notDeepEqual(check(heredoc), [])
    assert.deepEqual(check(`cd ${dir} && ${ROOT}/Scripts/mutation-check.sh m.json`), [])
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})
