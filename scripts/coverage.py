"""Enforce 99% line coverage from SwiftPM's cross-platform LLVM JSON export."""
import json
from pathlib import Path
import shutil
import subprocess as sp

build = Path("build/coverage")
build.mkdir(exist_ok=True, parents=True)
command = ["swift", "test", "--package-path", "app"]
sp.run([*command, "--enable-code-coverage"], check=True)
report = Path(sp.check_output([*command, "--show-codecov-path"], text=True).strip())
shutil.copyfile(report, build/"coverage.json")
files = json.loads(report.read_text())["data"][0]["files"]
sources = Path("app/Sources/AmbianceCore").resolve()
rows = {Path(f["filename"]).resolve(): f["summary"]["lines"] for f in files
        if Path(f["filename"]).resolve().is_relative_to(sources)}
missing = set(sources.rglob("*.swift")) - rows.keys()
if not rows or missing:
    raise SystemExit(f"Incomplete AmbianceCore coverage report. Missing {missing}")
total = sum(r["count"] for r in rows.values())
covered = sum(r["covered"] for r in rows.values())
if not total:
    raise SystemExit("Empty coverage report")
summary = f"AmbianceCore line coverage {covered}/{total} ({covered/total:.2%})"
print(summary)
(build/"summary.txt").write_text(summary+"\n")
if covered / total < .99:
    raise SystemExit("AmbianceCore needs 99% line coverage")
