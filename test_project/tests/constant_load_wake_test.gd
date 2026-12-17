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
			# No load setter is called here: existing loads must resume on an
			# unrelated wake, including torque-only and off-center accumulators.
			state.apply_central_impulse(Vector3(0, 0, 0.01))
			for tick in 4: await physics_frame
			_check(absf(state.linear_velocity.x) + state.angular_velocity.length() > 0.1, label + ": persistent load resumes after an impulse wake")
			state.sleeping = true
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
			_check(state.sleeping, label + ": exact zero does not wake")
			_apply(body, state, operation, direct, 1e-10)
			_check(state.sleeping == (operation < 2), label + ": tiny additions still wake, negligible setters do not")
			PhysicsServer3D.free_rid(body)
	# A sleeping body's persistent load may also be edited before world attachment.
	for operation in 5:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(body, shape.get_rid())
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		_apply(body, null, operation, false, 0.0)
		_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached zero edit preserves sleep")
		_apply(body, null, operation, false, 6.0)
		_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached load edit wakes cached state")
		PhysicsServer3D.body_set_space(body, root.world_3d.space)
		_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached load edit attaches awake")
		PhysicsServer3D.free_rid(body)
	await _island_wake(shape.get_rid())
	await _falling_contact(shape.get_rid())
	if failures == 0:
		print("RESULT: PASS - persistent load API wake contracts and non-waking steady integration")
	quit(1 if failures else 0)


func _falling_contact(shape: RID) -> void:
	# Two touching boxes in free fall used to freeze in midair together.
	var bodies: Array[RID] = []
	for index in 2:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(body, shape)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3.UP * 0.998 * index))
		PhysicsServer3D.body_set_space(body, root.world_3d.space)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT * 3)
		bodies.append(body)
	PhysicsServer3D.body_set_max_contacts_reported(bodies[1], 4)
	for tick in 8: await physics_frame
	var peer := PhysicsServer3D.body_get_direct_state(bodies[1])
	_check(peer.get_contact_count() > 0, "falling boxes are in contact")
	var height := peer.transform.origin.y
	PhysicsServer3D.body_set_state(bodies[0], PhysicsServer3D.BODY_STATE_SLEEPING, true)
	_check(not peer.sleeping and peer.linear_velocity.x > 2.8, "contact peer retains velocity")
	for tick in 20: await physics_frame
	_check(peer.transform.origin.y < height - 0.2, "contact peer continues falling")
	for body in bodies: PhysicsServer3D.free_rid(body)


func _island_wake(shape: RID) -> void:
	# More dormant loads than awake native bodies forces the awake enumeration
	# path. A pin-joint wake must resume both loads without touching the setters.
	var bodies: Array[RID] = []
	for index in 8:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(body, shape)
		PhysicsServer3D.body_set_collision_layer(body, 0)
		PhysicsServer3D.body_set_collision_mask(body, 0)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
		PhysicsServer3D.body_set_space(body, root.world_3d.space)
		PhysicsServer3D.body_set_constant_force(body, Vector3.RIGHT * 60)
		bodies.append(body)
	var joint := PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_pin(joint, bodies[0], Vector3.ZERO, bodies[1], Vector3.ZERO)
	for tick in 2: await physics_frame
	var first := PhysicsServer3D.body_get_direct_state(bodies[0])
	var peer := PhysicsServer3D.body_get_direct_state(bodies[1])
	var moving := peer.linear_velocity
	first.sleeping = true
	_check(first.linear_velocity.is_zero_approx(), "sleep request stops the target")
	_check(not peer.sleeping and moving.x > 0.1 and peer.linear_velocity == moving, "pin peer keeps its motion")
	for index in range(1, bodies.size()): PhysicsServer3D.body_set_state(bodies[index], PhysicsServer3D.BODY_STATE_SLEEPING, true)
	for tick in 3: await physics_frame
	first.apply_central_force(Vector3.ZERO)
	first.apply_force(Vector3.ZERO, Vector3.UP)
	first.apply_torque(Vector3.ZERO)
	PhysicsServer3D.body_apply_central_impulse(bodies[0], Vector3.ZERO)
	PhysicsServer3D.body_apply_impulse(bodies[0], Vector3.ZERO, Vector3.UP)
	PhysicsServer3D.body_apply_torque_impulse(bodies[0], Vector3.ZERO)
	_check(first.sleeping and peer.sleeping, "zero commands leave the loaded island asleep")
	PhysicsServer3D.body_apply_central_impulse(bodies[0], Vector3.UP * 0.1)
	for tick in 4: await physics_frame
	for index in 2:
		var velocity: Vector3 = PhysicsServer3D.body_get_state(bodies[index], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		_check(absf(velocity.x - 4) < 0.001, "joint-island wake resumes both persistent loads")
	for index in range(2, bodies.size()):
		_check(PhysicsServer3D.body_get_state(bodies[index], PhysicsServer3D.BODY_STATE_SLEEPING), "unrelated loaded sleepers remain dormant")
	PhysicsServer3D.free_rid(joint)
	# Wake one loaded body through a real collision. Friction is disabled so
	# the transverse persistent load is independent of the impact response.
	var mover := bodies[-1]
	PhysicsServer3D.body_set_constant_force(mover, Vector3.ZERO)
	PhysicsServer3D.body_set_constant_force(bodies[0], Vector3(0, 0, 6))
	for body in [bodies[0], mover]:
		PhysicsServer3D.body_set_collision_layer(body, 1)
		PhysicsServer3D.body_set_collision_mask(body, 1)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_FRICTION, 0)
	PhysicsServer3D.body_set_state(bodies[0], PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D.IDENTITY)
	PhysicsServer3D.body_set_state(mover, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(-2, 0, 0)))
	for body in bodies: PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	PhysicsServer3D.body_set_state(mover, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT * 6)
	for tick in 30:
		await physics_frame
		if not PhysicsServer3D.body_get_state(bodies[0], PhysicsServer3D.BODY_STATE_SLEEPING): break
	for tick in 4: await physics_frame
	var contacted := PhysicsServer3D.body_get_direct_state(bodies[0])
	_check(not contacted.sleeping and contacted.linear_velocity.z > 0.3, "contact wake resumes the sleeper's existing load")
	for body in bodies: PhysicsServer3D.free_rid(body)
	for tick in 2: await physics_frame
