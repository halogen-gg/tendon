"""Times the Blood extensions against the same ones in C and GDScript, in Godot's release template.

    python tools/bench.py                   both suites, raw data in build/bench/<system>-<suite>.json
    python tools/bench.py --suite swarm     10,000 moving nodes, the realistic workload
    python tools/bench.py --suite calls     single calls, the P0 baseline
    python tools/bench.py --record NAME     also save the result under docs/benchmarks/NAME
    python tools/bench.py --against v1.5.0  compare with that version, and not with the last release. Or with `none`

The SDK of the last release is built again and takes its turn too, because the same program can be 5% slower on
another day. Each round runs one session per version, in random order, so none always follows the same one. In the swarm suite the
others only join every fourth round: 6 rounds once made us report 4% where 24 or more showed at most 2%, but 24 of all six versions
would take four minutes. A session does 2 warmups and 20 trials, and its very first trial is reported as the cold one. Needs `tools/setup_godot.py --templates`. Every
number is kept, slower ones included. Leave the machine alone while it runs.

On Windows, sessions run at high priority on the fastest kind of core only. Some CPUs mix fast and slow
cores, and moving between them changes the time by a factor of two.
"""

import argparse
import concurrent.futures
import copy
import datetime
import io
import json
import math
import os
import platform
import random
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import tempfile
import time
import tomllib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gate as g
import tendon

SUITES = {"calls": ("sdk", "blood", "c"), "swarm": g.SWARM}
ROUNDS = {"calls": 12, "swarm": 24}
# Versions other than the two SDKs join every so many rounds.
EVERY = {"calls": 1, "swarm": 4}
STARTS = 20
TITLES = {"sdk": "Blood SDK", "blood": "Blood", "c": "C", "unchecked": "C, no checks", "gdscript": "GDScript", "before": "SDK before"}


def fast_cores():
    """Affinity mask of the logical processors in the highest efficiency class."""
    import ctypes
    from ctypes import wintypes
    query = ctypes.WinDLL("kernel32", use_last_error=True).GetLogicalProcessorInformationEx
    query.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.POINTER(wintypes.DWORD)]
    size = wintypes.DWORD()
    query(0, None, ctypes.byref(size))
    data = ctypes.create_string_buffer(size.value)
    g.require(query(0, data, ctypes.byref(size)), "could not list the processor cores")
    raw, at, masks = data.raw, 0, {}
    while at < size.value:
        # Relationship, Size, Flags, EfficiencyClass, 20 reserved bytes, GroupCount, then Mask.
        length = int.from_bytes(raw[at + 4:at + 8], "little")
        kind = raw[at + 9]
        masks[kind] = masks.get(kind, 0) | int.from_bytes(raw[at + 32:at + 40], "little")
        at += length
    return masks[max(masks)]


