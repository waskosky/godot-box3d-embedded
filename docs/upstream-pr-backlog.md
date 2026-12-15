# Possible upstream contributions

Last reviewed: 2026-12-05. PR work is paused by user request.
This is a short decision log, not an implementation queue or a promise to submit.
Downstream evidence updated 2026-12-15; upstream state has not been rechecked.

## Submission policy and current state

The default limit is 10 open PRs authored by `waskosky` against
`bearlikelion/godot-box3d`, including drafts. The live count on this date is
17 (15 ready, two drafts). Existing PRs stay open; do not close them to reduce
the count. New submissions require both capacity below 10 and explicit user
resumption, unless the user grants a new exception to the cap.

No PR preparation, refreshes, publication or comments are planned while paused.
Preserve existing local candidates and evidence. Do not run new benchmark
campaigns just to keep this log current. On resumption, recheck upstream and
existing PRs before selecting one coherent contribution; stale candidates may
already be unnecessary. See [agent guidance](../AGENTS.md#upstream-pull-requests).

## 1. Adapter-only callback dispatch optimization

Status: deferred; a performance candidate to reconsider. The combined patch has not been
extracted or benchmarked against upstream.

- Scope: visit registered callback subscribers, reject settled sleepers before
  resolving callables, and avoid the second body lookup when no integration
  callback ran. Retain final sleep notifications, stationary-awake callbacks,
  wake-before-flush handling, integration-before-sync order and safe
  deletion/transfer/userdata cleanup.
- Inputs: downstream `3874a12`, `fbbad19` and `5bf2564`; local, unpublished
  `bench/upstream-callback-sleep` at `efdbd07` is only the small sleep-eligibility
  correction, not the combined candidate.
- Existing evidence for that small correction: focused regression fails on
  unchanged upstream and passes with the candidate; nearby callback checks pass.
  Two reversed-order native/headless launches per backend/mode on a shared host
  measured about 31% lower sleeping-phase median tick time. The drop workload
  showed no convincing median improvement, p95 was roughly 11–16% higher,
  and there was no meaningful total-memory improvement. Those tails remain
  unresolved, not established harmless noise or proof of a regression.
- After resumption: extract one independent patch onto current upstream main,
  preserve the original userdata lifetime guard, run focused lifecycle checks
  and one bounded comparison of the exact candidate. Do not present the
  downstream userdata-guard repair as a new upstream defect.
- Keep native awake enumeration, force/area/query work, static embedding and CI
  changes out of this PR. Do not attribute the full fork's near-Jolt idle
  diagnostic to this smaller adapter-only patch.

## 2. Awake-body enumeration and adaptive callback traversal

Status: deferred; native API prerequisite, separate from candidate 1.

- Downstream native `abdff5c` adds allocation-free `b3World_GetAwakeBodies`;
  adapter `c281056`, `d01cca1` and `9039e7d` use current awake membership
  plus pending final notifications, selecting direct subscriber traversal when
  that is smaller. Space teardown preserves surviving body lifetimes.
- An upstream submission needs an agreed native API/dependency path first.
  Do not silently switch the upstream adapter to our native fork or depend on
  an unavailable API. Downstream continues using its maintained native fork.
- The existing downstream idle diagnostic is not an isolated upstream PR result.
  [Recorded qualification](https://github.com/waskosky/godot-box3d-embedded/blob/2f5e4dfec1ee7e03f344fe155861cd254bacfff5/docs/web-preview.md#integration-candidate-awake-body-dispatch)
  records passing Web checks and the remaining macOS/ASan runner gap.
- After resumption: establish the native prerequisite, then assess an independent
  adapter contribution and its focused validation. No dependency proposal or
  additional qualification is being launched now.

## 3. Active force, target and environment work selection

Status: possible separate follow-up; needs an upstream applicability review.

- Inputs: `b42307e` and `835e999`. Restrict per-step traversal to relevant
  bodies while retaining a dense path when many bodies have work.
- Downstream `ae346aa` further separates persistent loads from one-shot work,
  selecting the smaller of load holders and native awake membership. The
  [bounded native comparison and memory tradeoff](physics-readiness.md#partial-inertia-and-dormant-persistent-loads)
  support a sleeping-load improvement, not an active-body or Web speedup.
  This version needs the native enumeration prerequisite in candidate 2.
- After resumption: check dependencies and overlap with upstream, then preserve
  persistent-force waking, kinematic targets, environment changes and lifecycle
  behavior in an isolated patch with focused coverage.
- Keep separate from callback dispatch: it is a different mechanism, and its
  isolated upstream benefit has not been established here.

## 4. Avoid unchanged mass-property assignments

Status: possible small, independent follow-up.

- Input: `55882c0`. Skip redundant assignments while preserving custom-mode
  reset/reapply behavior.
- Existing downstream native/Web diagnostics are recorded in
  [the benchmark record](https://github.com/waskosky/godot-box3d-embedded/blob/2f5e4dfec1ee7e03f344fe155861cd254bacfff5/docs/benchmarks.md); this targets repeated mass-setting calls, not
  general solver or whole-frame performance.
- After resumption: verify the issue still applies upstream, extract the minimal
  change with its reset regression and use existing evidence where applicable.
  Do not grow it into a general shape or mass-system rewrite.

## 5. Area detection and notification correctness

Status: implemented downstream on 2026-12-05; native and static Web qualification
passed. Ordinary Web template/browser/package qualification also passed.
Upstream extraction/submission remains deferred. See [implementation and validation](area-detection.md).

- Four small reproductions originally failed with the previous runtime and matched
  the expected contract with built-in Jolt: area masks wrongly inherit symmetric
  body collision filtering (including unwanted gravity), `monitorable` is ignored,
  enabling monitoring misses existing overlaps, and compound shape notifications
  collapse to one object event with hard-coded zero indices.
- Separate geometric overlaps, directed detection eligibility and delivered
  per-shape notifications. Preserve object-level first/last events, live edits,
  override-only areas and the existing deletion/transfer cleanup.
- Local evidence: `box3d-area-review.4M1xenwB/FINDINGS.txt`, common probe and
  backend result JSONs in the local temporary evidence directory. This is a
  candidate group, not a decision to combine all fixes into one PR.

## 6. Dormant sensor work and cached area environments

Status: conservative sensor demand gating and dirty environment caching implemented
downstream with candidate 5. Upstream work remains deferred; active native sensor
queries are not cached. See [scope and validation](area-detection.md).

- With 4,096 confirmed sleeping bodies, one native/headless process measured
  median ticks of 0.015 ms with the covering area's fixture disabled,
  3.65–3.99 ms with its fixture enabled but monitoring/monitorable/overrides off,
  and 4.80–4.95 ms with a constant damping override.
- Two reversed-order windows per mode, one requested worker, 300 samples per
  window on a shared host. This is not a Web result or a patch A/B; disabling
  the fixture changes query visibility and is only a cost control.
- Consider demand-gating unused sensor queries while retaining query visibility,
  visitor eligibility and override-only areas. Separately cache unchanged
  environment settings instead of reevaluating every overlapping sleeper.
- Preserve wake-time updates, point gravity, priority and live settings. Native
  sensor event flags affect both query and visitor roles; do not disable them
  indiscriminately. Evidence is in the same local review directory as candidate 5.

## Already covered or deliberately excluded

The [terrain and static-slot work](physics-readiness.md#godot-48-and-terrain-queries)
is downstream evidence only. Ray endpoint handling belongs to native Box3D;
the contact budget and exact local rotations are adapter changes. Static-slot
timings rely on downstream report reuse. Godot 4.8 host tooling and worker-main
qualification stay downstream. Applicability upstream has not been reviewed.

The [capsule ray, small-turn and compound-support work](physics-readiness.md#capsule-rays-small-turns-and-compound-supports)
is downstream only. The ray fix belongs to the native dependency. The direct
wake correction is independent of the static-slot timing result, which relies
on downstream contact reuse. Upstream applicability is unreviewed.

The [trigger and sleeping-contact follow-up](physics-readiness.md#rearming-triggers-and-refreshing-sleeping-contacts)
covers same-tick monitoring changes and live point fields for candidates 5–6.
The separate body-removal savings depend on downstream contact reuse. No
native sensor cache or upstream extraction is included.

The [sleeping support follow-up](physics-readiness.md#sleeping-supports-and-repeated-commands)
separates ineffective transient loads from repeated rotations. The contact
timings depend on downstream report caching. No upstream applicability review
or extraction while paused.

The downstream [animated platform corrections](physics-readiness.md#animated-platform-targets-and-stops)
cover independent velocity stops and bounded pose completion. The zero-write
savings depend on the downstream sleeping-report cache. Applicability to
upstream's target handling is unreviewed; no extraction while paused.

The downstream [terrain cast follow-up](physics-readiness.md#direct-terrain-casts-and-rim-contacts)
corrects initial mesh overlap, tilted capsule rim contacts and one-sided
hits at impact. The performance change depends on the earlier direct cast
refinement. Both have downstream evidence only; applicability is unreviewed.

The downstream [cast and wake fixes](physics-readiness.md#shape-casts-sleeping-fixtures-and-contact-edits)
cover missed direct casts, late rounded landings, live kinematic fixtures
and loss of support on exclusion. The four strengthened tests reproduced
failures on the old baseline. The separate contact refresh savings depend
on downstream sleeping-report reuse. Upstream applicability remains unchecked.

The downstream [kinematic and boundary corrections](physics-readiness.md#kinematic-motion-boundary-normals-and-local-edits)
are independent fixes for dormant character movement, damping of commanded
platforms and near-vertical plane normals. New assertions in the existing
tests reproduced each failure on the prior build. Local edit costs depend on
the downstream sleeping-report cache. No upstream applicability review or
extraction while paused.

The downstream [terrain query correction](physics-readiness.md#terrain-query-orientation-and-crowded-motion-work)
replaces arbitrary first-vertex side checks with native shape centers in
motion refinement and margin contacts. Existing regressions cover equivalent
rotations on mesh/heightmap floors, walls and ceilings, including backside
controls. Keep this separate from crowded collision collection/prefix
selection, which has its own bounded native A/B and temporary-memory tradeoff.
Both are implemented downstream; upstream applicability and overlap have
not been rechecked. No extraction or submission is authorized or underway.

The downstream [same-space correction](physics-readiness.md#same-space-assignments-and-scoped-kinematic-contact-refresh)
preserves body/area overlaps and gravity/damping on a no-op space assignment,
matching the built-in backends. Keep it separate from the measured kinematic
contact refresh change, which depends on downstream sleeping-report reuse.
Both are implemented downstream; upstream applicability and existing PR overlap
have not been rechecked. No PR preparation or publication is underway.

The later downstream [pin/shape/contact-work batch](physics-readiness.md#pin-rotation-live-shapes-and-dormant-contact-reports)
corrects unintended angular resistance in pin joints and missing wakes after
live collision-shape edits. Keep those as separate future correctness candidates;
the dormant contact work queue has its own native A/B and memory tradeoff.
Existing regressions and browser cases cover the changes. Upstream applicability
and existing PR overlap have not been rechecked; no extraction or submission is
being prepared while paused.

The downstream partial-inertia correction `ed6aec2` clears cross-axis terms
touching explicitly overridden axes while retaining the automatic submatrix.
Small positive overrides previously produced invalid inertia and suppressed
torque response. Existing regression and browser cases cover the correction;
see [behavior and qualification](physics-readiness.md#partial-inertia-and-dormant-persistent-loads).
Upstream applicability has not been reviewed and no PR is being prepared.

The downstream [CCD/query/lifecycle follow-up](ccd-and-query-corrections.md)
implements two possible adapter contributions: collision-exception query/teardown
correctness and inverted slider/hinge limit semantics. Sensor-only report-cache
invalidation is relevant only with the downstream cache. Native CCD sensor and
closest-point corrections live independently in the maintained engine fork.
These remain unextracted candidates; check upstream applicability and existing
work only after the user resumes PR work. No additional PR is being prepared.

The later [joint and live-edit evidence](physics-readiness.md#joint-exclusions-and-live-filter-edits)
extends collision exclusions to motion queries with active joints; contact
rediscovery and one-pass refiltering also require native changes. The
point-gravity no-op guard depends on the environment cache in candidate 6.
These are downstream results, not new upstream candidates ready to submit.

The downstream [surface/contact follow-up](surface-and-contact-runtime.md) now
implements three further confirmed gaps: replace-combine gravity composition,
static surface response and full friction-impulse reporting. Conservative sleeping
report reuse has a bounded native A/B. Keep these as separately reviewable future
candidate groups, with their native prerequisites and qualification limits;
extraction and upstream work remain paused. The earlier small persistent-load
sum/check tweak has no measured win on its own. The later awake-selection change
and its separate evidence are recorded under candidate 3.

- Contact-query hull reuse already has [PR #51](https://github.com/bearlikelion/godot-box3d/pull/51);
  it is not another submission candidate.
- Static embedding, host patches, custom templates and extended browser
  qualification remain downstream unless the maintainer requests them.
- Update this log when a candidate is selected, superseded or dropped. Do not
  expand it into an exhaustive inventory of every downstream commit.
