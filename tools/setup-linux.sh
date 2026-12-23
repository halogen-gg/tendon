#!/usr/bin/env bash
# Installs the pinned Linux Blood compiler into .toolchain/linux/blood.
#
#   tools/setup-linux.sh                  download, verify, unpack
#   tools/setup-linux.sh --emit-win-ir    also cross-emit the Windows compiler as LLVM IR
#                                         into .toolchain/win-ir (needs about 5 GB of free RAM)
#
# TENDON_TOOLCHAIN overrides .toolchain. Inside WSL, point it at the Linux filesystem.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
root=${TENDON_TOOLCHAIN:-$repo/.toolchain}
lock() { python3 "$repo/tools/lock.py" "$1"; }

version=$(lock blood.version)
commit=$(lock blood.commit)
archive=$(lock blood.linux.archive)
want=$(lock blood.linux.sha256)
url=$(lock blood.url)

mkdir -p "$root/dl" "$root/linux"
if [ ! -f "$root/dl/$archive" ]; then
    curl -fsSL --retry 3 "$url/releases/download/v$version/$archive" -o "$root/dl/$archive.part"
    mv "$root/dl/$archive.part" "$root/dl/$archive"
fi
echo "$want  $root/dl/$archive" | sha256sum -c -

if [ ! -x "$root/linux/blood/blood" ]; then
    mkdir -p "$root/linux/blood"
    tar -xzf "$root/dl/$archive" -C "$root/linux/blood"
fi
"$root/linux/blood/blood" --version

[ "${1:-}" = "--emit-win-ir" ] || exit 0

src=$root/blood-src
if [ ! -d "$src" ]; then
    git -c core.autocrlf=false clone -q --depth 1 --branch "v$version" "$url.git" "$src"
fi
[ "$(git -C "$src" rev-parse HEAD)" = "$commit" ] || { echo "blood-src is not at $commit" >&2; exit 1; }

# Only the compiler's own packages. A full `blood load .` of the source tree needs far more memory.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
sh "$src/tools/stage-bootstrap-ws.sh" "$stage/ws"
rm -rf "$root/win-ir"
mkdir -p "$root/win-ir"
(cd "$stage/ws" && BLOOD_STD_STORE=0 BLOOD_OBJ_CACHE=0 "$root/linux/blood/blood" --db "$stage/store" \
    build --emit ir --target x86_64-pc-windows-msvc blood.drive.main -o "$root/win-ir/blood")
grep -qx 'target: x86_64-pc-windows-msvc' "$root/win-ir/blood/MANIFEST.txt"
# The manifest's own hashes aren't SHA-256, so write a list setup-windows.ps1 can check.
(cd "$root/win-ir/blood" && sha256sum ./*.ll MANIFEST.txt | sed 's#\./##' > SHA256SUMS)
echo "Windows IR: $root/win-ir/blood"
