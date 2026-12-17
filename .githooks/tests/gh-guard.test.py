#!/usr/bin/env python3
import base64
import json
import os
import pathlib
import subprocess
import tempfile
import unittest

HOOK = pathlib.Path(__file__).resolve().parent.parent / "gh-guard.py"
PR_TEMPLATE = "## Summary\n<!-- 1 文で -->\n\n## Why\n\n## Related\n<!-- なければ消す -->\n"
VALID_PR_BODY = "## Summary\n変更を加える。\n\n## Why\n- 理由がある。\n"


class GhGuardTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.tmp.name)
        self.repo = root / "repo"
        self.repo.mkdir()
        subprocess.run(["git", "init", "-q", str(self.repo)], check=True)
        subprocess.run(["git", "-C", str(self.repo), "remote", "add", "origin", "git@github.com:acme/app.git"], check=True)
        self.remote = root / "remote"
        stub_dir = root / "bin"
        stub_dir.mkdir()
        stub = stub_dir / "gh"
        stub.write_text(
            "#!/usr/bin/env python3\n"
            "import base64, json, os, pathlib, sys\n"
            "open(os.environ['STUB_LOG'], 'a').write(' '.join(sys.argv[1:]) + '\\n')\n"
            "if sys.argv[1:2] != ['api']: sys.exit(1)\n"
            "owner, repo, _, rest = sys.argv[2].removeprefix('repos/').split('/', 3)\n"
            "f = pathlib.Path(os.environ['STUB_REMOTE'], owner, repo, rest)\n"
            "if f.is_dir(): print(json.dumps([{'type': 'file', 'name': c.name, 'path': f'{rest}/{c.name}'} for c in sorted(f.iterdir())]))\n"
            "elif f.is_file(): print(json.dumps({'type': 'file', 'content': base64.b64encode(f.read_bytes()).decode()}))\n"
            "else: sys.exit(1)\n"
        )
        stub.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{stub_dir}:{os.environ['PATH']}", STUB_REMOTE=str(self.remote), STUB_LOG=str(root / "gh.log"))

    def tearDown(self):
        self.tmp.cleanup()

    def put_remote(self, owner_repo, path, text):
        f = self.remote / owner_repo / path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)

    def body_file(self, text, name="body.md"):
        f = self.repo / name
        f.write_text(text)
        return str(f)

    def run_hook(self, command, tool="Bash"):
        payload = json.dumps({"tool_name": tool, "tool_input": {"command": command}, "cwd": str(self.repo)})
        p = subprocess.run([str(HOOK)], input=payload, capture_output=True, text=True, env=self.env, cwd=self.repo)
        return p.returncode, p.stderr

    def assert_allowed(self, command):
        code, err = self.run_hook(command)
        self.assertEqual(0, code, err)

    def assert_denied(self, command, fragment):
        code, err = self.run_hook(command)
        self.assertEqual(2, code, err)
        self.assertIn(fragment, err)

    def run_antigravity_hook(self, command, tool="run_command", cwd_arg=None):
        args = {"CommandLine": command, **({"Cwd": cwd_arg} if cwd_arg else {})}
        payload = json.dumps({"hookEventName": "PreToolUse", "cwd": str(self.repo), "toolCall": {"id": "call_1", "name": tool, "args": args}})
        p = subprocess.run([str(HOOK)], input=payload, capture_output=True, text=True, env=self.env, cwd=self.repo)
        self.assertEqual(0, p.returncode, p.stderr)
        return json.loads(p.stdout)

    def test_antigravity_denial_is_a_decision_on_stdout(self):
        result = self.run_antigravity_hook("gh pr comment 3 --body x")
        self.assertEqual("deny", result["decision"])
        self.assertIn("pass --repo", result["reason"])

    def test_antigravity_allowed_command_returns_an_empty_decision(self):
        self.assertEqual({}, self.run_antigravity_hook("gh pr comment 3 --repo acme/app --body ok"))

    def test_antigravity_tools_other_than_run_command_pass(self):
        self.assertEqual({}, self.run_antigravity_hook("gh pr comment 3 --body x", tool="view_file"))

    def test_antigravity_cwd_argument_resolves_the_body_file(self):
        sub = self.repo / "sub"
        sub.mkdir()
        (sub / "body.md").write_text("一文目。二文目。\n")
        result = self.run_antigravity_hook("gh pr comment 3 --repo acme/app --body-file body.md", cwd_arg=str(sub))
        self.assertIn("one sentence per line", result["reason"])

    def test_unrelated_commands_pass(self):
        self.assert_allowed("git status && ls -la")
        self.assert_allowed("gh pr view 3 --json title")

    def test_phrase_inside_a_quoted_argument_passes(self):
        self.assert_allowed("""printf '%s' '{"command":"gh pr create --title \\"add x\\""}' | jq .""")

    def test_unparsable_command_mentioning_the_phrase_in_prose_passes(self):
        self.assert_allowed("cat <<EOF\nit's how gh pr create works\nEOF")

    def test_unparsable_command_running_gh_is_denied(self):
        self.assert_denied("echo it's; gh pr create --title x", "could not parse")
        self.assert_denied("echo it's\ngh issue comment 3 --body x", "could not parse")

    def test_gh_on_a_later_line_is_checked(self):
        self.assert_denied("echo hi\ngh pr create --title x", "--repo")
        self.assert_denied("cat > b.md <<'EOF'\nhi\nEOF\ngh pr create --title x", "--repo")
        self.assert_denied("ls # list\ngh pr create --title x", "--repo")
        self.assert_denied("echo a;\ngh pr create --title x", "--repo")

    def test_heredoc_lines_are_not_commands(self):
        self.assert_allowed("cat > b.md <<'EOF'\ngh pr create --title x\nEOF\nls")
        self.assert_allowed("cat > b.md <<-EOF\n\tgh issue comment 3 --body x\n\tEOF\nls")
        self.assert_denied("cat <<EOF\nit's\nEOF\ngh issue comment 3 --body x", "--repo")

    def test_line_continuation_joins_arguments(self):
        f = self.body_file(VALID_PR_BODY)
        self.assert_allowed(f"gh pr create -R acme/app --draft \\\n  --title \\\n  'feat: add x' --body-file {f}")
        self.assert_denied(f"gh pr create -R acme/app --draft \\\n  --title \\\n  'add x' --body-file {f}", "Conventional Commits")

    def test_non_bash_tools_pass(self):
        code, _ = self.run_hook("gh pr create --title x", tool="Read")
        self.assertEqual(0, code)

    def test_pr_create_requires_draft(self):
        f = self.body_file(VALID_PR_BODY)
        self.assert_denied(f'gh pr create -R acme/app --title "feat: add x" --body-file {f}', "--draft")
        self.assert_allowed(f'gh pr create -R acme/app --draft --title "feat: add x" --body-file {f}')
        self.assert_allowed(f'cd /tmp && gh pr create -R acme/app -d -t "fix(api): y" -F {f}')

    def test_pr_title_needs_conventional_type_and_english(self):
        f = self.body_file(VALID_PR_BODY)
        self.assert_denied(f'gh pr create -R acme/app --draft --title "add x" --body-file {f}', "Conventional Commits")
        self.assert_denied(f'gh pr create -R acme/app --draft --title "feat: x を追加" --body-file {f}', "English")
        self.assert_allowed(f'gh pr create -R acme/app --draft --title="feat!: drop y" --body-file={f}')

    def test_issue_title_is_free_form(self):
        f = self.body_file(VALID_PR_BODY)
        self.assert_allowed(f'gh issue create -R acme/app --title "x を追加" --body-file {f}')
        self.assert_allowed(f'gh issue create -R acme/app --title="feat!: drop y" --body-file={f}')
        self.assert_allowed('gh issue edit 3 -R acme/app --title "x を追加"')

    def test_fill_is_denied(self):
        self.assert_denied("gh pr create -R acme/app --draft --fill", "--title")

    def test_uncheckable_inline_body_is_denied(self):
        self.assert_denied('gh pr create -R acme/app --draft --title "feat: x" --body "$(cat <<\'EOF\'\nhi\nEOF\n)"', "--body-file")

    def test_literal_inline_body_is_checked(self):
        self.assert_allowed('gh pr comment 3 -R acme/app --body "LGTM。"')
        self.assert_denied('gh pr comment 3 -R acme/app --body "直した。次も見る。"', "one sentence per line")

    def test_one_sentence_per_line_ignores_code_fences(self):
        f = self.body_file("## Summary\n変える。\n```\na。b\n```\n")
        self.assert_allowed(f"gh issue comment 5 -R acme/app --body-file {f}")
        f = self.body_file("## Summary\n- 変える。理由はこれ。\n")
        self.assert_denied(f"gh issue comment 5 -R acme/app --body-file {f}", "line 2")

    def test_other_owner_references_are_denied(self):
        f = self.body_file("関連: acme/lib#3 と https://github.com/acme/app/pull/9。\n")
        self.assert_allowed(f"gh issue comment 5 -R acme/app --body-file {f}")
        f = self.body_file("関連: other/lib#3\n")
        self.assert_denied(f"gh issue comment 5 -R acme/app --body-file {f}", "other/lib#3")
        f = self.body_file("see https://github.com/other/lib/issues/4\n")
        self.assert_denied(f"gh pr comment 5 -R acme/app --body-file {f}", "other/lib")

    def test_repo_flag_sets_target_owner(self):
        f = self.body_file("関連: other/lib#3\n")
        self.assert_allowed(f"gh issue comment 5 -R other/lib --body-file {f}")

    def test_target_repo_is_required(self):
        f = self.body_file(VALID_PR_BODY)
        self.assert_denied(f'cd /tmp && gh pr create --draft --title "feat: x" --body-file {f}', "--repo")
        self.assert_denied(f"gh issue comment 5 --body-file {f}", "--repo")
        self.assert_denied(f"gh pr edit 3 --body-file {f}", "--repo")
        self.assert_denied("gh pr edit 3 --add-label bug", "--repo")
        self.assert_allowed("gh pr edit 3 -R acme/app --add-label bug")

    def test_cwd_origin_does_not_widen_the_target_owner(self):
        f = self.body_file("関連: acme/lib#3\n")
        self.assert_denied(f"gh issue comment 5 -R other/lib --body-file {f}", "acme/lib#3")

    def test_edit_body_and_title_are_checked(self):
        f = self.body_file("関連: other/lib#3\n")
        self.assert_denied(f"gh pr edit 3 -R acme/app --body-file {f}", "other/lib#3")
        self.assert_denied('gh issue edit 3 -R acme/app --body "直した。次も見る。"', "one sentence per line")
        self.assert_denied('gh pr edit 3 -R acme/app --title "x を追加"', "Conventional Commits")
        self.assert_allowed(f"gh pr edit 3 -R acme/app --body-file {self.body_file(VALID_PR_BODY)}")

    def test_pr_body_follows_owner_template_headings(self):
        self.put_remote("acme/.github", ".github/pull_request_template.md", PR_TEMPLATE)
        f = self.body_file("## Summary\n変える。\n")
        self.assert_denied(f'gh pr create -R acme/app --draft --title "feat: x" --body-file {f}', "## Why")
        f = self.body_file("## Why\n理由。\n\n## Summary\n変える。\n")
        self.assert_denied(f'gh pr create -R acme/app --draft --title "feat: x" --body-file {f}', "order")
        self.assert_allowed(f'gh pr create -R acme/app --draft --title "feat: x" --body-file {self.body_file(VALID_PR_BODY)}')

    def test_repo_template_wins_over_owner_template(self):
        self.put_remote("acme/.github", ".github/pull_request_template.md", PR_TEMPLATE)
        self.put_remote("acme/app", ".github/pull_request_template.md", "## Changes\n")
        self.assert_denied(f'gh pr create -R acme/app --draft --title "feat: x" --body-file {self.body_file(VALID_PR_BODY)}', "## Changes")

    def test_panicboat_template_is_the_pr_fallback(self):
        self.put_remote("panicboat/.github", ".github/pull_request_template.md", "## Overview\n")
        self.assert_denied(f'gh pr create -R acme/app --draft --title "feat: x" --body-file {self.body_file(VALID_PR_BODY)}', "## Overview")

    def test_panicboat_template_is_the_issue_fallback(self):
        self.put_remote("panicboat/.github", ".github/ISSUE_TEMPLATE/issue.md", "---\nname: Issue\n---\n## Problem\n\n## Goal\n")
        f = self.body_file("## Background\n困る。\n")
        self.assert_denied(f'gh issue create -R acme/app --title "x を直す" --body-file {f}', "panicboat/.github/.github/ISSUE_TEMPLATE")

    def test_section_marked_to_remove_when_not_applicable_is_optional(self):
        self.put_remote("acme/app", ".github/ISSUE_TEMPLATE/issue.md", "## Problem\n\n## Cause\n<!-- 原因がない（新機能など）なら消す -->\n\n## Goal\n")
        f = self.body_file("## Problem\n困る。\n\n## Goal\n直る。\n")
        self.assert_allowed(f'gh issue create -R acme/app --title "x を足す" --body-file {f}')

    def test_issue_body_matches_any_issue_template(self):
        self.put_remote("acme/app", ".github/ISSUE_TEMPLATE/bug.md", "---\nname: bug\n---\n## Steps\n")
        self.put_remote("acme/app", ".github/ISSUE_TEMPLATE/feature.md", "---\nname: feature\n---\n## Problem\n\n## Goal\n")
        f = self.body_file("## Problem\n困る。\n\n## Goal\n直る。\n")
        self.assert_allowed(f'gh issue create -R acme/app --title "feat: x" --body-file {f}')
        f = self.body_file("## Background\n困る。\n")
        self.assert_denied(f'gh issue create -R acme/app --title "feat: x" --body-file {f}', "template")

    def run_template(self, *args):
        p = subprocess.run([str(HOOK), "template", *args], stdin=subprocess.DEVNULL, capture_output=True, text=True, env=self.env, cwd=self.repo)
        return p.returncode, p.stdout

    def test_template_command_prints_the_first_found_template(self):
        self.put_remote("panicboat/.github", ".github/pull_request_template.md", "## Overview\n")
        code, out = self.run_template("pr")
        self.assertEqual(0, code)
        self.assertEqual("# source: panicboat/.github/.github/pull_request_template.md\n## Overview\n", out)

    def test_template_command_prints_the_issue_fallback(self):
        self.put_remote("panicboat/.github", ".github/ISSUE_TEMPLATE/issue.md", "## Problem\n")
        code, out = self.run_template("issue")
        self.assertEqual(0, code)
        self.assertEqual("# source: panicboat/.github/.github/ISSUE_TEMPLATE\n## Problem\n", out)

    def test_template_command_uses_repo_flag(self):
        self.put_remote("other/.github", ".github/ISSUE_TEMPLATE/bug.md", "## Steps\n")
        code, out = self.run_template("issue", "--repo", "other/lib")
        self.assertEqual(0, code)
        self.assertIn("## Steps", out)

    def test_template_command_fails_without_template(self):
        code, _ = self.run_template("issue")
        self.assertEqual(1, code)


if __name__ == "__main__":
    unittest.main()
