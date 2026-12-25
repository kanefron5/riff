"""Generate the Riffvelio dependency graph from swift package dump-package."""
import json
import sys
from collections import defaultdict
from pathlib import Path

targets = json.load(sys.stdin)["targets"]
groups = defaultdict(list)
edges = {}
for target in targets:
    name = target["name"]
    path = Path(target.get("path") or "Tests")
    group = path.parts[1] if path.parts[0] == "Sources" else "Tests"
    if group == "Feature" and len(path.parts) > 3:
        group += " / " + path.parts[2]
    groups[group].append(name)
    edges[name] = sorted(d.get("byName", d.get("target", []))[0] for d in target["dependencies"])

for group, names in groups.items():
    for name in names:
        if group.startswith(("Feature", "Presentation")):
            forbidden = set(edges[name]) & {"RiffvelioData", "RiffvelioNetwork"}
            if forbidden:
                sys.exit(f"{name} directly imports {forbidden}")
        if group == "Domain" and edges[name]:
            sys.exit(f"{name} must be independent of other targets")

print("# Зависимости модулей Riffvelio")
print()
print("Стрелка идёт от модуля к его прямой зависимости. Пунктиром показаны зависимости тестов.")
print()
print("```mermaid")
print("flowchart LR")
for index, (group, names) in enumerate(groups.items()):
    print(f'    subgraph group{index}["{group}"]')
    for name in sorted(names):
        print(f"        {name}")
    print("    end")
for name, dependencies in edges.items():
    arrow = "-.->" if name == "RiffvelioTests" else "-->"
    for dependency in dependencies:
        print(f"    {name} {arrow} {dependency}")
print("```")
