"""Prints the medians of a benchmark run as a Markdown table."""

import pathlib
import re
import statistics
import sys

logs = pathlib.Path(sys.argv[1])
libraries = sys.argv[2:]
values = {}
for library in libraries:
    run = logs / f"{library}.run"
    text = run.read_text() if run.exists() else ""
    for name, value in re.findall(r"BENCH\|(\w+)\|(-?\d+)", text):
        values.setdefault(name, {}).setdefault(library, []).append(int(value))
    size = int((logs / f"{library}.size").read_text())
    values.setdefault("apk_mb", {})[library] = [round(size / 1e6, 1)]
values.pop("done", None)

print("| Value | " + " | ".join(libraries) + " |")
print("|---" * (len(libraries) + 1) + "|")
for name, by_library in values.items():
    cells = []
    for library in libraries:
        found = by_library.get(library)
        if not found:
            cells.append("-")
            continue
        median = statistics.median(found)
        spread = f" ({min(found)} to {max(found)})" if len(found) > 1 else ""
        cells.append(f"{median:g}{spread}")
    print(f"| {name} | " + " | ".join(cells) + " |")
