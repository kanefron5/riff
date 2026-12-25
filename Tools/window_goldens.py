#!/usr/bin/env python3
"""Capture the native Riff window and compare it with the checked-in references."""
import argparse
import os
import json
import re
from pathlib import Path
import shutil
import subprocess
import uuid

ROOT = Path(__file__).resolve().parents[1]
REFERENCES = ROOT / "Tests" / "WindowGoldens"
WORK = Path("/tmp/RiffWindowGoldensFixture")


def feature_scenarios():
    scenarios = json.loads((ROOT / "Tools/window_golden_features.json").read_text())
    names = set()
    for scenario in scenarios:
        name, flag, frames = scenario["name"], scenario["flag"], scenario["frames"]
        if (not re.fullmatch(r"[a-z0-9-]+", name) or name in names
                or not re.fullmatch(r"[A-Za-z0-9._]+", flag)
                or not frames or any(not re.fullmatch(r"[a-z0-9-]+", frame) for frame in frames)):
            raise ValueError(f"Некорректный визуальный сценарий: {name}")
        names.add(name)
    return scenarios


def capture(binary_dir, scenario, update):
    if WORK.exists():
        raise SystemExit(f"Каталог {WORK} уже существует. Удалите или переименуйте его перед запуском.")
    WORK.mkdir()
    try:
        actual = WORK / "frames"
        env = os.environ.copy()
        env.update(RIFF_TEST_DATA=str(WORK / "Library"), RIFF_WINDOW_GOLDENS=str(actual),
                   RIFF_GOLDEN_DEFAULTS="Riff.Golden." + str(uuid.uuid4()))
        env.pop("RIFF_GOLDEN_FEATURE", None)
        env.pop("RIFF_GOLDEN_FRAMES", None)
        env.pop("RIFF_GOLDEN_FLAG", None)
        env.pop("RIFF_UPDATE_GOLDENS", None)
        args = [str(Path(binary_dir) / "Riff"), "-interface.language", "ru", "-mix.enabled", "YES"]
        for item in feature_scenarios():
            args += ["-" + item["flag"], "YES" if scenario and item["name"] == scenario["name"] else "NO"]
        if scenario:
            print(f"Проверка с включённым флагом {scenario['flag']}...", flush=True)
            env["RIFF_GOLDEN_FEATURE"] = scenario["name"]
            env["RIFF_GOLDEN_FLAG"] = scenario["flag"]
            env["RIFF_GOLDEN_FRAMES"] = ",".join(scenario["frames"])
        else:
            print("Проверка обычных эталонов...", flush=True)
        subprocess.run(args, cwd=ROOT, env=env, check=True, timeout=180)
        frames = sorted(actual.glob("*.png"))
        if len(frames) != 18:
            raise SystemExit(f"Ожидалось 18 кадров, получено {len(frames)}")
        for frame in frames:
            subprocess.run(["sips", "-z", "780", "1110", str(frame), "--out", str(frame)],
                           check=True, stdout=subprocess.DEVNULL)
        env["RIFF_WINDOW_ACTUAL"] = str(actual)
        if update:
            env["RIFF_UPDATE_GOLDENS"] = "1"
        subprocess.run(["swift", "test", "--disable-sandbox", "--filter", "WindowGoldenTests"],
                       cwd=ROOT, env=env, check=True)
    finally:
        shutil.rmtree(WORK)


def current_branch():
    result = subprocess.run(["git", "symbolic-ref", "--quiet", "--short", "HEAD"],
                            cwd=ROOT, text=True, capture_output=True)
    return result.stdout.strip() if result.returncode == 0 else ""


def select_scenarios(branch, scenarios, mode="auto", name=None):
    if mode == "baseline":
        return [None]
    if mode == "all":
        return [None, *scenarios]
    if mode == "feature":
        matches = [item for item in scenarios if item["name"] == name]
        if not matches:
            raise ValueError(f"Неизвестный сценарий функции: {name}")
        return matches
    if branch.startswith("feature/"):
        name = branch.removeprefix("feature/")
        matches = [item for item in scenarios if item["name"] == name]
        if matches:
            return matches
    return [None]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--update", action="store_true", help="Обновить выбранные эталоны")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--baseline", action="store_true", help="Проверить обычные эталоны")
    mode.add_argument("--all", action="store_true", help="Проверить обычные эталоны и все функции")
    mode.add_argument("--feature", metavar="NAME", help="Проверить функцию")
    mode.add_argument("--update-feature", metavar="NAME", help="Обновить эталоны одной функции")
    args = parser.parse_args()
    scenarios = feature_scenarios()
    if args.baseline:
        selection = select_scenarios("", scenarios, "baseline")
    elif args.all:
        selection = select_scenarios("", scenarios, "all")
    elif args.feature or args.update_feature:
        try:
            selection = select_scenarios("", scenarios, "feature", args.feature or args.update_feature)
        except ValueError as error:
            parser.error(str(error))
    else:
        selection = select_scenarios(current_branch(), scenarios)
    subprocess.run(["swift", "build", "--disable-sandbox", "--product", "Riff"], cwd=ROOT, check=True)
    binary_dir = subprocess.check_output(
        ["swift", "build", "--disable-sandbox", "--show-bin-path"], cwd=ROOT, text=True
    ).strip()
    for scenario in selection:
        capture(binary_dir, scenario, args.update or bool(args.update_feature))


if __name__ == "__main__":
    main()
