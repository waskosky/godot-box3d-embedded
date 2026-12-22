# Physics readiness

This is a validated development milestone, not production certification.
Downstream `main` records the reviewed baseline and its stated qualification;
`integration/next` combines independent candidates for downstream testing;
upstream pull requests remain based directly on upstream `main`.

The [Web preview qualification](web-preview.md) records the current static Debug/Release CI results and the separate local browser workload comparison, including its failed Firefox deadlines and unqualified hardware/device budgets.

The advancing [area detection and dormant-work change](area-detection.md) fixes
directed filters, live monitoring and shape notifications while reducing unused
sensor work and repeated environment calculation. Its qualification is separate
from older preview artifacts.

The next [static-surface/contact-report batch](surface-and-contact-runtime.md)
corrects override composition, adds non-moving surface response and full friction
impulses, and avoids rebuilding unchanged sleeping contact reports. Its frozen
source and matching qualification are recorded separately from published previews.

The [CCD/query/lifecycle follow-up](ccd-and-query-corrections.md) fixes missed
sensor crossings, reverse motion exceptions, expensive exception cleanup,
inverted joint limits, sensor-only report invalidation and rounded closest points.
Its matching qualification is separate from the earlier surface/contact artifacts.

The [native API migration](native-upstream-migration.md) maps Godot axis
locks to the newer native solver and retains the built-in task driver. It
uses a separate immutable pin and fresh binaries; the reviewed baseline's
pin and published preview binaries do not change with it.

The [capture investigation](web-capture-diagnosis.md) separates physics PASS,
render submission, cached-navigation handling and the still-unresolved glyph
artifacts. A successful console check is not a visual acceptance result.

## Swept impacts and bulk shape edits

