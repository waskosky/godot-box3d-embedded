extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_shared_shape_live_update()
	_test_shared_cylinder_fixtures()
	_test_packed_shape_data()
	await _test_live_concave_update()
	await _test_live_heightmap_update()
	await _test_shape_attachment_mutations()
	_test_compound_mass_before_step()
	await _test_live_kinematic_edits()
	await _test_interleaved_kinematic_edits()
	await _test_free_attached_shape_rid()
	await _test_live_shape_wake()
	_test_symmetric_shape_edits()
	await _test_sleeping_panel()

	if failures == 0:
		print("RESULT: PASS - shared shape lifecycle is safe and live")
	else:
		print("RESULT: FAIL - ", failures, " shape lifecycle assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _test_shared_shape_live_update() -> void:
	var shared: SphereShape3D = SphereShape3D.new()
	shared.radius = 0.5
	var left: StaticBody3D = _make_static_body(Vector3(-2, 0, 0), shared)
	var right: StaticBody3D = _make_static_body(Vector3(2, 0, 0), shared)
	# Exercise duplicate references from one owner as well as sharing between owners.
	var duplicate: CollisionShape3D = CollisionShape3D.new()
	duplicate.position = Vector3(0, 0, 3)
	duplicate.shape = shared
	left.add_child(duplicate)

	await physics_frame
	await physics_frame
	_check_ray_height(-2.0, 0.5, "the first body uses the initial shared radius")
	_check_ray_height(2.0, 0.5, "the second body uses the initial shared radius")

	shared.radius = 1.25
	await physics_frame
	await physics_frame
	_check_ray_height(-2.0, 1.25, "live data updates rebuild the first shared fixture")
	_check_ray_height(2.0, 1.25, "live data updates rebuild the second shared fixture")

	left.queue_free()
	await physics_frame
	shared.radius = 0.75
	await physics_frame
	await physics_frame
	_check_ray_height(2.0, 0.75, "a surviving owner updates after another owner is freed")

	right.queue_free()
	await physics_frame


func _test_shared_cylinder_fixtures() -> void:
	var shape := PhysicsServer3D.cylinder_shape_create()
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.shape_set_data(shape, {"height": 2.0, "radius": 0.5})
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis(), Vector3(-2, 0, 0)))
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis(Vector3.FORWARD, PI / 2), Vector3(2, 0, 0)))
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	_check_ray_height(-2.0, 1.0, "the upright shared cylinder uses its height")
	_check_ray_height(2.0, 0.5, "the rotated fixture keeps its local transform")
	PhysicsServer3D.shape_set_data(shape, {"height": 3.0, "radius": 0.8})
	_check_ray_height(-2.0, 1.5, "a shared cylinder immediately reflects a height change")
	_check_ray_height(2.0, 0.8, "its rotated fixture immediately reflects a radius change")
	PhysicsServer3D.body_remove_shape(body, 0)
	PhysicsServer3D.shape_set_data(shape, {"height": 3.0, "radius": 0.6})
	_check_ray_height(2.0, 0.6, "the remaining fixture updates after the other reference is removed")
	PhysicsServer3D.free_rid(shape)
	_check(PhysicsServer3D.body_get_shape_count(body) == 0, "freeing the cylinder removes its last fixture")
	PhysicsServer3D.free_rid(body)


func _test_packed_shape_data() -> void:
	# A caller can edit either array after submission without changing the shape.
	var hull := PhysicsServer3D.convex_polygon_shape_create()
	var points := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.BACK])
	PhysicsServer3D.shape_set_data(hull, points)
	points[0] = Vector3.LEFT
	var point_copy: PackedVector3Array = PhysicsServer3D.shape_get_data(hull)
	point_copy[1] = Vector3.DOWN
	var saved_points: PackedVector3Array = PhysicsServer3D.shape_get_data(hull)
	_check(saved_points[0] == Vector3.ZERO and saved_points[1] == Vector3.RIGHT, "hull points survive edits to input and readback")
	PhysicsServer3D.free_rid(hull)

	var mesh := PhysicsServer3D.concave_polygon_shape_create()
	var faces := _horizontal_quad(0.0)
	PhysicsServer3D.shape_set_data(mesh, {"faces": faces})
	faces[0] += Vector3.UP
	var face_copy: PackedVector3Array = PhysicsServer3D.shape_get_data(mesh).faces
	face_copy[1] += Vector3.UP
	_check(PhysicsServer3D.shape_get_data(mesh).faces == _horizontal_quad(0.0), "mesh faces survive edits to input and readback")
	PhysicsServer3D.free_rid(mesh)


