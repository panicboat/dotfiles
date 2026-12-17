#!/usr/bin/env python3
import json
import pathlib
import subprocess
import unittest

HOOK = pathlib.Path(__file__).resolve().parent.parent / "reply-guard.py"

ENGLISH_REPORT = (
    "The fix works: in the test PR [#2730](https://github.com/acme/app/pull/2730), the generation run started "
    "by the bot's commit was skipped, and no duplicate commit appeared. The remote branch is deleted too."
)
ENGLISH_REPORT_QUOTING_JAPANESE = (
    "Here's the situation, pulled together from the Slack threads. The forwarded message is cut off partway, "
    "at \"その後の動き\", so I couldn't read the plan that followed it. Two caveats up front."
)
JAPANESE_REPORT = (
    "staging 用の Draft PR を作ったところで止めています。merge はあなたの判断なので、merge 後の確認はまだ進めていません。\n\n"
    "| Task | PR | 状態 |\n| - | - | - |\n| 1 | [acme/app#170956](https://github.com/acme/app/pull/170956) | CI 通過 |\n"
)


def run_hook(message, stop_hook_active=False):
    payload = {"hook_event_name": "Stop", "stop_hook_active": stop_hook_active}
    if message is not None:
        payload["last_assistant_message"] = message
    p = subprocess.run([str(HOOK)], input=json.dumps(payload), capture_output=True, text=True)
    return p.returncode, json.loads(p.stdout) if p.stdout.strip() else {}


class ReplyGuardTest(unittest.TestCase):
    def assert_allowed(self, message, **kwargs):
        code, out = run_hook(message, **kwargs)
        self.assertEqual(0, code)
        self.assertEqual({}, out)

    def assert_blocked(self, message, expected):
        code, out = run_hook(message)
        self.assertEqual(0, code)
        self.assertEqual("block", out.get("decision"))
        self.assertIn(expected, out.get("reason", ""))

    def test_blocks_english_report(self):
        self.assert_blocked(ENGLISH_REPORT, "in Japanese")

    def test_blocks_english_report_that_quotes_japanese(self):
        self.assert_blocked(ENGLISH_REPORT_QUOTING_JAPANESE, "in Japanese")

    def test_allows_japanese_report_with_english_terms_and_table(self):
        self.assert_allowed(JAPANESE_REPORT)

    def test_ignores_english_inside_code_blocks_links_and_urls(self):
        code = "```\nError: the response stopped arriving and the request timed out after thirty seconds\n```\n"
        self.assert_allowed(f"ログは次のとおりです。\n{code}詳細は https://example.com/very/long/english/path/segment を見てください。")

    def test_allows_short_english_reply(self):
        self.assert_allowed("Done.")

    def test_blocks_bare_issue_number(self):
        self.assert_blocked("サブ Issue を 12 件作り、#113942 に紐付けました。", "#113942")

    def test_blocks_issue_number_without_owner(self):
        self.assert_blocked("app#170574 で、3 つとも済ませました。", "app#170574")

    def test_blocks_owner_qualified_reference_without_link(self):
        self.assert_blocked("acme/app#2731 は閉じました。", "acme/app#2731")

    def test_allows_linked_references(self):
        self.assert_allowed(
            "[#2727](https://github.com/acme/app/pull/2727) と "
            "[acme/app#2730](https://github.com/acme/app/pull/2730) を作りました。"
        )

    def test_ignores_numbers_inside_code_and_html_entities(self):
        self.assert_allowed("`#123` は色の番号で、&#8212; は文字参照です。見出しの # 1 もそのままです。")

    def test_reports_both_violations_in_one_reason(self):
        code, out = run_hook("I linked the sub-issues to #113942 and verified through the API that all twelve of them are still open and linked.")
        self.assertEqual("block", out.get("decision"))
        self.assertIn("in Japanese", out["reason"])
        self.assertIn("#113942", out["reason"])

    def test_allows_rewrite_after_a_block(self):
        self.assert_allowed(ENGLISH_REPORT, stop_hook_active=True)

    def test_allows_missing_message(self):
        self.assert_allowed(None)


if __name__ == "__main__":
    unittest.main()
