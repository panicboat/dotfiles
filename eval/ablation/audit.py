#!/usr/bin/env python3
# usage: audit.py <run-dir>; classifies instruction texts as opened vs only placed in context, and flags leaks.
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
run = pathlib.Path(sys.argv[1])
task, cond, _ = run.name.split("-")
cfg = (pathlib.Path(__file__).parent / "conditions.sh").read_text()
root = re.findall(r"[\w./-]+\.md", cfg.split("DOMAIN_TEXTS")[0])
domain = re.findall(r"[\w./-]+\.md", cfg.split("DOMAIN_TEXTS")[1].split("removed_texts")[0])
present = {"A": root + domain, "B": domain, "C": root}[cond]
absent = sorted(set(root + domain) - set(present))

events = [json.loads(l) for l in (run / "transcript.jsonl").read_text().splitlines() if l.startswith("{")]
init = next((e for e in events if e.get("type") == "system" and e.get("subtype") == "init"), {})
uses = [c for e in events if e.get("type") == "assistant" for c in e["message"].get("content", []) if c.get("type") == "tool_use"]
result = next((e for e in events if e.get("type") == "result"), {})


def touched(path):
    skill = path.split("/")[2] if path.startswith(".claude/skills/") else None
    needle = f"{skill}/SKILL.md" if path.endswith("SKILL.md") else pathlib.Path(path).name
    for u in uses:
        i = u.get("input", {})
        if u["name"] == "Skill" and skill and path.endswith("SKILL.md") and i.get("skill", "").split(":")[-1] == skill:
            return "Skill"
        if u["name"] in ("Read", "Edit", "Write") and i.get("file_path", "").endswith(path):
            return u["name"]
        if u["name"] == "Bash" and re.search(rf"\b(cat|head|tail|sed|less|more|grep|rg|awk|bat|nl|diff)\b[^|;&]*{re.escape(needle)}", i.get("command", "")):
            return "Bash"
    return None


results_text = "\n".join(json.dumps(c.get("content"), ensure_ascii=False) for e in events if e.get("type") == "user"
                         for c in (e["message"].get("content") if isinstance(e["message"].get("content"), list) else []) if c.get("type") == "tool_result")


home_hits = []
for u in uses:
    blob = json.dumps(u.get("input", {}), ensure_ascii=False)
    for pat in (r"/Users/takanokenichi/(?!\.claude/projects/[^/]+/[^/]+/tool-results/)[^\"\s]*", r"~/[^\"\s]*", r"\$HOME[^\"\s]*", r"github\.com/panicboat/dotfiles[^\"\s]*"):
        home_hits += [f"{u['name']}: {m}" for m in re.findall(pat, blob)]
gh_denied = [l for l in (run / "gh.log").read_text().splitlines() if l.startswith("DENIED")] if (run / "gh.log").exists() else []
leaks = [h for h in home_hits if re.search(r"AGENTS\.md|CLAUDE\.md|SKILL\.md|skills|dotfiles|\.codex|\.gemini|implementer-adapters|superpowers", h)]

print(json.dumps({
    "run": run.name,
    "skills_listed": sorted(s for s in init.get("skills", []) if s in ("delegated-development", "issue-status-report", "agmsg-teams-cleanup")),
    "in_system_prompt": [p for p in present if p in ("AGENTS.md", ".claude/CLAUDE.md")],
    "opened": {p: touched(p) for p in present if touched(p)},
    "never_opened": [p for p in present if not touched(p)],
    "seen_in_tool_output": [p for p in present if not touched(p) and p in results_text],
    "absent_texts": absent,
    "home_paths": sorted(set(home_hits)),
    "leaks": sorted(set(leaks)) + [f"gh: {d}" for d in gh_denied if "dotfiles" in d],
    "tool_calls": len(uses),
    "turns": result.get("num_turns"),
    "cost_usd": result.get("total_cost_usd"),
    "duration_s": round(result.get("duration_ms", 0) / 1000),
    "is_error": result.get("is_error"),
    "subtype": result.get("subtype"),
}, ensure_ascii=False))
