extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var anchor: StaticBody3D = StaticBody3D.new()
	anchor.position = Vector3(0, 5, 0)
	var anchor_shape: CollisionShape3D = CollisionShape3D.new()
	var anchor_box: BoxShape3D = BoxShape3D.new()
	anchor_box.size = Vector3(0.4, 0.4, 0.4)
	anchor_shape.shape = anchor_box
	anchor.add_child(anchor_shape)
	root.add_child(anchor)

	var ball: RigidBody3D = RigidBody3D.new()
	ball.position = Vector3(0, 3, 0)
	ball.can_sleep = false
	var ball_shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.3
	ball_shape.shape = sphere
	ball.add_child(ball_shape)
	root.add_child(ball)

	var joint: PinJoint3D = PinJoint3D.new()
	root.add_child(joint)
	joint.node_a = joint.get_path_to(anchor)
	joint.node_b = joint.get_path_to(ball)
	joint.position = anchor.position

	await process_frame
	await process_frame

	var joint_rid: RID = joint.get_rid()
	PhysicsServer3D.pin_joint_set_local_a(joint_rid, Vector3(1, 0, 0))
	_check(
		PhysicsServer3D.pin_joint_get_local_a(joint_rid).is_equal_approx(Vector3(1, 0, 0)),
		"local anchor A round-trips through the server",
	)

	PhysicsServer3D.pin_joint_set_local_b(joint_rid, Vector3(0, 0.5, 0))
	_check(
		PhysicsServer3D.pin_joint_get_local_b(joint_rid).is_equal_approx(Vector3(0, 0.5, 0)),
		"local anchor B round-trips through the server",
	)

	for frame in 180:
		await physics_frame

	var settled_x: float = ball.global_position.x
	_check(settled_x > 0.5, "moving anchor A drags the hanging body toward it")

	# Move the anchor to the opposite side; the body must follow back across.
	ball.sleeping = true
	PhysicsServer3D.pin_joint_set_local_a(joint_rid, Vector3(-1, 0, 0))

	for frame in 240:
		await physics_frame

	_check(
		ball.global_position.x < settled_x - 0.5,
		"moving anchor A again moves the body in the solver, not just the cache",
	)

	joint.free()
	ball.free()
	anchor.free()
	await _check_free_rotation()
	if failures == 0:
		print("RESULT: PASS - pin joint anchors can change after creation")
	else:
		print("RESULT: FAIL - ", failures, " pin joint anchor assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _check_free_rotation() -> void:
	var shape := PhysicsServer3D.sphere_shape_create()
	PhysicsServer3D.shape_set_data(shape, 0.5)
	var fixtures: Array[Dictionary] = []
	for index in 5:
		var axis := [Vector3.RIGHT, Vector3.UP, Vector3.BACK][index % 3] as Vector3
		var at := Vector3(index * 4, 8, 0)
		var a := _spin_body(shape, at)
		var b := _spin_body(shape, at) if index == 4 else RID()
		var pin := RID()
		if index > 0: # The first body is an unpinned rotational control.
			pin = PhysicsServer3D.joint_create()
			PhysicsServer3D.joint_make_pin(pin, a, Vector3.ZERO, b, Vector3.ZERO if b.is_valid() else at)
		PhysicsServer3D.body_set_state(a, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, axis * 2)
		fixtures.append({"a":a, "b":b, "pin":pin, "axis":axis, "at":at})
	for phase in 3:
		for tick in 30: await physics_frame
		for fixture in fixtures:
			var spin: Vector3 = PhysicsServer3D.body_get_state(fixture.a, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
			_check(spin.distance_to(fixture.axis * 2) < 0.001, "COM pin preserves free spin across live tuning and rebuild")
			var pose: Transform3D = PhysicsServer3D.body_get_state(fixture.a, PhysicsServer3D.BODY_STATE_TRANSFORM)
			_check(pose.origin.distance_to(fixture.at) < 0.001, "free rotation does not release the positional anchor")
			if fixture.b.is_valid():
				var other_spin: Vector3 = PhysicsServer3D.body_get_state(fixture.b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
				_check(other_spin.length() < 0.001, "a pin at both centers does not transfer angular momentum")
			if not fixture.pin.is_valid(): continue
			if phase == 0:
				PhysicsServer3D.pin_joint_set_param(fixture.pin, PhysicsServer3D.PIN_JOINT_BIAS, 0.7)
				PhysicsServer3D.pin_joint_set_param(fixture.pin, PhysicsServer3D.PIN_JOINT_DAMPING, 0.4)
				_check(is_equal_approx(PhysicsServer3D.pin_joint_get_param(fixture.pin, PhysicsServer3D.PIN_JOINT_BIAS), 0.7)
					and is_equal_approx(PhysicsServer3D.pin_joint_get_param(fixture.pin, PhysicsServer3D.PIN_JOINT_DAMPING), 0.4), "unsupported tuning still round-trips")
			elif phase == 1:
				PhysicsServer3D.body_set_space(fixture.a, RID())
				PhysicsServer3D.body_set_space(fixture.a, root.world_3d.space)
	for fixture in fixtures:
		if fixture.pin.is_valid(): PhysicsServer3D.free_rid(fixture.pin)
		PhysicsServer3D.free_rid(fixture.a)
		if fixture.b.is_valid(): PhysicsServer3D.free_rid(fixture.b)
	PhysicsServer3D.free_rid(shape)


func _spin_body(shape: RID, at: Vector3) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), at))
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	return body


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
