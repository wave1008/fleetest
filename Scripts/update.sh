#!/usr/bin/env bash
# fleetest の更新。/fleetest-update スキルの「機械作業」を1コマンドに固めたもの。
#
#   bash <TOOL_ROOT>/Scripts/update.sh(pull 後に自分自身を再 exec するので、古いクローンの版から始めてよい)
#   bash <TOOL_ROOT>/Scripts/update.sh [--work-dir <dir>] [--tool-root <dir>] [--skip-extension] [--skip-skills]
#     [--skip-mcp] [--skip-entry-point](導入で外した工程は更新でも同じ指定が要る = 記録して引き継がない)
#
# やること: install.sh(最新リリースへ移動 → swift build → 拡張 → .mcp.json → 検証ゲート)を再実行し、
#           更新固有の作業を足す: fleetest project sync(スキルのコピーの更新は install.sh のステップ7.8)・
#           版が変わったら新しいリリースの注釈(What's new)の表示。
#           **先に update-check.sh で判定し、up-to-date なら何もせず終える**(全工程は更新が
#           無くても約30秒かかる。壊れた導入を入れ直すときは --force)。
# やらないこと: プロファイルの作り直し(既存を尊重)・受け手パッケージの作成(それは install.sh)。
#
# 契約: 手順は .claude/skills/fleetest-update/SKILL.md と 1:1。片方だけ変えない。
#       重複を避けるため、共通部分は install.sh を呼ぶ(pull の確認・ログ・検証ゲートも同じものが効く)。
# 終了コード: 0=完了 / 1=必須ステップの失敗 / 2=任意ステップのみ失敗
# 本体全体を { } で括る(末尾の } と対)。curl | bash では残りのスクリプトが stdin にあり、子プロセス
# (doctor の中の adb 等)が stdin を読むと残りが吸われ、exit 0 のまま黙って途中で終わる
# (実際に集計と Next steps が出なかった)。括ると bash が最後まで読んでから実行する
# (pipedScriptsBraceWrapped.test.mjs)
{
set -uo pipefail

WORK_DIR="$PWD"
TOOL_ROOT_ARG=""
PASS_THROUGH=()
ALLOW_PULL=1
KEEP_LOCAL=0
FORCE=0
DO_DOCTOR=0

usage() {
  cat <<'EOF'
Usage: update.sh [options]

  --work-dir <dir>   Consumer directory that holds TestProjects/ (default: current directory)
  --tool-root <dir>  Location of the fleetest clone (default: <work-dir>/../fleetest)
  --no-pull          Do not update the clone (while developing the tool; not a way to pin a version)
  --force            Run everything even without an update (to redo a broken install)
  --skip-extension   Do not reinstall the VSCode extension
  --skip-skills      Do not refresh the skills copied into <work-dir>/.claude/skills
  --skip-mcp         Do not generate/merge .mcp.json
  --skip-entry-point Do not write the fleetest block into <work-dir>/AGENTS.md and CLAUDE.md
  --doctor           Print the environment report (fleetest doctor) at the end (off by default)
  --keep-local       Do not auto-discard local changes in the clone
  --verbose          Also print the raw swift build / npm logs to the screen
  -h, --help         This help

What it does: re-runs install.sh (move to the latest release, or git pull on a branch → swift build → extension → .mcp.json → skill copies → verification gates)
         + fleetest project sync
         **Exits without doing anything when there is no update** (decided by update-check.sh; use --force to run everything)
EOF
}

# 再 exec(install.sh の pull で自分が新しくなったとき)で渡し直すため、パース前に控える
ORIGINAL_ARGS=("$@")

while [ $# -gt 0 ]; do
  case "$1" in
    --work-dir) WORK_DIR="${2:?--work-dir requires a value}"; shift 2 ;;
    --tool-root) TOOL_ROOT_ARG="${2:?--tool-root requires a value}"; PASS_THROUGH+=(--tool-root "$2"); shift 2 ;;
    --no-pull) ALLOW_PULL=0; PASS_THROUGH+=(--no-pull); shift ;;
    --force) FORCE=1; shift ;;
    --doctor) DO_DOCTOR=1; shift ;;
    --keep-local) KEEP_LOCAL=1; PASS_THROUGH+=(--keep-local); shift ;;
    --verbose) PASS_THROUGH+=(--verbose); shift ;;
    --skip-extension) PASS_THROUGH+=(--skip-extension); shift ;;
    --skip-skills) PASS_THROUGH+=(--skip-skills); shift ;;
    --skip-mcp) PASS_THROUGH+=(--skip-mcp); shift ;;
    --skip-entry-point) PASS_THROUGH+=(--skip-entry-point); shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