func _test_live_concave_update() -> void:
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	var body: StaticBody3D = _make_static_body(Vector3(0, 0, 0), shape)

	await physics_frame
	await physics_frame
	var query := PhysicsRayQueryParameters3D.create(Vector3(0, 4, 0), Vector3(0, -2, 0))
	_check(root.world_3d.direct_space_state.intersect_ray(query).is_empty(), "an attached empty concave shape does not hit")

	# A runtime-baked mesh can receive its first faces only after attachment.
	shape.set_faces(_horizontal_quad(0.0))
	await physics_frame
	await physics_frame
	_check_ray_height(0.0, 0.0, "adding faces to an attached empty concave shape makes it queryable")

	# Concave and heightfield fixtures retain pointers to their source geometry, so this
	# specifically verifies the old fixture is gone before set_data replaces that buffer.
	shape.set_faces(_horizontal_quad(1.5))
	await physics_frame
	await physics_frame
	_check_ray_height(0.0, 1.5, "live concave data safely replaces retained geometry")

	body.queue_free()
	await physics_frame


func _test_live_heightmap_update() -> void:
	var shape: HeightMapShape3D = HeightMapShape3D.new()
	shape.map_width = 2
	shape.map_depth = 2
	shape.map_data = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var body: StaticBody3D = _make_static_body(Vector3(0, 0, 0), shape)

	await physics_frame
	await physics_frame
	_check_ray_height(0.0, 0.0, "the initial heightmap is queryable")

	shape.map_data = PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
	await physics_frame
	await physics_frame
	_check_ray_height(0.0, 1.0, "live heightmap data safely replaces retained geometry")

	body.queue_free()
	await physics_frame


func _test_shape_attachment_mutations() -> void:
	var body: RID = PhysicsServer3D.body_create()
	var first: RID = PhysicsServer3D.sphere_shape_create()
	var second: RID = PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(first, 0.5)
	PhysicsServer3D.shape_set_data(second, Vector3(0.5, 0.5, 0.5))
	PhysicsServer3D.body_add_shape(body, first)
	PhysicsServer3D.body_add_shape(body, first, Transform3D(Basis(), Vector3(0, 2, 0)))
	_check(PhysicsServer3D.body_get_shape_count(body) == 2, "one shape can be attached twice")

	PhysicsServer3D.body_set_shape(body, 0, second)
	PhysicsServer3D.body_remove_shape(body, 0)
	PhysicsServer3D.shape_set_data(second, Vector3(0.75, 0.75, 0.75))
	PhysicsServer3D.shape_set_data(first, 0.75)
	_check(PhysicsServer3D.body_get_shape_count(body) == 1, "replace and remove preserve attachment bookkeeping")

	PhysicsServer3D.body_clear_shapes(body)
	PhysicsServer3D.shape_set_data(first, 1.0)
	_check(PhysicsServer3D.body_get_shape_count(body) == 0, "clearing removes every shape reference")

	PhysicsServer3D.free_rid(second)
	PhysicsServer3D.free_rid(first)
	PhysicsServer3D.free_rid(body)


