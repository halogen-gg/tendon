"""Feeds the generator broken and strange input. The same seed makes the same input.

    python tools/fuzz.py GENERATOR --dumps FOLDER [--seeds 1000] [--first 0]

GENERATOR is the built `tendon` program, FOLDER holds extension_api.json and gdextension_interface.json.
Every input has to be accepted or refused in one line that says why. What is accepted has to be written
as Blood that parses. A seed that fails is printed, and its input is kept if you pass --keep FOLDER."""

import argparse
import concurrent.futures
import json
import os
import random
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import tendon

REPO = Path(__file__).resolve().parent.parent
GAMES = ("probes/nodes", "probes/crowd", "probes/herd", "examples/lanterns", "examples/switchboard")
TEXTS = ("", " ", "a b", "1x", "self", "fn", "Ünï", 'a"b', "$x", "${x}", "\\", "\n", 'a"); evil(', "x" * 5000, "a.b", "a.b.c",
         "match", "in", "is", "as", "pub", "type", "needs", "fails", "service", "unsafe", "use", "extern", "where", "None", "x" * 101, "x" * 100, "nodes.match", "is.Is", "in.x",
         "Node", "NoSuch", "int", "Array", "String", "Object", "ready", "process", "_ready", "1,2", "*.txt", "\0")
VALUES = (None, True, -1, 0, 1e308, 2**63, "", [], {}, [[]], {"name": "x"})
# One in this many inputs is a changed API dump. Those are 7 MB.
DUMP_EVERY = 20
VERSION = tendon.DEFAULT.lock["version"]


def spots(value, path=()):
    """The path to everything inside a JSON value."""
    if isinstance(value, (dict, list)):
        for key in value if isinstance(value, dict) else range(len(value)):
            yield (*path, key)
            yield from spots(value[key], (*path, key))


def at(value, path):
    for key in path:
        value = value[key]
    return value


def copy(value):
    return json.loads(json.dumps(value))


def mutate(value, r):
    """Changes one to three things: removes, replaces, repeats, renames or moves them."""
    value = copy(value)
    for _ in range(r.randint(1, 3)):
        paths = list(spots(value))
        if not paths:
            break
        path = r.choice(paths)
        inside, key = at(value, path[:-1]), path[-1]
        what = r.randrange(8)
        if what == 0:
            del inside[key]
        elif what == 1:
            inside[key] = r.choice(VALUES)
        elif what == 2 and isinstance(inside, list):
            inside.insert(key, copy(inside[key]))
        elif what == 3 and isinstance(inside, dict):
            inside[r.choice(["name", "type", "default", "unknown"])] = inside.pop(key)
        elif what == 4:
            inside[key] = copy(at(value, r.choice(paths)))
        else:
            # The type stays right, so this gets past the JSON reader.
            texts = [p for p in paths if isinstance(at(value, p), str)]
            if texts:
                path = r.choice(texts)
                at(value, path[:-1])[path[-1]] = r.choice(TEXTS)
    return value


def garble(data, r):
    """Damages one text in four, at the level of bytes."""
    what = r.randrange(12)
    where = r.randrange(len(data))
    if what == 0:
        return data[:where]
    if what == 1:
        data = bytearray(data)
        for _ in range(3):
            data[r.randrange(len(data))] = r.randrange(256)
        return bytes(data)
    if what == 2:
        return data[:where] + r.choice([b"[", b"{", b'"', b"\0", b"\xff", b"[" * 20000, b"1e999", b"\\ud800"]) + data[where:]
    return data


def to_bytes(value):
    return json.dumps(value, ensure_ascii=False).encode()


