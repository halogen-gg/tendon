"""Builds and exports a game written in Blood. FOLDER holds its package.blood, nodes.json and project/.

    python tools/tendon.py doctor                          is everything installed, and the right version?
    python tools/tendon.py build examples/hello            writes the callbacks, the library and the descriptor
    python tools/tendon.py export examples/hello --to DIR  a game that runs without the editor

On Windows, `export --for linux` makes the game for Linux. On Linux, `export --for windows` makes it for Windows.

Each takes `--godot 4.7` for another supported Godot than the default one.

Close Godot before building, and start it again afterwards. It loads a library only once. With `build --reload`
an open editor loads the new build when you go back to it.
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
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lock

REPO = Path(__file__).resolve().parent.parent
WINDOWS = sys.platform == "win32"
SYSTEM = "windows" if WINDOWS else "linux"
# What a game can be exported for from here.
TARGETS = ("windows", "linux")
EXE = ".exe" if WINDOWS else ""
TOOLCHAIN = Path(os.environ.get("TENDON_TOOLCHAIN") or REPO / ".toolchain")
LOCK = lock.load()
BLOOD = TOOLCHAIN / SYSTEM / "blood" / f"blood{EXE}"
LLVM = TOOLCHAIN / f"llvm-{LOCK['llvm']['version']}" / "bin"
CLANG = str(LLVM / "clang.exe") if WINDOWS else os.environ.get("BLOOD_CC") or shutil.which("clang") or "clang"

LINUX_TARGET = "x86_64-unknown-linux-gnu"
WINDOWS_TARGET = "x86_64-pc-windows-msvc"
LINUX_LIBRARIES = TOOLCHAIN / "linux-libraries"
# Clang reads this file whenever it links for Linux.
LINUX_CONFIG = LLVM / f"{LINUX_TARGET}.cfg"
LINUX_CONFIG_TEXT = "--sysroot=<CFGDIR>/../../linux-libraries\n"

# `single` keeps a double precision Godot, whose vectors are twice as large, from loading it.
DESCRIPTOR = """[configuration]

entry_symbol = "tendon_entry"
compatibility_minimum = "{godot}"
compatibility_maximum = "{godot}"
reloadable = {reload}

[libraries]

