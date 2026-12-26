# Release qualification

Freeze a downstream `main` commit for a release candidate, or qualify a named
`integration/next` candidate before promotion. Keep that commit,
Godot/godot-cpp/Box3D pins, compiler, host patch hashes and artifact SHA-256 values
together. Experiments may follow the branch; deployed artifacts use immutable
pins and retain the previous qualified version for rollback.

## Desktop Web preview gate

An experimental preview may ship the explicitly qualified desktop profiles
without claiming production/device support. Require the native regression and
sanitizer baseline, ordinary Release smoke, static Debug/Release smoke in
Chromium and Firefox, and bounded Release cleanup checks. Preserve known visual
limitations; a submitted result frame is not proof of pixel correctness.
WebKit/Safari and physical-device/budget gates below remain open until actually
tested. Their absence must be visible in the release notes, not silently treated
as a pass or made an unbounded prerequisite for a desktop-only preview.

Qualify one settled runtime candidate per batch. Reuse its binaries and browser
evidence when runtime, native pins and compiler inputs are unchanged; do not
rebuild for support-documentation edits. Preserve the original build receipt
and record refreshed support files separately as `RELEASE_DOCUMENTATION.json`.
The release tag may be a later documentation/tooling commit, but must not be
misrepresented as the commit from which reused binaries were compiled.

## Behavioral acceptance

Run `scripts/run_headless_tests.sh` with the supported Godot version and require
backend activation, all physics regressions, and no unexpected errors or leaked
Box3D RIDs. Native CI also covers the minimum Godot version, UBSan runtime and
macOS AddressSanitizer runtime. The separate Linux ASan/UBSan job remains a
compile/link check. AddressSanitizer instruments the adapter and Box3D, not the
official Godot executable or the external godot-cpp archive; it is not a
whole-engine memory-safety certification or a native leak detector.

An `integration/next` push also builds `portable-linux-x86_64` inside the
existing Linux job. It is separate from the regular CMake release. Reproduce
on Linux x86_64 with Git, Python/pip, unzip, binutils and Docker. Start from
the committed revision with initialized submodules.

```sh
GODOT_BIN=/path/to/godot scripts/run_headless_tests.sh --portable-linux \
  heightmap_geometry_test.gd mesh_terrain_contacts_test.gd
```

The builder uses archived source, a pinned SCons wheel and a digest-pinned
manylinux image. Compilation runs offline. The pinned bindings apply
`use_static_cpp` only to Windows. On Linux the portable build uses the
system C++ runtime. Check the dynamic library list and the reviewed symbol
ceilings in `scripts/check_linux_imports.py` before testing the exact library
at `build/portable-linux/libgodot-box3d.so`. These are glibc 2.17,
GLIBCXX 3.4.21, GCC 3.4 and CXXABI 1.3.9. Check the complete application on
its intended OS separately.

For macOS AddressSanitizer runs, configure a separate build with
`-DCMAKE_C_FLAGS="-fsanitize=address -fno-omit-frame-pointer -g"` and the same
`CMAKE_CXX_FLAGS`, then set `BUILD_DIR`, `GODOT_BIN`,
`GODOT_ASAN_RUNTIME="$(clang --print-file-name=libclang_rt.asan_osx_dynamic.dylib)"`
and `ASAN_OPTIONS=halt_on_error=1:detect_leaks=0` when invoking the existing test
runner. The runner preloads that compiler's runtime only into Godot, not build
tools. Keep ordinary builds separate from instrumented ones.

Build the Web side module and matching templates, export `web_smoke_project`,
then run `scripts/run_web_smoke.py` in Chromium and Firefox; add WebKit when
qualifying that browser. Require all
physics checks, including direct-query geometry/options, and inspect the final
frame. The bundle manifest must name the clean candidate and contain every
required artifact; keep the included support documentation with the package.

A static worker host needs its own source-built template containing the same
physics commit. Apply the [readback patch](web-worker-readback.md) when its
stated context ownership matches the host. Export the same smoke scene without
a side module and validate it again. A matching Linux/native authority artifact
is required before an embedding application's coordinated physics pin changes.
Updating the Web client alone is not a whole-deployment acceptance check.

## Promotion and publication

Use a clean checkout; preserve unrelated local edits. Inspect the complete
`main..integration/next` diff and confirm the final runtime/build inputs match
the qualified candidate. Promote without rewriting shared history, and carry
any release documentation into both branches. Preserve upstream PR branches:
their review history is independent of downstream promotion.

Publish embedded previews deliberately. Native/ordinary-Web automatic release
jobs exclude `-embedded.` tags, and `[skip ci]` commits do not schedule push CI.
Neither a tag nor a green ordinary-Web workflow assembles or qualifies the static
release. Attach the matching native editor addon, ordinary Web bundle, static
bundle, individual checksums, `SHA256SUMS`, `QUALIFICATION.json` and retained
evidence ZIP. Check the published asset hashes and download links; keep the
previous preview for rollback. Packaging checks are not another physics matrix.

After promotion, retire task branches already contained in `main` only when no
open PR depends on them. Keep a recoverable ref inventory/bundle before bulk
cleanup. Review divergent experiments individually rather than merging them to
make a branch list look clean. Preserve dirty worktrees, evidence and useful
build caches; prune registrations for paths that no longer exist.

## Device, startup and sustained budgets

Name the exact Android phone/Chrome and iPhone/Safari versions being supported.
Desktop WebKit and mobile viewport emulation do not replace those devices.
Run the actual game/controller through scene reloads and background/resume.

For each named scene/device, record a budget before measuring:

| Measurement | Evidence to retain |
|---|---|
| Cold/warm startup | Download, compile, first useful frame, responsive input |
| Sustained pacing | Target FPS, frame/physics p50/p95/p99 and long frames |
| Lifetime | Baseline/peak/post-cleanup memory over repeated scene/body churn |
| Terrain | Grid size, shared/transformed owners, construction time and memory |
| Physics | Body/contact/query counts, finite transforms, support and CCD failures |

Start with a bounded 60-second desktop run and 20 reloads to catch obvious
failures; then qualify a 30-minute run on representative physical devices.
Warm-up and retained Wasm capacity must be distinguished from persistent growth
after equivalent cleanup cycles. The smoke scene's character-query timing is
only a diagnostic, not a whole-frame or total-native-memory measurement.

A long test timeout can distinguish slow startup from a permanent failure, but
does not relax the startup budget. The previously observed slow Firefox start
still needs a cold/warm, otherwise-idle-host measurement.

## Scope

Use unit-scale collision transforms and convex moving bodies. Explicitly retain
the documented concave sensor-visitor, dynamic concave, one-sided physical mesh,
non-uniform scaling, soft-body and unmapped-joint restrictions. Promote only the
feature/profile/device set for which evidence exists; add a small physics
reproduction when a named consumer finds another gap.
