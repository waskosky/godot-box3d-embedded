# Native upstream integration and the adapter pin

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
