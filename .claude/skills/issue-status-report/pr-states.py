#!/usr/bin/env python3
import re
import subprocess
import sys

REF = re.compile(r"([\w.-]+/[\w.-]+)#(\d+)")


def merged(repo, number):
    p = subprocess.run(["gh", "pr", "view", number, "-R", repo, "--json", "mergedAt", "--jq", ".mergedAt"],
                       capture_output=True, text=True)
    if p.returncode != 0:
        print(f"gh pr view {number} -R {repo}: {p.stderr.strip()}", file=sys.stderr)
        sys.exit(2)
    return p.stdout.strip() not in ("", "null")


def main(argv):
    if len(argv) != 2:
        print("usage: pr-states.py <draft-file>", file=sys.stderr)
        return 2
    violations = []
    for lineno, line in enumerate(open(argv[1], encoding="utf-8").read().splitlines(), 1):
        cells = [c.strip() for c in line.strip().strip("|").split("|")] if line.startswith("|") else []
        if len(cells) == 4 and cells[3] == "✅ 完了":
            for repo, number in REF.findall(cells[2]):
                if not merged(repo, number):
                    violations.append(f"line {lineno}: {repo}#{number} is not merged, so the stage is not ✅ 完了")
    print("\n".join(violations), end="\n" if violations else "")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
