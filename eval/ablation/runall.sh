#!/usr/bin/env bash
# shellcheck disable=SC2016 # the single-quoted script expands inside sh, from xargs-appended arguments.
# usage: runall.sh <runs-dir> [parallelism]; runs every task x condition x rep, rep-major so waves mix conditions.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
for rep in 1 2 3; do for task in adapter report; do for cond in A B C; do echo "$task $cond $rep"; done; done; done |
  xargs -P "${2:-6}" -L 1 sh -c '"$0/run.sh" "$2" "$3" "$4" "$1" >"$1/$2-$3-$4.log" 2>&1; echo "done $2-$3-$4 exit=$(cat "$1/$2-$3-$4/exit" 2>/dev/null)"' "$here" "$1"
