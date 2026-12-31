---
title: Double precision for large worlds
---

# Double precision for large worlds

**Development plan · 30 December 2026 · Proposed**

Keep single precision as the default for desktop and Web. The current addon
and templates require it. Start an opt-in build when a representative scene
loses required accuracy far from the origin and keeping the active region
near zero would be impractical. The first deliverable would be a Linux
desktop experiment with a matching Godot editor, extension and export.

## Decide whether the game needs it

Measure the smallest movement that matters at the farthest playable
coordinate. The distance along each axis matters. A long journey through
separate levels can keep every active scene close to zero.

| Absolute coordinate | Spacing between adjacent 32-bit positions |
| ---: | ---: |
| 1 km | 0.061 mm |
| 10 km | 0.977 mm |
| 100 km | 7.8125 mm |
| 1,000 km | 62.5 mm |

At 100 km, adding 1 mm to a stored position can leave it unchanged. These
values describe storage resolution. Contact tolerances, geometry and the
time step also affect what the player experiences. GDScript's scalar
`float` already stores doubles. A stock Godot `Vector3` still rounds each
component to single precision.

1. **Start with a centered scene.** Godot gives an 8,192 × 8,192 m area
   centered on the origin as a first-person guideline. Test the actual camera,
   slowest motion, smallest collider and tightest clearance in the game.
2. **Try a local simulation.** Stream tiles with local vertices and keep a
   high-precision global position or integer cell plus local offset. If
   shifting the origin, account for interpolation history, sleeping bodies,
   joint anchors, active queries, network peers and saved coordinates.
   Teleporting every body can create wakes and rebuild collision data.
3. **Consider the double build** for continuous worlds with distant players
   or simultaneous interactions that cannot share a convenient local origin.
   First show that translating the *same* scene near zero removes the error.
   Investigate failures that persist there as geometry or simulation bugs.

