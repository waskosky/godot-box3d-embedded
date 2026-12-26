# Heightmap geometry

`HeightMapShape3D` uses a grid centered on the shape origin, with one-unit sample
spacing and row-major heights. Local attachment translations and rotations must
move the collision surface just as they move its Godot debug geometry.

If a project added an offset to compensate for the old corner-origin collision
bug, remove that workaround when adopting this candidate.

The pinned Box3D heightfield API creates a corner-origin grid and cannot apply a
fixture-local transform. The adapter therefore builds a centered static mesh:
identity attachments share its geometry, and transformed attachments reuse the
existing owned-mesh baking/lifetime path. The original height array remains the
resource's data. The adapter feeds indexed grid triangles directly to Box3D,
sharing vertices by sample index and retaining native edge identification. It
does not keep a second copy of the grid as individual triangle faces.
Grid cells use Godot's diagonal and winding; triangles touching
non-finite heights are omitted, so NaN vertices create holes without entering
the native mesh builder. An entirely empty grid creates no collision fixture.

Construction is lazy. Setting the dimensions and heights before adding an
owner stores only samples. The first identity owner or bounds request builds
the shared mesh. An owner with a local transform builds its own mesh directly
from the samples, skipping the unused identity copy. Live geometry edits
detach the owners before releasing the old mesh and rebuilding their fixtures.

For positive axis-aligned X/Z spacing and unit Y, the adapter removes only
interior lines of runs of three or more identical, finite rows or columns.
Both ends stay at their original coordinates. The surface between matching
lines varies along just one axis, so this preserves its slopes without a
height tolerance or a new seam inside the tile. An isolated changed sample
keeps its row and column. Complete grids use Box3D's row-major cell hierarchy.
Grids missing triangles and rotated copies use the general mesh hierarchy.
The height array and its dimensions are unchanged on readback.

Mesh construction and baked copies can use more memory on large maps.
Qualify representative terrain sizes before treating this as a performance
improvement. Dynamic concave bodies and concave sensor visitors remain unsupported.

`test_project/tests/heightmap_geometry_test.gd` checks independently calculated
surface heights/normals, both sides of the centered grid, bounds, shared owners,
body/attachment rotations, an attachment move, rigid support, a non-planar cell,
NaN holes and an all-hole grid. It also checks a rectangular grid with
repeated lines, a scaled first owner, a shared identity owner and live edits.

## Bounded construction diagnostic

After building the native addon, run the opt-in profile outside the regression suite:

```sh
/path/to/godot --headless --path test_project \
  --script res://benchmarks/heightmap_profile.gd -- --grid=257 --cycles=3
```

It times resource construction, an identity owner, a translated/rotated attachment,
and two separate writes to shared height data: an equal copy (`unchanged_update_ms`)
and a real edit (`shared_update_ms`). It also times cleanup. Rays verify the updated
surface placement for both owners. `TERRAIN_PROFILE` contains machine-readable
results. Compare `first_install_ms` (resource plus first identity owner) across
revisions so moving work between those phases cannot count as a speedup.
`triangles_per_owner` describes the input grid before any line removal.
Godot static-memory values exclude Box3D/GPU allocations. Use an external
process-memory measurement too, and do not interpret retained capacity as a leak.

On 2026-11-09 UTC, three cycles per size with Godot 4.7 and the Release adapter
on macOS 15.7.1 / Intel i7-6820HQ / 16 GB RAM gave these diagnostic ranges:

| Grid / triangles per owner | Resource | Identity owner | Baked owner | Shared update | Process peak RSS |
|---|---:|---:|---:|---:|---:|
| 65 / 8,192 | 5.8–6.8 ms | 3.3–5.7 ms | 6.4–6.9 ms | 5.3–5.8 ms | 100.1 MiB |
| 129 / 32,768 | 26.7–30.8 ms | 14.4–15.1 ms | 29.1–30.9 ms | 22.5–24.8 ms | 107.2 MiB |
| 257 / 131,072 | 121.8–137.8 ms | 68.9–70.1 ms | 140.3–167.4 ms | 109.8–118.3 ms | 147.1 MiB |

All placement checks passed. After each cycle, counts returned to one node and
two resources; the report itself retains small dictionaries. Peak RSS, measured
with `/usr/bin/time -l` in a separate process for each grid, includes the engine,
both owners, allocator capacity and all three cycles. This was a contended host,
not a comparative benchmark, Web timing budget or proof of leak freedom.

The results support measuring real terrain sizes before choosing chunking,
background construction or a native-heightfield path. No terrain representation
or scheduling behavior is changed by this diagnostic.

### Grid builder comparison

December 26, 2026. Godot 4.8, single-threaded Web release on Android 8,
Adreno 530, Chrome 132.0.6834.164. A separate diagnostic set shape data,
attached one static owner and entered the physics space. The table shows
median total milliseconds, three samples after one warm-up. The control
was `8698c2d`. The candidate used native revision `eee3254`. Both kept
the same engine, fixture, renderer and browser host.

| Input | Control | Grid builder |
|---|---:|---:|
| 129 × 129, small raised patch surrounded by level ground | 72.94 | 2.21 |
| 129 × 129, uneven throughout | 90.55 | 40.74 |
| 65 × 65, uneven throughout | 24.07 | 9.94 |
| 65 × 65, uneven with two-unit X/Z spacing | 37.87 | 11.98 |

