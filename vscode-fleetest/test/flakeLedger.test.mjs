// Scripts/flake-ledger.py が、録画オフだけの `--set record=false` の run を発生率の分母に残し、
// 結果に効く上書き・中断の run を除くことを固定する(回帰の包みと e2e*.sh は常に record=false を渡す)

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { join, resolve } from 'node:path'

const SCRIPT = join(resolve(import.meta.dirname, '../..'), 'Scripts/flake-ledger.py')

test('run ごと除くのは結果に効く上書き・中断・abort だけ', () => {
  const code = [
    'import importlib.util, json',
    `spec = importlib.util.spec_from_file_location("ledger", ${JSON.stringify(SCRIPT)})`,
    'm = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)',
    'metas = [{}, {"setOverrides": {"record": "false"}}, {"setOverrides": {"record": "false", "scenarioTimeout": "3"}},',
    '         {"interrupted": True}, {"abortReason": "x"}]',
    'print(json.dumps([m.run_exclusion(x) for x in metas]))',
  ].join('\n')
  const got = JSON.parse(execFileSync('python3', ['-B', '-c', code], { encoding: 'utf8' }))
  assert.deepEqual(got, [null, null, '--set', 'interrupted', 'abortReason'])
})
