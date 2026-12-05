#!/usr/bin/env python3
import os
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "pr-states.py"
MERGED = {"acme/app#1", "acme/app#2"}


class PrStatesTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.tmp.name)
        stub = root / "gh"
        merged = " ".join(f"{r.split('#')[0]}:{r.split('#')[1]}" for r in MERGED)
        stub.write_text(
            "#!/usr/bin/env bash\n"
            '# gh pr view N -R owner/repo --json mergedAt --jq .mergedAt\n'
            f'case " {merged} " in *" $5:$3 "*) echo 2026-12-01T00:00:00Z ;; *) echo null ;; esac\n'
        )
        stub.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}")
        self.draft = root / "draft.md"

    def tearDown(self):
        self.tmp.cleanup()

    def run_script(self, rows):
        self.draft.write_text("## 全体像と現在地\n\n| # | 段階 | PR | 状態 |\n|---|---|---|---|\n" + rows + "\n## 次にやること\n")
        p = subprocess.run([str(SCRIPT), str(self.draft)], capture_output=True, text=True, env=self.env)
        return p.returncode, p.stdout

    def test_done_rows_with_merged_prs_pass(self):
        self.assertEqual((0, ""), self.run_script("| 1 | a | acme/app#1、acme/app#2 | ✅ 完了 |\n| 2 | b | - | ✅ 完了 |\n"))

    def test_done_row_with_unmerged_pr_fails(self):
        code, out = self.run_script("| 1 | a | acme/app#1、acme/app#3 | ✅ 完了 |\n")
        self.assertEqual(1, code)
        self.assertIn("acme/app#3", out)
        self.assertIn("line 5", out)

    def test_rows_not_done_are_not_checked(self):
        self.assertEqual((0, ""), self.run_script("| 1 | a | acme/app#3 | ⏳ 進行中 |\n"))

    def test_usage_error_exits_2(self):
        p = subprocess.run([str(SCRIPT)], capture_output=True, text=True, env=self.env)
        self.assertEqual(2, p.returncode)


if __name__ == "__main__":
    unittest.main()
