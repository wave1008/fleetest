// 絞り込みの結果が空の E2E スクリプトが「✅ 全て成功」で終わらないことを固定する(Scripts/e2e-scope.sh)。
// 引数の解釈から検査までの実物のブロックを切り出して実行する(ビルド・デバイス・監視には触らない)

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '../..')
const SCRIPTS = ['e2e', 'e2ex', 'e2ey', 'e2ez', 'e2e-devices']
const read = (name) => readFileSync(join(ROOT, `Scripts/${name}.sh`), 'utf8')

function scope(name, args) {
  const source = read(name)
  const call = '\nrequire_runnable_scope\n'
  const parse = Math.max(source.indexOf('for arg in "$@"; do'), source.indexOf('while [ $# -gt 0 ]; do'))
  const end = source.indexOf(call)
  assert.ok(parse >= 0 && end > parse, `${name}.sh から引数の解釈と検査を取り出せない`)
  // --serve はサーバーだけを起こして終わる別の用途。サーバーの定義と起動は切り出しから外す
  const serve = source.indexOf('# ── Web アプリのサーバー ──')
  const mode = source.indexOf('# モードの指定は iOS だけを回す')
  const block = serve >= 0 ? source.slice(parse, serve) + source.slice(mode, end + call.length)
    : source.slice(parse, end + call.length)
  const harness = `set -euo pipefail\nROOT=${JSON.stringify(ROOT)}\nRUN_IOS=1\nRUN_ANDROID=1\nIOS_MODE_ONLY=0\nSUTS=""\nSCENARIOS=()\n${block}\necho RUNS`
  return spawnSync('bash', ['-c', harness, 'bash', ...args], { encoding: 'utf8' })
}

for (const name of SCRIPTS) {
  // 実機用はモードの指定(--ios-xcuitest 等)とビルドだけの指定を持たない
  const known = (args) => name !== 'e2e-devices' || !args.some((a) => /^--(ios-(xcuitest|inapp-boost)|build-only)$/.test(a))
  test(`${name}.sh: 1本も回らない組み合わせは理由を出して exit 2`, () => {
    for (const args of [['--ios', '--android'], ['--android', '--ios-native'], ['--ios', '--android-native'],
      ['--ios-xcuitest', '--android-native'], ['--ios', '--android', '--cmp', '--build-only']].filter(known)) {
      const r = scope(name, args)
      assert.equal(r.status, 2, `${args.join(' ')}: ${r.stdout}${r.stderr}`)
      assert.match(r.stderr, /1本も回りません/)
      assert.doesNotMatch(r.stdout, /RUNS/)
    }
  })

  test(`${name}.sh: 1本でも回る組み合わせは通す`, () => {
    for (const args of [[], ['--ios'], ['--android'], ['--ios', '--ios-native'], ['--android', '--android-native'],
      ['--ios-xcuitest'], ['--ios', '--cmp', '--android-native'], ['--android', '--rn'], ['--ios-inapp-boost', '--flutter']].filter(known)) {
      const r = scope(name, args)
      assert.equal(r.status, 0, `${args.join(' ')}: ${r.stdout}${r.stderr}`)
      assert.match(r.stdout, /RUNS/)
    }
  })

  test(`${name}.sh: 検査はビルド・デバイス・監視に触る前にある`, () => {
    const source = read(name)
    const call = source.indexOf('\nrequire_runnable_scope\n')
    for (const later of ['\ncrash_dialog_suppress', 'streaming_check.py', 'job_begin E2E', 'needs_rebuild "']) {
      const at = source.indexOf(later)
      if (at >= 0) assert.ok(call < at, `${later.trim()} より後にある`)
    }
  })
}
