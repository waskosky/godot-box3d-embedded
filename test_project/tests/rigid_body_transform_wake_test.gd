extends SceneTree

const SLEEPING: PhysicsServer3D.BodyState = PhysicsServer3D.BODY_STATE_SLEEPING
const TRANSFORM: PhysicsServer3D.BodyState = PhysicsServer3D.BODY_STATE_TRANSFORM

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.position.y = -0.5
	_add_box(floor_body, Vector3(12, 1, 12))
	var lifted: RigidBody3D = RigidBody3D.new()
	lifted.position = Vector3(-2, 2, 0)
	lifted.lock_rotation = true
	_add_box(lifted, Vector3.ONE)
	var turned: RigidBody3D = RigidBody3D.new()
	turned.position = Vector3(2, 2, 0)
	turned.rotation.y = 0.37
	_add_box(turned, Vector3.ONE)
	var spinner := RigidBody3D.new()
	spinner.position.y = 8
	spinner.gravity_scale = 0
	spinner.lock_rotation = true
	_add_box(spinner, Vector3.ONE)
	PhysicsServer3D.body_set_constant_torque(spinner.get_rid(), Vector3.UP)

	for _frame in 180:
		await physics_frame
		if _is_sleeping(lifted) and _is_sleeping(turned) and _is_sleeping(spinner):
			break
	_check(_is_sleeping(lifted) and _is_sleeping(turned), "both bodies settled and went to sleep")
	_check(_is_sleeping(spinner), "rotation lock allows a body under torque to settle")
	if failures > 0:
		quit(1)
		return

	var bodies: Array[RigidBody3D] = [lifted, turned]
	for body in bodies:
		var rid: RID = body.get_rid()
		PhysicsServer3D.body_set_state(rid, TRANSFORM, PhysicsServer3D.body_get_state(rid, TRANSFORM))
		_check(_is_sleeping(body), "rewriting the current physics pose did not wake the body")

	# Exercise the scene transform path used by scripts and inspector edits.
	var raised_y: float = lifted.global_position.y + 5.0
	lifted.global_position.y = raised_y
	lifted.force_update_transform()
	_check(not _is_sleeping(lifted), "moving a rotation-locked rigid body woke it")

	var turned_rid: RID = turned.get_rid()
	var pose: Transform3D = PhysicsServer3D.body_get_state(turned_rid, TRANSFORM)
	pose.basis = pose.basis.rotated(Vector3.UP, 0.45)
	PhysicsServer3D.body_set_state(turned_rid, TRANSFORM, pose)
	_check(not _is_sleeping(turned), "a rotation-only physics transform change woke the body")

	PhysicsServer3D.body_set_mode(spinner.get_rid(), PhysicsServer3D.BODY_MODE_RIGID_LINEAR)
	_check(_is_sleeping(spinner), "repeating the rotation lock did not wake the body")
	spinner.lock_rotation = false
	_check(not _is_sleeping(spinner), "unlocking rotation woke the body")
	for _frame in 20:
		await physics_frame
	_check(spinner.angular_velocity.y > 0.5, "unlocking rotation resumed the existing torque without an explicit wake")
	_check(lifted.global_position.y < raised_y - 0.2 and lifted.linear_velocity.y < -0.5,
			"the lifted body fell under gravity without an explicit wake")
	await _check_axis_lock_wake()
	if failures == 0:
		print("RESULT: PASS - changed rigid-body poses and axis locks wake sleepers; identical writes leave them asleep")
	quit(1 if failures > 0 else 0)


func _check_axis_lock_wake() -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.5)
	var released: Array[RID] = []
	for mode in [PhysicsServer3D.BODY_MODE_RIGID, PhysicsServer3D.BODY_MODE_RIGID_LINEAR]:
		for attached in [false, true]:
			var body := PhysicsServer3D.body_create()
			PhysicsServer3D.body_set_mode(body, mode)
			PhysicsServer3D.body_add_shape(body, shape)
			PhysicsServer3D.body_set_collision_layer(body, 0)
			PhysicsServer3D.body_set_collision_mask(body, 0)
			PhysicsServer3D.body_set_state(body, TRANSFORM, Transform3D(Basis.IDENTITY, Vector3(0, 10, 0)))
			if attached: PhysicsServer3D.body_set_space(body, root.world_3d.space)
			for axis in [1, 2, 4, 8, 16, 32]:
				PhysicsServer3D.body_set_axis_lock(body, axis, true)
				PhysicsServer3D.body_set_state(body, SLEEPING, true)
				PhysicsServer3D.body_set_axis_lock(body, axis, true)
				_check(PhysicsServer3D.body_get_state(body, SLEEPING), "identical enabled lock leaves sleeper asleep: %s/%s/%s" % [mode, attached, axis])
				PhysicsServer3D.body_set_axis_lock(body, axis, false)
				_check(not PhysicsServer3D.body_get_state(body, SLEEPING), "unlock wakes attached or detached rigid body: %s/%s/%s" % [mode, attached, axis])
				PhysicsServer3D.body_set_state(body, SLEEPING, true)
				PhysicsServer3D.body_set_axis_lock(body, axis, false)
				_check(PhysicsServer3D.body_get_state(body, SLEEPING), "identical disabled lock leaves sleeper asleep: %s/%s/%s" % [mode, attached, axis])
				PhysicsServer3D.body_set_axis_lock(body, axis, true)
				_check(not PhysicsServer3D.body_get_state(body, SLEEPING), "new lock wakes rigid body: %s/%s/%s" % [mode, attached, axis])
				PhysicsServer3D.body_set_axis_lock(body, axis, false)
			# Attaching a body after a detached edit must not restore stale sleep.
			if not attached:
				PhysicsServer3D.body_set_space(body, root.world_3d.space)
				_check(not PhysicsServer3D.body_get_state(body, SLEEPING), "detached lock edit survives attachment")
			PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_Y, true)
			PhysicsServer3D.body_set_state(body, SLEEPING, true)
			PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_Y, false)
			released.append(body)
	for tick in 20: await physics_frame
	for body in released:
		var pose: Transform3D = PhysicsServer3D.body_get_state(body, TRANSFORM)
		var velocity: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		_check(pose.origin.y < 9.8 and velocity.y < -0.5, "unlocking Y resumes gravity without an explicit wake")
		PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _add_box(body: PhysicsBody3D, size: Vector3) -> void:
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	root.add_child(body)


func _is_sleeping(body: RigidBody3D) -> bool:
	return PhysicsServer3D.body_get_state(body.get_rid(), SLEEPING)


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("RESULT: FAIL - ", description)
