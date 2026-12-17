extends SceneTree

var failures := 0
var calls: Array[String] = []
var shape: RID

class StartupBody extends RigidBody3D:
	var first_step := -1.0

	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		if first_step < 0:
			first_step = state.step


func _initialize() -> void:
	var spawned := StartupBody.new()
	spawned.gravity_scale = 0
	root.add_child(spawned)
	spawned.position = Vector3(-4, 1.15, 24)
	for frame in 3: await physics_frame
	_check(spawned.first_step > 0 and is_equal_approx(spawned.position.z, 24.0), "no sync before the first step can overwrite a pending spawn transform")
	spawned.free()
	_run()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _body() -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	return body


func _integrate(state: PhysicsDirectBodyState3D) -> void:
	calls.append("force_sleep" if state.sleeping else "force")


func _sync(state: PhysicsDirectBodyState3D) -> void:
	calls.append("sync_sleep" if state.sleeping else "sync")


func _builtin(state: PhysicsDirectBodyState3D) -> void:
	calls.append("builtin")
	state.integrate_forces()


func _sleep_in_callback(state: PhysicsDirectBodyState3D) -> void:
	calls.append("force")
	state.sleeping = true


func _remove_in_callback(_state: PhysicsDirectBodyState3D, body: RID, other: RID, destroy: bool) -> void:
	calls.append("remove")
	if destroy:
		PhysicsServer3D.free_rid(body)
	else:
		PhysicsServer3D.body_set_space(body, other)


func _sleep_case(integration: bool, sync: bool) -> void:
	var label := "integration=%s sync=%s" % [integration, sync]
	var body := _body()
	if integration: PhysicsServer3D.body_set_force_integration_callback(body, _integrate)
	if sync: PhysicsServer3D.body_set_state_sync_callback(body, _sync)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	for tick in 3: await physics_frame
	calls.clear()
	for tick in 60: await physics_frame
	_check(calls.is_empty(), label + ": settled sleepers have no callbacks")
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	for tick in 4: await physics_frame
	_check(calls.size() >= (2 if integration and sync else 1) * 3, label + ": stationary awake bodies keep callbacks")
	if integration and sync:
		for index in calls.size():
			_check(calls[index] == ("force" if index % 2 == 0 else "sync"), "integration precedes sync")
	# A naturally sleeping body must publish its final transition, even to a
	# force-only subscription. Then the pending notification must be consumed.
	calls.clear()
	for tick in 180:
		await physics_frame
		if PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING):
			break
	await physics_frame
	_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), label + ": body settles")
	_check(calls.count("force_sleep") == (1 if integration else 0), label + ": final integration sleep notification")
	_check(calls.count("sync_sleep") == (1 if sync else 0), label + ": final sync sleep notification")
	calls.clear()
	for tick in 30: await physics_frame
	_check(calls.is_empty(), label + ": final notification is not repeated")
	PhysicsServer3D.body_set_force_integration_callback(body, Callable())
	PhysicsServer3D.body_set_state_sync_callback(body, Callable())
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	for tick in 3: await physics_frame
	_check(calls.is_empty(), label + ": removed callbacks stay removed")
	PhysicsServer3D.free_rid(body)


func _run() -> void:
	await physics_frame
	shape = PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.5)
	await _sleep_case(true, false)
	await _sleep_case(false, true)
	await _sleep_case(true, true)
	await _between_step_and_flush()
	var body := _body()
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 1.0)
	PhysicsServer3D.body_set_omit_force_integration(body, true)
	PhysicsServer3D.body_set_force_integration_callback(body, _builtin)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	calls.clear()
	for tick in 6: await physics_frame
	_check(calls.is_empty() and PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "integrate_forces callback cannot revive a sleeper")
	PhysicsServer3D.free_rid(body)
	body = _body()
	PhysicsServer3D.body_set_force_integration_callback(body, _sleep_in_callback)
	PhysicsServer3D.body_set_state_sync_callback(body, _sync)
	calls.clear()
	for tick in 4: await physics_frame
	_check(calls == ["force", "sync_sleep"], "sleep requested by integration still syncs once in order")
	PhysicsServer3D.free_rid(body)
	var other := PhysicsServer3D.space_create()
	for destroy in [false, true]:
		body = _body()
		PhysicsServer3D.body_set_force_integration_callback(body, _remove_in_callback.bind(body, other, destroy))
		PhysicsServer3D.body_set_state_sync_callback(body, _sync)
		calls.clear()
		for tick in 3: await physics_frame
		_check(calls == ["remove"], "integration transfer/deletion does not dispatch stale sync")
		if not destroy: PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(other)
	PhysicsServer3D.free_rid(shape)
	if failures == 0:
		print("RESULT: PASS - callback sleep eligibility, final notifications, wake and mutation safety")
	quit(1 if failures else 0)


func _between_step_and_flush() -> void:
	# Idle processing is after the native step but before the next query flush.
	# A queue based only on the previous move events would miss these wake-ups.
	var body := _body()
	PhysicsServer3D.body_set_state_sync_callback(body, _sync)
	var wakeups: Array[Callable] = [
		func(): PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, false),
		func(): PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT),
		func(): PhysicsServer3D.body_apply_central_impulse(body, Vector3.UP),
	]
	for wake in wakeups:
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		for tick in 3: await physics_frame
		await process_frame
		calls.clear()
		wake.call()
		await physics_frame
		_check(calls == ["sync"], "API wake after step is included in the very next flush")
	# An already queued move must still sync once if manually put to sleep in idle.
	await process_frame
	calls.clear()
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	await physics_frame
	_check(calls == ["sync_sleep"], "manual sleep preserves the pending final notification")
	calls.clear()
	for tick in 3: await physics_frame
	_check(calls.is_empty(), "consumed pending notification does not keep scanning the sleeper")
	PhysicsServer3D.free_rid(body)
