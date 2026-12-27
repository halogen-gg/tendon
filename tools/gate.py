"""Tendon's verification gate.

    python tools/gate.py --quick              checks for this machine only
    python tools/gate.py --phase P3           full phase gate, also needs evidence from both systems
    python tools/gate.py --phase P3 --record  same, and saves this machine's result as evidence

    python tools/gate.py --only nodes         only the groups with these steps, while working on something

Exits 0 only if every required step ran and passed. Logs go to build/gate/<system>/.
"""

import argparse
import concurrent.futures
import contextlib
import copy
import ctypes
import ctypes
import datetime
import fnmatch
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fuzz
import inventory
import lock
import release
import tendon

REPO = Path(__file__).resolve().parent.parent
WINDOWS = sys.platform == "win32"
SYSTEM = "windows" if WINDOWS else "linux"
SYSTEMS = ("linux", "windows")
EVIDENCE = REPO / "docs" / "evidence"
TOOLCHAIN = Path(os.environ.get("TENDON_TOOLCHAIN") or REPO / ".toolchain")
LOCK = lock.load()

# What gets copied to a clean directory and built there.
SOURCES = ("workspace.blood", "generator", "sdk", "runtime", "probes", "examples", "fixtures")
# Left behind by Blood, Python and Godot, so neither copied nor hashed.
BUILT = (".blood", "__pycache__", ".godot", "bin", "*.uid")
NODE_CHECKS = 130
# What tools/fuzz.py and probes/nodes/project/fuzz.gd start from.
FUZZ_SEEDS = (1, 2, 3)
GENERATOR_SEEDS = 1000
CALLBACK_CHECKS = 77
RESOURCE_CHECKS = 38
JOB_CHECKS = 36
ANYWHERE_CHECKS = 61
FAMILY_CHECKS = 78
HERD_CHECKS = 308
MIN_TESTS = 25
LEVELS = ("core", "servers", "scene", "editor")
LAUNCHES = 20
BENCHMARK = "1.9.0"
# Blood links libraries this way by default on Linux, but without LTO on Windows, where calls get slower.
LTO = ("--lto", "thin")
# A guarded callback keeps a jump buffer on its stack: 200 bytes with glibc. Blood brings its own on Windows,
# so there the limit is only known to be smaller than that and larger than what a simple callback needs.
GUARD_FRAME = 0x80 if WINDOWS else 200
# What Blood compiles with. Any C we compare against gets the same.
C_FLAGS = ("-O3", "-march=x86-64-v3", "-ffp-contract=off")
SWARM = ("sdk", "blood", "c", "unchecked", "gdscript")
# Packages whose callbacks `tendon nodes` writes: name, namespace, folder.
# What probes/plugin has to note while the editor scans, shows a scene and exports.
PLUGIN_NOTES = frozenset((
    "exporter begin_customize_resources", "exporter begin_customize_scenes", "exporter customize_resource", "exporter customize_scene", "exporter end_customize_resources", "exporter end_customize_scenes",
    "exporter export_begin true false", "exporter export_end true", "exporter get_customization_configuration_hash", "exporter get_export_features", "exporter get_export_options", "exporter get_name",
    "exporter supports_platform", "importer get_import_options", "importer import Hello true", "inspector can_handle", "inspector parse_begin", "inspector parse_category", "inspector parse_end",
    "inspector parse_group", "inspector parse_property", "plugin edit Node2D", "plugin enter_tree", "plugin exit_tree", "plugin get_plugin_name", "plugin get_window_layout", "plugin handles",
    "plugin has_main_screen", "plugin make_visible true", "plugin process", "plugin set_window_layout"))
NODE_LISTS = (("nodes", "nodes.entry", "probes/nodes"), ("plugin", "plugin.entry", "probes/plugin"), ("crowd", "crowd.entry", "probes/crowd"), ("herd", "herd.entry", "probes/herd"), ("hello", "hello.entry", "examples/hello"), ("sparks", "sparks.entry", "examples/sparks"),
              ("lanterns", "lanterns.entry", "examples/lanterns"),
              ("switchboard", "switchboard.entry", "examples/switchboard"), ("starlings", "starlings.entry", "examples/starlings"))
# Where Windows starts the games it made for Linux.
WSL = os.environ.get("TENDON_WSL", "Ubuntu-24.04")
# With files of its own for user://, which are gone afterwards.
# Where the compiler is on that Linux, as a shell command.
WSL_SETUP = os.environ.get("TENDON_WSL_SETUP", "export TENDON_TOOLCHAIN=~/tendon-toolchain")
GAMES_ON_LINUX = WSL_SETUP + '; exec python3 tools/gate.py --only "*for Windows" --games "$(wslpath -u "$1")"'
ON_LINUX = 'd=$(mktemp -d); XDG_DATA_HOME=$d XDG_CONFIG_HOME=$d XDG_CACHE_HOME=$d "$@"; code=$?; rm -rf "$d"; exit $code'
SMOKE_OUTPUT = "tendon smoke: ok 4, too big 101, len 3, pairs [10, 20, 30, 40]\n"


class Failed(Exception):
    pass


def require(ok, message):
    if not ok:
        raise Failed(message)


def only_windows(library):
    """Whether a Windows library does without the Visual C++ Redistributable."""
    return b"VCRUNTIME" not in library.read_bytes().upper()


def left_behind(text):
    """Whether something of ours leaked. In the 4.8 and 4.7 we use, Godot loses an object of its own for each load
    inside another one on a loading thread, also with a loader in GDScript. Only `--verbose` tells what leaked."""
    lost = [line.strip() for line in text.splitlines() if line.startswith("Leaked instance:")]
    godots = lost and all(re.fullmatch(r"Leaked instance: RefCounted:\d+ - Reference count: 0", line) for line in lost)
    return "never freed" in text or ("leaked" in text and not godots)


def around_mistakes(text):
    """The output of a scene that makes mistakes on purpose at the end, before and after it says so. It has to say so
    in both streams, since `text` is all of stdout and then all of stderr, where Godot writes its errors."""
    parts = re.split(r"mistakes start\r?\n", text)
    require(len(parts) == 3, "the scene didn't say in both streams where its mistakes start")
    return parts[0] + parts[1], parts[2]


def fine_at_first(text):
    return "ERROR" not in around_mistakes(text)[0]


def only_trapped(text, name):
    """Whether nothing went wrong but `name`, and that only after the mistakes started. Without a name, nothing at all."""
    if not name:
        return "ERROR" not in text
    errors = [line for line in around_mistakes(text)[1].splitlines() if "ERROR" in line]
    return fine_at_first(text) and errors != [] and all(f"{name}#" in line or f"{name} " in line for line in errors)


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def source_hash():
    """Hash of everything the gate builds, with line endings normalized."""
    files = []
    for name in SOURCES + ("tools", "toolchains.lock"):
        path = REPO / name
        files += [path] if path.is_file() else path.rglob("*")
    digest = hashlib.sha256()
    # Windows would sort paths without regard to case.
    for path in sorted((p for p in files if p.is_file()), key=lambda p: p.as_posix()):
        if any(fnmatch.fnmatch(part, pattern) for part in path.relative_to(REPO).parts for pattern in BUILT):
            continue
        digest.update(path.relative_to(REPO).as_posix().encode() + b"\0")
        digest.update(path.read_bytes().replace(b"\r\n", b"\n") + b"\0")
    return digest.hexdigest()


def free_memory():
    """How much memory other programs leave, in GB."""
    if not WINDOWS:
        return int(re.search(r"^MemAvailable:\s+(\d+) kB", Path("/proc/meminfo").read_text(), re.M)[1]) / 2**20
    status = (ctypes.c_uint64 * 8)(64)  # MEMORYSTATUSEX: its size, the total and what is free
    require(ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)), "could not read the size of the memory")
    return status[2] / 2**30


