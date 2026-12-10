extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	await physics_frame
	var space := root.world_3d.space
	var shape := SphereShape3D.new()
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_add_shape(body, shape.get_rid())
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_LINEAR_DAMP, 0.0)
	PhysicsServer3D.body_set_space(body, space)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	for frame in 3:
		await physics_frame
	PhysicsServer3D.body_apply_central_force(body, Vector3(60, 0, 0))
	await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(body)
	_check(not state.sleeping and is_equal_approx(state.linear_velocity.x, 1.0), "a transient force wakes and integrates once")
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 1.0), "a consumed force is not replayed")
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_set_constant_force(body, Vector3(60, 0, 0))
	PhysicsServer3D.body_set_space(body, space)
	for frame in 2:
		await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 3.0), "reattachment preserves motion and the constant force integrates on both ticks")
	PhysicsServer3D.body_set_constant_force(body, Vector3.ZERO)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	await physics_frame
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_LINEAR_DAMP, 60.0)
	await physics_frame
	_check(state.sleeping, "changing default damping does not wake an idle body")
	state.linear_velocity = Vector3(8, 0, 0)
	await physics_frame
	_check(state.linear_velocity.x > 2.0 and state.linear_velocity.x < 5.0, "updated default damping affects actual velocity on wake")
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	state.linear_velocity = Vector3(8, 0, 0)
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 8.0), "a live body damping-mode change replaces the default")
	PhysicsServer3D.free_rid(body)
	await _persistent_lifecycle(shape.get_rid())
	if failures == 0:
		print("RESULT: PASS - one-shot and persistent forces, sleeping default damping, and live body settings")
	quit(1 if failures else 0)


func _persistent_lifecycle(shape: RID) -> void:
	var space := root.world_3d.space
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3.ONE)
	PhysicsServer3D.body_set_space(body, space)
	var state := PhysicsServer3D.body_get_direct_state(body)
	state.set_constant_force(Vector3.RIGHT * 60)
	state.set_constant_torque(Vector3.UP * 60)
	state.apply_central_force(Vector3.LEFT * 60)
	state.apply_torque(Vector3.DOWN * 60)
	await physics_frame
	_check(state.linear_velocity.is_zero_approx() and state.angular_velocity.is_zero_approx(), "transient cancellation does not double-apply persistent loads")
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 1) and is_equal_approx(state.angular_velocity.y, 1), "persistent force and torque resume after one-shot cancellation")
	state.set_constant_torque(Vector3.ZERO)
	state.angular_velocity = Vector3.ZERO
	state.linear_velocity = Vector3.ZERO
	state.apply_central_force(Vector3.RIGHT * 120)
	PhysicsServer3D.body_set_omit_force_integration(body, true)
	await physics_frame
	_check(state.linear_velocity.is_zero_approx(), "custom integration suppresses pending and persistent loads")
	PhysicsServer3D.body_set_omit_force_integration(body, false)
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 1), "returning to automatic integration restores the load without replaying omitted force")
	for mode in [PhysicsServer3D.BODY_MODE_STATIC, PhysicsServer3D.BODY_MODE_KINEMATIC]:
		PhysicsServer3D.body_set_mode(body, mode)
		await physics_frame
		_check(state.linear_velocity.is_zero_approx(), "non-dynamic modes do not integrate persistent loads")
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
		await physics_frame
		_check(is_equal_approx(state.linear_velocity.x, 1), "returning to rigid re-registers the unchanged load")
	# A same-space assignment unregisters/re-registers at the server boundary.
	PhysicsServer3D.body_set_space(body, space)
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 2), "same-space assignment retains persistent membership")
	var other := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(other, true)
	state.sleeping = true
	PhysicsServer3D.body_set_space(body, other)
	await physics_frame
	_check(state.sleeping, "loaded sleeper stays asleep across transfer")
	state.apply_central_impulse(Vector3.UP * 0.25)
	for tick in 2: await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 2), "transferred load resumes on impulse wake")
	PhysicsServer3D.free_rid(other)
	_check(PhysicsServer3D.body_get_space(body) == RID(), "space destruction detaches loaded survivor")
	PhysicsServer3D.body_set_space(body, space)
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 3), "surviving loaded body reattaches without stale membership")
	state.set_constant_force(Vector3.ZERO)
	await physics_frame
	_check(is_equal_approx(state.linear_velocity.x, 3), "clearing the last load retires persistent work")
	state.set_constant_force(Vector3.RIGHT * 60)
	PhysicsServer3D.free_rid(body)
	for tick in 2: await physics_frame