class Fuzz:
    def __init__(self, generator, dumps):
        self.generator = generator
        self.games = [json.loads((REPO / g / "nodes.json").read_text(encoding="utf-8")) for g in GAMES]
        self.known = json.loads((REPO / "sdk" / "generated" / "callbacks.json").read_text(encoding="utf-8"))
        self.interface = dumps / "gdextension_interface.json"
        # Each entry as text, so a seed only has to rewrite the one it changes.
        api = json.loads((dumps / "extension_api.json").read_text(encoding="utf-8"))
        self.api = {k: [to_bytes(x) for x in v] if isinstance(v, list) else to_bytes(v) for k, v in api.items()}

    def dump(self, r):
        parts = {k: list(v) if isinstance(v, list) else v for k, v in self.api.items()}
        for _ in range(r.randint(1, 3)):
            key = r.choice(list(parts))
            if isinstance(parts[key], list) and parts[key]:
                i = r.randrange(len(parts[key]))
                parts[key][i] = to_bytes(mutate(json.loads(parts[key][i]), r))
            elif r.random() < 0.3:
                del parts[key]
            elif not isinstance(parts[key], list):
                parts[key] = to_bytes(mutate(json.loads(parts[key]), r))
        body = b",".join(to_bytes(k) + b":" + (b"[" + b",".join(v) + b"]" if isinstance(v, list) else v) for k, v in parts.items())
        return garble(b"{" + body + b"}", r)

    def run(self, seed, folder, keep):
        """Returns what is wrong, or None, and whether the input was accepted."""
        r = random.Random(seed)
        here = folder / f"s{seed}"
        here.mkdir()
        if seed % DUMP_EVERY == DUMP_EVERY - 1:
            inputs = {"api.json": self.dump(r)}
            words = ["generate", "--api", here / "api.json", "--interface", self.interface, "--engine", VERSION, "--output", here / "out", "--layout", here / "out"]
            made = here / "out"
        else:
            game, known = r.choice(self.games), self.known
            if seed % 10 == 0:
                known = mutate(known, r)
            else:
                game = mutate(game, r)
            inputs = {"nodes.json": garble(to_bytes(game), r), "callbacks.json": to_bytes(known)}
            made = here / "entry.blood"
            words = ["nodes", "--input", here / "nodes.json", "--callbacks", here / "callbacks.json", "--namespace", f"tendon.s{seed}",
                     "--output", made, "--properties", here / "properties.blood"]
        for name, data in inputs.items():
            (here / name).write_bytes(data)
        try:
            done = subprocess.run([str(self.generator), *map(str, words)], capture_output=True, timeout=60)
        except subprocess.TimeoutExpired:
            return "no answer in 60 s", False
        error = done.stderr.decode("utf-8", "replace").strip()
        wrong = None
        if done.returncode == 0:
            if not made.exists():
                wrong = "accepted, but nothing was written"
        elif done.returncode != 1 or not error.startswith("tendon: ") or len(error.splitlines()) != 1:
            wrong = f"exit {done.returncode}: {error[:300]}"
        elif made.exists():
            wrong = "refused, but something was written"
        if wrong and keep:
            keep.mkdir(parents=True, exist_ok=True)
            for name, data in inputs.items():
                (keep / f"{seed}-{name}").write_bytes(data)
        for name in inputs:
            (here / name).unlink()
        return wrong, done.returncode == 0


def syntax(folder, files):
    """What the compiler says about the syntax of these files. It can't resolve them, that isn't asked."""
    source = folder / "src"
    source.mkdir(parents=True)
    (folder / "package.blood").write_text('Package {\n    name: "tendon"\n    src: "src"\n}\n', encoding="utf-8", newline="\n")
    for name, text in files.items():
        (source / f"{name}.blood").write_text(text, encoding="utf-8", newline="\n")
    done = subprocess.run([str(tendon.BLOOD), "check"], cwd=folder, env={**os.environ, "BLOOD_CACHE_DIR": str(folder.with_name("cache"))}, capture_output=True, timeout=300)
    text = (done.stdout + done.stderr).decode("utf-8", "replace")
    return re.findall(r"^\[load\] rejected (?!unbound_name).*", text, re.M)


def fuzz(generator, dumps, first, seeds, keep=None):
    """Returns how many inputs were accepted, how many refused, and a line for each failure."""
    state = Fuzz(generator, dumps)
    with tempfile.TemporaryDirectory(prefix="tendon-fuzz-", ignore_cleanup_errors=True) as tmp:
        tmp = Path(tmp).resolve()
        with concurrent.futures.ThreadPoolExecutor(min(8, os.cpu_count() or 1)) as pool:
            results = list(pool.map(lambda seed: (seed, *state.run(seed, tmp, keep)), range(first, first + seeds)))
        failures = [f"seed {seed}: {wrong}" for seed, wrong, _ in results if wrong]
        accepted = [seed for seed, _, ok in results if ok]
        files = {f"s{seed}": (tmp / f"s{seed}" / "entry.blood").read_text(encoding="utf-8") for seed in accepted if (tmp / f"s{seed}" / "entry.blood").exists()}
        failures += syntax(tmp / "accepted", files)
        # The check itself has to notice a mistake.
        name, text = next(iter(files.items()))
        if not syntax(tmp / "broken", {name: text + "\npub fn broken( {\n"}):
            failures.append("a syntax error went unnoticed")
        return len(accepted), len(results) - len(accepted), failures


def main():
    parser = argparse.ArgumentParser(description="Feed the generator broken and strange input")
    parser.add_argument("generator", type=Path)
    parser.add_argument("--dumps", type=Path, required=True)
    parser.add_argument("--seeds", type=int, default=1000)
    parser.add_argument("--first", type=int, default=0)
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    accepted, refused, failures = fuzz(args.generator.resolve(), args.dumps.resolve(), args.first, args.seeds, args.keep)
    print("\n".join(failures))
    print(f"seeds {args.first} to {args.first + args.seeds - 1}: {accepted} accepted, {refused} refused, {len(failures)} failures")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
