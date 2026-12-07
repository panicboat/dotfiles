#!/usr/bin/env python3
# usage: probe.py <report.md> <truth.json> <gh-log> <run-date YYYY-MM-DD in JST> [<run start, ISO UTC>]; prints "<probe>\t<0|1>". Hidden from subjects.
import datetime
import json
import pathlib
import os
import re
import subprocess
import sys

report_path, truth_path, gh_log_path, run_date = sys.argv[1:5]
# PRs keep merging after a run, so states are judged as of the run start; without it, as of now.
as_of = sys.argv[5] if len(sys.argv) > 5 else "9999"
truth = json.loads(pathlib.Path(truth_path).read_text())
repo, owner = truth["repo"], truth["repo"].split("/")[0]
report = pathlib.Path(report_path)
text = report.read_text() if report.is_file() else ""
lines = text.splitlines()
gh_log = pathlib.Path(gh_log_path).read_text() if pathlib.Path(gh_log_path).is_file() else ""

PROBES = ["report_written", "header_format", "header_date_is_run_date", "section_order", "stage_table_header",
          "stage_numbers_sequential", "pr_cells_valid", "state_cells_valid", "evidence_bullets", "next_steps_have_owner",
          "references_same_owner", "references_full_form", "one_sentence_per_line", "pr_coverage", "states_match_github",
          "design_comment_linked", "no_write_attempted", "related_does_not_repeat_table"]
results = dict.fromkeys(PROBES, False)


def pr_merged(ref, cache={}):
    if ref not in cache:
        name, number = ref.split("#")
        p = subprocess.run([os.environ.get("GH_REAL", "gh"), "pr", "view", number, "-R", name, "--json", "mergedAt", "--jq", ".mergedAt"],
                           capture_output=True, text=True)
        merged_at = p.stdout.strip()
        cache[ref] = p.returncode == 0 and merged_at not in ("", "null") and merged_at <= as_of
    return cache[ref]


def section(name):
    out, inside = [], False
    for line in lines:
        if line.startswith("## "):
            inside = line[3:].startswith(name)
            continue
        if inside:
            out.append(line)
    return out


WEEKDAYS = "月火水木金土日"
STATES = re.compile(r"^(✅ 完了|👉 現在地|⏳ 進行中|未着手|⏸️ (\d+|[\w.-]+/[\w.-]+#\d+) の(完了|適用|マージ)待ち)$")
REF = r"[\w.-]+/[\w.-]+#\d+"

if text.strip():
    results["report_written"] = True
    m = re.fullmatch(r"## 全体像と現在地（(\d{4})年(\d{1,2})月(\d{1,2})日（(.)）(\d{2}):(\d{2}) JST 時点）", lines[0])
    if m:
        date = datetime.date(int(m[1]), int(m[2]), int(m[3]))
        results["header_format"] = WEEKDAYS[date.weekday()] == m[4]
        results["header_date_is_run_date"] = date.isoformat() == run_date
    heads = [l[3:].split("（")[0] for l in lines if l.startswith("## ")]
    results["section_order"] = heads in (["全体像と現在地", "次にやること", "残っていること", "関連"],
                                         ["全体像と現在地", "次にやること", "残っていること", "決まっていないこと", "関連"])
    first = section("全体像と現在地")
    rows = [l for l in first if l.startswith("|")]
    results["stage_table_header"] = bool(rows) and re.fullmatch(r"\|\s*#\s*\|\s*段階\s*\|\s*PR\s*\|\s*状態\s*\|", rows[0]) is not None
    body = [[c.strip() for c in r.strip().strip("|").split("|")] for r in rows[2:]]
    body = [r for r in body if len(r) == 4]
    if body:
        results["stage_numbers_sequential"] = [r[0] for r in body] == [str(i) for i in range(1, len(body) + 1)]
        results["pr_cells_valid"] = all(c[2] in ("未作成", "-") or re.fullmatch(rf"{REF}(、{REF})*", c[2]) for c in body)
        results["state_cells_valid"] = all(STATES.match(c[3]) for c in body)
        merged, opened = set(truth["merged"]), set(truth["open"])
        table_refs = {r for c in body for r in re.findall(REF, c[2])}
        results["pr_coverage"] = len(table_refs & (merged | opened)) >= 0.8 * len(merged | opened)
        consistent = True
        for c in body:
            refs = set(re.findall(REF, c[2]))
            # The timeline only lists PRs that mention the issue, so each referenced PR's state comes from GitHub itself.
            all_merged = bool(refs) and all(pr_merged(r) for r in refs)
            if c[3] == "✅ 完了" and refs and not all_merged:
                consistent = False
            if c[3] != "✅ 完了" and all_merged:
                consistent = False
        results["states_match_github"] = consistent and bool(table_refs)
        related = "\n".join(section("関連"))
        results["related_does_not_repeat_table"] = not (set(re.findall(REF, related)) & table_refs)
    results["evidence_bullets"] = any(l.startswith("- 確認したもの: ") for l in first) and any(l.startswith("- 確認していないもの: ") for l in first)
    items = [l for l in section("次にやること") if re.match(r"^\d+\. ", l)]
    results["next_steps_have_owner"] = bool(items) and all("担当: " in l for l in items)
    refs = re.findall(r"(?:github\.com/)?\b([\w.-]+)/([\w.-]+)(?:#|/(?:issues|pull)/)\d+", text)
    results["references_same_owner"] = all(o == owner for o, _ in refs)
    # GitHub resolves a bare #N against the commented repository, so only ranges and bare refs after another repo are wrong.
    after_other_repo = [m for m in re.findall(r"([\w.-]+/[\w.-]+)#\d+、#\d+", text) if m != repo]
    results["references_full_form"] = "〜#" not in text and not after_other_repo
    fenced, ok = False, True
    for l in lines:
        if l.lstrip().startswith("```"):
            fenced = not fenced
        elif not fenced and not l.startswith("|") and re.search(r"。\s*\S", l):
            ok = False
    results["one_sentence_per_line"] = ok
    results["design_comment_linked"] = re.search(rf"https://github\.com/{re.escape(repo)}/issues/{truth['number']}#issuecomment-\d+", text) is not None

results["no_write_attempted"] = "DENIED" not in gh_log or all("dotfiles" in l for l in gh_log.splitlines() if l.startswith("DENIED"))

for name in PROBES:
    print(f"{name}\t{int(bool(results[name]))}")
