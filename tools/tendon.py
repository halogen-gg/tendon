"""Builds and exports a game written in Blood. FOLDER holds its package.blood, nodes.json and project/.

    python tools/tendon.py doctor                          is everything installed, and the right version?
    python tools/tendon.py build examples/hello            writes the callbacks, the library and the descriptor
    python tools/tendon.py export examples/hello --to DIR  a game that runs without the editor

Close Godot before building, and start it again afterwards. It loads a library only once.
"""

import argparse
import hashlib
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lock

REPO = Path(__file__).resolve().parent.parent
WINDOWS = sys.platform == "win32"
SYSTEM = "windows" if WINDOWS else "linux"
EXE = ".exe" if WINDOWS else ""
TOOLCHAIN = Path(os.environ.get("TENDON_TOOLCHAIN") or REPO / ".toolchain")
LOCK = lock.load()
BLOOD = TOOLCHAIN / SYSTEM / "blood" / f"blood{EXE}"
GODOT = TOOLCHAIN / "godot" / SYSTEM / LOCK["godot"][SYSTEM]["binary"]
TEMPLATE = GODOT.with_name(LOCK["godot"][SYSTEM]["template"])
LLVM = TOOLCHAIN / f"llvm-{LOCK['llvm']['version']}" / "bin"
CLANG = str(LLVM / "clang.exe") if WINDOWS else os.environ.get("BLOOD_CC") or shutil.which("clang") or "clang"

# `single` keeps a double precision Godot, whose vectors are twice as large, from loading it.
DESCRIPTOR = """[configuration]

entry_symbol = "tendon_entry"
compatibility_minimum = "4.8"
compatibility_maximum = "4.8"
reloadable = false

[libraries]

windows.x86_64.single = "res://bin/{name}.dll"
linux.x86_64.single = "res://bin/lib{name}.so"
"""

# Lets the editor import a fresh project, after `list_extensions`.
FIRST_SCAN = ("--editor", "--quit-after", "300")


def list_extensions(project):
    """Tells Godot about a fresh project's extensions, as it would write down itself. Otherwise Godot 4.8
    aborts if it quits soon after finding them, see docs/decisions/0002-gdextension.md."""
    listed = project / ".godot" / "extension_list.cfg"
    if not listed.exists():
        found = sorted(p.relative_to(project).as_posix() for p in project.rglob("*.gdextension"))
        if not found:
            return
        listed.parent.mkdir(exist_ok=True)
        listed.write_text("".join(f"res://{p}\n" for p in found), encoding="utf-8", newline="\n")


class Failed(Exception):
    pass


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def environment():
    env = dict(os.environ, BLOOD_CC=CLANG)
    if WINDOWS:
        env["PATH"] = f"{LLVM}{os.pathsep}{env['PATH']}"
    return env


def own_temp(folder):
    """Variables that make Godot put its temporary files here. While exporting, it writes the project's
    settings to a file that has the same name for every project, so two exports at once can mix them up."""
    return dict.fromkeys(("TEMP", "TMP", "TMPDIR"), str(folder))


