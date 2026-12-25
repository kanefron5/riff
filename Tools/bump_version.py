"""Update Riffvelio's marketing version once per release."""
import argparse
import plistlib
import re
from pathlib import Path


def bump(path, level):
    data = path.read_bytes()
    old = plistlib.loads(data)["CFBundleShortVersionString"]
    if not re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", old):
        raise ValueError(f"Invalid version: {old}")
    parts = list(map(int, old.split(".")))
    index = ("major", "minor", "patch").index(level)
    parts[index] += 1
    parts[index + 1:] = [0] * (2 - index)
    new = ".".join(map(str, parts))
    # Preserve the existing XML layout and key order.
    updated = re.sub(rb"(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+",
                     lambda match: match[1] + new.encode(), data)
    if plistlib.loads(updated)["CFBundleShortVersionString"] != new:
        raise ValueError("Cannot update Info.plist")
    path.write_bytes(updated)
    print(f"{old} -> {new}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("level", choices=("major", "minor", "patch"))
    bump(Path(__file__).resolve().parents[1] / "Resources/Info.plist", parser.parse_args().level)
