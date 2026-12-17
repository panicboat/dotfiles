#!/usr/bin/env python3
import json
import re
import sys

FENCE = re.compile(r"^[ \t]*(```|~~~).*?^[ \t]*\1[^\n]*$", re.S | re.M)
INLINE_CODE = re.compile(r"`[^`\n]*`")
LINK = re.compile(r"\[[^\]\n]*\]\([^)\s]*\)")
URL = re.compile(r"https?://\S+")
HTML_ENTITY = re.compile(r"&#\d+;")
JAPANESE = re.compile(r"[぀-ヿ一-鿿]")
LATIN = re.compile(r"[A-Za-z]")
REFERENCE = re.compile(r"(?:[\w.-]+/)?[\w.-]*#\d+\b")
# Replies the operator corrected scored at most 0.004 Japanese characters per Latin letter; Japanese replies scored at least 0.6.
MIN_JAPANESE_RATIO = 0.1
# Short replies such as "Done." carry too few letters to judge.
MIN_LATIN_LETTERS = 80


def prose(message):
    return HTML_ENTITY.sub("", URL.sub("", LINK.sub("", INLINE_CODE.sub("", FENCE.sub("", message)))))


def errors(message):
    text = prose(message)
    found = []
    latin = len(LATIN.findall(text))
    if latin >= MIN_LATIN_LETTERS and len(JAPANESE.findall(text)) < latin * MIN_JAPANESE_RATIO:
        found.append("rewrite the whole reply in Japanese (AGENTS.md Language); keep code, commands and identifiers as they are")
    references = sorted(set(REFERENCE.findall(text)))
    if references:
        found.append(
            "write each issue or PR reference as a Markdown link such as [#N](https://github.com/owner/repo/pull/N) "
            f"(AGENTS.md References): {', '.join(references)}"
        )
    return found


def main():
    event = json.load(sys.stdin)
    message = event.get("last_assistant_message")
    # A block already made the agent rewrite once; blocking again risks a loop that only the harness cap ends.
    if not message or event.get("stop_hook_active"):
        print("{}")
        return 0
    found = errors(message)
    print(json.dumps({"decision": "block", "reason": "\n".join(f"reply-guard: {e}" for e in found)} if found else {}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
