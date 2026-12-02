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

This fixes collision placement; it is not the compressed native-heightfield
fast path. Mesh construction and baked copies can use more memory on large maps.
Qualify representative terrain sizes before treating this as a performance
improvement. Dynamic concave bodies and concave sensor visitors remain unsupported.

`test_project/tests/heightmap_geometry_test.gd` checks independently calculated
surface heights/normals, both sides of the centered grid, bounds, shared owners,
body/attachment rotations, an attachment move, rigid support, a non-planar cell,
NaN holes and an all-hole grid. Live shared-resource invalidation is a separate
adapter concern; the integrated lifecycle candidate covers it without bundling
that unrelated change into this geometry candidate.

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
results. Godot static-memory values exclude Box3D/GPU allocations; use an external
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