def run_session(cmd, env):
    """Returns the output, the seconds it took and the peak resident memory in bytes."""
    start = time.perf_counter()
    if g.WINDOWS:
        import ctypes
        from ctypes import wintypes

        class Counters(ctypes.Structure):
            _fields_ = [("cb", wintypes.DWORD), ("faults", wintypes.DWORD), ("peak", ctypes.c_size_t)] + [
                (f"other{i}", ctypes.c_size_t) for i in range(7)]

        process = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                   creationflags=subprocess.HIGH_PRIORITY_CLASS)
        pin = ctypes.WinDLL("kernel32").SetProcessAffinityMask
        pin.argtypes = [wintypes.HANDLE, ctypes.c_size_t]
        g.require(pin(int(process._handle), fast_cores()), "could not choose the processor cores")
        try:
            out = process.communicate(timeout=120)[0]
        except subprocess.TimeoutExpired:
            process.kill()  # Godot may be waiting behind an error window.
            raise
        seconds = time.perf_counter() - start
        counters = Counters(cb=ctypes.sizeof(Counters))
        query = ctypes.WinDLL("psapi").GetProcessMemoryInfo
        query.argtypes = [wintypes.HANDLE, ctypes.POINTER(Counters), wintypes.DWORD]
        g.require(query(int(process._handle), ctypes.byref(counters), counters.cb), "could not read memory use")
        return process.returncode, out.decode("utf-8", "replace"), seconds, counters.peak
    with tempfile.TemporaryFile() as log:
        process = subprocess.Popen(cmd, env=env, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
        _, status, usage = os.wait4(process.pid, 0)
        process.returncode = os.waitstatus_to_exitcode(status)
        seconds = time.perf_counter() - start
        log.seek(0)
        return process.returncode, log.read().decode("utf-8", "replace"), seconds, usage.ru_maxrss * 1024


def p95(values):
    return statistics.quantiles(values, n=20, method="inclusive")[-1]


def earlier(gate, version):
    """A gate with the sources of `version`, a tag or commit. Returns it with the commit."""
    def git(*args):
        done = subprocess.run(["git", "-c", "safe.directory=*", "-c", "core.autocrlf=false", "-C", str(g.REPO), *args], capture_output=True)
        g.require(done.returncode == 0, f"git {args[0]}: {done.stderr.decode(errors='replace').strip()}. Use --against none to go without")
        return done.stdout
    if version == "last":
        version = git("describe", "--tags", "--abbrev=0", "--match", "v*").decode().strip()
    commit = git("rev-parse", "--verify", f"{version}^{{commit}}").decode().strip()
    old = copy.copy(gate)
    old.work = gate.work.with_name("before")
    with tarfile.open(fileobj=io.BytesIO(git("archive", "--format=tar", commit))) as files:
        files.extractall(old.work, filter="data")
    # Another compiler would be part of the difference, and only this one is installed.
    def compiler(folder):
        locked = tomllib.loads((folder / "toolchains.lock").read_text(encoding="utf-8"))
        patches = sorted(p.read_bytes().replace(b"\r\n", b"\n") for p in (folder / "patches").rglob("*") if p.is_file())
        return locked["blood"], locked["llvm"], patches
    g.require(compiler(old.work) == compiler(g.REPO), f"{version} used another compiler. Use --against none, or a version with this one")
    # The same script times both.
    for name in ("node", "swarm"):
        shutil.rmtree(old.work / "probes" / name / "project")
        shutil.copytree(gate.work / "probes" / name / "project", old.work / "probes" / name / "project")
    old.project = old.work / "probes" / "node" / "project"
    # Up to 1.6.0, games were linked with Microsoft's libraries only.
    if not (old.work / "tools" / "windows" / "vcruntime.def").is_file():
        old.libraries = {}
    old.logs = gate.logs / "before"
    old.logs.mkdir(exist_ok=True)
    return old, {"version": version, "commit": commit}


def build_apps(new, old, suite, variants, template):
    def build(name):
        gate, variant = (old, "sdk") if name == "before" else (new, name)
        if suite == "swarm":
            project = g.build_swarm(gate, variant)
        else:
            project = gate.work / f"calls-{variant}"
            shutil.copytree(gate.project, project)
            # A release template ignores --script, so the benchmark is the main scene.
            settings = project / "project.godot"
            settings.write_text(settings.read_text(encoding="utf-8").replace("main.tscn", "bench.tscn"), encoding="utf-8")
            if variant == "blood":
                gate.blood_library("node_probe", project / "bin")
            elif variant == "sdk":
                lib = gate.blood_library("crowd", project / "bin", header=False)
                lib.rename(lib.with_name(lib.name.replace("crowd", "node_probe")))
            else:
                g.build_comparator(gate, project)
            gate.play(f"calls-{variant}", *tendon.FIRST_SCAN, project=project)
        return export(gate, project, gate.work / f"app-{suite}-{variant}", template)
    with concurrent.futures.ThreadPoolExecutor(len(variants)) as pool:
        return dict(zip(variants, pool.map(build, variants)))


def session(gate, app, variant, *args):
    code, out, seconds, peak = run_session([str(app), "--headless", "--fixed-fps", "60", *args], gate.env)
    line = next((l for l in out.splitlines() if l.startswith("BENCH ")), None)
    g.require(code == 0 and line, f"{variant} session failed (exit {code}):\n{out[-2000:]}")
    data = json.loads(line[6:])
    g.require(data["ok"] and not data["debug"], "wrong results, or not a release build")
    g.require(data["native"] == (variant != "gdscript"), f"{variant} did not run its own code")
    return {"variant": variant, "seconds": seconds, "peak_rss": peak, "ns": data.get("ns")}


def spread(values):
    return {"median": statistics.median(values), "p95": p95(values), "trials": len(values)}


def change(before, after):
    """How much more time `after` takes, as the median over the rounds, and where that lies with 95% certainty.
    Half of all rounds are below the true median, so how many are says how far off ours can be."""
    changes = sorted(b / a - 1 for a, b in zip(before, after, strict=True))
    n, skip = len(changes), 0
    while 2 * sum(math.comb(n, i) for i in range(skip + 1)) / 2 ** n <= 0.05:
        skip += 1
    g.require(skip > 0, f"{n} rounds are too few")
    return {"median": statistics.median(changes), "low": changes[skip - 1], "high": changes[-skip]}


def summarize(suite, variants, sessions, starts):
    of = {v: [s for s in sessions if s["variant"] == v] for v in variants}
    summary = {}
    for name in of["sdk"][0]["ns"]:
        row = {}
        # The handwritten Blood node has no properties.
        for v in (v for v in variants if name in of[v][0]["ns"]):
            row[v] = spread([t for s in of[v] for t in s["ns"][name]["warm"]])
            row[v]["cold"] = statistics.median(s["ns"][name]["cold"] for s in of[v])
        row["sdk_ratio"] = row["sdk"]["median"] / row["c"]["median"]
        if "before" in row:
            row["since"] = change(*([statistics.median(s["ns"][name]["warm"]) for s in of[v]] for v in ("before", "sdk")))
        if "blood" not in row:
            summary[name] = row
            continue
        row["ratio"] = row["blood"]["median"] / row["c"]["median"]
        # One ratio per round shows whether a small difference is real or noise.
        row["round_ratios"] = [statistics.median(b["ns"][name]["warm"]) / statistics.median(c["ns"][name]["warm"])
                               for b, c in zip(of["blood"], of["c"])]
        summary[name] = row
    if suite == "calls":
        # The GDScript loop costs the same for all and hides part of the difference, so take it off.
        for name, row in summary.items():
            if name.endswith(("call", "argument", "update", "read")):
                net = {v: row[v]["median"] - summary["empty_loop"][v]["median"] for v in SUITES[suite] if v in row}
                row["net_ratios"] = {v: net[v] / net["c"] for v in net if v != "c"}
    print(f"\n{suite}, ns per operation: median (p95, cold)")
    print(f"{'':<16}" + "".join(f"{TITLES[v]:>26}" for v in variants) + "   compared with C, SDK / Blood (net)" + ("; SDK since before" if "before" in variants else ""))
    for name, row in summary.items():
        cells = "".join((f"{row[v]['median']:>10.2f} ({row[v]['p95']:.2f}, {row[v]['cold']:.2f})" if v in row else "-").rjust(26) for v in variants)
        net = " (" + " / ".join(f"{x:.2f}" for x in row["net_ratios"].values()) + ")" if "net_ratios" in row else ""
        print(f"{name:<16}{cells}   {row['sdk_ratio']:.2f} / {row.get('ratio', 0):.2f}{net}{since(row)}")
    memory = {v: statistics.median(s["peak_rss"] for s in of[v]) for v in variants}
    print(f"{'peak memory':<16}" + "".join(f"{memory[v] / 2**20:>22.1f} MiB" for v in variants))
    result = {"operations": summary, "peak_rss": memory}
    if starts:
        result["start_seconds"] = {v: spread([s["seconds"] for s in starts if s["variant"] == v]) for v in variants}
        print(f"{'cold start':<16}" + "".join(f"{result['start_seconds'][v]['median'] * 1000:>23.0f} ms" for v in variants))
    return result


def since(row):
    return "; {median:+.1%} ({low:+.1%} to {high:+.1%})".format(**row["since"]) if "since" in row else ""


def main():
    parser = argparse.ArgumentParser(description="Tendon benchmark")
    parser.add_argument("--suite", choices=sorted(SUITES), help="run only this one")
    parser.add_argument("--record", metavar="NAME", help="save the result under docs/benchmarks/NAME")
    parser.add_argument("--against", metavar="VERSION", default="last", help="a tag or commit to compare the SDK with, or none. Normally the last release")
    args = parser.parse_args()
    g.require(not args.record or re.fullmatch(r"[\w.-]+", args.record), "NAME is a plain directory name")
    template = tendon.DEFAULT.template
    g.require(template.is_file(), f"no release template at {template}; run tools/setup_godot.py --templates")

    with tempfile.TemporaryDirectory(prefix="tendon-bench-", ignore_cleanup_errors=True) as tmp:
        work = Path(tmp).resolve() / "work"
        g.copy_sources(work)
        gate = g.Gate(work, logs="bench-logs")
        for name, step in (("toolchain", gate.toolchain), ("Godot", gate.godot_editor), ("API dumps", gate.api_dumps)):
            if not gate.step(name, step):
                return 1
        old, before = (None, None) if args.against == "none" else earlier(gate, args.against)
        for suite in [args.suite] if args.suite else SUITES:
            variants = SUITES[suite] + (("before",) if old else ())
            apps = build_apps(gate, old, suite, variants, template)
            starts = []
            if suite == "swarm":
                for _ in range(STARTS):
                    starts += [session(gate, apps[v], v, "--", "start") for v in variants]
            sessions = []
            for number in range(ROUNDS[suite]):
                turn = variants if number % EVERY[suite] == 0 else [v for v in variants if old and v in ("sdk", "before")]
                for v in random.sample(turn, len(turn)):
                    sessions.append({"round": number, **session(gate, apps[v], v)})
            report = {
                "suite": suite,
                "date": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
                "system": g.SYSTEM, "os": platform.platform(), "cpu": cpu_name(), "cores": os.cpu_count(),
                "source_sha256": g.source_hash(), "before": before, **gate.facts, "godot_runtime": template.name,
                "blood_build": " ".join(("blood build --emit cdylib", *g.LTO)), "c_build": " ".join(("clang", *g.C_FLAGS, "-shared")),
                "summary": summarize(suite, variants, sessions, starts), "sessions": sessions, "starts": starts,
            }
            save(report, g.REPO / "build" / "bench" / f"{g.SYSTEM}-{suite}.json")
            if args.record:
                save(report, g.REPO / "docs" / "benchmarks" / args.record / f"{g.SYSTEM}-{suite}.json")
    return 0


def save(report, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    # Four digits are plenty, and keep the raw data small.
    short = json.loads(json.dumps(report), parse_float=lambda x: float(f"{float(x):.4g}"))
    path.write_text(json.dumps(short) + "\n", encoding="utf-8", newline="\n")
    print(path.relative_to(g.REPO).as_posix())


def export(gate, project, folder, template):
    """Exports the project with the release template, so there is no editor code in the timing."""
    folder.mkdir()
    app = folder / ("probe.exe" if g.WINDOWS else "probe")
    (project / "export_presets.cfg").write_text(tendon.presets(template), encoding="utf-8")
    gate.play(f"export-{folder.name}", "--export-release", "release", str(app), project=project)
    g.require(app.is_file(), "the export produced nothing, see the export log")
    return app


def cpu_name():
    if g.WINDOWS:
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0") as key:
            return winreg.QueryValueEx(key, "ProcessorNameString")[0].strip()
    for line in Path("/proc/cpuinfo").read_text().splitlines():
        if line.startswith("model name"):
            return line.split(":", 1)[1].strip()
    return "unknown"


if __name__ == "__main__":
    try:
        sys.exit(main())
    except g.Failed as e:
        sys.exit(f"FAIL  {e}")
