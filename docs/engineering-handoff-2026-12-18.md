# Box3D engineering handoff · 18 December 2026

**Next useful test:** run the existing static Release scene on an accelerated
WebGL2 machine. Check the rendered frame and cleanup before comparing worker
counts. We already have software-browser correctness results. We do **not**
have sustained device budgets or a reason to change the worker default.

## Pick the right tree

These are reproducible checkpoints, not moving branch tips:

| Purpose | Adapter | Native Box3D gitlink |
| --- | --- | --- |
| Reviewed `main`, preview 9 baseline | [3e08b87](https://github.com/waskosky/godot-box3d-embedded/tree/3e08b87c6ba096d8469c86de0d338135431daa5e) | `e2486251d63005a0dda84a49170d4dc773d9acf7` |
| `integration/next` build under test | [6555be9](https://github.com/waskosky/godot-box3d-embedded/tree/6555be972c5184f86bcefd93de5fc04649ccdeb2) | [6bfd5e2](https://github.com/waskosky/box3d/commit/6bfd5e257c8e59885aa7af00c669923ae894bb6b) |

Read the [integration evidence at 65b3604](https://github.com/waskosky/godot-box3d-embedded/blob/65b3604dda5c368485b5ecdee2eb1571957e6381/docs/physics-readiness.md#swept-impacts-and-bulk-shape-edits)
for the measured cases, artifacts and known limits. The new impact API and
native changes below are **not** in preview 9. For a fresh reproduction:

```sh
git clone https://github.com/waskosky/godot-box3d-embedded.git
cd godot-box3d-embedded
git switch --detach 6555be972c5184f86bcefd93de5fc04649ccdeb2
git submodule update --init --recursive
scripts/bootstrap_dependencies.sh --check
```

For new work start a branch from the current `origin/integration/next` after
reviewing the delta. Never use `submodule update --remote` for reproduction.
Fix the solver in [waskosky/box3d](https://github.com/waskosky/box3d), retain
the CCD regression there, and move the gitlink and `dependencies.lock` together.
Do not substitute a branch tip, patch the dependency during the build or wait
on upstream. Read [AGENTS.md](../AGENTS.md) before publishing; upstream PR
work is paused.

## Shortest path to new evidence

1. Confirm the actual headed browser has hardware WebGL2. Record OS, GPU,
   driver and browser. An awake display, a working canvas or a successful
   physics assertion does not rule out software fallback. Stop timing on
   context loss, SwiftShader, llvmpipe or an unidentified renderer; compare
   a blank Godot export before attributing a startup failure to the solver.
2. Use Godot 4.8 stable as `godot` on PATH, Python 3.10+ with Playwright
   1.65.2 and Chromium installed, and an authenticated GitHub CLI. From the
   clean checkout above, use fresh output directories. While the
   [static bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185589695/artifacts/17177767881)
   is available, reuse it. Before export, check that the inner bundle ZIP's
   SHA-256 is `772eb6c0d7f3ce3042d77c1036e15d01e8364a2fa570194b0482721b8ea429a8`.

```sh
gh run download 50185589695 -R waskosky/godot-box3d-embedded \
  -n godot-box3d-embedded-static-web -D build/download
python3 scripts/prepare_static_web_replay.py \
  --archive build/download/dist/web-static-templates/godot-box3d-embedded-static-web.zip \
  --artifact-run-id 50185589695 --output build/replay
python3 scripts/export_web_smoke.py --profile static --target release \
  --template build/replay/templates/godot-box3d-static-web-release.zip \
  --output build/web-smoke
python3 scripts/run_web_smoke.py --dir build/web-smoke --browser chromium \
  --headed --output build/smoke.json --screenshot build/smoke.png
```

Replay checks receipts, artifacts and build inputs. If unavailable or
incompatible, [build matching templates](static-embedding.md) instead.
Keep build, replay and export manifests with the browser results. Static
means threads on, extension side module off, proper cross-origin isolation
and a matching host readback patch. A new engine pin requires a relink.

3. Confirm `Box3DPhysicsServer3D` is active, inspect the captured result
   frame (including text), then collect **one** representative run:

```sh
python3 scripts/run_web_stress.py --dir build/web-smoke --headed \
  --probe-input --output build/representative.json
```

Check `graphics.renderer`, `hardware_timing_eligible`, physics errors and
cleanup after each cycle. On this exact build, static Debug and Release each
passed 33/33 in Chromium and Firefox under software rendering. Release
returned to 7 nodes, 4 resources and 1,339 objects after each of six cycles.
These counts help detect drift, not total RAM. [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185590238)
passed the Linux and Windows tests and Linux UBSan (71 tests, 808 CCD
controls), but the two macOS jobs were cancelled. Local Intel ASan is not
arm64 coverage. Keep this gap open until equivalent checks complete.

## Changes worth protecting

- **Hits and CCD.** [Impact semantics](https://github.com/waskosky/godot-box3d-embedded/blob/65b3604dda5c368485b5ecdee2eb1571957e6381/docs/behavior-differences.md#opt-in-impacts-and-water):
  opt in on the body whose collision matters. `box3d_body_take_hit` consumes
  its strongest confirmed hit from the last step, not every contact. Use
  `approach_speed` and incoming anchor velocities (including spin), not
  post-solve velocities. The incoming midpoint is not exact time of impact.
  Check glancing response, orientation and gravity, not just penetration.
- **Fluids and sleep.** Apply buoyancy once per body per tick with local
  gravity and the consuming timestep. Compound drag must not reverse motion.
  Keep no-op loads, unchanged platform commands and irrelevant filter edits
  quiet; actually removing support or enabling an overlapping solid must wake
  the affected sleeper.
- **Ownership and queries.** Preserve observer/query visibility when pruning
  passive area pairs. Snapshot active spaces before callbacks; test transfer,
  deletion and replay. For terrain changes check both sides of shared edges,
  transformed casts, support normals and shape indices.
- **High-contact edits.** Body teardown uses one contact walk. Repeated edits
  can reuse a lazy index; invalidate it before IDs recycle. Clearing 4,096
  touching fixtures went from 68.056 to 2.026 ms in the recorded native
  microbenchmark. This excludes the next step, costs retained capacity and
  is not a Web frame-time claim. Measure a sparse control too.

## Make the next decision cheaply

- If physics fails, isolate one before/after case. For this integration
  snapshot a focused native check with Godot 4.8 is
  `scripts/run_headless_tests.sh --ccd impact_buoyancy_test.gd area_gravity_integration_test.gd`.
  It builds the adapter and checks the backend. Add nearby lifecycle tests
  when ownership changes; save the full matrix for a settled candidate.
- If physics passes but frames stall, follow the [Web workload](web-stress.md).
  Separate worker-main scheduling from solver workers. Hold the Wasm,
  browser, renderer and scene fixed; compare one worker with the target
  count before sweeping more settings. Report frame tails, page gaps,
  actual ticks and query time separately. Earlier software runs varied
  little by worker count; do not infer a hardware optimum.
- For [benchmarks](benchmarks.md#fair-memory-comparisons), alternate matched
  runs and report peak step separately from typical steps. Include total
  process footprint and peak, plus growth above each warmed empty baseline.
  Godot's static allocator misses native Box3D allocations. Do not add
  allocator counters to RSS or count shared Wasm memory once per worker.
- Append one scoped result to [physics readiness](physics-readiness.md).
  Keep hardware budgets, physical Android/iOS Safari, background/resume
  and exact host qualification separate per [release gates](release-qualification.md).
  No automatic promotion, release or upstream submission follows from smoke.
