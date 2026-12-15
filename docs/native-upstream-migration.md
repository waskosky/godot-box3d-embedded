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

The maintained native fork has integrated `erincatto/box3d` main through
`c49bcc63b0a4adabab43042cdcafd6cf9d5cedf3`, preserving the downstream corrections.
The validated native source is
[`f3f34148625d0ae93af2da24be594cd094494a8a`](https://github.com/waskosky/box3d/commit/f3f34148625d0ae93af2da24be594cd094494a8a);
its [integration record](https://github.com/waskosky/box3d/blob/f3f34148625d0ae93af2da24be594cd094494a8a/docs/upstream-sync.md)
details the merge and compatibility changes. All nineteen native CI jobs passed
[qualification](https://github.com/waskosky/box3d/actions/runs/47653112000), with one
unchanged Windows sanitizer retry after an initial time limit. The source was
then promoted to native `main`; subsequent note updates do not change that runtime.

This adapter deliberately remains on the pre-migration native API. The
[previous live geometry pin](https://github.com/waskosky/box3d/commit/76a45f1947e536d669ef1291895cb4be0b1253e2)
refreshes cached shape centers for CCD and wind after in-place edits.
The newer integration API already does this. See the
[overlap checks](physics-readiness.md#continuous-area-overlaps-during-shape-edits).
The previous pin [`c10c0ac`](https://github.com/waskosky/box3d/commit/c10c0ac0a38882d29df4416831ff5a97a4b32445)
adds contact rediscovery after joint removal and one-pass filter edits on top of
the one-pass material edits in
[`ac80caf`](https://github.com/waskosky/box3d/commit/ac80caf9cb4f31515ad052698c826c43b0cb7fbe)
and maintained native
`a497d081387f94c7aa724016278c9d8c92bd65b9` on `adapter/compatible-materials`.
The earlier [CCD/query batch](ccd-and-query-corrections.md) with `a497d08` has
its own qualification; those binaries contain neither the material batch nor
the later native upstream integration. Do not update the submodule or lock
alone, mix new headers with an old archive, or treat fork `main` as an unpinned
production dependency.

Before advancing the adapter pin:

- Replace removed per-body `b3MotionLocks` APIs with a tested mapping to the new
  constraint/fixed-rotation APIs. Preserve every Godot linear/angular axis-lock
  combination, rigid-linear mode, live edits, rotated bodies and detach/transfer.
  A planar angular-lock joint is not automatically a substitute for an arbitrary
  single-axis angular lock; do not drop unsupported combinations silently.
- Audit scheduler/host code for enqueue's `b3TaskType` argument and new pull/phase
  completion protocol. Preserve worker-main ownership and callback lifetimes;
  do not use function-pointer casts as a migration.
- Carry forward the body material and filter batches and joint-removal fix, and keep the maintained CCD
  response/sensor, surface/friction, moving-mesh, query and lifecycle regressions.
  Reuse native tests where appropriate rather than creating adapter-side source
  overlays.
- Advance the immutable submodule/lock/validator together, build matching native
  artifacts, then run affected regressions and one combined qualification batch.
  A newly linked static Debug/Release host needs actual browser physics checks.

This is a migration boundary, not a reason to roll back the native fork or replace
its dependency with the original upstream repository. No consumer deployment or
upstream PR work is included.
