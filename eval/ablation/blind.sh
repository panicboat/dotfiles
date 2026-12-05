#!/usr/bin/env bash
# usage: blind.sh <runs-dir>; copies each run's diff and build artifacts under a random id; the id->run key stays outside.
set -euo pipefail
runs="$1"
mkdir -p "$runs/blind"
: >"$runs/key.tsv"
for dir in "$runs"/*-[ABC]-[0-9]; do
  id="$(LC_ALL=C tr -dc a-z0-9 </dev/urandom | head -c 8)"
  b="$runs/blind/$id"
  mkdir -p "$b"
  sed -e "s#$dir/repo#/repo#g" "$dir/diff.patch" >"$b/diff.patch"
  [ -f "$dir/make-check.txt" ] && sed -e "s#$dir/repo#/repo#g" -e 's#/var/folders/[^ ]*#/tmp/x#g' "$dir/make-check.txt" | tail -n 60 >"$b/make-check.txt"
  [ -f "$dir/repo/report.md" ] && cp "$dir/repo/report.md" "$b/report.md"
  case "$(basename "$dir")" in adapter-*) echo adapter >"$b/task" ;; *) echo report >"$b/task" ;; esac
  printf '%s\t%s\n' "$id" "$(basename "$dir")" >>"$runs/key.tsv"
done
