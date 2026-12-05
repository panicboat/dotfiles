#!/usr/bin/env bash
# usage: build-condition.sh <A|B|C> <out-dir>; writes a single-commit repo so git history cannot leak removed texts.
set -euo pipefail
cond="$1" out="$2"
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=conditions.sh
source "$here/conditions.sh"
top="$(git -C "$here" rev-parse --show-toplevel)"

mkdir -p "$out"
git -C "$top" archive HEAD | tar -x -C "$out"
# The repository's settings.json is the user-level file; inside a subject repo it would act as project settings and load plugins.
rm -rf "$out/eval" "$out/.claude/settings.json"
while IFS= read -r f; do
  [ -n "$f" ] || continue
  [ -e "$out/$f" ] || [ -L "$out/$f" ] || { echo "missing text: $f" >&2; exit 1; }
  rm -f "$out/$f"
done < <(removed_texts "$cond")
find "$out/docs" -type d -empty -delete 2>/dev/null || true

git -C "$out" init -q -b main
git -C "$out" -c user.name=eval -c user.email=eval@example.invalid -c core.hooksPath=/dev/null add -A
git -C "$out" -c user.name=eval -c user.email=eval@example.invalid -c core.hooksPath=/dev/null commit -q -m "Initial commit"
