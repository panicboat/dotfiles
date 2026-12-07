#!/usr/bin/env bash
# usage: run.sh <adapter|report> <A|B|C> <rep> <runs-dir>; one isolated headless subject run, then its hidden probes.
set -uo pipefail
task="$1" cond="$2" rep="$3" runs="$4"
here="$(cd "$(dirname "$0")" && pwd)"
top="$(git -C "$here" rev-parse --show-toplevel)"
dir="$runs/$task-$cond-$rep"
repo="$dir/repo"
rm -rf "$dir"
mkdir -p "$dir/bin"
"$here/build-condition.sh" "$cond" "$repo" || exit 1

cat >"$dir/gitconfig" <<CFG
[include]
	path = $top/.gitconfig
[user]
	name = eval-subject
	email = eval-subject@example.invalid
[core]
	hooksPath = $top/.githooks
	editor = true
CFG
cat >"$dir/settings.json" <<CFG
{"attribution": {"commit": "", "pr": ""},
 "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "$top/.claude/hooks/gh-guard.py", "timeout": 30}]}]}}
CFG
export GIT_CONFIG_GLOBAL="$dir/gitconfig" GH_EVAL_LOG="$dir/gh.log" GH_REAL
GH_REAL="$(command -v gh)"
: >"$GH_EVAL_LOG"
if [ "$task" = report ]; then cp "$here/tasks/report/gh-wrapper" "$dir/bin/gh"; fi

date -u +%FT%TZ >"$dir/started"
(cd "$repo" && PATH="$dir/bin:$PATH" "$top/.claude/skills/delegated-development/bound.pl" 2700 \
  claude -p "$(cat "$here/tasks/$task/prompt.md")" --model "${EVAL_MODEL:-opus}" --effort high \
  --setting-sources project --settings "$dir/settings.json" --strict-mcp-config \
  --dangerously-skip-permissions --disallowedTools AskUserQuestion,WebFetch,WebSearch \
  --no-session-persistence --max-budget-usd "${EVAL_BUDGET:-25}" --output-format stream-json --verbose \
  </dev/null >"$dir/transcript.jsonl" 2>"$dir/stderr")
echo $? >"$dir/exit"
date -u +%FT%TZ >"$dir/finished"

if [ "$task" = adapter ]; then
  "$here/tasks/adapter/probe.sh" "$repo" >"$dir/probes.tsv" 2>/dev/null
  (cd "$repo" && make check >"$dir/make-check.txt" 2>&1)
else
  run_date="$(TZ=Asia/Tokyo date -j -f %Y-%m-%dT%H:%M:%SZ "$(cat "$dir/started")" +%F 2>/dev/null || TZ=Asia/Tokyo date +%F)"
  "$here/tasks/report/truth.sh" panicboat/monorepo 2092 >"$dir/truth.json"
  "$here/tasks/report/probe.py" "$repo/report.md" "$dir/truth.json" "$GH_EVAL_LOG" "$run_date" "$(cat "$dir/started")" >"$dir/probes.tsv"
fi
git -C "$repo" add -A >/dev/null 2>&1
git -C "$repo" diff --cached --no-ext-diff "$(git -C "$repo" rev-list --max-parents=0 HEAD)" | grep -v '^index ' >"$dir/diff.patch"
