#!/usr/bin/env python3
import datetime
import re
import sys

WEEKDAYS = "月火水木金土日"
HEADER_RE = re.compile(
    r"^## 全体像と現在地（(\d{4})年(\d{1,2})月(\d{1,2})日（(.)）(\d{2}):(\d{2}) JST 時点）$"
)
SECTIONS = ["全体像と現在地", "次にやること", "残っていること", "決まっていないこと", "関連"]
OPTIONAL_SECTIONS = {"決まっていないこと"}
TABLE_HEADER = "| # | 段階 | PR | 状態 |"
TABLE_SEPARATOR_RE = re.compile(r"^\|(\s*:?-+:?\s*\|){4}$")
FULL_REF = r"[\w.-]+/[\w.-]+#\d+"
PR_CELL_RE = re.compile(rf"^(未作成|-|{FULL_REF}(、{FULL_REF})*)$")
STATE_CELL_RE = re.compile(
    rf"^(✅ 完了|👉 現在地|⏳ 進行中|未着手|⏸️ (\d+|{FULL_REF}) の(完了|適用|マージ)待ち)$"
)
CHECKED_PREFIX = "- 確認したもの: "
UNCHECKED_PREFIX = "- 確認していないもの: "
# The lookbehind keeps path segments of other URLs (example.com/a/b#1) from reading as owner/repo.
REF_RE = re.compile(r"(?<![\w./-])([\w.-]+)/([\w.-]+)#\d+")
URL_RE = re.compile(r"github\.com/([\w.-]+)/([\w.-]+)/(?:issues|pull)/\d+")
RANGE_RE = re.compile(r"#\d+\s*(?:[〜～~]\s*#?\d+|-\s*#\d+)")
CONTINUATION_RE = re.compile(r"(?<![\w./-])([\w.-]+/[\w.-]+)#\d+(?:\s*[、,，と]\s*#\d+)+")
# A 。 directly before a closing bracket ends a quoted sentence, not the line's sentence.
SECOND_SENTENCE_RE = re.compile(r"。(?![」』）)])\s*\S")
INLINE_CODE_RE = re.compile(r"`[^`]*`")


def section_name(text):
    if text.startswith("全体像と現在地（"):
        return "全体像と現在地"
    return text


def check_header(lines, out):
    m = HEADER_RE.match(lines[0]) if lines else None
    if not m:
        out.append((1, "line 1 must be '## 全体像と現在地（YYYY年M月D日（曜）HH:MM JST 時点）'"))
        return
    year, month, day, weekday, hour, minute = m.groups()
    try:
        date = datetime.date(int(year), int(month), int(day))
    except ValueError:
        out.append((1, f"invalid date {year}-{month}-{day}"))
        return
    if int(hour) > 23 or int(minute) > 59:
        out.append((1, f"invalid time {hour}:{minute}"))
    expected = WEEKDAYS[date.weekday()]
    if weekday != expected:
        out.append((1, f"weekday '{weekday}' does not match {date.isoformat()} (expected '{expected}')"))


def collect_headings(lines):
    headings = []
    in_fence = False
    for i, line in enumerate(lines, 1):
        if line.startswith("```") or line.startswith("~~~"):
            in_fence = not in_fence
        elif not in_fence and line.startswith("## "):
            headings.append((i, section_name(line[3:].strip())))
    return headings


def check_headings(headings, out):
    last = -1
    seen = set()
    for lineno, name in headings:
        if name not in SECTIONS:
            out.append((lineno, f"unexpected H2 heading '{name}'"))
            continue
        index = SECTIONS.index(name)
        if index <= last:
            out.append((lineno, f"H2 heading '{name}' is duplicated or out of order"))
        last = max(last, index)
        seen.add(name)
    for name in SECTIONS:
        if name not in seen and name not in OPTIONAL_SECTIONS:
            out.append((1, f"missing H2 heading '{name}'"))


def section_lines(lines, headings, name):
    for pos, (lineno, heading) in enumerate(headings):
        if heading == name:
            end = headings[pos + 1][0] - 1 if pos + 1 < len(headings) else len(lines)
            return [(i, lines[i - 1]) for i in range(lineno + 1, end + 1)]
    return []


