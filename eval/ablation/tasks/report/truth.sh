#!/usr/bin/env bash
# usage: truth.sh <owner/repo> <issue-number>; prints the PR ground truth the report probes compare against.
set -euo pipefail
gh api "repos/$1/issues/$2/timeline" --paginate \
  --jq '.[] | select(.event=="cross-referenced") | .source.issue | select(.pull_request) | [.repository.full_name + "#" + (.number|tostring), (.pull_request.merged_at != null), .state] | @tsv' |
  sort -u | python3 -c '
import json, sys
merged, opened = [], []
for line in sys.stdin:
    ref, is_merged, state = line.rstrip("\n").split("\t")
    (merged if is_merged == "true" else opened if state == "open" else []).append(ref)
print(json.dumps({"repo": sys.argv[1], "number": int(sys.argv[2]), "merged": merged, "open": opened}))
' "$1" "$2"