# -P: `--work-dir ../x` をリンクの作業フォルダから打つと、素の cd はリンクの隣の別の作業フォルダ(とその隣のクローン)を選ぶ
WORK_DIR="$(cd -P "$WORK_DIR" 2>/dev/null && pwd)" || { echo "error: --work-dir does not exist" >&2; exit 1; }

# TOOL_ROOT の解決は install.sh と同じ規則(Package.swift の .package(path:) → 既定の隣)。
# ここでは project sync に要るので先に決めておく
resolve_tool_root() {
  if [ -n "$TOOL_ROOT_ARG" ]; then (cd -P "$TOOL_ROOT_ARG" && pwd); return; fi
  if [ -d "$WORK_DIR/Sources/FTScenarioRunner" ]; then printf '%s' "$WORK_DIR"; return; fi
  local declared
  declared="$(sed -n 's/.*\.package(path: *"\([^"]*\)".*/\1/p' "$WORK_DIR/Package.swift" 2>/dev/null | head -1)"
  for candidate in "$declared" "../fleetest"; do
    [ -n "$candidate" ] || continue
    case "$candidate" in /*) : ;; *) candidate="$WORK_DIR/$candidate" ;; esac
    # -P: 作業フォルダがリンクのとき、素の cd はリンクの隣の別のクローンへ行く(install.sh の abspath と同じ)
    if [ -d "$candidate/Sources/FTScenarioRunner" ]; then (cd -P "$candidate" && pwd); return; fi
  done
}
TOOL_ROOT="$(resolve_tool_root)"
if [ -z "$TOOL_ROOT" ]; then
  echo "❌ No fleetest clone found (WORK_DIR=$WORK_DIR)." >&2
  echo "   If not installed yet: /fleetest-setup (or Scripts/install.sh). If it lives elsewhere, pass --tool-root." >&2
  echo "   **Do not go hunting through nearby directories** — ask the human instead." >&2
  exit 1
fi

# 物理パスへ正規化し、WORK_DIR がクローンの子孫なら断る(install.sh と同じ検査。片方だけ変えない)。
# 子孫のまま進むと下の `WORK_DIR != TOOL_ROOT` が「外部構成」と誤判定し、reset --hard + clean -fd が
# クローンの未追跡資産(TestProjects/ 等)を消す
TOOL_ROOT="$(cd "$TOOL_ROOT" && pwd -P)" || { echo "error: cannot resolve TOOL_ROOT: $TOOL_ROOT" >&2; exit 1; }
WORK_DIR="$(cd "$WORK_DIR" && pwd -P)" || { echo "error: cannot resolve WORK_DIR: $WORK_DIR" >&2; exit 1; }
# **下の reset --hard / clean -fd より前に、fleetest のクローンかを確かめる**(`--tool-root` は無検査で受ける =
# 別のリポジトリを渡されると、その未 push のコミットと未追跡ファイルが消える。install.sh にも同じ検査がある)
if [ ! -d "$TOOL_ROOT/Sources/FTScenarioRunner" ]; then
  echo "❌ $TOOL_ROOT is not a fleetest clone. Nothing was changed." >&2
  exit 1
fi
case "$WORK_DIR" in
  "$TOOL_ROOT"/*)
    echo "❌ WORK_DIR ($WORK_DIR) is inside the fleetest clone ($TOOL_ROOT)." >&2
    echo "   Run from the top of the clone (WORK_DIR = clone root), or point --work-dir outside the clone. → fleetest-setup SKILL.md step 0.5" >&2
    exit 1 ;;
esac

# 対の実装: Scripts/install.sh(共有する仕組みが無いので同一関数を複製。片方だけ変えない)
# $1 が $2 より新しいとき 0(semver の数値順。install.sh / update-check.sh と同一本文)
semver_newer() {
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | awk '{ last = $0 } END { print last }')" = "$1" ]
}

# いまの HEAD の X.Y.Z タグ(無ければ空)
current_release_tag() {
  # describe --match はグロブなので 1.0.0-rc1 も拾う。install.sh の head_release_tag と同じ厳密な X.Y.Z で選ぶ
  git -C "$TOOL_ROOT" tag --points-at HEAD 2>/dev/null | awk '/^[0-9]+\.[0-9]+\.[0-9]+$/' \
    | sort -t. -k1,1n -k2,2n -k3,3n | awk '{ last = $0 } END { if (last != "") print last }'
}

dyld_failure_line() {
  local line
  # 終了コードは「当たった行があるか」で自分で決める(パイプの最後の awk は常に 0 = pipefail の有無に依存させない)
  line="$(printf '%s' "$1" | grep -E 'dyld(\[[0-9]+\])?: (Symbol not found|Library not loaded)' | awk 'NR==1' || true)"
  [ -n "$line" ] && printf '%s' "$line"
}

dyld_failure_message() {
  printf 'fleetest could not start (dyld failed to load it: %s). macOS and Xcode are most likely out of step (for example, macOS was updated to a newer beta but Xcode was not). Update Xcode to the same generation as macOS, then delete .build in the fleetest clone (%s) and in your work folder, and run: bash %s/Scripts/update.sh --force' \
    "$1" "$TOOL_ROOT" "$TOOL_ROOT"
}

# ---- 0.5 更新が無いなら何もしない ---------------------------------------------
# 以降の工程は「更新が無くても」約30秒かかる(swift build の no-op 18s + doctor 8s + 拡張の
# 再パッケージ 4s。M2 Ultra 実測)。1秒で済む判定を先に置く。
# **up-to-date のときだけ止める** ―― pinned/unknown(版固定・オフライン)は判定できないだけなので
# 従来どおり進む。取りこぼしを疑うとき(前回が途中で失敗した等)は --force
# **再 exec された2周目はこの判定を通さない** —— 直前に pull しているので必ず up-to-date になり、
# ここで抜けると project sync(= update 固有の工程)が丸ごと飛ぶ
# **外部構成でブランチを追っているクローンも通さない** —— 上流のブランチが動いていなければ up-to-date に
# なり、install.sh のリリース追従への移行(外部構成は最新リリースへ移す)に永久に届かない
on_untracked_branch=0
if [ "$WORK_DIR" != "$TOOL_ROOT" ] && git -C "$TOOL_ROOT" symbolic-ref -q HEAD >/dev/null 2>&1 \
   && [ "$(git -C "$TOOL_ROOT" config --get fleetest.channel 2>/dev/null || true)" != "release" ]; then
  on_untracked_branch=1
fi
if [ "${FT_UPDATE_REEXEC:-0}" != "1" ] && [ "$on_untracked_branch" = "0" ] \
   && [ "$FORCE" = "0" ] && [ "$ALLOW_PULL" = "1" ] && [ -f "$TOOL_ROOT/Scripts/update-check.sh" ]; then
  check_out="$(bash "$TOOL_ROOT/Scripts/update-check.sh" --tool-root "$TOOL_ROOT" 2>/dev/null || true)"
  case "$check_out" in
    *"verdict=up-to-date"*)
      echo "✅ Up to date ($(git -C "$TOOL_ROOT" rev-parse --short HEAD 2>/dev/null)). Nothing to pull in."
      echo "   If the last run failed midway, or to redo the install, re-run with --force."
      exit 0 ;;
  esac
fi

# ---- 0.6: 分岐したクローンの復旧(委譲より前。**起動順の問題なのでここにしか置けない**) ----
# 下の委譲先は **クローン側の** install.sh で、クローンが古いほどその install.sh も古い。
# 「クローンが更新できない」の修正をクローンの中だけに置くと、**修正が要る受け手にだけ
# 届かない**(2026-09-07 実測: 405 遅れ / 109 進みの受け手で、新しい update.sh を取得して
# 走らせても古い install.sh が warn を出して旧コードをビルドし直した)。update.sh は毎回
# 新鮮に取得されるので、ここで先に上流へ寄せてから委譲する。
# 判定の正典は install.sh の pull 分岐(clone_is_disposable / behind・ahead の仕分け)で、
# ここはそこへ到達させるための最小の露払い。**片方だけ変えない**
# **`.git` を見てから撃つ**(install.sh の各分岐と同じ)—— `.git` の無い複製だと `git -C` は親へ遡り、複製を置いた
# 受け手自身のリポジトリを reset --hard + clean -fd する(updateNonGitClone.test.mjs)
if [ "$ALLOW_PULL" = "1" ] && [ "$WORK_DIR" != "$TOOL_ROOT" ] && [ "$KEEP_LOCAL" = "0" ] && [ -d "$TOOL_ROOT/.git" ] \
   && branch="$(git -C "$TOOL_ROOT" symbolic-ref --short -q HEAD)"; then
  if git -C "$TOOL_ROOT" fetch origin "$branch" >/dev/null 2>&1; then
    behind="$(git -C "$TOOL_ROOT" rev-list --count "HEAD..origin/$branch" 2>/dev/null || echo 0)"
    ahead="$(git -C "$TOOL_ROOT" rev-list --count "origin/$branch..HEAD" 2>/dev/null || echo 0)"
    # **遅れと進みの両方があるときだけ**。進みのみ(保守者が手元にコミットを持つ)は触らない
    if [ "$behind" != "0" ] && [ "$ahead" != "0" ]; then
      echo "⚠️ The clone has diverged from origin/$branch ($behind behind / $ahead ahead)."
      echo "   Realigning it to origin/$branch — a diverged clone never fast-forwards again,"
      echo "   so every later update would be skipped with only a warning. (--keep-local opts out.)"
      # **捨てる物を先に出す**(未コミット・未追跡は git から戻せない。install.sh へ委譲した後には残っていない)
      echo "   Discarding these (previous HEAD $(git -C "$TOOL_ROOT" rev-parse --short HEAD)):"
      git --no-pager -C "$TOOL_ROOT" log --oneline "origin/$branch..HEAD"
      git -C "$TOOL_ROOT" status --short
      git -C "$TOOL_ROOT" reset --hard "origin/$branch" >/dev/null 2>&1 \
        || { echo "❌ Update aborted: could not realign $TOOL_ROOT to origin/$branch" >&2; exit 1; }
      # 未追跡も落とす(install.sh の settle_local_changes と同じ理由・同じく -x は付けない)
      git -C "$TOOL_ROOT" clean -fd >/dev/null 2>&1 || true
      echo "✅ Realigned the clone to $(git -C "$TOOL_ROOT" rev-parse --short HEAD)"
    fi
  fi
fi

# ---- 1〜2・5: install.sh に委譲(pull・build・拡張・.mcp.json・検証ゲート・ログ) -------
# --skip-project: 既存の TestProjects/ を触らない(更新でプロジェクトを作り直さない)
echo "==> Re-running install.sh (latest release / pull → build → extension → .mcp.json → verification)"
# --no-doctor が既定: 結果表に Apple Intelligence の warn 行が出るので情報が重複し、8秒かかる
[ "$DO_DOCTOR" = "1" ] || PASS_THROUGH+=(--no-doctor)
HEAD_BEFORE_INSTALL="$(git -C "$TOOL_ROOT" rev-parse HEAD 2>/dev/null || echo none)"
# What's new の基準になる更新前の版。再 exec の2周目は HEAD が既に動いているので1周目の値を引き継ぐ
if [ "${FT_UPDATE_REEXEC:-0}" = "1" ]; then
  VERSION_BEFORE="${FT_UPDATE_VERSION_BEFORE:-}"
else
  VERSION_BEFORE="$(current_release_tag)"
fi
bash "$TOOL_ROOT/Scripts/install.sh" --work-dir "$WORK_DIR" --skip-project --no-next-steps \
  "${PASS_THROUGH[@]+"${PASS_THROUGH[@]}"}"
INSTALL_STATUS=$?
# 0 と 2(任意ステップのみ失敗)以外は中止(127 = install.sh が無い 等も進めない)
if [ "$INSTALL_STATUS" != "0" ] && [ "$INSTALL_STATUS" != "2" ]; then
  echo "❌ Update aborted (fix the [fail] above, then re-run)" >&2
  exit 1
fi

# ---- 2.5 pull で自分自身が新しくなったら、新版でやり直す --------------------------
# install.sh 側と同じ理由(**bash は実行中にファイルが差し替わっても古い内容を最後まで実行する**)。
# install.sh は自前で再 exec するようになったが、**この update.sh のロジック変更は依然1版遅れる**。
# 「委譲が中心だから影響は小さい」と一度は残したが、直後に利用者向けの修正(project sync を
# 外部構成でも走らせる)がこのファイルへ入り、**受け手は2回更新しないと直らない**状態になった
# (2026-08-06 の外部フィードバックで判明)。ここも塞ぐ。
# 2周目の install.sh は全ステップ skip で数秒。**up-to-date の早期終了は FT_UPDATE_REEXEC で回避済み**。
if [ "${FT_UPDATE_REEXEC:-0}" != "1" ] && [ -f "$0" ] \
   && [ "$HEAD_BEFORE_INSTALL" != "$(git -C "$TOOL_ROOT" rev-parse HEAD 2>/dev/null || echo none)" ] \
   && [ "$(cd -P "$(dirname "$0")" 2>/dev/null && pwd)/$(basename "$0")" = "$TOOL_ROOT/Scripts/update.sh" ]; then
  echo ""
  echo "==> The clone moved to a new revision — restarting with the updated update.sh"
  export FT_UPDATE_REEXEC=1 FT_UPDATE_VERSION_BEFORE="$VERSION_BEFORE"
  exec bash "$0" "${ORIGINAL_ARGS[@]+"${ORIGINAL_ARGS[@]}"}"
fi

# ---- 2.6 更新が効いたかを確かめる(release 追従だけ) ----------------------------------
# install.sh が warn だけで古い版のまま最後まで進む経路があると、拡張は「更新あり → 更新する →
# 変わらない」を無限に繰り返す(タグの付け直しで fetch が拒否されたとき実際に起きた)。
# 終わった時点で update-check.sh がまだ update-available なら**失敗として止める**(ls-remote 1回 ≒ 1秒)。
# --no-pull は意図して動かさないので見ない。branch / pinned は版の比較が無いので対象外
if [ "$ALLOW_PULL" = "1" ] && [ -f "$TOOL_ROOT/Scripts/update-check.sh" ]; then
  after_out="$(bash "$TOOL_ROOT/Scripts/update-check.sh" --tool-root "$TOOL_ROOT" 2>/dev/null || true)"
  case "$after_out" in
    *"channel=release"*"verdict=update-available"*)
      after_local="$(printf '%s\n' "$after_out" | sed -n 's/^local_version=//p')"
      after_latest="$(printf '%s\n' "$after_out" | sed -n 's/^latest_version=//p')"
      echo "❌ The update did not take effect: the clone is still at ${after_local:-$(git -C "$TOOL_ROOT" rev-parse --short HEAD 2>/dev/null)} but the latest release is ${after_latest:-unknown}." >&2
      echo "   See the ⚠️ / [warn] lines above and the log in $WORK_DIR/.fleetest/install-*.log." >&2
      echo "   If upstream release tags were re-pointed, run: git -C $TOOL_ROOT fetch --tags --force origin  — then re-run this update." >&2
      exit 1 ;;
  esac
fi

# ---- 3. 受け手側の反映(project sync) ------------------------------------------
# **構成で分けない** —— 外部パッケージ構成でローカルパス依存が pull だけで反映されるのは
# **依存の解決**だけで、**受け手の Package.swift に書かれたシナリオのパス**には効かない
# (置き場の構成を変えると外部構成の受け手だけビルドが落ちる)。
# syncManifest は external を明示的に扱う実装なので、両構成でそのまま安全に走る。
# **WORK_DIR に Package.swift が無い(MCP だけの導入 = install.sh --skip-project)なら撃たない** —— 同期する相手が無く、
# 撃つと毎回の更新で「project sync failed」の要らない警告になる
FT="$TOOL_ROOT/.build/debug/fleetest"
if [ -x "$FT" ] && [ ! -f "$WORK_DIR/Package.swift" ]; then
  echo ""
  echo "⏭️  project sync skipped: no Package.swift in $WORK_DIR (MCP-only install; nothing to resync)"
elif [ -x "$FT" ]; then
  echo ""
  echo "==> fleetest project sync (resyncing TestProjects/ ↔ Package.swift)"
  # install.sh の ensure-settings 呼び出しが既に通っている以上ここで dyld が新たに失敗することは
  # 無いはずだが、直接実行している箇所なので同じ判定(dyld_failure_line。上で複製)を掛けておく
  if sync_out="$( cd "$WORK_DIR" && "$FT" project sync 2>&1 )"; then
    printf '%s\n' "$sync_out"
  elif dyld_line="$(dyld_failure_line "$sync_out")"; then
    printf '%s\n' "$sync_out"
    echo "❌ $(dyld_failure_message "$dyld_line")" >&2
    exit 1
  else
    printf '%s\n' "$sync_out"
    echo "⚠️ project sync failed (check it by hand)"
    # 成功で終えると拡張が「更新できた」と出し、次回は up-to-date で同期が再実行されない
    INSTALL_STATUS=2
  fi
fi

# ---- What's new: 版が変わったとき、旧版より新しく新版以下のリリースの注釈をローカルのタグから読む ----
# install.sh が fetch 済み。再 exec しても1周目の値を引き継ぐので表示は1回だけ。読めなければ黙る
VERSION_AFTER="$(current_release_tag)"
if [ -n "$VERSION_AFTER" ] && [ "$VERSION_AFTER" != "$VERSION_BEFORE" ]; then
  whats_new=""
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    # 旧版が無い(ブランチ追従からの移行)ときは新版の注釈だけ
    if [ -n "$VERSION_BEFORE" ]; then
      semver_newer "$t" "$VERSION_BEFORE" || continue
    elif [ "$t" != "$VERSION_AFTER" ]; then
      continue
    fi
    if semver_newer "$t" "$VERSION_AFTER"; then continue; fi
    body="$(git -C "$TOOL_ROOT" tag -l --format='%(contents)' "$t" 2>/dev/null)"
    case "${body%%$'\n'*}" in "fleetest $t") body="${body#*$'\n'}" ;; esac
    body="${body#"${body%%[![:space:]]*}"}"
    whats_new="$whats_new## $t"$'\n'"$body"$'\n\n'
  done <<<"$(git -C "$TOOL_ROOT" tag -l 2>/dev/null | awk '/^[0-9]+\.[0-9]+\.[0-9]+$/' | sort -t. -k1,1n -k2,2n -k3,3n -r)"
  if [ -n "$whats_new" ]; then
    echo ""
    echo "──────── What's new (${VERSION_BEFORE:-branch} → $VERSION_AFTER) ────────"
    printf '%s' "$whats_new"
  fi
fi

echo ""
echo "──────── Next steps ────────"
# install.sh には --no-next-steps を渡しているので、ログの場所はここで案内する
# (更新の詳細ログを人が後から確認できるように)。名前が install-<日時>.log なので
# **辞書順の最後が最新**。`ls | head` は使わない(pipefail 下の SIGPIPE 誤判定)
update_logs=("$WORK_DIR"/.fleetest/install-*.log)
last_log="${update_logs[${#update_logs[@]} - 1]}"
[ -f "$last_log" ] && echo "・Detailed log: $last_log"
echo "・In VSCode, run Developer: Reload Window (required for the extension; reopen the monitor panel)"
exit "$INSTALL_STATUS"
}
