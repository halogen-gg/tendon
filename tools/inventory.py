"""Counts source lines per language and fails if anything but Blood shows up where it shouldn't.

The generator, SDK, runtime and example games have to be written in Blood. Other languages are
allowed only where listed here.
"""

import subprocess
import sys
from pathlib import Path

LANGUAGES = {
    ".blood": "Blood", ".py": "Python", ".sh": "Shell", ".ps1": "PowerShell",
    ".c": "C", ".h": "C", ".cc": "C++", ".cpp": "C++", ".cxx": "C++", ".hpp": "C++",
    ".cs": "C#", ".rs": "Rust", ".go": "Go", ".zig": "Zig", ".gd": "GDScript",
    ".js": "JavaScript", ".ts": "TypeScript", ".lua": "Lua", ".java": "Java",
}
ALLOWED = {
    "Python": ("tools/",),
    "Shell": ("tools/",),
    "PowerShell": ("tools/",),
    # tools/windows: what linking for Windows on Linux needs and Blood can't say.
    "C": ("probes/", "fixtures/", "tools/windows/"),
    # Tests the native classes from Godot's side, or is the GDScript half of a benchmark.
    "GDScript": ("probes/node/project/", "probes/nodes/project/", "probes/every/project/", "probes/plugin/project/", "probes/herd/project/", "probes/play/", "probes/swarm/project/"),
}


def scan(repo):
    # Untracked files count too, so a violation shows up before it is committed.
    listed = subprocess.run(["git", "-c", f"safe.directory={Path(repo).as_posix()}", "ls-files", "-z",
                             "--cached", "--others", "--exclude-standard"],
                            cwd=repo, capture_output=True, check=True).stdout
    lines, violations = {}, []
    for name in sorted(set(filter(None, listed.decode().split("\0")))):
        path = Path(repo, name)
        language = LANGUAGES.get(path.suffix.lower())
        if not language or not path.is_file():
            continue
        lines[language] = lines.get(language, 0) + len(path.read_bytes().splitlines())
        if language != "Blood" and not name.startswith(ALLOWED.get(language, ())):
            violations.append(f"{language} is not allowed at {name}")
    return {"lines": lines, "violations": violations}


if __name__ == "__main__":
    report = scan(Path(__file__).resolve().parent.parent)
    for language, count in sorted(report["lines"].items()):
        print(f"{language:<12} {count:6}")
    for violation in report["violations"]:
        print(f"FAIL  {violation}")
    sys.exit(bool(report["violations"]))
