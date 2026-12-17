extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_baseline_separation()
	await _test_exception_allows_overlap()
	await _test_removal_restores_collision()
	await _test_free_with_live_exception()
	await _test_independent_sleep()
	_test_repeated_joint_policy()
	await _test_ccd_exception()
	await _test_motion_exceptions()
	await _test_joint_collision_policy()
	_test_detached_exception_cleanup()

	if failures == 0:
		print("RESULT: PASS - per-pair collision exceptions are honored")
	else:
		print("RESULT: FAIL - ", failures, " collision exception assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _test_baseline_separation() -> void:
	var a: RigidBody3D = _make_body(Vector3(0, 0, 0))
	var b: RigidBody3D = _make_body(Vector3(0, 0.2, 0))

	for frame in 90:
		await physics_frame

	_check(
		a.global_position.distance_to(b.global_position) > 0.5,
		"overlapping bodies push apart without an exception",
	)

	a.queue_free()
	b.queue_free()
	await physics_frame


func _test_exception_allows_overlap() -> void:
	var a: RigidBody3D = _make_body(Vector3(0, 0, 0))
	var b: RigidBody3D = _make_body(Vector3(0, 0.2, 0))
	a.add_collision_exception_with(b)

	for frame in 90:
		await physics_frame

	_check(
		a.global_position.distance_to(b.global_position) < 0.5,
		"excepted bodies interpenetrate instead of separating",
	)

	# Godot records the exception only on the body it was requested from, even though the
	# collision itself is disabled in both directions.
	var from_a: Array[PhysicsBody3D] = a.get_collision_exceptions()
	_check(from_a.size() == 1 and from_a[0] == b, "the exception is listed on the requesting body")
	_check(b.get_collision_exceptions().is_empty(), "the other body does not list it")

	a.queue_free()
	b.queue_free()
	await physics_frame


func _test_removal_restores_collision() -> void:
	var a: RigidBody3D = _make_body(Vector3(0, 0, 0))
	var b: RigidBody3D = _make_body(Vector3(0, 0.2, 0))
	a.add_collision_exception_with(b)

	for frame in 30:
		await physics_frame

	a.remove_collision_exception_with(b)
	_check(a.get_collision_exceptions().is_empty(), "removing clears the exception list")

	for frame in 90:
		await physics_frame

	_check(
		a.global_position.distance_to(b.global_position) > 0.5,
		"bodies collide again once the exception is removed",
	)

	a.queue_free()
	b.queue_free()
	await physics_frame


func _test_free_with_live_exception() -> void:
	# Free each side in turn: the body holding the list, then the body it points at.
	var a: RigidBody3D = _make_body(Vector3(0, 0, 0))
	var b: RigidBody3D = _make_body(Vector3(0, 0.2, 0))
	a.add_collision_exception_with(b)

	await physics_frame
	a.queue_free()

	for frame in 10:
		await physics_frame

	_check(is_instance_valid(b), "freeing the listing body does not crash")

	var c: RigidBody3D = _make_body(Vector3(5, 0, 0))
	var d: RigidBody3D = _make_body(Vector3(5, 0.2, 0))
	c.add_collision_exception_with(d)

	await physics_frame
	d.queue_free()

	for frame in 10:
		await physics_frame

	_check(is_instance_valid(c), "freeing the referenced body does not crash")

	b.queue_free()
	c.queue_free()
	await physics_frame


func _test_motion_exceptions() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position.y = -0.5
	var floor_collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 1, 10)
	floor_collision.shape = box
	floor_body.add_child(floor_collision)
	root.add_child(floor_body)
	var character := CharacterBody3D.new()
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	collision.shape = sphere
	character.add_child(collision)
	root.add_child(character)
	await physics_frame
	for mode in ["none", "forward", "reverse", "both", "remove_forward", "remove_both"]:
		if mode == "remove_forward":
			character.remove_collision_exception_with(floor_body)
		else:
			character.remove_collision_exception_with(floor_body)
			floor_body.remove_collision_exception_with(character)
			if mode in ["forward", "both"]: character.add_collision_exception_with(floor_body)
			if mode in ["reverse", "both"]: floor_body.add_collision_exception_with(character)
		for recovery in [false, true]:
			var params := PhysicsTestMotionParameters3D.new()
			params.from.origin.y = 0.1 if recovery else 2.0
			params.motion = Vector3.ZERO if recovery else Vector3(0, -3, 0)
			params.recovery_as_collision = true
			var result := PhysicsTestMotionResult3D.new()
			var hit := PhysicsServer3D.body_test_motion(character.get_rid(), params, result)
			var blocked: bool = mode in ["none", "remove_both"]
			_check(hit == blocked and (result.get_collision_count() > 0) == blocked,
				"%s exception during %s" % [mode, "recovery" if recovery else "sweep"])
			if not blocked:
				_check(result.get_travel().is_equal_approx(params.motion), "excepted motion remains complete")
	# Rebuilding endpoints retains one-sided ownership and reverse motion filtering.
	floor_body.add_collision_exception_with(character)
	PhysicsServer3D.body_set_space(floor_body.get_rid(), RID())
	PhysicsServer3D.body_set_space(floor_body.get_rid(), root.world_3d.space)
	var params := PhysicsTestMotionParameters3D.new()
	params.from.origin.y = 2
	params.motion = Vector3(0, -3, 0)
	_check(not PhysicsServer3D.body_test_motion(character.get_rid(), params, PhysicsTestMotionResult3D.new()), "reverse exception survives detach/reattach")
	# Ordinary direct queries must not inherit a character's pair exceptions.
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 2, 0), Vector3(0, -2, 0))
	ray.exclude = [character.get_rid()]
	_check(root.world_3d.direct_space_state.intersect_ray(ray).get("collider") == floor_body, "direct query is independent of motion exceptions")
	character.add_collision_exception_with(floor_body)
	floor_body.free()
	_check(character.get_collision_exceptions().is_empty(), "target deletion clears the remaining incoming list")
	character.free()
	await physics_frame