See [Godot 4.8's large world guide](https://docs.godotengine.org/en/4.8/tutorials/physics/large_world_coordinates.html)
for engine build requirements, platform costs and rendering limitations.

## What would change

Godot would use 64-bit `real_t` for vectors and transforms. The
[maintained Box3D engine](https://github.com/waskosky/box3d/blob/eee325473b723fddbf37abe087e28ffe79b4ee6a/docs/large_worlds.md)
already supports **mixed precision**. It widens world positions and the
translation in world transforms. Local geometry, rotations, velocities,
forces, contact solving, SIMD math and the broad-phase tree stay in floats.
Rewriting the solver or adding a runtime switch is outside this plan.

| Type | Single build, bytes | Double build, bytes |
| --- | ---: | ---: |
| Godot `Vector3` | 12 | 24 |
| Godot `Transform3D` | 48 | 96 |
| Box3D `b3Pos` | 12 | 24 |
| Box3D `b3WorldTransform` | 28 | 40 |
| Box3D `b3Vec3` / `b3Transform` | 12 / 28 | 12 / 28 |

These are measured Linux x86-64 object sizes. Larger arrays and cached
transforms can increase memory traffic and reduce cache locality, especially
on mobile or a constrained Web heap. Whole-game memory and frame cost
depend on the workload. No double-precision Godot runtime has been timed here.

Very distant objects can still generate excess broad-phase pairs. A grazing
cast can miss at the float tree traversal, and a huge single mesh can lose
detail in its own vertices. Treat 10⁷–10⁸ m as a stress range. Keep geometry
local and measure the supported range. Also check triplanar materials,
world-space GPU particles and custom shaders visually. Godot's renderer
still uses single-precision shader arithmetic.

## Starting evidence

The two snapshots use different native APIs. Each check used the matching
`waskosky/box3d` gitlink and the same
[godot-cpp 4.3 pin](https://github.com/godotengine/godot-cpp/tree/fbbf9ec4efd8f1055d00edb8d926eef8ba4c2cce).

| Adapter snapshot | Native pin | Single files passing | Double files passing | Double errors |
| --- | --- | ---: | ---: | ---: |
| [main 5ffbae6](https://github.com/waskosky/godot-box3d-embedded/tree/5ffbae62c6e077862ff288a898d463221254df0d) | [e248625](https://github.com/waskosky/box3d/tree/e2486251d63005a0dda84a49170d4dc773d9acf7) | 27/27 | 22/27 | 29 |
| [integration/next d11c80e](https://github.com/waskosky/godot-box3d-embedded/tree/d11c80e10699b0614c5d6854017dd71ec7aa2041) | [eee3254](https://github.com/waskosky/box3d/tree/eee325473b723fddbf37abe087e28ffe79b4ee6a) | 27/27 | 20/27 | 33 |

To repeat the scope check, generate separate 64-bit single and double
bindings from the pinned stock `gdextension/extension_api.json`. Use the
corresponding generated headers, native headers and `src/precompiled.hpp`
for each `src/**/*.cpp` with GCC 13.3, C++17 and
`-DNDEBUG -fPIC -Wall -fsyntax-only`. Define both `REAL_T_IS_DOUBLE` and `BOX3D_DOUBLE_PRECISION`
only on the double pass. Measure `sizeof` with the same headers. These
checks cover compilation and layout only. Multiple diagnostics can share
one cause, and silent loss of precision can compile cleanly.

Both snapshots fail in direct space queries (17 errors each), bodies,
areas, shaped objects and recovery geometry. Integration adds failures
in the physics server and space for buoyancy and hit events, plus two
more in body motion locks. Use the current integration sources for the
experiment and repeat the inventory if either pin changes.

## Implementation sequence

### 1. Prove that the host and bindings agree

Start on Linux x86-64 with the pinned Godot 4.8 source. Build an editor
and a matching export template with `precision=double`. Keep a single build
from the same revision as a control. Run each editor with
`--headless --dump-extension-api` in its own directory. Record the source,
flags and API file hash. Rebuild every extension loaded by the test project.

**Resolve motion result pointers first.** With the stock API file, the
godot-cpp header generated for double precision declares both `_cast_motion` output
fractions as `float *`. The
[Godot 4.8 interface](https://github.com/godotengine/godot/blob/6b1d9928daae3867beddb1110a99468b4b09cf34/servers/physics_3d/physics_server_3d_extension.h#L139)
uses pointers to `real_t`. A four-byte write into an eight-byte result
can compile and still give a bad answer.

- Compare generated method signatures, argument metadata, struct sizes,
  alignment and offsets for motion, rest, ray and contact results. Check
  array strides and callbacks that pass data through `void *`.
- Try the matching dump with `GODOT_CUSTOM_API_FILE` in godot-cpp CMake
  and `custom_api_file` in SCons. If the pinned generator cannot represent
  the host, isolate a compatible binding revision or generator fix. Retain
  the existing single build's Godot 4.3 compatibility check.
- Use a minimal extension to write two distinct, nontrivial fractions.
  Read both back through Godot and verify adjacent data stays intact.
  Require an exact signature match before migrating the adapter. Avoid
  pointer casts and hand edits to generated headers.

### 2. Make precision one build choice

| Surface | Work |
| --- | --- |
| CMake | Replace the forced `OFF` in `CMakeLists.txt` with a precision option that defaults to `single`. Derive `BOX3D_DOUBLE_PRECISION`, forward `FLOAT_PRECISION` in `cmake/GodotBox3DExternalGodotCpp.cmake`, and propagate `REAL_T_IS_DOUBLE` to consumers of the imported target in double builds. |
| SCons | Use `precision` in `SConstruct` to select godot-cpp and set `BOX3D_DOUBLE_PRECISION` consistently for the native C sources and the adapter. Keep SIMD and thread selection independent. |
| Build outputs | Separate generated bindings, precompiled headers, object files, caches, archives, libraries and staged projects by precision. Isolate godot-cpp's shared `gen/` directory. Preserve current single package names. |
| Selection | Use Godot's [single and double feature tags](https://docs.godotengine.org/en/4.8/tutorials/export/feature_tags.html) in the root, test and smoke `.gdextension` files. Guard against unqualified library entries matching the wrong host. Update packaging and verification together. |

Add compile-time checks for scalar widths and native types. Retain the
native link guard. Log the expected mode and check `b3IsDoublePrecision()`
before creating a world. Reject a mismatched package before Godot calls
into an incompatible extension. Test each host with a matching addon
and verify it rejects the other addon. Check a single → double → single
rebuild for accidental cache reuse.

### 3. Separate world positions from local vectors

In `src/misc/type_conversions.hpp`, use distinct names for position,
direction, world transform and local transform conversions. Overloading
only on Box3D types breaks when the single build aliases them. Keep
absolute coordinates wide until after subtracting a nearby origin.

| Code to review | Rule and regression |
| --- | --- |
| Bodies, areas and shaped objects | Use `b3Pos` and `b3WorldTransform` for creation, synchronization, teleports, centers of mass and kinematic targets. Round-trip a small move with an offset center before and after a space transfer. |
| Forces, locks and joints | Distinguish a world application point from a relative lever arm. Use `b3SubPos` for differences and `b3OffsetPos` to restore a world point. Check torque, anchored joints, moving platforms and lock resets. |
| Contacts, callbacks and cached state | Preserve world hit points and the buoyancy plane point. Keep normals, relative anchors and velocities local. Verify sleep, wake, removal, transfer and destruction with pending events. |
| Shapes and terrain | Keep mesh and heightmap vertices in local frames. Check narrowing, transform order, rotated compounds, terrain boundaries, holes, face indices and collision margins. |

Make narrowing to float explicit at each local boundary. Check for
non-finite or out-of-range inputs there. Audit cached values, comparisons,
direct array copies and debug drawing even where the compiler is silent.
For camera-relative drawing subtract the camera position before narrowing.

Pay particular attention to the shared world anchor body. A local float
anchor on a body at zero can still encode the entire world offset. Test
two far-apart anchored joints concurrently. If either drifts, give each
anchor a nearby reference frame and test its lifetime across space changes.

### 4. Keep each query close to its origin

Start in `src/spaces/box3d_physics_direct_space_state_3d.cpp` and
`src/misc/box3d_recovery_geometry.cpp`. Integration already centers some
overlaps and recovery work in [5530df9](https://github.com/waskosky/godot-box3d-embedded/commit/5530df9ae08945b8492b3941d6ca3c370f886d1b).
Follow that convention through the remaining paths.

1. Pass the ray start, shape origin or character pose as a full-width
   `b3Pos`. Subtract endpoints before converting a displacement to float.
   Replace zero-origin casts that embed large absolute positions in vertices.
2. Build proxies, recovery planes and contact witnesses in the same local
   frame. Expand bounds for margins and sweep, then round outward with
   `b3OffsetAABB` or the corresponding lower and upper rounding helpers.
3. Convert local results back once. Native world hit points already carry
   the origin. Preserve fractions, normals, masks, exceptions, initial
   overlaps, backface behavior and nearest-hit ordering.
4. Cover point and shape overlaps, ray and shape casts, `collide_shape`,
   `rest_info`, closest points, separation rays and `body_test_motion`.
   Include both sides of a shared terrain edge and a near miss.

**Closest points need a native review.** Both pins take and return
float vectors for world points in `b3Body_GetClosestPoint`. The
[implementation](https://github.com/waskosky/box3d/blob/eee325473b723fddbf37abe087e28ffe79b4ee6a/src/body.c#L540-L562)
also makes the pose relative to zero. Test a sphere with a 1 mm center
offset near zero and at 100 km. Add an origin-relative or `b3Pos` path
that keeps the target and witness precise. Retain the existing float API
for callers that need it. Check the shape-level equivalent too.

Make native changes with a regression in
[waskosky/box3d](https://github.com/waskosky/box3d). Keep the existing CCD
response test there. Advance the gitlink, `dependencies.lock`, validation
and package receipts together to a tested immutable commit. Both build
systems should compile that source directly.

### 5. Qualify the desktop build

Use one repeatable scene at zero, ±10 km and ±100 km, with an optional
1,000 km stress run. Translate the whole setup and subtract that translation
from the outputs. Keep shape sizes, local vertices, inputs, tick rate,
worker count and seed fixed. Define the actual game tolerances before testing.

| Check | Proposed acceptance criterion |
| --- | --- |
| Precision control | At ±100 km the double build preserves a 1 mm translation through Godot → native body → Godot to within 0.01 mm for an unrotated, stationary body. Demonstrate the lost increment in the single control. |
| Queries | Compare near and far placements in double. Require the same hit or miss, collider, shape and face for unambiguous cases. Compare local points, normals and both fractions against the near case using the existing test tolerances. Include a clear path and a partial hit. |
| Simulation | Check a settling stack, sliding character, moving support, joint load, sensor crossing and high-speed wall impact. Compare penetration, drift, response and event counts. Include hit and fluid cases on integration. |
| Lifecycle | Exercise removal, reattachment, cross-space transfer and freeing an object from a callback. Require balanced events, valid references and clean teardown. Use sanitizers for lifetime-sensitive code. |
| Compatibility | Keep the single suite green. Test repeatability within each build. Allow different sleep ticks and hashes between precision modes. Keep multiplayer peers and replay files on an identified, compatible build. |

Teach `scripts/run_headless_tests.sh` to select matching precision,
host, build directory and staged library while retaining the backend
activation check. Extend `direct_query_geometry_test.gd`,
`shape_cast_contract_test.gd`, `character_terrain_motion_test.gd` and
`world_joint_test.gd` where practical. Run affected tests and nearby
lifecycle cases during iteration. Include `--ccd` for continuous
collision detection (CCD) work.

Before qualifying a candidate, run the native large-world tests, the full
headless suite with native CCD controls and the combined physics smoke.
Confirm `Box3DPhysicsServer3D` in the editor and exported game. Start
with a separate Linux double job in CI. Keep the existing single jobs.
Qualify Windows and macOS individually after Linux passes. Record which
host versions and architecture slices have actually run.

### 6. Measure the tradeoff before expanding support

Warm up both Release builds, then run single, double, double and single
on the same hardware. Keep the engine revision, compiler settings, SIMD, worker
count, physics rate and workload fixed. Use a typical near-origin game
scene and a distant scene with identical local geometry. Verify equivalent
simulation work before comparing timings.

- Report median and p95 physics step, worst step, query cost, actual ticks
  and frame pacing. Count broad-phase candidates where available.
- Record total process memory, peak and growth over a warmed empty scene.
  Include native allocations. For Web, also measure Wasm heap growth,
  startup and download size. Count shared memory once. Avoid concurrent
  builds during timing.
- Set frame, memory and loading budgets per target up front. Continue only
  if accuracy improves enough to justify the measured cost. If measurements
  are noisy, record the uncertainty and defer the performance decision.

### 7. Extend exports only where needed

| Target | Additional work and evidence |
| --- | --- |
| Ordinary Web | Build matching double editor and custom dynamic-link templates, plus the non-threaded Wasm side module. Keep official single templates for the default path. Test load, export and physics in the browser. |
| Static Web | Update `examples/godot_static/box3d_static/SCsub`, archive selection, `scripts/build_web_static_templates.sh` and the manual `web-static.yml` workflow. Retain wasm32, SIMD, threads, `proxy_to_pthread=yes`, `dlink_enabled=no` and the matching readback patch. Relink Debug and Release with both matching archives. |
| Mobile | Build each requested ABI with matching templates and bindings. Run the physics and lifecycle scenes on real devices. Check sustained pacing, memory pressure, heat and suspend/resume. Mark untested devices explicitly. |

Include precision in cache keys, artifact names, manifests, checksums
and replay validation. Update `verify_port.py`, `package_addon.py`,
`web_template_cache_key.py`, `prepare_static_web_replay.py` and export
helpers under `scripts/`. Test mixed-package rejection, run
`python3 -m unittest discover -s scripts/tests` and check shell and workflow syntax.

Use the existing browser physics smoke scene with the new distance cases
in Chromium and Firefox. Keep the static build receipt, exported Wasm
identity, rendered frame and cleanup results together. Reuse an archive
only for harness changes with identical build inputs. Measure browser
page responsiveness separately from physics worker count. Software
rendering can check correctness. Use hardware WebGL2 for device budgets.

## Effort and release decision

These are rough engineering estimates for one developer familiar with the
fork. The host binding experiment is the first point to revise them.

| Milestone | Estimated effort |
| --- | --- |
| First Linux editor and export experiment with a body and a cast | 3–7 working days |
| Desktop implementation and regression coverage, including the experiment | 2–4 weeks total |
| Both Web profiles, if required | 1–3 additional weeks |
| Broader desktop, Web and mobile qualification | 5–10 weeks total |

Publish each supported profile separately with matching editor, templates,
addon, pins, API dump hash, test results, measured range and known gaps.
Record one qualification result per candidate. Document binary resource
resaves and test save/load and network precision before migration. Preserve
the previous single-precision bundle and a copy of the project and saves.
To roll back, restore the whole matching set and verify backend activation,
queries and the representative scene again.
