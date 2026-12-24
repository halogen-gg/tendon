"""Reads one dotted key from toolchains.lock, e.g. `python tools/lock.py blood.version`."""

import sys
import tomllib
from pathlib import Path

LOCK = Path(__file__).resolve().parent.parent / "toolchains.lock"


def load() -> dict:
    return tomllib.loads(LOCK.read_text(encoding="utf-8"))


def engines(locked) -> dict:
    """The supported Godot versions by minor version, such as `4.8`. The first one is the default."""
    return {".".join(entry["version"].split(".")[:2]).split("-")[0]: entry for name, entry in locked.items() if name.split("_")[0] == "godot"}


if __name__ == "__main__":
    value = load()
    for part in sys.argv[1].split("."):
        value = value[part]
    print(value)
