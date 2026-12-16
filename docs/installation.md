---
title: Installation
---

# Installation

## Requirements

- Godot 4.3 or newer (the demo project targets 4.8)

## From a release

For this fork, use a matching addon from [fork Releases](https://github.com/waskosky/godot-box3d-embedded/releases) when available or the [build workflow artifacts](https://github.com/waskosky/godot-box3d-embedded/actions). Upstream addons are separately available from [upstream Releases](https://github.com/bearlikelion/godot-box3d/releases). Copy `addons/godot-box3d/` into your project:

```
your-project/
  addons/godot-box3d/
    godot-box3d.gdextension
    bin/
      libgodot-box3d.so      (Linux)
      godot-box3d.dll        (Windows)
      libgodot-box3d.dylib   (macOS)
```

For Godot 4.8, download the [preview 9 native editor addon](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.9/godot-box3d-embedded-native-editor.zip).
For a [4.8 development snapshot](web-preview.md#godot-48-and-terrain-queries),
copy [the addon descriptor](../test_project/addons/godot-box3d/godot-box3d.gdextension)
from that checkout into the layout above. Download `godot-box3d-Linux` or
`godot-box3d-Windows` from the matching **Build** run and place the library
in `bin/`. For macOS, [build locally](building.md) from the same revision;
neither of the first two 4.8 builds has a hosted macOS artifact.

Then set **Project Settings → Physics → 3D → Physics Engine** to `Box3D Physics` and restart Godot.

The restart is required: the physics server is constructed once during engine startup, so changing the setting has no effect until the process restarts.

## Worker threads

The solver is multithreaded and defaults to one worker per physical core (efficiency cores and hyperthreads are excluded, since they slow the solver's synchronised stages down).
To override it, set `physics/box3d/worker_count` (visible with Advanced Settings on) to an explicit count; `0` means auto.
Worker count changes also need a restart, and simulation results are identical at any worker count.
The supported no-thread Web profile always uses one worker, regardless of this setting.

## Length units

Box3D's internal tolerances (contact slop, speculative distance, AABB margins) assume one unit is one meter.
If your game uses another scale, set `physics/box3d/length_units_per_meter` to the number of units in a meter, for example `100` for centimeters.
This also needs a restart.

## Platform support

| Platform | Status |
|---|---|
| Linux x86_64 | Tested |
| Windows x86_64 | Tested |
| Web dynamic/no-thread (wasm32) | CI Chromium smoke; local Firefox/WebKit qualification recorded per candidate |
| Web static/worker host | Host-owned template; qualify exact physics source, patches and compiler flags |
| macOS arm64/x86_64 | Universal binary; CI runtime-tests the hosted runner architecture |

macOS is a work in progress. Release artifacts contain a universal arm64/x86_64 library and CI runs the headless physics suite on the hosted runner architecture. The other slice is compile-checked only, and the library is not notarized, so Gatekeeper may block it.

Physical Android Chrome and iPhone Safari remain separate acceptance gates.
See [release qualification](release-qualification.md) before promoting a build.

## Verifying it loaded

The setting records what you *asked* for, not what actually loaded, so reading it back is not a real check. Print the active server instead:

```gdscript
func _ready() -> void:
	print(ProjectSettings.get_setting("physics/3d/physics_engine"))
	print(PhysicsServer3D.get_class())
```

If the extension failed to load, Godot silently falls back to `GodotPhysics3D` and logs a warning at startup. A missing or mismatched library is the usual cause, so check the console output first.

## Uninstalling

Set the physics engine back to `DEFAULT`, restart, then delete `addons/godot-box3d/`. Scenes need no changes, since they only ever used stock Godot nodes.
