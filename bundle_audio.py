#!/usr/bin/env python3
"""Stage two independent Homebrew FFmpeg command-line tools in a local macOS app.

Requires the installed Homebrew ffmpeg formula and Xcode command line tools.
Doesn't run brew or contact the network. Sign the .app after running this file.
"""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess


SYSTEM = ("/usr/lib/", "/System/Library/")
TOOLS = ("ffmpeg", "ffprobe")


def run(*args):
    result = subprocess.run(args, text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(f"{args[0]}: {result.stderr or result.stdout}")
    return result.stdout


def dependencies(binary):
    lines = run("/usr/bin/otool", "-L", binary).splitlines()[1:]
    # The first line for a dylib is LC_ID_DYLIB, not an actual dependency.
    if binary.suffix == ".dylib":
        lines = lines[1:]
    for line in lines:
        path = line.strip().split(" (compatibility version", 1)[0]
        if not path.startswith(SYSTEM):
            yield path


def keg(binary):
    for folder in binary.parents:
        if (folder / "INSTALL_RECEIPT.json").is_file() and (folder / ".brew").is_dir():
            return folder
    raise SystemExit(f"Ожидался файл из Homebrew Cellar: {binary}")


def collect():
    """Follow actual resolved library versions, which can differ from bottle build versions."""
    nodes, packages = {}, {}

    def add(source):
        path = source.resolve(strict=True)
        if path in nodes:
            return
        home = keg(path)
        # Keep the ABI name instead of copying versioned dylibs and chains of symlinks.
        name = source.name
        if any(node[0] == name for node in nodes.values()):
            raise SystemExit(f"Конфликт имён библиотек: {name}")
        packages.setdefault(home, []).append(name)
        links = {}
        nodes[path] = (name, links)
        for link in dependencies(path):
            dep = Path(link.replace("@loader_path/", f"{path.parent}/"))
            if not dep.is_absolute() or dep.suffix != ".dylib":
                raise SystemExit(f"Неизвестный путь зависимости: {link}")
            add(dep)
            links[link] = nodes[dep.resolve()][0]

    for tool in TOOLS:
        location = shutil.which(tool)
        if not location:
            raise SystemExit(f"Нужен {tool}. Установите формулу Homebrew ffmpeg.")
        add(Path(location))
    return nodes, packages


def notices(root, packages):
    report = [
        "Компоненты FFmpeg в локальной сборке Riffvelio",
        "",
        "ffmpeg и ffprobe запускаются отдельными процессами. Файлы взяты из локальных",
        "пакетов Homebrew. Скрипт bundle_audio.py изменил пути загрузки Mach-O и подписи.",
        "В подкаталогах находятся лицензии и рецепты сборки установленных версий.",
        "Ниже приведены адреса исходников. Сами архивы исходников в приложение не входят.",
    ]
    for home, files in sorted(packages.items()):
        package = home.parent.name
        dest = root / package
        dest.mkdir(exist_ok=True)
        formula = home / ".brew" / (package + ".rb")
        shutil.copyfile(formula, dest / (formula.name + ".txt"))
        licenses = [f for f in home.iterdir() if f.is_file() and
                    f.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "PATENTS", "AUTHORS"))]
        if not licenses:
            raise SystemExit(f"Для {package} нет текста лицензии в {home}")
        for license_file in licenses:
            shutil.copyfile(license_file, dest / license_file.name)
        # Exclude machine-specific receipt fields and personal filesystem paths.
        manifest = json.loads((home / "sbom.spdx.json").read_text())
        archive = next(p for p in manifest["packages"] if p["SPDXID"].endswith("-src") and p["name"] == package)
        revision = next(("SHA-256 " + c["checksumValue"] for c in archive.get("checksums", [])
                         if c["algorithm"] == "SHA256" and c["checksumValue"]), None)
        if not revision:
            match = re.search(r'revision:\s*"([0-9a-f]{40})"', formula.read_text())
            if not match:
                raise SystemExit(f"Не определена ревизия исходников {package}")
            revision = "Git " + match.group(1)
        report.extend(["", f"{package} {home.name}  ({archive['licenseConcluded']})",
                       archive["downloadLocation"], revision, ", ".join(sorted(files))])
        brew_license = home.parents[2] / "LICENSE.txt"
        if brew_license.is_file():
            shutil.copyfile(brew_license, root / "Homebrew-LICENSE.txt")
    (root / "SOURCES.txt").write_text("\n".join(report) + "\n", encoding="utf-8")


def bundle(app):
    if app.suffix != ".app" or app.is_symlink():
        raise SystemExit("Укажите путь к собираемому пакету .app.")
    nodes, packages = collect()
    contents = app / "Contents"
    helpers = contents / "Helpers"
    libraries = contents / "Frameworks"
    licenses = contents / "Resources" / "Licenses"
    for folder in (helpers, libraries, licenses):
        folder.mkdir(parents=True, exist_ok=True)
    notices(licenses, packages)
    for source, (name, links) in nodes.items():
        helper = name in TOOLS
        dest = (helpers if helper else libraries) / name
        if dest.is_symlink():
            raise SystemExit(f"Вместо файла обнаружена ссылка: {dest}")
        shutil.copyfile(source, dest)
        dest.chmod(0o755)
        prefix = "@loader_path/../Frameworks/" if helper else "@loader_path/"
        flags = [] if helper else ["-id", prefix + name]
        for old, new in links.items():
            flags.extend(["-change", old, prefix + new])
        commands = run("/usr/bin/otool", "-l", source)
        for path in re.findall(r"cmd LC_RPATH\s+cmdsize \d+\s+path (.+?) \(offset", commands):
            flags.extend(["-delete_rpath", path])
        if flags:
            run("/usr/bin/install_name_tool", *flags, dest)
        keychain = os.environ.get("RIFFVELIO_SIGN_KEYCHAIN")
        keychain_args = ["--keychain", keychain] if keychain else []
        run("/usr/bin/codesign", "--force", *keychain_args, "--sign",
            os.environ.get("RIFFVELIO_SIGN_IDENTITY", "-"), "--timestamp=none", dest)
        run("/usr/bin/codesign", "--verify", "--strict", dest)

    for name, _ in nodes.values():
        dest = (helpers if name in TOOLS else libraries) / name
        for link in dependencies(dest):
            file = Path(link.replace("@loader_path/", f"{dest.parent}/")).resolve(strict=True)
            if not link.startswith("@loader_path/") or file.parent != libraries.resolve():
                raise SystemExit(f"Внешняя зависимость {dest.name}: {link}")
    for tool in TOOLS:
        print(run(helpers / tool, "-version").splitlines()[0])
    print(f"Упаковано библиотек: {len(nodes) - len(TOOLS)}. Пакетов с лицензиями: {len(packages)}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    bundle(parser.parse_args().app)
