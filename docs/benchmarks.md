---
title: Benchmarks
---

# Benchmarks

The box-drop table below is historical upstream evidence, not a new measurement
of this downstream fork. The demo uses 5x time scale and Godot's
`TIME_PHYSICS_PROCESS` monitor. In Godot 4.7, used for these measurements, that monitor is
updated once per second with an interval maximum: percentiles of its sampled
values are not percentiles of individual physics steps. Its memory counter is
also not whole-process memory; see [fair memory comparisons](#fair-memory-comparisons).

## Box drop

The demo project's benchmark scene drops boxes onto a fixed lattice from a fixed seed, 36 at a time every 0.5s, until 4096 bodies are in the world.
Same scene, same placement, same seed on every backend, so the only variable is the physics engine.

Run on Linux, Godot 4.7.2.rc, 4096 boxes over 57s.
Lower is better except for the first column.
These numbers predate the multithreaded solver, so the Box3D column was measured with a single worker; with threading enabled its step time at high body counts improves by roughly 1.5x.

| Backend | Bodies at 16.66 ms | Median step | p95 step | Peak step | Memory |
|---|---|---|---|---|---|
| **Box3D Physics** | **1404** | **27.3 ms** | **63.1 ms** | **66.8 ms** | **117 MB** |
| Jolt Physics | 1080 | 56.9 ms | 99.9 ms | 139.9 ms | 150 MB |
| Godot Physics | 1044 | 54.6 ms | 235.5 ms | 306.0 ms | 177 MB |
| Rapier3D | 684 | 79.2 ms | 249.3 ms | 303.2 ms | 177 MB |

"Bodies at 16.66 ms" is how many boxes were in the world when the physics step first blew the 60 FPS budget.
None of the four recover below budget afterward, so it is a stable knee rather than a one-frame spike.

Box3D held the frame budget longest and stayed the most consistent under load: its p95 is close to its peak, while Godot Physics and Rapier both spike to roughly 4x their median.
That tail matters more than the median for a game, since it is what shows up as a stutter.

## Caveats

All four are past the budget well before 4096 bodies, so this measures how they degrade under overload, not a workload any of them handles comfortably.
A dense box pile is also only one workload: it rewards a solver tuned for stacked contacts and says nothing about raycasts, character controllers, or joints.
Take it as a starting point, not a ranking.

## Graphs

| Box3D Physics | Jolt Physics |
|---|---|
| [![Box3D benchmark]({{ '/images/benchmarks/box3d.png' | relative_url }})]({{ '/images/benchmarks/box3d.png' | relative_url }}) | [![Jolt benchmark]({{ '/images/benchmarks/jolt.png' | relative_url }})]({{ '/images/benchmarks/jolt.png' | relative_url }}) |
| **Godot Physics** | **Rapier3D** |
| [![Godot Physics benchmark]({{ '/images/benchmarks/godot-physics.png' | relative_url }})]({{ '/images/benchmarks/godot-physics.png' | relative_url }}) | [![Rapier3D benchmark]({{ '/images/benchmarks/rapier.png' | relative_url }})]({{ '/images/benchmarks/rapier.png' | relative_url }}) |

## Reproducing

Open the demo project, pick a backend on the main menu, and run the benchmark scene.
The export button writes a PNG and a per-frame CSV to `user://`.

## Mixed query diagnostic

With a matching native extension installed, run this opt-in diagnostic:

```sh
godot --headless --path test_project res://benchmarks/query_scratch_profile.tscn
```

It prints a `QUERY_SCRATCH` JSON record with separate motion/contact query batch
timings and result signatures. Box, capsule and cylinder queries alternate
floor/corner contacts with clear poses against primitives, tiled fixtures and
a mesh. The clear poses help expose stale scratch-buffer results. There are no
machine-dependent timing assertions, and the scene is not part of normal CI.

For an A/B, keep the scene, worker request, native pin, Godot template and browser
identical; change only the adapter binary. Warm up each case, alternate build
launch order, compare result signatures, and retain launch-level timing samples.
These batch timings are not per-tick p95, whole-game speedups or device budgets.

A bounded desktop Chromium experiment reused contact/plane buffers within a
single query call (no global cache). Across eight balanced launches, the median
of launch-level mean case medians changed from 36.47 to 36.80 microseconds for
motion queries and 11.07 to 11.68 microseconds for contact queries. The scene,
one-worker request, template and pack were identical; only the extension module
changed. All 54 result signatures matched exactly. This did not demonstrate a
speedup, so the buffer-reuse prototype was not included in the advancing source.

Separately, a local native diagnostic of repeated, identical mass assignments
changed from approximately 14.5 to 0.23 microseconds per call for a 128-fixture
body after adding no-op guards. These are isolated setter timings, not a Web or
whole-frame performance claim. A separate bounded Chromium WebAssembly A/B
(four ABBA launches, identical pack/template and one requested worker) measured
16.62 to 0.43 microseconds for that same 128-fixture case. The final explicit
mass stayed unchanged. This does not imply an improvement in frames that never
rewrite mass settings. The guards preserve custom-mode reset/reapply
behavior; see the [readiness record](physics-readiness.md#area-gravity-integration-and-unchanged-mass-settings).

## Sleeping-body dispatch diagnostic

An opt-in sparse-body diagnostic is available with a matching native extension:

```sh
godot --headless --fixed-fps 60 --path test_project res://benchmarks/sleeping_bodies_profile.tscn -- --cap=4096 --awake=0
```

Use `--cap=0` for the empty-world control and `--awake=16` for a mixed scene.
It checks the final sleep distribution and reports direct whole-tick intervals,
not the delayed Performance timing monitor. Boxes do not collide and gravity
is zero; this isolates idle/dispatch overhead, not dense-pile solver throughput.
It runs 180 warmup ticks and 1,200 measured ticks, with no timing pass threshold.

A bounded local comparison on an Intel i7-6820HQ, native x86_64 Release adapters,
official Godot 4.7 and four requested Box3D workers used two reversed-order
launches per backend. For 4,096 sleepers, launch medians were 400/482 microseconds
before awake-only dispatch, 17/17 after, and 20/21 with built-in Jolt. Empty-world
medians were 13–16 microseconds. The final adaptive implementation retained a
15-microsecond sleeper median in a follow-up check. A fully awake 4,096-body
ABBA control measured essentially equal medians of launch medians (20.43 ms
before, 20.44 ms after), with substantial launch-to-launch variation. The mixed
16-awake case improved too, but still
had large scheduling tails on the shared machine; no stable mixed-workload or
active-pile speedup percentage is claimed. Solver settings were unchanged.
These are native headless observations, not Web, rendered FPS or device budgets.

## Preview 9 axis-lock comparison

Preview 9 stays on the compatible native API. In the newer integration API,
linear and partial angular locks use a world joint per constrained body.
Full rotation lock uses fixed rotation and ordinary bodies need no joint.
We compared the two pinned adapters before choosing the preview build.

Whole-tick medians in µs, two launches per build in opposite orders.
Intel macOS, shared host, Godot 4.8 headless at 60 fixed ticks/s, Release
builds: baseline `b3c1394` / `e248625` and integration `6a4cf08` / `3acc5f6`.

| Workload | Baseline 1 worker | Integration 1 | Baseline 4 | Integration 4 |
| --- | ---: | ---: | ---: | ---: |
| 4,096 asleep | 12–13 | 14–16 | 13–15 | 13–14 |
| 1,024 free | 282–299 | 289–314 | 208–239 | 198–200 |
| Full rotation lock | 308–313 | 271–347 | 199–222 | 189–221 |
| Z translation locked | 286 | 1,052–1,124 | 193–219 | 504–549 |
| Z translation + X/Y rotation locked | 289–297 | 1,490–1,578 | 197–206 | 607–636 |
| 256 stacks four boxes high | 883–1,193 | 686–1,092 | 424–540 | 423–557 |

All awake cases used 1,024 bodies. Only the stacks collide. Each launch
ran 50 warm-up ticks per case, then 180 samples (600 for sleepers).
Sleep distribution, finite positions, support and constrained-axis drift
were checked separately from timing. See the comparison script and raw
samples in the [evidence bundle](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-embedded-qualification.zip).
The extra cost repeated on the joint-backed cases, not across all scenes.
These are not browser timings or a prediction for a project with few locks.
Both builds also passed independent local Intel macOS AddressSanitizer
checks (69 tests on the baseline, 70 on integration, 806 CCD controls each).
Revisit this migration after narrowing the solver cost, retaining all 64
mask combinations and live edits without accumulating drift.

## Fair memory comparisons

Use the same Godot build, architecture, optimization mode, renderer, assets,
body/shape/contact counts, sleep distribution and worker configuration. Keep
solver quality comparable and record differences. Measure each backend in fresh
processes, repeat in alternating order, and report both:

- **Total application cost:** OS-measured process footprint/RSS at the same phases,
  plus peak during creation, simulation and teardown. Include the loaded backend
  and its fixed buffers. An all-process peak is useful but does not identify
  which phase or allocator caused it.
- **Workload growth:** loaded-scene footprint minus a warmed empty-world baseline
  for that same backend, with the same preloaded resources. This approximates
  incremental scene cost, not pure physics allocation. Keep absolute totals too:
  subtracting the baseline must not hide a backend's fixed reservation cost.

Godot's `MEMORY_STATIC` counter is not a complete process metric. Built-in Jolt
uses Godot's allocator; native Box3D uses its own aligned allocation path, so its
engine allocations are absent from that counter. For attribution, record
Box3D's `b3GetByteCount()` separately and use equivalent accounting for Jolt;
requested allocation bytes still exclude allocator overhead, code, stacks and
other process memory. Do not add allocation counters to RSS: they overlap.

Measure steady state separately from peaks. Repeated create/free cycles reveal
unbounded growth; retained pools or an unchanged process high-water mark alone
do not prove a leak. On macOS, a footprint/VM profiler provides more detail than
RSS alone; see Apple's [memory measurement guidance](https://developer.apple.com/documentation/Xcode/gathering-information-about-memory-use).

For Web, compare the same browser/version and deployment profile, and account
for the page and workers together without double-counting a shared Wasm heap.
Report Wasm linear-memory capacity separately from live allocations and resident
RAM. `memory.buffer.byteLength`, JavaScript heap size, download size and a
configured memory limit are not interchangeable measures of application RAM.
Browser aggregate memory APIs have availability and accounting limits; see
[measureUserAgentSpecificMemory](https://developer.mozilla.org/en-US/docs/Web/API/Performance/measureUserAgentSpecificMemory).
