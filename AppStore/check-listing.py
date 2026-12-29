#!/usr/bin/env python3
"""Check the candidate texts in listing.md against App Store Connect's limits.

Every text meant for App Store Connect sits in a fenced block whose first line
names the field, for example:

    ```text subtitle
    Self-hosted AI training plans
    ```

Run from anywhere:  python3 AppStore/check-listing.py
Prints one line per block with its length, and exits 1 if any is over a limit
or breaks a keyword rule.
"""
import re
import sys
from pathlib import Path

# field: (limit, unit). Apple gives the keyword and review-note limits in bytes.
LIMITS = {
    "name": (30, "chars"),
    "subtitle": (30, "chars"),
    "promo": (170, "chars"),
    "description": (4000, "chars"),
    "keywords": (100, "bytes"),
    "whatsnew": (4000, "chars"),
    "notes": (4000, "bytes"),
}
# Other apps' and companies' names may not appear in name, subtitle or keywords.
OTHER_NAMES = {
    "claude", "chatgpt", "anthropic", "openai", "gemini", "strava", "garmin",
    "runna", "nike", "runkeeper", "trainingpeaks", "zwift", "whoop", "oura",
}
NAME = "Loopback – Running Coach"


def words(text):
    return set(re.findall(r"[^\W\d_]{2,}|\d+\w*", text.lower()))


def main():
    path = Path(__file__).with_name("listing.md")
    section = ""
    subtitles = {}   # section -> words of its first subtitle candidate
    blocks = []      # (line, section, field, text)
    field, start, body = None, 0, []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if field is None:
            if line.startswith("#"):
                section = line.lstrip("#").strip()
            match = re.match(r"^```text (\w+)\s*$", line)
            if match:
                field, start, body = match.group(1), number, []
        elif line.startswith("```"):
            blocks.append((start, section, field, "\n".join(body)))
            field = None
        else:
            body.append(line)

    # Keywords are checked against the first subtitle of their own section
    # (the recommended one), or the first in the file when it has none.
    for _, section, field, text in blocks:
        if field == "subtitle":
            subtitles.setdefault(section, words(text))
            subtitles.setdefault("", words(text))

    failed = False
    for line, section, field, text in blocks:
        if field not in LIMITS:
            print(f"line {line}: unknown field '{field}'")
            failed = True
            continue
        limit, unit = LIMITS[field]
        chars, size = len(text), len(text.encode("utf-8"))
        length = size if unit == "bytes" else chars
        problems = []
        if length > limit:
            problems.append(f"over the limit of {limit} {unit}")
        if field in ("name", "subtitle", "keywords"):
            used = words(text) & OTHER_NAMES
            if used:
                problems.append("names another app or company: " + ", ".join(sorted(used)))
        if field == "keywords":
            terms = text.split(",")
            if any(term != term.strip() for term in terms):
                problems.append("space next to a comma")
            if any(len(term) <= 2 for term in terms):
                problems.append("a keyword of two characters or fewer")
            if len(set(terms)) != len(terms):
                problems.append("a keyword twice")
            subtitle = subtitles.get(section, subtitles.get("", set()))
            repeated = words(text) & (words(NAME) | subtitle)
            if repeated:
                problems.append("repeats the name or a subtitle: " + ", ".join(sorted(repeated)))
        first = text.splitlines()[0] if text else ""
        shown = first if len(first) <= 44 else first[:43] + "…"
        status = "; ".join(problems) if problems else "ok"
        print(f"line {line:4}  {field:11} {chars:5} chars {size:5} bytes  (max {limit} {unit})  {status}  | {shown}")
        failed = failed or bool(problems)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