# The largest build, probes/nodes, asks Windows for 11 GB and uses about 9. Checking everything takes as much, probes/herd 3, the others about 1.
# Two of the largest at once left 0.1 of 32 GB free, and one after the other is as fast. What is free now counts, as somebody may be using the computer.
FREE = free_memory()
BUILDS = threading.BoundedSemaphore(max(1, int(FREE // 5)))
LARGEST = threading.Lock()


class Room:
    """Lets commands run at the same time, but on a small machine the largest build only alone. Together with a few
    Godots it doesn't fit in 6 GB, and then everything stands still for minutes."""

    def __init__(self, small):
        self.small, self.changed, self.running, self.alone = small, threading.Condition(), 0, False

    @contextlib.contextmanager
    def take(self, largest):
        largest = largest and self.small
        with self.changed:
            # Whoever waits to be alone comes before new ones.
            self.changed.wait_for(lambda: not self.alone)
            if largest:
                self.alone = True
                self.changed.wait_for(lambda: self.running == 0)
            else:
                self.running += 1
        try:
            yield
        finally:
            with self.changed:
                if largest:
                    self.alone = False
                else:
                    self.running -= 1
                self.changed.notify_all()


ROOM = Room(FREE < 12)


class Gate:
    def __init__(self, work, logs="gate", games=None):
        self.work, self.games = work, games
        self.building = threading.Lock()
        self.logs = REPO / "build" / logs / SYSTEM
        shutil.rmtree(self.logs, ignore_errors=True)
        self.logs.mkdir(parents=True)
        self.results = []
        self.facts = {}
        self.blood = TOOLCHAIN / SYSTEM / "blood" / ("blood.exe" if WINDOWS else "blood")
        self.env = dict(os.environ)
        for name in ("BLOOD_DB", "BLOOD_STD_STORE"):
            self.env.pop(name, None)
        # On its own, Blood keeps a store for every folder it built in, and never deletes one. It has to be outside of them.
        self.env["BLOOD_CACHE_DIR"] = str(work.with_name("cache"))
        # Never accept a cached test verdict as proof that a test ran.
        self.env["BLOOD_NO_VERDICT_CACHE"] = "1"
        if WINDOWS:
            llvm = TOOLCHAIN / f"llvm-{LOCK['llvm']['version']}" / "bin"
            self.clang = str(llvm / "clang.exe")
            self.env["PATH"] = f"{llvm}{os.pathsep}{self.env['PATH']}"
            self.env["BLOOD_CC"] = self.clang
        else:
            self.clang = os.environ.get("BLOOD_CC") or shutil.which("clang") or "clang"
        # What `tendon.py` links a game with.
        self.libraries = {}
        self.engine = tendon.DEFAULT
        self.api = work / "api"
        self.project = work / "probes" / "node" / "project"

    def on(self, minor):
        """The same gate with another Godot. The steps in it work as they do with the default one."""
        engine = tendon.ENGINES[minor]
        if engine is self.engine:
            return self
        twin = copy.copy(self)
        twin.engine = engine
        twin.api = self.work / f"api-{minor}"
        twin.logs = self.logs / minor
        twin.logs.mkdir(exist_ok=True)
        return twin

    def use_sources(self, work):
        """Works in a copy of the sources of its own. For another Godot than the default one, with bindings
        and descriptors for that."""
        self.building = threading.Lock()
        self.project = work / "probes" / "node" / "project"
        copy_sources(work)
        if not self.engine.default:
            shutil.copytree(self.bindings(), work, dirs_exist_ok=True)
            for path in work.rglob("*.gdextension"):
                text = path.read_text(encoding="utf-8")
                path.write_text(text.replace(f'"{tendon.DEFAULT.minor}"', f'"{self.engine.minor}"'), encoding="utf-8", newline="\n")
        self.work = work

    def bindings(self):
        return self.api.with_name(f"bindings-{self.engine.minor}")

    def fact(self, name):
        return name if self.engine.default else f"{name}_{self.engine.minor}"

    def step(self, name, body):
        start = time.monotonic()
        try:
            detail, ok = body() or "", True
        except (Failed, OSError, subprocess.TimeoutExpired) as e:
            detail, ok = str(e), False
        seconds = round(time.monotonic() - start, 2)
        self.results.append({"step": name, "ok": ok, "seconds": seconds, "detail": detail})
        print(f"{'PASS' if ok else 'FAIL'}  {name:<20} {seconds:6.2f}s  {detail}", flush=True)
        return ok

    def run(self, log, *cmd, cwd=None, timeout=300, env={}, during_builds=False):
        """Runs a command and logs it. The caller judges the exit code. With `during_builds`, the largest build doesn't
        wait for it to end, for an editor that is itself waiting for that build."""
        cmd = [str(c) for c in cmd]
        builds = {"build", "export", "test", "check"} & set(cmd[1:3]) and (cmd[0] == str(self.blood) or cmd[1].endswith("tendon.py"))
        largest = builds and (cmd[1] == "check" or any(Path(c).name == "nodes" for c in cmd[1:]))
        # The time limit starts when it's this one's turn.
        with LARGEST if largest else contextlib.nullcontext(), BUILDS if builds else contextlib.nullcontext(), contextlib.nullcontext() if during_builds else ROOM.take(largest):
            done = subprocess.run(cmd, cwd=cwd or self.work, env={**self.env, **env}, timeout=timeout,
                                  stdin=subprocess.DEVNULL, capture_output=True)
        out = done.stdout.decode("utf-8", "replace")
        err = done.stderr.decode("utf-8", "replace")
        with open(self.logs / f"{log}.log", "a", encoding="utf-8", newline="\n") as f:
            f.write(f"$ {' '.join(cmd)}\n--- stdout\n{out}--- stderr\n{err}--- exit {done.returncode}\n\n")
        return done.returncode, out, err

    def ok(self, log, *cmd, **kw):
        code, out, err = self.run(log, *cmd, **kw)
        tail = (err or out).strip().splitlines()[-1:] or [""]
        require(code == 0, f"exit {code}: {tail[0]} (see {log}.log)")
        return out, err

    # Steps

    def toolchain(self):
        require(self.blood.is_file(), f"no compiler at {self.blood}; run tools/setup-{SYSTEM}")
        out, _ = self.ok("toolchain", self.blood, "--version")
        self.facts["blood"] = out.strip()
        require(re.match(rf"blood {re.escape(LOCK['blood']['version'])}\s", out), f"wrong compiler: {out.strip()}")
        self.facts["blood_sha256"] = sha256(self.blood)
        require(tendon.compiler() == "pinned version", f"compiler {self.facts['blood_sha256']} is not the pinned one")
        store = self.blood.parent / "std-store" / "sysroot.k2"
        require(store.is_file(), f"missing standard library store: {store}")
        out, _ = self.ok("toolchain", self.clang, "--version")
        self.facts["clang"] = out.splitlines()[0]
        major = int(re.search(r"version (\d+)", out).group(1))
        require(major >= 16, f"Blood needs Clang 16+, found {major}")
        if WINDOWS:
            self.libraries.update(tendon.windows_libraries(self.work.with_name("windows-libraries")))
        return self.facts["blood"]

    def check(self):
        self.ok("check", self.blood, "check")

    def test(self):
        out, err = self.ok("test", self.blood, "test")
        counts = {k: int(v) for k, v in re.findall(r"\b(executed|passed|failed|skipped|refused)=(\d+)", out + err)}
        require(len(counts) == 5, "could not read the test summary")
        require(counts["passed"] == counts["executed"] >= MIN_TESTS, f"expected at least {MIN_TESTS} passes: {counts}")
        require(counts["failed"] == counts["skipped"] == counts["refused"] == 0, f"not all tests ran: {counts}")
        return f"{counts['passed']} passed"

    def lint(self):
        self.ok("lint", self.blood, "lint")

    def failing_test(self):
        code, out, err = self.run("failing-test", self.blood, "test", cwd=self.work / "fixtures" / "failing")
        text = out + err
        require(code != 0, "a failing test was reported as success")
        require("executed=1" in text and "failed=1" in text and "assert failed" in text,
                f"fixture failed for the wrong reason (exit {code})")
        return f"noticed, exit {code}"

    def executable(self):
        exe = self.work / ("smoke.exe" if WINDOWS else "smoke")
        self.ok("executable", self.blood, "build", "smoke.main", "-o", exe)
        magic = exe.read_bytes()[:4]
        require(magic[:2] == b"MZ" if WINDOWS else magic == b"\x7fELF", f"not a native executable: {magic}")
        out, _ = self.ok("executable", exe)
        require(out == SMOKE_OUTPUT, f"unexpected output: {out!r}")
        return "output matches"

    def c_abi(self):
        lib = self.work / ("abi_probe.dll" if WINDOWS else "libabi_probe.so")
        driver = self.work / ("driver.exe" if WINDOWS else "driver")
        self.ok("c-abi", self.blood, "build", "abi_probe", "--emit", "cdylib",
                "--emit-header", self.work / "abi_probe.h", "-o", lib)
        link = [lib.with_suffix(".lib"), "-fms-runtime-lib=dll"] if WINDOWS else [lib, f"-Wl,-rpath,{self.work}"]
        self.ok("c-abi", self.clang, "-std=c11", "-Wall", "-Wextra", "-Werror", f"-I{self.work}",
                self.work / "probes" / "abi" / "driver.c", *link, "-o", driver)
        if WINDOWS:
            # C code next to Blood still links, and can use what only Microsoft's libraries have.
            self.ok("c-abi", self.clang, "-std=c11", f"-I{self.work}", "-shared", "-fuse-ld=lld", self.work / "probes" / "abi" / "driver.c",
                    *link, "-o", self.work / "c_in_game.dll", env=self.libraries)
        out, _ = self.ok("c-abi", driver)
        passed = out.count("PASS ")
        require(passed == 7 and "FAIL" not in out, f"expected 7 checks to pass, got {passed}")
        return f"{passed} checks from C"

    # Steps added in P0

    def blood_library(self, package, folder, header=True):
        """Builds a package as a shared library in `folder`, and returns its path."""
        folder.mkdir(parents=True, exist_ok=True)
        lib = folder / (f"{package}.dll" if WINDOWS else f"lib{package}.so")
        extra = ["--emit-header", folder / f"{package}.h"] if header else []
        # A second build in the same folder would make Blood give up on the first.
        with self.building:
            self.ok(package, self.blood, "build", package, "--emit", "cdylib", *LTO, *extra, "-o", lib, env=self.libraries)
        require(not self.libraries or only_windows(lib), f"{lib.name} needs a library that isn't part of Windows")
        return lib

    def guarded(self, lib, name):
        """Whether an exported callback has a trap boundary, going by the room it makes for a jump buffer."""
        tool = Path(self.clang).parent / "llvm-objdump.exe" if WINDOWS else (
            shutil.which("llvm-objdump") or shutil.which("llvm-objdump-18") or "objdump")
        out, _ = self.ok("harness", tool, "-d", "--no-show-raw-insn", lib)
        require(f"<{name}>:" in out, f"{name} is not in the disassembly")
        start = out.split(f"<{name}>:", 1)[1].splitlines()[1:20]
        frames = [int(m[1], 16) for m in (re.search(r"\bsubq?\s+\$0x([0-9a-f]+),\s*%rsp", line) for line in start) if m]
        return max(frames, default=0) >= GUARD_FRAME

    def cc(self, log, *args):
        return self.ok(log, self.clang, "-std=c11", "-Wall", "-Wextra", "-Werror", f"-I{self.api}", *args)

    def play(self, log, *args, project=None, timeout=90, **kw):
        """Runs the project without a window. Godot can exit 0 after failing to load an extension, so
        the whole load and unload sequence has to be in the output too."""
        project = project or self.project
        tendon.list_extensions(project)
        with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
            code, out, err = self.run(log, self.engine.binary, "--headless", "--path", project, *args, timeout=timeout, env=tendon.own_temp(tmp), **kw)
        text = out + err
        require("tmpproject.binary" not in text, f"another export got in the way (see {log}.log)")
        require(code == 0, f"Godot exited with {code} (see {log}.log)")
        require("dynamic library not found" not in text and "Error loading extension" not in text, "extension not loaded")
        return text

    def lifecycle(self, text, levels=LEVELS):
        found = re.findall(r"tendon: (initialize|deinitialize) (\w+)", text)
        want = [("initialize", n) for n in levels] + [("deinitialize", n) for n in reversed(levels)]
        require(found == want, f"unexpected start and stop order: {found}")

    def checks(self, text, count):
        require(f"done: {count} checks, 0 failures" in text and text.count("PASS ") == count, f"expected {count} passes")

    def godot_editor(self):
        engine = self.engine
        for path, file in ((engine.binary, "binary"), (engine.template, "template")):
            require(tendon.pinned(path, engine.lock[SYSTEM][f"{file}_sha256"]) == "pinned version", f"not the pinned file, or none: {path}; run {engine.setup} --templates")
        self.facts[self.fact("godot_sha256")] = engine.lock[SYSTEM]["binary_sha256"]
        out, _ = self.ok("godot", engine.binary, "--version")
        self.facts[self.fact("godot")] = out.strip()
        want = f"{engine.lock['version'].replace('-', '.')}.official.{engine.lock['commit'][:9]}"
        require(out.strip() == want, f"wrong Godot: {out.strip()}")
        return want

    def api_dumps(self):
        self.api.mkdir()
        try:
            tendon.dump_api(self.engine, self.api)
        except tendon.Failed as e:
            raise Failed(str(e))
        return f"{len(self.engine.lock['dumps'])} files match"

    def older_bindings(self):
        """What `tendon.py --godot` makes for this Godot. It isn't committed, so there is nothing to compare with."""
        try:
            tool = tendon.generator(REPO)
        except tendon.Failed as e:
            raise Failed(str(e))
        made = self.generated(tool, self.bindings(), self.bindings().with_name(f"again-{self.engine.minor}"))
        return self.accounted(made)

    def generated(self, tool, *folders):
        """Runs the generator once per folder. The results have to be the same."""
        made = []
        for out in folders:
            self.ok("generate", tool, "generate", "--api", self.api / "extension_api.json",
                    "--interface", self.api / "gdextension_interface.json", "--engine", self.engine.lock["version"],
                    "--output", out / "sdk" / "generated", "--layout", out / "probes" / "layout" / "generated")
            made.append({p.relative_to(out).as_posix(): p.read_bytes() for p in out.rglob("*") if p.is_file()})
        require(len(made[0]) == 7 and all(m == made[0] for m in made), "two runs differ")
        return made[0]

    def accounted(self, made):
        """Every method of the dump is bound or listed. Counted here from the dump, so a method the generator
        drops silently shows up."""
        dump = json.loads((self.api / "extension_api.json").read_text(encoding="utf-8"))
        manifest = json.loads(made["sdk/generated/manifest.json"])
        wanted = sorted(f"{c['name']}.{m['name']}" for c in dump["classes"] for m in c.get("methods", []))
        # Our own ways to call `Object.set`, one for each kind of packed array.
        setter = rb"pub fn Object\.set_packed_(\w+)_array\(.*?\n}\n"
        api = made["sdk/generated/api.blood"]
        kinds = sorted(c["name"][6:-5].lower() for c in dump["builtin_classes"] if c["name"].startswith("Packed"))
        require(sorted(k.decode() for k in re.findall(setter, api, re.S)) == kinds, "a packed array has no setter, or more than one")
        # And three for `Object.get`.
        getter = rb"pub fn Object\.property_(len|item|entry)\(.*?\n}\n"
        require(re.findall(getter, api, re.S) == [b"len", b"item", b"entry"], "the ways to read a part of a list have changed")
        calls = re.findall(rb'Godot\.call(?:_on|_static|_many|_container)?\(\d+, c"(\w+)", c"(\w+)", ', re.sub(getter, b"", re.sub(setter, b"", api, flags=re.S), flags=re.S))
        bound = [f"{c.decode()}.{m.decode()}" for c, m in calls]
        skipped = [name for names in manifest["unsupported"].values() for name in names]
        require(sorted(bound + skipped + manifest["callbacks"]) == wanted, "some methods are neither bound nor listed as unsupported")
        require(manifest["typed"]["methods"] == len(bound), "the manifest counts methods wrongly")
        return f"{len(bound)} methods bound, {len(manifest['callbacks'])} overridable, {len(skipped)} listed as unsupported"

    def generate(self):
        """Builds the generator outside the workspace, so it can't depend on its own old output."""
        alone = self.work / "alone"
        shutil.copytree(self.work / "generator", alone)
        tool = self.work / ("tendon.exe" if WINDOWS else "tendon")
        self.ok("generate", self.blood, "build", "tendon.main", "-o", tool, cwd=alone)
        made = self.generated(tool, self.work / "first", self.work / "second")
        for name, data in made.items():
            require((self.work / name).read_bytes().replace(b"\r\n", b"\n") == data, f"{name} is stale or was edited")
        for name, namespace, folder in NODE_LISTS:
            self.ok("generate", tool, "nodes", "--input", self.work / folder / "nodes.json", "--callbacks", self.work / "sdk" / "generated" / "callbacks.json", "--namespace", namespace, "--output", self.work / "entry.blood", "--properties", self.work / "properties.blood")
            require((self.work / folder / "src" / "entry.blood").read_bytes().replace(b"\r\n", b"\n") == (self.work / "entry.blood").read_bytes(),
                    f"the callbacks of {name} are stale or were edited")
            fresh, kept = (path.read_bytes().replace(b"\r\n", b"\n") if path.is_file() else None for path in (self.work / "properties.blood", self.work / folder / "src" / "properties.blood"))
            require(fresh == kept, f"the properties of {name} are stale or were edited")
            (self.work / "properties.blood").unlink(missing_ok=True)
        code, _, _ = self.run("generate", tool, "generate", "--api", self.api / "extension_api.json",
                              "--interface", self.api / "gdextension_interface.json", "--engine", "4.7-stable",
                              "--output", self.work / "wrong", "--layout", self.work / "wrong")
        require(code == 1 and not (self.work / "wrong").exists(), "a dump of another version was accepted")
        return f"7 files, same as committed; {self.accounted(made)}"

    def layout(self):
        folder = self.work / "build-layout"
        self.blood_library("layout", folder)
        check = self.work / "probes" / "layout" / "generated" / "check.c"
        self.cc("layout", "-fsyntax-only", f"-I{folder}", check)
        # The check has to be able to fail.
        header = folder / "layout.h"
        text = header.read_text(encoding="utf-8")
        wrong = text.replace("uint32_t method_flags;", "uint64_t method_flags;")
        require(wrong != text, "could not break the header")
        (folder / "wrong").mkdir()
        (folder / "wrong" / "layout.h").write_text(wrong, encoding="utf-8")
        code, _, err = self.run("layout", self.clang, "-std=c11", "-fsyntax-only", f"-I{folder / 'wrong'}", f"-I{self.api}", check)
        require(code != 0 and "width of" in err, "a changed field went unnoticed")
        count = check.read_text(encoding="utf-8").count("\nSAME_TYPE(")
        require(count == 12, f"expected 12 structs, compared {count}")
        return f"{count} structs match Godot's header"

    def engine_flag(self):
        """Which Godot the C harness pretends to be."""
        return f"-DENGINE_MINOR={self.engine.minor.split('.')[1]}"

    def harness(self):
        lib = self.blood_library("node_probe", self.project / "bin")
        tools = Path(self.clang).parent if WINDOWS else None
        if WINDOWS:
            out, _ = self.ok("harness", tools / "llvm-readobj.exe", "--coff-exports", lib)
            symbols = re.findall(r"Name: (\w+)", out)
        else:
            nm = shutil.which("llvm-nm") or shutil.which("llvm-nm-18") or shutil.which("nm") or "nm"
            out, _ = self.ok("harness", nm, "-D", "--defined-only", lib)
            symbols = re.findall(r" T (\w+)", out)
        require("tendon_entry" in symbols, f"tendon_entry is not exported: {symbols}")
        require(self.guarded(lib, "tendon_ptrcall"), "tendon_ptrcall lost its trap boundary")
        require(not self.guarded(lib, "tendon_ptrcall_simple"), "tendon_ptrcall_simple can trap, so Blood guards it")
        exe = self.work / ("harness.exe" if WINDOWS else "harness")
        link = [] if WINDOWS else ["-ldl", "-pthread"]
        self.cc("harness", "-Wno-cast-function-type", self.engine_flag(), self.work / "probes" / "node" / "harness.c", *link, "-o", exe)
        out, _ = self.ok("harness", exe, lib)
        self.checks(out.replace("harness: ", "done: "), 37)
        return "37 checks without Godot"

    def editor(self):
        # First the way someone opens a project: Godot has to find the extension by itself. It may abort
        # when it quits after that, whatever language the extension is in, so its exit code says nothing
        # about us. See docs/decisions/0002-gdextension.md. Every other run lists the extension first.
        found = self.work / "found"
        shutil.copytree(self.project, found, ignore=shutil.ignore_patterns(".godot"))
        _, out, err = self.run("editor", self.engine.binary, "--headless", "--path", found, *tendon.FIRST_SCAN)
        require("tendon: initialize editor" in out + err and "ERROR" not in out + err, "Godot didn't find the extension, or reported an error")
        tendon.list_extensions(self.project)
        ours, godots = ((p / ".godot" / "extension_list.cfg").read_text(encoding="utf-8").split() for p in (self.project, found))
        require(ours == godots, f"Godot lists the extensions as {godots}, not {ours}")
        text = self.play("editor", *tendon.FIRST_SCAN)
        self.lifecycle(text)
        text = self.play("editor", "--editor", "--quit")
        self.lifecycle(text)
        return "found, then loads and unloads twice"

    def scene(self):
        text = self.play("scene", "--quit-after", "2000")
        self.lifecycle(text)
        self.checks(text, 9)
        require("ERROR" not in text, "Godot reported an error")
        return "9 checks from GDScript"

    def misuse(self):
        app = self.exported("misuse", self.project)
        # An exported game has no editor level.
        for text, levels in ((self.play("misuse", "res://stress.tscn"), LEVELS), (self.scene_of("misuse", app, "stress"), LEVELS[:-1])):
            self.lifecycle(text, levels)
            self.checks(text, 13)
            require("called off the main thread" in text, "the call from another thread was not reported")
        return "13 checks with 10000 cycles, in Godot and exported"

    def launches(self):
        for _ in range(LAUNCHES):
            text = self.play("launches", "--quit-after", "2000")
            self.lifecycle(text)
            self.checks(text, 9)
        return f"{LAUNCHES} clean runs"

    def comparator(self):
        """The C extension used as a baseline has to do the same work."""
        project = self.work / "comparator"
        shutil.copytree(self.project, project, ignore=shutil.ignore_patterns("bin"))
        build_comparator(self, project)
        self.play("comparator", *tendon.FIRST_SCAN, project=project)
        self.checks(self.play("comparator", "--quit-after", "2000", project=project), 9)
        return "same 9 checks pass in C"

    def swarm(self):
        """Blood, C and GDScript have to move 10,000 nodes to exactly the same places."""
        def play(variant):
            project = build_swarm(self, variant)
            text = self.play(f"swarm-{variant}", "--fixed-fps", "60", project=project)
            result = json.loads(next((l for l in text.splitlines() if l.startswith("BENCH ")), "BENCH {}")[6:])
            require(result.get("ok") and result["native"] == (variant != "gdscript"), f"{variant} got a different result")
        with concurrent.futures.ThreadPoolExecutor(len(SWARM)) as pool:
            list(pool.map(play, SWARM))
        return f"{len(SWARM)} versions agree to the last bit"

    def nodes(self):
        """The typed bindings and node classes, used from both sides, then misused."""
        project = self.work / "probes" / "nodes" / "project"
        lib = self.blood_library("nodes", project / "bin", header=False)
        for name in ("create", "recreate", "free", "call_virtual", "call", "ptrcall"):
            require(not self.guarded(lib, f"tendon_{name}"), f"tendon_{name} can trap, so a trap in it goes unreported")
            # Both ways to make a state share one.
            require(name == "recreate" or self.guarded(lib, f"tendon_guarded_{name}"), f"tendon_guarded_{name} lost its trap boundary")
        for name in ("job", "guarded_job", "job_over"):
            require(self.guarded(lib, f"tendon_{name}"), f"tendon_{name} lost its trap boundary")
        for name in ("ptrcall_plain", "call_plain"):
            require(not self.guarded(lib, f"tendon_{name}"), f"tendon_{name} can trap, so properties are slow")
        text = self.play("nodes", *tendon.FIRST_SCAN, project=project)
        # The editor makes one of each class to read its defaults. TendonBroken can't be made.
        # That is before the editor's own log is ready, so Godot adds an error about an icon.
        text = re.sub(r"While attempting to print an error, another error was printed:\s+ERROR: Condition \"p_image.is_null\(\)\" is true.", "", text)
        errors = [line for line in text.splitlines() if "ERROR" in line]
        require(len(errors) == 1 and "nodes.Broken.new" in errors[0], "the editor reported an error, or not the one from TendonBroken")
        app = self.exported("nodes", project)
        for scene, count in (("main", NODE_CHECKS), ("callbacks", CALLBACK_CHECKS), ("resources", RESOURCE_CHECKS), ("jobs", JOB_CHECKS), ("family", FAMILY_CHECKS), ("anywhere", ANYWHERE_CHECKS)):
            text = self.scene_of("nodes", app, scene, *(["--verbose"] if scene == "anywhere" else []))
            self.checks(text, count)
            require(not left_behind(text), "the exported game left something behind")
        for seed in FUZZ_SEEDS:
            # The second time from another thread.
            for args, label in (((), ""), (("--aside",), " aside")):
                play = self.play("nodes", "res://fuzz.tscn", "--", f"--seed={seed}", *args, project=project)
                for text in (play, self.scene_of("nodes", app, "fuzz", "--", f"--seed={seed}", *args)):
                    require(re.search(rf"FUZZ seed {seed}{label}: 21000 calls to \d+ classes, 0 objects left, works", text), f"random calls with seed {seed}{label} broke something")
                    require("leaked" not in text and "never freed" not in text, f"random calls with seed {seed}{label} left something behind")
        text = self.play("nodes", "--quit-after", "2000", project=project)
        self.checks(text, NODE_CHECKS)
        require("leaked" not in text, "objects were leaked")
        require(fine_at_first(text), "Godot reported an error")
        for message in ("index 999 out of bounds", "Method called on a freed object", "already running", "contains itself", "Cannot convert argument 1 from String to int", "Cannot convert argument 1 from Object to Object",
                        "can only be used on the main thread"):
            require(message in text, f"not reported: {message}")
        text = self.play("nodes", "--quit-after", "5000", "res://callbacks.tscn", project=project)
        self.checks(text, CALLBACK_CHECKS)
        require("ERROR" not in text and "leaked" not in text, "Godot reported an error during the callbacks")
        text = self.play("nodes", "--quit-after", "5000", "res://resources.tscn", project=project)
        self.checks(text, RESOURCE_CHECKS)
        require(fine_at_first(text) and "leaked" not in text, "Godot reported an error, or resources were leaked")
        text = self.play("nodes", "res://family.tscn", project=project)
        self.checks(text, FAMILY_CHECKS)
        require(fine_at_first(text) and "leaked" not in text, "Godot reported an error about classes that extend each other")
        for message in ("Method called on a freed object", "This list keeps nodes of another class", "This node isn't of the class that keeps the list"):
            require(message in text, f"not reported: {message}")
        text = self.play("nodes", "--verbose", "res://anywhere.tscn", project=project)
        self.checks(text, ANYWHERE_CHECKS)
        # Except for the mistakes it makes on purpose.
        fine = ("nodes.Playback.mix", "nodes.Loader.load", ".lamp", "thread that made it", "function 'worth'")
        require(all(name in text for name in fine) and all(any(name in line for name in fine) for line in text.splitlines() if "ERROR" in line) and not left_behind(text), "Godot reported an error on another thread, or something was left behind")
        text = self.play("nodes", "res://jobs.tscn", project=project)
        self.checks(text, JOB_CHECKS)
        require(fine_at_first(text) and "leaked" not in text, "Godot reported an error during the jobs")
        # On the worker, and in a call by name on the main thread.
        for name in ("fussy", "fussy_done", "risky", "risky_done", "risky_failed"):
            require(re.search(rf"ERROR: trap: assertion_failed in nodes:nodes\.Worker\.{name}\b", text), f"the error of {name} doesn't say what went wrong")
        # Godot hangs here if it is given more tasks than it runs at once.
        for text in (self.play("nodes", "res://jobs.tscn", "--", "--leave", project=project, timeout=30), self.scene_of("nodes", app, "jobs", "--", "--leave")):
            require("left with jobs running" in text and "ERROR" not in text and "leaked" not in text, "quitting while jobs run went wrong")
        # The same scene in the editor and in the game. Only a tool runs in both.
        for where, args in (("editor", ("--editor", "res://tool.tscn", "--quit-after", "300")), ("game", ("res://tool.tscn", "--quit-after", "100"))):
            notes = project / "tool-notes.txt"
            notes.unlink(missing_ok=True)
            text = self.play("nodes", *args, project=project)
            # TendonBroken can't be made, as above.
            errors = [line for line in text.splitlines() if "ERROR" in line and "nodes.Broken.new" not in line and "p_image.is_null()" not in line]
            require(not errors and "leaked" not in text and "never freed" not in text, f"tool.tscn in the {where} reported {errors[:1] or 'something left behind'}")
            wanted = ["marker ready, radius 20", "marker area 1200", "beacon ready", "marker ready, radius 40", "marker area 4800", *["marker process", "marker draw"] * 2, *(["asleep ready, radius 30"] if where == "game" else ["marker warnings"] * 2)]
            found = notes.read_text(encoding="utf-8").splitlines() if notes.is_file() else []
            require(sorted(found) == sorted(f"{where}: {w}" for w in wanted), f"in the {where} the tool scene did {found}")
        # The callbacks Godot itself calls in these scenes. The docs say how many. `every` calls all the others.
        known = json.loads((self.work / "sdk/generated/callbacks.json").read_text(encoding="utf-8"))
        parents = {c["name"]: c["parent"] for c in known["classes"]}
        offered = {f"{c['class']}.{c['name']}" for c in known["callbacks"]}
        listed = set()
        def called(at, name):
            while at in parents and f"{at}._{name}" not in offered:
                at = parents[at]
            listed.add(f"{at}._{name}")
        for note in PLUGIN_NOTES:
            who, name = note.split()[:2]
            called({"plugin": "EditorPlugin", "importer": "EditorImportPlugin", "inspector": "EditorInspectorPlugin", "exporter": "EditorExportPlugin"}[who], name)
        for k in json.loads((self.work / "probes/nodes/nodes.json").read_text(encoding="utf-8"))["classes"]:
            for name in k.get("callbacks", []):
                called(k["parent"], name)
            parents[k["name"]] = k["parent"]
        require(listed <= offered, f"unknown callbacks: {listed - offered}")
        if self.engine.default:
            require(f"Godot itself calls {len(listed)} of them in our tests" in (REPO / "docs" / "support.md").read_text(encoding="utf-8"), f"docs/support.md doesn't say that Godot calls {len(listed)} callbacks")
        return f"{NODE_CHECKS + CALLBACK_CHECKS + RESOURCE_CHECKS + JOB_CHECKS + FAMILY_CHECKS + ANYWHERE_CHECKS} checks in Godot and exported, {len(FUZZ_SEEDS) * 4 * 21000} random calls"

    def herd(self):
        """Classes that use each other with the functions of `"functions": true`, and what happens after a mistake."""
        project = self.work / "probes" / "herd" / "project"
        self.blood_library("herd", project / "bin", header=False)
        text = self.play("herd", *tendon.FIRST_SCAN, project=project)
        # TendonMoody can't be made, and the editor tries.
        errors = [line for line in text.splitlines() if "ERROR" in line and "p_image.is_null()" not in line and "While attempting to print an error" not in line]
        require(len(errors) == 1 and "herd.Moody.new" in errors[0], "the editor reported an error, or not the one from TendonMoody")
        for text in (self.play("herd", "--quit-after", "600", project=project), self.scene_of("herd", self.exported("herd", project), "main")):
            self.checks(text, HERD_CHECKS)
            require(fine_at_first(text) and not left_behind(text), "Godot reported an error before the mistakes, or something was left behind")
            for message in ("This object isn't of the class that the function is for", "Godot could not make an object of this class", "already running", "Method called on a freed object",
                            "at: Beast.age", "at: Beast.set_age", "at: Beast.call_grow", "at: Cat.call_sound", "at: Moody.make",
                            "This object isn't of the class that nodes.json names", "at: Nest.give_wrong", "at: Nest.set_cat", "at: Hum.give", "at: Nest.set_cats",
                            "This list can only hold int, but the item at index 1 is something else", "at: TendonShelf.count", "at: TendonShelf.marks", "at: TendonShelf.start_label",
                            "This list can only hold TendonCat, but the item at index 1", "at: Shelf.give_wrong", "at: Shelf.set_friends", "at: shown",
                            "This dictionary can only hold int, but the value for the key b is something else", "The keys of this dictionary can only be String, but 2 is something else",
                            "The keys of this dictionary can only be int, and then 1.0 is the same as another one", "This dictionary can only hold TendonCat, but the value for the key best is",
                            "at: TendonAtlas.count", "at: TendonAtlas.prices", "at: TendonAtlas.start_sum", "at: Atlas.give_wrong", "at: Atlas.set_friends", "at: noted"):
                require(message in text, f"not reported: {message}")
        return f"{HERD_CHECKS} checks, in the editor's Godot and exported"

    def every(self):
        """Every method a class can override, called with Godot's own values the way Godot does it."""
        # In a workspace of its own, since all of its code is written here.
        root = self.work / "every"
        known = self.work / "sdk" / "generated" / "callbacks.json"
        shutil.copytree(self.work / "probes" / "every", root)
        self.ok("every", sys.executable, REPO / "tools" / "every.py", known, root)
        with self.building:
            tool = tendon.generator(self.work)
        project = root / "project"
        prefix, end = ("", ".dll") if WINDOWS else ("lib", ".so")
        build_c(self, root / "shim.c", project / "bin" / f"{prefix}shim{end}", *([] if WINDOWS else ["-ldl"]))

        def build(package):
            alone = root / f"{package.name}-workspace"
            for name in ("sdk", "runtime"):
                shutil.copytree(self.work / name, alone / name, ignore=shutil.ignore_patterns(*BUILT))
            package = package.rename(alone / "every")
            (alone / "workspace.blood").write_text('Workspace {\n    members: ["sdk", "runtime", "every"]\n}\n', encoding="utf-8")
            log = alone.name
            self.ok(log, tool, "nodes", "--input", package / "nodes.json", "--callbacks", known, "--namespace", "every.entry", "--output", package / "src" / "entry.blood", "--properties", alone / "none.blood")
            self.ok(log, self.blood, "build", "every", "--emit", "cdylib", *LTO, "-o", project / "bin" / f"{prefix}{alone.name.split('-')[0]}{end}", cwd=alone, env=self.libraries)
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            list(pool.map(build, [p for p in root.glob("every*") if p.is_dir()]))
        text = self.play("every", project=project)
        count = len(json.loads(known.read_text(encoding="utf-8"))["callbacks"])
        require(f"every: {count} methods, 0 failures" in text, "a value came through wrong (see every.log)")
        require("ERROR" not in text and "leaked" not in text and "never freed" not in text, "calling every method left something behind")
        return f"{count} methods get and give the right values"

    def plugin(self):
        """An editor plugin in Blood: it imports a file, shows up in the inspector and changes an exported game."""
        project = self.work / "probes" / "plugin" / "project"
        self.blood_library("plugin", project / "bin", header=False)
        notes, seen = project / ".notes", set()
        def run(*args):
            text = self.play("plugin", *args, project=project)
            require("ERROR" not in text and "leaked" not in text, "the editor reported an error (see plugin.log)")
            if notes.is_dir():
                seen.update(note.name for note in notes.iterdir())
                shutil.rmtree(notes)
        run(*tendon.FIRST_SCAN)
        run("--editor", "res://main.tscn", "--quit-after", "300")
        app = self.work / "plugin-app" / f"plugin{tendon.EXE}"
        app.parent.mkdir()
        (project / "export_presets.cfg").write_text(tendon.presets(self.engine.template), encoding="utf-8")
        run("--export-release", "release", app)
        require(PLUGIN_NOTES <= seen, f"Godot didn't call {sorted(PLUGIN_NOTES - seen)}")
        code, out, err = self.exported_run("plugin", app, "--headless")
        require(code == 0 and "ERROR" not in out + err, "the exported game failed (see plugin.log)")
        require("note: Hello!, scene: Changed, added: Blood, plugin classes: false" in out, "the plugin did not change the exported game")
        return f"{len(PLUGIN_NOTES)} kinds of calls from the editor"

    def reload(self):
        """An open editor loads new builds, also ones with other state, properties and classes."""
        clean = self.work / "clean"
        copy_sources(clean)
        folder = clean / "probes" / "nodes"
        project = folder / "project"
        notes, stop = project / "reload-notes.txt", project / "reload-stop.txt"
        def build(*args):
            code, out, err = self.tendon("reload", "build", folder, "--godot", self.engine.minor, *args)
            require(code == 0, f"the build failed: {err.strip().splitlines()[-1:]}")
            return Path(out.strip()), err
        def change(path, *pairs):
            text = path.read_text(encoding="utf-8")
            for old, new in pairs:
                require(text.count(old) == 1, f"could not change {path.name}")
                text = text.replace(old, new)
            path.write_text(text, encoding="utf-8", newline="\n")
        def lines(count):
            """Waits for the scene to write that many."""
            until = time.monotonic() + 60
            while True:
                found = notes.read_text(encoding="utf-8").splitlines() if notes.is_file() else []
                if len(found) >= count:
                    return [json.loads(line) for line in found]
                require(time.monotonic() < until and not editor.done(), f"the editor wrote {len(found)} of {count} lines (see reload.log)")
                time.sleep(0.2)

        first, err = build("--reload")
        require("restart it once" in err, "nothing said that the editor has to be restarted")
        again, err = build("--reload")
        require(again == first and not err.strip(), "a build that changes nothing got a new name")
        self.play("reload", *tendon.FIRST_SCAN, project=project)
        tools, listed = folder / "src" / "tools.blood", folder / "nodes.json"
        before = {p: p.read_bytes() for p in (tools, listed)}
        with concurrent.futures.ThreadPoolExecutor(1) as pool:
            editor = pool.submit(self.play, "reload", "--editor", "res://reload.tscn", project=project, timeout=900, during_builds=True)  # Its builds may wait
            try:
                lines(1)
                # Another field in front, another property, other code, and a class that is gone.
                change(tools, ("pub struct Marker {\n", "pub struct Marker {\n    glow: i64 = 7\n"), ("-> i64 { 1 }", "-> i64 { 2 }"))
                change(listed, ('{ "name": "note",', '{ "name": "glow", "type": "int" }, { "name": "note",'),
                       ('    { "name": "TendonPlain", "parent": "Node", "state": "nodes.Plain", "properties": [{ "name": "size", "type": "int" }] },\n', ""))
                second, _ = build("--reload")
                lines(3)
                for path, text in before.items():
                    path.write_bytes(text)
                third, _ = build("--reload")
                found = lines(5)
                # Godot writes its class docs anew after a reload, and crashes if it quits meanwhile. An extension
                # in C does the same, see docs/decisions/0007-reload.md.
                time.sleep(5)
            finally:
                stop.write_text("", encoding="utf-8")
            text = editor.result()
        require(len({first, second, third}) == 3, "two builds got the same name")
        def state(version, glow):
            return {"version": [version] * 3, "marker": [20, "kept", [1, "two"]], "beacon": [40, "plain", []], "asleep": 30,
                    "sword": [5, "blade", 2.5, ["a", "b"], 25], "glow": glow, "running": True, "near": [2, 2], "same": True,
                    "classes": ["TendonMarker", "TendonBeacon", "TendonAsleep", "TendonSword"], "new": [40, version, True]}
        want = [state(1, None), {"seen_at_once": 0, "near_at_once": 0}, state(2, 7), {"seen_at_once": 0, "near_at_once": 0}, state(1, None)]
        for number, (a, b) in enumerate(zip(found, want, strict=True)):
            require(a == b, f"line {number} is {a}, not {b}")
        # main.gd uses the class that was gone for a while.
        errors = [line for line in text.splitlines() if "ERROR" in line and not any(w in line for w in ("nodes.Broken.new", "p_image.is_null()", "TendonPlain"))]
        require(not errors and "leaked" not in text and "never freed" not in text, f"the editor reported {errors[:1] or 'something left behind'}")

        require(third.name in {p.name for p in (project / "bin").iterdir()}, "the last build is gone")

        # An export takes the plain name and leaves such a project as it is. A normal build ends it.
        folder = clean / "examples" / "hello"
        project = folder / "project"
        def files():
            return {p.name: p.read_bytes() for p in [project / "tendon.gdextension", *(project / "bin").iterdir()]}
        build("--reload")
        kept, app = files(), self.work / "reload-app"
        code, _, err = self.tendon("reload", "export", folder, "--to", app, "--godot", self.engine.minor)
        require(code == 0 and files() == kept, f"the export failed or changed the project: {err.strip().splitlines()[-1:]}")
        require([p.name for p in app.iterdir() if p.suffix in (".dll", ".so")] == [tendon.library_files("hello")[tendon.SYSTEM]], "the export has another library")
        self.app("reload", app / f"hello{tendon.EXE}", "--quit-after", "30")
        plain, _ = build()
        require([p.name for p in (project / "bin").iterdir()] == [plain.name] and plain.name == tendon.library_files("hello")[tendon.SYSTEM], "a normal build left others behind")
        require(not tendon.reloads(project), "after a normal build the project is still open for reloads")
        return "3 builds in one editor session, with other state, properties and classes"

    def shutdown(self):
        """Starting and stopping, often and in the wrong order, and an engine whose methods have changed."""
        project = self.work / "probes" / "nodes" / "project"
        lib = self.blood_library("nodes", project / "bin", header=False)
        exe = self.work / f"nodes_harness{tendon.EXE}"
        self.cc("shutdown", "-Wno-cast-function-type", self.engine_flag(), self.work / "probes" / "nodes" / "harness.c", *([] if WINDOWS else ["-ldl", "-pthread"]), "-o", exe)
        out, _ = self.ok("shutdown", exe, lib)
        self.checks(out, 14)
        self.play("shutdown", *tendon.FIRST_SCAN, project=project)
        for _ in range(LAUNCHES):
            text = self.play("shutdown", "--quit-after", "2000", project=project)
            self.checks(text, NODE_CHECKS)
            require("leaked" not in text and "never freed" not in text, "something was left behind at shutdown")
        api = self.work / "sdk" / "generated" / "api.blood"
        text = api.read_text(encoding="utf-8")
        changed, count = re.subn(r'(c"Label", c"set_text", )(\d+)', lambda m: m[1] + str(int(m[2]) + 1), text)
        require(count == 1, "could not change a method hash")
        api.write_text(changed, encoding="utf-8", newline="\n")
        self.blood_library("nodes", project / "bin", header=False)
        _, out, err = self.run("shutdown", self.engine.binary, "--headless", "--path", project, "--quit-after", "2000")
        require("This engine lacks a method the bindings need" in out + err and "set_text" in out + err, "a changed method went unnoticed")
        return f"14 checks, {LAUNCHES} clean runs, changed method refused"

    def tendon(self, log, *args, **kw):
        return self.run(log, sys.executable, REPO / "tools" / "tendon.py", *args, **kw)

    def docs(self):
        """The Blood in the docs is code that is built and tested. A snippet may leave out whole
        blocks, but every block it shows has to be in one source file, line by line."""
        def blocks(text):
            made = [[line.strip() for line in block.splitlines()] for block in re.split(r"\n\s*\n", text.replace("\r\n", "\n").strip("\n"))]
            return [b for b in made if any(b)]
        def quoted(block, lines):
            return any(lines[i:i + len(block)] == block for i in range(len(lines)))
        sources = {p: [line.strip() for line in p.read_text(encoding="utf-8").splitlines()]
                   for root in ("examples", "probes") for p in sorted((REPO / root).glob("*/src/*.blood"))}
        pages = [REPO / "README.md", *sorted((REPO / "docs").rglob("*.md")), REPO / "sdk" / "generated" / "SUPPORTED.md"]
        snippets = links = 0
        for page in pages:
            text = page.read_text(encoding="utf-8").replace("\r\n", "\n")
            name = page.relative_to(REPO).as_posix()
            for snippet in re.findall(r"^```blood\n(.*?)^```", text, re.S | re.M):
                snippets += 1
                require(any(all(quoted(b, lines) for b in blocks(snippet)) for lines in sources.values()),
                        f"{name} shows code that is in no example or test: {snippet.strip().splitlines()[0]}")
            for target in re.findall(r"\]\(([^)#\s]+)", text) + re.findall(r'(?:src|srcset)="([^"]+)"', text):
                if "://" in target:
                    continue
                links += 1
                require((page.parent / target).exists(), f"{name} links to {target}, which doesn't exist")
        require(snippets >= 5, "the snippets were not found")
        return f"{snippets} snippets are tested code, {links} links lead somewhere"

    def changed_api(self):
        """Godot's own dump, changed the way another version might. The generator follows or refuses."""
        tool = self.work / ("tendon.exe" if WINDOWS else "tendon")
        shutil.copytree(self.work / "generator", self.work / "alone")
        self.ok("changed", self.blood, "build", "tendon.main", "-o", tool, cwd=self.work / "alone")
        original = (self.api / "extension_api.json").read_text(encoding="utf-8")
        def entry(items, name):
            return next(i for i in items if i["name"] == name)
        def run(label, change, engine="4.8-stable"):
            text = original
            if change:
                api = json.loads(original)
                change(api)
                text = json.dumps(api)
            else:
                text = original[:-1000]
            source, out = self.work / f"{label}.json", self.work / label
            source.write_text(text, encoding="utf-8", newline="\n")
            code, _, err = self.run("changed", tool, "generate", "--api", source, "--interface", self.api / "gdextension_interface.json",
                                    "--engine", engine, "--output", out, "--layout", out)
            return code, err.strip(), out
        def cls(api, name):
            return entry(api["classes"], name)

        # It follows
        def newer(api):
            methods = cls(api, "Node2D")["methods"]
            methods.append({**entry(methods, "get_position"), "name": "get_wobble", "hash": 12345})
            methods.append({**entry(methods, "set_position"), "name": "set_wobble", "arguments": [{"name": "to", "type": "Wobble"}]})
            methods.remove(entry(methods, "get_position"))
            entry(cls(api, "Label")["methods"], "set_text")["hash"] = 4242
            api["header"].update(version_minor=9, version_full_name="Godot Engine v4.9.stable.test")
        code, err, new = run("newer", newer, "4.9-stable")
        require(code == 0, f"a newer dump was refused: {err}")
        text = (new / "api.blood").read_text(encoding="utf-8")
        require("pub fn Node2D.get_wobble(" in text and 'c"get_wobble", 12345,' in text, "a new method is missing")
        require("pub fn Node2D.get_position(" not in text and 'c"Label", c"set_text", 4242,' in text, "a method that is gone or changed was kept")
        require("Node2D.set_wobble" in (new / "manifest.json").read_text(encoding="utf-8"), "a method with an unknown type is not listed")

        # It refuses, says why and writes nothing
        def field(api):
            sizes = next(c for c in api["builtin_class_member_offsets"] if c["build_configuration"] == "float_64")["classes"]
            entry(sizes, "Vector2")["members"][1]["offset"] = 8
        def constructor(api):
            entry(api["builtin_classes"], "String")["constructors"] = []
        def parent(api):
            cls(api, "Node2D")["inherits"] = "Nothing"
        def twice(api):
            api["classes"].append(cls(api, "Sprite2D"))
        def double(api):
            api["header"]["precision"] = "double"
        def reference(api):
            methods = cls(api, "RefCounted")["methods"]
            methods.remove(entry(methods, "reference"))
        refused = (("field", field, "Vector2.y is at 8, not 4"), ("constructor", constructor, "lacks the constructor"),
                   ("parent", parent, "inherits unknown class Nothing"), ("twice", twice, "two types are called Sprite2D"),
                   ("double", double, "only single precision"), ("reference", reference, "lacks an entry the runtime needs"), ("cut", None, "bad JSON at byte"))
        for label, change, why in refused:
            code, err, out = run(label, change)
            require(code == 1 and why in err, f"{label}: expected \"{why}\", got {code} {err}")
            require(not out.exists(), f"{label}: something was written after a refusal")

        # A game that uses what is gone doesn't build, and one built for another Godot doesn't load.
        generated = self.work / "sdk" / "generated"
        for name in ("api.blood", "raw.blood"):
            shutil.copy(new / name, generated / name)
        code, out, err = self.run("changed", self.blood, "build", "crowd", "--emit", "cdylib", "-o", self.work / "crowd.lib")
        require(code != 0 and "get_position" in out + err, "a game that uses a method that is gone was built")
        project = self.work / "examples" / "hello" / "project"
        self.blood_library("hello", project / "bin", header=False)
        tendon.list_extensions(project)
        self.run("changed", self.engine.binary, *map(str, tendon.FIRST_SCAN), "--headless", "--path", project)
        code, out, err = self.run("changed", self.engine.binary, "--headless", "--path", project, "--quit-after", "30")
        require(code == 0, f"Godot exited with {code} after refusing an extension")
        require("Tendon: this is Godot 4.8, but the extension was built for 4.9" in out + err, "an extension for another Godot was not refused with the reason")
        return f"a newer API is followed, {len(refused)} broken ones refused, 4.8 refuses an extension for 4.9"

    def package(self):
        """`tools/tendon.py`, the way a reader of the docs would use it."""
        code, out, _ = self.tendon("package", "doctor")
        require(code == 0, f"doctor found problems: {[l for l in out.splitlines() if l.startswith('BAD')]}")
        code, out, _ = self.tendon("package", "doctor", env={"TENDON_TOOLCHAIN": str(self.work / "nothing")})
        require(code == 1 and re.search(r"BAD   Blood .*missing\s+.*setup-", out), "doctor didn't notice a missing compiler")
        # Another compiler or Godot is refused before anything is built.
        other = self.work / "other"
        hello = self.work / "examples" / "hello"
        def refuses(command, *args, why):
            code, _, err = self.tendon("package", command, hello, *args, env={"TENDON_TOOLCHAIN": str(other)})
            require(code == 1 and re.search(why, err), f"{command} with other tools: exit {code}, {err.strip()[-200:]}")
            require(not (hello / "project" / "bin").exists(), f"{command} went ahead with other tools")
        refuses("build", why="compiler at .*: missing; run")
        refuses("export", "--to", self.work / "no-app", why="(?i)godot.*: missing; run")
        for path in (tendon.BLOOD, tendon.DEFAULT.binary):
            fake = other / path.relative_to(tendon.TOOLCHAIN)
            fake.parent.mkdir(parents=True, exist_ok=True)
            fake.write_bytes(b"another one")
        refuses("build", why="compiler at .*: another version; run")
        refuses("export", "--to", self.work / "no-app", why="(?i)godot.*: another version; run")

        code, _, err = self.tendon("package", "build", hello)
        require(code == 0, f"could not build examples/hello: {err.strip().splitlines()[-1:]}")
        for name in ("src/entry.blood", "project/tendon.gdextension"):
            require((hello / name).read_bytes() == (REPO / "examples" / "hello" / name).read_bytes().replace(b"\r\n", b"\n"), f"hello/{name} is stale")
        library = next((hello / "project" / "bin").iterdir())
        require(not WINDOWS or only_windows(library), f"{library.name} needs a library that isn't part of Windows")
        first = sha256(library)
        code, _, _ = self.tendon("package", "build", hello)
        require(code == 0 and sha256(library) == first, "building twice gives different libraries")
        self.facts["hello_library_sha256"] = first
        self.play("package", *tendon.FIRST_SCAN, project=hello / "project")
        text = self.play("package", "--quit-after", "30", project=hello / "project")
        require("ERROR" not in text, "examples/hello reported an error")

        # Taking it out of a project again, as docs/toolchain.md says. Godot misses it once.
        (hello / "project" / "tendon.gdextension").unlink()
        shutil.rmtree(hello / "project" / "bin")
        self.run("package", self.engine.binary, "--headless", "--path", hello / "project", *tendon.FIRST_SCAN)
        text = self.play("package", *tendon.FIRST_SCAN, project=hello / "project")
        require("GDExtension" not in text.replace("Verifying GDExtensions", ""), "Godot still looks for an extension that was removed")
        return "doctor, two identical builds, hello runs and can be removed, other tool versions refused"

    def exported(self, log, project):
        """The project as a release build, as it is."""
        app = self.work / f"{log}-app" / f"{log}{tendon.EXE}"
        app.parent.mkdir()
        (project / "export_presets.cfg").write_text(tendon.presets(self.engine.template), encoding="utf-8")
        self.play(log, "--export-release", "release", app, project=project)
        require(app.is_file(), f"the export produced nothing (see {log}.log)")
        return app

    def exported_run(self, log, app, *args):
        """Each run has a user:// folder of its own. The same game for two Godots would share one."""
        with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
            return self.run(log, app, *args, cwd=app.parent, timeout=90, env=tendon.own_temp(tmp))

    def scene_of(self, log, app, scene, *args):
        """Runs one scene of an exported project. A release build doesn't take the scene as an argument."""
        (app.parent / "override.cfg").write_text(f'[application]\nrun/main_scene="res://{scene}.tscn"\n', encoding="utf-8")
        code, out, err = self.exported_run(log, app, "--headless", *args)
        require(code == 0, f"the exported {scene} exited with {code} (see {log}.log)")
        return out + err

    def fuzz(self):
        """Broken and strange input for the generator that `changed_api` built."""
        accepted, refused, failures = fuzz.fuzz(self.work / f"tendon{tendon.EXE}", self.api, 0, GENERATOR_SEEDS, self.logs / "fuzz")
        (self.logs / "fuzz.log").write_text("\n".join(failures) + f"\n{accepted} accepted, {refused} refused\n", encoding="utf-8")
        require(not failures, f"{len(failures)} failures, first {failures[:1]} (see fuzz.log)")
        require(accepted > GENERATOR_SEEDS // 20, "nearly everything was refused, so this tests little")
        return f"seeds 0 to {GENERATOR_SEEDS - 1}: {accepted} accepted and valid, {refused} refused with a reason"

    def app(self, log, path, *args, trap=None):
        """Runs an exported game from its own folder, without the editor or the project."""
        code, out, err = self.exported_run(log, path, "--headless", "--fixed-fps", "60", *args)
        require(code == 0, f"the exported game exited with {code} (see {log}.log)")
        require(only_trapped(out + err, trap), "the exported game reported an error, or not the one it should")
        return out + err

    def game(self):
        return self.played("sparks", "play.gd", 15)

    def game_3d(self):
        return self.played("lanterns", "lanterns.gd", 19)

    def game_ui(self):
        return self.played("switchboard", "switchboard.gd", 21)

    def game_flock(self):
        """Its sound is still playing when it quits. The first time Godot ends it, so the sound stays behind."""
        return self.played("starlings", "starlings.gd", 31, "starlings.Flock.steer_done")

    def played(self, name, script, checks, trap=None):
        """Exports an example as it is, then plays a copy with the keyboard, in the editor's Godot and exported.
        If the player makes mistakes at the end, `trap` is the function that has to fail."""
        folder = self.work / "examples" / name
        def exported(to):
            code, _, err = self.tendon(name, "export", folder, "--to", self.work / to, "--godot", self.engine.minor)
            require(code == 0, f"the export failed: {err.strip().splitlines()[-1:]}")
            return self.work / to / f"{name}{tendon.EXE}"
        app = exported(f"{name}-app")
        kept = (REPO / "examples" / name / "project" / "tendon.gdextension").read_text(encoding="utf-8").replace(f'"{tendon.DEFAULT.minor}"', f'"{self.engine.minor}"')
        require((folder / "project" / "tendon.gdextension").read_text(encoding="utf-8") == kept, "the descriptor is stale")
        self.app(name, app, "--quit-after", "600")
        code, _, err = self.tendon(name, "export", folder, "--to", app.parent, "--godot", self.engine.minor)
        require(code == 1 and "is not empty" in err, "an export over an older one was accepted")

        self.add_player(folder / "project", script)
        self.play(name, *tendon.FIRST_SCAN, project=folder / "project")
        text = self.play(name, "--fixed-fps", "60", project=folder / "project")
        self.checks(text, checks)
        require(only_trapped(text, trap), "the game reported an error" if not trap else f"not only {trap} failed, or it didn't")
        text += (played := self.app(name, exported(f"{name}-played"), trap=trap))
        self.checks(played, checks)
        require(not left_behind(text), f"{name} left something behind")
        return f"{checks} checks, in Godot and exported"

    def add_player(self, project, script):
        shutil.copy(self.work / "probes" / "play" / script, project / "play.gd")
        # Another name means another user:// folder, so a test never touches a player's saved files.
        settings = (project / "project.godot").read_text(encoding="utf-8")
        require(settings.count('config/name="') == 1, "the project has no name")
        settings = settings.replace('config/name="', 'config/name="Test of ')
        (project / "project.godot").write_text(settings + '\n[autoload]\n\nPlay="*res://play.gd"\n', encoding="utf-8", newline="\n")

    def for_linux(self):
        """Exports for Linux on Windows, and runs the result on Linux."""
        def start(app, *args):
            code, out, err = self.run("for-linux", "wsl", "-d", WSL, "--exec", "sh", "-c", ON_LINUX, "sh", f"./{app.name}", "--headless", *args, cwd=app.parent, timeout=120)
            require(code == 0, f"{app.name} exited with {code} on Linux, in the WSL system {WSL} (see for-linux.log)")
            require(not left_behind(out + err), f"{app.name} left something behind")
            return out + err
        sparks, nodes = self.games_for("linux", self.work)
        return self.other_system(sparks, nodes, start) + " on Linux"

    def games_for(self, system, to):
        """Exports a game and the nodes project for the other system than this one, into `to`."""
        log = f"for-{system}"
        # A game, the way its author would do it.
        sparks = self.work / "examples" / "sparks"
        self.add_player(sparks / "project", "play.gd")
        code, _, err = self.tendon(log, "export", sparks, "--to", to / f"sparks for {system}", "--for", system, "--godot", self.engine.minor)
        require(code == 0, f"the export failed: {err.strip().splitlines()[-1:]}")
        # And everything the node classes can do. tendon.py refuses this project, because one class breaks on purpose.
        project = self.work / "probes" / "nodes" / "project"
        self.blood_library("nodes", project / "bin", header=False)
        target, settings = tendon.LINUX_TARGET, {}
        if system == "windows":
            target, settings = tendon.WINDOWS_TARGET, tendon.windows_libraries(self.work / "windows-libraries")
        with self.building:
            self.ok(log, self.blood, "build", "nodes", "--emit", "cdylib", *LTO, "--target", target, "-o", project / "bin" / tendon.library_files("nodes")[system], env=settings)
        (project / "export_presets.cfg").write_text(tendon.presets(self.engine.template_for(system), system), encoding="utf-8")
        end = ".exe" if system == "windows" else ""
        app = to / f"nodes for {system}" / f"nodes{end}"
        app.parent.mkdir()
        self.play(log, *tendon.FIRST_SCAN, project=project)
        self.play(log, "--export-release", "release", app, project=project)
        require(app.is_file(), f"the export produced nothing (see {log}.log)")
        return to / f"sparks for {system}" / f"sparks{end}", app

    def other_system(self, sparks, nodes, start):
        """Runs what `games_for` made, with `start`."""
        text = start(sparks, "--fixed-fps", "60")
        self.checks(text, 15)
        require("ERROR" not in text, "the game reported an error")
        for scene, count in (("main", NODE_CHECKS), ("callbacks", CALLBACK_CHECKS), ("resources", RESOURCE_CHECKS), ("jobs", JOB_CHECKS), ("family", FAMILY_CHECKS), ("anywhere", ANYWHERE_CHECKS), ("fuzz", 0)):
            (nodes.parent / "override.cfg").write_text(f'[application]\nrun/main_scene="res://{scene}.tscn"\n', encoding="utf-8")
            text = start(nodes, *{"fuzz": ("--", "--seed=1", "--aside"), "anywhere": ("--verbose",)}.get(scene, ()))
            if count:
                self.checks(text, count)
            else:
                require("FUZZ seed 1 aside: 21000 calls" in text and "0 objects left, works" in text, "random calls broke something")
        return f"{15 + NODE_CHECKS + CALLBACK_CHECKS + RESOURCE_CHECKS + JOB_CHECKS + FAMILY_CHECKS + ANYWHERE_CHECKS} checks and 21000 random calls"

    def for_windows(self):
        """Exports for Windows on Linux. `from_linux` runs such games on Windows."""
        to = self.work
        if self.games:
            to = self.games / self.engine.minor
            to.mkdir()
        for app in self.games_for("windows", to):
            library = app.with_suffix(".dll")
            require(app.read_bytes()[:2] == library.read_bytes()[:2] == b"MZ", f"{app.name} is not for Windows")
            require(only_windows(library), f"{library.name} needs a library that isn't part of Windows")
        return "a game and the nodes project, which need nothing but Windows"

    def from_linux(self):
        """Lets Linux export for Windows, for every Godot, and runs the results here."""
        # Everything in the lists has to exist, also what our own projects don't use.
        names = 0
        for path in sorted((REPO / "tools" / "windows").glob("*.def")):
            library, _, *functions = path.read_text(encoding="utf-8").split()[1:]
            real = ctypes.WinDLL(library)
            missing = [f for f in functions if not hasattr(real, f.split("==")[-1])]
            require(not missing, f"{library} has no {', '.join(missing)}")
            names += len(functions)
        games = self.work / "from linux"
        games.mkdir()
        code, out, err = self.run("from-linux", "wsl", "-d", WSL, "--cd", REPO, "--exec", "sh", "-c", GAMES_ON_LINUX, "sh", games, timeout=1200)
        require(code == 0, f"the WSL system {WSL} couldn't export them: {[l for l in (out + err).splitlines() if 'FAIL' in l or 'rror' in l][:2]} (see from-linux.log)")
        def start(app, *args):
            code, out, err = self.exported_run("from-linux", app, "--headless", *args)
            require(code == 0, f"{app.name} exited with {code} (see from-linux.log)")
            require(not left_behind(out + err), f"{app.name} left something behind")
            return out + err
        for minor in tendon.ENGINES:
            done = self.other_system(games / minor / "sparks for windows" / "sparks.exe", games / minor / "nodes for windows" / "nodes.exe", start)
        return f"{done}, for {' and '.join(tendon.ENGINES)}; {names} listed functions exist"

    def other_godot(self):
        """`tendon.py --godot` builds for this Godot and leaves the game's sources alone. A library for one
        Godot is refused by the other, also if the descriptor doesn't say so."""
        clean = self.work / "clean"
        copy_sources(clean)
        hello = clean / "examples" / "hello"
        project = hello / "project"
        descriptor = project / "tendon.gdextension"
        # A game may have a folder with the name of the one for the bindings.
        more = hello / "src" / "generated" / "more.blood"
        more.parent.mkdir()
        more.write_text("namespace hello\n\npub fn more() -> i64 { 1 }\n", encoding="utf-8", newline="\n")
        greeter = hello / "src" / "hello.blood"
        text = greeter.read_text(encoding="utf-8")
        require(text.count("let i: i64 = 0") == 1, "could not change hello")
        greeter.write_text(text.replace("let i: i64 = 0", "let i: i64 = more() - 1"), encoding="utf-8", newline="\n")
        def sources():
            return {p: p.read_bytes() for p in clean.rglob("*.blood") if p.is_file() and "build" not in p.relative_to(clean).parts}
        before = sources()
        for mine, other in ((self.engine, tendon.DEFAULT), (tendon.DEFAULT, self.engine)):
            code, _, err = self.tendon("other", "build", hello, "--godot", mine.minor)
            require(code == 0, f"could not build for {mine.minor}: {err.strip().splitlines()[-1:]}")
            text = descriptor.read_text(encoding="utf-8")
            require(text.count(f'"{mine.minor}"') == 2, "the descriptor names another Godot")
            if mine is self.engine:
                require(sources() == before, "building for another Godot changed the sources")
            # In a project of its own each time, because .godot belongs to one version.
            def play(name, engine, allow):
                there = self.work / f"{name}-{mine.minor}"
                shutil.copytree(project, there, ignore=shutil.ignore_patterns(".godot"))
                if allow:
                    (there / descriptor.name).write_text(text.replace(f'"{mine.minor}"', f'"{other.minor}"'), encoding="utf-8")
                tendon.list_extensions(there)
                self.run("other", engine.binary, "--headless", "--path", there, *tendon.FIRST_SCAN)
                code, out, err = self.run("other", engine.binary, "--headless", "--path", there, "--quit-after", "30")
                out += err
                require(code == 0, f"Godot {engine.minor} exited with {code} with a library for {mine.minor}")
                if name == "right":
                    require("ERROR" not in out, f"hello for {mine.minor} reported an error")
                elif name == "forced":
                    require(f"this is Godot {other.minor}, but the extension was built for {mine.minor}" in out, f"Godot {other.minor} ran a library for {mine.minor}")
                else:
                    require("GDExtension" in out and "ERROR" in out, f"Godot {other.minor} didn't refuse a descriptor for {mine.minor}")
            with concurrent.futures.ThreadPoolExecutor(3) as pool:
                list(pool.map(lambda case: play(*case), (("right", mine, False), ("wrong", other, False), ("forced", other, True))))
        return f"{self.engine.minor} and {tendon.DEFAULT.minor} refuse each other's libraries, sources untouched"

    def release(self):
        """What tools/release.py uploads: the same archives twice, and every game in them starts."""
        def pack(number):
            """From its own copy of the sources, so both can run at once and the folder can't matter."""
            root = self.work / f"release-{number}"
            copy_sources(root)
            (root / "out").mkdir()
            return release.pack_games(root, "gate", root / "out")
        first = self.work / "release-1" / "out"
        try:
            with ROOM.take(False), concurrent.futures.ThreadPoolExecutor(2) as pool:
                made = list(pool.map(pack, (1, 2)))
        except tendon.Failed as e:
            raise Failed(f"packing failed: {str(e).splitlines()[-1]}")
        different = [f"{game}: {name}" for game in made[0] for name, digest in made[0][game]["files"].items() if made[1][game]["files"].get(name) != digest]
        require(not different, f"packing twice gives different files: {different}")
        require(all(made[0][game]["sha256"] == made[1][game]["sha256"] for game in made[0]), "packing twice gives different archives")
        for game, what in made[0].items():
            shutil.unpack_archive(first / what["archive"], first, **({} if WINDOWS else {"filter": "data"}))
            folder = first / re.sub(r"\.(zip|tar\.gz)$", "", what["archive"])
            require({p.name for p in (folder / "licenses").iterdir()} == {"Tendon.txt", "Blood.txt", "Godot.txt"}, f"{game} lacks license texts")
            self.app("release", folder / what["program"], "--quit-after", "120")
        return f"{len(made[0])} games, packed twice with the same result, unpacked and started"

    def benchmarks(self):
        """The numbers in the docs have to come from the compiler and the Godot that are released."""
        for system in SYSTEMS:
            for suite in ("calls", "swarm"):
                path = REPO / "docs" / "benchmarks" / BENCHMARK / f"{system}-{suite}.json"
                require(path.is_file(), f"no {path.relative_to(REPO)}; run tools/bench.py --record {BENCHMARK}")
                record = json.loads(path.read_text(encoding="utf-8"))
                require(record["blood"].startswith(f"blood {LOCK['blood']['version']} "), f"{path.name} used {record['blood']}")
                require(record["godot_sha256"] == LOCK["godot"][system]["binary_sha256"], f"{path.name} used another Godot")
        return f"{BENCHMARK}, both systems, with the pinned compiler and Godot"

    def inventory(self):
        report = inventory.scan(REPO)
        self.facts["source_lines"] = report["lines"]
        require(not report["violations"], "; ".join(report["violations"]))
        return ", ".join(f"{k} {v}" for k, v in sorted(report["lines"].items()))

    def evidence(self, phase):
        """Both systems must have passed with exactly these sources."""
        want = source_hash()
        for system in SYSTEMS:
            path = EVIDENCE / phase / f"{system}.json"
            require(path.is_file(), f"no {system} evidence: {path.relative_to(REPO)}")
            record = json.loads(path.read_text(encoding="utf-8"))
            require(record["system"] == system and record["phase"] == phase, f"{path.name} is mislabeled")
            require(record["source_sha256"] == want, f"{system} evidence is for different sources, record it again")
            steps = {r["step"]: r["ok"] for r in record["results"]}
            first, groups = self.steps(phase, system)
            require(set(steps) == {name for group in [first, *groups] for name, _ in group} and all(steps.values()),
                    f"{system} evidence is incomplete or failed")
        return "both systems"

    def steps(self, phase, system=SYSTEM):
        """The first group runs alone, in order. The others don't depend on each other, so as many as the
        machine can take run at the same time, and each works in its own copy of the sources."""
        first = [("toolchain", "toolchain"), ("inventory", "inventory")]
        groups = [
            [("check", "check"), ("test", "test"), ("lint", "lint")],
            [("failing test", "failing_test"), ("executable", "executable"), ("C ABI", "c_abi")],
        ]
        if phase != "H0":
            first += [("Godot", "godot_editor"), ("API dumps", "api_dumps")]
            groups[1] += [("generator", "generate"), ("struct layout", "layout"), ("C comparator", "comparator")]
            groups.append([("C harness", "harness"), ("editor", "editor"), ("scene", "scene"), ("misuse", "misuse"), ("launches", "launches")])
        if phase in ("P1", "P2", "P3"):
            groups += [[("swarm", "swarm"), ("puzzle game", "game_ui")], [("nodes", "nodes"), ("shutdown", "shutdown")], [("every method", "every")], [("editor plugin", "plugin"), ("herd", "herd")], [("reload", "reload")], [("package", "package"), ("game", "game")], [("3D game", "game_3d")], [("flock game", "game_flock")], [("docs", "docs"), ("changed API", "changed_api"), ("fuzz", "fuzz")]]
        if phase in ("P2", "P3"):
            first.append(("benchmarks", "benchmarks"))
            groups.append([("release", "release")])
        if phase == "P3":
            if system == "windows":
                groups += [[("for Linux", "for_linux")], [("from Linux", "from_linux")]]
            else:
                groups.append([("for Windows", "for_windows")])
            for minor in tendon.ENGINES:
                if minor == tendon.DEFAULT.minor:
                    continue
                first += [(f"{minor}: Godot", "godot_editor"), (f"{minor}: API dumps", "api_dumps"), (f"{minor}: bindings", "older_bindings")]
                groups += [[(f"{minor}: {name}", body) for name, body in group] for group in (
                    [("struct layout", "layout"), ("C harness", "harness"), ("editor", "editor"), ("scene", "scene"), ("misuse", "misuse")],
                    [("nodes", "nodes")], [("every method", "every")], [("editor plugin", "plugin"), ("herd", "herd")], [("shutdown", "shutdown")], [("reload", "reload")], [("other Godot", "other_godot")], [("game", "game")],
                    [("3D game", "game_3d")], [("puzzle game", "game_ui")], [("flock game", "game_flock")], [("for Linux", "for_linux") if system == "windows" else ("for Windows", "for_windows")])]
        return first, groups

    def of(self, name):
        """The gate for the Godot in a step's name."""
        return self.on(name.split(":")[0]) if ":" in name else self

    def run_steps(self, phase, only=()):
        first, groups = self.steps(phase)
        if only:
            groups = [g for g in groups if any(fnmatch.fnmatch(name, o) for name, _ in g for o in only)]
            require(groups, f"no step is called {' or '.join(only)}")
        if not all([self.step(name, getattr(self.of(name), body)) for name, body in first]):
            return False

        def run_group(number):
            twin = copy.copy(self.of(groups[number][0][0]))
            twin.use_sources(self.work / f"group{number}")
            return all([twin.step(name, getattr(twin, body)) for name, body in groups[number]])

        # Everything at once on a small machine makes single steps so slow that they run into their timeout.
        with concurrent.futures.ThreadPoolExecutor(max(3, (os.cpu_count() or 1) // 2)) as pool:
            return all(list(pool.map(run_group, range(len(groups)))))

    def record(self, phase):
        path = EVIDENCE / phase / f"{SYSTEM}.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        data = {
            "phase": phase,
            "system": SYSTEM,
            "date": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "os": platform.platform(),
            "python": platform.python_version(),
            "source_sha256": source_hash(),
            **self.facts,
            "results": self.results,
        }
        path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
        print(f"recorded {path.relative_to(REPO)}")


def copy_sources(work):
    work.mkdir(exist_ok=True)
    for name in SOURCES:
        source = REPO / name
        if source.is_dir():
            shutil.copytree(source, work / name, ignore=shutil.ignore_patterns(*BUILT))
        else:
            shutil.copy(source, work / name)


def build_c(gate, source, lib, *flags):
    lib.parent.mkdir(exist_ok=True)
    extra = [] if WINDOWS else ["-fPIC", "-lm"]
    gate.cc(f"c-{lib.parent.parent.name}", *C_FLAGS, "-shared", "-Wno-cast-function-type", *flags, source, *extra, "-o", lib)


def build_comparator(gate, project):
    lib = project / "bin" / ("node_probe.dll" if WINDOWS else "libnode_probe.so")
    build_c(gate, gate.work / "probes" / "node" / "comparator" / "comparator.c", lib)


def build_swarm(gate, variant):
    """Makes a project with one version of the movers, and lets the editor import it."""
    source = gate.work / "probes" / "swarm"
    project = gate.work / f"swarm-{variant}"
    shutil.copytree(source / "project", project)
    # The SDK's movers have a script of their own, which the others can't load.
    if variant == "sdk":
        (project / "sdk.gd").replace(project / "native.gd")
    else:
        (project / "sdk.gd").unlink()
    if variant == "blood":
        gate.blood_library("swarm", project / "bin", header=False)
    elif variant == "sdk":
        lib = gate.blood_library("crowd", project / "bin", header=False)
        lib.rename(lib.with_name(lib.name.replace("crowd", "swarm")))
    elif variant == "gdscript":
        (project / "tendon.gdextension").unlink()
        (project / "native.gd").unlink()
    else:
        lib = project / "bin" / ("swarm.dll" if WINDOWS else "libswarm.so")
        build_c(gate, source / "comparator.c", lib, *(["-DUNCHECKED"] if variant == "unchecked" else []))
    gate.play(f"swarm-{variant}", *tendon.FIRST_SCAN, project=project)
    return project


def main():
    parser = argparse.ArgumentParser(description="Tendon verification gate")
    parser.add_argument("--phase", choices=["H0", "P0", "P1", "P2", "P3"], default="P3")
    parser.add_argument("--quick", action="store_true", help="skip the evidence check for the other system")
    parser.add_argument("--only", nargs="+", metavar="STEP", help="only the groups with these steps, such as nodes or '4.7: *'. Proves nothing about the phase")
    parser.add_argument("--record", action="store_true", help="save this machine's result under docs/evidence")
    parser.add_argument("--games", type=Path, help="where the step 'for Windows' puts what it makes")
    args = parser.parse_args()
    if args.only and args.record:
        parser.error("--only is not a whole phase, so it can't be recorded")

    if platform.machine().lower() not in ("amd64", "x86_64"):
        print(f"FAIL  unsupported machine: {platform.machine()}")
        return 1

    with tempfile.TemporaryDirectory(prefix="tendon-gate-", ignore_cleanup_errors=True) as tmp:
        work = Path(tmp).resolve() / "work"
        work.mkdir()
        gate = Gate(work, "from-linux", args.games) if args.games else Gate(work)
        passed = gate.run_steps(args.phase, args.only)
        if passed and args.record:
            gate.record(args.phase)
        if passed and not args.quick and not args.only:
            passed = gate.step("evidence", lambda: gate.evidence(args.phase))

    print(f"\n{args.phase} {'part' if args.only else 'quick check' if args.quick else 'gate'} on {SYSTEM}: {'PASSED' if passed else 'FAILED'}")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
