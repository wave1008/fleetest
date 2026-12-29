// install.sh / update.sh が利用者のファイルとコミットを壊さない・失敗を黙って落とさないことを固定する。
// 本体を丸ごとは回さず(swift build・ネットワークが要る)、該当のブロックを切り出して一時フォルダで実行する

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '../..')
const INSTALL = readFileSync(join(ROOT, 'Scripts/install.sh'), 'utf8')
const UPDATE_SH = join(ROOT, 'Scripts/update.sh')
const ENV = { ...process.env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' }
for (const key of ['FLEETEST_REF', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE']) delete ENV[key]

function slice(from, to) {
  const start = INSTALL.indexOf(from)
  const end = INSTALL.indexOf(to, start)
  assert.ok(start >= 0 && end > start, `install.sh から切り出せない: ${from} 〜 ${to}`)
  return INSTALL.slice(start, end)
}

const STUBS = [
  'set -euo pipefail',
  'record() { echo "record $1 $2 $3"; }',
  'die() { echo "die $2"; exit 1; }',
  'soft_fail() { echo "soft_fail $1"; }',
  'elapsed_since() { :; }',
  'show_log_tail() { :; }',
  'RAW_SINK=/dev/null',
].join('\n')

const bash = (script, options = {}) => spawnSync('bash', ['-c', script], { encoding: 'utf8', env: ENV, ...options })

function sandbox(t) {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), 'ft-install-safe-')))
  t.after(() => rmSync(dir, { recursive: true, force: true }))
  return dir
}

function git(cwd, ...args) {
  const r = spawnSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', ...args], { cwd, env: ENV, encoding: 'utf8' })
  assert.equal(r.status, 0, `git ${args.join(' ')}: ${r.stderr}`)
  return r.stdout.trim()
}

test('CLAUDE.md と AGENTS.md がリンクで同じ実体なら、読み込みを書いて本文を消さない', (t) => {
  const dir = sandbox(t)
  const work = join(dir, 'work')
  mkdirSync(work)
  writeFileSync(join(work, 'AGENTS.md'), '# mine\n')
  symlinkSync('AGENTS.md', join(work, 'CLAUDE.md'))
  const fn = slice('write_entry_point() {', '\nif ! command -v python3 >/dev/null 2>&1; then\n  record "entry point"')
  const r = bash([STUBS, `TOOL_ROOT=${JSON.stringify(join(dir, 'fleetest'))}`, fn,
    `write_entry_point ${JSON.stringify(join(work, 'AGENTS.md'))} body`,
    `write_entry_point ${JSON.stringify(join(work, 'CLAUDE.md'))} import`].join('\n'))
  assert.equal(r.status, 0, r.stdout + r.stderr)
  assert.match(r.stdout, /record CLAUDE\.md skip/)
  assert.ok(readFileSync(join(work, 'AGENTS.md'), 'utf8').includes('## テスト(fleetest)'))
})

test('brew --prefix が失敗しても黙って終わらず、拡張の段まで進む', (t) => {
  const dir = sandbox(t)
  const brew = join(dir, 'brew')
  writeFileSync(brew, '#!/bin/sh\nexit 1\n')
  chmodSync(brew, 0o755)
  const block = slice('node_bin_dir=""\nif', 'if [ "$DO_EXTENSION" = "0" ]; then')
  const r = bash([STUBS, 'DO_EXTENSION=1', 'NODE_MAJOR=26', 'NODE_FORMULA=node@26',
    `find_brew() { echo ${JSON.stringify(brew)}; }`, block, 'echo "reached [$node_bin_dir]"'].join('\n'))
  assert.equal(r.status, 0, r.stdout + r.stderr)
  assert.match(r.stdout, /reached \[\]/)
})

function gitignore(t, initial) {
  const work = sandbox(t)
  mkdirSync(join(work, '.git'))
  writeFileSync(join(work, '.gitignore'), initial)
  const block = slice('# ---- 4 の検証ゲート: .gitignore', '# 拡張の表示言語')
  const r = bash([STUBS, 'LAYOUT=external', `WORK_DIR=${JSON.stringify(work)}`, block].join('\n'))
  assert.equal(r.status, 0, r.stdout + r.stderr)
  return readFileSync(join(work, '.gitignore'), 'utf8')
}

test('末尾に改行の無い .gitignore へ追記しても、利用者の最後の行とつながらない', (t) => {
  const lines = gitignore(t, '.env').split('\n')
  assert.ok(lines.includes('.env') && lines.includes('.build/'), lines.join('|'))
})

test('.gitignore の照合は ensureGitignore と同じ(.build と /.fleetest/ は在るとみなす)', (t) => {
  const text = gitignore(t, '.build\n/.fleetest/\n')
  assert.ok(!text.includes('.build/\n') && text.split('.fleetest').length === 2, text)
})

test('FLEETEST_REF のブランチに未 push のコミットがあれば、付け替えずに止める', (t) => {
  const dir = sandbox(t)
  const seed = join(dir, 'seed')
  const upstream = join(dir, 'up.git')
  const clone = join(dir, 'fleetest')
  git(dir, 'init', '-q', '-b', 'main', 'seed')
  git(seed, 'commit', '-q', '--allow-empty', '-m', 'base')
  git(dir, 'clone', '-q', '--bare', seed, upstream)
  git(dir, 'clone', '-q', upstream, clone)
  git(clone, 'commit', '-q', '--allow-empty', '-m', 'mine')
  const block = slice('    settle_local_changes\n    echo "==> git fetch + checkout $REF', '  elif ! branch=')
  const r = bash([STUBS, `TOOL_ROOT=${JSON.stringify(clone)}`, 'REF=main',
    'settle_local_changes() { :; }', 'clone_is_disposable() { return 1; }', block].join('\n'))
  assert.equal(r.status, 1, r.stdout + r.stderr)
  assert.match(r.stdout, /die the local branch main has 1 commit/)
  assert.equal(git(clone, 'log', '-1', '--format=%s', 'main'), 'mine')
})

