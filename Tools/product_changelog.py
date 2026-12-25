#!/usr/bin/env python3
"""Build bilingual product release notes from Conventional Commits."""
import argparse
import re
import subprocess
import sys

TYPES = {"feat", "fix", "perf", "refactor", "docs", "test", "build", "ci", "chore"}
SECTIONS = (
    ("feat", "Новые возможности", "New features"),
    ("fix", "Исправления", "Fixes"),
    ("perf", "Производительность", "Performance"),
)
# Last commit before bilingual notes became mandatory.
LEGACY_LAST_COMMIT = "c3d8ee3eb493158b154cff213c80f9337cd655a6"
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
    values = {}
    for line in trailers.splitlines():
        key, _, value = line.partition(":")
        if key.lower() in {"product-note", "product-note-ru", "product-note-en"}:
            values.setdefault(key.lower(), []).append(value.strip())
    if kind not in {section[0] for section in SECTIONS}:
        if values:
            raise ValueError(f"{commit}: Product-Note допустим только для feat, fix, perf")
        return kind, None
    if set(values) == {"product-note"} and len(values["product-note"]) == 1 and values["product-note"][0]:
        return kind, (values["product-note"][0], None)
    if set(values) != {"product-note-ru", "product-note-en"} or any(
        len(items) != 1 or not items[0] for items in values.values()
    ):
        raise ValueError(f"{commit}: нужны Product-Note-RU и Product-Note-EN")
    return kind, (values["product-note-ru"][0], values["product-note-en"][0])


def changelog(start, end):
    sections = {kind: [] for kind, _, _ in SECTIONS}
    commits = git("rev-list", "--no-merges", "--reverse", f"{start}..{end}").splitlines()
    for commit in commits:
        subject = git("show", "-s", "--format=%s", commit)
        body = git("show", "-s", "--format=%B", commit)
        kind, note = notes_for(subject, body, commit)
        if note and note[1] is None:
            historical = subprocess.run(
                ["git", "merge-base", "--is-ancestor", commit, LEGACY_LAST_COMMIT],
                capture_output=True
            )
            if historical.returncode != 0:
                raise ValueError(f"{commit}: нужны Product-Note-RU и Product-Note-EN")
        if note and note not in sections[kind]:
            sections[kind].append(note)
    languages = []
    for index, title, empty in (
        (0, "Русский", "В этой версии нет продуктовых изменений."),
        (1, "English", "No product changes in this release."),
    ):
        blocks = ["## " + title]
        legacy = False
        for kind, ru, en in SECTIONS:
            entries = []
            for note in sections[kind]:
                if note[index] is None:
                    legacy = True
                elif note[index] not in entries:
                    entries.append(note[index])
            if entries:
                blocks.append("### " + (ru if index == 0 else en) + "\n\n" +
                              "\n".join("- " + entry for entry in entries))
        if legacy and index == 1:
            blocks.append("Some earlier changes are described in Russian above.")
        if len(blocks) == 1:
            blocks.append(empty)
        languages.append("\n\n".join(blocks))
    return "\n\n".join(languages)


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