func _test_independent_sleep() -> void:
	var a := _make_body(Vector3.ZERO)
	var b := _make_body(Vector3.RIGHT * 20)
	b.can_sleep = true
	b.add_collision_exception_with(a)
	# A cannot sleep, but a filter must not make B part of its island.
	for tick in 90: await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(b.get_rid())
	_check(state.sleeping, "stationary peer sleeps independently of an always-awake owner")
	a.apply_central_impulse(Vector3.UP)
	_check(state.sleeping, "impulses do not reach an excluded peer")
	a.add_collision_exception_with(b)
	b.remove_collision_exception_with(a)
	_check(state.sleeping, "removing one reciprocal exclusion preserves sleep")
	a.remove_collision_exception_with(b)
	_check(state.sleeping, "removing the last distant exclusion preserves sleep")
	a.add_collision_exception_with(b)
	a.free()
	_check(state.sleeping and b.get_collision_exceptions().is_empty(), "deleting a distant owner leaves its peer asleep")
	b.free()


func _test_repeated_joint_policy() -> void:
	var a := _make_body(Vector3.ZERO)
	var b := _make_body(Vector3.RIGHT * 2)
	var joint := PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_pin(joint, a.get_rid(), Vector3.RIGHT, b.get_rid(), Vector3.LEFT)
	var first := PhysicsServer3D.body_get_direct_state(a.get_rid())
	var second := PhysicsServer3D.body_get_direct_state(b.get_rid())
	for disabled in [true, false]:
		PhysicsServer3D.joint_disable_collisions_between_bodies(joint, disabled)
		_check(not first.sleeping and not second.sleeping, "changed joint policy wakes both bodies")
		first.sleeping = true
		second.sleeping = true
		PhysicsServer3D.joint_disable_collisions_between_bodies(joint, disabled)
		_check(first.sleeping and second.sleeping, "unchanged joint policy preserves sleep: %s" % disabled)
	PhysicsServer3D.free_rid(joint)
	a.free()
	b.free()


func _test_ccd_exception() -> void:
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.025, 8, 8)
	collision.shape = box
	wall.add_child(collision)
	root.add_child(wall)
	for excluded in [true, false]:
		var bullet := _make_body(Vector3.LEFT * 2)
		bullet.continuous_cd = true
		if excluded: wall.add_collision_exception_with(bullet)
		bullet.linear_velocity = Vector3.RIGHT * 600
		for tick in 3: await physics_frame
		_check(bullet.position.x > 1 if excluded else bullet.position.x < 0, "CCD respects pair exclusion: %s" % excluded)
		bullet.free()
	wall.free()


