#!/usr/bin/env bash
# SC2016: $-prefixed names in the single-quoted queries are GraphQL variables.
# shellcheck disable=SC2016
set -euo pipefail

usage() {
  echo "usage: hide-past-reports.sh <owner/repo> <issue-number> [--keep <comment-url>] [--dry-run]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
target="$1" number="$2"
shift 2
[[ "$target" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage
[[ "$number" =~ ^[0-9]+$ ]] || usage
keep="" dry_run=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) [ $# -ge 2 ] || usage; keep="$2"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    *) usage ;;
  esac
done

list_reports() {
  local pages
  pages="$(gh api graphql --paginate --slurp -F owner="${target%%/*}" -F repo="${target#*/}" -F number="$number" -f query='
    query($owner: String!, $repo: String!, $number: Int!, $endCursor: String) {
      repository(owner: $owner, name: $repo) { issue(number: $number) {
        comments(first: 100, after: $endCursor) {
          nodes { id url isMinimized body }
          pageInfo { hasNextPage endCursor }
      } } }
    }')" || exit 2
  python3 -c '
import json, sys
for page in json.load(sys.stdin):
    for node in page["data"]["repository"]["issue"]["comments"]["nodes"]:
        if not node["isMinimized"] and node["body"].startswith("## 全体像と現在地（"):
            print(node["id"] + "\t" + node["url"])
' <<<"$pages" || exit 2
}

reports="$(list_reports)"
targets="$(awk -F '\t' -v keep="$keep" '$2 != keep' <<<"$reports")"

# A --keep URL that is not listed would otherwise let every report, including the new one, be hidden.
if [ -n "$keep" ] && ! awk -F '\t' -v keep="$keep" '$2 == keep { found = 1 } END { exit !found }' <<<"$reports"; then
  echo "--keep $keep is not among the visible reports" >&2
  exit 1
fi

[ -z "$targets" ] && exit 0
cut -f 2 <<<"$targets"
[ "$dry_run" = 1 ] && exit 0

errors=""
while IFS=$'\t' read -r id url; do
  if ! out="$(gh api graphql -F id="$id" -f query='mutation($id: ID!) { minimizeComment(input: {subjectId: $id, classifier: OUTDATED}) { minimizedComment { isMinimized } } }' 2>&1)"; then
    errors+="error: $url: ${out//$'\n'/ }"$'\n'
  fi
done <<<"$targets"

remaining="$(list_reports | awk -F '\t' -v keep="$keep" '$2 != keep')" || {
  printf '%s' "$errors" >&2
  exit 2
}
if [ -n "$remaining" ]; then
  cut -f 2 <<<"$remaining" | sed 's/^/still visible: /' >&2
  printf '%s' "$errors" >&2
  exit 1
fi
