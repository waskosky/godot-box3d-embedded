extends SceneTree
## Cached area settings must remain live across edits, sleep and mode changes.

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _ticks(count: int = 4) -> void:
	for tick in count:
		await physics_frame


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var area := Area3D.new()
	area.monitoring = false
	area.monitorable = false
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3.UP
	area.gravity = 12.0
	area.linear_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.linear_damp = 0.0
	var area_collision := CollisionShape3D.new()
	var field := BoxShape3D.new()
	field.size = Vector3.ONE * 80
	area_collision.shape = field
	area.add_child(area_collision)
	root.add_child(area)
	var body := RigidBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = SphereShape3D.new()
	body.add_child(collision)
	body.sleeping = true
	root.add_child(body)
	await _ticks()
	area.gravity = 6.0
	area.linear_damp = 60.0
	await _ticks()
	_check(body.sleeping, "editing cached gravity/damping does not wake the occupant")
	body.linear_velocity = Vector3(8, 0, 0)
	await _ticks(1)
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	_check(state.linear_velocity.x > 2.0 and state.linear_velocity.x < 5.0 and state.linear_velocity.y > 0.01,
		"the very first wake step receives edited damping and gravity")
	area.linear_damp = 0.0
	await _ticks()
	body.linear_velocity = Vector3.ZERO
	await _ticks(1)
	_check(is_equal_approx(state.linear_velocity.y, 0.1), "cached uniform gravity is applied on every active step")
	# Motion never dirties the uniform cache. Switching to point gravity must
	# start position-dependent evaluation without requiring an overlap exit.
	area.gravity_point = true
	area.gravity_point_center = Vector3(10, 0, 0)
	body.linear_velocity = Vector3.ZERO
	await _ticks()
	_check(state.linear_velocity.x > 0.2, "switching a live field to point gravity refreshes active evaluation")
	area.position.x = -20
	body.linear_velocity = Vector3.ZERO
	await _ticks()
	_check(state.linear_velocity.x < -0.2, "moving a point field changes the live acceleration")
	body.sleeping = true
	await _ticks(2)
	area.position.x = 5
	area.gravity_point_center = Vector3(0, 0, 12)
	area.gravity = 12.0
	await _ticks(2)
	_check(body.sleeping, "moving and editing a point field leaves sleepers alone")
	body.linear_velocity = Vector3.UP
	await _ticks(1)
	_check(state.linear_velocity.z > 0.17 and state.linear_velocity.x > 0.06,
		"first wake uses the latest point field position, center and strength")
	# Move the field back, make it uniform, and retain a single physical overlap.
	area.position = Vector3.ZERO
	area.gravity_point = false
	area.gravity_direction = Vector3.UP
	PhysicsServer3D.body_set_mode(body.get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)
	body.linear_velocity = Vector3.ZERO
	await _ticks()
	_check(state.linear_velocity.is_zero_approx(), "mode changes remove a kinematic body from area-force work")
	PhysicsServer3D.body_set_mode(body.get_rid(), PhysicsServer3D.BODY_MODE_RIGID)
	await _ticks()
	_check(state.linear_velocity.y > 0.2, "returning to rigid restores area-force work without reentering")
	body.custom_integrator = true
	body.linear_velocity = Vector3.ZERO
	await _ticks()
	_check(state.linear_velocity.is_zero_approx(), "custom integrators retire cached automatic area forces")
	body.custom_integrator = false
	await _ticks()
	_check(state.linear_velocity.y > 0.2, "leaving custom integration restores the current field")
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_DISABLED
	body.linear_velocity = Vector3.ZERO
	await _ticks()
	_check(state.linear_velocity.y < -0.2, "removing the last override restores world gravity and retires cached forces")
	body.free()
	area.free()
	await _ticks(2)
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - cached area settings survive edits, first wake, point motion and body modes")
	quit(1 if failures else 0)
