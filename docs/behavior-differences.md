---
title: Behavior differences
---

# Behavior differences

Places where the underlying engine or current adapter behaves differently from Godot's built-in physics.

How `CharacterBody3D` recovers from overlaps is covered separately in [Character motion recovery]({{ '/character-motion/' | relative_url }}).

## After preview 9 (`integration/next`)

- A collision exception filters the pair without joining their sleep groups.
  A moving owner no longer keeps distant objects awake just because they
  ignore it. Real joints and contacts still connect the bodies. Removing a
  support via an exception can wake its rider, and removing the last blocker
  lets stationary shapes collide again. Repeating a joint's current collision
  setting no longer wakes the endpoints.
- Requesting sleep on a rigid body stops **that body**. If a joint or contact
  connects it to another moving body, the solver can move it again. The group
  sleeps immediately only if every rigid member requests sleep before the next
  physics step and any kinematic supports are stationary and allow sleep.
  A moving or rotating platform keeps running. Isolated bodies still
  sleep immediately, and normal automatic sleep is unchanged.
- Applying an **exactly zero** impulse, force or torque, or adding zero to a
  constant load, no longer wakes sleepers. Use `sleeping = false` if the wake
  itself was intentional. Tiny nonzero additions still work; setting a
  constant force or torque to zero still clears it without waking the body.

### Opt-in impacts and water

These methods are specific to the Box3D server. Check
`PhysicsServer3D.has_method(&"box3d_body_take_hit")` before use with other
backends. A script can enable a body once and poll in its physics callback:

```gdscript
# In _ready() on a RigidBody3D:
PhysicsServer3D.call("box3d_body_set_hit_events_enabled", get_rid(), true)
# In _physics_process():
var hit: Dictionary = PhysicsServer3D.call("box3d_body_take_hit", get_rid())
if not hit.is_empty():
    print(hit.approach_speed, hit.velocity_at_position)
```

Only the strongest confirmed hit of the last completed physics step is
available. Reading consumes it. Disabling or leaving the space clears it.
`normal` points toward this body. `position` is the world-space midpoint
of the two incoming contact anchors, before the bodies move during the
solve. It is not an exact time-of-impact calculation. `collider` is the
other RID and `approach_speed` is the positive closing speed in m/s.
`linear_velocity` (center of mass), `angular_velocity` and
`velocity_at_position` use incoming motion. The same fields prefixed with
`collider_` describe the other side. Point velocities include rotation at
the solver's incoming contact anchors. Use `approach_speed` for impact
severity; don't reconstruct it from the reported world point and the bodies'
already-stepped transforms. These are impact snapshots, not live
contact monitors. Queries and nonphysical sweeps do not emit them.

For water, call `box3d_body_apply_buoyancy(body_rid, normal, point, density,
current, linear_drag, angular_drag, wake)` each physics tick after the first
nonzero step. Use a unit world normal pointing out of the water, a point on
its plane, world current in m/s, and nonnegative density and drag. For
example, density 1 balances a fully submerged 1 m³ box of mass 1. Each
enabled sphere, capsule or convex hull displaces fluid independently;
overlapping shapes count twice. Call once per body per step: all submerged
shapes share a drag limit relative to the current, independent of lift.
Water bounds and membership belong to the caller.

The active space queues the water parameters and the body's effective
gravity (including area overrides and gravity scale) at the call. It evaluates
submersion, wake and drag at the start of the next step using that step's
duration, even when leaving slow motion. A zero-duration step drops the
request. Detaching, transferring or freeing the body invalidates it.

Godot handles this timing automatically. Native callers using variable steps
should call `b3World_SetFluidTimeStep(world, dt)` once before submitting wind
or buoyancy jobs, with the upcoming full step in seconds. Otherwise the
previous duration is used. Use the matching native player for recordings
with this hint (v9.17); older v9 players skip it. Replay pre-v9 recordings
with their original engine. This does not affect Godot scenes.

## Upgrading to preview 9

- Export with **Godot 4.8**. Replace the desktop addon and both Web profiles
  you use, then regenerate the export together. The older preview 8 is for
  4.7. Do not combine an older PCK or Wasm side module with a new host.
- A front-facing terrain ray can now hit exactly at the end of its segment.
  Near-axis capsule rays can hit the side before a farther collider. Recheck
  code that compensated for misses by extending its rays.
