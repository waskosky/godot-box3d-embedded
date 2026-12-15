# godot-box3d-embedded

This is [waskosky's downstream fork](https://github.com/waskosky/godot-box3d-embedded) of [bearlikelion/godot-box3d](https://github.com/bearlikelion/godot-box3d). It integrates [Erin Catto's Box3D](https://github.com/erincatto/box3d) with Godot's `PhysicsServer3D`, keeping ordinary Godot physics nodes and scenes usable.

The repository name distinguishes this fork. Projects still use the `addons/godot-box3d/` addon directory and the `Box3D Physics` backend; runtime identifiers and APIs are unchanged.

We maintain static embedding into custom Godot Web templates, application execution in a Web Worker, and the build tools and host patches needed for that configuration. General physics improvements continue to be offered upstream as focused pull requests. The upstream project's original motivation and development history belong to its author; see its [README](https://github.com/bearlikelion/godot-box3d#readme).

**Status: experimental.** Passing regressions establish a development baseline. Device support, startup latency, sustained frame pacing, and memory budgets require qualification for the application using the backend. See [physics readiness](docs/physics-readiness.md) and [release qualification](docs/release-qualification.md).

**Maintained native engine:** builds from this branch pin
[waskosky/box3d](https://github.com/waskosky/box3d), our maintenance fork of
Erin Catto's engine. Native fixes are maintained and tested there without waiting
for upstream acceptance. The thin-surface CCD response correction is part of
that source; CMake and SCons compile it directly, without a patching overlay.
See [the correction and regression scope](docs/ccd-response.md).
**Preview 5 and newer include this correction.** Earlier binaries are unchanged
and still affected. Do not combine an old static template with a new addon.

## Start with Godot 4.8

Use [Godot 4.8 stable](https://godotengine.org/download/archive/4.8-stable/) and
the matching desktop addon and Web artifacts from [one row of the build record](docs/web-preview.md#godot-48-and-terrain-queries).
For a standard project, follow the [Web quick start](WEB_QUICKSTART.md).
For a threaded application loop, use the [embedded templates](docs/static-embedding.md).
The desktop extension still targets the Godot 4.3 API. That is a compatibility
floor, not a reason to use a 4.3 editor to export a 4.8 template.

## Try the prebuilt Web preview

The published preview below is the older **4.7** option. Keep it separate
from 4.8 projects, including when upgrading an existing export.

Use **Godot 4.7** with [Web preview 8](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.8). Install its [native editor addon](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/godot-box3d-embedded-native-editor.zip) by copying `addons/godot-box3d/` into your project, then select **Box3D Physics** and the Compatibility renderer.

For worker-main execution, download the [static Web bundle](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/godot-box3d-embedded-static-web.zip) and follow [static embedding](docs/static-embedding.md#use-the-prebuilt-preview) to select its Debug/Release templates. For an ordinary extension export, use the [ordinary Web bundle](https://github.com/waskosky/godot-box3d-embedded/releases/download/v0.2.7-embedded.8/godot-box3d-web-release.zip) and [Web quick start](WEB_QUICKSTART.md). Keep the files from the same release together and verify the accompanying checksums.

Preview 8 preserves motion and sleep across body pooling/space changes, corrects persistent-load waking, sleeping callbacks and mass/inertia reporting, and reduces redundant fixture, terrain, query and per-step work. Read the [migration notes](docs/behavior-differences.md#upgrading-to-preview-8) if gameplay relied on the old lifecycle behavior. Each package records the exact runtime source and native engine pin; refreshed documentation does not relabel older binaries as newly compiled.

The [qualification record](docs/web-preview.md#web-preview-8) includes native/sanitizer coverage and Chromium/Firefox functional results. These do not certify pixel correctness, app-specific performance budgets, WebKit/Safari, or physical mobile devices. [Preview 7](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.7) remains available for rollback.

When upgrading from preview 2, revisit [material tuning](docs/behavior-differences.md#physics-materials)
and [hinge motor limits](docs/behavior-differences.md#hinge-motor-impulse-budget).
An unchanged motor cap now permits 60 times the previous maximum torque at
60 Hz and time scale 1. To preserve a previous torque setting, use
`max_impulse = desired_torque * physics_step_seconds`. Scaling remains unsupported;
the new warnings do not add scaling support. Preview 4's terrain upgrade fixes
the reproduced dense-mesh support and internal-edge cases, but large terrain
construction and shared-resource edits cost more. Adjacency is within a mesh,
not across separate terrain tiles. [Preview 3](https://github.com/waskosky/godot-box3d-embedded/releases/tag/v0.2.7-embedded.3)
remains available for rollback with its [documented mesh limitations](docs/behavior-differences.md#mesh-contact-limits-in-preview-3).

## Choose a Web build

| Profile | How Box3D is loaded | When to use it |
|---|---|---|
| Ordinary Web extension | A Wasm side module, using official Godot 4.8 dynamic-link templates | Start here for a normal addon export; follow the [Web quick start](WEB_QUICKSTART.md). |
| Static worker-main host | Box3D and godot-cpp archives linked into a custom Godot template | Use when the application's main loop must run in a worker; follow [static embedding](docs/static-embedding.md). |

For the ordinary Web profile, enable **Extensions Support**, disable **Thread Support**, select **Box3D Physics**, and use the Compatibility renderer. Fork builds and snapshots are listed in [this repository's Actions](https://github.com/waskosky/godot-box3d-embedded/actions) and [Releases](https://github.com/waskosky/godot-box3d-embedded/releases); check that the chosen artifact contains the required native editor and Web libraries. Upstream release addons remain available from [upstream Releases](https://github.com/bearlikelion/godot-box3d/releases), with their own feature set and dependency versions.

## Why maintain static embedding downstream?

Our goal is to keep the surrounding browser page responsive while the application loads and runs. The browser owns the DOM and page UI on its main thread. With `proxy_to_pthread=yes`, Godot's application main loop runs in a Web Worker. Physics worker threads are a separate setting; enabling them alone does not move the application's main loop.

At the [pinned Godot 4.8 revision](https://github.com/godotengine/godot/blob/6b1d9928daae3867beddb1110a99468b4b09cf34/platform/web/detect.py#L276-L279), `dlink_enabled=yes` disables `proxy_to_pthread`. We therefore link the existing Box3D extension and its matching godot-cpp archive into a host template with dynamic linking disabled, then register it through Godot's function-based GDExtension loader. The [small host module](examples/godot_static/box3d_static) shows that registration without rewriting the physics adapter as an engine module.

This choice couples the backend to a custom template, exact dependency versions, thread deployment requirements, and host rendering behavior. Builds take longer and the host owns its release and rollback artifacts. Moving the main loop does not guarantee faster downloads, shorter startup, or responsive in-game menus during a blocking operation. Those benefits and costs must be measured in the actual application.

The upstream maintainer [prefers a small Web build](https://github.com/bearlikelion/godot-box3d/pull/26#pullrequestreview-5641515889) using the existing CMake project and official templates. That is a useful general-purpose support model. This fork carries the additional host configuration and its maintenance burden. The optional [WebGL readback patch](docs/web-worker-readback.md) applies to the documented proxied-context arrangement; it is not a change to Box3D's physics behavior.

## Branches and contributions

- `main` is the reviewed downstream baseline and the default starting point for this fork. Static-host qualification is recorded separately from ordinary extension CI.
- `integration/next` is the advancing feed for features and experiments. Development consumers can follow it; deployments should retain an immutable, qualified commit and its artifacts.
- `upstream/main` is the Git remote-tracking reference for bearlikelion's project. Upstream pull requests start from that reference and contain only their focused change.

Downstream `main` periodically promotes a tested integration snapshot. Keep baseline fixes and documentation in `integration/next` too. We track Godot, godot-cpp, Emscripten, and our maintained `waskosky/box3d` engine fork in [dependencies.lock](dependencies.lock). The native submodule and build scripts pin the same full commit; they do not follow a moving branch during builds. Consumer-specific application code and deployment configuration are maintained by their hosts.

Native engine fixes land in `waskosky/box3d`, pass its focused regressions and
native suite, then are pinned and qualified here for ordinary and static Web.
`erincatto/box3d` remains the original project and a source of reviewed updates,
not a dependency on upstream accepting our fixes. Upstream reports and any
eventual contributions are separate from our ability to ship a validated fix.

When updating an existing checkout, synchronize the dependency URL before
initializing the pinned commits:

```sh
git submodule sync --recursive
git submodule update --init --recursive
scripts/bootstrap_dependencies.sh --check
```

## Physics support

The fork covers rigid/static/kinematic bodies, areas, direct queries, character motion, pin/hinge/slider joints, and primitive, convex, trimesh, heightmap, world-boundary, and query-only separation-ray shapes. Focused regressions cover shared resources, terrain and contact geometry, animated platforms, and rigid-body behavior.

The current preview also supports one-body world anchors for
pin, hinge and slider joints, including deferred space attachment and safe
endpoint teardown. See its [matching native/Web qualification](docs/world-joint-qualification.md)
and [joint conventions](docs/behavior-differences.md#ignored-joint-parameters).
These additions are not in the retained preview 3 binaries.

Read [behavior differences](docs/behavior-differences.md) before adopting it. Unsupported joints, soft bodies, concave sensor visitors, scaling restrictions, and remaining qualification gates are explicit in the [readiness guide](docs/physics-readiness.md). General installation and native build instructions are in [installation](docs/installation.md) and [building](docs/building.md).

## License and credit

MIT; see [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The upstream Godot adapter is maintained by [bearlikelion](https://github.com/bearlikelion/godot-box3d), Box3D by [Erin Catto and contributors](https://github.com/erincatto/box3d), and Godot/godot-cpp by their respective contributors. The adapter takes structural inspiration from [godot-jolt](https://github.com/godot-jolt/godot-jolt).
