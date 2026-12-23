"""Reads one dotted key from toolchains.lock, e.g. `python tools/lock.py blood.version`."""

import sys
import tomllib
from pathlib import Path

LOCK = Path(__file__).resolve().parent.parent / "toolchains.lock"


def load() -> dict:
    return tomllib.loads(LOCK.read_text(encoding="utf-8"))


if __name__ == "__main__":
    value = load()
    for part in sys.argv[1].split("."):
        value = value[part]
    print(value)
