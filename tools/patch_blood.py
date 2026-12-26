"""Applies Tendon's patches to a copy of the Blood source: `python tools/patch_blood.py WORKSPACE`.

Patches live in patches/blood and are applied in name order. Their hashes are pinned in toolchains.lock.
"""

import hashlib
import os
import subprocess
import sys
from pathlib import Path

import lock

PATCHES = lock.LOCK.parent / "patches" / "blood"


def main(workspace):
    pinned = lock.load()["blood"]["patches"]
    found = sorted(PATCHES.glob("*.patch"))
    if [p.name for p in found] != sorted(pinned):
        sys.exit(f"patches/blood and toolchains.lock differ: {[p.name for p in found]} and {sorted(pinned)}")
    # Without this, git finds Tendon's own repository around the workspace and skips every file.
    env = {**os.environ, "GIT_CEILING_DIRECTORIES": str(workspace.parent)}
    for path in found:
        if hashlib.sha256(path.read_bytes()).hexdigest() != pinned[path.name]:
            sys.exit(f"SHA-256 mismatch: {path}")
        # Git for Windows would otherwise give every patched file Windows line endings.
        subprocess.run(["git", "-c", "core.autocrlf=false", "apply", "--whitespace=nowarn", str(path)], cwd=workspace, env=env, check=True)
        print(f"applied {path.name}")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
