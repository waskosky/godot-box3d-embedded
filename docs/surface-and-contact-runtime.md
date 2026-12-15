# Static surfaces and sleeping contact reports

This advancing `integration/next` batch is not in the published preview 8 or the
reviewed adapter `main`. Use matching new native and Web artifacts; old templates
do not acquire fixes when a source branch changes. No upstream PR work is resumed.

## Corrected behavior

- Area `REPLACE_COMBINE` discards higher-priority accumulated gravity, then keeps
  evaluating lower-priority fields **and world defaults**. It no longer silently
  turns off world gravity. Replacing a point field also replaces its
  position-dependence metadata. Other override modes and damping rules are unchanged.
- `StaticBody3D` constant linear/angular surface velocities now carry touching
  rigid bodies through friction, without moving the static geometry. Angular
  velocity is evaluated at the contact position, not approximated by one constant
  conveyor vector. Surface edits wake existing touching sleepers; settings survive
  detachment and are cleared on body-mode changes. Existing kinematic movement and
  animated-target behavior are unchanged; this does not redesign their API.
- Characters, direct-state point velocities, rest queries and contact reports
  share the same surface point-velocity calculation. Ordinary static-body
  translational/angular state getters still describe actual motion, not a moving
  mesh. Surface response works on differently oriented surfaces, not just floors.
- Contact impulses include full-tick linear friction as well as normal response.
  Native friction is central to a manifold, so the adapter distributes it once
  among its points, weighted by normal support. Summing all points preserves the
  linear impulse; it is not a reconstruction of per-point friction torque.
  A truncated contact list naturally contains only the selected share.

