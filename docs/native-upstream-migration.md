# Native upstream integration and the adapter pin

The integration pin is [`3532041`](https://github.com/waskosky/box3d/commit/35320414d23eee8836de2dcbfbfded708165adbc).
Resetting an empty body with a custom center now restores its world center
as well as the local one. A spinning rigid body keeps the velocity of its
origin, and switching to kinematic before the first fixture no longer gives
that origin a spurious velocity. See [compound setup and force timing](behavior-differences.md#building-compounds-and-applying-forces).

## Live compounds, rotation locks and detached forces

[`ca31a95`](https://github.com/waskosky/godot-box3d-embedded/commit/ca31a956508c7781b6b3881e3abcce6a1303c41f) is an integration snapshot, not preview 9.
The [native suite](https://github.com/waskosky/box3d/blob/35320414d23eee8836de2dcbfbfded708165adbc/test/test_body.c),
six focused headless checks (including backend activation), 806 CCD controls
and the combined physics scene passed locally. The scene covers switching an
empty rigid body to kinematic, adding a live sensor shape, changing rotation
lock during sleep and applying a force while detached after a mass reset.

On Intel macOS, Godot 4.8 Release, fixed 60 Hz, one requested worker:
parenting 1,024 existing collision nodes sharing one box, including tree
entry and the first physics step, in ms. Two launches per build in ABBA order.

| Parent | Live before (`ac75c21`) | Live after | Preassembled on `ca31a95` |
| --- | ---: | ---: | ---: |
| AnimatableBody3D | 40.2–40.5 | 5.7–5.9 | 4.0–4.5 |
| Area3D | 41.6–43.7 | 7.0–7.3 | 5.2–5.4 |
| RigidBody3D | 97.5–103.4 | 106.6–113.4 | 4.4–5.0 |
| StaticBody3D | 5.96–6.02 | 6.82–6.86 | 3.95–4.46 |

At that revision only consecutive edits to the same kinematic body or area
shared the extent scan. For both, the time from finishing setup to the next
physics frame was under 0.53 ms in all live samples, already included above.
The rigid and static controls were slower in this small shared-host sample;
these numbers do not measure steady-state or Web performance.

The [ordinary Web export](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49901017384/job/153790836258)
passed 32/32 checks in Chromium 159.0.8154.6 with no browser errors.
See the [desktop jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49901017254)
and [fresh static host build and browser reports](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49901019573)
for their separate results. The earlier `b35f3f6` builds do not contain the
native center correction.

### Alternating between live compounds

The adapter now links pending extent updates through each existing shape
index. A space still has one shared slot for smaller owners. Detaching the
owner removes its link. Dropping below 64 slots hands any outstanding edit
back to the shared slot, even if only a disabled shape was removed.

In a local Linux x86-64 Godot 4.8 Release comparison against `b236f45`, two
kinematic bodies each had 1,024 boxes. Alternating owners for every transform
edit took 121.7 ms before and 7.6 ms after, including the first physics step.
The number of full extent scans fell from 2,048 to two. Alternating appends
took 68.9 and 10.3 ms respectively, with 127 scans remaining during assembly.
These are median elapsed times across four launches per build in ABBA then
BAAB order at fixed 60 Hz with one worker. Grouped and small controls varied
on the shared host. This measures a synthetic edit burst. Browser performance
and steady-state frame rates remain unmeasured for this change.

## Rays at shared edges

The preceding ray snapshot pinned [`8fb27c3`](https://github.com/waskosky/box3d/commit/8fb27c36d1afb31ef7c6941efcd3c78f51a7e0c9).
See the [adapter candidate](https://github.com/waskosky/godot-box3d-embedded/commit/dd5360e325cb56a90e6fce79ce676f55fe27dd1a)
and its [desktop](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741228619),
[ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741228575) and
[embedded Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741231734)
runs. These results apply to `dd5360e`, not to Preview 9, which is unchanged.

An oblique ray from below could miss both triangles of a continuous sheet
and select a farther object. Both native API lines now test the same signed
edge volumes for either winding. No triangle is enlarged. Two-sided rays
still include the start point; front-only rays still require positive travel.
The [compatible fix](https://github.com/waskosky/box3d/commit/df5b8a23fb62949c694a63fa0c5bda3b02889380)
does not change the pin on downstream `main`.

The native suites passed on the integration (SIMD) and compatible (scalar)
builds. In Godot 4.8 on integration, 4,096 rays aimed at a shared diagonal
from below went from 97 misses to zero on a square mesh and from 132 to zero
on a heightmap. These deliberately targeted rays do not estimate a general
miss rate. The [Web scene](../web_smoke_project/smoke_test.gd) also checks
an oblique ray while changing the mesh flag. It failed locally with the old
binary and passed with the new one, as did eight focused headless checks.

- [Ordinary Web in Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741228575/job/153231846753)
  passed the updated scene. The fresh [static build receipt and browser results](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741231734/artifacts/16974274756)
  show 32/32 checks passing on both Debug and Release in Chromium 159 and
  Firefox 159. All six packaged files matched the receipt, and both exported
  Wasm hashes matched their templates. Each browser's six Release workload
  cycles settled at 7 nodes, 4 resources and 1,339 objects after cleanup.
  These hosted software-GL checks do not establish device performance.
- [Linux 4.8, Linux 4.3, Windows 4.8 and Linux UBSan](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741228619/attempts/1)
  each passed 70 headless tests and 806 native CCD controls. Neither macOS
  job acquired an ARM64 runner on the first attempt. See the
  [targeted retry](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49741228619/attempts/2)
  for the universal build and AddressSanitizer checks.

The extra ray pass now needs at least one live heightmap or backface-enabled
mesh, including sensors. With 4,096 static boxes and one distant one-sided
triangle, median time for 4,096 default `intersect_ray_into` queries changed
from 5.01 to 3.86 ms for short hits, 1.81 to 1.45 ms for clear gaps and 42.86
to 31.65 ms for grazing misses. Hit counts matched. Shared Intel Mac, Godot
4.8 Release, one physics worker, eight batches per build in ABBA launch order
against `be628ee`. When the pass was required (4,096 upward hits on a flat
heightmap), timings overlapped: 4.72 vs 4.91 ms. These are local query costs,
not Web or frame-rate gains.

## Live center and mesh edits

The [preceding candidate](https://github.com/waskosky/godot-box3d-embedded/commit/b32f8825addfa07ff3dcc1e411b0b427959626f3)
also includes the [heightmap construction change](heightmap-geometry.md#grid-construction-on-integrationnext).

An angular-only joint now follows the local center of mass, even before
its first linear lock. Changing the center explicitly or moving a fixture,
then locking X, produced no unforced displacement or spin after 12 ticks.
Changing only a concave mesh's backface flag now updates rays without
replacing contacts or waking sleepers. On a 32,768-triangle grid the three
flag changes took 0.275–0.278 ms each, down from 37.6–38.8 ms.

Spaces without live concave or heightmap fixtures skip the backface pass.
With 4,096 static boxes, 4,096 default rays grazing just above the boxes
took a median 33.3 ms vs 46.7 ms before (four batches per build, ABBA launch
order). All missed as expected. Other timings overlapped. These are local
Godot 4.8 Release probes on a shared Intel Mac, one physics worker, against
`437a7c7`, not a general frame or Web speedup. All nine focused checks
(including backend activation) passed locally, as did the combined physics scene.

## Native pins and compatibility

The [terrain endpoint fix](physics-readiness.md#godot-48-and-terrain-queries)
uses [`e248625`](https://github.com/waskosky/box3d/commit/e2486251d63005a0dda84a49170d4dc773d9acf7)
for the baseline and [`3acc5f6`](https://github.com/waskosky/box3d/commit/3acc5f639d4366771ffdf81d1e1921c9ed716b67)
for the newer integration API. The move to Godot 4.8 does not switch native
API families or raise the minimum desktop GDExtension API.

The earlier [capsule ray correction](physics-readiness.md#capsule-rays-small-turns-and-compound-supports)
advanced the compatible native pin to
[`add9db3`](https://github.com/waskosky/box3d/commit/add9db3903dbbcc520ac2a558a0254bcd83811f3)
and the new-API integration pin to
[`9926366`](https://github.com/waskosky/box3d/commit/9926366e2450144857c60eb7e032f9da6de89871).
It changes the ray calculation and regression cases only, not the API boundary.

The maintained native fork integrated `erincatto/box3d` main through
`c49bcc63b0a4adabab43042cdcafd6cf9d5cedf3`. The
[qualified merge](https://github.com/waskosky/box3d/commit/f3f34148625d0ae93af2da24be594cd094494a8a)
preserves downstream behavior corrections, including the CCD response/sensor
regressions. Its [integration record](https://github.com/waskosky/box3d/blob/f3f34148625d0ae93af2da24be594cd094494a8a/docs/upstream-sync.md)
details the merge and its [19-job qualification](https://github.com/waskosky/box3d/actions/runs/47653112000).

The compatible branch backported the live shape centroid correction in
[`76a45f1`](https://github.com/waskosky/box3d/commit/76a45f1947e536d669ef1291895cb4be0b1253e2).
The integration pin already includes it; see the
[overlap checks](physics-readiness.md#continuous-area-overlaps-during-shape-edits).
The previous adapter runtime uses
[`c10c0ac`](https://github.com/waskosky/box3d/commit/c10c0ac0a38882d29df4416831ff5a97a4b32445)
on `adapter/compatible-materials`. The migration previously pinned
[`0b89558`](https://github.com/waskosky/box3d/commit/0b8955820a119bad9b1577bb4a634c54d161b2e4)
on `adapter/native-api-next` in the same maintained fork. This keeps the material
and filter batches and joint-removal contact rediscovery, based on the new task
and constraint APIs. The submodule, lock and validator move together. CMake
and SCons compile the same native source without an adapter overlay.

## Axis-lock mapping

- A rigid body's linear locks constrain its center of mass against a shared,
  world-aligned anchor. Pose or center-of-mass edits establish a new anchor;
  locks are rebuilt on space or mode changes, and released with the body.
  Live flag edits update an existing constraint in place: continuously locked
  coordinates retain their anchors, and only newly enabled axes capture their
  current coordinates. Releasing and re-enabling an axis captures a new anchor.
- Fully locked rotation and rigid-linear mode use native fixed rotation.
  Effective inverse inertia is zero while locked, but the physical tensor
  remains available for unlock. No helper joint is needed for this alone.
- Partial angular locks constrain the selected **world velocity components**
  with the maintained fork's motion-lock joint option. Its solver rows react
  through the inertia tensor without imposing a reference orientation or
  removing a second axis. A planar angular lock is not equivalent.
- Kinematic motion is commanded rather than solved: velocity and animated
  target commands honor the mask, while explicit teleports remain legal.
  Unlocked bodies do not get a motion-lock joint.

Linear joints have finite solver compliance rather than exact coordinate
projection. Under the existing area gravity regression, the observed
deflection was about 0.07 mm and stopped growing, with zero locked-axis
velocity. The test checks a 0.2 mm position bound and no continuing drift.
Body/world sizes, timesteps and loads still affect constraint error.

The initial migration rebuilt the constraint on every flag change. Resetting
an unchanged axis to its deflected position accumulated error: toggling an
unrelated flag for 120 ticks under normal gravity moved a continuously Y-locked
body about 5.7 mm. With in-place updates it stays within the same approximately
0.07 mm deflection as the no-edit control. The regression now checks the 0.2 mm
bound through unrelated linear/angular edits, full/partial rotation-lock changes,
and capture of newly enabled or re-enabled coordinates. The browser mass/lock
fixture repeats unrelated edits under gravity within its existing time window.

Real flag changes also wake sleepers, while no-op writes and space-transfer
cleanup remain quiet. That separate correction is shared with the reviewed
baseline; it does not require the new native API. In-place edits avoid native
joint/island bookkeeping, but no general solver-step or Web speedup is claimed.

### Centered world-lock comparison

Against a static, world-aligned anchor, the linear and angular rows at a
dynamic body's center of mass are independent. The solver now skips the
frame and lever-arm math in that case. It keeps joint softness, accumulated
impulses and the angular inertia tensor. Offset, moving, rotated-frame and
orientation locks retain the general solve. A native regression compares
positions, spin, force and torque with a stationary kinematic anchor under
load, with warm starts both on and off.

Same [preview 9 comparison](benchmarks.md#preview-9-axis-lock-comparison),
rerun on a shared Intel Mac, Godot 4.8 Release. Whole-tick medians in µs
for 1,024 awake noncolliding bodies, two launches in opposite order:

| Locks | Workers | Preview 9 physics | Previous integration | Optimized integration |
| --- | ---: | ---: | ---: | ---: |
| Z translation | 1 | 263–266 | 1,021–1,030 | 482–531 |
| Z translation + X/Y rotation | 1 | 261–271 | 1,453–1,462 | 593–832 |
| Z translation | 4 | 163–210 | 426–430 | 264–266 |
| Z translation + X/Y rotation | 4 | 163–215 | 564–606 | 273–274 |

No measured Z drift. Native determinism and 806 CCD controls passed, as
did the focused Godot checks including all 64 masks and the combined
physics scene locally. The joint-backed path still costs more than preview
9 here. These are not browser timings or a general frame-rate prediction.

## Task ownership and artifacts

Both hosts already call the blocking `b3World_Step` entry point. Box3D's own
driver joins the pull-model phases before Godot reads events, invokes callbacks
or tears down the world. We do not implement a separate task queue or cast a
legacy callback signature. Ordinary Web stays serial; worker-main builds keep
the configured internal physics worker count. The new runtime requires new
matching editor, Web side-module and static host binaries. Native snapshots use
layout 15 and the recording stream is 8.14; use the original binary to play
snapshots with older layouts.

The focused regression covers all 64 masks on rotated bodies, live mode and
axis changes, shifted centers, transfer and space destruction. The established
browser fixture also checks translated and angular motion under impulses.
Native checks alone do not qualify a newly linked static host. See
[Web preview qualification](web-preview.md) for the matching candidate's
receipts and browser results. No consumer deployment or upstream PR work is
included.
