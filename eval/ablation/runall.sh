#!/usr/bin/env bash
# usage: runall.sh <runs-dir> [parallelism]; runs every task x condition x rep, rep-major so waves mix conditions.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
for rep in 1 2 3; do for task in adapter report; do for cond in A B C; do echo "$task $cond $rep"; done; done; done |
  xargs -P "${2:-6}" -L 1 sh -c '"$0/run.sh" "$1" "$2" "$3" "$4" >"$4/$1-$2-$3.log" 2>&1; echo "done $1-$2-$3 exit=$(cat "$4/$1-$2-$3/exit" 2>/dev/null)"' "$here" _ "$1"
