# CCD, query and lifecycle corrections

This development batch addresses six reproduced findings without changing solver
iterations, worker defaults or accuracy tolerances. It belongs to
`integration/next`, not a new release or a promotion to downstream `main`.
Upstream PR work remains paused.

## Corrections

- **CCD sensor crossings:** native CCD rejects missed candidates instead of
  consuming event slots, and removes the eight-hit cap. It appends real hits to
  the existing growable per-worker buffer, then clips only that body's additions
  against the final solid impact across all fixtures. Existing deterministic
  sensor sorting and deduplication remain unchanged.
- **Motion collision exceptions:** sweeps, overlap recovery and separation rays
  honor an exception stored on either endpoint. Requested exception lists remain
  one-sided. Ordinary direct-space queries and per-call motion exclusions keep
  their independent filters; character mask-vs-layer rules are unchanged.
- **Exception teardown:** incoming and outgoing exceptions are removed through
  existing joint endpoint links. No global scan of unrelated exception owners,
  retained empty-owner work set or new reverse index is needed. Detached bodies,
  opposite-direction entries and ordinary non-filter joints retain their lifecycle.
- **Inverted joint bounds:** `lower > upper` disables slider limits and hinge
  limits even when the hinge's requested limit flag is on. Getters retain the
  requested values; live edits, flag changes and rebuilds supply valid native
  bounds. Equal bounds still lock the joint.
- **Sensor-only contact invalidation:** area transforms, filters, fixtures and
  destruction do not discard rigid sleeping-contact snapshots. Body edits still
  invalidate them, including mixed shared-shape owners. Area overlap and gravity
  environment updates retain their existing paths. This is not sensor-query caching.
- **Rounded closest points:** native body queries include sphere/capsule radii
  when selecting the closest fixture. Targets inside a supported convex volume
  return unchanged with zero distance. The generic distance solver's perimeter
  witnesses and the existing unsupported non-convex body-query scope are unchanged.

Native fixes are in maintained fork commits
[`d1ed84e`](https://github.com/waskosky/box3d/commit/d1ed84e) and
[`a497d08`](https://github.com/waskosky/box3d/commit/a497d081387f94c7aa724016278c9d8c92bd65b9).
The submodule, dependency lock and port validator pin the latter immutable source.
CMake and SCons consume it directly, without adapter-side source overlays.

## Focused validation

Official Godot 4.7, Intel macOS Release, matching newly linked native/adapter
binary. Existing Release godot-cpp compiler configuration and bindings were
reused; all adapter translation units and the changed native archive were rebuilt.
The backend activation gate passed before the affected headless tests.

- Native `CCDResponseTest`: all **806** controls pass, including missed sensor
  candidates at every creation position, 24 real crossings, compound visitors,
  clipping before/behind a wall and one/four requested workers.
- Native `BodyQueryTest`: translated/rotated spheres, capsules and hulls, outside,
  surface, interior and center targets, plus competing rounded compound fixtures.
- The complete local native suite passes, including unchanged determinism goldens
  and recording checks.
- Adapter CCD sensor notifications, collision exceptions, per-call motion
  exclusions, separation rays, joint limits, contact-report caching, area lifecycle,
  environment caching and shared-shape lifecycle all pass. Tests cover exception
  removal, either-side deletion, detached ownership and reattachment, plus inverted,
  restored, locked and rebuilt joint limits.
- The combined smoke fixture's physics checks pass locally, including new CCD
  sensor and motion/limit contracts. Headless execution is not browser/render
  qualification; the render-frame fence still needs an actual browser.

Local candidate dylib SHA-256:
`525fdaf285bd0df390a7075eea84e9abac4ca16614567db67c09d727c5a4347a`.
Local probe scripts, exact JSON windows and logs are retained in
`box3d-review-fixes.wXK1BrZL` under the local temporary evidence directory.
Initial fixture setup omitted the copied tests directory; that setup error was
corrected. A boolean-only motion assertion also exposed a separate existing API
limitation: although Godot permits omitting `PhysicsTestMotionResult3D`, this
adapter currently rejects the null output. The batch's tests explicitly supply
results; optional-output handling remains a small follow-up, not a fixed behavior.
The first wall control also admitted sensor/sensor overlaps; explicit pair layers
now isolate the intended bullet/sensor and bullet/wall pairs. The directory and
wall setup errors were test-development failures; the optional-output restriction
is an engine issue retained above. None of those failed runs count as validation.

## Bounded performance comparison

One launch per build and diagnostic, in after/before order, with two reversed
windows per mode. Same executable, worker request, scripts and body/shape counts;
no local compilation overlapped measurement. Shared host, not an isolated lab.
Before is runtime `ac3d778` / native `7628cad`; after is this batch.

| Diagnostic | Before | After |
|---|---:|---:|
| Free 4,096 unrelated bodies; 4,096 live exception owners | 345.3–404.8 ms | 2.44–4.03 ms |
| Same teardown after target deletion leaves lists empty | 366.8–400.6 ms | 1.90–2.73 ms |
| Distant moving area; 4,096 sleepers, four reported points each | 2.534–2.702 ms/tick | 0.097–0.136 ms/tick |

Teardown cells are total batch times; area cells are window medians from 300
whole-tick samples after 30 warmup ticks. Every reporting window retains all
4,096 sleepers and 16,384 contact points. Stationary reporting controls are
0.080–0.085 ms before and 0.104–0.108 ms after; reporting-off moving controls
are 0.027–0.028 ms before and 0.025–0.036 ms after. Shared-host variation does
not establish a smaller control change as harmless noise or a regression.

These results demonstrate the two isolated bottlenecks, not a general FPS,
solver-only, Web or device improvement. No total-memory saving is claimed.
CCD hit storage grows with real candidates, reuses retained worker capacity and
adds a four-byte fraction per buffered hit; byte accounting already includes it.
Exception cleanup removes the global owner set but uses a temporary local
snapshot of incident filter links during deletion. Fair total RAM comparisons
still require matched builds, scene counts, contacts and sleep distributions.

## Qualification

Frozen adapter runtime: `1954fe2a4de57e10d6d7694d29ffc19b46f765af`.
One settled source candidate receives native/platform/sanitizer CI, ordinary
Web smoke/package checks and a **newly linked** static Debug/Release host with
actual Chromium/Firefox physics and cleanup checks. The previous `ac3d778`
artifacts cannot qualify these new runtime changes. Device and visual testing
remain deferred; no consumer deployment is included.

- [Maintained native fork qualification](https://github.com/waskosky/box3d/actions/runs/47645016955): passed, including sanitizers, optimized, double-precision, scalar ARM64 and Emscripten jobs.
- [Adapter native/platform/sanitizers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47645282399): passed.
- [Ordinary Web smoke/package](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47645282390): passed.
- [Fresh static Debug/Release, both browsers and cleanup](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47645282689): passed.

These results qualify `1954fe2` with native `a497d08`, not the subsequent
[native upstream API integration](native-upstream-migration.md). Older templates
are not fixed, and newer native source is not automatically adapter-qualified.