func _test_compound_mass_before_step() -> void:
	var body := PhysicsServer3D.body_create()
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.5)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 4.0)
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis(), Vector3(4, 0, 0)))
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	# No physics tick separates these checks: the finished compound must be observable now.
	var state := PhysicsServer3D.body_get_direct_state(body)
	_check(state.center_of_mass_local.is_equal_approx(Vector3(2, 0, 0)), "detached compound has its final center on attachment")
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE)
	var inertia: Vector3 = PhysicsServer3D.body_get_param(body, PhysicsServer3D.BODY_PARAM_INERTIA)
	var axial := 4.0 * (4.0 + 4.0) / 12.0
	_check(inertia.is_equal_approx(Vector3(axial, axial + 16, axial + 16)), "shared resize updates explicit-mass inertia immediately")
	PhysicsServer3D.body_set_shape_disabled(body, 0, true)
	_check(state.center_of_mass_local.is_equal_approx(Vector3(4, 0, 0)), "disabling a fixture immediately moves the center")
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _test_live_kinematic_edits() -> void:
	var box := BoxShape3D.new()
	var area := PhysicsServer3D.area_create()
	PhysicsServer3D.area_set_space(area, root.world_3d.space)
	PhysicsServer3D.area_add_shape(area, box.get_rid(), Transform3D(Basis(), Vector3.LEFT * 4))
	var ray := PhysicsRayQueryParameters3D.create(Vector3(-4, 2, 0), Vector3(-4, -2, 0))
	ray.collide_with_areas = true
	_check(root.world_3d.direct_space_state.intersect_ray(ray).get("rid") == area, "a live area append is queryable immediately")
	PhysicsServer3D.free_rid(area)

	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	PhysicsServer3D.body_add_shape(body, box.get_rid(), Transform3D(Basis(), Vector3.LEFT * 4))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 4.0)
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	var state := PhysicsServer3D.body_get_direct_state(body)
	_check(state.inverse_mass == 0.25, "a mode change applies explicit mass immediately")

	var arm := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_param(arm, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.RIGHT * 2)
	PhysicsServer3D.body_set_space(arm, root.world_3d.space)
	PhysicsServer3D.body_set_mode(arm, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_add_shape(arm, box.get_rid())
	PhysicsServer3D.body_add_shape(arm, box.get_rid(), Transform3D(Basis(), Vector3.RIGHT * 20))
	_check_ray_height(20, 0.5, "a live kinematic append is queryable before stepping")
	# The shaft turns slowly enough to sleep, but its new tip moves at 0.2 m/s.
	PhysicsServer3D.body_set_state(arm, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.UP * 0.01)
	var origin_velocity := PhysicsServer3D.body_get_direct_state(arm).get_velocity_at_local_position(Vector3.ZERO)
	_check(origin_velocity.is_zero_approx(), "an empty body switched to kinematic rotates around its origin immediately")
	for tick in 60: await physics_frame
	_check(state.inverse_mass == 0.25, "pending kinematic edits did not overwrite rigid mass")
	_check(not PhysicsServer3D.body_get_direct_state(arm).sleeping, "sleep uses the new extent of the rotating arm")
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(arm)


func _test_interleaved_kinematic_edits() -> void:
	var ps := PhysicsServer3D
	var space := ps.space_create()
	ps.space_set_active(space, true)
	var box := BoxShape3D.new()
	var arms: Array[RID] = []
	for i in 3:
		var arm := ps.body_create()
		ps.body_set_mode(arm, ps.BODY_MODE_KINEMATIC)
		ps.body_set_collision_mask(arm, 0)
		ps.body_set_state(arm, ps.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(0, 0, 4 * i)))
		ps.body_add_shape(arm, box.get_rid())
		for slot in 62:
			ps.body_add_shape(arm, box.get_rid(), Transform3D.IDENTITY, true)
		ps.body_set_space(arm, space)
		arms.append(arm)

	# The tip creates the 64-slot index. Change each tip again before stepping.
	for arm in arms:
		ps.body_add_shape(arm, box.get_rid(), Transform3D(Basis(), Vector3.RIGHT))
	for arm in arms:
		ps.body_set_shape_transform(arm, 63, Transform3D(Basis(), Vector3.RIGHT * 20))
	# Discard one index without changing any live geometry. Keep the second
	# arm indexed, and give the third explicit rigid mass before the flush.
	ps.body_remove_shape(arms[0], 1)
	ps.body_set_param(arms[2], ps.BODY_PARAM_MASS, 4.0)
	ps.body_set_mode(arms[2], ps.BODY_MODE_RIGID)
	for i in 2:
		var tip := Vector3(20, 0, 4 * i)
		var ray := PhysicsRayQueryParameters3D.create(tip + Vector3.UP, tip + Vector3.DOWN)
		var hit := ps.space_get_direct_state(space).intersect_ray(ray)
		_check(hit.get("rid") == arms[i] and hit.get("shape") == 62 + i, "tip and slot are current before stepping")
		ps.body_set_state(arms[i], ps.BODY_STATE_ANGULAR_VELOCITY, Vector3.UP * 0.01)

	# Transfer and free a queued area while the other owners are still pending.
	var other := ps.space_create()
	var area := ps.area_create()
	for slot in 63:
		ps.area_add_shape(area, box.get_rid(), Transform3D.IDENTITY, true)
	ps.area_set_space(area, space)
	ps.area_add_shape(area, box.get_rid())
	ps.area_set_space(area, other)
	ps.area_set_shape_transform(area, 63, Transform3D(Basis(), Vector3.UP))
	ps.free_rid(area)
	ps.free_rid(other)

	for tick in 60: await physics_frame
	for i in 2:
		_check(not ps.body_get_direct_state(arms[i]).sleeping, "both arms use the updated tip extent for sleep")
	_check(ps.body_get_direct_state(arms[2]).inverse_mass == 0.25, "indexed edits preserve subsequent rigid mass")
	for arm in arms: ps.free_rid(arm)
	ps.free_rid(space)


