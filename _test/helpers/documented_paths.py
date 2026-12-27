#!/usr/bin/env python3
"""Report scripts that a tracked Markdown file or Brewfile names but that are not in the repository.

A path may be written from the top of the repository or from the file's own folder. A bare name
such as macos.sh may be anywhere. Paths outside the repository (~, /, $VAR, <placeholder>) are skipped.
"""

import re
import subprocess
import sys
from pathlib import Path

SCRIPT = re.compile(r"(?<![\w~$}>*./-])((?:\.{1,2}/)*[\w.-]+(?:/[\w.-]+)*\.(?:sh|bash|py|ts|bats))\b(?![\w/])")
CHECKOUT_PREFIX = "path/to/n-dotfiles/"
# Scripts of other projects.
ELSEWHERE = {
    ("_test/README.md", "./install.sh"),  # bats-core's own
    ("docs/audits/2026-10-04-performance-optimization.md", "./benchmark.sh"),  # a throwaway from that audit
}


def main() -> int:
    root = Path(sys.argv[1]).resolve()
    listing = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], stdout=subprocess.PIPE, text=True, check=True)
    tracked = [name for name in listing.stdout.split("\0") if name]
    files, names = set(tracked), {Path(name).name for name in tracked}
    missing = False
    for page in tracked:
        if not (page.endswith(".md") or Path(page).name.startswith("Brewfile")) or not (root / page).is_file():
            continue
        for number, line in enumerate((root / page).read_text(encoding="utf-8").splitlines(), 1):
            for script in SCRIPT.findall(line):
                path = script.removeprefix(CHECKOUT_PREFIX)
                places = [(start / path).resolve() for start in (root, (root / page).parent)]
                found = any(p.is_relative_to(root) and p.relative_to(root).as_posix() in files for p in places)
                if not found and not ("/" not in path and path in names) and (page, script) not in ELSEWHERE:
                    print(f"{page}:{number}: {script} does not exist")
                    missing = True
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
