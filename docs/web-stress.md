# Desktop Web workload

The ordinary Web smoke remains the quick correctness gate. The same export also
contains an opt-in, bounded workload at `?box3d_stress=representative` or
`?box3d_stress=stress`:

| Profile | Characters | Rigid boxes | Shared heightmap grid |
| --- | ---: | ---: | ---: |
| representative | 16 | 128 | 65 × 65 |
| stress | 32 | 512 | 129 × 129 |

Each profile creates two terrain owners, including a transformed attachment,
walks characters, periodically wakes rigid bodies, then frees the complete world.
Six ten-second active periods exercise repeated construction and cleanup. GPU
buffer readback creates actual trimesh collision before the workload starts;
this also checks a worker-main host's context patch. Non-finite poses and bodies
crossing terrain fail the physics result.

After exporting the smoke project with matching artifacts, run:

```sh
python3 scripts/run_web_stress.py --dir build/web-smoke --headed \
  --output build/web-stress/representative.json
python3 scripts/run_web_stress.py --dir build/web-smoke --headed --profile stress \
  --output build/web-stress/stress.json
```

For a cache-warm comparison, add `--warmup`. The runner first requires all ordinary smoke checks, including the submitted result frame, to pass in the same browser context, then opens the unchanged workload. `warmup_seconds_to_result_frame` includes that fence, not just console physics PASS. Without that flag, each run uses a fresh browser context; this does not flush the operating system's disk cache.

To compare physics workers, export the same static Release template separately with
`scripts/export_web_smoke.py --workers 1`, `2`, `4` or `8`, then run the same
workload on each export. Add `--probe-input` to move a synthetic pointer while
physics is active: `synthetic_pointer_dispatch_ms` measures the browser event
timestamp to its page listener, not physical input-to-display latency. Report
this separately from page timer gaps, character query time and the physics
monitor. Keep browser, renderer and fixture hashes fixed and repeat before
choosing a worker count for a particular device.

For a controlled software-rendered comparison in the manual
[static workflow](static-embedding.md), leave `run_workload` enabled and set
`compare_workers=true`. The usual eight-worker request runs first, then four
and one, sequentially on the same runner with byte-identical Release Wasm.
The `workload-BROWSER.json` and `workload-BROWSER-{4,1}.json` reports include
each export manifest. This comparison is off by default.

Export equivalent candidates with `scripts/export_web_smoke.py --profile static|extension --template /path/to/template.zip --output /new/export/directory`. Its optional `--workers N` changes only the copied project's requested Box3D worker count. The ordinary extension clamps that request to one worker. Compare static hosts with one worker first to distinguish worker-main execution from additional physics workers, then measure the intended worker setting. Export manifests retain the template/application hashes and unchanged fixture hashes.

Reports include asset transfer timing, first observed active workload, host load averages, and 20 ms browser-page timer gaps during startup and active physics. Timer gaps measure page scheduling responsiveness, not input-to-display latency; asset durations do not isolate Wasm compilation time. Cold/warm labels refer to the browser context and explicit warm-up, not a freshly rebooted device. Keep these limits with comparisons.

Install Playwright and its chosen browser first, as for `run_web_smoke.py`.
`--browser firefox` and `--browser webkit` use the same workload. A custom static
host must export the same scene with its matching embedded physics commit and
all required host patches, without the addon side module.

The report retains per-cycle real frame-gap and character-query p50/p95/p99,
terrain/world construction time, Godot object/resource counts, observable Wasm
capacity and browser JS heap samples, browser/OS identity and two screenshots.
Frame gaps use a monotonic clock rather than Godot's overload-clamped delta.
The cached engine physics-time monitor is retained separately; it is not a
timestamped per-step Box3D profiler.
The runner requires stable node/resource counts after first-cycle warm-up. Inspect
both screenshots. Keep generated reports and captures outside version control.

Record the exact source, artifact hashes, compiler and host state with results.
Compare otherwise identical candidates on an idle host. First-cycle startup and
warm-up remain visible. Wasm capacity is retained allocator capacity, not live
allocation: growth alone does not establish a leak, and a plateau cannot prove
the absence of one. Browser JS heap does not include all native/GPU memory.
An unavailable release-build memory/timing monitor is not a measured zero cost.

The result's `ok` covers bounded physics and cleanup only. Hardware timing is
eligible only for a headed browser with an identified hardware renderer. A masked
Firefox renderer such as "Radeon R9 200 Series, or similar" is not a device GPU
identity and is excluded even when the browser is headed. Choose
the target's frame/startup/memory budget before comparing performance; there is
no universal FPS assertion. This desktop workload does not establish physical
phone, multiplayer, whole-game or arbitrary large-terrain acceptance.