These follow the [Area3D override modes](https://docs.godotengine.org/en/stable/classes/class_area3d.html#enum-area3d-spaceoverride)
and [StaticBody3D surface contract](https://docs.godotengine.org/en/stable/classes/class_staticbody3d.html).
As in Jolt's contact implementation, a conveyor is a friction target, not a motor
pushing along the contact normal. It does not sweep or rotate static geometry.

## Native foundation

Both CMake and SCons compile the maintained native fork at immutable
[`7628cad`](https://github.com/waskosky/box3d/commit/7628cad3b485ab9a1578846139594fba47ad38ab).
It includes the previously pinned awake enumeration and CCD corrections.

The optional `b3World_SetSurfaceVelocityCallback` supplies world-axis velocity at
a non-dynamic body's center of mass during contact preparation. The adapter
installs it only while the space has a nonzero static surface. Workers read
adapter values only, without scripting or Callable calls. The native scalar,
wide-convex and wide-mesh paths use consistent friction/twist/rolling targets.
This uses the existing solver, not a kinematic-body replacement or an adapter
source overlay. Callback state is host-owned and is not recorded/replayed.

Native `b3Manifold.totalFrictionImpulse` sums actual substep friction impulses,
including warm starting; it does not multiply the final substep by four. The
snapshot layout advances to 13 and retains existing version/layout rejection.
Clients must rebuild against matching native headers and binaries.

## Conservative sleeping-report reuse

An unchanged rigid sleeper retains its last flattened contact snapshot. A native
move/final-sleep event invalidates it. In the original batch these changes
advanced a shared revision: transforms, shape/slot/data edits, filters, body modes,
materials/surfaces, instance identity, attachment/removal and collision-joint
changes. Report-limit edits invalidate that body's snapshot, including positive
limit changes. Static and kinematic reporters still refresh normally.

The revision deliberately invalidates more than the minimum. A continuously
edited or moving-kinematic scene can lose the reuse benefit; no reverse-contact
graph or world-wide overlap cache is added. Removing or freeing the other
endpoint must never leave a stale collider RID or shape index. This reduces
reporting work, not collision detection, solver iterations or physics accuracy.
Later builds narrow invalidation for [kinematic targets](physics-readiness.md#same-space-assignments-and-scoped-kinematic-contact-refresh),
[poses and filters](physics-readiness.md#kinematic-motion-boundary-normals-and-local-edits),
[surfaces, mass, identity and exclusions](physics-readiness.md#shape-casts-sleeping-fixtures-and-contact-edits)
and [live fixture edits](physics-readiness.md#sleeping-contacts-and-live-fixture-edits).
[Body removal, transfer and mode changes](physics-readiness.md#rearming-triggers-and-refreshing-sleeping-contacts)
now capture touching reporters before a pair can be broken. An unregistering
body cannot be queued again. A full refresh remains the fallback for body-wide
report edits when the native candidate list exceeds the reporting population.

For a [stable static slot](physics-readiness.md#godot-48-and-terrain-queries),
moving, replacing, disabling, removing the last slot or editing a resource
attached just once on that owner can use the old fixture. Enabling or appending
has no old neighbors to visit. The owner still refreshes. A compound fixture
scan walks the body list but only copies its own touching pairs; it gets a
budget of roughly 64 edge visits per reporter before a full refresh becomes
preferable. This is a cost heuristic, not a limit on contacts or wakeups.
Renumbering, edits spanning several slots on one owner, moving bodies and
whole-body poses retain body-wide handling.

Changing a sleeping rigid body's effective local center of mass now wakes it,
including when returning to automatic calculation. A body can tip if the new
center lies beyond its support. A mass-only edit that leaves the final center
unchanged does not trigger this wake. No explicit wake is needed after a
center change, even when contact reporting is off.

Persistent-load list membership remains unchanged. Sleeping loads omit redundant
non-waking native force calls, but the measurement below shows **no improvement**
for that workload. Awake-only load-list traversal and native active-sensor caching
remain separate, deferred work; they are not prerequisites for this batch.

## Bounded native timing

Before: runtime `7ffff92`, native `abdff5c`. After: frozen runtime
[`ac3d778`](https://github.com/waskosky/godot-box3d-embedded/commit/ac3d7789c88dd6b243cf2a5802ace07612d3af47),
native `7628cad`. Same Godot 4.7 official Intel macOS executable, Release compiler
settings/bindings, one requested physics worker and 4,096 separated sleeping
boxes on a floor. All geometry stays enabled. Reporting windows retain 16,384
contact points. No local build ran during measurement.

Four sequential launches in before/after/after/before order, two reversed windows
per mode in each launch; 30 warmup and 300 direct whole-tick samples per window.
Every window confirms all 4,096 bodies asleep. Shared host, not an isolated lab.

| Workload | Before median tick | After median tick |
|---|---:|---:|
| Reporting off | 0.016–0.017 ms | 0.016–0.017 ms |
| Four reported points per sleeper | 1.769–1.959 ms | 0.077 ms |
| Persistent force, reporting off | 0.092–0.098 ms | 0.099–0.102 ms |

Cells are window-median ranges, not confidence intervals. The contact-report
workload demonstrates roughly 96% less whole-tick cost in this diagnostic. Its
p95 windows were 2.313–2.993 ms before and 0.091–0.172 ms after. These are not
solver-only timings, rendered FPS, Web/device results or an overall game speedup.
The persistent-force result is slightly higher; do not claim a win or dismiss
the difference as established harmless noise.

No RAM reduction was measured or claimed. The new native friction total adds
12 bytes per persistent manifold. Active solver scratch also grows (20 scalar
bytes per manifold before any SIMD alignment), and adapter bodies gain surface
vectors/revision flags. Reusing existing report buffers removes repeated work,
not their retained capacity. Fair RAM comparisons still need matching builds,
body/shape/contact counts and sleep distribution, separating engine allocations
from total process/browser memory.

## Follow-up: unchanged kinematic targets and default point gravity

In `integration/next`, assigning an identical pending kinematic target or
rewriting the current pose of a stationary kinematic body no longer invalidates
unrelated sleeping contact reports. A different pending target can still be
replaced, and a current-pose write while velocity is nonzero still commands a
stop. Real moves retain the conservative invalidation rules.

Local native Release A/B on Intel macOS, Godot 4.7, one requested worker:
4,096 separated sleeping bodies, 16,384 reported contacts, and one distant
animated platform repeatedly assigned its current pose. Two launches per build
in before/after/after/before order, two 160-tick windows per mode per launch.
The median tick ranges went from **2.49–2.96 ms** to **0.081–0.086 ms** with
reporting on; without the pose writes the controls were 0.076–0.116 ms across
both builds. Reporting-off controls stayed under 0.04 ms. All bodies remained
asleep and the platform stayed put. This is a headless workload diagnostic,
not overall game, browser, or device performance, and measures no RAM change.

The default area's point gravity now samples each affected body's position.
Terminal local overrides still exclude the default field; replace-combine
continues into it. The uniform default remains a native world acceleration.
The [default area test](../test_project/tests/default_area_test.gd) covers
opposite sides of the field, live switches, gravity scale/mass, and custom
integration without an automatic force. The [platform test](../test_project/tests/kinematic_platform_test.gd)
checks repeated targets, pending-target replacement and velocity-driven stops.
The prior qualified native build fails the new point-field assertions. The
updated build passed the two focused tests, nine nearby physics checks, and
backend activation. These fixes do not advance the pinned native dependency
or update older builds.

## Validation and current qualification

The three behavior regressions fail with the old runtime and pass with this one:
the expanded [area priority test](../test_project/tests/area_priority_test.gd),
[surface test](../test_project/tests/static_surface_velocity_test.gd) and
[contact-report test](../test_project/tests/contact_report_cache_test.gd).
The latter covers momentum balance, sleeping reports, report-limit changes,
fixture recreation, exceptions, detachment and deletion. Twelve additional
backend/nearby lifecycle checks passed locally. Twelve tooling checks and port
validation passed. The physics portion of the 30-check combined fixture passes
locally; headless rendering does not reach its render-frame fence, which still
requires actual browser qualification.

The complete local native suite passed with existing determinism goldens intact.
`SurfaceContactTest` covers convex, mesh and forced scalar-overflow contacts on
floors/walls/ceilings, angular spin/carrying, one/four substeps, full linear
momentum balance and supported SIMD widths. Other native CCD/recording tests
remain enabled; no solver/worker defaults or acceptance tolerances were relaxed.

Qualification was dispatched once for frozen adapter source `ac3d778`:

- [Native fork/platform qualification](https://github.com/waskosky/box3d/actions/runs/47598916276): passed,
  including sanitizer, double-precision, scalar ARM64, optimized and Emscripten jobs.
- [Adapter native/platform/sanitizers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47599166112):
  passed, including all 67 Linux tests, platform builds, ASan runtime, minimum
  Godot compatibility and sanitizer compilation.
- [Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47599166111):
  passed extension/templates, Release Chromium smoke and packaging.
- [Fresh static Debug/Release Web, both browsers and cleanup workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47599180415): passed.
  All 30 required checks passed in both profiles and both browsers, with no
  reported errors. Both Release workloads completed six stable cleanup cycles.

These results qualify frozen `ac3d778`, not the subsequent
[CCD/query corrections](ccd-and-query-corrections.md), which need matching artifacts.
Physical devices, visual acceptance, application budgets and RAM/leak
certification remain separate gates. No adapter `main` promotion, release,
upstream submission or consumer deployment is part of this batch.
