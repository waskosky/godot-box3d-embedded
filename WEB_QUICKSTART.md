# Box3D Web quick start

Godot Web exports can load `godot-box3d` when the extension side module and the Godot Web template are built with matching dynamic-link settings. This repository uses a supported single-threaded profile with Godot 4.8 stable and Emscripten 6.0.12.

Preview 5 and newer builds use our maintained [native Box3D fork](https://github.com/waskosky/box3d)
with the [CCD response correction](docs/ccd-response.md). Older preview
binaries do not include it; an old embedded template cannot be updated by
copying a newer archive beside it.

## Fastest route: use a prebuilt Web bundle

For **Godot 4.8**, install the [preview 9 native editor addon](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-embedded-native-editor.zip)
first. Download the [ordinary Web bundle](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-web-release.zip)
and verify its [checksum](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-web-release.zip.sha256).
Read the [migration notes](docs/behavior-differences.md#upgrading-to-preview-9)
and [qualification limits](docs/web-preview.md#web-preview-9).
For worker-main builds, use the [static instructions](docs/static-embedding.md)
instead. Do not use the 4.7 preview files with the 4.8 editor.

For **Godot 4.7** only, install the [preview 8 native editor addon](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/godot-box3d-embedded-native-editor.zip). Download its matching [Web bundle](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/godot-box3d-web-release.zip) and [SHA-256 checksum](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/godot-box3d-web-release.zip.sha256). See the [qualification and limits](docs/web-preview.md#web-preview-8) and [preview 8 migration notes](docs/behavior-differences.md#upgrading-to-preview-8) before deployment. When upgrading from preview 2, read the [material](docs/behavior-differences.md#physics-materials) and [motor retuning](docs/behavior-differences.md#hinge-motor-impulse-budget) notes.

The archive contains:

```text
godot-box3d-web/
├── addons/godot-box3d/
│   ├── godot-box3d.gdextension
│   └── bin/web/
└── web-export-templates/
    ├── godot-box3d-web-debug.zip
    └── godot-box3d-web-release.zip
```

`BUILD_MANIFEST.json` records the exact source revision, dependency pins, binaries, templates, and their hashes. The adjacent release checksum verifies the complete downloaded ZIP.

Merge `addons/godot-box3d` into the existing addon in the Godot project. Keep the desktop binaries from the normal release and add the new `bin/web` directory:

```text
your-project/
└── addons/godot-box3d/
    ├── bin/
    │   ├── libgodot-box3d.so, .dylib, or .dll
    │   └── web/
    └── godot-box3d.gdextension
```

Open the project with the matching editor (4.8 for current builds, 4.7 for preview 8). Then:

1. Open **Project Settings → Physics → 3D → Physics Engine**.
2. Select **Box3D Physics** and restart the editor.
3. Create or edit a Web export preset.
4. Enable **Extensions Support** and disable **Thread Support**.
5. Set the custom Debug and Release template paths to the bundle's corresponding ZIPs. Alternatively, install the official export templates for the same Godot version and leave both paths empty.
6. Export the project normally.

The equivalent project setting is:

```ini
[physics]

3d/physics_engine="Box3D Physics"
```

## Build the Web bundle from source

Requirements:

- Git and Python 3.10 or newer.
- A C/C++ build toolchain available on Linux or macOS.
- Enough free disk space for Emscripten, Godot source, and build outputs.

Upgrading an existing checkout from 4.7? Start a shell without the old
`emcc` on PATH and run `export EMSDK_DIR="$PWD/.deps/emsdk-6.0.12"` at
the repository root first. This keeps your previous SDK available for
rollback. Leave `GODOT_SOURCE_DIR` unset for the new versioned engine checkout.

From the repository root, run:

```bash
git submodule sync --recursive
git submodule update --init --recursive
MAX_JOBS=4 scripts/quickstart_web.sh
```

That command installs the pinned local SCons environment, checks out the exact dependency revisions, installs the pinned Emscripten toolchain, builds the debug/release extension modules and matching Godot templates, validates them, and creates:

```text
dist/godot-box3d-web-release.zip
```

The first template build compiles Godot itself and can take a while. Later runs are incremental. Set `MAX_JOBS` to a conservative value if the machine has limited memory.

## Serve an exported project locally

Web exports with extension support should be served over HTTP with cross-origin opener and embedder policies. The included development server adds those headers:

```bash
python3 /path/to/godot-box3d/scripts/serve_web_export.py \
  /path/to/your-project/build/web \
  --port 8060
```

Open <http://127.0.0.1:8060/>. Do not test by opening `index.html` directly from the filesystem.

## Verify the included smoke project

Point `GODOT_BIN` at a Godot 4.8 executable, then export the release smoke scene:

```bash
GODOT_BIN=/path/to/godot
mkdir -p build/web-smoke-release
mkdir -p web_smoke_project/addons/godot-box3d/bin/web
cp bin/web/*.wasm web_smoke_project/addons/godot-box3d/bin/web/
"$GODOT_BIN" --headless \
  --recovery-mode \
  --path web_smoke_project \
  --export-release "Web Box3D Smoke" \
  ../build/web-smoke-release/index.html
```

For the automated browser assertion, use Python 3.10+ in the browser-test environment:

```bash
.venv/bin/python -m pip install playwright==1.65.2
.venv/bin/python -m playwright install chromium
.venv/bin/python scripts/run_web_smoke.py \
  --dir build/web-smoke-release \
  --screenshot build/web-smoke-release.png
```

The test passes only when the extension registers, Box3D is the requested backend,
a rigid body settles on the floor, an area callback fires, a hinge moves,
separation rays cast and recover correctly, resting rigid loads remain supported
by idle/moving characters, characters stay grounded on slopes/mesh/heightfield
terrain, and an animated platform carries its character then stops cleanly.
The heightmap character starts in the grid's negative half and crosses its
center, so a corner-origin collision surface cannot satisfy the terrain check.
Direct-query checks also require correct penetration pairs, rest normals,
margin handling, ray inside/backface flags and mesh face indices. It also checks
dense-mesh support, internal-edge traversal and world-anchored pin/hinge/slider
joints. The runner waits for a submitted result frame as well as physics PASS;
inspect the screenshot separately for visual defects. The Web
workflow runs this release-export smoke test in headless Chromium before it
packages the bundle.

For desktop Firefox and WebKit sanity checks, install those Playwright browsers
and run the same exported scene:

```bash
.venv/bin/python -m playwright install firefox webkit
.venv/bin/python scripts/run_web_smoke.py --dir build/web-smoke-release --browser firefox
.venv/bin/python scripts/run_web_smoke.py --dir build/web-smoke-release --browser webkit
```

`--browser-executable /path/to/browser` can select an existing compatible browser
installation. The printed character-query timing is diagnostic, not a portable
startup or frame-rate budget. A local Firefox qualification may need
`--timeout 180` to separate slow startup from a failing physics check. Record
that longer window; it does not count as meeting a cold-start performance budget.
Desktop WebKit and touch emulation do not certify physical
iPhone/Safari or Android devices.

For a bounded desktop reload check, use the same browser context for 20 extra
loads and watch for errors for another minute:

```bash
.venv/bin/python scripts/run_web_smoke.py --dir build/web-smoke-release \
  --reloads 20 --observe-seconds 60
```

Every load must pass all physics checks. `seconds_to_physics_pass` includes the
scene's 180-frame simulation: it is not a first-frame startup measurement.
Post-PASS observation catches browser/engine errors, not memory growth or a
gameplay/frame-pacing budget. See [release qualification](docs/release-qualification.md)
for those separate gates.

## Important compatibility rules

- Official Godot 4.8 templates include dynamic-link variants, selected by **Extensions Support**. Custom templates are optional for this profile; static embedding still requires a host-owned template.
- Keep extension support enabled and thread support disabled for this profile.
- The supported no-thread profile always runs Box3D with one worker.
- Do not mix a side module and Godot template built with different Emscripten versions.
- Rebuild both the side module and templates when changing the Godot or Emscripten pins.
- Bootstrap preserves existing dependency checkouts and local edits. If a checkout differs from its pin, update it explicitly after saving your work, then rerun bootstrap.
- The default build uses WebAssembly SIMD128. Use `BOX3D_DISABLE_SIMD=1 scripts/build_web.sh` only as a diagnostic fallback.

The dependency versions used for the extension and matching templates are recorded in [`dependencies.lock`](dependencies.lock).

## Embedded Web archive for worker-main hosts

For the complete build/export recipe and the generic registration module, follow [static embedding](docs/static-embedding.md). The fork's [README](README.md#why-maintain-static-embedding-downstream) explains why this profile is maintained downstream.

The normal supported package above remains the dynamic, single-threaded route.
An embedding host that builds its own Godot Web template can instead produce
thread-capable static archives:

```bash
MAX_JOBS=4 scripts/build_web_static.sh
```

This creates one Box3D binding archive and its matching godot-cpp archive under
`bin/web/static/`. They are inputs for a host-owned Godot custom module; they are
not a complete export template and must not be mixed with another Godot API,
Box3D, or Emscripten tuple. The host is responsible for registering
`godot_box3d_main` through Godot's function-backed GDExtension loader, linking
with `dlink_enabled=no`, and validating its own `PROXY_TO_PTHREAD`,
cross-origin-isolation, physics-parity, and browser/device matrix. Keep the
ordinary dynamic/no-thread bundle as the development and rollback path.
