#!/usr/bin/env python3
"""Capture the native Riff window and compare it with the checked-in references."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import uuid

ROOT = Path(__file__).resolve().parents[1]
REFERENCES = ROOT / "Tests" / "WindowGoldens"
WORK = Path("/tmp/RiffWindowGoldensFixture")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--update", action="store_true")
    args = parser.parse_args()
    subprocess.run(["swift", "build", "--disable-sandbox", "--product", "Riff"], cwd=ROOT, check=True)
    binary_dir = subprocess.check_output(
        ["swift", "build", "--disable-sandbox", "--show-bin-path"], cwd=ROOT, text=True
    ).strip()
    # The fixed path keeps the demo folder shown in Settings stable.
    if WORK.exists():
        raise SystemExit(f"Каталог {WORK} уже существует. Удалите или переименуйте его перед запуском.")
    WORK.mkdir()
    try:
        actual = WORK / "frames"
        env = os.environ.copy()
        env.update(RIFF_TEST_DATA=str(WORK / "Library"), RIFF_WINDOW_GOLDENS=str(actual),
                   RIFF_GOLDEN_DEFAULTS="Riff.Golden." + str(uuid.uuid4()))
        subprocess.run([str(Path(binary_dir) / "Riff"), "-interface.language", "ru", "-mix.enabled", "YES"],
                       cwd=ROOT, env=env, check=True, timeout=180)
        frames = sorted(actual.glob("*.png"))
        if len(frames) != 18:
            raise SystemExit(f"Ожидалось 18 кадров, получено {len(frames)}")
        for frame in frames:
            subprocess.run(["sips", "-z", "780", "1110", str(frame), "--out", str(frame)],
                           check=True, stdout=subprocess.DEVNULL)
        if args.update:
            REFERENCES.mkdir(parents=True, exist_ok=True)
            for frame in frames:
                shutil.copy2(frame, REFERENCES / frame.name)
        else:
            env["RIFF_WINDOW_ACTUAL"] = str(actual)
            subprocess.run(["swift", "test", "--disable-sandbox", "--filter", "WindowGoldenTests"],
                           cwd=ROOT, env=env, check=True)
    finally:
        shutil.rmtree(WORK)


if __name__ == "__main__":
    main()
