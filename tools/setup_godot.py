"""Installs a pinned Godot editor into .toolchain/godot.

    python tools/setup_godot.py               the editor for this system
    python tools/setup_godot.py --templates   also the release export template (1.3 GB download)
    python tools/setup_godot.py --godot 4.7   another supported version, next to the default one

TENDON_TOOLCHAIN overrides .toolchain, as in the other setup scripts.
"""

import argparse
import hashlib
import shutil
import sys
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lock
import tendon

SYSTEM = tendon.SYSTEM
ROOT = tendon.TOOLCHAIN


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def fetch(url, entry):
    path = ROOT / "dl" / entry["archive"]
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.is_file():
        part = path.with_name(path.name + ".part")
        with urllib.request.urlopen(f"{url}/{entry['archive']}") as response, open(part, "wb") as out:
            shutil.copyfileobj(response, out, 1 << 20)
        part.replace(path)
    if sha256(path) != entry["sha256"]:
        sys.exit(f"SHA-256 mismatch: {path}")
    return zipfile.ZipFile(path)


def extract(archive, member, path):
    with archive.open(member) as source, open(path, "wb") as out:
        shutil.copyfileobj(source, out, 1 << 20)
    path.chmod(0o755)
    print(path)


def main():
    parser = argparse.ArgumentParser(description="Install the pinned Godot")
    parser.add_argument("--templates", action="store_true", help="also install the release export template")
    parser.add_argument("--godot", choices=tendon.ENGINES, default=tendon.DEFAULT.minor, help="the Godot version")
    args = parser.parse_args()
    engine = tendon.ENGINES[args.godot]
    here, url = engine.lock[SYSTEM], engine.lock["url"]
    out = engine.binary.parent
    out.mkdir(parents=True, exist_ok=True)
    with fetch(url, here) as archive:
        for member in archive.namelist():
            if "/" not in member:
                extract(archive, member, out / member)
    if sha256(out / here["binary"]) != here["binary_sha256"]:
        sys.exit("the editor is not the pinned one")
    if args.templates:
        with fetch(url, engine.lock["templates"]) as archive:
            extract(archive, f"templates/{here['template']}", out / here["template"])


if __name__ == "__main__":
    main()
