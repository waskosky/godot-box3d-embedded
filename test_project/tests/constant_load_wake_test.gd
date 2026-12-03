extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _apply(body: RID, state: PhysicsDirectBodyState3D, operation: int, direct: bool, value: float) -> void:
	var force := Vector3(value, 0, 0)
	var torque := Vector3(0, value, 0)
	if direct:
		match operation:
			0: state.set_constant_force(force)
			1: state.set_constant_torque(torque)
			2: state.add_constant_central_force(force)
			3: state.add_constant_force(force, Vector3.UP)
			4: state.add_constant_torque(torque)
	else:
		match operation:
			0: PhysicsServer3D.body_set_constant_force(body, force)
			1: PhysicsServer3D.body_set_constant_torque(body, torque)
			2: PhysicsServer3D.body_add_constant_central_force(body, force)
			3: PhysicsServer3D.body_add_constant_force(body, force, Vector3.UP)
			4: PhysicsServer3D.body_add_constant_torque(body, torque)


func _run() -> void:
	await physics_frame
	var shape := BoxShape3D.new()
	for direct in [false, true]:
		for operation in 5:
			var label := "%s operation %d" % ["direct state" if direct else "server", operation]
			var body := PhysicsServer3D.body_create()
			PhysicsServer3D.body_add_shape(body, shape.get_rid())
			PhysicsServer3D.body_set_collision_layer(body, 0)
			PhysicsServer3D.body_set_collision_mask(body, 0)
			PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
			PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
			PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
			PhysicsServer3D.body_set_space(body, root.world_3d.space)
			var state := PhysicsServer3D.body_get_direct_state(body)
			state.sleeping = true
			for tick in 3: await physics_frame
			_apply(body, state, operation, direct, 6.0)
			_check(not state.sleeping, label + ": explicit load wakes immediately")
			for tick in 4: await physics_frame
			_check(state.linear_velocity.length() + state.angular_velocity.length() > 0.1, label + ": load produces motion")
			state.sleeping = true
			for tick in 6: await physics_frame
			_check(state.sleeping, label + ": persistent integration does not wake every tick")
			if operation < 2:
				_apply(body, state, operation, direct, 6.0)
				_check(not state.sleeping, label + ": rewriting the same nonzero load wakes again")
			state.sleeping = true
			if direct:
				state.set_constant_force(Vector3.ZERO)
				state.set_constant_torque(Vector3.ZERO)
			else:
				PhysicsServer3D.body_set_constant_force(body, Vector3.ZERO)
				PhysicsServer3D.body_set_constant_torque(body, Vector3.ZERO)
			_check(state.sleeping, label + ": clearing loads does not wake")
			_apply(body, state, operation, direct, 0.0)
			_check(state.sleeping == (operation < 2), label + ": zero setters do not wake, additive APIs do")
			state.sleeping = true
			if operation < 2:
				_apply(body, state, operation, direct, 1e-10)
				_check(state.sleeping, label + ": negligible setter does not wake")
			PhysicsServer3D.free_rid(body)
	# A sleeping body's persistent load may also be edited before world attachment.
	for operation in 5:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(body, shape.get_rid())
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		_apply(body, null, operation, false, 6.0)
		_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached load edit wakes cached state")
		PhysicsServer3D.body_set_space(body, root.world_3d.space)
		_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached load edit attaches awake")
		PhysicsServer3D.free_rid(body)
	if failures == 0:
		print("RESULT: PASS - persistent load API wake contracts and non-waking steady integration")
	quit(1 if failures else 0)
