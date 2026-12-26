"""Installs a pinned Godot editor into .toolchain/godot.

    python tools/setup_godot.py               the editor for this system
    python tools/setup_godot.py --templates   also the release export template (1.3 GB download)
    python tools/setup_godot.py --for linux   on Windows: also what it takes to export for Linux
    python tools/setup_godot.py --for windows on Linux: also the template to export for Windows
    python tools/setup_godot.py --godot 4.7   another supported version, next to the default one

TENDON_TOOLCHAIN overrides .toolchain, as in the other setup scripts.
"""

import argparse
import hashlib
import io
import shutil
import sys
import tarfile
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lock
import tendon

SYSTEM = tendon.SYSTEM
ROOT = tendon.TOOLCHAIN


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


# What the linker reads, and where it is in the packages.
LIBRARIES = {
    "lib/x86_64-linux-gnu": ("libc.so.6", "libm.so.6", "libmvec.so.1", "libgcc_s.so.1", "ld-linux-x86-64.so.2"),
    "usr/lib/x86_64-linux-gnu": ("crti.o", "crtn.o", "libc.so", "libc_nonshared.a", "libm.so", "libdl.a", "libpthread.a"),
    # Clang only looks into a GCC folder that has a crtbegin.o.
    "usr/lib/gcc/x86_64-linux-gnu/12": ("crtbegin.o", "crtbeginS.o", "crtendS.o", "libgcc.a", "libgcc_s.so"),
}


def download(address, name, want):
    path = ROOT / "dl" / name
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.is_file():
        part = path.with_name(path.name + ".part")
        with urllib.request.urlopen(address) as response, open(part, "wb") as out:
            shutil.copyfileobj(response, out, 1 << 20)
        part.replace(path)
    if sha256(path) != want:
        sys.exit(f"SHA-256 mismatch: {path}")
    return path


def fetch(url, entry):
    return zipfile.ZipFile(download(f"{url}/{entry['archive']}", entry["archive"], entry["sha256"]))


def package_files(path):
    """The files in a Debian package: an `ar` archive with a tar archive inside."""
    data = path.read_bytes()
    at = 8
    while at < len(data):
        name, size = data[at:at + 16].decode().strip(), int(data[at + 48:at + 58])
        if name == "data.tar.xz":
            return tarfile.open(fileobj=io.BytesIO(data[at + 60:at + 60 + size]), mode="r:xz")
        at += 60 + size + size % 2
    sys.exit(f"no files in {path}")


def linux_libraries():
    """The few files Clang needs to link for Linux, and the setting that makes it look there."""
    locked = lock.load()["linux_libraries"]
    wanted = {f"./{folder}/{name}" for folder, names in LIBRARIES.items() for name in names}
    fresh = ROOT / "linux-libraries.new"
    shutil.rmtree(fresh, ignore_errors=True)
    for package, want in locked["packages"].items():
        name = package.rsplit("/", 1)[1]
        with package_files(download(f"{locked['url']}/{urllib.parse.quote(package)}", name, want)) as files:
            for member in files:
                if member.name in wanted:
                    wanted.remove(member.name)
                    to = fresh / member.name
                    to.parent.mkdir(parents=True, exist_ok=True)
                    to.write_bytes(files.extractfile(member).read())
    if wanted:
        sys.exit(f"the packages lack {', '.join(sorted(wanted))}")
    # Where libc.so says it is. In the package this is a link.
    (fresh / "lib64").mkdir()
    shutil.copy(fresh / "lib/x86_64-linux-gnu/ld-linux-x86-64.so.2", fresh / "lib64")
    if not tendon.LLVM.is_dir():
        sys.exit("run tools/setup-windows.ps1 first, which installs Clang")
    shutil.rmtree(tendon.LINUX_LIBRARIES, ignore_errors=True)
    fresh.replace(tendon.LINUX_LIBRARIES)
    tendon.LINUX_CONFIG.write_text(tendon.LINUX_CONFIG_TEXT, encoding="utf-8", newline="\n")
    if tendon.linux_libraries() != "pinned version":
        sys.exit("the Linux libraries are not the pinned ones")
    print(tendon.LINUX_LIBRARIES)


def extract(archive, member, path):
    with archive.open(member) as source, open(path, "wb") as out:
        shutil.copyfileobj(source, out, 1 << 20)
    path.chmod(0o755)
    print(path)


def main():
    parser = argparse.ArgumentParser(description="Install the pinned Godot")
    parser.add_argument("--templates", action="store_true", help="also install the release export template")
    parser.add_argument("--for", dest="system", choices=tendon.TARGETS, default=SYSTEM, help="also install what it takes to export for this system")
    parser.add_argument("--godot", choices=tendon.ENGINES, default=tendon.DEFAULT.minor, help="the Godot version")
    args = parser.parse_args()
    engine = tendon.ENGINES[args.godot]
    here, url = engine.lock[SYSTEM], engine.lock["url"]
    out = engine.binary.parent
    out.mkdir(parents=True, exist_ok=True)
    with fetch(url, here) as archive:
        for member in archive.namelist():
            if "/" not in member:
                extract(archive, member, out / member)
    if sha256(out / here["binary"]) != here["binary_sha256"]:
        sys.exit("the editor is not the pinned one")
    other = args.system != SYSTEM
    if args.templates or other:
        with fetch(url, engine.lock["templates"]) as archive:
            for system in (SYSTEM, args.system) if other else (SYSTEM,):
                name = engine.lock[system]["template"]
                extract(archive, f"templates/{name}", out / name)
    if other and args.system == "linux":
        linux_libraries()


if __name__ == "__main__":
    main()
