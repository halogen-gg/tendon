#!/usr/bin/env bash
# Builds the pinned, patched Linux Blood compiler and installs it in .toolchain/linux/blood.
#
#   tools/setup-linux.sh                  download the official compiler and build the patched one with it
#   tools/setup-linux.sh --ir DIR         link the patched one from IR that setup-windows.ps1 -EmitLinuxIr
#                                         made, for machines with less than about 12 GB of memory
#   tools/setup-linux.sh --emit-win-ir    also cross-emit the Windows compiler as LLVM IR
#                                         into .toolchain/win-ir
#
# TENDON_TOOLCHAIN overrides .toolchain. Inside WSL, point it at the Linux filesystem.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
root=${TENDON_TOOLCHAIN:-$repo/.toolchain}
lock() { python3 "$repo/tools/lock.py" "$1"; }
export CC=${BLOOD_CC:-clang} BLOOD_STD_STORE=0 BLOOD_OBJ_CACHE=0

ir=""
[ "${1:-}" != "--ir" ] || ir=$(cd "$2" && pwd)

version=$(lock blood.version)
commit=$(lock blood.commit)
archive=$(lock blood.linux.archive)
want=$(lock blood.linux.sha256)
ir_want=$(lock blood.linux.ir_sha256)
url=$(lock blood.url)
src=$root/blood-src
seed=$root/linux/seed
out=$root/linux/blood

mkdir -p "$root/dl" "$root/linux"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

get_seed() {
    if [ ! -f "$root/dl/$archive" ]; then
        curl -fsSL --retry 3 "$url/releases/download/v$version/$archive" -o "$root/dl/$archive.part"
        mv "$root/dl/$archive.part" "$root/dl/$archive"
    fi
    echo "$want  $root/dl/$archive" | sha256sum -c -
    if [ ! -x "$seed/blood" ]; then
        mkdir -p "$seed"
        tar -xzf "$root/dl/$archive" -C "$seed"
    fi
}

# Only the compiler's own packages. A full `blood load .` of the source tree needs far more memory.
get_source() {
    if [ ! -d "$src" ]; then
        git -c core.autocrlf=false clone -q --depth 1 --branch "v$version" "$url.git" "$src"
    fi
    [ "$(git -C "$src" rev-parse HEAD)" = "$commit" ] || { echo "blood-src is not at $commit" >&2; exit 1; }
    sh "$src/tools/stage-bootstrap-ws.sh" "$stage/ws"
    python3 "$repo/tools/patch_blood.py" "$stage/ws"
}

# emit TARGET DIR
emit() {
    (cd "$stage/ws" && "$seed/blood" --db "$stage/store" build --emit ir --target "$1" blood.drive.main -o "$2")
    grep -qx "target: $1" "$2/MANIFEST.txt"
}

# What was installed: the IR it came from and the linked file. The gate checks both.
installed() {
    [ -x "$out/blood" ] && [ -f "$out/BUILT" ] || return 1
    [ "$(cat "$out/BUILT")" = "$(printf 'ir %s\nbinary %s' "$ir_want" "$(sha256sum < "$out/blood" | cut -d' ' -f1)")" ]
}
if ! installed; then
    get_source
    if [ -n "$ir" ]; then
        cp -r "$ir" "$stage/ir"
        (cd "$stage/ir" && sha256sum -c --quiet SHA256SUMS && grep -qx "target: x86_64-unknown-linux-gnu" MANIFEST.txt)
    else
        get_seed
        emit x86_64-unknown-linux-gnu "$stage/ir"
    fi
    # The list of files stays behind, to see which ones differ if this fails.
    mkdir -p "$repo/build/gate/linux"
    list=$repo/build/gate/linux/compiler-ir.txt
    # One file holds a constant with Blood's cache keys, which depend on the Clang version of the machine
    # that wrote it. That constant is left out; everything else in the file counts.
    mkdir "$stage/pin"
    (cd "$stage/ir" && LC_ALL=C sha256sum -- *.ll) > "$stage/pin/all"
    keys=$(cd "$stage/ir" && ls ./*-stage_ids.ll)
    sed -E 's/^(@__b2_stage_ids_v1 = private constant \[304 x i8\] )c"[^"]*"/\1/' "$stage/ir/$keys" > "$stage/pin/keys"
    { grep -v 'stage_ids\.ll$' "$stage/pin/all"; echo "$(sha256sum < "$stage/pin/keys" | cut -d' ' -f1)  ${keys#./} without its keys"; } > "$list"
    got=$(sha256sum < "$list" | cut -d' ' -f1)
    [ "$got" = "$ir_want" ] || { echo "the compiler's IR is $got, but toolchains.lock pins $ir_want" >&2; exit 1; }
    sh "$stage/ir/bootstrap.sh"
    mkdir "$stage/blood"
    mv "$stage/ir/blood0" "$stage/blood/blood"
    printf 'ir %s\nbinary %s\n' "$got" "$(sha256sum < "$stage/blood/blood" | cut -d' ' -f1)" > "$stage/blood/BUILT"
    (cd "$stage/ws" && "$stage/blood/blood" build --std-store "$stage/blood/std-store")
    rm -rf "$out"
    mv "$stage/blood" "$out"
fi
"$out/blood" --version

[ "${1:-}" = "--emit-win-ir" ] || exit 0

get_seed
[ -d "$stage/ws" ] || get_source
rm -rf "$root/win-ir"
mkdir -p "$root/win-ir"
emit x86_64-pc-windows-msvc "$root/win-ir/blood"
# The manifest's own hashes aren't SHA-256, so write a list setup-windows.ps1 can check.
(cd "$root/win-ir/blood" && sha256sum ./*.ll MANIFEST.txt | sed 's#\./##' > SHA256SUMS)
echo "Windows IR: $root/win-ir/blood"