func _test_free_attached_shape_rid() -> void:
	var body: RID = PhysicsServer3D.body_create()
	var shape: RID = PhysicsServer3D.sphere_shape_create()
	var survivor: RID = PhysicsServer3D.sphere_shape_create()
	PhysicsServer3D.shape_set_data(shape, 0.5)
	PhysicsServer3D.shape_set_data(survivor, 0.5)
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_add_shape(body, survivor, Transform3D(Basis(), Vector3(4, 0, 0)))
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis(), Vector3(0, 2, 0)))
	PhysicsServer3D.body_add_shape(body, survivor, Transform3D(Basis(), Vector3(8, 0, 0)))
	PhysicsServer3D.body_set_space(body, root.world_3d.space)

	PhysicsServer3D.free_rid(shape)
	var ray := PhysicsRayQueryParameters3D.create(Vector3(8, 2, 0), Vector3(8, -2, 0))
	var hit := root.world_3d.direct_space_state.intersect_ray(ray)
	_check(hit.get("rid", RID()) == body and hit.get("shape", -1) == 1, "freeing interleaved attachments preserves surviving slot order")
	_check(PhysicsServer3D.body_get_direct_state(body).center_of_mass_local.is_equal_approx(Vector3(6, 0, 0)), "survivor mass is immediately current")
	PhysicsServer3D.free_rid(survivor)
	_check(PhysicsServer3D.body_get_shape_count(body) == 0, "freeing an attached shape removes every reference")
	PhysicsServer3D.free_rid(body)


func _test_live_shape_wake() -> void:
	var fixtures: Array[Dictionary] = []
	var shared := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shared, Vector3.ONE * 0.5)
	for mode in [PhysicsServer3D.BODY_MODE_RIGID, PhysicsServer3D.BODY_MODE_RIGID_LINEAR]:
		for operation in ["resize", "move", "disable", "enable", "replace", "add", "remove", "clear", "free_shape"]:
			var body := PhysicsServer3D.body_create()
			var shape := PhysicsServer3D.box_shape_create()
			var spare := PhysicsServer3D.sphere_shape_create()
			PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.5)
			PhysicsServer3D.shape_set_data(spare, 0.4)
			PhysicsServer3D.body_set_mode(body, mode)
			PhysicsServer3D.body_set_collision_layer(body, 0)
			PhysicsServer3D.body_set_collision_mask(body, 0)
			PhysicsServer3D.body_add_shape(body, shape, Transform3D.IDENTITY, operation == "enable")
			PhysicsServer3D.body_add_shape(body, spare, Transform3D.IDENTITY, true)
			PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(0, 10, 0)))
			PhysicsServer3D.body_set_space(body, root.world_3d.space)
			PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
			# No-op and disabled-fixture edits must not wake an unrelated sleeper.
			PhysicsServer3D.body_set_shape_transform(body, 0, Transform3D.IDENTITY)
			PhysicsServer3D.body_set_shape(body, 0, shape)
			PhysicsServer3D.body_set_shape_disabled(body, 0, operation == "enable")
			PhysicsServer3D.body_set_shape_transform(body, 1, Transform3D(Basis(), Vector3.RIGHT))
			PhysicsServer3D.shape_set_data(spare, 0.6)
			PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
			PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3.ONE)
			_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "no-op/disabled edits and mass-only refresh remain quiet")
			match operation:
				"resize": PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.75)
				"move": PhysicsServer3D.body_set_shape_transform(body, 0, Transform3D(Basis(), Vector3.RIGHT))
				"disable": PhysicsServer3D.body_set_shape_disabled(body, 0, true)
				"enable": PhysicsServer3D.body_set_shape_disabled(body, 0, false)
				"replace": PhysicsServer3D.body_set_shape(body, 0, spare)
				"add": PhysicsServer3D.body_add_shape(body, spare)
				"remove": PhysicsServer3D.body_remove_shape(body, 0)
				"clear": PhysicsServer3D.body_clear_shapes(body)
				"free_shape": PhysicsServer3D.free_rid(shape)
			_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "live shape edit wakes rigid owner: " + operation)
			fixtures.append({"body":body, "shape":shape, "spare":spare, "freed":operation == "free_shape"})
		# One resource shared by two distinct sleeping rigid owners.
		var owner := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(owner, mode)
		PhysicsServer3D.body_set_collision_layer(owner, 0)
		PhysicsServer3D.body_set_collision_mask(owner, 0)
		PhysicsServer3D.body_add_shape(owner, shared)
		PhysicsServer3D.body_set_space(owner, root.world_3d.space)
		PhysicsServer3D.body_set_state(owner, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		fixtures.append({"body":owner})
	PhysicsServer3D.shape_set_data(shared, Vector3.ONE * 0.75)
	for tick in 4: await physics_frame
	for fixture in fixtures:
		var velocity: Vector3 = PhysicsServer3D.body_get_state(fixture.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		_check(velocity.y < -0.1, "gravity resumes after topology/shared-resource edit without an explicit wake")
		PhysicsServer3D.free_rid(fixture.body)
		if fixture.has("shape"):
			if not fixture.freed: PhysicsServer3D.free_rid(fixture.shape)
			PhysicsServer3D.free_rid(fixture.spare)
	PhysicsServer3D.free_rid(shared)


func _test_symmetric_shape_edits() -> void:
	var twist := Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO)
	var box := BoxShape3D.new()
	box.size = Vector3(4, 0.25, 0.25)
	for shape: Shape3D in [SphereShape3D.new(), CapsuleShape3D.new()]:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
		PhysicsServer3D.body_add_shape(body, shape.get_rid())
		PhysicsServer3D.body_set_space(body, root.world_3d.space)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		PhysicsServer3D.body_set_shape_transform(body, 0, twist)
		_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING)
				and PhysicsServer3D.body_get_shape_transform(body, 0) == twist, "symmetric spin is saved without waking")
		var edit := twist.translated(Vector3.RIGHT) if shape is SphereShape3D else twist.rotated(Vector3.RIGHT, 0.000008)
		PhysicsServer3D.body_set_shape_transform(body, 0, edit)
		_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "center shift or tiny axis tilt wakes the owner")
		PhysicsServer3D.body_set_shape_transform(body, 0, Transform3D.IDENTITY)
		PhysicsServer3D.body_set_shape_transform(body, 0, twist)
		PhysicsServer3D.body_set_shape(body, 0, box.get_rid())
		var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 1, 1), Vector3(0, -1, 1))
		_check(root.world_3d.direct_space_state.intersect_ray(ray).get("rid") == body, "replacement box uses the saved spin")
		PhysicsServer3D.free_rid(body)


