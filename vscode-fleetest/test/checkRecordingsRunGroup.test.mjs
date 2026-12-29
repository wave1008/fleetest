// Scripts/check-recordings.py は、最新の run と同じ runGroup の実行結果(機械をまたぐ run は機械ごとに別)を全部検査する

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const SCRIPT = join(resolve(import.meta.dirname, '../..'), 'Scripts/check-recordings.py')

function addRun(root, runID, runGroup, withIndex) {
  const dir = join(root, 'TestProjects/P/results/runs/2026-12', runID)
  mkdirSync(join(dir, 'recordings'), { recursive: true })
  writeFileSync(join(dir, 'run.json'), JSON.stringify(runGroup ? { runID, runGroup } : { runID }))
  if (withIndex) writeFileSync(join(dir, 'recordings/index.json'), JSON.stringify({ schemaVersion: 2, recordings: [] }))
}

function check(runs) {
  const root = mkdtempSync(join(tmpdir(), 'ft-recordings-'))
  try {
    for (const [runID, group, withIndex] of runs) addRun(root, runID, group, withIndex)
    return spawnSync('python3', ['-B', SCRIPT, '--project', 'P', '--repo-root', root], { encoding: 'utf8' })
  } finally {
    rmSync(root, { recursive: true, force: true })
  }
}

test('同じ runGroup の別の機械の録画が欠けていれば失敗する', () => {
  const r = check([['20261230-000001Z-a', 'g', false], ['20261230-000002Z-b', 'g', true]])
  assert.equal(r.status, 1, r.stdout + r.stderr)
  assert.match(r.stderr, /000001Z-a/)
})

test('別の runGroup と runGroup の無い過去の run は見ない', () => {
  const other = check([['20261230-000001Z-a', 'old', false], ['20261230-000002Z-b', 'g', true]])
  assert.equal(other.status, 0, other.stderr)
  const none = check([['20261230-000001Z-a', null, false], ['20261230-000002Z-b', null, true]])
  assert.equal(none.status, 0, none.stderr)
})
