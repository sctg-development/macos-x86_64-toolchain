# macOS x86_64 toolchain

Prebuilt binaries for building on Intel (x86_64) macOS runners, published as GitHub release assets, and a
GitHub Action that installs them.

## Why this repository exists

Homebrew no longer provides bottles (precompiled packages) for macOS Intel. `brew install llvm` therefore
compiles LLVM from source on every Intel runner, which exceeds the 6 hour limit of a GitHub Actions job.
The binaries here are built once, on an Intel Mac, and downloaded by the CI instead.

## Current release

The current archive is revision 3 of LLVM 23.1.7:

| Asset | Content |
| --- | --- |
| `llvm-23.1.7-x86_64-macos-r3.tar.gz` | `libclang.dylib`, `libLLVM.23.1.dylib`, `libz3.5.5.dylib`, `libzstd.1.dylib`, clang resource headers, `LICENSE.TXT` |
| `llvm-23.1.7-x86_64-macos-r3.tar.gz.sha256` | SHA-256 of the archive |

Only what `bindgen` loads at run time is included, plus z3 and zstd, which `libLLVM` needs. The compiler
drivers are left out.

### Revisions

The archive name ends with the revision (`-r<N>`). A published archive is never replaced, so a fix is
published as a new revision.

| Revision | Status | Problem |
| --- | --- | --- |
| 1 (`llvm-23.1.7-x86_64-macos`) | Superseded | `libLLVM` refers to z3 and zstd under `/usr/local/opt`, which a CI runner does not have. The library cannot be loaded there. |
| 2 (`llvm-23.1.7-x86_64-macos-r2`) | Superseded | Bundles z3 and zstd and loads with `dlopen`, but a program linked directly against `libclang` cannot find it: its install names are `@loader_path`. |
| 3 (`llvm-23.1.7-x86_64-macos-r3`) | Current | Install names are `@rpath`. Loads with `dlopen` and by direct linking. |

## Provenance

- LLVM source: `https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.7/llvm-project-23.1.7.src.tar.xz`
  (SHA-256 `dad1251bcc0b96000c6dc68097b571b7de9794cb77c30c0adbd35d297de6923c`), the source of the Homebrew
  formula `llvm` 23.1.7.
- Built with `brew install llvm` (Homebrew formula defaults) on macOS 15.8.3, Xcode 26.3, Intel Xeon W-2140B.
- Packaged with [`scripts/package.sh`](scripts/package.sh) (`scripts/package.sh <output-dir> 3` for revision 3).
- The license is LLVM's Apache-2.0 with LLVM exceptions, copied unchanged in `LICENSE.TXT`.

## Using the toolchain in a workflow

### Option 1: Using the GitHub Action (recommended)

Use the action from the GitHub Action Marketplace. It installs revision 3 by default:

```yaml
- name: Install LLVM toolchain
  uses: sctg-development/macos-x86_64-toolchain@v1
  with:
    toolchain-version: '23.1.7'
```

Use the `llvm-version` input if you need to specify the LLVM shared library version separately:

```yaml
- name: Install LLVM toolchain
  uses: sctg-development/macos-x86_64-toolchain@v1
  with:
    toolchain-version: '23.1.7'
    llvm-version: '23'
```

Access outputs for programmatic use:

```yaml
- name: Install LLVM toolchain
  id: llvm
  uses: sctg-development/macos-x86_64-toolchain@v1
  with:
    toolchain-version: '23.1.7'

- name: Use toolchain
  run: |
    echo "libclang at: ${{ steps.llvm.outputs.libclang-path }}"
```

### Option 2: Manual installation

Download the archive, check its checksum before extracting it, then point `LIBCLANG_PATH` at its `lib` directory:

```yaml
- name: Install libclang for bindgen
  env:
    TOOLCHAIN: llvm-23.1.7-x86_64-macos-r3
  run: |
    base="https://github.com/sctg-development/macos-x86_64-toolchain/releases/download/${TOOLCHAIN}"
    curl -fsSL -o "$TOOLCHAIN.tar.gz" "$base/$TOOLCHAIN.tar.gz"
    curl -fsSL -o "$TOOLCHAIN.tar.gz.sha256" "$base/$TOOLCHAIN.tar.gz.sha256"
    shasum -a 256 -c "$TOOLCHAIN.tar.gz.sha256"
    tar -xzf "$TOOLCHAIN.tar.gz"
    echo "LIBCLANG_PATH=$PWD/$TOOLCHAIN/lib" >> "$GITHUB_ENV"
```

### Note on dynamic library loading

`libclang.dylib`, `libLLVM` and the bundled z3 and zstd reference each other through `@rpath`, so all four
files must stay in the same `lib` directory. Do not move one of them out of it, and do not copy only some of
them. The action extracts the archive in place for this reason.

## GitHub Action

This repository provides a reusable GitHub Action in `action.yml`.

**Inputs:**
- `toolchain-version` (default: `23.1.7`): Version of the LLVM toolchain (e.g., "23.1.7")
- `revision` (default: `3`): Revision of the archive for this version. Revision 1 cannot be loaded on a runner; use 3 or later.
- `llvm-version` (default: `""`): LLVM version for libLLVM library matching (e.g., "23"). If empty, uses `toolchain-version`.
- `set-env` (default: `true`): Set `LIBCLANG_PATH` environment variable automatically.

**Outputs:**
- `libclang-path`: Path to the libclang library
- `archive-path`: Path to the extracted archive

## Publishing the GitHub Action

The action is referenced by a major tag (`v1`) so that workflows pick up fixes without editing their YAML.

1. Commit the change on `main` and create a version tag for it, for example `v1.1`.
2. Move the major tag to the same commit: `git tag -f v1 <commit>` then `git push --force origin v1`.
   Workflows pinned to `@v1` then use the new version.
3. Create a GitHub release for the new tag, with release notes. In the release editor, tick
   "Publish this Action to the GitHub Marketplace". This step is done in the web interface and cannot be
   done from the command line.

The archives are not part of the action: the action downloads them from the release named after the archive
(`llvm-<version>-x86_64-macos-r<revision>`). The `v1` and `v1.1` releases also attach the current archive, so the
binaries are visible on the action's own release page.

## Publishing a new toolchain version

1. On the Intel Mac, build LLVM with Homebrew: `brew install llvm`.
2. Run `scripts/package.sh <output-dir> <revision>`. Use the next free revision for an existing LLVM version.
   The output directory must not contain older archives of the same version.
3. Check the archive: its SHA-256, that no dependency points under `/usr/local`, and that `libclang` loads from
   an extraction in another directory.
4. Create a release named after the archive (`llvm-<version>-x86_64-macos-r<revision>`) and attach the `.tar.gz`
   and its `.sha256`. Record the source checksum and the build environment above.
5. Never replace an asset of a published release: publish a new revision instead, so that the checksums in
   existing workflows keep matching. If the action should use the new revision by default, change the default
   of `revision` in `action.yml` and publish a new action tag.

## Layout of this repository

- `README.md`: this file, the index of the documentation.
- `LICENSE.TXT`: the license of the redistributed LLVM binaries.
- `scripts/package.sh`: builds the release archive from a local Homebrew installation.
- `action.yml`: GitHub Action for easy installation in workflows.
