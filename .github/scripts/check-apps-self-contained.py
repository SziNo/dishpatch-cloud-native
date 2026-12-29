#!/usr/bin/env python3
"""Checks that nothing under apps/dishpatch/ refers to a path outside apps/dishpatch/.

From the Dishpatch app repository (.github/scripts/check-apps-self-contained.py, commit 592663b), where it checked
apps/. Here the app lives one folder deeper, next to the AIOps layer's apps/analyzer and apps/demo, so the folder
is an argument (default apps/dishpatch) and the depth is counted from it.

The app was made to be taken over alone (git archive of apps/), so a file that reaches out of its folder with "../"
would break. For each file git tracks under the folder, every run of "../" is resolved from the file's own folder;
if it climbs above the app's folder, the check fails and names it.

    python3 -I .github/scripts/check-apps-self-contained.py [folder]
"""
import re
import subprocess
import sys
from pathlib import PurePosixPath

UP = re.compile(r"(?:\.\./)+|(?:\.\.\\)+")


def escapes(root: PurePosixPath, path: str, text: str) -> list[str]:
    """The "../" runs in text that climb above root from the folder of path (root/...)."""
    depth = len(PurePosixPath(path).parent.parts) - len(root.parts)  # folders below root
    found = []
    for match in UP.finditer(text):
        ups = match.group(0).count("..")
        if ups > depth:
            line = text.count("\n", 0, match.start()) + 1
            found.append(f"{path}:{line}: {ups} x '../' from depth {depth}")
    return found


def main() -> int:
    root = PurePosixPath(sys.argv[1] if len(sys.argv) > 1 else "apps/dishpatch")
    names = subprocess.run(
        ["git", "ls-files", "-z", str(root)], check=True, capture_output=True
    ).stdout.split(b"\0")
    names = [n.decode() for n in names if n]
    if not names:
        print(f"{root}: no tracked files (wrong folder?)")
        return 1
    problems = []
    for name in names:
        try:
            with open(name, encoding="utf-8") as handle:
                problems += escapes(root, name, handle.read())
        except UnicodeDecodeError:
            continue  # binary files (the favicon)
    for problem in problems:
        print(problem)
    print(f"{root}/ self-contained: {len(problems)} reference(s) outside it ({len(names)} files)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
