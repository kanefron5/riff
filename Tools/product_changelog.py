#!/usr/bin/env python3
"""Build Russian product release notes from Conventional Commits."""
import argparse
import re
import subprocess
import sys

TYPES = {"feat", "fix", "perf", "refactor", "docs", "test", "build", "ci", "chore"}
SECTIONS = (
    ("feat", "Новые возможности"),
    ("fix", "Исправления"),
    ("perf", "Производительность"),
)
HEADER = re.compile(r"^([a-z]+)(?:[(]([^()]+)[)])?(!)?: .+$")


def git(*args, input=None):
    return subprocess.run(
        ["git", *args], input=input, text=True, capture_output=True, check=True
    ).stdout.strip()


def notes_for(subject, body, commit):
    match = HEADER.fullmatch(subject)
    if not match or match[1] not in TYPES:
        raise ValueError(f"{commit}: неверный заголовок Conventional Commits: {subject}")
    kind = match[1]
    trailers = git("interpret-trailers", "--parse", input=body + "\n")
    notes = [
        line.split(":", 1)[1].strip()
        for line in trailers.splitlines()
        if line.lower().startswith("product-note:")
    ]
    if kind in dict(SECTIONS):
        if len(notes) != 1 or not notes[0]:
            raise ValueError(f"{commit}: нужен один Product-Note")
        return kind, notes[0]
    if notes:
        raise ValueError(f"{commit}: Product-Note допустим только для feat, fix, perf")
    return kind, None


def changelog(start, end):
    sections = {kind: [] for kind, _ in SECTIONS}
    commits = git("rev-list", "--no-merges", "--reverse", f"{start}..{end}").splitlines()
    for commit in commits:
        subject = git("show", "-s", "--format=%s", commit)
        body = git("show", "-s", "--format=%B", commit)
        kind, note = notes_for(subject, body, commit)
        if note and note not in sections[kind]:
            sections[kind].append(note)
    blocks = [
        "## " + title + "\n\n" + "\n".join("- " + note for note in sections[kind])
        for kind, title in SECTIONS if sections[kind]
    ]
    return "\n\n".join(blocks) or "В этой версии нет продуктовых изменений."


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="start", help="Предыдущий тег или коммит")
    parser.add_argument("--to", dest="end", default="HEAD", help="Текущий тег или коммит")
    args = parser.parse_args()
    try:
        start = args.start or git("describe", "--tags", "--match", "v[0-9]*", "--abbrev=0", args.end + "^")
        print(changelog(start, args.end))
    except (ValueError, subprocess.CalledProcessError) as error:
        print(f"Не удалось сформировать чейнджлог: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