windows.x86_64.single = "res://bin/{windows}"
linux.x86_64.single = "res://bin/{linux}"
"""


class Engine:
    """A Godot version that games can be built for."""
    def __init__(self, minor, locked, default):
        self.minor, self.lock, self.default = minor, locked, default
        folder = TOOLCHAIN / "godot" / SYSTEM if default else TOOLCHAIN / "godot" / minor / SYSTEM
        self.binary = folder / locked[SYSTEM]["binary"]
        self.template = self.template_for(SYSTEM)
        self.setup = "python tools/setup_godot.py" + ("" if default else f" --godot {minor}")

    def template_for(self, system):
        return self.binary.parent / self.lock[system]["template"]


ENGINES = {minor: Engine(minor, locked, locked is LOCK["godot"]) for minor, locked in lock.engines(LOCK).items()}
DEFAULT = next(e for e in ENGINES.values() if e.default)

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
    """Variables that make Godot put its files here. While exporting, it writes the project's settings to a
    temporary file that has the same name for every project, and every editor shares one file with the user's
    own settings, so two exports at once can get in each other's way."""
    return dict.fromkeys(("TEMP", "TMP", "TMPDIR", "APPDATA", "LOCALAPPDATA", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"), str(folder))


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


def linux_libraries():
    """Like `compiler`, for what it takes to link for Linux on Windows."""
    if not LINUX_LIBRARIES.is_dir() or not LINUX_CONFIG.is_file():
        return "missing"
    digest = hashlib.sha256()
    for path in sorted((p for p in LINUX_LIBRARIES.rglob("*") if p.is_file()), key=lambda p: p.as_posix()):
        digest.update(path.relative_to(LINUX_LIBRARIES).as_posix().encode() + b"\0" + sha256(path).encode() + b"\0")
    same = digest.hexdigest() == LOCK["linux_libraries"]["files_sha256"] and LINUX_CONFIG.read_text(encoding="utf-8") == LINUX_CONFIG_TEXT
    return "pinned version" if same else "another version"


def windows_linker():
    """The linker for Windows that comes with Clang's, or None."""
    try:
        found = run(CLANG, f"--target={WINDOWS_TARGET}", "-print-prog-name=lld-link").strip()
    except (OSError, Failed):
        return None
    return shutil.which(found)


def windows_libraries(folder):
    """Makes what it takes to link for Windows from the lists in tools/windows, which say what function is in which
    Windows library. Returns the settings that make the linker use it.

    On Windows that is only the part that would otherwise come from VCRUNTIME140.dll, which isn't part of Windows. On
    Linux it is everything, with the few things that can't be found in a library. See
    docs/decisions/0010-windows-from-linux.md."""
    source, linker = REPO / "tools" / "windows", windows_linker()
    if not linker:
        raise Failed("the linker for Windows, lld-link, is missing; run: " + ("pwsh tools/setup-windows.ps1" if WINDOWS else "sudo apt install lld"))
    folder.mkdir()
    def library(names, name):
        run(linker, "/lib", f"/def:{source / names}.def", "/machine:x64", f"/out:{folder / name}.lib")
    if WINDOWS:
        # Comes before all other libraries, so this is where the linker finds them. It takes two libraries with the same
        # file name for one, and C code may need more from Microsoft's vcruntime.lib.
        library("vcruntime", "tendon_vcruntime")
        return {"LINK": f'"{folder / "tendon_vcruntime.lib"}" {os.environ.get("LINK", "")}'.strip()}
    for path in sorted(source.glob("*.def")):
        library(path.stem, path.stem)
    run(CLANG, f"--target={WINDOWS_TARGET}", "-std=c11", "-O2", "-ffreestanding", "-fno-builtin", "-Wall", "-Wextra", "-Werror",
        "-c", source / "start.c", "-o", folder / "start.o")
    run(linker, "/lib", f"/out:{folder / 'msvcrt.lib'}", folder / "start.o", folder / "ntdll.lib")
    # Blood asks for these too, but everything is in the others.
    for name in ("oldnames", "legacy_stdio_definitions"):
        (folder / f"{name}.lib").write_bytes(b"!<arch>\n")
    return {"LIB": str(folder)}


def need(what, found, fix):
    """Another version could build something that breaks only in the game, so there is no way around this."""
    if found != "pinned version":
        raise Failed(f"{what}: {found}; run: {fix}")


def pinned(path, want):
    return "missing" if not path.is_file() else "pinned version" if sha256(path) == want else "another version"


# Doctor

def doctor(engine, system=SYSTEM):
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
    pinned(f"Godot {engine.minor}", engine.binary, engine.lock[SYSTEM]["binary_sha256"], f"run {engine.setup}")
    pinned("export template", engine.template, engine.lock[SYSTEM]["template_sha256"], f"only for export: {engine.setup} --templates")
    if system != SYSTEM:
        fix = f"{engine.setup} --for {system}"
        pinned(f"{system.capitalize()} template", engine.template_for(system), engine.lock[system]["template_sha256"], fix)
        if system == "linux":
            report("Linux libraries", linux_libraries() == "pinned version", linux_libraries(), fix)
        else:
            report("Windows linker", bool(windows_linker()), "found" if windows_linker() else "missing", "sudo apt install lld")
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
            # Blood would keep a store for this copy forever.
            run(BLOOD, "build", "tendon.main", "-o", alone / tool.name, cwd=alone, env={"BLOOD_DB": str(alone.with_name("store"))})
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
        # Whole or not at all, because an open editor may read it. On Windows that also keeps the file from being
        # replaced for a moment.
        fresh = path.with_name(f"{path.name}~")
        fresh.write_bytes(data)
        for wait in (0.05,) * 60 + (0,):
            try:
                fresh.replace(path)
                break
            except PermissionError:
                if not wait:
                    fresh.unlink()
                    raise
                time.sleep(wait)


def same_files(source, target, skip):
    """Makes `target` a copy of `source`, but leaves files alone that are the same, so Blood can reuse its work."""
    names = {p.name for p in source.iterdir() if not skip(p)}
    target.mkdir(parents=True, exist_ok=True)
    for path in target.iterdir():
        if path.name != ".blood" and path.name not in names:
            shutil.rmtree(path) if path.is_dir() else path.unlink()
    for name in names:
        if (source / name).is_dir():
            same_files(source / name, target / name, skip)
        elif not (target / name).is_file() or (target / name).read_bytes() != (source / name).read_bytes():
            shutil.copy(source / name, target / name)


def dump_api(engine, to):
    """Godot's description of its own API, which has to be the pinned one."""
    need(f"Godot {engine.minor}", pinned(engine.binary, engine.lock[SYSTEM]["binary_sha256"]), engine.setup)
    for words in (("--dump-extension-api", "--dump-gdextension-interface"), ("--dump-gdextension-interface-json",)):
        run(engine.binary, "--headless", *words, "--quit", cwd=to)
    for name, want in engine.lock["dumps"].items():
        if sha256(to / name) != want:
            raise Failed(f"Godot {engine.minor} wrote another {name} than the pinned one")


def workspace_for(root, engine):
    """The workspace to build in. The one at `root` has the bindings for the default Godot. For another
    version this is a copy in build/, with bindings made for it."""
    if engine.default:
        return root
    copy = root / "build" / f"godot-{engine.minor}"
    members = re.findall(r'"([^"]+)"', re.search(r"members: \[(.*?)\]", (root / "workspace.blood").read_text(encoding="utf-8"), re.S)[1])
    bindings = {"sdk": root / "sdk" / "generated", "layout": root / "probes" / "layout" / "generated"}
    def skip(path):
        # Godot projects can be large, and Blood doesn't read them.
        return path.name == ".blood" or path in bindings.values() or (path / "project.godot").is_file()
    for member in members:
        same_files(root / member, copy / member, skip)
    write_if_changed(copy / "workspace.blood", (root / "workspace.blood").read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        tmp = Path(tmp).resolve()
        dump_api(engine, tmp)
        run(generator(root), "generate", "--api", tmp / "extension_api.json", "--interface", tmp / "gdextension_interface.json",
            "--engine", engine.lock["version"], "--output", tmp / "sdk", "--layout", tmp / "layout")
        for made, place in bindings.items():
            if place.parent.relative_to(root).as_posix() in members:
                same_files(tmp / made, copy / place.relative_to(root), lambda _: False)
    return copy


def library_files(name):
    return {"windows": f"{name}.dll", "linux": f"lib{name}.so"}


def describe(name, engine, file=None):
    """The descriptor. With `file` as this system's library, an open editor loads new builds."""
    files = library_files(name)
    if file:
        files[SYSTEM] = file
    return DESCRIPTOR.format(godot=engine.minor, reload="true" if file else "false", **files)


def reloads(project):
    descriptor = project / "tendon.gdextension"
    return descriptor.is_file() and "reloadable = true" in descriptor.read_text(encoding="utf-8")


def install(library, project, name, engine, reload):
    """Puts a new library into the project. A Blood library stays loaded until the editor closes, and Windows and
    Linux hand that one out again for the same path. So for a reload each build gets a name of its own, and
    the descriptor says which one it is. See docs/decisions/0007-reload.md."""
    folder, descriptor = project / "bin", project / "tendon.gdextension"
    folder.mkdir(exist_ok=True)
    plain = Path(library_files(name)[SYSTEM])
    ours = re.compile(rf"{re.escape(plain.stem)}-r\d+{re.escape(plain.suffix)}")
    before, already = descriptor.read_text(encoding="utf-8") if descriptor.is_file() else "", reloads(project)
    if reload:
        now = next((f for f in folder.iterdir() if ours.fullmatch(f.name) and before == describe(name, engine, f.name)), None)
        if now and sha256(now) == sha256(library):
            return now
        file = f"{plain.stem}-r{time.time_ns() // 1_000_000}{plain.suffix}"
    else:
        file = plain.name
    target = folder / file
    # Next to its place first, so an interrupted copy never leaves half a library.
    fresh = target.with_name(file + ".new")
    shutil.copy(library, fresh)
    try:
        fresh.replace(target)
    except PermissionError:
        fresh.unlink()
        raise Failed(f"{target} is in use. Close Godot and the game, then build again")
    write_if_changed(descriptor, describe(name, engine, file if reload else None))
    for old in folder.iterdir():
        if old != target and ours.fullmatch(old.name.removeprefix("~")):
            try:
                old.unlink()
            except PermissionError:
                pass  # An editor or a game has it open. The next build tries again.
    if reload and not already:
        print("If the editor is open, restart it once. After that it loads each build made with --reload.", file=sys.stderr)
    return target


def build(folder, engine=DEFAULT, reload=False, into=None, system=SYSTEM):
    """With another `system`, only that system's library is made, and put into the project `into`."""
    folder = folder.resolve()
    name, root, project = package_name(folder), workspace_of(folder), folder / "project"
    need(f"the compiler at {BLOOD}", compiler(), "python tools/tendon.py doctor")
    if not (project / "project.godot").is_file():
        raise Failed(f"no Godot project at {project}")
    workspace = workspace_for(root, engine)
    source = workspace / folder.relative_to(root)
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        tmp = Path(tmp).resolve()
        entry = tmp / "entry.blood"
        run(generator(root), "nodes", "--input", folder / "nodes.json", "--callbacks", workspace / "sdk" / "generated" / "callbacks.json", "--namespace", f"{name}.entry", "--output", entry, "--properties", tmp / "properties.blood")
        write_if_changed(source / "src" / "entry.blood", entry.read_text(encoding="utf-8"))
        properties = source / "src" / "properties.blood"
        if (tmp / "properties.blood").is_file():
            write_if_changed(properties, (tmp / "properties.blood").read_text(encoding="utf-8"))
        elif properties.is_file() and properties.read_text(encoding="utf-8").startswith("// Generated by Tendon"):
            properties.unlink()
        file = library_files(name)[system]
        target = () if system == SYSTEM else ("--target", LINUX_TARGET if system == "linux" else WINDOWS_TARGET)
        settings = windows_libraries(tmp / "windows-libraries") if system == "windows" else {}
        run(BLOOD, "build", name, "--emit", "cdylib", "--lto", "thin", *target, "-o", tmp / file, cwd=workspace, env=settings)
        if system != SYSTEM:
            (into / "bin").mkdir(exist_ok=True)
            return Path(shutil.copy(tmp / file, into / "bin" / file))
        return install(tmp / file, into or project, name, engine, reload)


# Export

def presets(template, system=SYSTEM):
    return f'''[preset.0]
name="release"
platform="{'Windows Desktop' if system == 'windows' else 'Linux'}"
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


def godot(project, *args, engine=DEFAULT):
    """Godot can exit with 0 after an error, so its words count too."""
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        text = run(engine.binary, "--headless", "--path", project, *args, env=own_temp(tmp))
    if re.search(r"^(SCRIPT )?ERROR:", text, re.M):
        raise Failed(f"{text.strip()}\nGodot reported an error")
    return text


def export(folder, to, engine=DEFAULT, system=SYSTEM):
    folder, to = folder.resolve(), to.resolve()
    if to.exists() and any(to.iterdir()):
        raise Failed(f"{to} is not empty")
    for path, file, fix in ((engine.binary, "binary", ""), (engine.template, "template", " --templates")):
        need(path, pinned(path, engine.lock[SYSTEM][f"{file}_sha256"]), engine.setup + fix)
    template = engine.template_for(system)
    if system != SYSTEM:
        fix = f"{engine.setup} --for {system}"
        need(template, pinned(template, engine.lock[system]["template_sha256"]), fix)
        if system == "linux":
            need("the libraries to link for Linux", linux_libraries(), fix)
    # An editor that loads new builds would load this one too, and none after it.
    leave = reloads(folder / "project")
    library = None if leave else build(folder, engine)
    app = to / f"{package_name(folder)}{'.exe' if system == 'windows' else ''}"
    # From a copy, because the presets hold paths of this machine.
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        project = Path(tmp).resolve() / "project"
        shutil.copytree(folder / "project", project, ignore=shutil.ignore_patterns(".godot", "~*"))
        if leave:
            library = build(folder, engine, into=project)
        if system != SYSTEM:
            # The editor above needs its own library too, to know the classes.
            library = build(folder, engine, into=project, system=system)
        (project / "export_presets.cfg").write_text(presets(template, system), encoding="utf-8")
        to.mkdir(parents=True, exist_ok=True)
        list_extensions(project)
        godot(project, *FIRST_SCAN, engine=engine)
        godot(project, "--export-release", "release", app, engine=engine)
    if not app.is_file() or not (to / library.name).is_file():
        raise Failed(f"the export is not complete, see {to}")
    return app


def main():
    parser = argparse.ArgumentParser(description="Build and export games written in Blood")
    commands = parser.add_subparsers(dest="command", required=True)
    for name, words in (("doctor", "check what is installed"), ("build", "build the library into the project"), ("export", "make a game that runs without the editor")):
        command = commands.add_parser(name, help=words)
        command.add_argument("--godot", choices=ENGINES, default=DEFAULT.minor, help="the Godot version")
        if name != "doctor":
            command.add_argument("folder", type=Path)
        if name == "build":
            command.add_argument("--reload", action="store_true", help="an open editor loads this build and later ones without a restart")
        if name == "export":
            command.add_argument("--to", type=Path, required=True, help="a new or empty folder")
        if name != "build":
            command.add_argument("--for", dest="system", choices=TARGETS, default=SYSTEM, help="the system the game runs on")
    args = parser.parse_args()
    engine = ENGINES[args.godot]
    try:
        if args.command == "doctor":
            return 1 if doctor(engine, args.system) else 0
        print(build(args.folder, engine, args.reload) if args.command == "build" else export(args.folder, args.to, engine, args.system))
        return 0
    except Failed as e:
        print(f"FAIL  {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