The uneven cases benefit even when no line can disappear. In a separate
alternating native WebAssembly probe on the same device, the median time to
partition 32,768 triangles was 46.65 ms with general splits and 2.28 ms
with grid splits. All 4,096 rays hit in each trial. The remaining build work
includes shared edges and vertex rings. These short measurements exclude
game logic and rendering. Large live height edits still need a frame budget.

### Place a shared tile without building a second mesh

For a tile on its own `StaticBody3D`, put the translation and rotation on
the **body** and leave the child `CollisionShape3D` at identity. Reuse the
same `HeightMapShape3D` resource. A nonidentity **shape** transform requires
a separate mesh. Moving the parent changes every child: do not apply this
shortcut to a compound body with independently placed shapes.

Preview 9 baseline, Godot 4.8 Release on a shared Intel Mac, headless, one
worker. Two static owners, the same heights, one placed a quarter unit
higher and rotated 0.2 radians around Y. We moved this transform between
the body and its child. Three off-center rays agreed within 0.000001 units
before editing; both owners reported the expected heights after editing.
Medians across three construction/edit/removal cycles per launch:

| Grid | Add second owner: child → body (ms) | Shared edit: child → body (ms) | Extra rotated mesh (MiB) |
| --- | ---: | ---: | ---: |
| 129² | 26.64 → 0.018 | 49.68 → 14.39 | 1.39 |
| 257² | 78–85 → 0.020–0.022 | 141–153 → 71–73 | 5.52 |
| 513² | 389 → 0.030 | 674 → 333 | 22.05 |

Only 257² used two launches per placement in opposite orders. That case
had a peak process RSS of 150–151 MiB with the child transform versus
142 MiB with the body transform. Peak memory footprint was about 86–87
MiB for both. The last column comes from a separate native indexed-grid
probe with edge identification: live Box3D bytes for the additional
mesh only, not process, temporary construction or Web memory. The native
counter returned to its initial value after both meshes were destroyed.

There is also a cost **before** attachment. In a separate 257² test, setting
depth after width built the intermediate grid in 63–70 ms, then assigning
the intended samples took another 63–64 ms. Build and attach large tiles
off the gameplay path. The [qualification bundle](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-embedded-qualification.zip)
includes the probes and measurements. These timings are not frame budgets.

If you **already manage terrain with server RIDs**, create a heightmap
with `PhysicsServer3D.heightmap_shape_create()` and submit the finished
grid once via `shape_set_data(rid, {"width": w, "depth": d, "heights": samples})`.
Use a row-major `PackedFloat32Array` and release owned RIDs when done.
Do not mutate a node's shape RID behind its resource. In the separate
`one_call.gd` control, the two 257² builds took 65–66 ms versus 136–149 ms
with successive resource setters. The first body attachment stayed under
0.1 ms in both cases. This avoids an intermediate build, not the cost of
constructing the final surface.

### Grid construction on integration/next

The [integration candidate](native-upstream-migration.md#centered-world-lock-comparison)
uses median splits for a complete, untransformed grid whose highest
and lowest samples differ by less than one cell width. The centers of
the two triangle bounds coincide in X/Z within a cell. At this relief
the longest split axis follows the grid. Holes, greater relief and
baked transforms retain the general surface-area builder. Applying
median splits unconditionally increased node count and slowed rays on
a rough grid. Edge detection, winding and eager preparation are unchanged.

On the same 257² two-owner setup above (one baked), resource creation
fell from 115–125 to 76–82 ms and shared edits from 116–126 to 100–102 ms.
First identity attachment stayed below 0.1 ms. Two launches per build
in opposite order, medians of three cycles, Godot 4.8 headless Release
on a shared Intel Mac. Peak RSS was about 150–151 MiB on both. Local
vertical rays and sphere queries checked both rolling and rough surfaces;
no query speedup is claimed. These changes are not in preview 9.

### Updating terrain at runtime

Assigning a collision attachment its exact existing transform is a no-op: it
keeps the fixture and any ongoing area overlap. Actually moving a transformed
attachment, or changing the height data, still rebuilds geometry synchronously.
Writing identical samples (including matching NaN holes) keeps the existing
fixtures. Comparing an independent copy still costs a pass over the samples.
When edits are local, batch them into one height-data update per affected tile;
measure that update in the target browser before choosing tile dimensions.
For example, 16 separate 33×33-sample tiles cover the same 128×128 cells as
one 129×129-sample tile. Place the shapes by their centers and update the
duplicated boundary samples in every adjacent tile (up to four at a corner).
Give each editable tile its own shape resource. This reduces the rebuild for a
small brush; more fixtures can increase steady-state or broad-phase cost, so it
is not a reason to subdivide terrain that stays unchanged.

On 2026-12-01, a one-worker desktop Chrome comparison of Preview 7 and the
indexed-grid adapter used identical game data on both static Release hosts.
For a 129×129 grid, median synchronous call times were 38.4 → 0.004 ms for an
identical transform, 36.6 → 26.1 ms for a real attachment move, and 68.1 →
50.6 ms for a shared height-data edit. These are paired-build diagnostics
(two runs per build, software WebGL), not mobile timings or frame rates.
The [matching Debug/Release host qualification](https://github.com/waskosky/godot-box3d-embedded/actions/runs/46755840120)
separately exercises the standard physics scene in Chromium and Firefox.
