# Callback userdata cleanup

Integration callbacks may unregister themselves and release their userdata.
If that userdata is a RefCounted object, releasing the dispatcher's final local
reference can run script cleanup. That cleanup can move or remove the body.

Previously, Box3D checked the body's RID and space before those local references
were released. It could then issue a state-sync callback from the body's old
space. Dispatch now finishes argument/userdata cleanup before the existing
RID/space check. The copied Callable keeps its original lifetime; sync-only
bodies get no extra lookup. Callback arguments, sleeping policy, worker defaults
and solver settings are unchanged.

The [native regression](../test_project/tests/body_callback_userdata_lifetime_test.gd)
unregisters integration userdata whose cleanup moves the body into an inactive
space. It requires integration, then cleanup, with no old-space sync. The same
case runs inside the existing browser smoke window, where
`Callback userdata cleanup: PASS` is now required.

## Transfers between active spaces

On `integration/next`, all active spaces snapshot body callback membership
before the first callback runs. A body moving during dispatch cannot integrate
again in a later space that tick. The old space still checks ownership before
sync. Freeing the dispatching space defers destruction until the current call
returns and skips the remaining callbacks. This does not defer ordinary body
removal or require per-body frame counters.

## Qualified development builds

The immutable Web build source is
[`5b20760`](https://github.com/waskosky/godot-box3d-embedded/commit/5b20760a0c9f32427af3306d6c7cb2ec723184f2).
Its tracked source tree exactly matches the independent native-fix commit
[`f0f28b4`](https://github.com/waskosky/godot-box3d-embedded/commit/f0f28b46757de49c6fb5fa0b42947820ab624453).
Both retain the pinned waskosky/box3d engine dependency.

- [Native binaries and checks](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47078291477):
  Linux, Windows, macOS, minimum-version, AddressSanitizer and UBSan checks passed.
  The standard runs passed 56 physics tests and 774 native CCD controls.
- [Ordinary Web bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47081432515):
  download `godot-box3d-web-release`. Release Chromium CI passed; a matching
  local Release export also passed all 21 required checks in headed Chromium
  and Firefox.
- [Static worker-main bundle](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47080536124):
  download `godot-box3d-embedded-static-web`. Freshly linked Release and Debug
  hosts passed all 21 required checks in Chromium and Firefox. Both Release
  sustained workloads passed their physics and stable-cleanup checks.

Keep each archive, checksum and build manifest together. Use matching native
and Web artifacts; existing published previews were not replaced by these
development builds. Physical devices, visual acceptance and application
performance budgets remain separate qualification gates.

Two callback-allocation experiments were not retained because their browser
results did not justify a general performance claim. This correction preserves
the existing `callv` path; it is a lifecycle fix, not a claimed speedup.

## Sleep eligibility

The advancing body-lifecycle correction also gates the direct force-integration
callback, not just state sync, on awake bodies or a pending final body event.
Previously a settled sleeper still ran its direct integration callback every
tick; a callback calling `state.integrate_forces()` could even wake it again.
This concerns `body_set_force_integration_callback`, not a claim that every
ordinary `RigidBody3D._integrate_forces()` was running while asleep.

Native move/sleep events request a final notification when either callback is
registered. Pending work is consumed before dispatch, including force-only
subscriptions. Integration still precedes sync, including when integration puts
the body to sleep. Stationary awake bodies retain their callbacks. The existing
RID/space check still happens after argument/userdata cleanup, so transfer or
deletion cannot cause stale old-space sync.

The [sleep regression](../test_project/tests/body_callback_sleep_test.gd) covers
both callbacks separately and together, final notifications, explicit waking,
unregistration and mutation. The browser smoke requires
`Direct callback sleep eligibility: PASS`. This removes unnecessary calls and
their script/allocation work; no whole-frame performance percentage is claimed.
Use matching new builds, not the historical bundles linked above, to test it.

## Awake-only dispatch

The advancing callback dispatcher snapshots the native world's current awake
body IDs plus an intrusive queue of pending final notifications. A settled
sleeper with no pending event is not visited on the sleep-heavy path. If there
are fewer subscribers than awake native bodies, dispatch instead uses the
existing direct subscriber snapshot, avoiding an extra native pass. Work is
bounded by the smaller population plus pending events, rather than always
visiting every subscriber. The native enumeration is
allocation-free and does not change physics; the adapter reuses its ID buffer.

Using the current awake set is deliberate: an impulse, joint change or other
API call can wake bodies after the previous step. Move events alone would miss
those bodies at the next flush. Stationary awake bodies still receive callbacks.
Move events also retain final notifications for bodies put to sleep between
step and flush. Pending membership is removed on unsubscription, transfer or
deletion. Dispatch snapshots RIDs and retains the existing re-resolution and
userdata-cleanup checks before state sync.

Space destruction also detaches queue links directly: bodies/RIDs may outlive
their space, and this path does not go through server-side unregistration. The
dedicated space-teardown regression destroys a space with pending notifications,
then reattaches a surviving body. The browser sleep contract exercises teardown
with surviving body RIDs as well.

The sleep regression and browser contract now also check an idle-phase wake
before the next flush. The native fork tests bounded enumeration, awake versus
sleeping/static/disabled membership, API wake/sleep changes, destruction and ID
recycling. Matching new artifacts are required; preview 8 binaries are unchanged.
The [integration qualification record](web-preview.md#integration-candidate-awake-body-dispatch)
links those artifacts and records the remaining macOS/ASan runner gap.
