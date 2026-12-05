#!/usr/bin/env bash
# usage: judge.sh <blind-bundle-dir>; scores one anonymized bundle with codex (a different model family from the subjects).
set -uo pipefail
b="$(cd "$1" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
task="$(cat "$b/task")"
cp "$here/tasks/$task/rubric.md" "$b/rubric.md"
"$here/../../.claude/skills/delegated-development/bound.pl" 900 codex exec --skip-git-repo-check -s read-only -C "$b" \
  -o "$b/judge.last" "Read rubric.md and follow it exactly. Judge only the files in this directory." </dev/null >"$b/judge.log" 2>&1
sed -n 's/.*SCORE: *\([0-5]\).*/\1/p' "$b/judge.last" | tail -n 1 >"$b/judge.score"
