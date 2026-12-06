extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var space: RID = root.world_3d.space
	_check(space.is_valid(), "world has a valid physics space")
	if not space.is_valid():
		quit(1)
		return

	var expected_gravity: float = 3.25
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY, expected_gravity)
	var gravity: float = float(PhysicsServer3D.area_get_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY))
	_check(is_equal_approx(gravity, expected_gravity), "space RID reads and writes default-area parameters")

	var expected_instance_id: int = get_instance_id()
	PhysicsServer3D.area_attach_object_instance_id(space, expected_instance_id)
	var instance_id: int = PhysicsServer3D.area_get_object_instance_id(space)
	_check(instance_id == expected_instance_id, "space RID reads and writes the default-area instance ID")

	await _check_point_gravity(space)
	if failures == 0:
		print("RESULT: PASS - default-area parameters and uniform/point gravity")
	else:
		print("RESULT: FAIL - ", failures, " default-area assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _check_point_gravity(space: RID) -> void:
	# Attach before enabling the field to exercise the live uniform-to-point switch.
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY_VECTOR, Vector3.ZERO)
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY, 12.0)
	var left := _make_body(-5.0)
	var right := _make_body(5.0)
	right.mass = 4.0
	right.gravity_scale = 0.5
	var custom := _make_body(-12.0)
	custom.custom_integrator = true

	var replaced := _make_body(20.0)
	var area := Area3D.new()
	area.position = replaced.position
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3.BACK
	area.gravity = 6.0
	var sensor := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * 6.0
	sensor.shape = box
	area.add_child(sensor)
	root.add_child(area)
	for _frame in 4: await physics_frame
	_check(area.overlaps_body(replaced), "the override control overlaps its local area")

	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY_IS_POINT, true)
	for _frame in 15: await physics_frame
	_check(_gravity(left).is_equal_approx(Vector3.RIGHT * 12.0) and left.linear_velocity.x > 2.0,
			"the left body accelerates toward the default point")
	_check(_gravity(right).is_equal_approx(Vector3.LEFT * 6.0) and right.linear_velocity.x < -1.0,
			"the right body accelerates the other way with its own gravity scale and mass")
	_check(_gravity(custom).is_equal_approx(Vector3.RIGHT * 12.0) and custom.linear_velocity.is_zero_approx(),
			"custom integration can read the field without receiving its automatic force")
	_check(_gravity(replaced).is_equal_approx(Vector3.BACK * 6.0) and absf(replaced.linear_velocity.x) < 0.001,
			"a local replace override excludes the default point field")

	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE_COMBINE
	for _frame in 6: await physics_frame
	_check(_gravity(replaced).x < -10.0 and _gravity(replaced).z > 5.0 and replaced.linear_velocity.x < -0.5,
			"replace-combine still accumulates the default point field")

	right.linear_velocity = Vector3.ZERO
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY_IS_POINT, false)
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY_VECTOR, Vector3.UP)
	for _frame in 8: await physics_frame
	_check(_gravity(right).is_equal_approx(Vector3.UP * 6.0) and absf(right.linear_velocity.x) < 0.001
			and right.linear_velocity.y > 0.5, "switching back to uniform gravity removes the per-body force")


func _make_body(x: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.position.x = x
	body.can_sleep = false
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	body.add_child(collision)
	root.add_child(body)
	return body


func _gravity(body: RigidBody3D) -> Vector3:
	return PhysicsServer3D.body_get_direct_state(body.get_rid()).total_gravity


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
