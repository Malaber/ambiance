"""Run SwiftPM XCTest and enforce line coverage on portable product sources."""
from pathlib import Path
import json
import shutil
import subprocess as sp

build = Path("build/coverage")
build.mkdir(exist_ok=True, parents=True)
sp.run(["swift", "test", "--package-path", "app", "--enable-code-coverage"], check=True)
profile = max(Path("app/.build").rglob("default.profdata"), key=lambda p:p.stat().st_mtime)
binary = next(p for p in profile.parent.parent.rglob("*Tests*") if p.is_file() and
              (p.name.endswith(".xctest") or p.parent.name == "MacOS" and p.name.endswith("Tests")))
tool = ["llvm-cov"] if shutil.which("llvm-cov") else ["xcrun", "llvm-cov"]
args = [binary, "-instr-profile", profile, "-ignore-filename-regex=(/Tests/|/.build/)"]
for kind, filename, flags in [("report","summary.txt",[]), ("export","coverage.json",[]),
                              ("export","coverage.lcov",["-format=lcov"])]:
    with (build/filename).open("wb") as stream:
        sp.run([*tool, kind, *args, *flags], stdout=stream, check=True)
print((build/"summary.txt").read_text())
totals = json.loads((build/"coverage.json").read_text())["data"][0]["totals"]["lines"]
if not totals["count"] or totals["percent"] < 99:
    raise SystemExit("AmbianceCore needs 99% line coverage")
