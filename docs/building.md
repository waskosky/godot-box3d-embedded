---
title: Building from source
---

# Building from source

These instructions build the downstream fork. The [static Web embedding guide](static-embedding.md) covers the custom worker-main host; the [Web quick start](../WEB_QUICKSTART.md) covers ordinary extension exports.

The native engine is pinned to our maintained
[`waskosky/box3d`](https://github.com/waskosky/box3d) fork. Engine fixes live there,
not in an adapter-side patch script, and do not depend on upstream accepting them.

## Requirements

- CMake 3.22 or newer
- A C++17 compiler (GCC, Clang, or MSVC)
- Git, for the Box3D submodule

`godot-cpp` is fetched automatically during configure, so it does not need to be installed.

## Clone and build

```sh
git clone --recurse-submodules https://github.com/waskosky/godot-box3d-embedded.git
cd godot-box3d-embedded
cmake -B build
cmake --build build --parallel
```

If you cloned without `--recurse-submodules`, or are updating an older checkout:

```sh
git submodule sync --recursive
git submodule update --init --recursive
```

The library lands in `bin/` and is copied into `test_project/addons/godot-box3d/bin/`, so the demo project always runs against a fresh build.

## Cross-compiling a Windows DLL from Linux

Needs MinGW-w64 installed.

```sh
cmake -B build-win --toolchain "$(pwd)/cmake/mingw-w64.cmake" -G Ninja
cmake --build build-win --parallel
```

This produces `bin/godot-box3d.dll`, statically linked against the MinGW runtime so no extra DLLs ship beside it. Release builds use the MSVC DLL from CI instead; this exists for exporting a Windows demo locally without waiting on a CI run.

The toolchain file also generates a capitalised `Windows.h` symlink, because `box3d/src/timer.c` includes it capitalised while MinGW ships lowercase `windows.h` and Linux filesystems are case-sensitive.

## Running the tests

```sh
GODOT_BIN=/path/to/godot scripts/run_headless_tests.sh
```

The runner builds the extension, registers it, checks the Box3D backend actually loaded, then runs the headless regression tests. It exits non-zero if a test fails or leaks a Box3D RID. `GODOT_BIN` can be omitted when a suitable `godot` is on `PATH`.

CI runs the suite with Godot 4.7 on Linux, Windows, and macOS, plus a Linux compatibility run on the minimum supported Godot 4.3. It also executes the suite under UndefinedBehaviorSanitizer and compile/link checks a Debug build instrumented with AddressSanitizer. Runtime ASan requires an ASan-built Godot host because stock Linux binaries load extensions with `RTLD_DEEPBIND`.

The UBSan job retains every sanitizer category for both the C++ extension and Box3D. It exercises Box3D's supported scalar path because the x86 SIMD loader deliberately uses an unaligned-capable `movsd` instruction through an intrinsic whose pointer type triggers GCC's alignment instrumentation. The regular native and Web jobs continue to exercise the production SIMD path.

The runner registers only Box3D. A second GDExtension built against a different Godot version can abort the process before Box3D registers, which would fail every test for an unrelated reason.

During iteration, keep the same build directory and select affected regressions:

```sh
GODOT_BIN=/path/to/godot scripts/run_headless_tests.sh body_callback_sleep_test.gd body_callback_space_teardown_test.gd
```

The backend activation gate always runs; add `--ccd` when changing native CCD.
The no-argument command above still runs the full suite and native CCD controls.
Review related lifecycle paths and run the combined smoke before pushing a settled
batch. Keep focused local commits, then qualify the final candidate once rather
than launching platform/browser matrices for each intermediate edit.

Ordinary branch/PR CI cancels superseded runs and skips documentation-only changes;
tagged releases and manual qualification runs stay independent. Ordinary Godot
template caches depend on Godot/toolchain pins and template build scripts, not
Box3D or godot-cpp pins. Static embedding is different: a runtime change still
needs freshly linked templates and actual browser checks. Scheduling/cache-policy
changes need tooling tests and workflow/shell syntax checks, not another engine
matrix. Changes to compiler inputs still require a matching build and validation.

Tests live in `test_project/tests/`, one file per behavior, each extending `SceneTree`. Assertions were validated against stock Godot Physics first, so they encode real engine behavior rather than whatever this backend happened to do.

## Regenerating demo screenshots

```sh
godot --path test_project --script res://tools/capture_demos.gd
```

Needs a real GPU. `--headless` forces the dummy rasterizer and writes blank images, so the script refuses to run there.
