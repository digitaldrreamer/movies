#!/usr/bin/env python3
"""Copy only the libmpv dependency closure from an already verified native bundle."""
import pathlib
import re
import shutil
import subprocess
import sys

source = pathlib.Path(sys.argv[1]).resolve()
destination = pathlib.Path(__file__).resolve().parents[1] / "Vendor" / "MediaLibraries"
destination.mkdir(parents=True, exist_ok=True)
pending, seen = ["libmpv.2.dylib"], set()
while pending:
    name = pending.pop()
    if name in seen:
        continue
    path = source / name
    if not path.is_file():
        raise SystemExit(f"Missing native dependency: {name}")
    seen.add(name)
    shutil.copy2(path, destination / name)
    listing = subprocess.check_output(["otool", "-L", str(path)], text=True)
    for dependency in re.findall(r"^\s+@rpath/(\S+)", listing, re.MULTILINE):
        if dependency not in seen:
            pending.append(dependency)
print(f"Prepared {len(seen)} native libraries in {destination}")
