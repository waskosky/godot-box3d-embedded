---
title: Web preview qualification
---

# Web preview qualification

## Web preview 9

[Download preview 9 for Godot 4.8](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.9) ·
[Checksums](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/SHA256SUMS) ·
[Receipts](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/QUALIFICATION.json) ·
[Evidence](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-embedded-qualification.zip)

The preview uses the **main** row below, not `integration/next`. The native
pin is [`e248625`](https://github.com/waskosky/box3d/commit/e2486251d63005a0dda84a49170d4dc773d9acf7).
The [axis-lock comparison](benchmarks.md#preview-9-axis-lock-comparison)
found higher costs with many active partial locks on the newer API.
[Migration notes](behavior-differences.md#upgrading-to-preview-9) and
[terrain setup](heightmap-geometry.md#place-a-shared-tile-without-building-a-second-mesh)
describe changes and limits.

- Linux and Windows use `72a2bb8`; the Web binaries and templates use
  `dbb2f7a`. The replays ran the stricter context-loss check at `b3c1394`
  with those same binaries. The public ZIPs refresh documentation, retain
  the original Web build manifests and record the refresh separately.
- [Ordinary Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49672658273/job/153000662904)
  passed all 32 checks in Chromium and Firefox. [Embedded Debug and Release](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49672606905)
  passed all 32 checks in both browsers. Each embedded Release cleanup
  returned to 7 nodes and 4 resources for six cycles. Object counts
  stabilized at 1,339. The exported Wasm files match the packaged inputs.
- The [desktop workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220645)
  passed on Linux and Windows, including the separate Linux 4.3 and
  UBSan runs. Its original macOS ARM jobs were cancelled before testing.
  A **local Intel macOS AddressSanitizer** build at `b3c1394` passed all
  69 headless tests and 806 native CCD controls. The adapter and Box3D
  were instrumented, not the Godot editor. Leak detection was off.
  No instrumented library is distributed.
- The universal Mac addon was built locally at `b3c1394` with Apple Clang 17
  and SCons 4.8.1 (`platform=macos arch=universal target=template_release
  macos_deployment_target=11.0`). The shipped binary passed 69/69 tests
  on Intel. The ARM64 slice is compile/link checked only.

These are experimental desktop results on Linux software GL (Chromium
159.0.8154.6, Firefox 159.0, Playwright 1.65.2), not visual certification
or a startup, memory or frame budget. [Local macOS Firefox](web-capture-diagnosis.md#godot-48-local-firefox-control),
WebKit/Safari, physical phones and background/resume remain unqualified.
For Godot 4.7 use the complete [preview 8](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.8)
set. Earlier snapshots and their original limitations are preserved below.

## Godot 4.8 and terrain queries

Development snapshots, not a tagged release. [Godot 4.8 stable](https://godotengine.org/download/archive/4.8-stable/)
(`6b1d9928d`), Emscripten 6.0.12, SCons 4.8.1, single precision.
See [what changed and local timings](physics-readiness.md#godot-48-and-terrain-queries).
The combined scene now includes an exact front-face endpoint on a mesh.

| Web revision / native pin | Desktop build | Ordinary Release | Embedded Debug and Release |
| --- | --- | --- | --- |
| [`main` dbb2f7a](https://github.com/waskosky/godot-box3d-embedded/commit/dbb2f7ae3ec9a53f06709717e1e198e0296df97c) / `e248625` | [72a2bb8](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220645) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49651196506) | [Chromium + Firefox](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49651196614) |
| [`integration/next` 12c78e5](https://github.com/waskosky/godot-box3d-embedded/commit/12c78e561a0c2056f67a295569042ceb76ff8df8) / `3acc5f6` | [8ef3590](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220681) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49651196516) | [Chromium + Firefox](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49651196446) |

Stay within one row. The CI archives predate this documentation update:
use the current [Web quick start](../WEB_QUICKSTART.md) and [static guide](static-embedding.md)
instead of the 4.7 notes inside them. Their `dependencies.lock` and
`BUILD_MANIFEST.json` identify the 4.8 toolchain.

The Web commits add the Python zstandard fallback
needed by the 4.8 generator on Python 3.10–3.13, its cache key, validation
and receipt. The corresponding desktop revisions have identical adapter,
native pin, bindings, test scenes and desktop build inputs.
For exact-commit rebuilds or expired artifacts use the [desktop](building.md),
[ordinary](../WEB_QUICKSTART.md#build-the-web-bundle-from-source) or
[embedded](static-embedding.md#build-both-templates) build instructions.

On Intel macOS both native suites passed, as did 806/806 CCD controls,
the combined scene's 31 non-render checks and 12 focused Godot 4.8 checks
on main (13 on integration including axis locks). The same main desktop
library also passed the 31 non-render checks in Godot 4.7. This does not
qualify mixing Web editor/template versions. On Linux, 4.8, 4.3 and
UBSan passed 69 tests per job on main and 70 on integration, plus 806/806
CCD controls each. Windows 4.8 passed the same counts on each branch.
Both Linux sanitizer builds linked successfully.
GitHub did not assign macOS ARM runners to the universal build or runtime
ASan jobs, including one capacity retry per branch
([main build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220645/job/152931708618),
[ASan](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220645/job/152931707626);
[integration build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220681/job/152932563809),
[ASan](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220681/job/152932562895)).
Those jobs are unverified; [build the desktop library locally](building.md)
for macOS. The new macOS editor archives are architecture-specific;
the workflow still builds a universal extension.

An independent ordinary Web check used the official 4.8 template pack
(SHA-256 `b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78`).
Both Debug and Release on both branches passed 32/32 checks in local
Chromium 153.0.8010.12 with Playwright 1.65.2, no browser errors. The engine,
engine side module and Box3D Wasm files matched their inputs. Main used the
[first successful extension build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49650220447);
both modules were byte-identical to the rebuild after fixing zstandard.

Ordinary CI exported the **source-built** 4.8 templates. Both Release
runs passed 32/32 checks in Chromium 159.0.8154.6 (Playwright 1.65.2),
without browser errors. Verified both archive checksums, source revisions,
native pins, lockfiles and five payloads per bundle. Local Firefox lost
WebGL with both ordinary templates and the no-addon control; see
[the capture notes](web-capture-diagnosis.md#godot-48-local-firefox-control).

Static worker-main Debug and Release passed 32/32 on **both** branches
in Chromium 159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, software
GL, no browser errors). Both Firefox Release captures show the scene.
Verified archive checksums, commits, native pins, lockfiles, six payloads,
nine build inputs and the exported scene scripts. Each export had one
Wasm file matching the template for that profile.

In both browsers, integration Release went from 445 loaded nodes back
to 7 nodes and 4 resources after each of six cycles. Objects went from
1,334 at startup to 1,339 on first cleanup and stayed there. These are
object counts, not a memory or device performance measurement.

The original runs predate the WebGL context-loss check. The
[integration replay](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49659977253)
used the new runner (`409f369`) on the unchanged `12c78e5` static archive.
Both profiles passed 32/32 in each browser, with the same Release cleanup
counts and no context loss reported. The replay manifest links both
revisions and the archive hash. This stricter replay covered integration only.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `df4047cfb9ece13f1725c4873bef5be5a65024a9151110f5f5f93f1ca498a563` | `7767336bc532f33ca05eee7c43e918cb1d575cf00d303d40265f0a2aa55c5450` |
| `integration/next` | `7b15c83e8e92b024d8a65b1ba2367902f98fae75ee1cae051b6653d1b1cbb59b` | `ed1b7c5ebfcbbb3fe43d67a2bfc1b548359da31e85a744c62fe1aa8eff1de93b` |

## Capsule rays, small turns and compound supports

[Reproductions and local measurements](physics-readiness.md#capsule-rays-small-turns-and-compound-supports).
Development snapshots, not releases. A nearly axial ray has to hit the
capsule side before the box behind it in the combined scene.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` 9f8e35d](https://github.com/waskosky/godot-box3d-embedded/commit/9f8e35dc72c959b004cfa5770564364942f07ab3) / `add9db3` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651649) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651596) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651728) |
| [`integration/next` a96b4f8](https://github.com/waskosky/godot-box3d-embedded/commit/a96b4f8ee55d4855ffc7aa6fa89acb9a06c04c58) / `9926366` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651923) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651815) | [Both browsers and workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591650859) |

Intel macOS, Godot 4.7: both native Box3D suites passed, as did 806/806 CCD
controls per branch. The focused headless checks passed (9 on main, 10 on
integration, including activation). Both combined scenes passed 31/31
non-render checks.

Linux (Godot 4.3 and 4.7), Windows (4.7) and Linux UBSan each passed the
full suite on both branches: 69 tests on main, 70 on integration, plus
806/806 CCD controls in every job. The [integration macOS ASan job](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651923/job/152722776180)
passed all 70 tests and CCD controls on retry.
Hosted macOS arm64 capacity prevented the [main universal](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651649/job/152723658127),
[integration universal](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651923/job/152722777463)
and [main ASan](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49591651649/job/152723657140)
jobs from starting, including one capacity retry. Those results are unverified.

Ordinary Web Release passed 32/32 on both branches in Chromium 159.0.8154.6
(Playwright 1.65.2) with no browser errors. Verified each archive checksum,
source, native pin, lockfile and all five payloads.

Fresh static worker-main Debug and Release passed 32/32 in both Chromium
159.0.8154.6 and Firefox 159.0 on each branch (Playwright 1.65.2, software
GL, no browser errors). Verified the static archive checksums, commits, native
pins, lockfiles, six payloads, nine build inputs and three scene scripts.
Each export's Wasm matched the corresponding template. The static runs
link the build and export manifests with the browser reports.

In both browsers integration Release cleaned up from 445 nodes to 7 nodes
and 4 resources in each of six cycles. Object counts rose from 1,334 at
startup to 1,339 after the first cleanup and stayed there. These counts
do not measure Wasm memory, visual quality or physical-device performance.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `7e42f7b4389d1f9baed832c895c0ea521411e4319c1fa4e126fdf71190334717` | `04035303de078fe9a515b7d7b57e8b9129d9032a480d3893543479be5123e0b8` |
| `integration/next` | `1756c808a22f3bf5d8f53b59d0b6b88ef679f67fb2a69a2d50ce7affe416ba76` | `daf9d8a150881a5ebf5ae168bf97dd72a15dd26a6101bd5408dc3c63f92c06a7` |

## Rearming triggers and refreshing sleeping contacts

[Behavior and native measurements](physics-readiness.md#rearming-triggers-and-refreshing-sleeping-contacts).
Development snapshots, not releases. The combined scene re-enables monitoring
before restoring an area's mask. Both shape pairs must be reported exactly
once, and disabling each shape must still produce the corresponding exit.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` a3da5ef](https://github.com/waskosky/godot-box3d-embedded/commit/a3da5ef0037fb82744735c95f5c91160aac20eea) / `76a45f1` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584705291) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584705604) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584707170) |
| [`integration/next` 021c21a](https://github.com/waskosky/godot-box3d-embedded/commit/021c21ad237bb108138634b5bfb057045edb0255) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584702592) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584702425) | [Both browsers and workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584705480) |

On Intel macOS, both branches passed 12 distinct focused Godot 4.7 checks
including backend activation and all 31 non-render checks in the combined
scene. Linux 4.7 and UBSan each passed 69 tests on main and 70 on
integration, plus 806/806 native CCD checks per job. Windows 4.7 also
passed on integration. Godot 4.3 passed the full suites and CCD checks
on hosted Linux for main and local Intel macOS for integration. The
[integration Linux 4.3 job](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49584702592/job/152685362285)
stopped before compilation on an HTTP 403 from a package repository.
Windows on main and both hosted macOS and ASan runs were outstanding
at this checkpoint; see the linked jobs for updates.

Ordinary Release passed 32/32 in Chromium 159.0.8154.6 on both branches.
Fresh static worker-main Debug and Release each passed 32/32 in that
Chromium and Firefox 159.0 (Playwright 1.65.2, software GL), with no
browser errors. In both browsers, integration Release returned from 445
nodes to 7 nodes and 4 resources after each of six workload cycles. Object
counts held at 1,339 after cleanup (1,334 initially). This is not a Wasm
memory or physical-device performance measurement.

Verified each source commit, native pin, lockfile, five ordinary payloads,
six static payloads, nine host inputs and three smoke scripts. Exported
Wasm hashes matched the templates. The linked static runs include build
and export receipts alongside browser reports.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `22d979546692d6945730d2c0c1d6773e6e224f5e6d4b279be3b9acc91eeeb70d` | `f39be254ed82f5b66ff9dd71ecedec8ee43a73c306293bb14d8be4bf4f2b7147` |
| `integration/next` | `d6b450bdc334109d1761608cf30f25233e9a1bc53d366311eb759100611eed18` | `e12c51bbd614077916bd72415108b793ea4a3b772982c0831f8f488681c1b625` |

## Sleeping supports and repeated commands

[Behavior and native timings](physics-readiness.md#sleeping-supports-and-repeated-commands).
Development snapshots, not releases. The combined scene repeats a settled
quarter turn and checks that a force and impulse on a kinematic floor leave
its rider asleep until the floor moves.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` f633a37](https://github.com/waskosky/godot-box3d-embedded/commit/f633a37b3275a93a2e27111a3f2d6f40ff3ec2a7) / `76a45f1` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49578282129) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49578281924) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49578295938) |
| [`integration/next` d6a96c0](https://github.com/waskosky/godot-box3d-embedded/commit/d6a96c07fcdfab62d361f5a1629fea111f31694a) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49578282688) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49578282640) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49578295639) |

On Intel macOS with Godot 4.7, eight focused checks passed on main and
nine on integration (including backend activation). Both passed all 31
non-render checks in the combined scene. Linux and Windows 4.7, minimum
version 4.3 and UBSan each passed 69 tests on main and 70 on integration,
plus 806/806 native CCD checks per job. The hosted macOS builds and ASan
runs were queued at this checkpoint; see the linked jobs for updates.

On both branches, ordinary Release passed 32/32 in Chromium 159.0.8154.6.
Fresh static worker-main Debug and Release each passed 32/32 in the same
Chromium and Firefox 159.0 (Playwright 1.65.2, software GL), with no browser
errors. In both browsers, integration Release went from 445 nodes back to
7 nodes and 4 resources after each of six workload cycles. Object counts
held at 1,339 after cleanup (1,334 initially). These counts do not measure
Wasm memory or physical-device performance.

Verified each source commit, native pin, lockfile, five ordinary payloads,
six static payloads, nine host inputs and three smoke scripts. Exported
Wasm hashes matched the templates. The linked static runs include build
and export receipts alongside browser reports.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `679889347881151d160778e6e27776bd3b6eb946ae438de6da0c208b9ce1a0fa` | `29dbd7d64ccbfee255233d56e8f1be564c00103a385268ec2837476d54c0b7d5` |
| `integration/next` | `a7ac406d286d180a2649767db4fe177aecd4bf7abab9f410cf4bfc9df296aa2a` | `5c9fc153a08f7b63c2eca83caee9e1a32c3f189d4917b0687a2eb0ca0f6faf8c` |

## Animated platform targets and stops

[Behavior and native timings](physics-readiness.md#animated-platform-targets-and-stops).
These are development snapshots, not releases. The combined scene writes
zero angular velocity on the linear stop tick, then requests a 90° turn
once. It checks the final orientation, stationary platform and grounded rider.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` 0072b19](https://github.com/waskosky/godot-box3d-embedded/commit/0072b19da83bf5b390592f8cf569443eef9b2c77) / `76a45f1` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49555704149) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49555704099) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49555720645) |
| [`integration/next` af9e26f](https://github.com/waskosky/godot-box3d-embedded/commit/af9e26f8376185c47ad17b5c895671b481c1266c) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49555703749) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49555703826) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49555720559) |

On Intel macOS, Godot 4.7 passed five focused checks on main and six on
integration (including backend activation), plus all 31 non-render smoke
checks on each. The rider stayed grounded for all 180 sampled frames.
Ordinary Release passed 32/32 in Chromium 159.0.8154.6 on both branches.
Fresh static worker-main Debug and Release each passed 32/32 in the same
Chromium and Firefox 159.0 (Playwright 1.65.2, software GL), with no browser
errors. In both browsers, integration Release returned from 445 to 7 nodes
and 4 resources after each of six workload cycles. Objects stabilized at
1,339 (1,334 initially). These counts are not Wasm memory or device results.

Linux 4.7, minimum-version 4.3 and UBSan each passed 69 tests on main and
70 on integration, plus 806/806 native CCD checks per job. Integration also
passed Windows. Main's Windows and both hosted macOS builds and ASan runs
were still outstanding at this checkpoint; see the linked jobs for updates.

Verified each source commit, native pin, lockfile, five ordinary payloads,
six static payloads, nine host inputs and three smoke scripts. Exported
Wasm hashes matched the templates. The linked static runs retain build and
export receipts with the browser reports.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `6fe92602dead8cdb60deb663b610def0a7f91de2908a282c8be9fc5084974be3` | `9d8cfe3242d7de167657d70b03133bbc2e2f5f1642c9d9cb70eaaff9bf9f1e3f` |
| `integration/next` | `ee64c8abc0ea6984d3fb381e93d21ba0209182af2f7badf064298999c10280e2` | `bc64588f84bb7cd537cd98c2b84f9e3290627fc03829075a19e4137bc5f5b8fb` |

## Continuous area overlaps during shape edits

[Behavior and native timings](physics-readiness.md#continuous-area-overlaps-during-shape-edits).
Development snapshots, not releases. The combined scene moves a local
area shape twice, checking the original pairs and the resulting upward
velocity, not just the reported gravity. Main's compatible native pin
[refreshes shape centers](https://github.com/waskosky/box3d/commit/76a45f1947e536d669ef1291895cb4be0b1253e2)
on geometry edits. Integration already had that fix.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` ad825b6](https://github.com/waskosky/godot-box3d-embedded/commit/ad825b62c2c23c01b58a3fbd4f11ebc8feb25585) / `76a45f1` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49508264515) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49508264457) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49508266852) |
| [`integration/next` 54591c5](https://github.com/waskosky/godot-box3d-embedded/commit/54591c5336b2744af188516de5f396beda709348) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49508264656) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49508264566) | [Both browsers and workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49508266664) |

On Intel macOS with Godot 4.7, both branches passed 12 focused tests
including backend activation and all 31 non-render smoke checks. On the
compatible pin, the native shape tests (including an off-center sphere
under wind) and all 806 native CCD controls passed.
Hosted Linux, Windows, Godot 4.3 compatibility and UBSan each passed
69 tests on main and 70 on integration, plus 806/806 native CCD controls
per job. Both sanitizer builds passed. A separate Intel macOS main build passed
five selected checks and a convex replacement/recreation probe under
AddressSanitizer (native engine and adapter instrumented, leak checks off).
GitHub could not assign hosted macOS runners for main's universal build
or either branch's ASan job, including one retry. These jobs never ran.
Integration's universal macOS job was still running at this checkpoint.

Ordinary Release passed 32/32 in Chromium 159.0.8154.6. Fresh static
worker-main Debug and Release each passed 32/32 in that Chromium and
Firefox 159.0 (Playwright 1.65.2, software GL for static). No browser errors.
In both browsers, the integration Release workload returned from 445 to 7
nodes with 4 resources on each of six cycles. Objects stayed at 1,339 after
the first cleanup (1,334 initially). This is not a Wasm memory measurement
or physical-device validation.

Verified each branch's source commit, native pin, lockfile, five ordinary
payloads, six static payloads, nine host inputs and three smoke scripts.
Each exported Wasm matched its template, without a side module. The linked
static runs include the build and export receipts with the browser results.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `523ae7e1f3ec2786f791a3eb46f2bd422199018e3d2dce3a795d642fc9fce3b0` | `ff09d13d7377d45fc5206215037d45ee8eaf8e39bdbba3542f24c2bf6d0d5f98` |
| `integration/next` | `86021ba90a8f4462abfab505d1f129dec86addfb9ac483596e5ecd071f6d4a09` | `bfe96a5e0fa4113bb806f10b77086d48fec26a373f0da562f10c6d29915d70b6` |

## Sleeping contacts and live fixture edits

[Behavior, controls and native timings](physics-readiness.md#sleeping-contacts-and-live-fixture-edits).
These are development snapshots. The combined scene verifies that changing
the center of a sleeping rigid body wakes it and its reported contact points
agree with the support's points.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` 3a83fa5](https://github.com/waskosky/godot-box3d-embedded/commit/3a83fa5d7f6bdca14bbc62da240b628f8ee50cc5) / `c10c0ac` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49503425190) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49503425333) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49503428172) |
| [`integration/next` a2694e7](https://github.com/waskosky/godot-box3d-embedded/commit/a2694e7dc2728c97f312591397cdddbdb8c6869c) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49503424937) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49503425080) | [Both browsers and workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49503426739) |

On Intel macOS with Godot 4.7, 11 focused tests on main and 12 on integration
passed, including backend activation. Both passed 31 non-render smoke checks.
Hosted Linux, Godot 4.3 compatibility and UBSan passed 69 tests on main
and 70 on integration, plus 806/806 native CCD controls per job. Main
ASan passed the same 69 tests and CCD controls. Both sanitizer builds
passed. Integration Windows passed 70 tests and all 806 CCD controls.
At this checkpoint main Windows and macOS were running; integration
macOS and ASan were queued. See the linked jobs for final platform status.

Ordinary Release passed 32/32 in Chromium 159.0.8154.6. Fresh static
worker-main Debug and Release each passed 32/32 in that Chromium and
Firefox 159.0 (Playwright 1.65.2, software GL for static). No browser errors.
In both browsers, all six integration Release workload cycles returned
from 445 to 7 nodes with 4 resources. Objects stayed at 1,339 after the
first cleanup (1,334 initially). These counts do not measure Wasm memory
or physical-device performance.

Verified each branch's source commit, native pin, lockfile, five ordinary
payloads, six static payloads, nine host inputs and three smoke scripts.
Each exported Wasm matched its template, without a side module. The linked
static runs include the build and export receipts with the browser results.

| Branch | Ordinary archive SHA-256 | Static archive SHA-256 |
| --- | --- | --- |
| `main` | `fbe1a1a0fe1f8c9d52bdf0585d2bdf1b685570546918874caea7da0f743de752` | `5acac63680e34b8c775f8033acd7891e25dfb8ac72a10e149d8291080c5bb036` |
| `integration/next` | `b96a980fddadda2f182cad4acbb5ee338bf59388bea386920804514a9f5cecdd` | `e69e4ed373a5b5c5767032180bd2e848b78eceab6512e84e8ea5c85670ea206f` |

## Simultaneous contacts and late terrain hits

[Behavior, controls and native query timings](physics-readiness.md#simultaneous-contacts-and-late-terrain-hits).
Development snapshots, not releases. The combined scene checks that a
capsule reports both blocking normals from one rotated concave shape.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` ffe5589](https://github.com/waskosky/godot-box3d-embedded/commit/ffe55893aa30145e735ca0e86e2e13dc58b83eab) / `c10c0ac` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49475474756) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49475474733) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49475475871) |
| [`integration/next` 41b4c84](https://github.com/waskosky/godot-box3d-embedded/commit/41b4c845b49733fc1ff96764e58c70df80b2f6ae) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49475474954) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49475474987) | [Both browsers and workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49475475919) |

Intel macOS / Godot 4.7 passed nine selected tests including backend
activation, plus all 31 non-render smoke checks on each branch.
Linux, minimum Godot 4.3 and UBSan passed 69 tests on main and 70 on
integration, plus 806/806 native CCD controls per job. Integration Windows
and ASan passed the same 70 tests and CCD controls. Both sanitizer builds
passed. At this checkpoint the hosted macOS jobs, main Windows and main
ASan were still running; see the linked jobs for final platform status.

Ordinary Release passed 32/32 in Chromium 159.0.8154.6. Both fresh
static worker-main profiles passed 32/32 in that Chromium and Firefox
159.0 (Playwright 1.65.2, software GL for static). No browser errors.
In both browsers the integration Release workload completed six cycles.
Each cleanup returned from 445 to 7 nodes, with 4 resources. Objects
held at 1,339 after the first cleanup (1,334 initially). These counts
do not measure Wasm memory or physical-device performance.

Verified both commits, native pins and lockfiles, all five ordinary and
six static payloads per branch, nine static inputs and three fixture scripts.
Each exported Wasm matched its template, without a side module. Keep the
build and export receipts with the browser results. Archive SHA-256:

| Branch | Ordinary Release | Static Debug and Release |
| --- | --- | --- |
| `main` | `14586e3c444fe1f2b3c2f3e2f1a746dcf465c9e083173fcba3cde251200ddad0` | `b10b296e605bf46857bfa5f42db1fa32a9589320a2be01bea089c64320a03f0e` |
| `integration/next` | `dba60b35fcf1b8e2b24d984e50bb70ca621e9386cf69f80d252d4d0e63db9798` | `fd5f94946adebad4d1bbdd52e101bdc8832de3a387ce87fe4ab787e44061b22f` |

## Translated casts, bounded terrain sweeps and static support

[Changes and native measurements](physics-readiness.md#translated-casts-bounded-terrain-sweeps-and-static-support).
Development snapshots, not releases. The combined scene now checks
`ShapeCast3D` against both a rotated wall and one at X=1024, and a
sleeping brick losing its static support without contact reporting.

| Runtime / native pin | Native jobs | Ordinary Release | Fresh static Debug and Release |
| --- | --- | --- | --- |
| [`main` b353849](https://github.com/waskosky/godot-box3d-embedded/commit/b3538491ad1efec3241dee08678572c5c7a2881f) / `c10c0ac` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49352106604) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49352107568) | [Both browsers](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49352106068) |
| [`integration/next` 4327c48](https://github.com/waskosky/godot-box3d-embedded/commit/4327c4838e86b908324fcd36d6b3f044eb653d56) / `0b89558` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49352106910) | [Chromium](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49352108981) | [Both browsers and workload](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49352106484) |

Intel macOS / Godot 4.7 passed 8 selected baseline tests and 11 integration
tests, including backend activation, and 31 non-render smoke checks on each.
Linux, Windows, minimum Godot 4.3 and UBSan passed 69 baseline and 70
integration tests plus 806 native CCD controls each. Both sanitizer builds
passed. At this checkpoint the hosted macOS integration build was running.
GitHub cancelled the baseline macOS build and both ASan jobs before any
steps ran, citing ARM runner capacity. Only the baseline jobs could be
retried at this point. See the linked native jobs for subsequent results.

Both ordinary Release packages passed 32/32 checks in Chromium
159.0.8154.6. Fresh static Debug and Release hosts passed 32/32 in that
browser and Firefox 159.0 (Playwright 1.65.2, headed software GL for static).
No browser errors were recorded. Each browser completed six integration
static Release workload cycles, returning from 445 to 7 nodes and 4
resources. After the first cleanup objects held at 1,339 (1,334 initially).
These counts do not measure Wasm memory, device performance or frame rate.

Checked both source commits, native pins and lockfiles, all five ordinary
and six static payloads, nine static inputs and the three exported fixture
scripts. The exported Wasm matched each static template without a side
module. Keep the archived build and export receipts with the browser
reports. Archive SHA-256:

| Branch | Ordinary Release | Static Debug and Release |
| --- | --- | --- |
| `main` | `0e0d86c4677a7b3c643a615aa6ae2c1236ad21311d84b16741d543586ac8d786` | `d9a40adcf6d684576bb2d6139965483648f55f733caea5cf0864770eeb0bcc43` |
| `integration/next` | `2a19084a15dc121876cb75047fee8d00573cee122fc6841d50667d806e47b1c1` | `2edfc2dda576131b8b3fe34e7fbfa13a059d5342e25a9fd2fe866c7f251b3a4d` |

## Direct terrain casts and rim contacts

Baseline [`267975e`](https://github.com/waskosky/godot-box3d-embedded/commit/267975e2d0b1fcad44653e78f8873ab9c45698bc)
and integration [`8cd1584`](https://github.com/waskosky/godot-box3d-embedded/commit/8cd15843b9a94f65ba2affa90ca8e21b343f71a3)
retain native `c10c0ac` and `0b89558` respectively. The
[terrain measurements](physics-readiness.md#direct-terrain-casts-and-rim-contacts)
are native, not Web timings. The browser smoke now also requires a tilted
capsule to hit a translated wall rim at the correct fraction and identify
that wall at the unsafe pose. These are development builds, not new releases.

| Runtime | Native | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49306521229) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49306521060) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49306521624) |
| `integration/next` | [Jobs](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49306521516) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49306521453) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49306522649) |

On Intel macOS with Godot 4.7, both builds passed 11 selected tests
including backend activation and 31 non-render checks. Linux, Windows,
minimum Godot 4.3 and UBSan each passed 69 baseline or 70 integration
tests and 806 native CCD controls. Integration also passed the same checks
under ASan. Both sanitizer compilation jobs passed. GitHub could not assign
macOS ARM runners to either universal build or to baseline ASan. Those three
jobs were cancelled before their first step and retried once. They are not
counted as passes here; see the native job links for later results.

Both ordinary Release builds passed 32/32 checks in Chromium 159.0.8154.6.
Freshly linked static Debug and Release passed 32/32 in that browser and
Firefox 159.0 (Playwright 1.65.2, headed software GL for static). No browser
errors were reported. Integration's static Release passed six workload
cycles per browser. Each returned from 445 to 7 nodes with 4 resources.
Objects stabilized at 1,339 after the first cleanup (1,334 at startup).
These counts are not a Wasm memory or device-performance test.

Both sets of clean source receipts, native pins, lockfiles, archive hashes,
five ordinary entries and six static entries matched. Verified all nine
static inputs, fixture scripts and exported Wasm against the templates.
No static export uses a side module. Archive SHA-256:

| Branch | Ordinary Release | Static Debug and Release |
| --- | --- | --- |
| `main` | `906a2c09dd0dc91df24903acfb09a5914cacdd1511c3407f4f76d5877d0a2a38` | `97dfae2e8937fa0ac5c24ce2097df397ea4e36ce5ed7d21582f9f51034703f8c` |
| `integration/next` | `979cf7865e09f3efa81ed1f5d0985d6c7f418d0110eef18619df55eb7d4be01f` | `c164a9326fe3d3485fad6bb90a9b3c786d2861f13127caf90ecaf4f438faca68` |

## Shape casts, sleeping fixtures and contact edits

Baseline [`1ded88a`](https://github.com/waskosky/godot-box3d-embedded/commit/1ded88ae2af73655f1a549548d30490540084e9c)
and integration [`262504c`](https://github.com/waskosky/godot-box3d-embedded/commit/262504c8589b29a1e0140c6d4bd8fae1ea5dfca6)
retain native `c10c0ac` and `0b89558` respectively. See the
[behavior and native timing comparison](physics-readiness.md#shape-casts-sleeping-fixtures-and-contact-edits),
including the cost of more accurate terrain casts. These development builds
do not replace preview 8. The browser scene now requires a real box
`ShapeCast3D` to identify a hit at one quarter of the sweep.

| Runtime | Native matrix | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49073515381) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49073515429) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49073515967) |
| `integration/next` | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49073515456) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49073515433) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49073517275) |

Both branches passed 31 local non-render checks on Intel macOS (Godot 4.7).
Linux, Windows, universal macOS, Godot 4.3, ASan and UBSan each passed
69 baseline or 70 integration tests and 806 native CCD controls. Both
additional sanitizer builds passed.

Ordinary Release passed 32/32 checks in Chromium 159.0.8154.6. Relinked
static Debug and Release passed 32/32 in both that browser and Firefox
159.0 (Playwright 1.65.2, headed software GL for static). No browser
errors were reported. Integration's static Release ran six workload cycles
per browser. Cleanup returned from 445 to 7 nodes with 4 resources each
time. Objects settled at 1,339 after the first cleanup, up from 1,334 at
startup, with no further growth. This does not measure Wasm memory or
certify physical-device performance.

Verified clean source, native pins, lockfiles, package checksums and all
five ordinary or six static payload entries. The nine static build inputs,
smoke scripts, template and exported Wasm hashes matched; neither static
export uses a side module. Archive SHA-256:

| Branch | Ordinary Release | Static Debug and Release |
| --- | --- | --- |
| `main` | `ec2b40e640590bfa84fc4c58870dce13f8acae95bc051ae541ecef8dca20dad3` | `cbb37d6f253b1d4e5e8af765e959ed4ff2cf1f555ed4403a6597c96b199739a9` |
| `integration/next` | `337d160d0e9556617bd9be5f6d336e4395bcb2019abbf401b8b5e42d31771d9f` | `064016e29acc9e264dc5f7de8ed63dfa77b6181bbdf6c5c0db19362791f9c7e3` |

## Kinematic motion, boundary normals and local edits

Baseline [`023f403`](https://github.com/waskosky/godot-box3d-embedded/commit/023f40316d35da33fdbf67575ff5153c7ba550c9)
and integration [`59c2537`](https://github.com/waskosky/godot-box3d-embedded/commit/59c2537ed2dba1f3197ea6763bf83bc37c275aed)
retain their respective native pins `c10c0ac` and `0b89558`. Both include the
[physics fixes and local contact refresh changes](physics-readiness.md#kinematic-motion-boundary-normals-and-local-edits).
The browser scene now checks loss of support, platform travel in a damping
field and a shallow boundary ray within the same 32 checks. These builds do
not change the published preview 8 packages.

Five strengthened native tests reproduced failures on the prior baseline.
The focused local runs passed on both branches, including all 31 non-render
checks from the combined scene on Intel macOS with Godot 4.7.

| Runtime | Native matrix | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49055211440) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49055211450) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49055218451) |
| `integration/next` | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49055211276) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49055211321) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/49055218478) |

Linux, Windows, universal macOS, minimum Godot 4.3 and the ASan and UBSan
jobs each passed 69 baseline or 70 integration tests plus 806 native CCD
controls. Both sanitizer compilation jobs also passed.

Both ordinary Release exports passed all 32 checks without errors in
Chromium 159.0.8154.6 (Playwright 1.65.2). Clean source and dependency
receipts, package checksums and all five binary/template entries matched.
Ordinary archive SHA-256:

- `main`: `b17395b2b2d6b98b5bf0b7ca296ced79e46ceb49d389f7244933c85c5bea8327`
- `integration/next`: `e554b5ca7da63277fde19ced58b5880f1a0bfa3b109113eeb0698f1dbb3b1199`

Both new static Debug and Release hosts passed all 32 checks without errors
in Chromium 159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, headed
software GL). Integration also passed six Release workload cycles per
browser. Every cycle went from 445 nodes back to 7, with 4 resources.
Object counts settled at 1,339 after cleanup (1,334 before the first load),
with no further growth. These counters do not measure Wasm memory usage.
All six bundle entries, nine build inputs, source, native pin and fixture
receipts matched. The exported Wasm hashes match the respective templates;
neither export requires a side module. Static archive SHA-256:

- `main`: `7826d353f23f68fdc6d5fb91f50d3c114fb0d888de123d9ad5618af0ede20415`
- `integration/next`: `a63af0e6c7dba976f1830882fe9012ee5dce76756514c76c70bf179a696a7b7c`

## Terrain query orientation and crowded motion work

Baseline [`bda1fb1`](https://github.com/waskosky/godot-box3d-embedded/commit/bda1fb157f88352a819c6b88a2c5333a9ff4fb11)
retains maintained native `c10c0ac`; integration
[`3a1880f`](https://github.com/waskosky/godot-box3d-embedded/commit/3a1880f17c82f018c888067d9a4934662e089894)
retains `0b89558`. Both contain the [terrain orientation correction and
crowded query optimization](physics-readiness.md#terrain-query-orientation-and-crowded-motion-work).
Existing browser direct-query checks include the new behavior within the
same 32-check scene. The adapter and native solver/dependency profiles stay
separate: the native API migration is still integration-only.

Local Intel macOS/Godot 4.7 passed the focused physics runs (9 baseline,
12 integration checks including backend activation); the earlier geometry-only
baseline run also passed all 8 selected checks. Both settled runtimes passed
all 31 non-render checks from the combined smoke. All 12 workflow-helper tests
and workflow/shell lint passed. The Windows installer now uses native ZIP
extraction rather than relying on the previously missing `unzip`.

| Runtime | Native matrix | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48907290797) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48907290745) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48907289717) |
| `integration/next` | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48907290829) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48907290759) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48907293541) |

Both ordinary exports passed all 32 checks without errors in Chromium
159.0.8154.6, Playwright 1.65.2. Clean source/pin receipts, package checksums
and all five binary/template entries matched. Ordinary package SHA-256:

- `main`: `12a5d890ec6c07229b51dc21a9dd40dd546992c5935a9cf646a857b280c48c16`
- `integration/next`: `7577b49b9a6346fa322bf5ce930197a565c1c02934718e3694d2c20ba64fd117`

Both fresh static Debug/Release hosts passed all 32 checks without errors in
Chromium 159.0.8154.6 and Firefox 159.0, Playwright 1.65.2 (headed software
GL). Integration also passed six Release cleanup cycles per browser, with
stable tracked nodes/resources. Checksums, all six bundle entries, nine
build inputs, fixture hashes and export receipts matched. Exported Wasm
matches the actual templates and contains no side module. Static archive SHA-256:

- `main`: `b5612b0ffda482d7efe697fb1e429c98d67cbc6c861ca57ea8af1e2035446389`
- `integration/next`: `3cbc85092efa280d09cfbd188835a1f50a5b0d0a6a8fa284199d90de4db93468`

Both native matrices completed successfully, including Linux, Windows,
universal macOS, minimum-Godot, ASan, UBSan and sanitizer compilation.
Full platform and ASan runs passed 69 baseline / 70 integration tests and
806 native CCD controls each. The Windows prerequisite correction is verified
through actual physics execution, not just a successful DLL build.

Earlier preview binaries do not contain this batch. Physical devices, Safari/
WebKit, visual acceptance and hardware performance remain separate gates.
No published release, consumer deployment or upstream PR changed.

## Same-space assignments and scoped kinematic contact refresh

Baseline [`366b8bc`](https://github.com/waskosky/godot-box3d-embedded/commit/366b8bc2458e54969bef9140f1037068c044f204)
retains maintained native `c10c0ac`; integration
[`3827bac`](https://github.com/waskosky/godot-box3d-embedded/commit/3827bac38d6fd31e6316892fddc3b03bbf86989c)
retains `0b89558`. Both include the [overlap fix and localized motion refresh](physics-readiness.md#same-space-assignments-and-scoped-kinematic-contact-refresh).
The existing area and contact-report browser cases exercise these changes
within the same 32-check suite. The local native focused runs passed 10
baseline / 11 integration checks, including backend activation. Both passed
all 31 non-render checks from the combined smoke scene on Intel macOS/Godot 4.7.

| Runtime | Native matrix | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` | [Partial; Windows setup](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48730312513) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48730312369) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48730331049) |
| `integration/next` | [Partial; Windows setup](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48730312720) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48730312764) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48730331705) |

Both ordinary exports passed all 32 checks without errors in Chromium
159.0.8154.6 (Playwright 1.65.2). The source/pin receipts, archive checksums
and all five binary/template entries matched. Ordinary package SHA-256:

- `main`: `1076ba3fb261aff441ec43a45caf76b5746e4ab85e32ea5850b622d380d57cd9`
- `integration/next`: `a15bae1cd01964e5737e29bea2c7f7a618b6ca13d70e783e808bffb87cf5f2db`

Fresh static Debug and Release templates both passed all 32 checks without
errors in Chromium 159.0.8154.6 and Firefox 159.0 (headed software GL,
Playwright 1.65.2). Integration also passed six Release cleanup cycles in
each browser, with stable tracked nodes/resources. Checksums, all six bundle
entries, nine inputs, fixture hashes and export receipts matched. All static
smoke exports contain the matching template Wasm and no side module. Static
archive SHA-256:

- `main`: `93d8cd0f895327087d37991c9465834b60623d3f6f96d2acf4f41063264848e8`
- `integration/next`: `1a412626f2a3e020df8c8dc093762b59226fdce55887b08c04b9ae3ec389c1dd`

Native status at this recording: Linux, minimum-Godot, ASan, UBSan and sanitizer
compilation passed on both branches. Linux passed 69 baseline / 70 integration
tests and 806 native CCD controls each. Both universal macOS jobs passed.
Both Windows jobs linked
the DLL, then stopped before Godot could run because `unzip` was absent. Fix the
extraction prerequisite before another Windows qualification build; no unchanged
retry was started for these snapshots.

This is browser physics and cleanup qualification, not visual, Safari/WebKit,
physical-device or Web-performance acceptance. Published preview artifacts and
deployments are unchanged.

## Pin rotation, live shapes and dormant contact reports

Baseline [`613e269`](https://github.com/waskosky/godot-box3d-embedded/commit/613e2698e4b29d90508ee49774d5b75a19baeee5)
retains maintained native `c10c0ac`; integration
[`71d397e`](https://github.com/waskosky/godot-box3d-embedded/commit/71d397ed737fdf93fbe8c4715e8cebb0e7e4087b)
retains `0b89558`. Both include the [pin/shape/contact-work corrections](physics-readiness.md#pin-rotation-live-shapes-and-dormant-contact-reports)
and extend existing smoke cases, not the 32-check matrix. The native API migration
remains integration-only. Local Intel macOS/Godot 4.7 passed 9 baseline / 10
integration focused checks and all 31 non-render combined smoke checks.

Matching qualification runs (2026-12-10):

| Snapshot | Native matrix | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` / `613e269` | [Partial; ASan runner gap](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48634019481) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48634019584) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48634104556) |
| `integration/next` / `71d397e` | [Partial; macOS/ASan runner gaps](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48634018938) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48634019046) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48634111062) |

Linux, minimum-Godot, Windows and UBSan runtime jobs passed on both branches;
sanitizer compilation also passed. The targeted retry resolved integration's
`ninja-build` and both Windows `unzip` runner setup failures, and main's universal
macOS job passed. Main's ASan runtime and integration's universal macOS/ASan
jobs never acquired a hosted runner on either attempt. Those capacity gaps are
deferred; neither run represents a fully qualified native matrix.

Both ordinary Release exports passed all 32 checks in Chromium 159.0.8154.6,
Playwright 1.65.2, without reported errors. The archive checksums, five binary/
template receipt entries and clean source/pin identities were independently
verified. Both screenshots show the scene. Ordinary Web archive SHA-256 values:

- `main`: `b0b5f34ad9f22f128c04efb070b9eb793d9e9c3e130a11c21530f02267d87470`
- `integration/next`: `1ccfbc668c403b199634d0be206f4c648ef758a8f45e67f7b5a6919df1fdbbfb`

Both fresh static Debug/Release hosts passed all 32 checks without errors in
Chromium 159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, headed software GL).
Each Release browser on each branch passed six cleanup cycles with stable tracked
node/resource counts. Archive checksums, all six archived entries, nine build
inputs, fixture hashes and actual exported Wasm match their receipts; neither
static export contains a side module. Static archive SHA-256 values:

- `main`: `1a9219c0cdb42dab4e571a906a0facdb1f9ec0cf3c336d5d2c65f4f154f18214`
- `integration/next`: `b34bfd18ee4d4e8147004abaea1be625ed15fceab1910216a4174b4c3dbcf068`

Release captures show the scene, with the previously recorded glyph artifacts
in some integration captures. Keep the bundles, build/export receipts and browser
reports together. This is desktop functional qualification, not visual/glyph,
WebKit/Safari, physical-device, whole-memory or hardware-performance acceptance.
The native diagnostic is not a Web speedup. No release, consumer deployment or
upstream PR changed; published preview binaries do not contain this batch.

## Partial inertia and dormant persistent loads

Two frozen runtime snapshots contain the [partial-inertia correction and
persistent-load traversal change](physics-readiness.md#partial-inertia-and-dormant-persistent-loads):
reviewed baseline [`ae346aa`](https://github.com/waskosky/godot-box3d-embedded/commit/ae346aa40b8895338d88c6def7f49e9d78ef7b50)
retains native `c10c0ac`, while integration
[`14e3fcf`](https://github.com/waskosky/godot-box3d-embedded/commit/14e3fcfef3109de0856a050cd2d5750ab8d220d9)
retains native `0b89558`. The native API migration remains integration-only.
Both branches passed affected local regressions and all 31 non-render smoke
checks on Intel macOS/Godot 4.7. Earlier preview binaries do not contain these
changes; no release or consumer deployment was changed.

Qualification status on 2026-12-10, including the later runner follow-up:

| Snapshot | Native matrix | Ordinary Release Web | Fresh static Web |
| --- | --- | --- | --- |
| `main` / `ae346aa` | [Partial; runner gap](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48589663015) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48589662659) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48589688406) |
| `integration/next` / `14e3fcf` | [Partial; runner gaps](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48589662839) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48589662727) | [Passed](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48589695527) |

Linux, Windows, minimum-Godot and UBSan runtime checks passed on both branches: each job
passed all 69 baseline / 70 integration headless tests and 806 native CCD
controls. Sanitizer compilation also passed. In the later follow-up, main's
ASan runtime passed the same 69 tests and 806 controls. Its universal macOS job
never acquired a runner. Integration's universal macOS/ASan jobs never acquired
runners on attempt 1 or the single targeted retry (attempt 2); annotations cite
hosted/macOS-arm64 capacity. Those gaps are deferred, not a fully green native
matrix or an observed physics failure. No more capacity retries or Web rebuilds
are warranted for this older snapshot while qualifying a newer runtime.

Both ordinary Web builds passed all 32 checks without errors in Chromium
159.0.8154.6 with Playwright 1.65.2. The packages' clean source/pin receipts,
checksums, both side modules and all three template/manifest entries were
independently verified. Both captures show the scene.

Ordinary Web archive SHA-256 values:

- `main`: `c92e6a5debcd6a50c7711caff67c80a6ca3db4965880d4205a32da3f9cb30052`
- `integration/next`: `fac0687bd41199852b8e627cc7e3e2b76bd5399ff86ea4bde2b408db75a0222f`

Each snapshot's fresh static Debug/Release hosts passed all 32 checks in Chromium
159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, headed software GL). Both
Release workloads on each branch passed six cleanup cycles with stable tracked
node/resource counts and no reported errors. All six archived entries, nine
build inputs, fixture hashes and actual exported Wasm match their receipts;
neither static export has a side module.

Static Web archive SHA-256 values:

- `main`: `0e484e0c28faedb4685c8e7483ea0fe222e2b6cf0d2460e4edfbffda7dc3a9e6`
- `integration/next`: `1394f5531fb653eb4c3dffd8aa6abf43c987cdb17336cd7f3f2a1242d934bdf3`

The static Release captures show the scene; the integration Firefox capture
still shows the previously recorded glyph artifacts. Retain matching bundles,
receipts and browser reports together. This is desktop functional qualification, not visual/glyph,
WebKit/Safari, physical-device, sustained whole-memory or hardware-performance
acceptance. The separate native timing/memory diagnostic is not a Web speedup.

## Advancing candidate: corrected live axis-lock edits

Clean [runtime source `d305ea3`](https://github.com/waskosky/godot-box3d-embedded/commit/d305ea3b87648c5f0991040b8e0e8a8e374ea6bc)
keeps the maintained native `0b89558` pin. It includes the baseline wake fix and
[preserves linear anchors during unrelated lock edits](native-upstream-migration.md#axis-lock-mapping).
Only newly enabled axes capture new coordinates. The extended existing tests
reproduce both defects on the preceding binaries; no new test framework or
per-step body scan was added.

- [Native adapter CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48486097566):
  all seven jobs passed, including universal macOS, minimum Godot, ASan/UBSan
  runtime and sanitizer compilation. All six runtime jobs passed 70 headless
  tests and 806 CCD controls. The native dependency did not change.
- [Ordinary Release Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48486097519):
  all 32 Chromium smoke checks and packaging passed. The clean source/pin,
  both side modules and all three template/manifest entries match the receipt.
- [Fresh static worker-main build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48486097067):
  Debug and Release passed all 32 smoke checks in Chromium 159.0.8154.6 and
  Firefox 159.0 (Playwright 1.65.2, headed software GL). Each Release browser
  also passed six cleanup cycles with stable tracked node/resource counts and
  no reported errors. The six archived entries, source/build inputs, fixture
  hashes and actual exported Wasm match their receipts. Neither export has a
  side module; both Release captures show the scene.

Archive SHA-256 values:

- Static Web: `d4eb7fce69c4832f44652d84f919e560ab02f73468404fd8ba2f3119803aab1a`
- Ordinary Web: `f6ce62d4728d1c5f831b621a4b05c9cab1386ce98e73d75d22ddcd4bf1304731`

Local focused tests and all 31 non-render combined smoke checks also passed.
In the normal-gravity reproduction, 120 unrelated lock edits no longer accumulate
about 5.7 mm of drift; edited bodies and the no-edit control settle at the same
approximately 0.07 mm deflection. Avoiding constraint reconstruction removes edit
bookkeeping, not a demonstrated general solver-step, FPS or Web speedup.

These are desktop functional results, not visual/glyph acceptance, WebKit/Safari,
physical-device, sustained-memory or hardware-performance qualification. Keep
the archive, build/export receipts and browser reports together. The migration
remains on `integration/next`; the baseline wake-only build has its own status
below. No release, consumer deployment or upstream PR was changed.

## Earlier candidate: initial native API migration

Clean [adapter source `bd0e04f`](https://github.com/waskosky/godot-box3d-embedded/commit/bd0e04f316ab883a925e1e7666d4aad310dd6ebe)
pins [maintained Box3D `0b89558`](https://github.com/waskosky/box3d/commit/0b8955820a119bad9b1577bb4a634c54d161b2e4).
This is the [constraint and task API migration](native-upstream-migration.md),
with the preceding joint state and dormant-work fixes retained. It requires
matching binaries; older templates do not contain it.

- [Native engine CI](https://github.com/waskosky/box3d/actions/runs/48449130103):
  all 19 jobs passed. Windows double precision passed on a single unchanged
  retry after its first job reached the ten-minute limit late in the suite.
- [Adapter CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48449330349):
  Linux, Windows, universal macOS, minimum Godot, ASan/UBSan runtime and
  sanitizer compilation passed. All six runtime jobs passed 70 headless tests
  and all 806 CCD controls, including the new 64-combination axis-lock case.
- [Ordinary Release Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48449330248):
  the 32 Chromium smoke checks and package passed. The receipt identifies the
  new source and native pin; both side modules and all three template/manifest
  entries match the package. Archive SHA-256:
  `4cfeb7b869e7d61b65c80f93e09a618bd400f08f2d7983f3cccd1c2b35cc3bd7`.
- [Fresh static worker-main build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48449329190):
  newly linked Debug and Release hosts passed all 32 checks in headed
  Chromium 159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, software GL).
  Both Release browsers passed six cleanup cycles with stable post-warm-up
  node/resource counts and no reported errors. The build, fixture and export
  receipts match the archived templates and actual Wasm; neither export has
  a side module. Both Release captures show the scene. Archive SHA-256:
  `6c7b864878fd8e74a0111cb6438a1f6f102392a57cbfaabfb9bba59324a09247`.

Retain the static archive, build/export receipts and browser results together.
The migration is on `integration/next` only. These are desktop functional
results, not hardware timing, visual acceptance or device qualification. The
reviewed baseline and published previews do not contain the migration.

## Baseline correction: wake after live axis-lock edits

Clean [runtime source `554e94e`](https://github.com/waskosky/godot-box3d-embedded/commit/554e94e12ddc34c4a06a3151bfa21f9c5d493585)
keeps the maintained native `c10c0ac` pin and corrects
[wake-up after real axis-lock changes](physics-readiness.md#live-axis-lock-edits).
It does not incorporate the newer native API migration. Identical lock writes
and quiet lifecycle cleanup remain non-waking; unlocking Y resumes gravity.
The extended existing regression fails on the preceding frozen runtime.

Local Intel macOS/Godot 4.7 checks passed: backend activation, pose/lock waking,
direct mass state and body-space lifecycle, plus all 31 non-render checks in
the combined smoke fixture. Those native results are not browser qualification.

- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48487763183):
  all seven qualification jobs passed, including universal macOS, minimum Godot,
  ASan/UBSan runtime and sanitizer compilation. All six runtime jobs passed
  69 headless tests and 806 CCD controls.
- [Ordinary Release Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48487763353):
  Chromium smoke and packaging passed. Both side modules and all three
  template/manifest entries match the clean source/pin receipt.
- [Fresh static Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48487763401):
  Debug and Release passed all 32 checks in Chromium 159.0.8154.6 and Firefox
  159.0 (Playwright 1.65.2, headed software GL). Both Release workloads passed
  six cleanup cycles with stable tracked node/resource counts and no errors.
  All six archived entries, build inputs, fixture hashes and actual exported
  Wasm match their receipts; neither static export has a side module.

Archive SHA-256 values:

- Static Web: `1b8a1eeddfaad186c8271439125372d1fb8c49980428b60ad9992d1ea44e91ba`
- Ordinary Web: `9490970036e8ac01655c22ebc13d43ff9c0c752a8ec04218e98c19c2c91d86f2`

The ordinary and both static Release captures show the scene. Missing glyphs
remain visible in some captures; this is functional, not visual/glyph,
WebKit/Safari, physical-device, sustained-memory or hardware-performance acceptance.
Earlier qualified templates and preview 8 do not contain the wake fix.
No release or consumer deployment was changed.

## Qualified downstream runtime: joint state and dormant work

Clean [source `d733503`](https://github.com/waskosky/godot-box3d-embedded/commit/d733503fc46a717a4388acb8bb7b4f157ba5da52)
contains the [joint RID, motor-lifetime and bounded contact-report changes](physics-readiness.md#joint-rid-state-motor-lifetime-and-bounded-contact-reporting),
with the same native `c10c0ac` pin as the preceding baseline. The smoke fixture also
checks collision policy through joint type/clear transitions, a motor budget
after disable/edit/enable and native rebuild, and a bounded contact report.
These extend existing cases rather than add a separate workload matrix.

- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48395365225):
  all seven checks passed: Linux, Windows, universal macOS, minimum Godot,
  ASan/UBSan runtime and sanitizer compilation. Universal macOS and ASan
  passed all 69 headless regressions and 806 native CCD controls. The first
  two attempts for those jobs did not acquire runners. After runner capacity
  returned, attempt 3 ran only the two missing jobs on the same source and
  retained the prior passes. The matching Web artifacts did not need rebuilding.
- [Ordinary Release Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48395365078):
  all 32 Chromium smoke checks and packaging passed. The package's source,
  maintained native pin, both side modules and three template/manifest entries
  were independently verified against its receipt.
- [Fresh static worker-main build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48395393228):
  newly linked Debug and Release hosts passed all 32 checks in both desktop
  Chromium 159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, headed software GL).
  Both Release workloads passed six cleanup cycles with stable post-warm-up
  node/resource counts and no reported errors. The archived build inputs,
  fixtures and actual exported Wasm match the receipts and templates; neither
  static export contains a side module. Both captures show the scene; this is
  not visual/glyph acceptance.

Archive SHA-256 values:

- Static Web: `02e8f4f07447df25dd228ec75ca2e5b2bae06d01a933803a77d0d7717f090c6a`
- Ordinary Web: `f07b06f8bc68d08cffb5e1149b1ae2e1a70b0aaca596e2efd71b1d9924bfa1ad`

Retain the static bundle, build/export receipts and browser reports together.
This is desktop Web functional evidence, not Web performance, whole-process
memory, physical-device or production certification. The native A/B results
are not browser speedups. This snapshot was promoted to downstream `main`;
later corrections need their own matching qualification. Published previews,
upstream PRs and consumer deployments are unchanged.

## Qualified downstream runtime: joint exclusions and live edits

The clean [source `f128dea`](https://github.com/waskosky/godot-box3d-embedded/commit/f128dea692e99691311586104c65e1dfdd8497ac)
pins [native Box3D `c10c0ac`](https://github.com/waskosky/box3d/commit/c10c0ac0a38882d29df4416831ff5a97a4b32445).
It includes the preceding area, callback, CCD, and surface fixes as well as the
[joint exclusions and live-edit changes](physics-readiness.md#joint-exclusions-and-live-filter-edits).
The published preview 8 binaries are unchanged.

- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48221428108)
  passed Linux, Windows, universal macOS, minimum Godot, both sanitizer runtime
  checks, and the sanitizer compile check. The Linux job passed 68 headless
  regressions and all 806 native CCD response/sensor controls.
- [Ordinary Release Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48221427585)
  passed Chromium and packaging. The verified package also passed all 32
  smoke checks in headed Firefox 159.0 on Intel macOS. Its local Firefox
  screenshot was black, byte-for-byte identical to the preview 8 capture on
  the same host; the Chromium CI screenshot shows the scene.
- [Fresh static Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/48241377646)
  linked both worker-main hosts with Godot 4.7 and Emscripten 4.0.20.
  Debug and Release passed all 32 smoke checks in desktop Chromium
  159.0.8154.6 and Firefox 159.0 (Playwright 1.65.2, headed software GL).
  Release also completed all six cleanup cycles in each browser with stable
  node and resource counts. Both Release captures show the scene.

The static artifact retains the build and export receipts, checksum and browser
reports. The six template/archive entries, build inputs, fixture hashes and
actual exported Wasm were checked against those receipts; neither static export
contained a side module. Archive SHA-256 values:

- Static Web: `138a9db7984aa7d217a29561fe7466fececae9862ccdab40108e95a1e2e1aa53`
- Ordinary Web: `d6242b9a8f7a44deffe6f45f4fcd9e08b93c682a5659f60a1e512ab9942490a0`

This is desktop functional qualification, not visual, WebKit/Safari, physical
device, sustained memory or application-performance acceptance. No new release
was published. The earlier integration records below retain their own results.

## Integration candidate: area detection and dormant work

The advancing [area correction](area-detection.md) uses immutable runtime source
[`7ffff92`](https://github.com/waskosky/godot-box3d-embedded/commit/7ffff92cfadc259b20691b16bb5093593b4180ff).
It corrects directed detection, live monitoring and compound shape notifications,
then suspends genuinely unused sensor events and caches unchanged environment
settings. Its matching static Debug/Release builds passed 28 checks in Chromium
and Firefox, plus both six-cycle cleanup workloads. The linked record retains
the source/artifact receipts, native and ordinary Web status, timing limits and
the lack of a demonstrated active-damping speedup. Preview 8 assets are unchanged.

## Integration candidate: awake-body dispatch

This earlier snapshot's qualification is retained for history; the newer area
candidate above includes its runtime work.

The frozen [runtime source `9039e7d`](https://github.com/waskosky/godot-box3d-embedded/commit/9039e7de29815bfdf3cfc25f64d73276feb97310)
uses maintained native Box3D
[`abdff5c`](https://github.com/waskosky/box3d/commit/abdff5c736cceff453565e52ef552658f27a8ee8).
It avoids scanning settled callback subscribers while preserving idle-phase
waking, final sleep notifications and bodies that outlive their space. The
[callback notes](callback-lifecycle.md#awake-only-dispatch) explain the behavior;
the [bounded native diagnostic](benchmarks.md#sleeping-body-dispatch-diagnostic)
is not a Web performance claim. Godot 4.7, Emscripten 4.0.20, worker defaults and
solver settings are unchanged.

- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47301883877):
  Linux, Windows, minimum Godot, UBSan runtime and sanitizer compilation passed.
  macOS and runtime ASan never acquired hosted runners, including one retry.
  These remain unqualified; local native macOS lifecycle checks do not replace
  universal macOS/ASan CI. The native WorldTest and CCD regression and 11 focused
  local Godot checks also passed.
- [Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47301883952):
  Release Chromium smoke and packaging passed. Download `godot-box3d-web-release`.
- [Fresh static Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47305599073):
  Debug/Release passed all 27 smoke checks in Chromium 159.0.8154.6 and Firefox
  159.0 with Playwright 1.65.2. Both Release workloads passed six cleanup cycles
  with stable post-warm-up node/resource counts. Download
  `godot-box3d-embedded-static-web`; retain its `BUILD_MANIFEST.json`, archive
  checksum, export manifests and browser reports together. This is a freshly
  linked runtime, not an old-template replay.

The static template SHA-256 values recorded in that build manifest are:

- Release: `2712cb62f014a51febbb1203f4ec43596bd81c01613e0ab773989ff72f646afb`
- Debug: `82018e73014286306b34964c746ec4d80f8db1ab710619a07195412805954009`

This closes desktop software-GL Web functional qualification for this candidate,
not visual acceptance, Web speedup, whole-process memory safety or device budgets.
Documentation and cache-policy-only follow-ups do not need a new physics matrix.
`main` and the preview 8 release remain unchanged; promotion still needs the
missing native checks. No new release is published by this record.

## Web preview 8

This snapshot promotes the validated integration work since preview 7:

- Preserved live velocity and sleep across body transfers, pooling and
  disable/re-enable; explicit persistent-load waking and final sleep callbacks.
- Correct automatic/custom inertia, shifted centers of mass and direct-state
  world inertia; area gravity through native substeps without redundant waking.
- Less redundant shape/fixture reconstruction, compound mass finalization,
  heightmap construction, sensor-pair removal, ray traversal and contact work.
- Indexed active/subscribed bodies and relevant areas instead of broad per-step
  scans; unchanged worker defaults and solver settings.
- Focused test selection, verified browser-only archive replay and separate
  checkout/build/workflow identities in receipts.

Read the [migration notes](behavior-differences.md#upgrading-to-preview-8).
The maintained native engine is `waskosky/box3d` at
`f2830ffd9dd8f6b6117e28a7cc9a1c4a047ddc55`; the Godot 4.7 and Emscripten 4.0.20
build tuple is unchanged. Rejected allocation optimizations and diagnostic
worker-memory experiments are not included. No aggregate FPS gain is claimed.

All shipped binaries use the immutable [runtime source `d74dcc3`](https://github.com/waskosky/godot-box3d-embedded/commit/d74dcc378b6c7d52a7a04f67a1ca132309700f69).
Subsequent tooling and documentation changes leave its runtime, fixtures and
compiler inputs unchanged. `BUILD_MANIFEST.json` preserves the original build
identity; `RELEASE_DOCUMENTATION.json` separately records refreshed support files.
The release's [qualification receipt](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/QUALIFICATION.json)
and evidence ZIP retain the following results and exact artifact hashes:

- [Native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47214273073):
  Linux/Windows/universal macOS, minimum Godot, ASan/UBSan runtime and sanitizer
  compilation; 62 headless regressions and 774 native CCD controls passed.
- [Ordinary Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47214279219)
  and [current-browser replay](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47229671520):
  Release passed all 27 checks in Chromium and Firefox.
- [Static Web build](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47221737842)
  and [current-browser replay](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47228158429):
  Debug/Release passed all 27 checks in Chromium and Firefox; both Release
  workloads completed six cleanup cycles with stable node/resource counts.
- [Lean replay workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/47233905293):
  reused the same Debug/Release templates in Chromium without engine compilation.

The original static build's Chromium stage failed on a known browser shared-memory
regression. Updated test browsers passed the **unchanged templates**; no engine
workaround, memory-policy change or worker reduction was retained. See
[browser compatibility](static-embedding.md#validate-the-exact-candidate).

This is desktop functional/software-GL qualification, not rendered-frame,
WebKit/Safari, physical mobile, whole-memory leak or application-performance
certification. [Preview 7](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.7)
remains the rollback. Its older desktop performance measurements are not a new
preview 8 benchmark.

## Web preview 7

Normal trigger signals are unchanged, but monitor-only areas are no longer
scanned when resolving gravity and damping overrides for each body. Repeated
`get_rest_info()` and `collide_shape()` calls reuse prepared contact hulls
until the shape data changes. The native Box3D pin and solver settings are
unchanged from preview 6.

[Native](https://github.com/waskosky/godot-box3d-embedded/actions/runs/45946938733),
[ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/45946938759),
and [static Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/45942956348)
tested the same [runtime source](https://github.com/waskosky/godot-box3d-embedded/commit/20387178cd37c7b67412f12965f400458fd24f24).
Static Release and Debug passed all 20 physics checks in Chromium and
Firefox; the Release workload also passed six cleanup cycles in each.

The desktop comparison used both unmodified Release templates with the same
scene data and eight Box3D workers in headed Chrome on Intel HD Graphics 530.
All 24 cycles passed with trigger enter/exit, valid hit and miss queries, and
stable node/resource counts after warm-up. Median per-cycle p95 for a batch of
16 cylinder contact queries fell from 1.36 ms to 0.22 ms. Whole-frame pacing
was effectively unchanged (p95 18.39 to 18.29 ms, p99 19.13 to 19.07 ms).
This is one scripted scene on one desktop, not a startup, sustained-memory,
visual, or mobile qualification. See the [receipt](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.7/QUALIFICATION.json)
for both template hashes, measurement details, and the remaining gates.
[Preview 6](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.6)
is the rollback.

## Web preview 6

This preview keeps the native CCD correction and adds [the thin convex hull
fix](https://github.com/erincatto/box3d/issues/225). Hulls that are too thin
for Box3D's tolerances can be rejected rather than hanging or producing invalid
geometry. Use `BoxShape3D` when the intended shape is a thin box.

It also includes the [moving-mesh, jointed-body and live material
fixes](physics-readiness.md#moving-meshes-and-jointed-bodies) added since
preview 5. The existing lifecycle test now covers attaching an empty concave
mesh and adding its first faces later, as in [the navigation-mesh report](https://github.com/bearlikelion/godot-box3d/issues/48#issuecomment-7198445354).
This concave-mesh behavior was already fixed; the new test protects it.

Use the editor addon and Web templates from the same release. The [qualification
receipt](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.6/QUALIFICATION.json)
identifies the source, checksums, and functional browser results. These results
do not qualify Safari, physical mobile devices, real-GPU rendering, or hardware
startup, frame pacing, and memory budgets. Preview 5 remains available for
rollback.

## Web preview 5

This preview uses the maintained `waskosky/box3d` engine at `f3c6275` and includes
the [thin-surface CCD response correction](ccd-response.md). Sleeping rigid bodies
also wake when moved or rotated; rewriting their unchanged pose leaves them asleep.
The matching package manifests and [qualification receipt](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.5/QUALIFICATION.json)
identify the exact source, workflow runs, and browser results. Older preview
artifacts remain unchanged and affected by the CCD defect.

This is functional qualification, not a guarantee of pixel correctness,
WebKit/Safari or mobile support, or device performance. See the
[capture investigation](web-capture-diagnosis.md) and [acceptance guide](release-qualification.md).

## Web preview 4 (2026-11-14)

Runtime source `14a4f86` uses original-maintainer Box3D `be8c731` and adds
dense-mesh support, internal-edge adjacency with original ray-face indices,
and world-anchored pin/hinge/slider joints with deferred endpoint lifecycle.
It retains preview 3's filters/materials and hinge impulse correction. The
dependency for these frozen artifacts is `https://github.com/erincatto/box3d.git`.

- [Native qualification](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43560483117):
  all 48 physics tests on Linux, Windows and universal macOS, Godot 4.3
  compatibility, scalar UBSan runtime, macOS ASan runtime and sanitizer builds.
- [Ordinary Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43560485742):
  matching Debug/Release side modules and templates, Chromium smoke and complete
  packaging.
- [Static worker-main Web](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43560488286):
  newly linked Debug/Release templates pass 16 physics/backend checks in both
  Chromium and Firefox. Both Release workloads complete six construction,
  movement and cleanup cycles with stable post-warm-up node/resource counts.

The static template SHA-256 values are:

- Release: `2e4e825facbcfd1cc1b58eedc282674174d25287d572e16c8cf726f71bff3e55`
- Debug: `f2e00e978f98edbe12ad10e3b979bde550c5cf6bb8381e178926196d18874be1`

The combined smoke fixture adds the submitted-result-frame fence. It passes
all 17 physics/backend/render-submission checks against those exact static
templates in both browsers and both targets. Ordinary Release passes all 17
checks plus a reload with the exact CI side module and template, including
Firefox HTTP 304 revalidation. Fixture/export receipts and inspected frames are
included with the qualification evidence. No physics assertions were relaxed.
The final integration merge `02f3c88` also passes
[native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43582081830)
and [ordinary Web CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43582081836).
Runtime inputs are unchanged from the separately qualified frozen binaries;
original compiler build manifests remain intact. Refreshed support documentation
is identified by `RELEASE_DOCUMENTATION.json`.

Large terrain construction and live shared-resource edits cost more. Adjacency
is within one mesh, not between separate terrain tiles. See the
[terrain tradeoff](box3d-terrain-evaluation.md#construction-tradeoff) and
[world-joint conventions](behavior-differences.md#ignored-joint-parameters).
Do not mix preview 4 native libraries or Web files with preview 3 templates.

These functional browser receipts use software graphics. Some inspected frames
retain missing glyphs despite all markers passing. WebKit's full-scene
scene/canvas shader failures also reproduce with official templates and
GodotPhysics without Box3D; WebKit acceptance still fails. Real-GPU visual and
performance acceptance, physical Android/iPhone, startup/frame/memory budgets
and background/resume remain open. See the
[capture investigation](web-capture-diagnosis.md) and
[release acceptance guide](release-qualification.md). Preview 3 remains available
for rollback; this release is still experimental, not production certification.

## Web preview 3 (2026-11-14)

The runtime source `c91a27b` combines live collision layer/mask refiltering,
live material updates and Godot-style mixing, staged joint setup and wake-up
fixes, corrected hinge impulse units, scaling warnings and ASan runtime CI.
It retains the original-maintainer Box3D pin `f36d061`; the newer mesh/terrain
dependency experiment is separate and is not included in this release.
In particular, preview 3 retains the old 512-triangle per-convex-body contact
cache and mesh-edge snagging reproduced by the new candidate's focused tests.
The general smoke does not cover those cases; see [mesh contact limits](behavior-differences.md#mesh-contact-limits-in-preview-3).

The [native pipeline](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43416087425)
passes all 46 tests on Linux x86-64, Windows x86-64 and universal macOS, plus
Godot 4.3 compatibility, Linux scalar UBSan runtime, macOS ASan runtime and the
separate ASan/UBSan compile/link check. The
[ordinary Web pipeline](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43416087703)
passes its Chromium smoke and complete package checks.

The [matching static workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/43544498126)
builds clean source `c91a27b`, then passes all 14 smoke checks in Release and
Debug in both Chromium and Firefox, with no captured errors. Both Release
workloads finish all six physics/cleanup cycles with stable post-cleanup node
and resource counts. These are Linux software-GL observations, not hardware
timing or whole-memory leak qualifications. The template SHA-256 values are:

- Release: `b1f29f03c13c90020e22a8d340b780b9107bf31de3f27d20215dcafe2b1b1639`
- Debug: `8c8b7d2d0358d16b8a496c5d251c629d91421de54dd2be49ea1c81efcf5c6aee`

All four smoke captures were inspected. Release Chromium shows readable final
PASS text and scene geometry. Release Firefox and Debug Chromium retain missing
glyphs, and Debug Firefox shows the initial overlay despite passing console
results. Their cause is unconfirmed; the captures are not clean rendered-frame
acceptance. Real-GPU browsers, WebKit, physical Android/iPhone, cold/warm startup,
sustained pacing, memory growth and background/resume remain open gates.

When moving from preview 2, revisit [material tuning](behavior-differences.md#physics-materials)
and [hinge motor limits](behavior-differences.md#hinge-motor-impulse-budget).
An unchanged motor impulse cap permits 60 times the previous maximum torque at
60 Hz and time scale 1. Preserve desired torque with
`max_impulse = desired_torque * actual_physics_step_seconds`.

The release retains original build manifests and unchanged runtime hashes.
`QUALIFICATION.json`, the qualification ZIP and `SHA256SUMS` identify the
matching artifacts and evidence. Refreshed support documentation is identified
separately by `RELEASE_DOCUMENTATION.json`; its revision does not replace the
runtime source recorded in the original manifests. ASan instruments the adapter
and Box3D, not the official engine or cached godot-cpp archive, and does not
establish native leak detection. Follow [release qualification](release-qualification.md)
before changing an application's coordinated immutable dependency pins.

## Hinge motor units candidate (2026-11-09)

Candidate `e644782e88512fecfe64166281bd143b24189909` adds the focused
[hinge impulse fix (#46)](https://github.com/bearlikelion/godot-box3d/pull/46) to
the integration feed. It uses the actual full physics step to convert an angular
impulse cap into native torque. See [motor units and retuning](behavior-differences.md#hinge-motor-impulse-budget)
before adopting it; the old direct torque mapping made the same numerical cap
60 times weaker at 60 Hz / time scale 1.

On the same macOS 15.7.1 x86-64 / Godot 4.7 host, all 46 downstream native tests
pass. The standalone upstream branch, using upstream's unchanged Box3D pin,
passes all 36 native tests. The new quantitative regression covers 30/60/120 Hz,
runtime time-scale changes, a rotated axis, live/zero caps, motor disabling and
reversal, and two dynamic endpoints. Eight strength cases fail on the previous
binary. Existing high-strength hinge fixtures were retuned to preserve their
original 100 Nm at 60 Hz; their assertions were not loosened.

The new impulse regression and the joint setup/limit/wake-up regression also
pass with the adapter and Box3D instrumented by AddressSanitizer. This is focused
sanitizer coverage, not a new full-suite ASan or leak-detection receipt.

A clean ordinary Web export of `23a156b` passes all 14 smoke checks in local
headless Chromium (12.633 seconds) and Firefox (85.988 seconds), with no captured
errors. Both frames were inspected and show readable PASS text and geometry.
The later sampling-bound change affects only the native regression, not the
tested adapter or Web fixture. The export manifest records all three fixture
hashes and the unchanged dynamic template hash listed below. The side module is
`625c59a3de160310d5a5e17bddb22d54e4b46e1d35d8d579b7431117aa2cc580`.
These contended/headless timings are not startup or hardware acceptance.

The previous `75ee90b` candidate's
[static qualification completed successfully](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42568959069),
but that does not qualify the new motor mapping. The new
[static workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42671462450)
and [ordinary Web workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42671461394)
initially reported GitHub internal server errors before their jobs could start.
The November 11 retries of both completed successfully. The
[native pipeline](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42671461380)
also completed successfully, including all 46 tests in each runtime job.
Upstream PR CI remains a separate receipt. These candidate results were later
superseded by preview 3's matching live-filter snapshot above.

## Advancing readiness candidate (2026-11-09)

Candidate `75ee90bcbb4484c54d426c4852e079db07f420ed` is on `integration/next`,
not in preview 2's frozen binaries. It adds live material updates and Godot-style
rough/absorbent mixing, joint setup/wake-up fixes, scaling diagnostics and macOS
AddressSanitizer runtime CI. The focused upstream submissions are
[#44](https://github.com/bearlikelion/godot-box3d/pull/44) and
[#45](https://github.com/bearlikelion/godot-box3d/pull/45).

On macOS 15.7.1 x86-64 with Godot 4.7, all 45 native tests pass both normally and
with the adapter and Box3D instrumented by AddressSanitizer. The official engine
and cached 4.3 godot-cpp archive are not instrumented. Runtime preload/init and
the instrumented library were checked separately. This is not a leak-detector or
whole-engine safety receipt. Both independent upstream branches also pass their
36-test native suites against upstream's unchanged Box3D pin.

A clean ordinary Release Web export of `75ee90b`, built with Emscripten 4.0.20
and the existing 4.3 bindings archive, passes all 13 checks in local headless
Chromium and Firefox. The added live material and joint scenarios finish inside
the existing 180-frame movement window. They reproduced a sleeping hinge stuck
at its old limit before the wake fix; native sleeping hinge, slider and pin
regressions now cover that behavior too.

The ordinary template hash remains
`ffe2600af69db329d8a68f5a4872b8d00ae2e4b0536d3a789bf4ee8182b2cac9`;
the candidate side module is
`f1d0130c799029ed4d7717abc198ae97b56b54bf2e8e43fabc7c728918467dc0`.
Chromium's first observation was 14.112 seconds; a separate three-load run
passed in 35.618 / 34.226 / 30.070 seconds with a ten-second final observation.
Firefox passed in 79.091 seconds. No errors were captured, and both final frames
had readable text and visible geometry. These deliberately contended-host
observations establish functionality, not startup improvement or hardware budgets.

Matching static qualification is running separately in
[this candidate's static workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42568959069).
The [ordinary Web CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42568954433)
and two jobs in [native CI](https://github.com/waskosky/godot-box3d-embedded/actions/runs/42568954415)
encountered HTTP 504 errors downloading Godot, before those jobs could test the
candidate; an ordinary Web retry hit the same download failure. Those are not
passing receipts. At this checkpoint, downstream `main` remains `6a4002c` and
preview 2 remains unchanged. Require complete cross-platform and matching static
results before promoting this candidate to the reviewed baseline.

The [terrain diagnostic](heightmap-geometry.md#bounded-construction-diagnostic)
records the bounded 65/129/257-grid construction measurements. Non-unit scaling,
world-anchored joints, hinge motor impulse/torque conversion, debug-contact
collection and hardware/device qualification remain separate work.

## Web preview 2 (2026-11-06)

The release freezes the already-qualified `47cc6a0` source. Native editor
libraries for Linux x86-64, Windows x86-64 and universal macOS come from the
[matching native pipeline](https://github.com/waskosky/godot-box3d-embedded/actions/runs/41268466894).
Its ordinary Web and static Debug/Release bundles retain the original build
manifests and binary/template hashes. Refreshed documentation is identified
separately in `RELEASE_DOCUMENTATION.json`, and the release ZIP checksums cover
that packaging. `QUALIFICATION.json` links the source, CI runs and artifact
hashes; the qualification ZIP retains the browser reports and captures.

The preview includes the large-surface motion fix below and the October 28
shape-cast corrections: clear casts return `[1.0, 1.0]`, initial overlaps are
ignored, and obstacles later in the sweep remain detectable. The independent
upstream shape-cast submission is [PR #43](https://github.com/bearlikelion/godot-box3d/pull/43).
The downstream focused regression replaces overlapping assertions in the older
query test; this test organization does not change the released binaries.

Using the exact CI-built static Release template, local headless Chromium
passes all eleven checks on the initial load and 20 reloads, followed by a
60-second observation without captured errors. The initial observation is
7.233 seconds to physics PASS; subsequent loads range from 5.683 to 6.350
seconds. The final settled capture has readable text and visible scene geometry.
These headless/software-rendered observations do not establish hardware budgets
or resolve the separate Linux CI glyph artifacts.

Headless Firefox 151 also completes all six workload cycles with stable cleanup
counts and no captured errors, using the same template with one requested
physics worker. First active workload is observed at 40.079 seconds in a fresh
context and 38.810 seconds after the unchanged smoke warms that context. The
workloads finish in 169.747 and 171.997 seconds under the existing 180-second
limit; the warm-up smoke itself passes all eleven checks in 31.607 seconds.
Loaded/final captures are readable and show completed cleanup. Both startup
observations exceed the provisional 10-second fresh / 5-second warm goals,
and both reports retain `hardware_timing_eligible=false`. Host load and headless
rendering prevent attributing these observations to an isolated solver cost.
Earlier incomplete runs remain in the record and are not reclassified.

The November 6 local hardware probe still cannot launch headed Chromium,
Firefox or WebKit on a blank page. No physical Android or Apple devices are
connected. Headless WebKit also times out during launch before loading Godot.
These environment limits leave hardware timing, visual acceptance
and physical-device qualification open; the earlier software-GL results remain
the release's established browser coverage.

## Large-surface motion refinement (2026-10-31)

The adapter now advances using witness separation along GJK's normal. This
prevents tangential closest-point error from inflating the gap, overshooting a
surface and discarding an otherwise valid native cast. It addresses
[upstream issue #41](https://github.com/bearlikelion/godot-box3d/issues/41);
the independent upstream candidate is [PR #42](https://github.com/bearlikelion/godot-box3d/pull/42).
Dependency pins and contact tolerances are unchanged.

Both upstream and downstream changed from 444 misses to zero in the same
3,920-query diagnostic sweep on Godot 4.7/macOS. The new focused regression
passes 768 cylinder/box checks against large boxes and world boundaries,
including floors, slopes, walls, ceilings and clear or separating motion.
All 42 downstream native tests passed locally. The upstream candidate passes
all 36 tests locally and in Linux/Windows CI, with a passing macOS CI build.

The ordinary Web pipeline passes all eleven Chromium smoke checks, including
54 large-surface queries, in 5.837 seconds. The updated fixture runs these
queries alongside the existing 180-frame movement scene, preserving its duration.
Local headless Chromium also passes all eleven checks using the official
Godot 4.7 dynamic-link template; its 38.913-second observation is not a startup
performance qualification.

The static workflow restored the engine compilation cache, rebuilt matching
archives and hosts, and passed every smoke check under Xvfb/software GL:

| Target | Browser | Physics smoke | Seconds to physics PASS |
|---|---|---|---:|
| Release | Chromium | All eleven checks pass | 6.095 |
| Release | Firefox | All eleven checks pass | 7.078 |
| Debug | Chromium | All eleven checks pass | 6.961 |
| Debug | Firefox | All eleven checks pass | 6.303 |

Both Release workloads complete all six construction/movement/cleanup cycles
with the active `Box3DPhysicsServer3D`, no captured errors and stable cleanup
counts of seven nodes and three resources. First active workload is observed
at 2.836 seconds in Chromium and 3.973 seconds in Firefox. Both reports mark
`hardware_timing_eligible=false`; these CI observations do not establish device
performance budgets.

The ordinary capture, four static smoke frames and both workload loaded/final
pairs were inspected. Release Firefox and Debug Chromium smoke captures still
show missing glyphs; the other smoke captures and both completed workload
captures have readable text. This repeats the earlier software-GL limitation
and is not visual acceptance on target hardware.

The retained manifest identifies clean source `47cc6a0`, the original
`erincatto/box3d` repository and the unchanged dependency tuple. The bundle
checksum and all six enclosed archive/template hashes were verified. The
static template SHA-256 values are:

- Release: `82e703175cfb0ab33cf138faa91099b63db5d7d9ce3ec88f6ba059d899fcbccf`
- Debug: `dad1635f86792f800ca5cec6b921bf1c03106643bd12900c6af9c7c4363c6e34`

The exported `smoke_test.gd` hash is
`fd75f6ad08c600bacffdab321a33cae7c04abc7bd718f7f2e092b8f1339b03dd`.
The workload fixture retains its earlier hash. Keep these receipts with the
browser results when selecting a deployment pin.

## Consistency refresh (2026-10-28)

Consistency candidate: `9a4c0daa603753888e469ec6cf2717b0b4693a9a`.
The [static workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40746990330), [native build and physics suite](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40746980906), and [ordinary Web pipeline](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40746981088) retain this earlier snapshot's separate qualification evidence.

The refresh aligns ray and Viewport-picking regressions with the focused
upstream candidates while preserving the fork's Box3D pin and heightmap mesh
fallback. Internal recovery rays retain initial hits; public shape casts
explicitly ignore initial overlaps. A no-hit `cast_motion()` now returns
`[1.0, 1.0]` rather than an empty result. Native checks also verify that ignoring
an initial overlap does not hide an obstacle farther along the path. The Web
scene covers unobstructed and initially overlapping shape casts in its existing
direct-query check.

All 41 native tests passed locally on Godot 4.7/macOS and in CI on Linux,
Windows and macOS, plus the Godot 4.3 compatibility and UBSan runs. The combined
ASan/UBSan build also passed (build coverage, not an ASan runtime claim).
Ordinary Web CI passed all ten Chromium smoke checks in 5.642 seconds and
produced its package; its captured result text and scene geometry were inspected.

Static Web CI restored the engine compilation cache, rebuilt the matching
archives/hosts, and passed all four smoke runs under Xvfb/software GL:

| Target | Browser | Physics smoke | Seconds to physics PASS |
|---|---|---|---:|
| Release | Chromium | All ten checks pass | 5.469 |
| Release | Firefox | All ten checks pass | 5.418 |
| Debug | Chromium | All ten checks pass | 4.277 |
| Debug | Firefox | All ten checks pass | 4.868 |

Both Release workloads completed six construction/movement/cleanup cycles with
the active `Box3DPhysicsServer3D`, no captured errors and stable cleanup counts
of seven nodes and three resources. First active workload was observed at
1.693 seconds in Chromium and 2.879 seconds in Firefox. Both reports explicitly
mark `hardware_timing_eligible=false`; these are CI observations, not device
performance budgets.

All four smoke frames and both workload loaded/final pairs were inspected.
The final workload frames show completed cleanup with readable text. Missing
glyphs recur in Release Firefox and Debug Chromium smoke captures, while the
other two smoke captures are readable. This is not isolated to Firefox and
does not establish hardware visual acceptance. Capture timing versus a
rendering defect still needs a controlled comparison.

The retained manifest identifies clean source `9a4c0da`, the original Box3D
repository and unchanged dependency pins. The bundle checksum and enclosed
artifact hashes were verified. Tested template SHA-256 values are:

- Release: `fdfcef88cd7976157f5868136c2bfd4e49f6c949b9b0cb03d0b7fdde739c36e2`
- Debug: `4caecb6e0ad75d8e0d1cd11b64be5db90035514b411c3900d6cb102079018996`

The exported `smoke_test.gd` hash is
`61a2548d39d89971f39af896ed9859317ec59cd94d3fe53029a9fc1351428415`;
the unchanged workload fixture retains the hash recorded below. Documentation
follow-ups do not replace this exact tested source/artifact identity.

## Earlier automated static results (2026-10-25)

Automation source: `ddcb1659b9adc707f83fb5fd821da85e20f5f5fd`.
The earlier [static workflow](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40242243192), [native build and physics suite](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40242243167), and [ordinary Web pipeline](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40242243207) retain that source's separate qualification evidence.

The initial [Linux static run](https://github.com/waskosky/godot-box3d-embedded/actions/runs/40237979182) built both hosts and passed Release Chromium's ten checks. Headless Firefox could not create a WebGL2 context (`AllowWebgl2:false`), so it never started Godot. The retry uses headed browsers under Xvfb with an explicit Mesa software-rendering configuration. Its results remain ineligible for hardware timing claims.

The retry passed on source `ddcb165`. Both compiled templates, their matching static archives, dependency versions and build flags are recorded in the retained `BUILD_MANIFEST.json`. Engine compilation was restored from the previously saved cache; both targets still ran their archive build and SCons dependency checks.

| Target | Browser | Physics smoke | Seconds to physics PASS |
|---|---|---|---:|
| Release | Chromium | All ten checks pass | 7.369 |
| Release | Firefox | All ten checks pass | 9.531 |
| Debug | Chromium | All ten checks pass | 7.497 |
| Debug | Firefox | All ten checks pass | 6.641 |

Both Release workloads completed all six construction/movement/cleanup cycles, reported the active `Box3DPhysicsServer3D`, and retained stable node/resource cleanup counts. Neither captured an engine/browser error. First active workload was observed at 3.102 seconds in Chromium and 4.647 seconds in Firefox; these are single CI observations, not device startup budgets.

All four smoke frames and both workload loaded/final frames were inspected. Three-dimensional geometry and completed workload cleanup were visible. Firefox's software-rendered captures showed incomplete text/glyph updates despite passing console checks; those captures do not establish visual acceptance on target hardware. A persistent rendering defect versus capture timing still needs investigation on a settled, hardware-rendered frame.

The tested CI template hashes are:

- Release: `973eb4f48852cf30a88ada03346e7b6c118a053d0e7f32f09bf06a198b91e08d`
- Debug: `61fd4c2312584f41e9d3056b4b53f500f7fd08f1b3b6ead555e2f3ef6b0b9c29`

These results qualify bounded physics behavior and cleanup under the stated software-GL configuration. They do not replace the local observations below or establish hardware frame pacing, total live memory, visual correctness, or mobile acceptance.

## Workload routing

The first standalone worker-main workload attempt ran the ordinary smoke instead of the requested workload. In this host, `JavaScriptBridge.eval()` reads the worker's URL and globals. The workload flag belongs to the browser page.

The candidate reads page query parameters and publishes status through Godot's proxied `JavaScriptBridge.get_interface()` objects. The runner still requires the full six-cycle result and stable cleanup; an ordinary smoke PASS cannot satisfy that check. Physics construction and assertions were unchanged by this routing fix. Export manifests retain these fixture hashes:

- `smoke_test.gd`: `a763c33812e8a48b68266c8b5cf7c21e57b8afe636ab95333d68d25b292445da`
- `stress_test.gd`: `1c56d4da45325e67b6a7a50bd1907b384d2ea516553fa6adb60b3055895920bb`

## Local comparison (2026-10-25)

These exports used source `18fc237e80b87f55bc41b2573b6f615adcb032ae`. The later automation candidate changes CI display configuration and runner options; its C++ physics adapter and fixture assertions are unchanged.

The representative workload creates 16 characters, 128 rigid bodies and two 65 × 65 terrain owners. Each run requests six ten-second active periods with world construction and cleanup between them. The same scene and assertions were exported for both host profiles; only the requested physics worker count differs.

The host was macOS 15.7.1, x86_64, with four physical/eight logical CPU cores and Playwright 1.61.0. Chromium 149 used SwiftShader; Firefox 151 reported an Intel-family renderer. The host had competing activity, with observed one-minute load averages from 7.8 to 26.0. Headed browsers could not launch even a blank page. All measurements below are headless and have `hardware_timing_eligible=false`.

Before measuring, provisional desktop goals were recorded: first active workload within 10 seconds for a fresh context and five seconds after warm-up; frame p95 within 20 ms and p99 within 33.4 ms; active page-timer p99 within 50 ms. Functional acceptance separately requires all six cycles and stable post-warm-up cleanup.

| Browser | Profile | Workers requested | Fresh first active (s) | Warm first active (s) | Workload result |
|---|---|---:|---:|---:|---|
| Chromium | Ordinary extension | 1 | 4.136 | 3.417 | Both runs pass 6/6 cycles and cleanup |
| Chromium | Static worker-main | 1 | 4.327 | 2.706 | Both runs pass 6/6 cycles and cleanup |
| Chromium | Static worker-main | 4 | 4.505 | — | Passes 6/6 cycles and cleanup |
| Chromium | Static worker-main | 8 | 4.280 | — | Passes 6/6 cycles and cleanup |
| Firefox | Ordinary extension | 1 | 51.059 | 52.589 | Timeouts after 5/6 and 4/6 cycles |
| Firefox | Static worker-main | 1 | 70.190 | 47.438 | Both time out after 4/6 cycles |
| Firefox | Static worker-main | 4 | 69.161 | — | Timeout after 3/6 cycles |
| Firefox | Static worker-main | 8 | 51.229 | — | Timeout after 5/6 cycles |

All six Chromium runs completed with no captured engine/browser errors and stable node/resource cleanup after the first-cycle warm-up. All six Firefox runs exceeded the unchanged 180-second limit. No physics failure was reported before those timeouts, but partial cycles do not pass lifetime acceptance. Selected loaded and final frames were inspected, including a Chromium completion and Firefox's incomplete cleanup state.

Fresh means a new browser context, not a flushed operating-system cache. Warm means the unchanged ten-check smoke first passed in the same browser context, followed by workload navigation. Each startup cell is one observation, and first active is a polled workload state rather than first useful frame or isolated compilation time.

## Local follow-up (2026-10-28)

This diagnostic reused the earlier `18fc237` static single-worker export, not
the newer consistency candidate. Playwright 1.61.0 was retained on the same
macOS host. Firefox, Chromium and WebKit all timed out launching a blank headed
browser within 15 seconds, before any Godot or physics code loaded. The browser
session issue remains unresolved; unrelated host processes were left alone.

Headless Firefox 151 passed all ten smoke checks in 47.675 seconds. A capture
taken three seconds after completion had readable text and visible scene
geometry. The workload's loaded/final captures also had readable text, but its
final capture was an incomplete cleanup state, not a completed six-cycle run.
These local captures do not reproduce the earlier Linux software-GL glyph
artifacts, and do not establish whether those artifacts were persistent or
capture-timing related.

The unchanged 180-second workload deadline was exceeded again. First active
workload was observed at 83.932 seconds, with one-minute host load averages
of 14.1 at start and 24.4 at finish. No physics assertion failure was observed
before timeout, but partial progress is not a passing workload result. The
Intel-family renderer identification does not make this contended, headless
run hardware-timing eligible. Startup, frame pacing and visual acceptance
still need an idle host with a working headed browser.

## Interpretation and remaining gates

The local runs do not establish the frame-pacing budget. After the first cycle, worst per-cycle frame p95 ranged from about 252–349 ms in the ordinary Chromium runs and 271–744 ms in static Chromium runs. The renderers, host contention and screenshot overhead preclude a hardware capacity claim. Increasing physics workers did not produce a dependable improvement in this environment.

Page scheduling was better in the single-worker static observations: fresh-context active timer p99 was about 286 ms versus 535 ms for ordinary Chromium, and 36 ms versus 162 ms for ordinary Firefox. These are limited, contended observations; a 20 ms page timer is not an input-to-display latency test. The Firefox static workload remained incomplete, and startup was not consistently improved by static embedding.

Retain raw JSON, export manifests, template hashes and screenshots with these results. The local Release template SHA-256 was `c19dfcbceb3fdc2bf7bd7055b56a64abde4196bf87d9373c58f60ee49ca9bf34`. CI builds have their own manifests and hashes; do not substitute this local artifact for a CI-built host.

The next performance investigation should profile Firefox startup and long frames on an otherwise idle host with a working headed browser, measuring compilation, rendering, page input and actual physics work separately. The current observations do not isolate a Box3D solver defect or certify a leak-free process. Wasm capacity and browser heap samples do not include all live native/GPU allocation.

Physical Android/Chrome and iPhone/Safari, WebKit, background/resume, application-specific controllers/terrain, and sustained performance/memory budgets remain separate gates. Follow [release qualification](release-qualification.md) before changing an application's immutable deployment pin.
