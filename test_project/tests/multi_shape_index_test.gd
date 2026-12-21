extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var query_target: StaticBody3D = StaticBody3D.new()
	query_target.name = "MultiShapeQueryTarget"
	_add_box(query_target, Vector3(-4, 0, 0), Vector3(2, 2, 2), true)
	_add_box(query_target, Vector3(4, 0, 0), Vector3(2, 2, 2), false)
	root.add_child(query_target)

	var ground: StaticBody3D = StaticBody3D.new()
	ground.name = "MultiShapeGround"
	ground.position = Vector3(0, -0.5, 20)
	_add_box(ground, Vector3(-8, 0, 0), Vector3(6, 1, 6), true)
	_add_box(ground, Vector3.ZERO, Vector3(6, 1, 6), false)
	root.add_child(ground)

	var body: RigidBody3D = RigidBody3D.new()
	body.name = "MultiShapeBody"
	body.position = Vector3(0, 3, 20)
	body.contact_monitor = true
	body.max_contacts_reported = 8
	body.can_sleep = false
	_add_sphere(body, Vector3(8, 0, 0), true)
	_add_sphere(body, Vector3.ZERO, false)
	root.add_child(body)

	var mover := CharacterBody3D.new()
	mover.position = Vector3(4, 3, 0)
	_add_sphere(mover, Vector3(-8, 0, 0), true)
	_add_sphere(mover, Vector3.ZERO, false)
	root.add_child(mover)

	await physics_frame
	await physics_frame

	var space_state: PhysicsDirectSpaceState3D = root.world_3d.direct_space_state
	var ray_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(4, 3, 0),
		Vector3(4, -3, 0),
	)
	ray_query.exclude = [mover.get_rid()]
	var ray_hit: Dictionary = space_state.intersect_ray(ray_query)
	_check(ray_hit.get("rid") == query_target.get_rid(), "ray query hits the multi-shape body")
	_check(ray_hit.get("shape", -1) == 1, "ray query reports the active second shape")

	var point_query: PhysicsPointQueryParameters3D = PhysicsPointQueryParameters3D.new()
	point_query.position = Vector3(4, 0, 0)
	var point_hit: Dictionary = _find_rid(space_state.intersect_point(point_query), query_target.get_rid())
	_check(not point_hit.is_empty(), "point query hits the multi-shape body")
	_check(point_hit.get("shape", -1) == 1, "point query reports the active second shape")

	var query_box: BoxShape3D = BoxShape3D.new()
	query_box.size = Vector3(0.5, 0.5, 0.5)
	var shape_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	shape_query.shape = query_box
	shape_query.transform = Transform3D(Basis(), Vector3(4, 0, 0))
	var shape_hit: Dictionary = _find_rid(space_state.intersect_shape(shape_query), query_target.get_rid())
	_check(not shape_hit.is_empty(), "shape query hits the multi-shape body")
	_check(shape_hit.get("shape", -1) == 1, "shape query reports the active second shape")

	var motion_parameters := PhysicsTestMotionParameters3D.new()
	motion_parameters.from = mover.global_transform
	motion_parameters.motion = Vector3(0, -4, 0)
	var motion_result := PhysicsTestMotionResult3D.new()
	var motion_hit := PhysicsServer3D.body_test_motion(mover.get_rid(), motion_parameters, motion_result)
	_check(motion_hit, "motion query considers the active second local shape")
	if motion_result.get_collision_count() > 0:
		_check(motion_result.get_collision_local_shape() == 1, "motion reports the active second local shape")
		_check(motion_result.get_collider_rid() == query_target.get_rid(), "motion hits the multi-shape target")
		_check(motion_result.get_collider_shape() == 1, "motion reports the active second collider shape")
	else:
		_check(false, "motion query reports a collision")

	for frame in 180:
		await physics_frame

	var body_state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(body.get_rid())
	var contact_index: int = _find_contact(body_state, ground.get_rid())
	_check(contact_index >= 0, "multi-shape body reports its resting ground contact")
	if contact_index >= 0:
		_check(body_state.get_contact_local_shape(contact_index) == 1, "contact reports the body's active second shape")
		_check(body_state.get_contact_collider_shape(contact_index) == 1, "contact reports the ground's active second shape")

	_mixed_shape_motion()
	await _contact_point_slots()
	await _large_compound_changes()
	if failures == 0:
		print("RESULT: PASS - queries and contacts report multi-shape indices")
	else:
		print("RESULT: FAIL - ", failures, " multi-shape index assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _mixed_shape_motion() -> void:
	var ps := PhysicsServer3D
	var space := ps.space_create()
	var target := ps.body_create()
	var wall := BoxShape3D.new()
	ps.body_set_mode(target, ps.BODY_MODE_STATIC)
	ps.body_add_shape(target, wall.get_rid())
	ps.body_set_space(target, space)
	var mover := ps.body_create()
	ps.body_set_mode(mover, ps.BODY_MODE_KINEMATIC)
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.4
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	var box := BoxShape3D.new()
	box.size = Vector3(1.5, 1, 1)
	# Alternate large and small point clouds with different radii. Only the
	# attachment aligned with the target can block each hypothetical move.
	var shapes := [cylinder, sphere, cylinder, box]
	var widths := [cylinder.radius, sphere.radius, cylinder.radius, box.size.x * 0.5]
	for i in shapes.size():
		ps.body_add_shape(mover, shapes[i].get_rid(), Transform3D(Basis(), Vector3(0, 0, 3 * i)))
	ps.body_set_space(mover, space)
	var p := PhysicsTestMotionParameters3D.new()
	p.recovery_as_collision = true
	for i in shapes.size():
		var result := PhysicsTestMotionResult3D.new()
		p.from = Transform3D(Basis(), Vector3(-3, 0, -3 * i))
		p.motion = Vector3.RIGHT * 5
		var hit := ps.body_test_motion(mover, p, result)
		_check(hit and result.get_collision_local_shape() == i and
				absf(result.get_collision_unsafe_fraction() - (2.5 - widths[i]) / 5.0) < 0.003,
				"mixed sweep uses the geometry of slot %d" % i)
		p.from.origin.x = -0.5 - widths[i] + 0.02
		p.motion = Vector3.ZERO
		hit = ps.body_test_motion(mover, p, result)
		_check(hit and result.get_collision_local_shape() == i and result.get_travel().x < -0.015,
				"mixed recovery uses the geometry of slot %d" % i)
	ps.free_rid(mover)
	ps.free_rid(target)
	ps.free_rid(space)


func _contact_point_slots() -> void:
	var support := StaticBody3D.new()
	support.position = Vector3(0, -0.5, -20)
	support.constant_angular_velocity = Vector3.UP
	_add_box(support, Vector3.RIGHT * 2, Vector3(3, 1, 3), false)
	_add_box(support, Vector3.LEFT * 2, Vector3(3, 1, 3), false)
	root.add_child(support)

	var rider := RigidBody3D.new()
	rider.position = Vector3(0, 0.5, -20)
	rider.lock_rotation = true
	rider.max_contacts_reported = 8
	_add_box(rider, Vector3.ZERO, Vector3.ONE, true)
	_add_box(rider, Vector3.LEFT * 2, Vector3.ONE, false)
	_add_box(rider, Vector3.RIGHT * 2, Vector3.ONE, false)
	root.add_child(rider)
	for tick in 4: await physics_frame

	var state := PhysicsServer3D.body_get_direct_state(rider.get_rid())
	for offset in [1, 0]:
		var counts := [0, 0]
		var valid := true
		for i in state.get_contact_count():
			var point := state.get_contact_collider_position(i)
			var side := 0 if point.x < 0.0 else 1
			counts[side] += 1
			var velocity := Vector3.UP.cross(point - support.position)
			valid = valid and state.get_contact_local_shape(i) == side + offset \
					and state.get_contact_collider_shape(i) == 1 - side \
					and state.get_contact_collider(i) == support.get_rid() \
					and state.get_contact_collider_velocity_at_position(i).is_equal_approx(velocity)
		_check(valid and counts[0] > 1 and counts[1] > 1, "each point retains both slots and its own surface velocity at offset %d" % offset)
		if offset == 1:
			rider.get_child(0).free()
			await physics_frame
			await physics_frame

	rider.free()
	support.free()


func _large_compound_changes() -> void:
	var box := BoxShape3D.new()
	var body := PhysicsServer3D.body_create()
	var space := root.world_3d.space
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(body, space)
	for i in 66:
		PhysicsServer3D.body_add_shape(body, box.get_rid(), Transform3D(Basis(), Vector3(i * 2, 0, 50)))
	var query := PhysicsRayQueryParameters3D.create(Vector3(130, 2, 50), Vector3(130, -2, 50))
	var state := root.world_3d.direct_space_state
	await physics_frame
	_check(state.intersect_ray(query).get("shape", -1) == 65, "large compound reports the last attachment")
	PhysicsServer3D.body_remove_shape(body, 1)
	PhysicsServer3D.body_set_shape_disabled(body, 64, true)
	_check(state.intersect_ray(query).is_empty(), "retired compound fixture is not reported")
	PhysicsServer3D.body_set_shape_disabled(body, 64, false)
	_check(state.intersect_ray(query).get("shape", -1) == 64, "recreated fixture has its shifted slot")
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_set_space(body, space)
	_check(state.intersect_ray(query).get("shape", -1) == 64, "reattaching restores the compound slot")
	PhysicsServer3D.body_add_shape(body, box.get_rid(), Transform3D(Basis(), Vector3(132, 0, 50)))
	var appended := PhysicsRayQueryParameters3D.create(Vector3(132, 2, 50), Vector3(132, -2, 50))
	_check(state.intersect_ray(appended).get("shape", -1) == 65, "append after an interior removal gets the last slot")
	PhysicsServer3D.body_remove_shape(body, 65)
	PhysicsServer3D.body_remove_shape(body, 0)
	PhysicsServer3D.body_remove_shape(body, 0)
	_check(state.intersect_ray(query).get("shape", -1) == 62, "shrinking below the index threshold preserves slots")
	PhysicsServer3D.free_rid(body)


func _add_box(owner: CollisionObject3D, position: Vector3, size: Vector3, disabled: bool) -> void:
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	collision.position = position
	collision.shape = box
	collision.disabled = disabled
	owner.add_child(collision)


func _add_sphere(owner: CollisionObject3D, position: Vector3, disabled: bool) -> void:
	var collision: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.5
	collision.position = position
	collision.shape = sphere
	collision.disabled = disabled
	owner.add_child(collision)


func _find_rid(hits: Array[Dictionary], collider_rid: RID) -> Dictionary:
	for hit in hits:
		if hit.get("rid") == collider_rid:
			return hit
	return {}


func _find_contact(state: PhysicsDirectBodyState3D, collider_rid: RID) -> int:
	for index in state.get_contact_count():
		if state.get_contact_collider(index) == collider_rid:
			return index
	return -1


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
