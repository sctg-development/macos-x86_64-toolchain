#!/usr/bin/env bash
# Package the libclang runtime that bindgen needs, built by Homebrew on an Intel Mac, into one archive.
#
# Why this exists: Homebrew no longer ships bottles for macOS Intel, so `brew install llvm` compiles LLVM
# from source on every Intel CI runner, which takes longer than the 6 hour job limit. This script takes the
# result of one local build and keeps only what bindgen loads at run time, so the CI can download it
# instead of compiling it.
#
# Usage (on the Intel Mac that built LLVM):
#   scripts/package.sh <output-dir> [revision]
#
# Output: <output-dir>/llvm-<version>-x86_64-macos[-r<revision>].tar.gz and its .sha256 file. Use a revision
# to publish a corrected archive of the same LLVM version: published assets are never replaced.
#
# Contents of the archive:
#   lib/libclang.dylib      the C API loaded by clang-sys (LIBCLANG_PATH points at lib/)
#   lib/libLLVM.<v>.dylib   needed by libclang through @rpath
#   lib/clang/<v>/include   compiler headers (stddef.h, ...) that bindgen passes to libclang
#   LICENSE.TXT             LLVM license, required when redistributing the binaries
#
# Dependencies that Homebrew links by absolute path (z3, zstd) are copied next to LLVM and referenced through
# @loader_path: a CI runner has no /usr/local/opt. Revision 1 omitted them and could not be loaded.
# Revision 2 loaded through dlopen but not when linked directly, because its install names were @loader_path.
#
# Not included: the compiler drivers and the test tools. The client build does not run them.
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "usage: $0 <output-dir> [revision]" >&2
    exit 1
fi
out_dir="$1"
revision="${2:-}"
prefix="$(brew --prefix llvm)"
# Dependencies such as z3 and zstd live under the Homebrew prefix (/usr/local), not under the llvm keg.
# Filtering on the keg prefix silently skipped them, so the prefix used for filtering is the Homebrew one.
brew_prefix="$(brew --prefix)"
# Homebrew appends a revision to the version (23.1.7_1); the archive is named after the upstream version only.
version="$(brew list --versions llvm | awk '{print $2}' | sed 's/_[0-9]*$//')"
[ -n "$version" ] || { echo "llvm is not installed with Homebrew" >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "run this on the Intel Mac that built the Intel toolchain" >&2; exit 1; }

name="llvm-${version}-x86_64-macos${revision:+-r$revision}"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/$name/lib"

lib_dir="$stage/$name/lib"

# Copies every Homebrew dependency of the file $1 into $lib_dir, relinks $1 to the copy, and recurses into
# the copies. install_name_tool drops the code signature, so each modified file is signed again (ad hoc).
# The local names must not be `name`: that is the global archive name used by the paths above.
bundle_homebrew_deps() {
    local file="$1" dep dep_name
    while read -r dep; do
        dep_name="$(basename "$dep")"
        if [ ! -f "$lib_dir/$dep_name" ]; then
            cp -L "$dep" "$lib_dir/$dep_name"
            chmod u+w "$lib_dir/$dep_name"
            install_name_tool -id "@loader_path/$dep_name" "$lib_dir/$dep_name"
            bundle_homebrew_deps "$lib_dir/$dep_name"
        fi
        install_name_tool -change "$dep" "@loader_path/$dep_name" "$file"
    done < <(otool -L "$file" | awk 'NR > 1 {print $1}' | grep "^${brew_prefix}/" || true)
    codesign --force --sign - "$file"
}

# -L: the Homebrew prefix is a symlink into the Cellar; the archive must hold real files.
cp -L "$prefix/lib/libclang.dylib" "$stage/$name/lib/"
cp -L "$prefix/lib/libLLVM.${version%%.*}."*.dylib "$stage/$name/lib/" 2>/dev/null || true
# The versioned LLVM library name is libLLVM.<major>.<minor>.dylib; fail if it did not match.
ls "$stage/$name/lib"/libLLVM.*.dylib >/dev/null 2>&1 || { echo "libLLVM not found in $prefix/lib" >&2; exit 1; }
bundle_homebrew_deps "$lib_dir/libLLVM.${version%%.*}."*.dylib
bundle_homebrew_deps "$lib_dir/libclang.dylib"
# Give every library a relocatable install name, then fail here (not on the runner) if an absolute
# /usr/local path is still a dependency. The first line of `otool -L` is the library's own name: skip it.
for f in "$lib_dir"/*.dylib; do
    # @rpath, not @loader_path: a program linked directly against libclang (-lclang with -rpath) resolves
    # @loader_path against its own directory, where the library is not. @rpath follows the program's rpath.
    install_name_tool -id "@rpath/$(basename "$f")" "$f"
    codesign --force --sign - "$f"
    if otool -L "$f" | awk 'NR > 1 {print $1}' | grep -q "^${brew_prefix}/"; then
        echo "$f still refers to $prefix" >&2
        exit 1
    fi
done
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
