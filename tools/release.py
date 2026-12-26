"""Packs the example games for a release: `python tools/release.py --to build/release`.

Makes one archive per game for the system it runs on, with the license texts of everything inside, a
SHA256SUMS file, and a note of what it was made with. The same sources give the same files again.
Run it on both systems from the same commit, with nothing uncommitted.
"""

import argparse
import gzip
import io
import json
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tendon

GAMES = ("hello", "sparks", "lanterns", "switchboard", "starlings")
WHEN = (2026, 1, 1, 0, 0, 0)  # Archives hold file times. A fixed one keeps them the same.

# Godot carries its own license and those of everything it contains.
GODOT_NOTICES = """extends SceneTree
func _init() -> void:
	var out := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	out.store_string(Engine.get_license_text() + "\\n\\n")
	for part: Dictionary in Engine.get_copyright_info():
		out.store_string(part["name"] + "\\n")
		for piece: Dictionary in part["parts"]:
			for owner: String in piece["copyright"]:
				out.store_string("  Copyright " + owner + "\\n")
			out.store_string("  License: " + piece["license"] + "\\n")
		out.store_string("\\n")
	var texts := Engine.get_license_info()
	for id: String in texts:
		out.store_string("---- " + id + " ----\\n\\n" + texts[id] + "\\n\\n")
	quit()
"""


def git(*args):
    return subprocess.run(["git", "-C", tendon.REPO, *args], check=True, capture_output=True, text=True).stdout.strip()


def notices(folder):
    """Writes the license texts of Tendon, Blood and Godot."""
    folder.mkdir()
    shutil.copy(tendon.REPO / "LICENSE", folder / "Tendon.txt")
    # Blood's source isn't there if the compiler came from a cache. If it is, the copy has to be current.
    blood = (tendon.REPO / "docs" / "licenses" / "Blood.txt").read_bytes().replace(b"\r\n", b"\n")
    source = tendon.TOOLCHAIN / "blood-src"
    if source.is_dir():
        now = b"\n\n".join((source / name).read_bytes() for name in ("LICENSE", "THIRD-PARTY-NOTICES.md", "UNICODE-LICENSE.txt"))
        if now.replace(b"\r\n", b"\n") != blood:
            raise tendon.Failed("docs/licenses/Blood.txt differs from the texts in Blood's source")
    (folder / "Blood.txt").write_bytes(blood)
    with tempfile.TemporaryDirectory(prefix="tendon-") as tmp:
        script = Path(tmp).resolve() / "notices.gd"
        script.write_text(GODOT_NOTICES, encoding="utf-8")
        (script.parent / "project.godot").write_text("config_version=5\n", encoding="utf-8")
        tendon.godot(script.parent, "--script", script, "--", folder / "Godot.txt")
    for path in folder.iterdir():
        path.write_bytes(path.read_bytes().replace(b"\r\n", b"\n"))
        if path.stat().st_size < 500:
            raise tendon.Failed(f"{path.name} has no license text")


def pack(folder, program, to):
    """One archive with fixed times, order and owners."""
    files = sorted(p for p in folder.rglob("*") if p.is_file())
    names = [f"{folder.name}/{p.relative_to(folder).as_posix()}" for p in files]
    if tendon.WINDOWS:
        path = to / f"{folder.name}.zip"
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for file, name in zip(files, names):
                info = zipfile.ZipInfo(name, WHEN)
                info.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(info, file.read_bytes())
        return path
    path = to / f"{folder.name}.tar.gz"
    with open(path, "wb") as raw, gzip.GzipFile("", "wb", 6, raw, mtime=0) as packed, tarfile.open(fileobj=packed, mode="w") as t:
        for file, name in zip(files, names):
            info = tarfile.TarInfo(name)
            info.size, info.mtime = file.stat().st_size, 1767225600  # 2026-01-01
            info.mode = 0o755 if name.endswith(program) else 0o644
            t.addfile(info, io.BytesIO(file.read_bytes()))
    return path


def pack_games(root, version, to):
    """Exports and packs every game under `root`. Returns what is in each archive."""
    made = {}
    with tempfile.TemporaryDirectory(prefix="tendon-", ignore_cleanup_errors=True) as tmp:
        tmp = Path(tmp).resolve()
        notices(tmp / "licenses")
        for game in GAMES:
            folder = tmp / f"tendon-{version}-{game}-{tendon.SYSTEM}-x86_64"
            app = tendon.export(root / "examples" / game, folder)
            shutil.copytree(tmp / "licenses", folder / "licenses")
            files = {p.relative_to(folder).as_posix(): tendon.sha256(p) for p in sorted(folder.rglob("*")) if p.is_file()}
            archive = pack(folder, "/" + app.name, to)
            made[game] = {"program": app.name, "files": files, "archive": archive.name, "sha256": tendon.sha256(archive)}
    return made


def main():
    parser = argparse.ArgumentParser(description="Pack the example games for a release")
    parser.add_argument("--to", type=Path, required=True, help="a new or empty folder")
    parser.add_argument("--version", default="dev", help="part of the file names, such as 1.0.0")
    parser.add_argument("--dirty", action="store_true", help="allow uncommitted changes, to try it out")
    args = parser.parse_args()
    to = args.to.resolve()
    try:
        if to.exists() and any(to.iterdir()):
            raise tendon.Failed(f"{to} is not empty")
        if git("status", "--porcelain") and not args.dirty:
            raise tendon.Failed("there are uncommitted changes")
        to.mkdir(parents=True, exist_ok=True)
        made = pack_games(tendon.REPO, args.version, to)
        godot = tendon.LOCK["godot"]
        note = {
            "commit": git("rev-parse", "HEAD"), "uncommitted_changes": bool(git("status", "--porcelain")),
            "system": tendon.SYSTEM, "os": platform.platform(),
            "blood": {"version": tendon.LOCK["blood"]["version"], "commit": tendon.LOCK["blood"]["commit"], "patches": tendon.LOCK["blood"]["patches"], "compiler_sha256": tendon.sha256(tendon.BLOOD)},
            "clang": tendon.run(tendon.CLANG, "--version").splitlines()[0],
            "godot": {"version": godot["version"], "template_sha256": godot[tendon.SYSTEM]["template_sha256"]},
            "games": made,
        }
        (to / f"provenance-{tendon.SYSTEM}.json").write_text(json.dumps(note, indent=2) + "\n", encoding="utf-8", newline="\n")
        (to / f"SHA256SUMS-{tendon.SYSTEM}.txt").write_text("".join(f"{m['sha256']}  {m['archive']}\n" for m in made.values()), encoding="utf-8", newline="\n")
        print((to / f"SHA256SUMS-{tendon.SYSTEM}.txt").read_text(encoding="utf-8"), end="")
        return 0
    except tendon.Failed as e:
        print(f"FAIL  {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
