# macOS x86_64 toolchain

Prebuilt binaries for building on Intel (x86_64) macOS runners, published as GitHub release assets.

## Why this repository exists

Homebrew no longer provides bottles (precompiled packages) for macOS Intel. `brew install llvm` therefore
compiles LLVM from source on every Intel runner, which exceeds the 6 hour limit of a GitHub Actions job.
The binaries here are built once, on an Intel Mac, and downloaded by the CI instead.

## Contents of the current release

| Asset | Content |
| --- | --- |
| `llvm-23.1.7-x86_64-macos.tar.gz` | `libclang.dylib`, `libLLVM.23.1.dylib`, clang resource headers, `LICENSE.TXT` |
| `llvm-23.1.7-x86_64-macos.tar.gz.sha256` | SHA-256 of the archive |

Only what `bindgen` loads at run time is included. The compiler drivers and z3 are left out.

## Provenance

- LLVM source: `https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.7/llvm-project-23.1.7.src.tar.xz`
  (SHA-256 `dad1251bcc0b96000c6dc68097b571b7de9794cb77c30c0adbd35d297de6923c`), the source of the Homebrew
  formula `llvm` 23.1.7.
- Built with `brew install llvm` (Homebrew formula defaults) on macOS 15.8.3, Xcode 26.3, Intel Xeon W-2140B.
- Packaged with [`scripts/package.sh`](scripts/package.sh).
- The license is LLVM's Apache-2.0 with LLVM exceptions, copied unchanged in `LICENSE.TXT`.

## Using the toolchain in a workflow

Download the archive, check its checksum before extracting it, then point `LIBCLANG_PATH` at its `lib` directory:

```yaml
- name: Install libclang for bindgen
  env:
    TOOLCHAIN: llvm-23.1.7-x86_64-macos
  run: |
    base="https://github.com/sctg-development/macos-x86_64-toolchain/releases/download/${TOOLCHAIN}"
    curl -fsSL -o "$TOOLCHAIN.tar.gz" "$base/$TOOLCHAIN.tar.gz"
    curl -fsSL -o "$TOOLCHAIN.tar.gz.sha256" "$base/$TOOLCHAIN.tar.gz.sha256"
    shasum -a 256 -c "$TOOLCHAIN.tar.gz.sha256"
    tar -xzf "$TOOLCHAIN.tar.gz"
    echo "LIBCLANG_PATH=$PWD/$TOOLCHAIN/lib" >> "$GITHUB_ENV"
```

`libclang.dylib` finds `libLLVM` through `@loader_path`, so the two files must stay in the same `lib` directory.

## Publishing a new version

1. On the Intel Mac, build LLVM with Homebrew: `brew install llvm`.
2. Run `scripts/package.sh <output-dir>`. The output directory must not contain older archives of the same version.
3. Create a release named after the archive (`llvm-<version>-x86_64-macos`) and attach the `.tar.gz` and its
   `.sha256`. Record the source checksum and the build environment above.
4. Never replace an asset of a published release: publish a new version instead, so that the checksums in
   existing workflows keep matching.

## Layout of this repository

- `README.md`: this file, the index of the documentation.
- `LICENSE.TXT`: the license of the redistributed LLVM binaries.
- `scripts/package.sh`: builds the release archive from a local Homebrew installation.
