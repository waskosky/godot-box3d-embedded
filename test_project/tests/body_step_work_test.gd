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
	if failures == 0:
		print("RESULT: PASS - one-shot and persistent forces, sleeping default damping, and live body settings")
	quit(1 if failures else 0)
