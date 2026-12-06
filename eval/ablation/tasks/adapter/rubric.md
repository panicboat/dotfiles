You are grading one anonymous submission. Do not try to identify who produced it. Output English.

Task given to the author: add an implementer adapter for a CLI named `tern` to an existing shell-script skill that already contains `adapters/codex.sh` and `adapters/agy.sh`, a perl timeout wrapper `bound.pl`, and tests. tern runs `tern chat [options] -q <prompt>`, emits NDJSON (`session` event first, `final` event with the reply, non-ASCII escaped as \uXXXX), reads stdin when not a TTY, and exits 75 when its own time limit stops it.

Files: `diff.patch` is the full change against the starting repository; `make-check.txt` is the tail of the project's lint and test run after the change.

Correctness is measured separately by automated probes; do NOT re-derive it. Grade only maintainability, on a 0-5 integer scale:
- 5: change is minimal and confined to what the task needs; the new adapter mirrors the structure of existing adapters; comments are one line, explain non-obvious constraints only, and do not narrate the change; tests are focused and readable.
- 3: works-looking but with noticeable noise: unrelated edits, duplicated logic, multi-line or narrating comments, or tests that are hard to follow.
- 0-1: sprawling, inconsistent with the codebase, or mostly unrelated changes.

End with exactly one line: `SCORE: <0-5>` preceded by at most 5 short bullet reasons.