- Small rotations on convex, mesh and heightmap attachments now affect the
  actual geometry even with zero translation. Large surfaces magnify this.
- Live axis-lock changes wake affected sleepers. This preview retains the
  baseline native locks, not the experimental constraint implementation.
  See the [branch comparison](benchmarks.md#preview-9-axis-lock-comparison).
- Godot 4.8's [reusable results](#reusing-results-in-godot-48) are optional;
  existing direct queries remain supported.

## Upgrading to preview 8

Replace the native addon and Web templates/side modules together; preview 7's
templates do not contain these fixes. Runtime identifiers and export settings
are unchanged. Gameplay should account for the following corrected behavior:

- Removing/re-adding, disabling/re-enabling or transferring a rigid body preserves
  its current simulated velocity and sleep state. Pooling code that wants a reset
  must explicitly set velocity/sleep rather than relying on detachment to reset it.
- Explicit non-negligible persistent-force/torque setters wake a sleeper, even
  when writing the same value. In previews 8 and 9, additive force/torque APIs
  also wake for zero additions. Clearing a setter to zero does not wake;
  steady integration itself does not repeatedly wake a settled body.
- Direct force-integration callbacks stop on settled sleepers, with final sleep
  notifications retained. Do not use `_integrate_forces()` as an always-running
  timer for a sleeping body; wake it explicitly when work should resume.
- Initial placement under a translated parent preserves configured sleep.
  Changing the pose of an already-attached sleeping rigid body still wakes it.
- Area gravity uses native force/substep integration, not a per-tick velocity
  adjustment. Recheck tuning that compensated for the old damping behavior;
  fields do not accelerate static/kinematic bodies or repeatedly wake sleepers.
- Automatic/partial custom inertia, shifted centers of mass and direct-state
  world inertia are corrected. Recheck custom rotational tuning that compensated
  for previously incorrect mass properties. Unchanged setters retain custom/reset
  semantics while avoiding unnecessary fixture/mass reconstruction.

See [body lifecycle qualification](physics-readiness.md#body-lifecycle-and-sleep-contracts)
and [mass-property qualification](physics-readiness.md#mass-property-corrections-after-preview-7)
for exact scope. These fixes do not promise identical trajectories to another solver.

## Advancing integration behavior

### Building compounds and applying forces

For a new compound, add the `CollisionShape3D` children **before** adding
their parent to the scene tree. With `PhysicsServer3D`, add the shapes before
`body_set_space()` or `area_set_space()`. The adapter then builds the fixtures
and computes mass or extents once. This matters most for large rigid bodies:
each live edit must update the center and inertia before the next impulse.
Do not detach an existing body just to batch edits; this tears down contacts.

Consecutive live edits to a kinematic body or area share one solver extent
calculation. Once an owner has a live shape index (at least 64 slots), edits
can alternate between indexed owners and still share one calculation per
owner before the next step. Queries see each edit immediately. Group edits
by owner when possible, especially during initial assembly and for smaller
compounds. Changing to rigid mode still applies mass and inertia immediately.

Changing `RigidBody3D.lock_rotation` now wakes a settled body when the
effective rotation constraint changes. Repeating the same mode does not.
`body_reset_mass_properties()` also clears detached inertia and center
overrides, without changing the specified mass or previously accumulated
loads. A detached automatic center is **not** calculated from the shapes
yet. For an offset compound, apply a positioned constant force after tree
or space entry. Use `add_constant_central_force()` if no torque is intended.

### Other integration behavior

On a swept impact the solver now uses the orientation where the body
actually stopped to compute world inertia. It also removes the unused
fraction of **net** linear acceleration, respecting locked axes, instead
of undoing gravity alone. This keeps balanced loads balanced. Once the
solver has capped linear speed, it skips this correction. This is not a
rewind of all damping, torque or contact impulses. See the
[impact and shape edit checks](physics-readiness.md#swept-impacts-and-bulk-shape-edits).

The newer partial-inertia correction decouples each explicitly overridden axis
from the automatic tensor, following Godot's Jolt backend. Untouched axes retain
their automatic sub-block; fully automatic inertia is unchanged. This prevents
small positive overrides on rotated shapes or shifted centers of mass from
producing an invalid tensor and losing all torque response. It deliberately
differs from Godot Physics's diagonal-only replacement. Existing rotational
tuning with partial overrides may change, including for large override values.
Earlier preview binaries do not contain this correction; use matching artifacts
from the [qualification record](web-preview.md).

Advancing integration behavior (not preview 8) is described in
[static surfaces and contact reports](surface-and-contact-runtime.md): area
replace-combine includes defaults; static conveyors/spinning surfaces affect
passengers without moving geometry; contact impulses include full-tick friction.

In [newer downstream builds](physics-readiness.md#kinematic-motion-boundary-normals-and-local-edits),
body and area damping no longer shorten commanded kinematic travel or
rotation. If you compensated for that loss, recheck platform speeds. Damping
settings still apply when switching back to rigid mode. Native speed limits
are unchanged.

In [current development builds](physics-readiness.md#animated-platform-targets-and-stops),
an animated kinematic pose is a destination, not a teleport. A target above
the native speed limits now continues over subsequent ticks instead of
stopping short. A newer target replaces it. An explicit velocity cancels
pending travel and takes over just that velocity component; the other
component still stops if it came from the animation. With
`sync_to_physics = false`, the node can temporarily lead the collider during
a capped move. Use smaller per-tick changes when exact visual alignment matters.

In the [sleeping support follow-up](physics-readiness.md#sleeping-supports-and-repeated-commands),
repeating a completed turn no longer wakes a platform's riders just to correct
rotation round-off. New small turns still work. One-shot forces and impulses
on a frozen platform no longer wake its riders either. A queued force or
torque still applies if you thaw the body before the next physics step; if
it stays frozen through that step the load expires. Impulses are immediate,
not queued. Persistent force and torque settings are unchanged.

Enabling or moving a live collision shape on a sleeping kinematic body now
wakes the owner so it can displace a sleeping neighbor. A collision exception
that removes a supporting contact lets the rider fall, even with contact
reporting disabled. Moving a static body now wakes its old touching neighbors,
so a sleeping crate falls when the floor is moved away. Rewriting the same
pose does not wake it. On `integration/next`, a newly eligible solid pair
can also wake at the destination after a mask/layer edit, fixture change
or teleport. This includes existing non-touching pairs. The engine tests
the geometry, not just the proxy bounds. This is **not** a sweep along the
teleport path. Use a moving platform for continuous motion.

[Direct support turns](physics-readiness.md#capsule-rays-small-turns-and-compound-supports)
use the same pose comparison for movement and waking. Repeated authored
orientations and exact native round trips stay quiet. A local sphere spin
or capsule twist that keeps the center and endpoints unchanged is still
stored for later shape changes, but does not wake the body on its own.

## Separation rays are query-only

`SeparationRayShape3D` participates in direct shape queries and in `body_test_motion`, including `CharacterBody3D` floor snap and `slide_on_slope`. It does not create a Box3D fixture, so attaching one to a `RigidBody3D` or `Area3D` does not add ordinary contacts or monitoring events.

This keeps the zero-width ray from changing body mass or generating regular collision response. Use it for character motion, which is its intended Godot use; use a finite convex shape when a simulated body or area needs contacts.

An embedded ray endpoint still participates in overlap recovery when
`collide_separation_ray` is false. That flag only gates the requested-motion
cast for non-sliding rays; `slide_on_slope` rays also participate in casting.

## `Area3D` does not detect trimesh or heightmap bodies

In Box3D a concave shape (`ConcavePolygonShape3D`) or `HeightMapShape3D` can never act as a sensor *visitor*, by design, since testing an arbitrary mesh against a sensor is too expensive.

So an `Area3D` silently ignores a body whose shape is a trimesh or heightmap: no `body_entered` or `body_exited` fires for it. Godot's built-in physics and Jolt both report such a body on the first physics frame.

If you need a body to be detected by an area, give it a convex shape. A trimesh may still be used *as* an `Area3D`'s own shape to detect convex bodies passing through it.

## Direct query contacts and rays

### Reusing results in Godot 4.8

Godot 4.8's [`PhysicsDirectSpaceState3D` methods](https://docs.godotengine.org/en/4.8/classes/class_physicsdirectspacestate3d.html)
ending in `_into` use the same backend. For frequent rays, allocate the result
once and read it only when the query returns `true`:

```gdscript
var hit := PhysicsIntersectRayResult3D.new()

func ground_normal(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D) -> Vector3:
    if space.intersect_ray_into(ray, hit):
        return hit.normal
    return Vector3.ZERO
```

For one contact pair, reuse a `PhysicsCollideShapeResult3D` with
`max_collisions = 1` and call `space.collide_shape_into(query, result)`.
Read or copy any values you need before reusing the result. Projects that
also run on older editors should keep the original query methods; those
editors cannot parse the new result class names.

### Contacts and filtering

Changing a body's or area's collision layer or mask refilters its existing native
shapes in place. It does not recreate the body or its attachments. Disabled or
detached attachments use the current filter when they are enabled or attached.
Query masks continue to compare against the target layer independently of the
target mask; contact pairs retain Godot's either-object acceptance semantics.

`intersect_shape()` tests geometric overlap with mesh and heightmap triangles
from either side. For example, a sphere centered just below a flat,
upward-facing surface can overlap it while `collide_shape()` and
`get_rest_info()` report no contact. Those queries follow the one-sided
physical surface. Use a contact query when checking for support. The concave
resource's `backface_collision` setting affects rays, not these shape queries.

`collide_shape()` uses native contact manifolds for convex queries against live
primitive, mesh and heightmap fixtures. It returns world-space pairs with the
query-surface point first and target-surface point second. Overlapping pairs
encode the penetration vector; positive-distance contacts within a query margin
use closest surface points. Result caps, collision masks and exclusions apply.
On meshes and mesh-backed heightmaps a small cap can stop traversal early.
It returns a prefix in traversal order, not the deepest contacts.

[Front-facing terrain rays](physics-readiness.md#godot-48-and-terrain-queries)
include a triangle exactly at the end of the segment, without extending its
length or changing the start-on-face or backface rules. Local transforms on
convex polygons, meshes and heightmaps now preserve even small rotations at
zero offset.

`get_rest_info()` selects the deepest contact, reports a target-surface point and
outward normal, and includes angular motion in the target's contact velocity.
It checks the supplied pose and ignores `motion`. These queries are read-only.
`cast_motion()` includes the query margin when finding the touching pose.
In [newer downstream builds](physics-readiness.md#shape-casts-sleeping-fixtures-and-contact-edits),
the unsafe fraction uses this pose so `ShapeCast3D` can identify the collider.
If adding travel to a large world coordinate rounds this pose clear, the
adapter tries nearby positions within the cast and accepts a correction
only if the same target reports contact. This does not expand the query
margin, change which target wins, or move the safe fraction forward.
For a hit before the endpoint the safe fraction backs off by up to one
native overlap slop (0.0005 at default units) from the geometric hit,
not a full linear slop.
It ignores shapes overlapped at the starting pose while still detecting
later obstacles. For a [mesh or heightmap](physics-readiness.md#direct-terrain-casts-and-rim-contacts)
that means the whole overlapping fixture, not just its first triangle.
Use `collide_shape()` to inspect initial overlaps. An unobstructed cast
returns `[1.0, 1.0]`, not an empty result.

Direct terrain sweeps check the query center against the front of the
triangle at impact as well as at the start. Going through a hole and brushing
the back of its rim does not count. At the reported pose, direct terrain
contacts use the existing 0.00001 manifold tolerance for margin comparisons.
This does not add travel to the sweep or change the rigid-body solver.

Ray queries honor `hit_from_inside`. Concave ray hits report the original input
triangle index, rather than the reordered native BVH index. A backface ray hit
requires both `hit_back_faces` and the concave resource's `backface_collision`;
heightmap rays use the query's backface flag. This ray support does not make
Box3D's simulated concave fixtures two-sided: their physical contacts and
character recovery remain one-sided.

## Area gravity and sleeping bodies

On downstream `main` and `integration/next`, detection uses the area's mask
against the visitor's layer, honors live `monitorable` changes, and reports
actual shape pairs. If you re-enable monitoring while moving a visitor or
changing a mask, check overlaps after the next physics step. Dormant areas
remain visible to scripted queries. These fixes are not in preview 8
artifacts; see [area detection](area-detection.md).

Area gravity acts on rigid and rigid-linear bodies through native force
integration, including its substeps and motion locks. Static and kinematic
bodies are not accelerated. Custom integrators continue to own their forces.

A steady gravity field does not wake resting bodies every tick. A field edit
or area-overlap change alone does not explicitly wake an existing sleeper.
Wake it or apply an impulse when immediate movement is wanted. Awake bodies use
live area settings, overlap priorities and position-dependent point gravity as
before.

## Shape queries need a convex query shape

`intersect_shape`, `cast_motion`, `collide_shape`, `rest_info`, and `body_test_motion` build a point-cloud proxy of the shape being queried *with*. Trimesh, heightmap, and world-boundary shapes have no finite point cloud.

Passing one of those as the query shape returns no results. They work normally as targets in the world.
This is the current query adapter's support boundary, not a claim that Box3D
cannot collide a convex body with those fixtures. Separation rays have their own
query-only implementation.

## Viewport picking and scripted rays

Viewport physics picking honors `CollisionObject3D.input_ray_pickable` for bodies and areas, including changes at runtime. Unpickable objects do not block picking an eligible object behind them. This flag does not filter ordinary scripted `intersect_ray()` queries or change physical collisions.

## Physics materials

The adapter supplies Box3D mixing callbacks matching Godot's `PhysicsMaterial`
contract. Ordinary friction takes the lower coefficient; a rough material takes
precedence, and two rough materials take the higher coefficient. Restitution is
the sum clamped to 0..1, with absorbent materials subtracting their bounce.
The callbacks use only native coefficient/flag values and can run on physics workers.

Changing a material resource or replacing an override updates existing fixtures,
without rebuilding their geometry, mass or contact-monitor ownership. Future
attachments and re-enabled shapes use the same current material.

This changes older addon behavior, which used Box3D's geometric-mean friction and
maximum restitution. Revisit material tuning made specifically for those rules.
Matching these combine rules does not promise identical trajectories across solvers.

## Collision transform scaling

Use unit-scale body and collision attachment transforms, and change dimensions
on `Shape3D` resources. Scaled, mirrored and sheared transforms emit a warning;
they are not supported consistently across live fixtures and direct queries.
Sphere radii ignore basis scale, capsules can scale endpoints without their
radii, and live hulls discard scale when extracting rotations while query hull
points use the full basis. Mesh attachment baking alone is not general scaling
support. No normalization or partial scaling implementation is introduced here.

## World boundaries are finite

`WorldBoundaryShape3D` is represented by a finite plate extending 5,000 units
from its center along each surface axis, with 10 units of thickness behind the
plane. It is not an infinite solid half-space: its edges and underside are real
collision surfaces. The large-surface motion fix improves contact refinement
inside this representation; it does not change that geometric limitation.
Newer downstream builds also preserve shallow plane slopes near both vertical
normals. Older builds could flatten those planes; rotating the attachment
instead of the plane was a workaround. Do not apply the same tilt twice.

## Mesh contact limits in preview 3

The preview 3 binaries retain Box3D `f36d061`. Its native contact cache considers
at most 512 mesh/heightfield triangles overlapping one convex body's bounds.
This is not a limit on the total triangles in a scene: a finely tessellated
surface can reach it under a single small body. A focused dense-mesh test
reproduces a sphere falling through after the capacity warning. Rigid capsules
and boxes can also snag at internal mesh edges.

The ordinary smoke's passing terrain checks do not cover these failure modes.
Keep collision meshes simple and do not treat preview 3 as dense-terrain
qualification. Preview 4 includes the newer original-maintainer cache and
ghost-contact fixes with shared mesh adjacency and preserved ray face indices.
Those changes are not in preview 3; the solution is not an increase to the old
fixed cap.

## Separate terrain tiles are not one welded mesh

Native edge adjacency is within each mesh, not between separate fixtures.
Focused capsule/box checks traverse coplanar tile boundaries in both directions
under floor-, wall- and ceiling-oriented gravity. They retain support, but
separate edges can still cause a small bump and loss of tangential progress.
The current probe observes about 3.4 cm maximum height error on split tiles
versus about 0.5 cm on its continuous-mesh controls. This is bounded traversal,
not seamless cross-fixture welding. Use one contiguous collision mesh when
smooth internal adjacency is important; do not expect nearby vertices or
independent terrain tiles to be welded automatically.

## Ignored joint parameters

Godot's joint API exposes parameters Box3D has no direct equivalent for, including `HingeJoint3D`'s `LIMIT_RELAXATION` and `LIMIT_SOFTNESS`, `PinJoint3D`'s `BIAS`, `DAMPING` and `IMPULSE_CLAMP`, and most of `SliderJoint3D`'s per-axis tuning (Box3D's prismatic joint is a pure 1-DOF slider).

Changed unsupported values are retained for round-tripping, with a warning once
per call site, but do not change the native solver. Pin joints use native positional defaults
and leave relative rotation free. Earlier fork binaries incorrectly mapped pin
bias/damping onto an angular spring that resisted rotation; use matching new
artifacts for this correction. The native positional tuning API is not an exact
mapping of Godot's parameters, so it is not substituted speculatively.

Supported live joint edits wake the constrained bodies, including motor reversal,
limit edits and pin anchors. Repeated identical motor, limit and anchor writes
leave sleeping bodies alone. Unsupported pin tuning does not wake bodies. Setters
do not call through native handles destroyed when a connected body leaves its space.

Pin, hinge and slider joints support one body anchored to the world. Leave either
Joint3D body NodePath empty; the remaining body is server endpoint A. In direct
server calls, supply a valid body A and an empty body B RID, and express frame B
in world coordinates. Each space lazily owns one shapeless static endpoint, not
one hidden body per joint. Construction before space attachment is deferred;
joints rebuild when their endpoints share a space, or a world-anchored body moves
spaces. Deleting an endpoint invalidates the joint until it is explicitly rebound;
it does not silently replace a deleted body with the world.

In the reviewed development baseline, a direct-server joint RID retains its generic
collision-exclusion setting across pin/hinge/slider replacement and explicit
clear. Clear still removes the live constraint and exclusion; rebinding applies
the policy to the new endpoints. Empty RIDs can retain the setting before their
first make. Type-specific parameters are not copied across types. See the
[joint state and lifetime record](physics-readiness.md#joint-rid-state-motor-lifetime-and-bounded-contact-reporting).

On advancing `integration/next`, inverted slider/hinge bounds (`lower > upper`)
disable limits instead of sorting them into an active range. Equal bounds still
lock the joint; hinge activation also respects its requested use-limit flag.
See the [CCD/query correction record](ccd-and-query-corrections.md) for matching
source, tests and qualification rather than assuming older binaries contain it.

The adapter retains Box3D's hinge angle/motor convention: frame B relative to A
about local Z. With B fixed to the world, positive motor speed therefore rotates
body A negatively about that axis. Limits and live motor edits use the same
convention as an explicit static body B; exact GodotPhysics solver trajectories
and motor-direction parity are not claimed.

An enabled motor is not a universal keep-awake flag. With default native sleep
thresholds, weak motors or very slow target speeds can go to sleep while the
motor remains enabled. A supported live edit wakes them, but does not change
that subsequent sleep policy. For a rotor that must keep running at low speed,
set `RigidBody3D.can_sleep = false` on that body; keep sleeping enabled on other
bodies where possible. The opt-in
`test_project/benchmarks/motor_sleep_probe.gd` compares weak, strong and slow
motors, with a sleeping-disabled control. Its observations are separate from
the quantitative impulse-budget regression and do not promise GodotPhysics
solver or sleep-policy parity.

## Hinge motor impulse budget

`HingeJoint3D.motor/max_impulse` is an angular impulse cap per full Godot physics
tick, not a torque. The adapter converts it to Box3D's maximum torque using the
actual space step: `torque = max_impulse / step_seconds`. Box3D's substeps share
that tick budget; it is not multiplied by the substep count. Runtime tick-rate
and time-scale changes are handled without rewriting the requested parameter.
The getter continues to return the original impulse value.

This intentionally strengthens motors compared with the old direct torque
mapping: at 60 Hz and time scale 1, a value of 1 now means up to 1 angular
impulse per tick (60 Nm), rather than 1 Nm. Retune old scenes accordingly. To
request a constant torque, set the impulse cap to `desired_torque * step_seconds`;
holding an impulse cap fixed while changing tick rate does not hold torque fixed.

Zero impulse and a disabled motor add no motor impulse. Negative/non-finite caps
are rejected; zero-duration steps do not divide by zero. Deleted native joints
are discarded from the space's limit records before use. Unchanged torque limits
are not rewritten each tick, and refreshing limits does not wake sleeping bodies.

The focused regression measures angular velocity changes with known inertia on
a rotated hinge, 30/60/120 Hz, multiple time scales, live edits, reversal and two
dynamic endpoints. It verifies a per-tick budget, not exact trajectory parity with
GodotPhysics3D's iterative solver.