[Adapter 6555be9](https://github.com/waskosky/godot-box3d-embedded/commit/6555be972c5184f86bcefd93de5fc04649ccdeb2)
pins [Box3D 6bfd5e2](https://github.com/waskosky/box3d/commit/6bfd5e257c8e59885aa7af00c669923ae894bb6b)
on `integration/next`. Rebuild consumers, including static hosts.

- A spinning box striking a wall at 30 m/s now has the same inverse
  inertia and next-step response with or without bullet mode in the
  isolated glancing case (normal velocity +0.583 m/s, previously
  −0.113 m/s for the bullet). In the [gravity check](../test_project/tests/area_gravity_integration_test.gd)
  equal world and area gravity now give −0.0294 m/s vertically at the wall.
  A balanced force, neutral buoyancy and a locked axis no longer acquire
  a +0.134 m/s kick. This is not a general claim of trajectory parity.
- Repeated shape edits on one busy body can reuse a temporary contact
  index. A first edit, a small body or a body with fewer than 64 contacts
  still uses a direct walk. The index preserves contact order and is
  invalidated before contact IDs can be reused. Capacity is retained
  per world (12 bytes per reserved entry, counted in contact memory).

Intel macOS, Godot 4.8, Release extension, 60 Hz. One static support
with a dynamic sphere touching each fixture. Medians of three calls
after warm-up, alternating loaded and empty supports, vs the preceding
pin. Timings exclude scene setup and the following physics step.

| Operation | Previous | New |
| --- | ---: | ---: |
| Clear 4,096 shapes | 68.056 ms | 2.026 ms |
| Free shared shape, 4,096 uses | 69.380 ms | 2.066 ms |
| Resize shared shape, 4,096 uses | 72.401 ms | 7.438 ms |
| Resize 512 of 2,048 | 7.290 ms | 0.938 ms |

With no contacts the 4,096-shape clear took 0.889 vs 1.026 ms. These
are local stress probes, not a general frame-time or Web speedup.
Both native precision suites, 808 CCD controls, six focused Godot
checks and the combined physics smoke passed locally.

[Hosted headless checks](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185590238/attempts/1)
passed 71/71 tests and 808 CCD controls on Linux (Godot 4.3 and 4.8),
Windows (4.8) and Linux UBSan (4.8). GitHub could not assign the two
macOS arm64 jobs on the first attempt. [Capacity retry](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185590238/attempts/2).
Local Intel macOS AddressSanitizer checks passed 7/7, including shape
lifecycle and area-gravity CCD; they do not qualify Apple Silicon.

The [ordinary Web run](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185590174)
passed in Chromium. The [package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185590174/artifacts/17177062623)
checksum and all five manifest entries matched.

[Static Debug and Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185589695)
passed 33/33 checks each in Chromium 159.0.8154.6 and Firefox 159.0.
After each of six Release workload cycles both returned to 7 nodes,
4 resources and 1,339 objects. These software-rendered runs cover the
existing smoke scene, not device performance, total memory or the local
bulk-edit benchmark. All six [bundle files](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50185589695/artifacts/17177767881)
matched the manifest. Both exported Wasm files matched their new templates,
differed from the preceding build and used the matching smoke script.
Inner ZIP SHA-256:
`772eb6c0d7f3ce3042d77c1036e15d01e8364a2fa570194b0482721b8ea429a8`.

## Glancing impacts, compound removal and changing timesteps

[Adapter 9622588](https://github.com/waskosky/godot-box3d-embedded/commit/962258899d2f9209e38c5042dae447b2e1bbe9ad)
pins [Box3D eb4d7ff](https://github.com/waskosky/box3d/commit/eb4d7ffa083813f89eda1284348aa3b1a11e678f)
on `integration/next`. Rebuild native consumers and relink static hosts.

- [Glancing hits](../test_project/tests/impact_buoyancy_test.gd) now report
  the incoming contact midpoint. A sphere hitting a wall at y = 0.49 m
  previously reported y = 0.657 or 0.990 m at 20 or 60 m/s of lateral
  motion (60 Hz), outside the wall. Both now report 0.490 m.
- In still water, resuming from quarter speed took an eight-sphere body
  from +0.302 m/s to rest instead of −0.541 m/s. Native wind and water
  tests cover a fourfold increase in step duration. Godot supplies the
  duration automatically; [native callers](behavior-differences.md#opt-in-impacts-and-water)
  with variable ticks must supply it before submitting fluid jobs.
- Freeing a static support now drains contacts once for the whole body.
  [Mesh teardown](../test_project/tests/trimesh_transform_test.gd) wakes
  the unsupported sleeper and preserves the backface setting on reattachment.

Local Godot 4.8 Release on Intel macOS, timing only `PhysicsServer3D.free_rid`
of a static body with one touching dynamic sphere per sphere fixture:

| Fixtures / contacts | Before | After |
| ---: | ---: | ---: |
| 512 | 897–984 µs | 205–243 µs |
| 1,024 | 3,213–3,899 µs | 431–534 µs |
| 2,048 | 14,864–16,371 µs | 801–902 µs |
| 4,096 | 74,057–82,311 µs | 1,598–1,747 µs |

Ranges span two launch medians per build (five samples after warm-up,
alternating touching and empty supports, new/old/old/new launch order).
With 2,048 fixtures and no contacts the ranges overlapped (613–677 vs
545–679 µs). This isolated the teardown change before the fluid update;
it does not measure whole frames or Web performance.

The native Release suite and validation-enabled Debug shape, world and
recording suites passed, as did 806 CCD controls, the focused Godot 4.8
headless tests and the combined physics smoke on Intel macOS. Local
AddressSanitizer coverage of the adapter and Box3D passed 5/5 checks
(backend activation, mesh ownership, impact/buoyancy, area and body
lifecycles).

[Hosted headless tests](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121221651/attempts/1)
passed 71/71 plus 806 CCD controls on Linux (Godot 4.3 and 4.8),
Windows (4.8) and Linux UBSan (4.8). GitHub could not assign macOS
arm64 runners. The [universal build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121221651/job/154555023252)
and [arm64 ASan](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121221651/job/154555022595)
were queued for one retry at handoff and remain unqualified here.

[Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121221637)
passed Chromium. The [Release package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121221637/artifacts/17146703326)
matched its checksum and all five listed files matched the manifest.

[Static Debug and Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121222219)
passed **33/33** checks each in Chromium 159.0.8154.6 and Firefox 159.0,
including the incoming point in `impact_fluid`. Both Release workloads
returned to 7 nodes, 4 resources and 1,339 objects after each of six
cycles. Software rendering and stable object counts do not establish
device performance or total memory use.

The [static bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50121222219/artifacts/17148426467)
used the [engine cache](static-embedding.md) with fresh adapter builds
and host links. All six files matched the build manifest. Both exported
Wasm files matched their templates and differed from the previous build;
the exported smoke script matched this revision. Inner ZIP SHA-256:
`700c22d3c9ef4269e981d0e66c5fa7fb9bec2836d0dd8422877bb581810e1b46`.

## Dormant collisions and callback delivery

[Adapter 1fa7d8c](https://github.com/waskosky/godot-box3d-embedded/commit/1fa7d8c6edf923310086b9288f48adbe2a2d618d)
pins [Box3D 38f0165](https://github.com/waskosky/box3d/commit/38f0165e9f9486cbfea49f77212908f474b63b9d)
on `integration/next`. Native and static consumers need a matching rebuild.

- A sleeping crate cleared a 0.20 m overlap within 60 ticks when a wall
  was enabled, added, moved, resized, offset locally or admitted by a filter.
  A nearby wall and an unrelated filter edit left it asleep. Native coverage
  includes two sleeping bodies and a pre-existing non-touching pair.
- [Active spaces](../test_project/tests/body_callback_membership_test.gd)
  now collect callback membership together. A four-world probe counted one
  integration per body after cycling a space or transferring a body in a callback:
  `[1,1,1,1]`, previously `[2,1,1,0]` or `[2,1,1,1]`.
  [Freeing the dispatching space](../test_project/tests/body_callback_space_teardown_test.gd)
  stops further calls and waits for the current call to return.
- [Area notifications](../test_project/tests/area_detection_contract_test.gd)
  delivered one enter and one exit despite an observer mask or visitor layer
  changing between step and flush and being restored before the next step.
- Toggling hit events for a body now walks its contacts once to invalidate
  cached manifolds. With 2,048 static sphere fixtures and 2,048 contacts, it cost
  30–34 µs instead of 31 ms. At 1,024 of each it cost 14–15 µs instead of
  5.0–5.6 ms. These are local Intel macOS native Release medians of nine
  enable/disable pairs divided by two, alternating builds, not per-frame or
  browser speedups. Two existing recycled contacts both produced a hit on
  the next solve after enabling reporting.

Local checks passed: native Release suite, validated Debug shape and world
suites, 806 CCD controls, focused headless tests and the combined physics
smoke on Intel macOS (Godot 4.8).
The local AddressSanitizer build of Box3D and the adapter passed 6/6
focused checks including backend activation, callback membership, teardown,
userdata and area lifetimes. [Hosted headless tests](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114609965)
passed 71/71 on Linux (4.3 and 4.8), Windows (4.8) and Linux UBSan.
GitHub reported no arm64 runner capacity for either macOS job on the
first attempt. The [universal build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114609965/job/154531342405)
and [arm64 ASan](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114609965/job/154531341517)
were queued for one retry at handoff; the Intel checks do not qualify them.

[Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114609884)
passed Chromium. The [Release package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114609884/artifacts/17144678281)
and its five listed files matched their checksums.

[Static Debug and Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114627598)
passed **33/33** checks each in Chromium 159.0.8154.6 and Firefox 159.0,
including `transform_wake`, `callback_sleep` and `area_detection`. Both Release
workloads returned to 7 nodes, 4 resources and 1,339 objects after each of
six cycles. These are software-rendered runs and object counts, not hardware
performance, total memory or device qualification.

The [static bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50114627598/artifacts/17145058616)
used an [incremental engine build](static-embedding.md) with fresh adapter
archives and host links. All six files matched the build manifest. Both
exported Wasm files matched their templates and differed from the previous
build. Inner ZIP SHA-256:
`0bbe3a859bcc91a27d50e62e04b32dba8d3e0e19ff1045212cad2528c2f3baf0`.

## Idle impact listeners

Native Box3D `67b1841` skips incoming velocity snapshots when all touching
pairs have hit events turned off. Workers combine flags for both fresh and
recycled contacts during the existing collision pass. If linking a contact
wakes a sleeping group, its other contacts can enter the solver after that
pass. The solver keeps the previous behavior on those steps. A single
subscribed pair still captures both bodies' velocities.

With 4,096 awake spheres, one touching an unsubscribed floor and a different
one listening, peak native step scratch fell from 118,784 bytes on `5e41c4d`
to 24,608 bytes. The same fixture with no listeners used 24,608 bytes on
both builds. With the floor listening both used 118,784 bytes. These Linux
x86-64 Release measurements cover temporary stack space. Step times varied
too much to establish a speedup. In a dense control with 4,095 floor contacts
and the floor listening, Callgrind counted 0.03% more instructions per step.

The native `TestIdleHitListener` checks scratch usage and both incoming
velocities on a recycled contact. A local comparison at one and four workers
and SIMD widths four and eight matched all 5,652 hits and 31,096 body states.
The Linux Godot 4.8 focused tests, 811 CCD controls and combined native smoke
passed. Static Web hosts still require a fresh link and browser qualification.

## Spawn synchronization, impact anchors and compound drag

[Adapter b39dba2](https://github.com/waskosky/godot-box3d-embedded/commit/b39dba2637d6682ba1ce61086ac4717315ea66f3)
pins [Box3D 9f3c1f7](https://github.com/waskosky/box3d/commit/9f3c1f777cc1cc94f293e2d9aa159d102490b6b3).
Rebuild native consumers of `b3ContactHitEvent` and relink static hosts.
Godot's hit dictionary and buoyancy call signatures are unchanged.

- First body sync now follows an actual step. A startup pose assigned after
  attachment stayed at Z=24 instead of resetting to zero. Freeing a space
  before transfer also discards unread hits, even on matching step numbers.
- In a glancing sphere/wall impact at 60 Hz (8 m/s normal, 20 m/s tangential),
  [point velocities](../test_project/tests/impact_buoyancy_test.gd) now agree
  with the solver's 8 m/s at spins of 0, ±20 and 50 rad/s. Previously the
  projection ranged from 4.67 to 16.33 m/s.
- In still fluid (density 1000, linear drag 2, gravity off), eight submerged
  radius-0.5 spheres on a 50 kg body slowed from 1 m/s to rest rather than
  reversing and reaching 10.32 m/s after four ticks. Native checks cover
  moving fluid, spin, lift and a dry sleeping body.
- With 4,096 awake separated spheres and one hit listener, peak native solver
  scratch fell from 114,976 to 24,608 bytes, matching no listeners. This
  skips snapshots when there are no solver contacts; contacts plus a listener
  still require both sides' velocities. Not total memory or a timing claim.

The native suite, all 806 CCD controls and the combined smoke passed locally
on Intel macOS (Godot 4.8 Release). [Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50100968291)
passed Chromium; the [package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50100968291/artifacts/17140130040)
and its five listed files matched their checksums.
[Hosted headless tests](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50100968363)
passed 71/71 on Linux (4.3 and 4.8), Windows (4.8), Linux UBSan and
macOS arm64 ASan. Neither attempt at the universal macOS build acquired
an arm64 runner, so that build remains unqualified and the overall
workflow did not pass.

[Static Debug and Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50100967470)
each passed **33/33** checks, including the spinning hit and compound drag
in `impact_fluid`, in Chromium 159.0.8154.6 and Firefox 159.0. Both Release
workloads returned to 7 nodes, 4 resources and 1,339 objects after each of
six cycles. Both used software rendering; these are not device benchmarks.
All six [bundle members](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50100967470/artifacts/17142191743)
and both exported Wasm hashes matched the build and export receipts.
Inner bundle SHA-256: `a18ae44353cca9781118dfcd559e03c48eeac945283f35fb6fcf3c400e345fdd`.

## Incoming impact motion and buoyancy

[Adapter ba8d9e8](https://github.com/waskosky/godot-box3d-embedded/commit/ba8d9e83966a3c57b1d60bb38a492ddf22b588fa)
pins [Box3D 5c8a505](https://github.com/waskosky/box3d/commit/5c8a50550c3313c37ea461e534ac10b5f5fe1d47)
on `integration/next`. It includes [incoming hit velocities](https://github.com/erincatto/box3d/pull/264)
and [buoyancy](https://github.com/erincatto/box3d/pull/262) through native
upstream `804557e`. The [Godot regression](../test_project/tests/impact_buoyancy_test.gd)
covers opt-in hit snapshots and buoyancy under local gravity. See the
[usage and limits](behavior-differences.md#opt-in-impacts-and-water).

With 4,096 awake, separated spheres, zero contacts and no hit listeners,
the native solver's peak temporary stack fell from 114,976 bytes immediately
after the merge to 24,608 bytes, matching the pre-merge baseline. This is
not total memory or a frame-time comparison. Enabling hits still requires
incoming velocities for potential collision partners.

All 405 native subtests passed. Local Godot 4.8 Release checks on Intel macOS
included the active backend, new regression, CCD controls and combined smoke.
[Hosted headless tests](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50018664677)
passed 71/71 on Linux (4.3 and 4.8), Windows (4.8) and Linux UBSan. The
workflow is red: neither the macOS build nor AddressSanitizer obtained a
runner on either attempt. Neither is qualified.

[Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50018664772)
passed Chromium. The [package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50018664772/artifacts/17098248267)
and all five listed files matched their checksums.
[Static Debug and Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50018665056)
each passed **33/33** checks, including `impact_fluid`, in Chromium
159.0.8154.6 and Firefox 159.0. Both Release workloads completed six
cycles with 7 nodes, 4 resources and 1,339 objects after each cleanup.
All six [bundle members](https://github.com/waskosky/godot-box3d-embedded/actions/runs/50018665056/artifacts/17102186095)
and both exported Wasm files matched the build and export receipts.
Inner bundle SHA-256: `c1a273d98a505e269f10a70fd585f6e51a855e863e67ca736b988bdfacaac125`.
Both browsers used software rendering; this does not establish device budgets.

## Collision exceptions and independent sleep

[Adapter 27507f9](https://github.com/waskosky/godot-box3d-embedded/commit/27507f9a5879eeea959ddc26349c026265ac2944)
pins [Box3D 15c3ec5](https://github.com/waskosky/box3d/commit/15c3ec560921f5f5254b76e4fb46f04909237123)
on `integration/next`. Explicit exceptions filter collisions without joining
sleep islands. In the [regression](../test_project/tests/collision_exception_test.gd),
changing a pin joint’s collision setting wakes both bodies; repeating the
same value does not. Native tests (396 subtests), focused headless checks,
CCD controls and the combined smoke scene passed locally.

Compared with [a987a7e](https://github.com/waskosky/godot-box3d-embedded/commit/a987a7eb70cac4d13a5f4bd369f2bb643e328e30),
512 separated gravity-free boxes each ignoring one moving owner went from
**513 active bodies to just the owner**. Median whole-tick time fell from
**575–623 µs to 20–22 µs** (no exceptions: 21–31 µs). Godot 4.8 stable,
Intel macOS Release, headless, one requested worker, 60 fixed ticks/s.
Two launches per version in reversed order, two samples per launch, 90
settling ticks then 48 timed ticks per sample. Four requested workers also
left just the owner awake. This measures avoided work, not active solver
speed or Web frame rate.

[Hosted headless tests](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936877)
passed 70/70 on Linux (Godot 4.3 and 4.8), Windows (4.8) and Linux UBSan.
The workflow is red: no macOS runner accepted either the universal build
([first attempt](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936877/job/154038670631),
[retry](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936877/job/154045389473))
or AddressSanitizer ([first attempt](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936877/job/154038670685),
[retry](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936877/job/154045388807)).
Both remain unverified.

The [ordinary Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936878)
passed Chromium with Box3D active. The [package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973936878/artifacts/17080037781)
and all five files listed in its build receipt matched their SHA-256 checksums.

The [fresh static hosts](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973938840)
passed **32/32** checks in both Debug and Release in Chromium 159.0.8154.6
and Firefox 159.0, including the new sleep and joint assertions.
Both Release workloads completed six cycles with 7 nodes, 4 resources and
1,339 objects after each cleanup. The [bundle, receipt and browser reports](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49973938840/artifacts/17081911429)
match the commits above. All six listed members and both exported Wasm files
matched their checksums. Inner bundle SHA-256:
`1c60226a4d5c9bf7b9a8b52135043ffc3b779560a85317b1b8334404afe0f541`.
Software rendering does not establish device timing or memory budgets.

### Motion query cost with collision exceptions

The December 8 [joint correction](#joint-exclusions-and-live-filter-edits)
made each motion query visit every joint attached to the mover. The query
also built a fresh RID set for itself and all its explicit exceptions.
Even a clear path paid this cost.

Motion now skips the mover by identity and checks both bodies' exception
maps for nearby candidates. For ordinary joints, the query can inspect
candidate links up to the mover's link count in total. If more work is
needed, it indexes live collision-disabled partners from the mover once.
Recovery, sweeps and separation rays share that index until the call
returns. [Motion tests](../test_project/tests/body_motion_exclusions_test.gd)
cover a compound target, an unrelated later hit, per-call exclusions and
joint changes between calls.

A local Linux x86-64 Release comparison against `bc9180f` used Godot 4.8
stable, one physics worker and four launches per build in balanced order.
The median time for a clear 10 cm capsule move with 16 explicit exceptions
fell from 3.62 to 1.86 µs per query. With 512 exceptions it fell from
75.47 to 1.80 µs. A sweep through all 512 excluded boxes to a wall fell
from 736 to 649 µs. These stress cases measure individual headless queries.
Matching Web and device qualification remains open.

### Temporary points in body motion queries

Recovery and sweeps build point clouds in different coordinate frames.
Each native query finishes reading the points before the next attachment
is processed. A single `body_test_motion` call now reuses that storage
across attachments and recovery attempts. Every build resets the point
count and radius, then transforms the current shape. The buffer grows as
needed and is released when the call returns. The [mixed compound test](../test_project/tests/multi_shape_index_test.gd)
alternates cylinders, a sphere and a box for both sweeps and recovery.

In a local Godot 4.8 Linux x86-64 comparison with `18b193d`, a clear sweep
of 64 capsules went from 128 point buffer allocations to one. A single
moving capsule went from two to one. The 24 direct query controls kept
the same allocation counts and requested bytes. These counts cover the
adapter's vector allocations. Web and device measurements remain open.

## Sleep requests and zero loads

### Batch order

The adapter now pins native Box3D `d7f9112`. The 16 December correction
preserved the motion of connected neighbors when a single body requested
sleep. Its one-way search could repeatedly traverse bodies that had already
requested sleep, especially in reverse order.

The native search now checks the last blocking slot against current island
membership and motion, then looks in both directions when needed. Only the
search order changes. A wake, a split or a moving support can still prevent
sleep. The final request still verifies every other body before sleeping the
group. Automatic sleep and ordinary simulation steps use the existing paths.

For a Linux x86-64 chain of 4,096 dynamic bodies joined in creation order,
the first 4,095 reverse-order requests checked 8,386,560 peers on `b94e501`
and 4,095 on `d7f9112`. In forward order both checked 4,095. The last
request checked another 4,095 in each case. These are native peer checks
in an explicit batch. Whole-frame and Web performance require separate
measurements. The native `BatchSleepRequests` regression covers odd and
even groups, cancellation, repeated requests and a joint split.

### December 16 behavior and measurements

[Adapter 09576cc](https://github.com/waskosky/godot-box3d-embedded/commit/09576ccb162a26ba604cde0248b47ba9d344771e)
pins [Box3D c0cce43](https://github.com/waskosky/box3d/commit/c0cce43b7d3ca07f8c4cc82ff57091a160f7e22f)
on `integration/next`. See [gameplay changes](behavior-differences.md#after-preview-9-integrationnext)
and the [sleep and load regression](../test_project/tests/constant_load_wake_test.gd).

On Godot 4.8 stable, Intel macOS Release at 60 fixed ticks/s, requesting sleep
for the lower of two touching, falling boxes used to freeze both. The upper box
now falls 5.57 m in the next 60 ticks. In a separate pin-joint case a 3 m/s
kinematic driver advances 1.50 m over the next 30 ticks instead of stopping.
Both results matched with one and four requested workers. The native suite,
focused headless checks, CCD controls and combined smoke scene passed locally.

Against [e2f864b](https://github.com/waskosky/godot-box3d-embedded/commit/e2f864b99f2df21b712f978794ca6f75d5bc9a58),
one zero central impulse or force per sleeping body left **0 of 1,024 active**
rather than all 1,024. Median whole-tick times across two reversed-order runs:

| One command per body | Before | After |
| --- | ---: | ---: |
| No command | 15–22 µs | 15–22 µs |
| Zero central impulse | 1,658–1,969 µs | 15–21 µs |
| Zero central force | 1,598–1,955 µs | 15–27 µs |

Shared i7-6820HQ, one requested worker, separate gravity-free boxes, 64 ticks
to settle, then 20 timed headless ticks after each batch, excluding the command
loop. This measures avoided wake-ups, not faster active simulation or Web FPS.

[Hosted tests](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947273973) passed
70/70 on Linux and Windows (4.8), minimum-version Linux (4.3), Linux UBSan
and macOS ASan. The overall run is red because the separate universal
macOS job received no runner on its [first attempt](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947273973/job/153950016029)
or [retry](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947273973/job/153962391329).
That package remains unverified.

The [ordinary Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947273971)
passed Chromium with Box3D active. The [package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947273971/artifacts/17068246286)
and its five listed files matched their SHA-256 checksums.

The [fresh static build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947276495)
passed **32/32** checks in both Debug and Release in Chromium 159.0.8154.6
and Firefox 159.0, including the pin, sleep and stationary support cases.
Both Release workloads completed six cycles with 7 nodes, 4 resources and
1,339 objects after every cleanup. The [archive, receipt and browser reports](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49947276495/artifacts/17070718431)
match the source and native pin above. Verified all six members and both exported
Wasm hashes; inner bundle SHA-256:
`153a899f644743a7ab9a67b88e30b918421b7c0852956aae5a3c9e52c8ea2b13`.
Software rendering does not establish device timing or memory budgets.

## Behavioral coverage

The native suite exercises actual Godot bodies and queries, including:

- Geometric recovery for sphere/capsule/box/cylinder/convex shapes against
  primitives, slopes, trimeshes, heightmap resources and world boundaries.
- Centered heightmap bounds, non-flat heights/cell diagonals, body/attachment
  rotations, rigid support and NaN holes. The [heightmap adapter](heightmap-geometry.md)
  uses a static mesh fallback, not Box3D's compressed native heightfield path.
- Compound shape indices/transforms, disabled slots, competing floor/wall
  normals, collision priority and per-call body/object exclusions.
- Read-only motion queries, margin shells, separation-ray recovery/casting,
  grounded terrain traversal and rigid loads on idle/moving characters.
- Swept cylinder/box contacts against large boxes and world boundaries, including
  translated starts, slopes, walls, ceilings and clear or separating motion.
- Animated kinematic platform carry, clean stops and small linear/angular
  targets; motion collisions report the platform's velocity.
- Direct-query penetration pairs, mesh/heightmap targets, margins, rest normals
  and rotating contact velocity; unobstructed shape casts and initial-overlap
  exclusion without hiding later obstacles; ray inside/backface flags and input
  face indices.
- Viewport body/area picking, runtime toggles and an unpickable foreground
  object, without filtering ordinary scripted rays.
- Floor-angle classification, descending steps, rough rotated heightmaps,
  hole-boundary falls and moving/rotating platform jump detachment.
- CCD against a thin wall, rotated off-center impulse/inertia, sleep/wake,
  sustained finite states and repeated body creation/removal.
- Sleeping rigid bodies wake after a position or rotation change; rewriting
  the current physics pose leaves them asleep.
- Separate coplanar terrain tiles in both directions on floors, walls and
  ceilings, with continuous-mesh controls and bounded support height.
- Live material friction/restitution edits and rough/absorbent mixing; staged
  hinge/slider setup, motor reversal, live limit changes, sleeping-body wake-up,
  connected-node teardown and setters after native joint destruction.
- Quantitative hinge motor impulse budgets across 30/60/120 Hz, time-scale
  changes, rotated axes, live edits and equal/opposite dynamic endpoint response.
- World-anchored pin/hinge/slider constraints in either NodePath slot, non-origin
  rotated frames, asymmetric hinge limits, live edits and the world-hinge motor
  budget. Deferred RID creation, cross-space endpoints, space destruction,
  reattachment and deletion/rebinding exercise the same endpoint lifecycle.
- Callback userdata cleanup that moves a body to an inactive space before state
  sync; the old space must not dispatch it after cleanup.
- Partial/full custom inertia and shifted centers of mass, including rotated
  compounds, live mass/shape edits, reset and full angular-lock transitions.
- Direct-state world inertia and principal reconstruction, relative center
  offsets, small/repeated moments and effective mass across body modes.

Run the complete native suite with a matching Godot executable:

```sh
GODOT_BIN=/path/to/godot JOBS=4 scripts/run_headless_tests.sh
```

During iteration, select test basenames to run only the affected regressions
and the mandatory backend activation gate:

```sh
GODOT_BIN=/path/to/godot JOBS=4 scripts/run_headless_tests.sh \
  body_space_state_test.gd constant_load_wake_test.gd
```

The extension is still rebuilt incrementally. Focused runs omit the separate
native CCD controls unless `--ccd` is supplied; no arguments retain the complete
suite and CCD controls. Unknown names fail before building. Qualify one settled
candidate with the full suite and matching Web checks, rather than repeating
the entire matrix after every edit.

The [callback lifecycle record](callback-lifecycle.md) explains that correction
and links matching native, ordinary Web and static worker-main development builds.

The [Web smoke scene](../WEB_QUICKSTART.md#verify-the-included-smoke-project)
checks live character slopes/terrain, large-surface motion, loads and platform movement as well as
rigid settling, areas, hinges and separation rays. The advancing smoke also
checks live material edits and hinge/slider limits within its existing movement
window. Run the same release export
in Chromium, Firefox and WebKit. Its small character-query timing is diagnostic:
it is not a device-performance or memory-growth qualification.

The opt-in [desktop Web workload](web-stress.md) adds repeated terrain/body
construction, sustained movement and cleanup measurements to that same export.
The [native terrain diagnostic](heightmap-geometry.md#bounded-construction-diagnostic)
isolates construction and shared-resource update costs without imposing a
machine-specific timing assertion on normal tests.

Use `test_project/benchmarks/scaling_probe.gd` as an opt-in diagnostic of live
fixture/query differences. Unsupported scaling is warned about, not normalized
or implicitly declared supported. The [behavior notes](behavior-differences.md)
also explain finite world boundaries and material migration.

## Triangle mesh construction and shared input arrays

The November terrain correction shares exact vertices for edge detection
and preserves input face numbers after Box3D reorders triangles. The adapter
now stores those temporary lookups in contiguous sets. It releases the
vertex set before the native build and builds the face lookup only for a
successful mesh. Duplicate triangles still report the first matching input,
including after live edits and on transformed copies. The [ray test](../test_project/tests/ray_query_options_test.gd)
covers both directions and discarded degenerate faces.

Reading packed arrays through mutable indexing also forced a private copy
during bounds calculation. Meshes and convex hulls now read the shared
buffer through its const view. The [lifecycle test](../test_project/tests/shape_lifecycle_test.gd)
checks that writes to either input or readback leave the submitted shape
unchanged. In a separate Godot 4.8 allocation check, four meshes submitted
from the same 24,576-vector array retained 1,310,848 bytes above baseline
before the change and 131,072 bytes after it. The native mesh allocations
are outside this Godot counter.

For an 8,192-triangle grid on Linux x86-64, median collision resource and
node construction took 12.89 ms on `9fc2dc6` and 7.00 ms on `f9c03a5`.
The seven builds per launch used precomputed faces, with six launches per
version, Godot 4.8 headless Release extension and one physics worker.
A separate 131,072-triangle stress case peaked at 176.0 and 156.5 MiB
process RSS respectively, with warm baselines near 121 MiB. These figures
measure construction on a shared host. They do not establish a speedup
for single triangles, steady simulation, Web or mobile workloads.

### Native mesh construction memory

Box3D `2d413a1` releases the tree builder's temporary geometry before
computing edge adjacency. It also releases temporary vertex ring data
before growing the final mesh. The builder already puts triangles and
materials in depth-first order. It now checks that order and the stack
limit in place. The native `MeshTraversalOrder` test covers both tree
builders, a dropped triangle, material mapping and ordered volume queries.

For a rolling 65 × 65 grid with edge identification, peak live bytes
requested from the Box3D allocator during one build fell from 2,613,616
to 1,359,052. The finished mesh still occupied 390,608 bytes. The same
Godot 4.8 Linux x86-64 test on a 17 × 17 grid went from 170,488 to
85,612 bytes. All 207 native comparison meshes matched byte for byte.
These counts exclude caller storage, allocator overhead and other live
meshes. Process and browser peaks remain unmeasured for this change.

In four native Release launches per version, rolling 65 × 65 build
times varied from 3.21–3.82 ms before to 3.43–4.75 ms after. Median
thread CPU time rose 19% for this case and fell 12% at 129 × 129.
The timing ranges overlap. Treat this as a peak memory improvement
with uncertain construction time on the shared host.

## Capsule contact queries on terrain

Box3D `5e41c4d` exposes the distance from the capsule segment to the
triangle alongside the existing manifold. The adapter can rule out a second
distance calculation when the gap after subtracting the capsule radius is
strictly larger than the requested margin. Direct queries retain their
contact tolerance. The original margin check still handles close edges,
wide margins and cases where the one-sided test skipped the distance
calculation. The solver uses the same manifold and simplex cache.

The [direct query test](../test_project/tests/direct_query_geometry_test.gd)
checks both sides of the margin, including a gap just inside the tolerance.
The [recovery test](../test_project/tests/character_recovery_geometry_test.gd)
covers a margin larger than the native speculative range on meshes and
heightmaps. Across 48 local capsule fixtures the same 17,060 triangle
visits required 15,575 additional distance checks before and 542 after.
Both builds accepted 1,485 manifolds and returned matching movement and
contact data. Counts include both boolean and detailed queries.

A shared Linux x86-64 host ran Godot 4.8 stable headless with one physics
worker, four Release launches per build in balanced order. Compared with
`c34b0b4`, a 0.35 m radius capsule walking along a V-shaped mesh with
25 cm spacing went from 76.0 to 63.4 µs per tick in median elapsed time.
On flat terrain the walking medians were 20.4 and 20.5 µs, with overlapping
ranges. These are movement calls on synthetic surfaces. Matching Web and
device validation remains open.

## Godot 4.8 and terrain queries

See [matching builds and browser results](web-preview.md#godot-48-and-terrain-queries).
Both native API lines distinguish a rejected triangle from a positive,
unclipped ray fraction. Front hits at the exact limit count without replacing
a previous tie. A heightfield grid walk computes the clipped endpoint from
the original sweep to avoid rounding it outside the final cell. Mesh and
heightfield probes hit at 0.5 and 1, missed just short and from behind, and
returned 1.5 (not 1) when the native limit was 2. Godot's [layered ray
test](../test_project/tests/ray_query_options_test.gd) checks input face order.

Convex, mesh and heightmap attachments reuse untransformed geometry only at
exact identity. At x = 480, local Z turns of ±0.000008 radians now shift the
surface by ±0.00384 instead of zero, matching the body transform. The
[small-turn check](../test_project/tests/trimesh_transform_test.gd) uses
a shorter lever arm.

Local integration A/B on shared Intel macOS, official Godot 4.8 Release,
headless fixed 60 Hz, one requested worker. Ranges are the two orderings of
each workload, not confidence intervals or browser results. Times in µs.

| Workload | Before (`e6df06a`) | After |
| --- | ---: | ---: |
| Spare slot move, 4,095 reporting riders | 93–113 | 97–99 |
| Same, 4,094 reporting riders | 1,966–2,305 | 91–97 |
| Same, 2,048 reporting riders | 767–845 | 91–96 |
| Same, 64 reporting riders | 80–89 | 90–93 |
| Same, only a distant reporter | 58–66 | 58–61 |
| Disable/enable, all riders reporting | 1,081–1,313 | 55–56 |
| Append/remove last, all reporting | 2,098–2,630 | 55 |
| Resize single-use shape, all reporting | 2,090–2,500 | 93–95 |
| Wide terrain, one pair | 3,610–3,641 | 2.67–3.00 |
| Wide terrain, up to 32 pairs | 3,637–3,659 | 7.67–14.33 |
| Wide terrain, deepest rest | 3,662–3,700 | 3,739–4,678 |

The [static edits](surface-and-contact-runtime.md) at `8ef3590` used
4,096 sleeping boxes plus one distant reporter. We checked sleep and report
counts and measured whole ticks (100 samples for movement; 50 two-tick
averages for alternating edits). Partial reporting no longer forces a full
refresh at the previous one-reporter boundary. Sparse cases did not all
improve; the 64-rider case cost a few more microseconds.

Terrain timings used `d077d3e`, before the unrelated sparse reporting tweak.
A 63.8 × 1 × 63.8 box overlapped a 65 × 65 flat Godot heightmap (8,192
triangles) by 0.1. Medians of nine batches, per query. The terrain callback
stops after the first manifold that satisfies the remaining pair limit.
The [prefix regression](../test_project/tests/direct_query_geometry_test.gd)
checks order. A narrow 0.8-wide box went from 5.48 to 2.38–2.90 µs for
one pair. Deepest rest and recovery remain exhaustive; no speedup is claimed
for these, simulation steps in general, or standalone native heightfield
enumeration. Godot heightmaps here are mesh-backed.

Both builds passed a Godot 4.8 hit → masked miss → hit probe reusing each
of the six [direct query result types](behavior-differences.md#reusing-results-in-godot-48).
On the same integration terrain, checking for an endpoint hit with
`intersect_ray_into` took 0.88–1.00 µs versus 2.91–3.29 µs with a new
dictionary. A single wide-box pair with `collide_shape_into` took
1.73–1.74 µs versus 2.33–2.37 µs with the array API. These are GDScript
call costs checking success, nine alternating batches of 2,000 calls after
warmup. They do not measure the solver. Godot 4.8 adds angular target
rotation to Generic6DOF joints; [that joint](index.md) remains unsupported
by this backend.

## Capsule rays, small turns and compound supports

[Matching builds and native pins](web-preview.md#capsule-rays-small-turns-and-compound-supports).
Both native API lines now intersect a ray with the capsule's transverse circle
instead of subtracting nearly equal values to estimate the angle between the
two axes. A ray from (0.5009765625, 2, 0) to (0.4990234375, −2, 0) crosses a
centered Y capsule (radius 0.5, height 2) at (0.5, 0, 0). It used to miss
and pick the floor behind it. The [native cases](https://github.com/waskosky/box3d/blob/add9db3903dbbcc520ac2a558a0254bcd83811f3/test/test_shape.c)
cover endpoint order and clipping; the [Godot test](../test_project/tests/ray_query_options_test.gd)
checks position and normal. The combined Web scene casts upward past the
capsule toward a box and requires the nearer shape.

In a local integration sweep, 13 transverse offsets (0.0002 to 1) at
each ray length (4, 20 and 200) gave 39/39 side hits, up from 30/39.
The largest absolute axial error among returned hits fell from 0.46938
to 0.00509 units. The remaining worst case was the 200-unit ray with
the smallest offset; this is still a single-precision calculation.

The [support regression](../test_project/tests/contact_report_cache_test.gd)
distinguishes repeated direct poses from real small turns. In the local replay,
a rider 40 units from the pivot of a 100-unit support followed a 0.00192 radian
tilt in 240 increments. Its previous gap of about 0.077 fell below 0.001 on
both static and direct kinematic supports, with contact reporting on or off.
The same bound held for 120 increments and a single write.

The [attachment test](../test_project/tests/shape_lifecycle_test.gd) checks
that a spin preserving the geometry of a sphere or capsule retains the authored
basis for later replacement. In a separate 72-frame spin replay, neither shape
woke or lost a contact. The box control still woke on 70 frames.

Local integration comparison (7f3ff2b → a96b4f8), Intel macOS, Godot 4.7
Release, fixed 60 Hz headless, one requested physics worker. One static
compound supported 4,096 sleeping bodies with four reported points each.
Only a spare shape above the floor was edited once per tick. Median whole-tick
interval in µs, 100 samples per case in each of two opposite orders:

| Edit | Before | After |
| --- | ---: | ---: |
| Unchanged transform | 19–20 | 19–20 |
| Spin sphere | 2,403–2,438 | 20 |
| Twist capsule about its axis | 2,384–2,425 | 20 |
| Translate spare box | 2,428–2,437 | 116 |

All riders retained their sleep and contact counts at window boundaries.
With reports disabled, the box edit took 71–73 µs before and 75 µs after.
The native shape query still walks the contact list; the saving comes from
avoiding unrelated report copies and refreshes. These are shared-host
measurements of this workload, not a solver or Web speedup estimate.

## Rearming triggers and refreshing sleeping contacts

[Matching builds](web-preview.md#rearming-triggers-and-refreshing-sleeping-contacts).
The [trigger regression](../test_project/tests/area_detection_contract_test.gd)
switches monitoring off and on in one tick with a body or area visitor.
Previously a temporarily cleared mask could hide a retained overlap until
the visitor left and came back. A visitor moved outside could instead cause
an enter and exit together. Initial reports now use the pairs present after
the next sensor step. Established subscriptions retain their regular events.

The [contact regression](../test_project/tests/contact_report_cache_test.gd)
checks both reporting endpoints on a mode change and the surviving endpoint
after deletion. Detach, transfer and removal now use the old neighbor list
instead of invalidating every sleeper. Dense lists keep the full fallback.

Integration 878f52c → 021c21a, same native pin. Local Godot 4.7 Release on
shared Intel macOS, fixed 60 Hz headless, one requested worker. One support
with one rider changed per tick. On another floor, 4,096 boxes slept with
four reported contacts each. Median whole-tick times in µs, two runs with
reversed case order, 100 samples per case:

| Operation | Before | After |
| --- | ---: | ---: |
| Idle | 17–18 | 27 |
| Detach and reattach an empty support | 30–32 | 43–49 |
| Toggle occupied support between static and kinematic | 2,189–2,315 | 58–59 |
| Detach and reattach occupied support | 2,299–2,348 | 60–64 |
| Free and replace occupied support | 2,138–2,302 | 71 |
| Same replacement, unrelated reports off | 45–48 | 75–76 |

The [field regression](../test_project/tests/area_environment_cache_test.gd)
checks the latest point position, center and strength on the first wake step.
Only membership or priority changes reorder occupants' fields. Repeated
scalar writes compare at stored precision, and inactive damping values are
saved without refreshing occupants.

In a separate 4,096-sleeper field (80 samples per case), repeating 9.81 via
the server took 516–539 µs inside the setter before and 9 µs after. Moving
a point field cost 2.68–2.88 ms above the stationary median in the same run
before, 0.28–0.30 ms above it after. The stationary control itself went from
3.10–3.37 ms to 6.06–6.22 ms on the busier host. These observations isolate
avoidable work; they do not establish a whole-frame field speedup. Active
sensors still run native overlap queries. These are not browser timings.

## Sleeping supports and repeated commands

[Matching builds](web-preview.md#sleeping-supports-and-repeated-commands).
The [platform regression](../test_project/tests/kinematic_platform_test.gd)
checks a completed 45° target and a new 0.000002 radian turn. Only a repeat
of the completed command can ignore residual integration error. Direct poses
also accept the exact basis reconstructed through Box3D's quaternion.
The [contact regression](../test_project/tests/contact_report_cache_test.gd)
checks that ineffective transient loads leave a kinematic support and its
rider asleep. Genuine motion still releases the old rider.

Integration 817d2a7 → d6a96c0, same native pin. Median whole-tick time,
Godot 4.7 Release on shared Intel macOS, headless fixed 60 Hz, one requested
worker. Each range spans two runs with opposite phase orders, 100 samples
per phase. One write per tick to a single support:

| Sleeping boxes | Command | Before | After |
| --- | --- | ---: | ---: |
| 4,096 reporting four contacts each | Repeat 45° kinematic pose | 4.154–4.195 ms | 0.019–0.020 ms |
| Same | Repeat 45° static pose | 4.750–4.926 ms | 0.020 ms |
| 256 with reporting off | Zero central force on kinematic floor | 0.442–0.449 ms | 0.016–0.017 ms |
| Same | Central impulse on kinematic floor | 0.451–0.452 ms | 0.016 ms |

Idle controls on the updated build measured 0.015–0.018 ms. In a separate
check, repeating a turn after settling woke 256 of 256 riders before and
none after. These cases isolate avoidable wake and contact refresh work,
not general solver throughput or Web performance.

## Animated platform targets and stops

[Matching builds](web-preview.md#animated-platform-targets-and-stops) ·
[Regression](../test_project/tests/kinematic_platform_test.gd).
The adapter now accounts for Box3D's normalized quaternion integration over
four substeps. It limits commanded velocities before contacts are solved
and retains only capped destinations. The native solver and pins are unchanged.

On both branches at 60 Hz, a single 12 m / 90° command previously stopped at
6.667 m / 44.856°. With an offset box rotating about a diagonal axis, translation
now finishes on tick two, rotation on tick three and both velocities are zero
on tick four. A 30° turn finishes in one tick. Rays through the requested
point 4.9 m along a 4 cm thick platform now hit with physics sync on or off.
These are endpoint checks, not continuous collision guarantees.

A zero angular-velocity write just after a 10 cm translation previously left
the platform traveling at 6 m/s. After 30 ticks it now rests at 10 cm, not
3 m. The same independent stop handling covers explicit nonzero overrides
and detached pose edits.

For `integration/next` (63fb0ca → af9e26f), one unchanged zero linear-velocity
write per tick on a shared kinematic floor no longer refreshed 4,096 sleeping
boxes' four-point reports. Median whole-tick time fell from 2.58–2.96 ms to
0.018–0.019 ms (idle 0.017–0.018 ms). With 256 boxes the same write fell
from 0.116–0.118 ms to 0.017–0.018 ms. Godot 4.7, shared Intel macOS, Release,
one requested worker, fixed 60 Hz, two opposite-order runs of 100 samples per
phase. Sleep and contact counts were checked. Reporting off stayed near idle.
This is a stress case, not a browser benchmark or a general solver speedup.

## Continuous area overlaps during shape edits

[Matching Web builds and native pins](web-preview.md#continuous-area-overlaps-during-shape-edits).
Resizing a box or moving a local collision shape used to erase the last
overlap before integration and re-add it after the solve. A body could fall
inside an upward field even when every post-step gravity reading was correct.
This also restarted gameplay triggers for both bodies and other areas.

With a rigid box continuously inside an area, 12 alternating 0.1-unit
size or local pose changes to either endpoint gave these results at 60 Hz.
Both branches agreed. The updated values match the unedited Box3D control.

| Check | Before | After |
| --- | ---: | ---: |
| Vertical velocity from rest, gravity +12 | −1.941 | +2.377 |
| Remaining speed from 3, damping 12, no gravity | 2.941 | 0.288 |
| Spurious enters / exits at each signal level | 12 / 12 | 0 / 0 |

Gravity also held with monitoring disabled. The shared-resource regression
checks actual velocity on both owners. A real exit fires once. Mesh-backed
resources retain separate teardown because the native engine borrows data.

Native Release integration `36d8322` → `54591c5`, same engine `0b89558`.
Godot 4.7, shared Intel macOS, headless fixed 60 Hz, one requested worker.
A large damping area (2.5, monitoring off, monitorable on) covered separated
sleeping boxes. A small stationary observer detected it. We alternated
0.125-unit shifts of the whole area or just its collision shape along the
same world path. Each window checked sleep, damping and visibility. Ranges
are whole-tick medians in µs from two launches per build in
before/after/after/before order, reversing case order for the last two.
Each window used 40 warmups and 80 samples.

| Sleepers | Edit | Before | After |
| ---: | --- | ---: | ---: |
| 512 | Move area | 315–416 | 328–334 |
| 512 | Move local shape | 950–1,031 | 335–389 |
| 4,096 | Move area | 3,254–3,862 | 3,751–4,058 |
| 4,096 | Move local shape | 10,791–10,999 | 3,952–3,966 |

The local edit now costs roughly the same as moving the whole area. In
each window the observer's 119 extra exits and re-entries fell to zero.
The area-motion control varied under shared load; there is no demonstrated
speedup for moving the whole area, steady sensors, the solver or browser FPS.

## Sleeping contacts and live fixture edits

The [matching builds](web-preview.md#sleeping-contacts-and-live-fixture-edits)
retain both native pins. A center-of-mass edit used to combine the new
center with old sleeping contact offsets. Moving the lower cube's center
by 0.25 in a two-cube stack separated the reported points by about 0.25
without moving either cube. Waking on a change to the **final** center
reduced that gap to 0.00002 in local tests on both branches. A unit cube
on a 0.4-wide ledge also tipped after a 0.35 shift instead of staying
asleep for all 90 observed ticks, with reports on or off. Restoring a
different automatic center wakes the owner too.

An in-place disabled shape edit preserves ownership and the saved pose
without rebuilding mass or contacts. Removing a slot can still renumber
sleeping contacts. Live changes capture touching reporters before removing
fixtures, once per owner per edit. Movement events cover new contacts.
At that checkpoint paired teardown and mode changes retained a full refresh.
The [later change](#rearming-triggers-and-refreshing-sleeping-contacts) keeps
the fallback for edits with more candidate pairs than reporters.

Native integration `41b4c84` → `a2694e7`, Godot 4.7 Release, shared Intel
macOS, one requested worker, headless fixed 60 Hz. One static support had
a sleeping rider on slot 0. We edited slot 1 away from the rider once per
tick. Another 4,096 boxes slept on a separate floor with four or zero
reported contacts each. Each window checked sleep and contact counts.
Ranges are two whole-tick medians in µs per build: before/after/after/before,
reversing case order for the last two launches, 45 warmups then 100 samples.

| Edit | Reports on, before | On, after | Off, before | Off, after |
| --- | ---: | ---: | ---: | ---: |
| Unchanged transform | 16–19 | 16–19 | 16–20 | 16–19 |
| Move disabled shape | 1,657–1,943 | 16–19 | 18–21 | 16–19 |
| Replace disabled shape | 1,638–2,038 | 17–19 | 18–21 | 16–20 |
| Move enabled shape | 1,679–2,668 | 28–33 | 28–32 | 28–33 |
| Toggle second shape | 1,683–2,147 | 25–30 | 24–29 | 25–30 |

With 512 unrelated reporting sleepers the same disabled move went from
194–195 to 17–18 µs; the live move went from 198 to 23–24 µs. The gain is
in avoiding unrelated report copies, not in active solving. With those
reports disabled the difference was small. These are not browser timings.

## Simultaneous contacts and late terrain hits

The [matching Web builds](web-preview.md#simultaneous-contacts-and-late-terrain-hits)
keep the previous native pins. With multiple results requested, a body
sweep now keeps verified hits within 0.00001 units of travel of the first
margin entry. Each candidate still has to pass the touch check. The exact
winner sets travel. Single-result and boolean queries skip tie collection.

- With one allowed slide, a capsule now stops against both faces of a
  floor/wall corner in either creation order. Before, one velocity
  component survived. The regression also covers both faces in one mesh.
- In a two-shape sweep, a floor 0.05 units later than the wall no longer
  counts as simultaneous when requested travel increases to 64 per axis.

Terrain refinement skips the prefix before the moving bounds reach the
mesh. For long diagonals it also rejects triangles whose bounds miss the
path. Neither test shortens the motion used to verify touch. On each branch,
1,920 direct terrain queries and 1,920 body sweeps matched the previous
integration results, including first normals and points for body hits.
Boolean and detailed hit decisions agreed.

Integration `4327c48` → `41b4c84`, native Release, Godot 4.7, shared Intel
macOS, one requested worker. Ranges are two per-launch medians in µs per
GDScript query (before/after/after/before). A radius-0.25 sphere starts at
(-55.25, 2.25, -55.25) relative to a 129×129 map and hits at about 80% of
travel. Two warmups, 11 samples, case order reversed for the last two
launches. The uneven map stays flat along the diagonal.

| Motion and query | Before (µs) | After (µs) |
| --- | ---: | ---: |
| (72, −2.5, 72), flat, body with result | 1,603–1,778 | 10–16 |
| Equal length along X, flat, body with result | 122–131 | 9–10 |
| (104, −2.5, 104), flat, body with result | 3,260–3,771 | 11–15 |
| Same, uneven, body with result | 1,795–1,927 | 102–112 |
| Same, uneven, direct cast | 1,677–1,717 | 112–121 |
| Same, uneven, boolean body query | 8–9 | 9–14 |

The boolean path was already cheap and showed no gain. Short 0.052-unit
downward body sweeps on a flat 9×9 map remained around 8–9 µs for boxes
and 5 µs for capsules (five timed batches of 2,000 after one warmup batch).
These are specific query costs, not solver, frame or browser speedups.

## Translated casts, bounded terrain sweeps and static support

The [matched Web builds](web-preview.md#translated-casts-bounded-terrain-sweeps-and-static-support)
use the same native pins as the previous terrain batch. These are adapter
changes, not changes to solver slop.

- Parallel hull faces can leave a tiny tangential distance after a cast
  crosses a face. If closing speed vanishes there, the cast now requires a
  nonpositive clipped contact to recover the hit. A 0.6 cube moving into a
  parallel wall from 0.05 away at Y=12 previously missed 22 of 61 sampled
  angles at both 0.052 and 1.0 travel. Both branches now hit at all 61 and
  stay clear at 0.048. The Y=0 control still passes.
- When a world-space position loses precision, only the winning hit's
  unsafe fraction can move forward, and only to a verified contact before
  the endpoint. Across seven offsets up to X=4096, two wall orientations
  and two shapes, all 56 crossings now return both a node collider and rest
  information; the 28 stop-short controls stay clear. This is not a general
  guarantee for arbitrary coordinate magnitudes or grazing contacts.
- Static pose changes wake old touching neighbors, not every body in the
  space. A sleeping crate 24 ticks after a floor teleport fell to Y=-0.282
  instead of hovering at 0.500. Four stale contacts cleared. It also fell
  without reports. Same-pose and unrelated filter edits stayed quiet.

A verified triangle can bound the remaining mesh search. For body motion
the bound is **margin entry**, but candidate refinement still tests the
full motion for actual touch. Detailed results preserve triangle order for
ties; boolean queries can stop at a verified hit. An unconfirmed hint
cannot truncate the search. In 1,920 local cases per branch, direct
fractions, node and rest results matched the previous builds. A companion
1,920-case body probe matched the previous integration build's travel,
normals and points, with no boolean disagreements.

Native Release, integration `8cd1584` → `4327c48`, Godot 4.7 on shared Intel
macOS, one requested worker. Two per-launch medians in µs per GDScript
call (before/after/after/before, reversing the long cases in the last
two launches). The long probe uses a radius-0.25 sphere on a 129×129 map,
moving (104, -26, 104) and hitting after about 4 units of X travel. The
uneven map changes only beyond that first hit. Two warmups and 11 calls
per cell. Short controls use a 0.052 downward move on a flat 9×9 map,
one warmup batch and five timed batches of 2,000 calls.

| Query | Before (µs) | After (µs) |
| --- | ---: | ---: |
| Long, flat, body with result | 2,737–3,121 | 21–22 |
| Long, flat, body boolean | 2,734–2,753 | 5 |
| Long, flat, direct | 4 | 4–5 |
| Long, uneven, direct | 1,622–1,811 | 7–12 |
| Short, box, body with result | 8.10–8.14 | 8.48–8.71 |
| Short, capsule, body with result | 5.24–5.26 | 5.31–5.38 |

The gain is specific to avoiding work after early terrain hits. The short
controls were slightly slower. These are not solver, frame or browser timings.

## Direct terrain casts and rim contacts

The native cast supplies a candidate triangle, not an exact hit. Direct
`cast_motion()` now checks that triangle first with the same distance
refinement as before. If the hit is as early as the shape could reach the
triangle's plane, no triangle entirely behind it can win. In that case the
adapter skips those triangles, or the whole remaining mesh if its bounds
are behind the plane. Other surfaces still compete. A miss at the candidate
edge cannot hide a lower shelf. This applies to meshes and the meshes built
from Godot heightmaps; it does not change the solver or character recovery.

- An initial overlap excludes that fixture from a direct sweep. A later
  triangle of the same mesh no longer hides a different obstacle.
- A clipped face can miss a tilted capsule's cap at a rim. Direct terrain
  contacts can use the closest points on the triangle and capsule axis
  when those points are distinct, accounting for the radius once. The
  existing manifold tolerance also applies at the query margin.
- One-sided casts check the query center at impact. An edge reached from
  behind after passing through a hole is not a front-face hit.

Both previous branches failed the same local cases. In a 1,920-case
comparison per branch (four shapes, four terrains, 120 poses/motions
each), the new builds retained all prior node hits and identified 26 more:
21 initial contacts and five capsule strikes. Of 167 sweeps now reporting
full travel, 166 started overlapped and one reached a rim from behind.
All 1,126 remaining pre-endpoint hits returned both a collider through
`ShapeCast3D` and rest information at the unsafe fraction. This is a
consistency check, not an independent reference for every collision.
See the [matching browser builds](web-preview.md#direct-terrain-casts-and-rim-contacts).

Native integration comparison: `262504c` vs `8cd1584`, same native
`0b89558`, Godot 4.7 Release, headless on shared Intel macOS. Four serial
launches (before/after/after/before, last two in reverse target order).
Each entry spans two per-launch medians, in µs per GDScript call, after
one warm-up batch and five timed batches of 2,000 casts. As in the previous
measurement, the shape starts 1 unit clear and moves down 4 units.

| Direct sweep | Before | After |
| --- | ---: | ---: |
| Box vs box | 1.850–1.872 | 1.861–1.917 |
| Box vs heightmap | 5.745–5.756 | 3.953–4.188 |
| Box, clear | 0.556–0.652 | 0.584–0.680 |
| Capsule vs box | 1.790–1.818 | 1.735–1.765 |
| Capsule vs heightmap | 5.326–5.507 | 3.102–3.356 |
| Capsule, clear | 0.545–0.582 | 0.594–0.622 |

Mean of the two medians fell 29% for the box and 40% for the capsule
against the flat 9×9 heightmap. The hit fractions were unchanged. Clear
casts were slightly slower, by about 0.03–0.05 µs on average. No general
speedup is claimed for misses, other targets or browser frame times.

A second, oblique sweep cycled through 16 starts per shape and 9×9 map
(including the position write). All 64 sampled unsafe fractions matched.
On a planar slope box/capsule timings fell 24%/29%; on uneven terrain,
29%/32%. The [previous accuracy comparison](#shape-casts-sleeping-fixtures-and-contact-edits)
used an older, less accurate cast as its starting point.

## Shape casts, sleeping fixtures and contact edits

- Direct casts now refine the native candidate until the query (including
  its margin) touches. Previously, a box with 1 unit of clearance could
  report 0.995 units of unsafe travel, leaving no collider for `ShapeCast3D`.
  Automatic floor, slope and wall probes went from 12/18 to 18/18 hits on
  both branches. Starting overlaps are still ignored; a clear 0.004 gap
  no longer counts as an overlap.
- Candidate collection also catches late rounded contacts in character
  motion. From a 0.050 gap a capsule or sphere now lands on the first
  0.052 step; a 0.048 step stays clear. Refinement is bounded by the
  requested travel, with no change to solver slop or separation rays.
- A live kinematic shape edit wakes its owner. Enabling or offsetting a
  panel into a sleeping crate by 0.25 displaced it by 0.24989 instead of
  zero in the local probe. Unchanged and disabled edits stayed quiet.
  A new collision exclusion that removes a support pair wakes its endpoints:
  the rider fell with reports on and off instead of hovering.

Mass, material and collider ID edits refresh the affected body and touching
reporters. An unchanged ID does nothing. Conveyors use the same neighbor
walk that wakes passengers. Joint exclusions refresh only registered
endpoints. Dense edits can still fall back to a full pass, as can structural
edits that destroy contact information. See the [matching builds](web-preview.md#shape-casts-sleeping-fixtures-and-contact-edits).

Native integration A/B: `59c2537` to `262504c`, unchanged native `0b89558`,
Godot 4.7 Release on shared Intel macOS, one requested worker, headless
fixed 60 Hz. One distant operation per tick plus an awake pair in contact.
All 4,096 unrelated boxes remained asleep with four or zero contacts each,
checked after every window. Four serial launches (before/after/after/before,
reversed condition order for the last two), 45 warm-up ticks and 100
one-tick samples per window. Ranges of two whole-tick medians in µs:

| Operation | Reports on, before | On, after | Off, before | Off, after |
| --- | ---: | ---: | ---: | ---: |
| Unchanged friction | 29–31 | 29–31 | 29–30 | 29–30 |
| Empty conveyor | 30–32 | 29–31 | 30 | 29–30 |
| Occupied conveyor | 1,878–2,080 | 30–31 | 30–31 | 30–31 |
| Friction, isolated | 1,893–1,980 | 30–31 | 30–32 | 30–31 |
| Friction, with rider | 1,925–1,953 | 32 | 31–32 | 31–32 |
| Unchanged collider ID | 1,868–1,907 | 29–31 | 30–32 | 29–31 |
| Distant exception toggle | 1,929–2,095 | 39 | 37–41 | 37–39 |
| Rider mass | 1,884–1,955 | 33 | 32–33 | 32–33 |

For the six affected operations with reports on, p95 was 1,987–2,456 µs
before and 32–53 µs after. The two controls and reports-off medians stayed
close. This measures removal of unrelated contact reporting work, not
general solver throughput, browser frame times or memory savings.

**Cast cost:** Direct `cast_motion()` now does more work on a hit. In a
separate comparison with the same builds and launch order, a box swept down
4 units across a 1-unit gap returned 0.25000 instead of 0.24875. Against a
box the call took 1.16–1.18 → 1.84–1.99 µs; against a flat 9×9 heightmap,
1.20–1.26 → 5.60–5.66 µs. Capsule casts against that map took 2.30–2.37 →
5.24–5.34 µs. Clear casts across both shapes were 0.45–0.51 → 0.55–0.59 µs.
These are per-call GDScript timings (one warm-up batch, median of five
2,000-call batches per launch), not character movement or frame times.
Terrain refinement examines triangles in the swept bounds; the first
approximate candidate alone does not prove which surface touches first.

## Kinematic motion, boundary normals and local edits

- A direct pose change wakes a sleeping kinematic body and its native island.
  A load now drops when a character walks away, with or without contact reports.
  Moving into a different sleeper also works without a subsequent velocity
  write. Same-pose writes and read-only queries keep their previous behavior.
  See the [later static support change](#translated-casts-bounded-terrain-sweeps-and-static-support).
- Body and area damping apply to dynamic bodies, not prescribed platform
  motion. In a one-step 0.1-unit target at area damping 30, the platform
  stopped at 0.07514 before and reached 0.10000 after. The corresponding
  0.1-radian command reached 0.09995. Configured damping resumes in rigid
  mode. Native speed limits and angular integration are unchanged.
- A boundary's normal retains shallow slopes near both vertical poles. At
  100 units along a 2° plane, a ray used to miss the intended surface by
  3.49 units and a short sphere sweep missed entirely. Both now agree with
  the equivalent rotated attachment, including the 178° ceiling control.
  The [finite plate](behavior-differences.md#world-boundaries-are-finite) remains.

Pose and filter changes refresh the reporter and its old touching neighbors
before native contacts can disappear. New contacts are covered by native
move events. The full pass remains for dense edits and structural changes
on paired bodies. Check for pairs **before** destroying a fixture, and again
for surviving shapes whose indices or center-relative anchors may have
changed. An isolated spawn, removal or shape toggle need not rescan sleepers.

Native integration comparison: `ff6e7b7` vs `59c2537`, same native `0b89558`,
Godot 4.7 Release, shared Intel macOS host, one requested worker and
`--headless --fixed-fps 60`. One distant edit per tick; 4,096 separated
boxes asleep on a floor, verified after each window with four or zero
contacts per box. Four serial launches (before/after/after/before, reverse
condition order for the last two), 45 warm-up ticks then 100 whole-tick
samples per window. Ranges of two window medians in microseconds:

| Distant operation | Reports on, before | On, after | Off, before | Off, after |
| --- | ---: | ---: | ---: | ---: |
| Unchanged pose | 21 | 20–21 | 20–21 | 20–21 |
| Kinematic pose | 30 | 34 | 29–30 | 32–35 |
| Static pose | 1,964–1,973 | 30 | 29–31 | 30–31 |
| Irrelevant mask edit | 1,905–2,142 | 28 | 28–29 | 28–30 |
| Fixture toggle | 1,951–2,081 | 27–29 | 26–28 | 28 |
| Spawn and free in one tick | 1,915–2,016 | 31–77 | 31–32 | 32 |
| Rigid pose | 1,920–1,988 | 69–72 | 69–70 | 69–70 |

The kinematic control is slightly slower as moved sleepers now wake. Its
reports-on p95 rose from 31 to 35–53 µs. This compares the complete batch,
not isolated costs or a general solver/Web speedup. Tracked static allocations
stayed near 34.07 MB; this does not measure peak or total process memory.
See [matching qualification](web-preview.md#kinematic-motion-boundary-normals-and-local-edits).

## Terrain query orientation and crowded motion work

Triangle-side checks in motion refinement and margin contact queries now use
the sphere center, capsule midpoint or hull centroid, matching the native
manifold convention. An arbitrary first vertex previously made an identical
box or capsule miss an edge after a 180-degree rotation, and also admitted
some backside margin contacts. This corrects the shared adapter helpers;
it does not enable double-sided terrain or alter the native solver.

The existing geometry regressions cover mesh and heightmap edges on translated
floors, walls and ceilings, equivalent exact rotations, offset attachments,
separated and backside controls, and boolean/full-result agreement. Direct
queries check margin pairs, normals and rest metadata. Both built-in backends
detected the equivalent front-side edge cases during diagnosis; both old
downstream binaries failed the new rotation regression.

Motion collection keeps its small linear path below 64 retained contacts.
Larger lists build a temporary shape-pair index, then compare normals only
within that pair. Original insertion order and first-match/deeper-contact
replacement rules are preserved. Recovery still uses every constraint;
no contact cap is applied to the solve. Final selection sorts only the requested
prefix (at most 32) with the existing comparator. Boolean queries stop only
after their shared end-pose contact validation succeeds.

The crowded regression checks simultaneous floor/wall recovery, prefix
identity/order/geometry at limits 1/2/8/32, exclusions, read-only transforms and
collider deletion. The existing browser direct-query case also exercises a
rotated terrain edge, front/back margin contacts and an 81-tile recovery,
without adding another smoke check or a timing assertion.

Bounded native A/B: baseline runtime `366b8bc` versus `d12924c` (unchanged native
`c10c0ac`), Godot 4.7 Release, Intel macOS, one requested worker, headless
`--fixed-fps 60` on a shared host. A 17-by-17 mover overlaps a fixed
16-by-16 floor assembled from 4/64/256/1,024 box tiles. Four serial launches
run before/after/after/before, each with four alternating report-limit windows
of eight synchronous queries; the first window is warm-up.

| 1,024-tile diagnostic | Before (ms/query) | After (ms/query) |
| --- | ---: | ---: |
| One reported contact | 15.423–16.230 | 6.853–7.009 |
| 32 reported contacts | 15.020–15.644 | 6.898–7.331 |
| Boolean only | 13.912–13.969 | 5.038–5.172 |

Cells are the range of the two launches' median batch averages, not frame
percentiles. Returned prefix traces (shape indices, points, normals, depths
and travel) match exactly. The existing nine-case small-query diagnostic also
keeps identical traces. Its timing changes are mixed and mostly overlap:
the tiled-capsule control rose from 9.33–9.43 to 9.62–9.72 microseconds/query
in these launches. That small increase is not established harmless noise;
no general small-query speedup or zero-overhead claim is made. The 64-tile
timings overlap. This intentionally wide-mover/fragmented-terrain case is not a typical
character, solver-step, FPS or Web/device performance result.

The large-query index adds temporary allocations, freed on return; there is
no permanent body/space cache. Godot-tracked retained totals and process-wide
tracked high-water marks were effectively unchanged in this diagnostic, but
startup already exceeded query scratch. Those counters do not isolate transient
allocation cost or certify total RAM, RSS or Wasm memory. No memory reduction
is claimed. The optional lightweight native telemetry API remains deferred.
See [matching qualification](web-preview.md#terrain-query-orientation-and-crowded-motion-work).

## Same-space assignments and scoped kinematic contact refresh

Setting a body or area to its current space now leaves native fixtures, overlap
notifications, area gravity/damping and registered work intact. Previously the
server unregistered overlaps before the object-level setter noticed the no-op.
Real detach/transfer still takes the existing cleanup path. The area lifecycle
test checks all three endpoints (body, observer and visiting area), no false
signals and continued acceleration in the area.

Kinematic pose and velocity edits now refresh touching reporters reached via
the mover's native contact list. This includes the actual target update and
its stop tick. A new touching contact wakes sleeping rigid endpoints; native
move events refresh those reports. In that snapshot, static/rigid teleports,
shape, filter and lifetime changes used the world-wide revision, as did movers
with more native contact pairs than registered reporters. No new reverse
contact graph or per-body allocation is required; one scratch buffer per space
is reused when reading the mover's pairs. The contact test covers old dormant
reports, velocity on a new contact, and removal while refreshes are pending.

Native integration A/B: `71d397e` versus `3827bac`, same native pin `0b89558`,
Godot 4.7 Release on a shared Intel macOS host, `--headless --fixed-fps 60`,
automatic worker request (`0`). One distant
kinematic box toggles its position by 0.1 units. The other 4,096 boxes remain
asleep on a floor, with four reported contacts each when reporting is enabled.
Four windows per condition (90 warm-up and 240 whole-tick samples per window),
in before/after/after/before order with reversed inner order. Each sample
checks one physics tick; each window checks the sleep and contact counts.

| Whole-tick median (microseconds) | Before | After |
| --- | ---: | ---: |
| Distant mover, reports on | 2,005–2,197 | 25–28 |
| Distant mover, reports off | 26–29 | 26–28 |
| Stationary mover, reports on | 18–19 | 17–19 |

With motion and reports on, window p95 ranged from 2,314–2,908 to 26–30
microseconds; observed peaks from 2,544–4,163 to 38–65. These are shared-host
diagnostics, not timing budgets. Tracked static allocations stayed near 34.07
MB in both builds; the distant mover needs no neighbor buffer in this scene.
No general memory, active-solver or browser speedup is claimed. See
[matching qualification](web-preview.md#same-space-assignments-and-scoped-kinematic-contact-refresh).

## Pin rotation, live shapes and dormant contact reports

Baseline [`613e269`](https://github.com/waskosky/godot-box3d-embedded/commit/613e2698e4b29d90508ee49774d5b75a19baeee5)
and integration [`71d397e`](https://github.com/waskosky/godot-box3d-embedded/commit/71d397ed737fdf93fbe8c4715e8cebb0e7e4087b)
retain their separate native pins and include three adapter changes. See
[matching artifact qualification](web-preview.md#pin-rotation-live-shapes-and-dormant-contact-reports).

- Pin joints constrain their anchors, not relative rotation. The old adapter
  incorrectly enabled a spherical **angular** spring: a COM-pinned sphere lost
  its 2 rad/s spin, and a two-body pin transferred spin between the bodies.
  Both built-in backends preserve those rotational freedoms. The correction
  disables that spring and keeps native positional defaults. Pin bias/damping
  remain available for round-tripping but are ignored with a warning, not
  speculatively mapped onto another tuning API. See [migration notes](behavior-differences.md#ignored-joint-parameters).
- Meaningful live collision-shape edits wake attached rigid/rigid-linear owners,
  including shared-resource resize, local movement, replacement, add/remove,
  clear, enable/disable and freeing an attached shape. No-op writes, disabled
  fixture edits, mass-only recalculation, detached construction and internal
  reconstruction on space transfer remain quiet. Sensors and static/kinematic
  owners do not acquire rigid sleep behavior.
- Contact reporting uses a dense work queue instead of visiting all unchanged
  sleepers every step. Body move/final-sleep events and explicit invalidation
  requeue reporters; settled snapshots retire from the queue. External geometry,
  filter and lifecycle changes retain the conservative all-reporter revision
  fallback. Static and kinematic reporters stay scheduled for moving-endpoint
  data. This is work selection, not a change to contact limits or native solving.

The existing pin test now checks free spin on three axes, independent two-body
rotation, live tuning and reconstruction, alongside anchor following. Shape
lifecycle checks cover both rigid modes, quiet operations and shared owners.
Contact checks retain final-sleep snapshots, impulse wake, static reporters,
report-limit changes, pending deletion/transfer and bodies surviving space
destruction. Both branches passed the focused local tests and 31 non-render
combined smoke checks. Existing browser cases add pin rotation and shape waking;
there is no new test framework or larger smoke matrix.

A bounded native A/B uses the same 4,096-body, 90-warm-up/240-sample whole-tick
method as the load diagnostic below. It compares integration `14e3fcf` with
`71d397e`, same native pin, Godot 4.7 Release extension and automatic workers (`0`),
on a shared Intel macOS host. Bodies are separated non-colliding RIDs with gravity
and callbacks off. Reporting OFF/ON/ON/OFF windows run twice per variant in
before/after/after/before order; expected sleep counts and exactly one physics
step per sample are checked in accelerated headless `--fixed-fps 60` execution.

| Whole-tick median (microseconds) | Before | After |
| --- | ---: | ---: |
| 4,096 sleepers, contact reports on | 72–82 | 16 |
| Same sleepers, reports off | 15–16 | 16–17 |
| 4,096 awake bodies, reports on | 748–1,045 | 714–992 |

The idle reporting cost returns to the unloaded control. Awake ranges/tails
overlap under shared-host noise; no active-simulation, peak, Web or FPS speedup is
claimed. The retained queue costs about **32 KiB** of additional Godot-tracked
static allocations for 4,096 reporters (28,608,177 versus 28,640,941 bytes in the
sleeping diagnostic; these raw counters also include run/project overheads).
Capacity is reused after reports are disabled. This is not process RSS, native
engine total memory, Wasm heap usage or application-budget acceptance. Solver
settings, worker defaults and the published preview are unchanged.

## Partial inertia and dormant persistent loads

Reviewed baseline [`ae346aa`](https://github.com/waskosky/godot-box3d-embedded/commit/ae346aa40b8895338d88c6def7f49e9d78ef7b50)
and integration [`14e3fcf`](https://github.com/waskosky/godot-box3d-embedded/commit/14e3fcfef3109de0856a050cd2d5750ab8d220d9)
contain two adapter changes. Each branch retains its existing native pin; this
batch does not promote the integration branch's native API migration to `main`.
See [matching artifact qualification](web-preview.md#partial-inertia-and-dormant-persistent-loads).

Partial custom inertia now decouples each explicitly overridden body axis from
the automatic axes. Merely replacing a diagonal while retaining its cross-axis
terms could make a valid small positive override produce an indefinite tensor
and suppress torque response. The unoverridden automatic submatrix is retained;
fully automatic and fully custom inertia are unchanged. This is the Jolt-style
axis interpretation, not GodotPhysics's diagonal-only replacement. It also affects
larger partial overrides on rotated or off-center fixtures; see the
[migration note](behavior-differences.md#advancing-integration-behavior).

The existing mass regressions cover small single-/two-axis overrides, rotated
fixtures and world poses, shifted centers, detach/reattach, shape/mass edits,
angular locks and reset. They check positive finite principal moments and
reconstruct the tensor, with independent pure-axis torque-response checks rather
than only comparing reporting APIs. The small-axis regression fails on the
preceding binary. The existing browser mass case now includes the same failure.

Persistent forces and torques are tracked separately from one-shot/kinematic
pre-step work. Each space traverses the smaller of its load-holder set and native
awake membership. Dormant holders therefore need no per-body visit when the
world is asleep. A body with pending one-shot work applies the combined force
and torque exactly once on the existing queue; explicit load writes retain their
wake behavior. Contact and joint-island wakes come from native membership, with
no separate wake-event bookkeeping.

Focused regressions cover cancellation and resumption, unrelated impulse/contact/
joint wakes, custom integration, mode changes, same-space assignment, transfer,
body deletion and surviving bodies after space destruction. Both branches passed
their focused local checks and all 31 non-render checks in the combined smoke
on Intel macOS with Godot 4.7. These native checks do not qualify a Web binary.

### Bounded native cost comparison

Before integration `d305ea3` versus `14e3fcf`, using the same native pin, Godot
4.7 Release extension, automatic worker request (`0`) and a shared Intel macOS
host. Each scene has 4,096 separated, non-colliding rigid body RIDs, no callbacks
or gravity, and either all sleeping or all awake. Each launch samples persistent
force OFF/ON/ON/OFF, with 90 warm-up ticks and 240 measured ticks per window.
Two launches per variant use before/after/after/before order. Accelerated headless
`--fixed-fps 60` execution verifies one physics step per whole-tick sample and the
expected awake count. Values are ranges of window medians, not solver-only times.

| Whole-tick median (microseconds) | Before | After |
| --- | ---: | ---: |
| 4,096 sleeping bodies, persistent force | 84–89 | 16 |
| Same sleepers, force off | 15–17 | 16 |
| 4,096 awake bodies, persistent force | 1,065–1,234 | 1,057–1,146 |

Sleeping-load cost returns to the unloaded control. Awake timing ranges overlap,
and shared-host tails are noisy: no active-simulation or peak-time improvement is
claimed. This is not a browser, Jolt comparison, FPS or device-performance result.

The extra load-holder set costs **90,248 bytes (about 88 KiB)** of Godot-tracked
static allocations in the loaded 4,096-body diagnostic: 28,518,036 bytes before
versus 28,608,284 after in the sleeping scene. Its capacity is reused after loads
are cleared. This metric is not whole-process RSS, native engine total memory,
Wasm heap usage or proof of a leak-free application; no total-memory saving is
claimed. Solver settings and worker defaults are unchanged.

## Live axis-lock edits

Changing an axis-lock flag wakes a sleeping rigid or rigid-linear body, including
its cached state while detached from a space. An identical write leaves it
asleep. Unlocking a suspended body therefore resumes gravity without a separate
wake call. Static/kinematic bodies and quiet teardown/space transfer retain their
existing sleep handling.

The existing pose-wake regression also checks enabling and disabling all six
flags, no-op writes, detached edits and the resulting fall. The combined browser
fixture reuses its wake check for the same suspended-body case. This correction
does not change the native dependency or migrate the reviewed baseline's axis-lock
implementation; the advancing constraint mapping is documented separately.

## Live mode, motion query, and material changes

- Freezing a moving rigid body in kinematic mode clears its live linear and
  angular velocity on the mode change. An explicit velocity or transform set
  afterward can still move it. Thawing does not restore pre-freeze momentum.
- `PhysicsServer3D.body_test_motion()` accepts its optional result. A boolean-only
  sweep can stop at the first confirmed hit, using the same filters, refinement
  and recovery rules as a query with a result.
- Equal friction and bounce writes skip the fixture work. Real material edits
  apply to the body's attached shapes and invalidate their cached contacts in
  one pass. They do not rebuild geometry or wake sleepers. Mixing, per-shape
  native writes and the recording format are unchanged.

The motion and freeze checks extend the existing headless and Web smoke cases.
The native material regression checks cached contacts on two fixtures and
reads both updated materials from a replay.

A local diagnostic edited friction on one 512-fixture static body
supporting 512 confirmed sleeping crates. Per-edit time fell from
**2.77–3.39 ms to 8.4–10.9 µs**. Each range spans the means of eight
16-edit windows (two native Release launches per build in ABBA order,
Godot 4.7 on macOS x86-64, one requested worker). The unchanged-write guards
alone roughly halved real resource edit time in a separate comparison; the
batch removes the remaining repeated contact walks. These are synchronous
edit costs under shared host load, not a solver-step, frame-rate, or memory
comparison.

Local qualification of runtime `ef1a0c5` and native `ac80caf`: focused
headless motion, lifecycle, material, and contact checks, all 27 combined
native smoke checks, and the sanitized native world, recording and CCD suites
passed. Static worker-main templates and device budgets are not qualified by
these results.

## Joint exclusions and live filter edits

- Body sweeps and overlap recovery now honor active collision-disabled joints
  as well as explicit body exceptions. Standalone rays still use their own
  filters. Removing the last blocking joint rechecks a stationary pair; another
  joint or explicit exception can still block it.
- A live layer or mask edit updates proxy categories in place, walks the
  body's contact list once, and keeps contacts that still pass filtering.
  Losing a supporting contact wakes the affected body; newly allowed overlaps
  are reconsidered next step. Native custom contact filters are re-evaluated
  at the usual broad-phase stage. The recorded body-wide operation requires
  the updated native replay reader.
- Sending an unchanged pose to a point-gravity area no longer dirties every
  occupant's environment. Real point-area motion still updates the field.

A local native Release A/B compared `e2437ec` to
[`9030c7b`](https://github.com/waskosky/godot-box3d-embedded/commit/9030c7b1102fd84a7e46503faf163749f1b00d15)
with native [`c10c0ac`](https://github.com/waskosky/box3d/commit/c10c0ac0a38882d29df4416831ff5a97a4b32445).
Same Godot 4.7 build, Intel macOS, one requested worker, two launches per
variant in ABBA order:

- On one static body with 512 fixtures and 512 sleeping crates, an irrelevant
  mask edit went from a **1.42–1.48 ms** median per launch to **20 µs** (eight
  edits per launch). All 512 crates used to wake; now none wake. The
  intermediate per-shape fix kept them asleep but still took about 1.27 ms.
- With 4,096 sleeping bodies in a point-gravity area, assigning the same
  `global_transform` each tick went from **4.75–5.75 ms** to
  **2.66–3.41 ms** in window medians (160 ticks per window). Candidate
  no-write controls were **2.67–2.99 ms**. This measures the tick interval
  including the assignment, not time spent inside the native solver alone.

These are workload-specific native results, not Web or device performance.
The candidate dylib SHA-256 was
`498aa415c58750d9a797e84ebe01e8c5b890951428df93327d418b01afc7c063`.
All six focused Godot checks (including backend activation), 27 combined
native smoke checks, and the sanitized native joint, shape, world, recording,
CCD response and determinism suites passed. Full native CI and the
[matching ordinary and newly linked static Web builds](web-preview.md#qualified-downstream-runtime-joint-exclusions-and-live-edits)
subsequently passed desktop functional qualification. The earlier published
static templates do not contain these changes.

## Shape indices in multi-point contact reports

The earlier point limit bounds the number of native contact pairs fetched.
When a report includes multiple points from one pair, all its manifolds
share two shape IDs. The adapter now resolves both current shape indices
and the collider identity once per pair. Each manifold still supplies its
normal and friction distribution. Each point keeps its own anchors, impulse
and velocities. The [compound contact test](../test_project/tests/multi_shape_index_test.gd)
checks both indices and the rotating surface velocity at each point before
and after removing an earlier shape.

On Linux x86-64 with Godot 4.8, one worker and Release builds, a static
floor reported all 4,096 points from 1,024 sleeping boxes. Shape lookups
fell from 8,192 to 2,048 per tick. Across four launches per build, median
thread CPU time per tick fell from 473 to 385 µs with one floor shape,
617 to 420 µs with 32, and 732 to 423 µs with 64. The last baseline was
noisy (571–1,020 µs). Single-point sphere contacts still took two lookups
per pair. With reporting disabled the adapter instruction count was
unchanged. These results apply to the native fixture. Web and device
performance remain unmeasured for this change.

## Joint RID state, motor lifetime, and bounded contact reporting

The joint-state update keeps the collision-exclusion setting on a joint RID
before construction, across pin/hinge/slider replacement, and after explicit
clear. Clear removes the live constraint/exclusion; a subsequent make applies
the retained policy to the new endpoints. Type-specific parameters are not
copied between different joint types. Scene-node property setup is unchanged.

Hinge motor budgets are registered only while the motor is enabled, removed
on native teardown (including indirect destruction during detach/transfer),
and recalculated only after a budget or physics-step duration change. Motor
impulse semantics, wake behavior, solver settings and the native pin are unchanged.
Small contact-report limits bound fetched touching pairs before flattening;
each native touching pair has at least one point. Selected point order and
the per-manifold friction impulse distribution remain unchanged.

A bounded native Release comparison used the same Godot 4.7 executable, Intel
macOS, automatic worker request, 4,096 confirmed sleeping bodies, and sequential
before/after/after/before launches. Each timing window retained 180 tick samples
after warm-up on a shared host; ranges below are window medians, not solver-only
time, confidence intervals, or Web/game FPS:

| Workload | Before | After |
|---|---:|---:|
| Disabled-motor hinges, no contacts | 45–52 µs | 15–16 µs |
| Static floor requests one of 16,384 contact points | 61–64 µs | 16–17 µs |

Pin controls were 13–16 µs before and after; reporting-off controls stayed at
16 µs. Reporting all points showed no improvement (1.78–1.81 ms before,
1.83–1.89 ms after); do not present this as a general reporting speedup.

Separately, four paused-space batches each created and freed 4,096 hinges.
After the first warm-up batch, Godot-tracked static allocations previously grew
by about 0.59 MiB across the remaining three batches; they now stayed flat,
with motors either enabled or disabled. This corrects deferred bookkeeping
cleanup, not a permanent leak or a claimed reduction in total process RAM.

The [joint RID regression](../test_project/tests/joint_rebind_test.gd) fails on
the preceding runtime. Nine focused local checks passed, including rate/time-scale
motor budgets, rebind/transfer/space destruction, and exact contact-prefix checks
over compound primitive/mesh fixtures. The expanded combined physics fixture
also passed natively. Matching Web/static qualification is recorded in
[Web preview qualification](web-preview.md); older templates and preview 8
binaries do not acquire these changes.

## Body lifecycle and sleep contracts

The advancing source preserves live linear/angular velocity and sleep state
across space detachment, reattachment and transfer. This also covers ordinary
`RigidBody3D` remove/re-add and disable/re-enable. Detached edits are retained;
restoring a body no longer replays its last velocity setter instead of its
current simulated motion. State is captured at teardown, not copied every tick.
Velocities are restored after fixture/mass reconstruction so an offset center
of mass cannot change them a second time.

Initial sleeping bodies can be placed under translated parents without waking
before attachment. Actual pose changes to an attached sleeper still wake it.
Mode changes and disabling sleep do not retain an obsolete detached sleep flag.
The [lifecycle regression](../test_project/tests/body_space_state_test.gd)
covers these transitions. The existing force-step test now expects velocity
continuity rather than the former reset on reattachment.

Explicit non-negligible constant-force/torque setters wake sleepers, including
same-value writes. In that build the three additive APIs woke even for a zero
addition (changed [after preview 9](behavior-differences.md#after-preview-9-integrationnext)).
Clearing a setter to zero does not wake.
Persistent integration itself remains non-waking so a steady load does not keep
a settled body active forever. Both server and direct-state paths share the
[load-wake regression](../test_project/tests/constant_load_wake_test.gd).
Editing a detached sleeper's nonzero load also marks it awake for attachment.

Direct force-integration callbacks now stop on settled sleepers, while retaining
the final sleep notification for force-only, sync-only and combined subscribers.
The [callback regression](../test_project/tests/body_callback_sleep_test.gd)
checks explicit wake, stationary awake bodies, ordering, callback removal,
`integrate_forces()` on a sleeper and transfer/deletion during integration.
Existing userdata-cleanup safety remains intact; see
[callback lifecycle](callback-lifecycle.md#sleep-eligibility).

The same browser scene has three required behavior checks: `Body space
motion/sleep`, `Persistent load wake/sleep`, and `Direct callback sleep
eligibility`. These are functional regressions, not timing gates. Avoiding
unwanted simulation/callbacks is useful work reduction, not a measured
whole-frame speedup. Native solver settings, worker defaults and dependency pins
are unchanged. Older static templates do not contain these corrections.

The immutable runtime/test/fixture source is
[`d74dcc3`](https://github.com/waskosky/godot-box3d-embedded/commit/d74dcc378b6c7d52a7a04f67a1ca132309700f69).
Local Intel macOS validation passed all 62 standard headless physics tests.
A fresh ordinary Release extension exported from that clean source passed all
27 required checks in headed desktop Chromium and Firefox with no errors.
These are functional results, not device, visual or application-budget gates.

[Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47214273073)
passed Linux, Windows, universal macOS, minimum Godot, ASan runtime, UBSan runtime
and sanitizer compilation. Linux and ASan logs independently confirm 62/62
physics tests and 774/774 native CCD controls. GitHub cancelled the first ASan
attempt before any steps because of hosted ARM capacity; the single retry
passed, and the complete native workflow is green.

The [ordinary Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47214279219)
passed and produced `godot-box3d-web-release`. Its checksum, all five packaged
binary/template entries and clean source/native-fork receipts independently
verify. The actual packaged Release host/extension passed all 27 checks in both
local browsers and [current-browser Linux requalification](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47229671520).
Archive SHA-256: `722397a496dc4e5fba9a24b4814a92a84634c54e0a549b0e681256d79b2f7791`.

The [matching static build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47221737842)
produced freshly linked Release and Debug hosts. Its original browser stage
failed in Chromium 149.0.7827.55, exposing a documented shared-memory-growth
browser regression rather than a physics assertion failure. With the **unchanged
template archives**, [current-browser requalification](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47228158429)
passed all 27 checks in Release/Debug on Chromium 159.0.8154.6 and Firefox 159.0.
Both Release workloads completed six cycles with stable cleanup counts. Local
headed Release/Debug checks also passed on both browsers. The checksum, all six
artifacts, native pin/repository, build inputs, fixture hashes and actual Release
Wasm/template identity independently verify.
Archive SHA-256: `bf6a6f11dc5485594b78c8d2fd9b1299332fb08a9e7136382070e08e0b3b95bc`.

CI/browser instructions now pin Playwright 1.65.2 (Python 3.10+); browser reports
record actual browser/tool versions. No memory-growth workaround, larger initial
heap, worker reduction or toolchain change was retained. See the
[browser compatibility note](static-embedding.md#validate-the-exact-candidate).
The replay controllers retain identical runtime, fixtures and build inputs to
`d74dcc3`; their export SHA labels inherit the dispatch controller's `GITHUB_SHA`.
Independent verification checks the immutable build source and actual fixture/
template hashes separately rather than mistaking that controller label for a
newly compiled engine.

Keep each archive, checksum, build receipt and browser reports together. These
are development functional/software-GL results, not physical-device, visual or
application-budget certification. The subsequent documentation and browser-tool
updates do not change the qualified runtime, fixture, native pin or build inputs.
Published preview assets were not replaced by this work; no release or consumer
deployment was performed.

## Area-gravity integration and unchanged mass settings

The advancing source corrects area gravity's former per-tick velocity write.
It now uses a mass-scaled force for rigid/rigid-linear bodies, without waking
sleepers on every tick or accelerating kinematic bodies. Equivalent world and
area gravity use the same native substeps and damping stage. The targeted
[regression](../test_project/tests/area_gravity_integration_test.gd) covers
free-fall equivalence, mass/gravity scaling, locks, mode changes, sleep/impulse
wake-up and thin floor/wall/ceiling CCD. Existing priority, overlap lifecycle,
point-gravity and custom-integrator tests remain in the standard suite.
The area CCD cases check finite, non-crossing response, not identical impact
trajectories: native CCD time-loss compensation still handles world gravity
separately from other forces.

Reapplying identical mass, inertia or custom center settings now avoids
recalculating all fixture mass data and invalidating contact caches. Inertia
and center guards also compare their custom modes: after a mass-property reset,
reapplying the same stored value must restore the override. Native analytic
torque checks and the browser mass-response check cover this transition.

The browser smoke adds a required `Area gravity integration/sleep: PASS` check
within its existing movement window. The opt-in
[mixed query diagnostic](benchmarks.md#mixed-query-diagnostic) is separate from
functional CI and has no timing gate. No solver quality, worker defaults,
native dependency pin or published preview artifacts change here.

Local Intel macOS validation passed all 59 standard tests. The matching ordinary
Release Web smoke passed all 24 checks in Chromium and Firefox. An initial
Firefox attempt during compilation timed out at 120 seconds without an engine
error; an idle retry passed at a 180-second deadline. This is not a browser
performance-budget qualification.

[Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47162405302)
passed Linux, Windows, minimum-Godot and UBSan runtime checks, plus sanitizer
compilation and the 774 native CCD controls. GitHub cancelled both hosted macOS
jobs before any steps, reporting ARM runner capacity constraints; the workflow
as a whole is not green, and there is no new universal/ASan runtime qualification.

The [ordinary Web workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47162398506)
passed and produced `godot-box3d-web-release`. Its checksum and all five
binary/template entries were independently verified, along with the clean
source receipt at `4e65f918ecba888da9065fdf30503322574361fa` and the unchanged
native-fork pin. The packaged Release binary passed all 24 checks in matching
local Chromium and Firefox exports. Archive SHA-256:
`3b1c813a074c34dfdfdc6f8e367c8bf2639a2dc7ee5db15a6032cbdf9f598d5e`.

The [static worker-main workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47162389140)
produced `godot-box3d-embedded-static-web`. Both newly linked Release and Debug
hosts passed all 24 checks in Chromium and Firefox. Each browser completed six
Release workload cycles with stable post-cleanup node/resource counts. The
archive checksum, all six artifacts, build inputs, source receipt, fixture hashes
and actual Release Wasm/template identity were independently verified. Archive
SHA-256: `819c70934b3448813e941d28a0b9031e2904819223b5059f08387707aa6048ea`.

Keep each archive with its checksum, build manifest and browser reports; Actions
artifacts expire. The static results are functional software-GL CI validation,
not physical-device, visual or application-budget qualification. Older static
templates and published preview binaries are unchanged.

## Mass-property corrections after preview 7

Source [`0c21ff2`](https://github.com/waskosky/godot-box3d-embedded/commit/0c21ff29a15d0485736ca60fb05598917cc99899)
contains two adapter corrections; the native engine pin is unchanged.

This is historical qualification. The later [partial-axis correction](#partial-inertia-and-dormant-persistent-loads)
supersedes diagonal-only replacement when the automatic tensor has cross-axis
terms; the binaries recorded in this section do not contain that follow-up.

- A zero component of custom inertia retains its automatic value. Previously,
  e.g. `Vector3(1, 0, 0)` produced a singular tensor and suppressed all rotation.
  With partial overrides, positive components replace the corresponding
  body-space diagonal entries of the calculated tensor.
- Automatic inertia is calculated about the requested center of mass, including
  the parallel-axis contribution. Three positive custom components instead
  specify a fully custom body-space diagonal about that center; they are not
  shifted a second time.
- Full angular lock/unlock preserves explicit mass, center and inertia even
  though native Box3D recalculates shape mass at that transition.
- `PhysicsDirectBodyState3D.inverse_inertia_tensor` reads Box3D's maintained
  full world tensor, rather than rebuilding it from only the local diagonal.
  Rotated local shapes and general compounds can have off-diagonal terms.
- `principal_inertia_axes` and `inverse_inertia` describe the same full tensor.
  Principal axes may differ in sign/order, especially for repeated moments;
  compare their reconstructed tensor, not exact eigenvectors.
- `center_of_mass` is an offset from the body origin in world axes, not an
  absolute world point. Static/kinematic effective inverse mass is zero.

The [override regression](../test_project/tests/mass_overrides_test.gd) checks
analytic torque response independently of the reporting API. The
[direct-state regression](../test_project/tests/direct_body_mass_state_test.gd)
also reconstructs the tensor and checks live property changes. The existing
browser smoke requires `Mass override response: PASS` and
`Direct mass-state reporting: PASS`.

The common rigid-body synchronization path now avoids redundant tensor
calculation. Principal decomposition uses Godot's existing symmetric-matrix
routine only when those separate properties are requested; there is no new
per-frame cache or change to solver quality or worker defaults.

Previously published preview 7 binaries and templates are unchanged. Use
matching source-built native/Web artifacts for these corrections.

Qualification of this development source:

- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47126852737)
  passed Linux, Windows, minimum-Godot and UBSan runtime checks, plus sanitizer
  compilation. The standard suite has 58 tests and 774 native CCD controls.
  All 58 tests also passed locally on Intel macOS. GitHub cancelled the hosted
  macOS universal and AddressSanitizer jobs before any steps on both attempts,
  reporting macOS ARM runner capacity constraints. This is not a fully green
  native matrix or a new macOS ASan runtime qualification.
- [Ordinary Web bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47126863951):
  download `godot-box3d-web-release`. Release Chromium CI passed; a matching
  local Release export passed all 23 required checks in headed Chromium and
  Firefox. The archive checksum and all five binary/template receipt entries
  were independently verified.
- [Static worker-main bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47126857200):
  download `godot-box3d-embedded-static-web`. Newly linked Release and Debug
  hosts passed all 23 checks in Chromium and Firefox. Each browser completed
  six Release workload cycles with stable post-cleanup node/resource counts.
  The archive checksum, six artifacts, build inputs, source receipt and
  Release export's Wasm/template identity were independently verified.

The static bundle SHA-256 is
`cee4b1a8e936b033818331dbf7a0021e309e381fe5c02ac41a283e9bd053f77f`.
Keep the archive, checksum and build manifest together; Actions artifacts
expire. These are functional software-GL CI results, not hardware timing,
visual acceptance, physical-device or application-budget qualification.

A bounded desktop Chromium comparison of 256 contacting `RigidBody3D` nodes
used identical scene data and one Box3D worker. Across two balanced blocks
(four launches per build), the median of launch-level physics-monitor medians
was 2.23 ms before and 1.91 ms after; three of four paired comparisons were
lower. All 120 sampled trajectory scalars, callback counts, sampled contacts
and active counts matched exactly. These are five aggregate timing windows
per launch, not per-tick p95. This is encouraging ordinary-Web evidence, not
a static-host/device speedup claim or an application performance budget.

## Moving meshes and jointed bodies

The [native pin](../dependencies.lock) includes these fixes beyond preview 5:

- A lifting or tilting triangle mesh can contact a rigid body that was initially separated from it. The native triangle cache tracks the visitor relative to the mesh. Previously, a moving mesh could pass through a stationary cube even though a box platform picked it up. See [Box3D #231](https://github.com/erincatto/box3d/issues/231).
- Freezing and unfreezing a hub connected to sleeping bodies preserves both joints without a kick. The engine wakes the connected islands before transferring any joint. See [Box3D #235](https://github.com/erincatto/box3d/issues/235).
- A native body with a baked compound or heightfield must stay static. Asking to make it dynamic or kinematic is a no-op; unrelated bodies keep simulating. The [native regression](https://github.com/waskosky/box3d/blob/8520de94af99dafa7d5e78ea4ff8401aadddf547/test/test_body.c#L704) also passed as WebAssembly in Chromium and Firefox. The Godot browser scene does not exercise this native API directly: the adapter uses ordinary shape attachments and a mesh-backed heightmap. See [Box3D #234](https://github.com/erincatto/box3d/issues/234).
- A material edit now takes effect on the next contact update even when the shapes would otherwise keep reusing a resting contact. The [native settled-crate regression](https://github.com/waskosky/box3d/blob/8ea20796a54a31492ded656dfa9e60374de7b24c/test/test_shape.c#L974) verifies that changing a floor's surface velocity carries an already-touching, awake body. That regression also passed as WebAssembly in Chromium and Firefox. Unrelated contacts keep recycling; the edit does not wake sleeping bodies. See [Box3D #209](https://github.com/erincatto/box3d/issues/209).

The browser smoke now requires the mesh elevator to pick up a separated cube and a sleeping brick to remain asleep on an unchanged pose but fall after it is lifted. These checks do not qualify moving concave *dynamic* bodies. [Web preview 6](web-preview.md#web-preview-6) includes these fixes; the published preview 5 binaries are unchanged.

**Earlier Godot 4.7 development builds:** adapter [`dc674e6`](https://github.com/waskosky/godot-box3d-embedded/commit/dc674e691d10462498da348b2e583f2f6dce109c), native [`8ea2079`](https://github.com/waskosky/box3d/commit/8ea20796a54a31492ded656dfa9e60374de7b24c). Download the named artifacts from these runs:

- [Static worker-main: `godot-box3d-embedded-static-web`](https://github.com/waskosky/godot-box3d-embedded/actions/runs/45249444394). Both newly linked templates passed all 20 smoke checks in Chromium and Firefox. Each browser also completed six Release workload cycles with stable post-cleanup node and resource counts after warm-up. The artifact includes both templates, the build manifest and the browser reports. See the [static setup](static-embedding.md#use-the-prebuilt-preview).
- [Ordinary Web: `godot-box3d-web-release`](https://github.com/waskosky/godot-box3d-embedded/actions/runs/45249450030). The packaged Release extension passed all 20 smoke checks with the official Godot 4.7 template in Chromium and Firefox. Follow the [Web quick start](../WEB_QUICKSTART.md).
- [Matching editor binaries](https://github.com/waskosky/godot-box3d-embedded/actions/runs/45249456599): put the binary for your OS in `addons/godot-box3d/bin/`. Linux, Windows and macOS passed all 51 headless tests and 774 native CCD controls. The [native engine's test matrix](https://github.com/waskosky/box3d/actions/runs/45249832074) passed all 19 jobs.

Keep the Web ZIP, checksum, and build manifest together. Actions downloads expire; if a bundle is no longer available, rebuild from the adapter commit above. This is a development build, not a new tagged release or a physical-device qualification.

Native replay snapshots include the cached bounds. Play old native recordings with their original engine; new builds reject the old snapshot format rather than interpreting world-space bounds as mesh-local bounds. This does not change Godot scenes or project files.

## Remaining acceptance gates

The [CCD response correction](ccd-response.md) moves the former known-failing
diagnostic into the normal native suite and adds a required browser response
check. It fixes the reproduced thin-surface handoff without increasing native
substeps. Published preview 4 binaries remain uncorrected; source builds and
their matching native/Web qualification must not be confused with that release.
This bounded coverage is not a guarantee for arbitrary speed, scale or geometry.

1. Test physical Android and iPhone/Safari devices, including repeated scene
   reloads and background/resume. Desktop WebKit is only a browser sanity check.
2. Qualify sustained frame pacing, memory and body/contact churn on named
   representative scenes and devices under explicit, unchanged budgets.
3. Validate each embedding host's exact static template and matching native
   authority before changing its immutable dependency pin. The static archives
   alone are not runtime or whole-deployment proof.
   The [optional worker-host readback patch](web-worker-readback.md) has recorded
   desktop coverage on its stated source commit; it does not certify a newer
   physics pin, mobile devices or the host's Firefox cold-start budget.
4. Qualify the actual game's controller and terrain sizes. Focused transition
   regressions do not certify arbitrary stair-climbing behavior or the
   memory/construction cost of large terrain meshes.
5. Address remaining adapter/API gaps for a named consumer. Keep unsupported dynamic concave
   bodies, concave sensor visitors, non-uniform scaling, soft bodies and unmapped
   joint parameters explicit; do not imply support from unrelated passing tests.

Keep regressions focused on observable physics behavior. Add a small reproduction
for each new failure rather than expanding a generic test framework or declaring
all Godot/Box3D behavior equivalent.

Use the [release qualification guide](release-qualification.md) to record one
candidate's exact artifacts, target devices and measured budgets.