func _test_detached_exception_cleanup() -> void:
	var target := StaticBody3D.new()
	var owners: Array[StaticBody3D] = []
	for index in 64:
		var owner := StaticBody3D.new()
		owner.add_collision_exception_with(target)
		target.add_collision_exception_with(owner)
		owners.append(owner)
	# Outgoing and incoming links can coexist, even before any native body exists.
	owners[0].remove_collision_exception_with(target)
	_check(target.get_collision_exceptions().size() == 64, "removal preserves opposite-direction ownership")
	owners[1].free()
	owners.remove_at(1)
	_check(target.get_collision_exceptions().size() == 63, "owner deletion removes only its actual incoming link")
	target.free()
	for owner in owners:
		_check(owner.get_collision_exceptions().is_empty(), "detached target cleanup leaves no stale list entry")
		owner.free()


func _test_joint_collision_policy() -> void:
	for stacked in [false, true]:
		var stand := StaticBody3D.new()
		stand.position = Vector3(60, 10, 0)
		var fixture := CollisionShape3D.new()
		fixture.shape = BoxShape3D.new()
		stand.add_child(fixture)
		root.add_child(stand)
		var body := _make_body(stand.position + Vector3.RIGHT * 0.25)
		body.max_contacts_reported = 4
		body.lock_rotation = true
		var pin := PinJoint3D.new()
		pin.position = body.position
		root.add_child(pin)
		pin.node_a = pin.get_path_to(stand)
		pin.node_b = pin.get_path_to(body)
		var rid := body.get_rid()
		var stand_rid := stand.get_rid()
		var extra := RID()
		if stacked:
			extra = PhysicsServer3D.joint_create()
			PhysicsServer3D.joint_make_pin(extra, stand_rid, Vector3.RIGHT * 0.25, rid, Vector3.ZERO)
			PhysicsServer3D.joint_disable_collisions_between_bodies(extra, true)
		for tick in 4: await physics_frame
		var state := PhysicsServer3D.body_get_direct_state(rid)
		var sweep := PhysicsTestMotionParameters3D.new()
		sweep.from.origin = stand.position + Vector3.RIGHT * 3
		sweep.motion = Vector3.LEFT * 4
		var recover := PhysicsTestMotionParameters3D.new()
		recover.from.origin = body.position
		recover.recovery_as_collision = true
		_check(state.get_contact_count() == 0 and not PhysicsServer3D.body_test_motion(rid, sweep) and not PhysicsServer3D.body_test_motion(rid, recover),
			"an excluded joint partner does not collide, block sweeps, or cause recovery")
		var ray := PhysicsRayQueryParameters3D.create(stand.position + Vector3.UP * 2, stand.position - Vector3.UP * 2, 1, [rid])
		_check(root.world_3d.direct_space_state.intersect_ray(ray).get("rid") == stand_rid, "standalone rays ignore joint exclusions")

		pin.free()
		if stacked:
			for tick in 3: await physics_frame
			_check(state.get_contact_count() == 0 and not PhysicsServer3D.body_test_motion(rid, sweep), "deleting one joint leaves the other exclusion in force")
			stand.add_collision_exception_with(body)
			PhysicsServer3D.joint_clear(extra)
			for tick in 3: await physics_frame
			_check(state.get_contact_count() == 0 and not PhysicsServer3D.body_test_motion(rid, sweep), "clearing a joint leaves an explicit exception in force")
			PhysicsServer3D.free_rid(extra)
			stand.remove_collision_exception_with(body)
		for tick in 5: await physics_frame
		_check(state.get_contact_count() > 0 and PhysicsServer3D.body_test_motion(rid, sweep),
			"removing the last blocker restores stationary contacts and motion hits")
		body.free()
		stand.free()


func _make_body(position: Vector3) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.position = position
	body.gravity_scale = 0.0
	body.can_sleep = false
	var collision: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.5
	collision.shape = sphere
	body.add_child(collision)
	root.add_child(body)
	return body


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
