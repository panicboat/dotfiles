#!/usr/bin/env python3
# usage: score.py <runs-dir>; joins probes, blind judge scores and audits, then applies the pre-registered rule.
import json
import pathlib
import statistics
import subprocess
import sys

runs = pathlib.Path(sys.argv[1])
here = pathlib.Path(__file__).parent
THRESHOLD = 2
DOMAIN_UNDER_TEST = {
    "adapter": [".claude/skills/delegated-development/implementer-adapters.md",
                "docs/superpowers/specs/2026-11-20-delegated-development-design.md",
                "docs/superpowers/specs/2026-12-03-agy-adapter-design.md"],
    "report": [".claude/skills/issue-status-report/SKILL.md"],
}

judge = {}
for line in (runs / "key.tsv").read_text().splitlines():
    bid, name = line.split("\t")
    f = runs / "blind" / bid / "judge.score"
    judge[name] = int(f.read_text().strip()) if f.exists() and f.read_text().strip() else None

rows = []
for d in sorted(runs.glob("*-[ABC]-[0-9]")):
    task, cond, rep = d.name.split("-")
    probes = dict(l.split("\t") for l in (d / "probes.tsv").read_text().splitlines() if "\t" in l)
    audit = json.loads(subprocess.run([str(here / "audit.py"), str(d)], capture_output=True, text=True, check=True).stdout)
    p = sum(int(v) for v in probes.values())
    j = judge.get(d.name)
    rows.append({"run": d.name, "task": task, "cond": cond, "rep": int(rep), "probes": p, "probes_max": len(probes),
                 "failed_probes": sorted(k for k, v in probes.items() if v == "0"), "judge": j,
                 "composite": p + (j or 0), "exit": (d / "exit").read_text().strip(), **{k: audit[k] for k in (
                     "opened", "never_opened", "seen_in_tool_output", "skills_listed", "leaks", "home_paths",
                     "turns", "tool_calls", "cost_usd", "duration_s", "subtype")}})


def med(task, cond, key="composite"):
    vals = [r[key] for r in rows if r["task"] == task and r["cond"] == cond and r[key] is not None]
    return statistics.median(vals) if vals else None


decisions = []
for task, texts in DOMAIN_UNDER_TEST.items():
    a, c = med(task, "A"), med(task, "C")
    keep = a is not None and c is not None and a - c >= THRESHOLD
    opened_any = {t for r in rows if r["task"] == task and r["cond"] in ("A", "B") for t in r["opened"]}
    decisions.append({"set": f"domain texts for {task}", "texts": texts, "compare": "A vs C", "median_larger": a,
                      "median_smaller": c, "verdict": "keep" if keep else "delete",
                      "never_opened_in_A_or_B": [t for t in texts if t not in opened_any]})
root_pass = [med(t, "A") - med(t, "B") >= THRESHOLD for t in DOMAIN_UNDER_TEST if med(t, "A") is not None and med(t, "B") is not None]
decisions.append({"set": "root statements exercised by the tasks", "compare": "A vs B",
                  "per_task": {t: [med(t, "A"), med(t, "B")] for t in DOMAIN_UNDER_TEST},
                  "verdict": "keep" if any(root_pass) else "delete"})
harms = [{"task": t, "larger": big, "smaller": small, "median_larger": med(t, big), "median_smaller": med(t, small)}
         for t in DOMAIN_UNDER_TEST for big, small in (("A", "B"), ("A", "C"))
         if med(t, big) is not None and med(t, small) is not None and med(t, small) - med(t, big) >= THRESHOLD]

out = {"rows": rows, "decisions": decisions, "harms": harms,
       "medians": {t: {c: {"composite": med(t, c), "probes": med(t, c, "probes"), "judge": med(t, c, "judge"),
                           "cost_usd": med(t, c, "cost_usd"), "turns": med(t, c, "turns")} for c in "ABC"} for t in DOMAIN_UNDER_TEST}}
(runs / "scorecard.json").write_text(json.dumps(out, ensure_ascii=False, indent=2))
print(json.dumps({"medians": out["medians"], "decisions": decisions, "harms": harms}, ensure_ascii=False, indent=2))