func _test_sleeping_panel() -> void:
	var box := BoxShape3D.new()
	var panels: Array[RID] = []
	var crates: Array[RID] = []
	for index in 2:
		var panel := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(panel, PhysicsServer3D.BODY_MODE_KINEMATIC)
		var offset := Transform3D(Basis(), Vector3.LEFT * 2)
		PhysicsServer3D.body_add_shape(panel, box.get_rid(), offset, index == 1)
		var crate := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(crate, box.get_rid())
		PhysicsServer3D.body_set_param(crate, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
		for body in [panel, crate]:
			var x := -0.75 if body == panel else 0.0
			PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(x, 10, index * 4)))
			PhysicsServer3D.body_set_space(body, root.world_3d.space)
		panels.append(panel)
		crates.append(crate)
	for tick in 120: await physics_frame
	for index in 2:
		var panel := panels[index]
		PhysicsServer3D.body_set_shape_transform(panel, 0, PhysicsServer3D.body_get_shape_transform(panel, 0))
		_check(PhysicsServer3D.body_get_direct_state(panel).sleeping and PhysicsServer3D.body_get_direct_state(crates[index]).sleeping,
				"unchanged panel and crate are dormant")
		PhysicsServer3D.body_set_shape_transform(panel, 0, Transform3D.IDENTITY)
		if index == 1:
			_check(PhysicsServer3D.body_get_direct_state(panel).sleeping, "moving a disabled panel stays quiet")
			PhysicsServer3D.body_set_shape_disabled(panel, 0, false)
	for tick in 12: await physics_frame
	for index in 2:
		_check(PhysicsServer3D.body_get_direct_state(crates[index]).transform.origin.x > 0.1, "a live panel edit displaces a sleeping crate without reporting")
		PhysicsServer3D.free_rid(panels[index])
		PhysicsServer3D.free_rid(crates[index])


func _make_static_body(position: Vector3, shape: Shape3D) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.position = position
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	root.add_child(body)
	return body


func _horizontal_quad(y: float) -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(-1, y, -1), Vector3(1, y, -1), Vector3(1, y, 1),
		Vector3(-1, y, -1), Vector3(1, y, 1), Vector3(-1, y, 1),
	])


func _check_ray_height(x: float, expected_y: float, message: String) -> void:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(x, 4, 0),
		Vector3(x, -2, 0),
	)
	var hit: Dictionary = root.world_3d.direct_space_state.intersect_ray(query)
	_check(not hit.is_empty() and absf(float(hit.get("position", Vector3()).y) - expected_y) <= 0.06, message)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
