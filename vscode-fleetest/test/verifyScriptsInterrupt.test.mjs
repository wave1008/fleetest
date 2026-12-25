// Scripts/heal-verify.sh と fm-verify.sh の後片付けを、使い捨てのフォルダと偽の fleetest で実際に動かして固定する:
// 退避の前に終わっても指紋の控えを消さない・中断は残りの段を回さず後片付けだけして終わる

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync, spawn } from 'node:child_process'
import { copyFileSync, mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, chmodSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '../..')
const HEAL_FILES = ['94_指紋照合.swift', '95_指紋照合の前提切替.swift']
const FM_FILES = ['92_screenLooksLike.swift']

/** fake は偽 fleetest の本文。呼ばれるたびに calls へ1行足してから実行する */
function sandbox(script, files, fake = 'exit 0') {
  const dir = mkdtempSync(join(tmpdir(), 'verify-scripts-'))
  const project = join(dir, 'TestProjects/E2E-CMP')
  mkdirSync(join(dir, 'Scripts'), { recursive: true })
  mkdirSync(join(dir, '.build/debug'), { recursive: true })
  mkdirSync(join(project, 'scenarios/_disabled'), { recursive: true })
  mkdirSync(join(project, '.fleetest'), { recursive: true })
  copyFileSync(join(ROOT, 'Scripts', script), join(dir, 'Scripts', script))
  for (const f of files) writeFileSync(join(project, 'scenarios/_disabled', f), 'original\n')
  const calls = join(dir, 'calls')
  const fleetest = join(dir, '.build/debug/fleetest')
  writeFileSync(fleetest, `#!/bin/sh\necho "$@" >> '${calls}'\nn=$(wc -l < '${calls}' | tr -d ' ')\n${fake}\n`)
  chmodSync(fleetest, 0o755)
  const ledger = join(project, '.fleetest/locator-fingerprints.json')
  writeFileSync(ledger, 'ledger')
  return {
    dir, project, ledger,
    script: join(dir, 'Scripts', script),
    calls: () => (existsSync(calls) ? readFileSync(calls, 'utf8').trim().split('\n') : []),
    disabled: (f) => existsSync(join(project, 'scenarios/_disabled', f)),
    staged: (f) => existsSync(join(project, 'scenarios', f)),
    remove: () => rmSync(dir, { recursive: true, force: true }),
  }
}

/** 中断は自分のプロセスグループ全体へ送る(端末の Ctrl-C と同じ)ので、テストの側とグループを分ける */
function run(box, args = []) {
  return new Promise((done) => {
    const child = spawn('bash', [box.script, ...args], { detached: true, stdio: 'ignore' })
    child.on('close', (code, signal) => done({ code, signal }))
  })
}

test('heal-verify: 退避の前に終わっても指紋の控えは残り、出したシナリオは戻る', () => {
  const box = sandbox('heal-verify.sh', HEAL_FILES.slice(0, 1))  // 2本目が無い = 退避の前に exit 1
  const result = spawnSync('bash', [box.script, '--device', 'd'], { encoding: 'utf8' })
  assert.equal(result.status, 1)
  assert.equal(readFileSync(box.ledger, 'utf8'), 'ledger')
  assert.ok(box.disabled(HEAL_FILES[0]))
  box.remove()
})

test('heal-verify: 2本目の起動は1本目が出したシナリオと控えに触らない', () => {
  const box = sandbox('heal-verify.sh', [])
  const staged = join(box.project, 'scenarios', HEAL_FILES[0])
  writeFileSync(staged, 'first run')
  const result = spawnSync('bash', [box.script, '--device', 'd'], { encoding: 'utf8' })
  assert.equal(result.status, 1)
  assert.ok(box.staged(HEAL_FILES[0]))
  assert.equal(readFileSync(box.ledger, 'utf8'), 'ledger')
  box.remove()
})

test('heal-verify: 強制終了された回の退避が残っていれば、上書きせずに止まる', () => {
  const box = sandbox('heal-verify.sh', HEAL_FILES)
  writeFileSync(`${box.ledger}.healverify.bak`, 'original ledger')
  const result = spawnSync('bash', [box.script, '--device', 'd'], { encoding: 'utf8' })
  assert.equal(result.status, 1)
  assert.match(result.stderr, /healverify\.bak/)
  assert.equal(readFileSync(`${box.ledger}.healverify.bak`, 'utf8'), 'original ledger')
  assert.equal(readFileSync(box.ledger, 'utf8'), 'ledger')
  assert.equal(box.calls().length, 0)
  box.remove()
})

for (const [signal, code] of [['INT', 130], ['TERM', 143]]) {
  test(`heal-verify: ${signal} で残りの段を回さず、後片付けだけして ${code} で終わる`, async () => {
    const box = sandbox('heal-verify.sh', HEAL_FILES, `[ "$n" = 1 ] && kill -s ${signal} 0\nexit 0`)
    const result = await run(box, ['--device', 'd'])
    assert.equal(result.code, code)
    assert.equal(box.calls().length, 2, '中断された段と、schema を戻す run だけ')
    assert.match(box.calls()[1], /S0010/)
    assert.equal(readFileSync(box.ledger, 'utf8'), 'ledger')
    for (const f of HEAL_FILES) assert.ok(box.disabled(f) && !box.staged(f), f)
    box.remove()
  })

  test(`fm-verify: ${signal} は判定へ進まず、シナリオを戻して ${code} で終わる`, async () => {
    const box = sandbox('fm-verify.sh', FM_FILES, `kill -s ${signal} 0\nexit 0`)
    const result = await run(box)
    assert.equal(result.code, code)
    assert.equal(box.calls().length, 1)
    assert.ok(box.disabled(FM_FILES[0]) && !box.staged(FM_FILES[0]))
    box.remove()
  })
}

test('fm-verify: 2本目の起動は1本目が出したシナリオを戻さない', () => {
  const box = sandbox('fm-verify.sh', [])
  writeFileSync(join(box.project, 'scenarios', FM_FILES[0]), 'first run')
  const result = spawnSync('bash', [box.script], { encoding: 'utf8' })
  assert.equal(result.status, 1)
  assert.ok(box.staged(FM_FILES[0]))
  box.remove()
})

test('heal-verify: 後片付けの途中の中断でも、控えとシナリオを戻し切る', async () => {
  // 2回目の呼び出し = 後片付けの中で schema を戻す run。bash は同じ信号の処理に入り直さないので、別の信号を送る
  const box = sandbox('heal-verify.sh', HEAL_FILES,
    `[ "$n" = 1 ] && kill -s INT 0\n[ "$n" = 2 ] && kill -s TERM 0\nexit 0`)
  const result = await run(box, ['--device', 'd'])
  assert.equal(result.code, 130, '後片付けに入り直していない')
  assert.equal(box.calls().length, 2, 'schema を戻す run は1回だけ')
  assert.equal(readFileSync(box.ledger, 'utf8'), 'ledger')
  assert.ok(!existsSync(`${box.ledger}.healverify.bak`))
  for (const f of HEAL_FILES) assert.ok(box.disabled(f) && !box.staged(f), f)
  box.remove()
})
