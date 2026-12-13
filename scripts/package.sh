#!/usr/bin/env bash
# Package the libclang runtime that bindgen needs, built by Homebrew on an Intel Mac, into one archive.
#
# Why this exists: Homebrew no longer ships bottles for macOS Intel, so `brew install llvm` compiles LLVM
# from source on every Intel CI runner, which takes longer than the 6 hour job limit. This script takes the
# result of one local build and keeps only what bindgen loads at run time, so the CI can download it
# instead of compiling it.
#
# Usage (on the Intel Mac that built LLVM):
#   scripts/package.sh <output-dir>
#
# Output: <output-dir>/llvm-<version>-x86_64-macos.tar.gz and its .sha256 file.
#
# Contents of the archive:
#   lib/libclang.dylib      the C API loaded by clang-sys (LIBCLANG_PATH points at lib/)
#   lib/libLLVM.<v>.dylib   needed by libclang through @rpath
#   lib/clang/<v>/include   compiler headers (stddef.h, ...) that bindgen passes to libclang
#   LICENSE.TXT             LLVM license, required when redistributing the binaries
#
# Not included: the compiler drivers, z3, and the test tools. The client build does not run them.
set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "usage: $0 <output-dir>" >&2
    exit 1
fi
out_dir="$1"
prefix="$(brew --prefix llvm)"
# Homebrew appends a revision to the version (23.1.7_1); the archive is named after the upstream version only.
version="$(brew list --versions llvm | awk '{print $2}' | sed 's/_[0-9]*$//')"
[ -n "$version" ] || { echo "llvm is not installed with Homebrew" >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "run this on the Intel Mac that built the Intel toolchain" >&2; exit 1; }

name="llvm-${version}-x86_64-macos"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/$name/lib"

# -L: the Homebrew prefix is a symlink into the Cellar; the archive must hold real files.
cp -L "$prefix/lib/libclang.dylib" "$stage/$name/lib/"
cp -L "$prefix/lib/libLLVM.${version%%.*}."*.dylib "$stage/$name/lib/" 2>/dev/null || true
# The versioned LLVM library name is libLLVM.<major>.<minor>.dylib; fail if it did not match.
ls "$stage/$name/lib"/libLLVM.*.dylib >/dev/null 2>&1 || { echo "libLLVM not found in $prefix/lib" >&2; exit 1; }
# Only the headers: the sanitizer runtimes under lib/clang/<v>/lib are not loaded by bindgen, and they
# would more than double the archive.
clang_dir="$(ls -d "$prefix"/lib/clang/*/ | head -n 1)"
clang_ver="$(basename "$clang_dir")"
mkdir -p "$stage/$name/lib/clang/$clang_ver"
cp -RL "$clang_dir/include" "$stage/$name/lib/clang/$clang_ver/"
cp "$(dirname "$0")/../LICENSE.TXT" "$stage/$name/"

mkdir -p "$out_dir"
tar -czf "$out_dir/$name.tar.gz" -C "$stage" "$name"
(cd "$out_dir" && shasum -a 256 "$name.tar.gz" > "$name.tar.gz.sha256")
cat "$out_dir/$name.tar.gz.sha256"
