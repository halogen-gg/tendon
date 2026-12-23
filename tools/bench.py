"""Times the Blood extension against the same extension in C, inside Godot's release template.

    python tools/bench.py             print a summary, raw data in build/bench/<system>.json
    python tools/bench.py --record    also save it as a baseline under docs/benchmarks

Each round runs one session per library, swapping which goes first. A session does 2 warmups and 20
trials. Needs `tools/setup_godot.py --templates`. Every number is reported, slower ones included.
"""

import argparse
import datetime
import json
import os
import platform
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gate as g

ROUNDS = 4
VARIANTS = ("blood", "c")


def run_session(cmd, env):
    """Returns the output, the seconds it took and the peak resident memory in bytes."""
    start = time.perf_counter()
    if g.WINDOWS:
        import ctypes
        from ctypes import wintypes

        class Counters(ctypes.Structure):
            _fields_ = [("cb", wintypes.DWORD), ("faults", wintypes.DWORD), ("peak", ctypes.c_size_t)] + [
                (f"other{i}", ctypes.c_size_t) for i in range(7)]

        process = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
        out = process.communicate(timeout=120)[0]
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


def main():
    parser = argparse.ArgumentParser(description="Tendon benchmark")
    parser.add_argument("--record", action="store_true", help="save the result under docs/benchmarks")
    args = parser.parse_args()
    template = g.TOOLCHAIN / "godot" / g.SYSTEM / g.LOCK["godot"][g.SYSTEM]["template"]
    g.require(template.is_file(), f"no release template at {template}; run tools/setup_godot.py --templates")

    with tempfile.TemporaryDirectory(prefix="tendon-bench-", ignore_cleanup_errors=True) as tmp:
        work = Path(tmp).resolve()
        for name in g.SOURCES:
            source = g.REPO / name
            if source.is_dir():
                shutil.copytree(source, work / name, ignore=shutil.ignore_patterns(".blood"))
            else:
                shutil.copy(source, work / name)
        gate = g.Gate(work, logs="bench-logs")
        for name, step in (("toolchain", gate.toolchain), ("Godot", gate.godot_editor), ("API dumps", gate.api_dumps)):
            if not gate.step(name, step):
                return 1
        apps = {}
        for variant in VARIANTS:
            project = work / f"project-{variant}"
            shutil.copytree(gate.project, project)
            # A release template ignores --script, so the benchmark is the main scene.
            settings = project / "project.godot"
            settings.write_text(settings.read_text(encoding="utf-8").replace("main.tscn", "bench.tscn"), encoding="utf-8")
            if variant == "blood":
                gate.blood_library("node_probe", project / "bin")
            else:
                g.build_comparator(gate, project)
            gate.play("bench", "--editor", "--quit-after", "60", project=project)
            apps[variant] = export(gate, project, work / f"app-{variant}", template)

        sessions = []
        for number in range(ROUNDS):
            for variant in VARIANTS if number % 2 == 0 else VARIANTS[::-1]:
                code, out, seconds, peak = run_session([str(apps[variant]), "--headless"], gate.env)
                line = next((l for l in out.splitlines() if l.startswith("BENCH ")), None)
                g.require(code == 0 and line, f"{variant} session failed (exit {code}):\n{out[-2000:]}")
                data = json.loads(line[6:])
                g.require(data["ok"] and not data["debug"], "wrong results, or not a release build")
                sessions.append({"variant": variant, "round": number, "seconds": seconds, "peak_rss": peak, "ns": data["ns"]})

    summary = {}
    print(f"\n{'ns per operation':<18}{'Blood p50':>11}{'p95':>9}{'C p50':>11}{'p95':>9}{'ratio':>8}{'net':>8}")
    for name in sessions[0]["ns"]:
        row = {}
        for variant in VARIANTS:
            values = [v for s in sessions if s["variant"] == variant for v in s["ns"][name]]
            row[variant] = {"median": statistics.median(values), "p95": p95(values), "trials": len(values)}
        row["ratio"] = row["blood"]["median"] / row["c"]["median"]
        summary[name] = row
    # The GDScript loop costs the same for both and hides part of the difference, so take it off.
    for name, row in summary.items():
        net = [row[v]["median"] - summary["empty_loop"][v]["median"] for v in VARIANTS]
        row["net_ratio"] = net[0] / net[1] if name.endswith(("call", "argument")) else None
        shown = f"{row['net_ratio']:.2f}" if row["net_ratio"] else "-"
        print(f"{name:<18}{row['blood']['median']:>11.1f}{row['blood']['p95']:>9.1f}"
              f"{row['c']['median']:>11.1f}{row['c']['p95']:>9.1f}{row['ratio']:>8.2f}{shown:>8}")
    for variant in VARIANTS:
        peak = statistics.median(s["peak_rss"] for s in sessions if s["variant"] == variant)
        summary[f"{variant}_peak_rss"] = peak
        print(f"{variant} peak memory: {peak / 2**20:.1f} MiB")

    report = {
        "date": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "system": g.SYSTEM, "os": platform.platform(), "cpu": cpu_name(), "cores": os.cpu_count(),
        "source_sha256": g.source_hash(), **gate.facts, "godot_runtime": template.name,
        "blood_build": "blood build --emit cdylib (default release build)", "c_build": "clang -O2 -shared",
        "summary": summary, "sessions": sessions,
    }
    paths = [g.REPO / "build" / "bench" / f"{g.SYSTEM}.json"]
    if args.record:
        paths.append(g.REPO / "docs" / "benchmarks" / "P0" / f"{g.SYSTEM}.json")
    for path in paths:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(report) + "\n", encoding="utf-8", newline="\n")
        print(path.relative_to(g.REPO).as_posix())
    return 0


def export(gate, project, folder, template):
    """Exports the project with the release template, so there is no editor code in the timing."""
    folder.mkdir()
    name = "Windows Desktop" if g.WINDOWS else "Linux"
    app = folder / ("probe.exe" if g.WINDOWS else "probe")
    (project / "export_presets.cfg").write_text(f'''[preset.0]
name="release"
platform="{name}"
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
''', encoding="utf-8")
    gate.play("bench", "--export-release", "release", str(app), project=project)
    g.require(app.is_file(), "the export produced nothing, see bench.log")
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
