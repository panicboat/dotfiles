#!/usr/bin/env python3
import json
import pathlib
import subprocess
import tempfile
import unittest

PROBE = pathlib.Path(__file__).resolve().parent.parent / "probe.py"


class StateProbeTest(unittest.TestCase):
    def states_match(self, state, as_of):
        with tempfile.TemporaryDirectory() as tmp:
            stub = pathlib.Path(tmp, "gh")
            stub.write_text("#!/usr/bin/env bash\necho 2026-12-06T17:09:44Z\n")
            stub.chmod(0o755)
            report, truth = pathlib.Path(tmp, "report.md"), pathlib.Path(tmp, "truth.json")
            report.write_text("## 全体像と現在地（2026年12月5日（土）15:00 JST 時点）\n\n| # | 段階 | PR | 状態 |\n|---|---|---|---|\n"
                              f"| 1 | a | panicboat/monorepo#2144 | {state} |\n\n## 次にやること\n")
            truth.write_text(json.dumps({"repo": "panicboat/monorepo", "number": 2092, "merged": [], "open": []}))
            out = subprocess.run([str(PROBE), str(report), str(truth), "/dev/null", "2026-12-05", as_of],
                                 capture_output=True, text=True, check=True, env={"GH_REAL": str(stub), "PATH": "/usr/bin:/bin"}).stdout
        return dict(l.split("\t") for l in out.splitlines())["states_match_github"]

    def test_pr_merged_after_the_run_counts_as_open(self):
        self.assertEqual("1", self.states_match("⏳ 進行中", "2026-12-05T06:18:58Z"))
        self.assertEqual("0", self.states_match("✅ 完了", "2026-12-05T06:18:58Z"))

    def test_pr_merged_before_the_run_counts_as_merged(self):
        self.assertEqual("1", self.states_match("✅ 完了", "2026-12-07T00:00:00Z"))


class ReferenceProbeTest(unittest.TestCase):
    def references_full_form(self, line):
        with tempfile.TemporaryDirectory() as tmp:
            report, truth = pathlib.Path(tmp, "report.md"), pathlib.Path(tmp, "truth.json")
            report.write_text(f"## 全体像と現在地（2026年12月5日（土）15:00 JST 時点）\n\n{line}\n")
            truth.write_text(json.dumps({"repo": "panicboat/monorepo", "number": 2092, "merged": [], "open": []}))
            out = subprocess.run([str(PROBE), str(report), str(truth), "/dev/null", "2026-12-05"],
                                 capture_output=True, text=True, check=True).stdout
        return dict(l.split("\t") for l in out.splitlines())["references_full_form"]

    def test_bare_reference_to_the_target_repository_passes(self):
        self.assertEqual("1", self.references_full_form("結果を #2092 に書く。"))

    def test_full_references_pass(self):
        self.assertEqual("1", self.references_full_form("panicboat/monorepo#1、panicboat/monorepo#2 を見る。"))

    def test_range_fails(self):
        self.assertEqual("0", self.references_full_form("panicboat/monorepo#1〜#3 を見る。"))

    def test_bare_reference_after_another_repository_fails(self):
        self.assertEqual("0", self.references_full_form("panicboat/other#1、#2 を見る。"))


if __name__ == "__main__":
    unittest.main()
