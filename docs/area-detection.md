# Area detection and dormant work

The [monitoring and field follow-up](physics-readiness.md#rearming-triggers-and-refreshing-sleeping-contacts)
is on both downstream branches, not in the published preview 8 binaries.
It does not change native Box3D, Godot, worker defaults or solver settings.

## Behavior

The [later live geometry update](physics-readiness.md#continuous-area-overlaps-during-shape-edits)
keeps an existing pair when a convex shape changes size or local pose but
remains inside. Crouching no longer restarts triggers or drops a tick of
gravity or damping. Real exits, disabling and removal still end overlaps.
This does not extend to mesh rebuilds or removing and re-adding a slot.

- Detection uses the observing area's mask against the visitor's layer. A body
  accepting the area's layer does not authorize the area to detect it or apply
  gravity/damping. The symmetric body/body contact rule is unchanged.
- `monitorable` controls whether another area can detect the visitor, including
  live toggles. A monitoring-disabled but monitorable area remains a visitor.
- Enabling monitoring reports eligible overlaps after the next sensor step,
  including pairs kept alive for gravity or damping. Restoring a mask in the
  same tick still gives one enter. Moving a visitor outside before that step
  no longer gives a false enter and exit. Established subscriptions still
  receive live transitions. Callback generations discard queued work from
  replaced subscriptions or an area's previous space attachment.
- On `integration/next`, layer and mask eligibility is sampled at the sensor
  step, not a second time during callback delivery. A change in between
  cannot drop the only enter for a retained pair. An exclusion that persists
  through the next step produces the matching exit.
- Every native shape pair carries its actual Godot indices. Partial shape exits
  no longer disappear. Godot retains one object-level enter/exit through its own
  pair counts. Removing an unused slot rebinds surviving indices without a false
  object-level exit; teardown retains the old identity for balanced removals.

The native custom filter reads only adapter state. Callback eligibility is
cached when registered; actual callable validity is checked again when flushing
on the main thread. Filtering does not call Godot's Callable API on native workers.
These semantics follow the [Godot Area3D contract](https://docs.godotengine.org/en/stable/classes/class_area3d.html).
The existing concave-visitor limitation remains unchanged.

## Retained visitors on integration/next

When a new monitoring subscription starts, retained pairs use the visitor's
current object ID. This matters for a server-created RID bound to a node
after it entered a gravity field, or reused before monitoring is re-enabled.
Each shape's exit uses the ID reported at entry. Changing the ID alone does
not force a physical exit or restart an active subscription.

### Passive areas

Areas without monitoring callbacks or field overrides keep their configured
collision mask in Godot and use a zero outgoing mask in the native filter.
The initial optimization in `13626da` pruned passive pairs at the leaves.
Each monitorable sensor still searched the trees every step.

One observer covering 1,024 monitorable-only spheres on layer 1 with mask 1
reported all 1,024 at the end of every timed window. With the same scene and masks:

| Spheres per cluster | Before (ms/tick) | After (ms/tick) |
|---|---:|---:|
| 1 (separated) | 0.76–0.82 | 0.74–0.81 |
| 16 | 1.59–1.71 | 0.73–0.89 |
| 64 | 4.81–5.29 | 0.96–1.03 |

Godot 4.8 stable on Intel macOS, Release, one requested worker, headless
fixed 60 FPS. Spheres of radius 0.3 shared a center per cluster, with
centers 2 units apart. Ranges are two launch means per build in ABBA order
(`c97fac1` vs `13626da`), each with 10 settling and 60 timed ticks. These
are whole-tick wall times, not solver timings or Web frame rates. The sparse
case does not establish a gain. The [static Web smoke and worker comparison](web-stress.md#static-web-worker-comparison)
used the same adapter changes in a different workload.

## Work reduction and limits

The adapter now uses `b3Shape_SetSensorVisitorOnly` from native Box3D
`b94e501` for monitorable areas without callbacks or field overrides. These
areas skip their own three tree searches and continuous hits. They keep
their layers and proxies for direct queries, and convex areas remain visible
to other observers. A passive area with `monitorable = false` disables sensor
events entirely.

The adapter sets the role on new fixtures and refreshes it when monitoring,
monitorability or field membership changes. The next step retires outgoing
overlaps or collects new ones, including stationary pairs. The observer's
existing overlap survives these direction changes. An override continues to
collect overlaps even without callbacks.

An active area keeps its search role when its mask temporarily goes to zero.
Tying the role to every zero-mask transition required an extra pass over all
shapes on each such edit. In a Linux Release test of 32 eight-shape areas
this increased median main-thread CPU time per batch from 15.7 to 24.7 µs.
The two builds alternated in two ABBA blocks with 2,048 batches per run.
Keeping the role tied to subscriptions preserves the existing mask edit path.

In a single-worker native test with one observer and 1,024 monitorable-only
spheres, tree queries per settled step fell from 3,075 to 3. The observer
retained all 1,024 visitors. With 64 spheres per cluster the tree reported
77,632 node visits before and 1,024 after. With 1,024 active fields in
clusters of 16, both builds made 3,075 queries and 30,704 node visits.
These counts compare `22419d0` and `b94e501` with the adapter's mirrored
filters. The historical Web results below predate this change.

Damping and uniform gravity configuration are recomputed only when dirty:
membership, area settings/priority, body settings/mode, custom integration or
attachment changes invalidate them. Sleepers receive configuration edits without
being awakened. Local gravity forces are applied to the smaller relevant/awake
population, using the current native awake set rather than stale move events.
Mass and gravity scale stay live; point gravity is evaluated at the awake body's
current position. Point-field movement and strength edits do not rebuild
the list of occupants. Newly entering or leaving bodies still change that
list, and a waking body uses the latest field on its first step. Direct-state
getters still resolve current settings on demand.

Active sensors still perform native overlap queries on every step. Game, Web
and device frame times need separate measurements with matching builds.

## Updating overlapping fields

The per-body index added in `67e1e61` used to sort the entire list after each
addition or priority change. Each edit now removes any entry for that area
and finds its new position by binary search. Finding the old entry and
shifting pointers still take linear time. The [priority test](../test_project/tests/area_priority_test.gd)
checks that reads between steps see the new order, including descending RID
for ties and disabling and restoring a field that stops further accumulation.

On Linux x86-64 with Godot 4.8, a Release adapter and one Box3D worker,
64 sleeping bodies shared all fields. The table shows median thread CPU
time in milliseconds for reversing every priority and then restoring it.
The run order was ABBA then BAAB, with A at `be82609` and B using ordered
insertion. Both builds used native Box3D `67b1841`.

| Fields | Previous | Ordered insertion |
| ---: | ---: | ---: |
| 8 | 0.161 | 0.138 |
| 32 | 1.507 | 0.571 |
| 64 | 13.236 | 1.545 |
| 128 | 62.186 | 3.101 |

One- and two-field timing ranges overlapped. In a separate Callgrind run
the adapter executed 0.98% more instructions for the two-field priority
batch and 92.8% fewer for 64 fields. These measurements cover batches of
live edits. They do not estimate ordinary frame times or Web performance.

## Validation

The focused [detection regression](../test_project/tests/area_detection_contract_test.gd)
covers directed live filters, monitorability, monitoring restart with/without
overrides, rapid subscription replacement, body/area compound pairs, slot
compaction and dormant query visibility. It also checks that adding a second
passive fixture, toggling the reverse mask, and removing fixtures one at a time
preserve the original observer's enter and exit sequence.
The [environment regression](../test_project/tests/area_environment_cache_test.gd)
checks edits while asleep, the first wake step, moved point fields, mode changes
and custom integration. Existing area priority/gravity/CCD, damping, cleanup,
space teardown and shape lifecycle checks remain applicable.

The combined smoke adds the required `Area filtering/monitoring/shapes: PASS`
check inside its existing movement window. Matching ordinary and freshly linked
static Web qualification is required; an old template cannot validate this code.
Local Intel macOS Release checks passed the two new regressions and 12 nearby
physics/lifecycle tests, plus backend activation and the combined smoke. Twelve
existing tooling checks and port validation passed.

The frozen [runtime source `7ffff92`](https://github.com/waskosky/godot-box3d-embedded/commit/7ffff92cfadc259b20691b16bb5093593b4180ff)
retains native Box3D `abdff5c` and the unchanged Godot 4.7/Emscripten 4.0.20 tuple.

- [Fresh static Web qualification](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47586631566)
  passed all 28 required checks in Release/Debug with Chromium 159.0.8154.6 and
  Firefox 159.0 (Playwright 1.65.2). Both Release workloads passed all six cycles
  with stable post-warm-up node/resource counts and no captured errors.
  Download `godot-box3d-embedded-static-web`; keep its archive, checksum,
  `BUILD_MANIFEST.json`, export manifests and browser reports together.
- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47586631706)
  passed Linux, Windows, universal macOS, minimum Godot, ASan runtime, UBSan
  runtime and sanitizer compilation. The Linux log confirms all 65 physics
  tests and 774 native CCD controls passed. This closes the inherited
  macOS/ASan runner gap for this newer runtime, not for historical artifacts.
- [Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47586631602)
  passed extension/template production, all 28 Release Chromium checks and
  packaging. This independently qualifies that separate profile.

The static archive SHA-256 is
`03a858a02d044627a927221b05953c62a6b7e2e3ed803ff5a57cf6137040058d`.
Its clean source/native-fork receipt, all six packaged entries and tested export
template identities independently verify. Recorded template SHA-256 values:

- Release: `4654d91a349301b2b76cd0e1d9c5e9b1dcdb60667585ffcaf9920292b9259e1f`
- Debug: `f02cd67ffe61a4116d088cdda017889978a1403aa05ecf164ee0f7151f090b7e`

These are functional/software-GL checks, not physical-device, visual acceptance,
application-budget or memory-leak certification. No release, `main` promotion
or consumer deployment was performed.

## Bounded native timing observation

Same official Godot 4.7, Intel i7-6820HQ, Release x86_64 adapter/native archives,
one requested Box3D worker, 4,096 separated sleeping bodies and one covering
area. The fixture and query visibility stay enabled in the two workloads below.
The area is neither monitoring nor monitorable. Only the second workload has a
constant damping override. Unchanged old/new binaries were launched in ABBA
order, two launches each. Each launch used two reversed-order windows per mode,
60 warmup ticks and 300 direct whole-tick samples per window, with exactly
4,096 sleepers throughout. No compilation ran during timing.

| Workload | Before median tick | After median tick |
|---|---:|---:|
| Unused covering area | 3.46–4.16 ms | 0.016–0.026 ms |
| Constant damping override | 4.02–4.22 ms | 4.11–4.55 ms |

Cells show window-level median ranges, not confidence intervals. The first
workload demonstrates removed unnecessary sensor work. The second does **not**
demonstrate an end-to-end improvement: the median of launch-level window medians
was about 4.12 ms before and 4.31 ms after (roughly 5% higher). Native overlap
queries remain active and correct directed filtering adds work. Shared-host
variation and two launches cannot establish the precise cause or a stable budget.
Do not dismiss the higher result as harmless noise or advertise a damping win.

The disabled-fixture cost control remained around 0.015–0.027 ms, but disabling
geometry changes query visibility and is not the implemented optimization. These
are native/headless observations, not rendered FPS, Web or device measurements.
No meaningful RAM improvement was measured or claimed. Earlier uncached-Callable
filter measurements are development evidence, not the final implementation.
The timed library predates only the tail-slot-removal guard and whitespace
cleanup; those do not affect the measured steady-state path. The final runtime
was separately rebuilt and its focused regressions passed.
