# Web result capture and remaining text artifacts

The smoke runner distinguishes a physics result from a submitted result frame.
After writing its final status, the fixture waits for a process frame and two
`RenderingServer.frame_post_draw` signals before printing
`Smoke result frame submitted`. The runner requires that marker and records its
time separately from the console physics PASS. This avoids taking a successful
capture solely because a console message arrived before the overlay was drawn.
It is a render-submission fence, not a pixel-correctness or hardware certificate.

Each load retains its HTTP status and required checks. Firefox can return HTTP
304 for a successful cached navigation. That status is accepted only alongside
every fresh backend, physics and frame marker; engine/browser errors still fail.
Before this correction, a reproduced reload passed every check but failed solely
because Playwright's `response.ok` excludes 304.

## Godot 4.8 local Firefox control

On Intel macOS, Playwright 1.65.2 / bundled Firefox 159 lost the game
canvas's WebGL context with the [ordinary Release export](web-preview.md#godot-48-and-terrain-queries).
The official 4.8 template reached backend activation in headless runs
with default and forced WebGL settings. Neither completed the checks.
A windowed run reported all 32 markers in about 54 seconds but produced
the same black capture and context-loss warning. Do **not** count it as
a working rendered export.

The official template and scene with GodotPhysics3D and no extension
produced the same warning and black capture. The source-built 4.8
dynamic template also lost the context. Repeating the no-extension
control with the installed Godot 4.7 editor and matching 4.7 template
produced the same event and an identical screenshot hash. Neither
Box3D nor the 4.8 upgrade is required to trigger this local failure.
It does not isolate a cause in Firefox, the OS graphics stack or Godot.

The smoke and workload runners now listen for `webglcontextlost` on the
game canvas before loading the application. They treat loss as an error,
even if the physics markers arrive. The check rejected both local Firefox
exports and passed a fresh load and reload of the unchanged official
Release export in Chromium. It does not check every pixel or detect
missing glyphs. Qualify the actual browser and hardware before deployment.

## Functional capture qualification

Clean fixture source `c1ebc5959b30ba2275136dac7fdc8ad9353dfa0e` passes all
15 physics checks plus the new submission marker in both Chromium and Firefox
with the qualified terrain Release and Debug static templates. The four frames
were inspected: two have complete text and two retain missing glyphs. The engine
code is unchanged from their clean build receipt `e82d039`; template hashes are
listed in the [terrain qualification](box3d-terrain-evaluation.md).

The final unbatched ordinary fixture also passes both browsers with an additional
load, including Firefox's 200/304 sequence. Every load records its own checks;
no physics assertions or movement windows were loosened for this change.

WebKit 26.4 now launches locally, but its ordinary physics run fails during
Godot GLES3 scene/canvas vertex-shader compilation, before physics acceptance.
That is a failed WebKit qualification, not a passing backend startup and not
evidence of a Box3D solver defect.
The full fixture with official templates and GodotPhysics, without Box3D,
reproduces the same scene/canvas shader errors. The official-template Box3D
control can print physics PASS when allowed to continue despite those errors;
the overall run still fails. A simple label-only control renders, and headed
WebKit also fails the full fixture. This is not merely a browser-launch failure
and has not been isolated to a particular renderer/driver defect.

## Bounded investigation, November 14

Local ordinary Release Web checks used official Godot 4.7 and Playwright 1.60.0.
The tested terrain side module was
`0afa4735e145aa8b062b29a3853e19e48213cc0db4eb826b2a5ec7a07f19e713`.
The custom dynamic-link template was
`3f0ee7c6a4e3813b4ab266a1eead55ed5dcb91b84c2f5736b6dc05f69ed5d08d`.

| Case | Observed result |
| --- | --- |
| Box3D scene, custom template, headless Chromium/Firefox | Physics passes; some captures have missing glyphs. |
| Same export, captures immediately and after 0.5, 2.5 and 12.5 seconds | Waiting alone does not consistently repair the text. |
| Label-only control, official non-threaded template, no Box3D | Inspected Firefox captures have complete text. |
| Label-only control, custom dynamic-link template, no Box3D | Inspected Firefox captures have complete text. |
| Full fixture with GodotPhysics and official template, no Box3D | Inspected Firefox text is complete; expected Box3D-specific physics/backend checks fail. |
| Box3D scene, official dynamic-link template | One inspected Firefox run has complete text and physics PASS; not proof of a general fix. |
| Batched status writes plus frame fence | Initial frames are complete; repeat captures reproduce missing text. Batching was therefore removed. |
| Headed Firefox on this macOS host | A run reaches all physics/frame markers and its inspected frame has complete text; not device/performance qualification. |

The underlying text defect has **not** been isolated to the physics adapter,
font layout, template build, browser driver or readback path. Do not infer a
solver memory defect from these screenshots, or claim that a frame fence fixes
the persistent glyph loss. Native sanitizers and browser physics checks remain
separate evidence. The headed run also does not qualify Chromium's SwiftShader
timing as hardware performance, or turn headless graphics flags into a GPU check.

Local investigation receipts and frames are retained under
`build/capture-diagnosis/`. The ordinary baseline export manifest, control
projects and template/source hashes are retained alongside them. Published
preview 3 remains unchanged. Real-GPU visual acceptance, repeated headed runs,
WebKit, physical mobile devices and background/resume remain open gates.