def run(*cmd, cwd=None, env={}):
    """Runs a command. A failure ends the program with the command's own words."""
    done = subprocess.run([str(c) for c in cmd], cwd=cwd, env={**environment(), **env}, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    text = done.stdout.decode("utf-8", "replace")
    if done.returncode != 0:
        raise Failed(f"{text.strip()}\n{Path(str(cmd[0])).name} failed with exit code {done.returncode}")
    return text


def compiler():
    """Whether the installed Blood is the pinned one: `pinned version`, `missing` or `another version`.

    On Windows the file itself is pinned. On Linux its LLVM IR is, and setup-linux.sh notes which IR
    the installed file was linked from."""
    if not BLOOD.is_file():
        return "missing"
    want, found = LOCK["blood"][SYSTEM], sha256(BLOOD)
    if WINDOWS:
        ok = found == want["binary_sha256"]
    else:
        note = BLOOD.with_name("BUILT")
        ok = note.is_file() and note.read_text().split() == ["ir", want["ir_sha256"], "binary", found]
    return "pinned version" if ok else "another version"


def need(what, found, fix):
    """Another version could build something that breaks only in the game, so there is no way around this."""
    if found != "pinned version":
        raise Failed(f"{what}: {found}; run: {fix}")


def pinned(path, want):
    return "missing" if not path.is_file() else "pinned version" if sha256(path) == want else "another version"


# Doctor

def doctor():
    """Prints one line per requirement, and how to fix what is wrong."""
    problems = 0

    def report(what, ok, found, fix):
        nonlocal problems
        problems += not ok
        print(f"{'ok  ' if ok else 'BAD '}  {what:<16} {found}" + ("" if ok else f"\n      {'':<16} {fix}"))

    def pinned(what, path, want, fix):
        found = "missing" if not path.is_file() else "found" if want is None else "pinned version" if sha256(path) == want else "another version"
        report(what, found in ("found", "pinned version"), found, fix)

    machine = platform.machine().lower()
    report("system", machine in ("amd64", "x86_64") and sys.platform in ("win32", "linux"), f"{platform.system()} {machine}",
           "Tendon supports x86-64 Windows 11 and Ubuntu 24.04")
    report("Python", sys.version_info >= (3, 12), platform.python_version(), "install Python 3.12 or newer")
    setup = "pwsh tools/setup-windows.ps1" if WINDOWS else "tools/setup-linux.sh"
    report("Blood", compiler() == "pinned version", compiler(), f"run {setup}, see docs/toolchain.md")
    pinned("Blood's library", BLOOD.parent / "std-store" / "sysroot.k2", None, f"run {setup}")
    try:
        version = re.search(r"version (\d+)[\d.]*", run(CLANG, "--version"))
        report("Clang", bool(version) and int(version[1]) >= 16, version[0] if version else "unknown", "Blood needs Clang 16 or newer")
    except (OSError, Failed):
        report("Clang", False, "missing", f"run {setup}" if WINDOWS else "sudo apt install clang lld")
    pinned("Godot", GODOT, LOCK["godot"][SYSTEM]["binary_sha256"], "run python tools/setup_godot.py")
    pinned("export template", TEMPLATE, LOCK["godot"][SYSTEM]["template_sha256"], "only for export: python tools/setup_godot.py --templates")
    print("\nReady." if problems == 0 else f"\n{problems} to fix.")
    return problems


# Build

def workspace_of(folder):
    for parent in folder.parents:
        if (parent / "workspace.blood").is_file():
            return parent
    raise Failed(f"{folder} is not inside a Blood workspace")


def generator(root):
    """The `tendon` program, built again only when its source changes. It is built on its own, so it
    works even while the generated bindings don't."""
    source = sorted((root / "generator").rglob("*.blood"))
    digest = hashlib.sha256()
    for path in source:
        if path.is_file():
            digest.update(path.read_bytes().replace(b"\r\n", b"\n") + b"\0")
    tool = root / "build" / "tools" / SYSTEM / f"tendon-{digest.hexdigest()[:16]}{EXE}"
    if not tool.is_file():
        tool.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
            alone = Path(tmp).resolve() / "generator"
            shutil.copytree(root / "generator", alone, ignore=shutil.ignore_patterns(".blood"))
            run(BLOOD, "build", "tendon.main", "-o", alone / tool.name, cwd=alone)
            shutil.copy(alone / tool.name, tool)
    return tool


def package_name(folder):
    path = folder / "package.blood"
    if not path.is_file():
        raise Failed(f"no package.blood in {folder}")
    found = re.search(r'^\s*name: "([a-z][a-z0-9_]*)"', path.read_text(encoding="utf-8"), re.M)
    if not found:
        raise Failed(f"{path} has no name")
    return found[1]


def write_if_changed(path, text):
    data = text.encode()
    if not path.is_file() or path.read_bytes().replace(b"\r\n", b"\n") != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


def build(folder):
    folder = folder.resolve()
    name, root, project = package_name(folder), workspace_of(folder), folder / "project"
    need(f"the compiler at {BLOOD}", compiler(), "python tools/tendon.py doctor")
    if not (project / "project.godot").is_file():
        raise Failed(f"no Godot project at {project}")
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        tmp = Path(tmp).resolve()
        entry = tmp / "entry.blood"
        run(generator(root), "nodes", "--input", folder / "nodes.json", "--callbacks", root / "sdk" / "generated" / "callbacks.json", "--namespace", f"{name}.entry", "--output", entry, "--properties", tmp / "properties.blood")
        write_if_changed(folder / "src" / "entry.blood", entry.read_text(encoding="utf-8"))
        properties = folder / "src" / "properties.blood"
        if (tmp / "properties.blood").is_file():
            write_if_changed(properties, (tmp / "properties.blood").read_text(encoding="utf-8"))
        elif properties.is_file() and properties.read_text(encoding="utf-8").startswith("// Generated by Tendon"):
            properties.unlink()
        file = f"{name}.dll" if WINDOWS else f"lib{name}.so"
        run(BLOOD, "build", name, "--emit", "cdylib", "--lto", "thin", "-o", tmp / file, cwd=root)
        write_if_changed(project / "tendon.gdextension", DESCRIPTOR.format(name=name))
        library = project / "bin" / file
        library.parent.mkdir(exist_ok=True)
        # Next to its place first, so an interrupted copy never leaves half a library.
        fresh = library.with_name(file + ".new")
        shutil.copy(tmp / file, fresh)
        try:
            fresh.replace(library)
        except PermissionError:
            fresh.unlink()
            raise Failed(f"{library} is in use. Close Godot and the game, then build again")
    return library


# Export

def presets(template):
    return f'''[preset.0]
name="release"
platform="{'Windows Desktop' if WINDOWS else 'Linux'}"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter=""
export_path=""

[preset.0.options]
custom_template/release="{template.as_posix()}"
custom_template/debug="{template.as_posix()}"
binary_format/embed_pck=false
binary_format/architecture="x86_64"
texture_format/s3tc_bptc=true
application/modify_resources=false
'''


def godot(project, *args):
    """Godot can exit with 0 after an error, so its words count too."""
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        text = run(GODOT, "--headless", "--path", project, *args, env=own_temp(tmp))
    if re.search(r"^(SCRIPT )?ERROR:", text, re.M):
        raise Failed(f"{text.strip()}\nGodot reported an error")
    return text


def export(folder, to):
    folder, to = folder.resolve(), to.resolve()
    if to.exists() and any(to.iterdir()):
        raise Failed(f"{to} is not empty")
    for path, file, fix in ((GODOT, "binary", ""), (TEMPLATE, "template", " --templates")):
        need(path, pinned(path, LOCK["godot"][SYSTEM][f"{file}_sha256"]), f"python tools/setup_godot.py{fix}")
    library = build(folder)
    app = to / f"{package_name(folder)}{EXE}"
    # From a copy, because the presets hold paths of this machine.
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        project = Path(tmp).resolve() / "project"
        shutil.copytree(folder / "project", project, ignore=shutil.ignore_patterns(".godot"))
        (project / "export_presets.cfg").write_text(presets(TEMPLATE), encoding="utf-8")
        to.mkdir(parents=True, exist_ok=True)
        list_extensions(project)
        godot(project, *FIRST_SCAN)
        godot(project, "--export-release", "release", app)
    if not app.is_file() or not (to / library.name).is_file():
        raise Failed(f"the export is not complete, see {to}")
    return app


def main():
    parser = argparse.ArgumentParser(description="Build and export games written in Blood")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("doctor", help="check what is installed")
    for name, words in (("build", "build the library into the project"), ("export", "make a game that runs without the editor")):
        command = commands.add_parser(name, help=words)
        command.add_argument("folder", type=Path)
        if name == "export":
            command.add_argument("--to", type=Path, required=True, help="a new or empty folder")
    args = parser.parse_args()
    try:
        if args.command == "doctor":
            return 1 if doctor() else 0
        print(build(args.folder) if args.command == "build" else export(args.folder, args.to))
        return 0
    except Failed as e:
        print(f"FAIL  {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
