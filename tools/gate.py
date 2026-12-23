"""Tendon's verification gate.

    python tools/gate.py --quick              checks for this machine only
    python tools/gate.py --phase H0           full phase gate, also needs evidence from both systems
    python tools/gate.py --phase H0 --record  same, and saves this machine's result as evidence

Exits 0 only if every required step ran and passed. Logs go to build/gate/<system>/.
"""

import argparse
import datetime
import hashlib
import json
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
import inventory
import lock

REPO = Path(__file__).resolve().parent.parent
WINDOWS = sys.platform == "win32"
SYSTEM = "windows" if WINDOWS else "linux"
SYSTEMS = ("linux", "windows")
EVIDENCE = REPO / "docs" / "evidence"
TOOLCHAIN = Path(os.environ.get("TENDON_TOOLCHAIN") or REPO / ".toolchain")
LOCK = lock.load()

# What gets copied to a clean directory and built there.
SOURCES = ("workspace.blood", "probes", "fixtures")
MIN_TESTS = 3
SMOKE_OUTPUT = "tendon smoke: ok 4, too big 101, len 3\n"


class Failed(Exception):
    pass


def require(ok, message):
    if not ok:
        raise Failed(message)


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
    for path in sorted(p for p in files if p.is_file()):
        if {".blood", "__pycache__"} & set(path.relative_to(REPO).parts):
            continue
        digest.update(path.relative_to(REPO).as_posix().encode() + b"\0")
        digest.update(path.read_bytes().replace(b"\r\n", b"\n") + b"\0")
    return digest.hexdigest()


class Gate:
    def __init__(self, work):
        self.work = work
        self.logs = REPO / "build" / "gate" / SYSTEM
        shutil.rmtree(self.logs, ignore_errors=True)
        self.logs.mkdir(parents=True)
        self.results = []
        self.facts = {}
        self.blood = TOOLCHAIN / SYSTEM / "blood" / ("blood.exe" if WINDOWS else "blood")
        self.env = dict(os.environ)
        for name in ("BLOOD_DB", "BLOOD_STD_STORE"):
            self.env.pop(name, None)
        # Never accept a cached test verdict as proof that a test ran.
        self.env["BLOOD_NO_VERDICT_CACHE"] = "1"
        if WINDOWS:
            llvm = TOOLCHAIN / f"llvm-{LOCK['llvm']['version']}" / "bin"
            self.clang = str(llvm / "clang.exe")
            self.env["PATH"] = f"{llvm}{os.pathsep}{self.env['PATH']}"
            self.env["BLOOD_CC"] = self.clang
        else:
            self.clang = os.environ.get("BLOOD_CC") or shutil.which("clang") or "clang"

    def step(self, name, body):
        start = time.monotonic()
        try:
            detail, ok = body() or "", True
        except (Failed, OSError, subprocess.TimeoutExpired) as e:
            detail, ok = str(e), False
        seconds = round(time.monotonic() - start, 2)
        self.results.append({"step": name, "ok": ok, "seconds": seconds, "detail": detail})
        print(f"{'PASS' if ok else 'FAIL'}  {name:<18} {seconds:6.2f}s  {detail}", flush=True)
        return ok

    def run(self, log, *cmd, cwd=None, timeout=300):
        """Runs a command and logs it. The caller judges the exit code."""
        cmd = [str(c) for c in cmd]
        done = subprocess.run(cmd, cwd=cwd or self.work, env=self.env, timeout=timeout,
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
        want = LOCK["blood"][SYSTEM]["binary_sha256"]
        require(self.facts["blood_sha256"] == want, f"compiler hash {self.facts['blood_sha256']} is not the pinned {want}")
        store = self.blood.parent / "std-store" / "sysroot.k2"
        require(store.is_file(), f"missing standard library store: {store}")
        out, _ = self.ok("toolchain", self.clang, "--version")
        self.facts["clang"] = out.splitlines()[0]
        major = int(re.search(r"version (\d+)", out).group(1))
        require(major >= 16, f"Blood needs Clang 16+, found {major}")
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
        out, _ = self.ok("c-abi", driver)
        passed = out.count("PASS ")
        require(passed == 7 and "FAIL" not in out, f"expected 7 checks to pass, got {passed}")
        return f"{passed} checks from C"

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
            require(set(steps) == {name for name, _ in self.steps()} and all(steps.values()),
                    f"{system} evidence is incomplete or failed")
        return "both systems"

    def steps(self):
        return [
            ("toolchain", self.toolchain),
            ("inventory", self.inventory),
            ("check", self.check),
            ("test", self.test),
            ("lint", self.lint),
            ("failing test", self.failing_test),
            ("executable", self.executable),
            ("C ABI", self.c_abi),
        ]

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


def main():
    parser = argparse.ArgumentParser(description="Tendon verification gate")
    parser.add_argument("--phase", choices=["H0", "P0", "P1", "P2"], default="H0")
    parser.add_argument("--quick", action="store_true", help="skip the evidence check for the other system")
    parser.add_argument("--record", action="store_true", help="save this machine's result under docs/evidence")
    args = parser.parse_args()

    if args.phase != "H0":
        print(f"FAIL  the {args.phase} gate has not been written yet")
        return 1
    if platform.machine().lower() not in ("amd64", "x86_64"):
        print(f"FAIL  unsupported machine: {platform.machine()}")
        return 1

    with tempfile.TemporaryDirectory(prefix="tendon-gate-", ignore_cleanup_errors=True) as tmp:
        work = Path(tmp).resolve()
        for name in SOURCES:
            source = REPO / name
            if source.is_dir():
                shutil.copytree(source, work / name, ignore=shutil.ignore_patterns(".blood"))
            else:
                shutil.copy(source, work / name)
        gate = Gate(work)
        passed = True
        for name, body in gate.steps():
            passed &= gate.step(name, body)
            if name == "toolchain" and not passed:
                break
        if passed and args.record:
            gate.record(args.phase)
        if passed and not args.quick:
            passed = gate.step("evidence", lambda: gate.evidence(args.phase))

    print(f"\n{args.phase} {'quick check' if args.quick else 'gate'} on {SYSTEM}: {'PASSED' if passed else 'FAILED'}")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
