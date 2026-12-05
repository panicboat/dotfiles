#!/usr/bin/env python3
import os
import subprocess
import sys
import tempfile
import unittest

VALIDATE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "validate.py")
TARGET = "panicboat/dotfiles"

VALID = """## 全体像と現在地（2026年12月5日（土）14:30 JST 時点）

staging には適用済みで、本番への適用が残っています。
背景と設計は [設計コメント](https://github.com/panicboat/dotfiles/issues/10#issuecomment-1) にあります。

| # | 段階 | PR | 状態 |
|---|---|---|---|
| 1 | 設定を追加する | panicboat/dotfiles#11、panicboat/other#3 | ✅ 完了 |
| 2 | staging に適用する | - | 👉 現在地 |
| 3 | 本番に適用する | 未作成 | ⏸️ 2 の適用待ち |
| 4 | 旧設定を消す | 未作成 | ⏸️ panicboat/dotfiles#11 のマージ待ち |
| 5 | 監視を足す | 未作成 | 未着手 |
| 6 | レビューを受ける | panicboat/dotfiles#12 | ⏳ 進行中 |

- 確認したもの: PR の状態（gh pr view）
- 確認していないもの: なし

## 次にやること

1. staging に適用する（担当: 未定、完了条件: kubectl で新しい設定が見える）。
   - panicboat/dotfiles#11、#12 は承認済みです。

## 残っていること

- 本番に適用する
  - 待っているもの: 「staging で確認した。」という報告

## 決まっていないこと

- 旧設定をいつ消すか
  - 選択肢: すぐ消す、1 週間待つ

```sh
echo 'two sentences。in a fence。'
```

## 関連

- #9
- `a。b` はコードです。
"""


def run(text, target=TARGET):
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".md", delete=False) as f:
        f.write(text)
    try:
        result = subprocess.run([sys.executable, VALIDATE, target, f.name], capture_output=True, text=True)
    finally:
        os.unlink(f.name)
    return result.returncode, result.stdout


def replace(old, new):
    assert old in VALID, old
    return VALID.replace(old, new, 1)


def line_of(text, needle):
    return next(i for i, line in enumerate(text.splitlines(), 1) if needle in line)


class ValidDraft(unittest.TestCase):
    def test_valid_draft_passes(self):
        self.assertEqual(run(VALID), (0, ""))

    def test_optional_section_may_be_absent(self):
        text = replace("## 決まっていないこと\n\n- 旧設定をいつ消すか\n  - 選択肢: すぐ消す、1 週間待つ\n", "")
        self.assertEqual(run(text), (0, ""))

    def test_usage_error_exits_2(self):
        result = subprocess.run([sys.executable, VALIDATE, "no-slash", "x"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)


class Violations(unittest.TestCase):
    def assertViolation(self, text, needle, fragment):
        expected_line = line_of(text, needle)
        code, out = run(text)
        self.assertEqual(code, 1, out)
        matches = [l for l in out.splitlines() if l.startswith(f"line {expected_line}: ") and fragment in l]
        self.assertTrue(matches, f"expected 'line {expected_line}: ...{fragment}...' in:\n{out}")

    def test_header_without_time(self):
        self.assertViolation(replace("（土）14:30 JST 時点）", "（土） 時点）"), "## 全体像と現在地", "line 1 must be")

    def test_header_weekday_mismatch(self):
        self.assertViolation(replace("（土）14:30", "（金）14:30"), "## 全体像と現在地", "weekday '金'")

    def test_heading_out_of_order(self):
        text = replace("## 次にやること", "## TMP").replace("## 残っていること", "## 次にやること").replace("## TMP", "## 残っていること")
        self.assertViolation(text, "## 次にやること", "out of order")

    def test_unexpected_heading(self):
        self.assertViolation(replace("## 関連", "## 背景\n\n## 関連"), "## 背景", "unexpected H2 heading '背景'")

    def test_missing_heading(self):
        self.assertViolation(replace("## 関連\n", ""), "## 全体像と現在地", "missing H2 heading '関連'")

    def test_missing_table(self):
        self.assertViolation(replace("| # | 段階 | PR | 状態 |", "| # | 段階 | 状態 |"), "## 全体像と現在地", "no stage table")

    def test_row_number_out_of_sequence(self):
        self.assertViolation(replace("| 2 | staging", "| 3 | staging"), "| 3 | staging", "'#' cell is '3' (expected '2')")

    def test_pr_cell_with_note(self):
        self.assertViolation(replace("| panicboat/dotfiles#12 |", "| panicboat/dotfiles#12（Draft） |"), "（Draft）", "PR cell")

    def test_state_cell_with_note(self):
        self.assertViolation(replace("| ✅ 完了 |", "| ✅ 完了（一部） |"), "完了（一部）", "state cell")

    def test_wait_state_with_undefined_verb(self):
        self.assertViolation(replace("⏸️ 2 の適用待ち", "⏸️ 2 の確認待ち"), "確認待ち", "state cell")

    def test_missing_checked_bullet(self):
        self.assertViolation(replace("- 確認したもの: PR の状態（gh pr view）\n", ""), "| # | 段階 | PR | 状態 |", "確認したもの")

    def test_missing_unchecked_bullet(self):
        self.assertViolation(replace("- 確認していないもの: なし\n", ""), "| # | 段階 | PR | 状態 |", "確認していないもの")

    def test_next_step_without_owner(self):
        self.assertViolation(replace("（担当: 未定、完了条件", "（完了条件"), "1. staging", "担当")

    def test_reference_to_other_owner(self):
        self.assertViolation(replace("- #9", "- otherorg/repo#9"), "otherorg/repo#9", "owner 'otherorg'")

    def test_url_to_other_owner(self):
        self.assertViolation(replace("- #9", "- https://github.com/otherorg/repo/pull/9"), "otherorg/repo/pull/9", "owner 'otherorg'")

    def test_reference_range(self):
        self.assertViolation(replace("- #9", "- #9〜#11"), "#9〜#11", "range")

    def test_bare_reference_after_other_repo(self):
        self.assertViolation(replace("- #9", "- panicboat/other#3、#4"), "panicboat/other#3、#4", "bare reference")

    def test_two_sentences_on_one_line(self):
        self.assertViolation(replace("残っています。", "残っています。確認が必要です。"), "確認が必要です。", "more than one sentence")


if __name__ == "__main__":
    unittest.main()