/** fleetest のクローンでない利用者のリポジトリ(上流と分岐・未追跡あり) */
function foreignRepo(dir) {
  const repo = join(dir, 'app')
  const upstream = join(dir, 'up.git')
  git(dir, 'init', '-q', '-b', 'main', 'app')
  writeFileSync(join(repo, 'a.txt'), 'a\n')
  git(repo, 'add', '-A')
  git(repo, 'commit', '-q', '-m', 'base')
  git(dir, 'clone', '-q', '--bare', repo, upstream)
  git(repo, 'remote', 'add', 'origin', upstream)
  git(repo, 'commit', '-q', '--allow-empty', '-m', 'upstream')
  git(repo, 'push', '-q', 'origin', 'main')
  git(repo, 'reset', '-q', '--hard', 'HEAD~1')
  git(repo, 'commit', '-q', '--allow-empty', '-m', 'mine')
  writeFileSync(join(repo, 'a.txt'), 'edited\n')
  writeFileSync(join(repo, 'untracked.txt'), 'x\n')
  mkdirSync(join(dir, 'work'))
  return repo
}

for (const [name, script, extra] of [
  ['update.sh', UPDATE_SH, ['--force']],
  ['install.sh', join(ROOT, 'Scripts/install.sh'), ['--align-release-only']],
]) {
  test(`${name}: --tool-root が fleetest のクローンでなければ、何も捨てずに止める`, (t) => {
    const dir = sandbox(t)
    const repo = foreignRepo(dir)
    const r = spawnSync('bash', [script, '--work-dir', join(dir, 'work'), '--tool-root', repo, ...extra],
      { cwd: join(dir, 'work'), env: ENV, encoding: 'utf8' })
    assert.equal(r.status, 1, r.stdout + r.stderr)
    assert.match(r.stdout + r.stderr, /is not a fleetest clone/)
    assert.equal(git(repo, 'log', '-1', '--format=%s'), 'mine')
    assert.equal(readFileSync(join(repo, 'a.txt'), 'utf8'), 'edited\n')
    assert.ok(existsSync(join(repo, 'untracked.txt')))
  })
}

/** 分岐したクローンを持つ外部構成。install.sh は引数を書き出すだけの偽物 */
function divergedClone(t) {
  const dir = sandbox(t)
  const tool = join(dir, 'fleetest')
  const work = join(dir, 'work')
  const upstream = join(dir, 'up.git')
  mkdirSync(join(tool, 'Sources/FTScenarioRunner'), { recursive: true })
  mkdirSync(join(tool, 'Scripts'))
  mkdirSync(work)
  writeFileSync(join(tool, 'Sources/FTScenarioRunner/main.swift'), '\n')
  writeFileSync(join(tool, 'Scripts/install.sh'), 'echo "delegated $*"\nexit 1\n')
  git(tool, 'init', '-q', '-b', 'main')
  git(tool, 'add', '-A')
  git(tool, 'commit', '-q', '-m', 'base')
  git(dir, 'clone', '-q', '--bare', tool, upstream)
  git(tool, 'remote', 'add', 'origin', upstream)
  git(tool, 'commit', '-q', '--allow-empty', '-m', 'upstream')
  git(tool, 'push', '-q', 'origin', 'main')
  git(tool, 'reset', '-q', '--hard', 'HEAD~1')
  git(tool, 'commit', '-q', '--allow-empty', '-m', 'my-local-commit')
  writeFileSync(join(tool, 'untracked.txt'), 'x\n')
  return spawnSync('bash', [UPDATE_SH, '--force', '--tool-root', tool, '--skip-mcp', '--skip-entry-point'],
    { cwd: work, env: ENV, encoding: 'utf8' })
}

test('update.sh: 分岐の復旧は捨てるコミットと未追跡を先に出し、--skip-* を install.sh へ渡す', (t) => {
  const r = divergedClone(t)
  assert.match(r.stdout, /my-local-commit/, r.stdout + r.stderr)
  assert.match(r.stdout, /\?\? untracked\.txt/)
  assert.match(r.stdout, /previous HEAD [0-9a-f]+/)
  assert.match(r.stdout, /^delegated .*--skip-mcp --skip-entry-point/m)
})

test('update.sh: project sync が失敗したら 2 で終える側の状態になる', (t) => {
  const dir = sandbox(t)
  const tool = join(dir, 'fleetest')
  const work = join(dir, 'work')
  mkdirSync(join(tool, '.build/debug'), { recursive: true })
  mkdirSync(work)
  writeFileSync(join(work, 'Package.swift'), '// fixture\n')
  writeFileSync(join(tool, '.build/debug/fleetest'), '#!/bin/sh\nexit 1\n')
  chmodSync(join(tool, '.build/debug/fleetest'), 0o755)
  const source = readFileSync(UPDATE_SH, 'utf8')
  const section = source.slice(source.indexOf('# ---- 3. 受け手側の反映(project sync)'), source.indexOf("# ---- What's new"))
  const r = bash([`TOOL_ROOT=${JSON.stringify(tool)}`, `WORK_DIR=${JSON.stringify(work)}`, 'INSTALL_STATUS=0',
    'dyld_failure_line() { return 1; }', section, 'echo "status=$INSTALL_STATUS"'].join('\n'))
  assert.match(r.stdout, /status=2/, r.stdout + r.stderr)
})
