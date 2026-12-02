extends SceneTree

var calls: Array[String] = []
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _integrate(_state: PhysicsDirectBodyState3D, tag: String) -> void:
	calls.append(tag)


func _sync(_state: PhysicsDirectBodyState3D) -> void:
	calls.append("sync")


func _expect(wanted: Array) -> void:
	calls.clear()
	for frame in 4:
		await physics_frame
	if calls.size() != wanted.size() * 4:
		failures += 1
	else:
		for i in calls.size():
			if calls[i] != wanted[i % wanted.size()]:
				failures += 1
				break


func _run() -> void:
	var home := root.world_3d.space
	var other := PhysicsServer3D.space_create()
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_set_state_sync_callback(body, _sync)
	PhysicsServer3D.body_set_space(body, home)
	await physics_frame
	await _expect(["sync"]) # Stationary but awake: sync without a move event.
	PhysicsServer3D.body_set_force_integration_callback(body, _integrate, "force")
	await _expect(["force", "sync"])
	PhysicsServer3D.body_set_state_sync_callback(body, Callable())
	await _expect(["force"])
	PhysicsServer3D.body_set_space(body, other)
	await _expect([]) # The old active space must not dispatch this callback.
	PhysicsServer3D.space_set_active(other, true)
	await _expect(["force"])
	PhysicsServer3D.body_set_force_integration_callback(body, Callable())
	await _expect([])
	PhysicsServer3D.body_set_state_sync_callback(body, _sync)
	await _expect(["sync"])
	PhysicsServer3D.free_rid(body)
	await _expect([])
	PhysicsServer3D.free_rid(other)
	if failures == 0:
		print("RESULT: PASS - callbacks track registration, ordering, active spaces and removal")
	else:
		print("RESULT: FAIL - callback dispatch mismatches: ", failures)
	quit(1 if failures else 0)
