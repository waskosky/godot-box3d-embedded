extends SceneTree

var calls := 0


func _initialize() -> void:
	call_deferred("_run")


func _sync(_state: PhysicsDirectBodyState3D) -> void:
	calls += 1


func _run() -> void:
	var space := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(space, true)
	var bodies: Array[RID] = []
	for index in 4:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
		PhysicsServer3D.body_set_state_sync_callback(body, _sync)
		PhysicsServer3D.body_set_space(body, space)
		bodies.append(body)
	for tick in 3: await physics_frame
	await process_frame # The last step has queued notifications in this space.
	PhysicsServer3D.free_rid(space)
	var ok := true
	for body in bodies:
		ok = ok and not PhysicsServer3D.body_get_space(body).is_valid()
	# Bodies can outlive their space and be reused, with no stale queue membership.
	PhysicsServer3D.body_set_space(bodies[0], root.world_3d.space)
	var before := calls
	for tick in 3: await physics_frame
	ok = ok and calls > before
	# Freeing the dispatching space finishes the user call, skips stale
	# state sync and detaches the surviving body before the next frame.
	var live := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(live, true)
	PhysicsServer3D.body_set_space(bodies[0], live)
	before = calls
	PhysicsServer3D.body_set_force_integration_callback(bodies[0], func(_state): PhysicsServer3D.free_rid(live))
	for tick in 2: await physics_frame
	ok = ok and calls == before and not PhysicsServer3D.body_get_space(bodies[0]).is_valid()
	for body in bodies: PhysicsServer3D.free_rid(body)
	print("RESULT: PASS - space teardown detaches pending callbacks and surviving bodies" if ok else "RESULT: FAIL - space teardown")
	quit(0 if ok else 1)