def split_row(line):
    return [cell.strip() for cell in line.strip().strip("|").split("|")]


def check_overview(body, out):
    header_pos = next((p for p, (_, line) in enumerate(body) if line.strip() == TABLE_HEADER), None)
    if header_pos is None:
        out.append((1, f"first section has no stage table with header '{TABLE_HEADER}'"))
        return
    pos = header_pos + 1
    if pos >= len(body) or not TABLE_SEPARATOR_RE.match(body[pos][1].strip()):
        out.append((body[header_pos][0], "stage table header is not followed by a separator row"))
        return
    pos += 1
    expected_number = 1
    while pos < len(body) and body[pos][1].startswith("|"):
        lineno, line = body[pos]
        cells = split_row(line)
        if len(cells) != 4:
            out.append((lineno, f"stage table row has {len(cells)} cells (expected 4)"))
        else:
            number, _, pr, state = cells
            if number != str(expected_number):
                out.append((lineno, f"'#' cell is '{number}' (expected '{expected_number}')"))
            if not PR_CELL_RE.match(pr):
                out.append((lineno, f"PR cell '{pr}' must be '未作成', '-', or owner/repo#N joined by '、'"))
            if not STATE_CELL_RE.match(state):
                out.append((lineno, f"state cell '{state}' is not one of the defined values"))
        expected_number += 1
        pos += 1
    after = [line for _, line in body[pos:]]
    for prefix in (CHECKED_PREFIX, UNCHECKED_PREFIX):
        if not any(line.startswith(prefix) and line[len(prefix):].strip() for line in after):
            out.append((body[header_pos][0], f"missing bullet '{prefix.strip()} ...' after the stage table"))


def check_next_steps(body, out):
    for lineno, line in body:
        if re.match(r"^\d+\. ", line) and "担当: " not in line:
            out.append((lineno, "numbered item under '次にやること' has no '担当: '"))


def check_references(lines, target, out):
    target_owner, target_repo = target.split("/", 1)
    for i, line in enumerate(lines, 1):
        for m in list(REF_RE.finditer(line)) + list(URL_RE.finditer(line)):
            if m.group(1).lower() != target_owner.lower():
                out.append((i, f"reference '{m.group(0)}' belongs to owner '{m.group(1)}', not '{target_owner}'"))
        for m in RANGE_RE.finditer(line):
            out.append((i, f"reference range '{m.group(0)}' must list each reference as owner/repo#N"))
        for m in CONTINUATION_RE.finditer(line):
            if m.group(1).lower() != target.lower():
                out.append((i, f"bare reference after '{m.group(1)}' in '{m.group(0)}' resolves to {target_owner}/{target_repo}"))


def check_sentences(lines, out):
    in_fence = False
    for i, line in enumerate(lines, 1):
        if line.startswith("```") or line.startswith("~~~"):
            in_fence = not in_fence
            continue
        if in_fence or line.lstrip().startswith("|"):
            continue
        if SECOND_SENTENCE_RE.search(INLINE_CODE_RE.sub("", line)):
            out.append((i, "more than one sentence on a line (text follows '。')"))


def validate(target, text):
    lines = text.splitlines()
    out = []
    check_header(lines, out)
    headings = collect_headings(lines)
    check_headings(headings, out)
    check_overview(section_lines(lines, headings, "全体像と現在地"), out)
    check_next_steps(section_lines(lines, headings, "次にやること"), out)
    check_references(lines, target, out)
    check_sentences(lines, out)
    return sorted(out, key=lambda v: v[0])


def main(argv):
    if len(argv) != 3 or not re.fullmatch(r"[\w.-]+/[\w.-]+", argv[1]):
        print("usage: validate.py <owner/repo> <draft-file>", file=sys.stderr)
        return 2
    with open(argv[2], encoding="utf-8") as f:
        violations = validate(argv[1], f.read())
    for lineno, message in violations:
        print(f"line {lineno}: {message}")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
