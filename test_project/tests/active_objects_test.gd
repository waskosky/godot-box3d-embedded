extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var space := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(space, true)
	var area := PhysicsServer3D.area_create()
	PhysicsServer3D.area_set_space(area, space)
	var fixed := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(fixed, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(fixed, space)
	var counts: Array[int] = []
	await physics_frame
	counts.append(PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_ACTIVE_OBJECTS))

	var body := PhysicsServer3D.body_create()
	var shape := SphereShape3D.new()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_add_shape(body, shape.get_rid())
	PhysicsServer3D.body_set_space(body, space)
	for sleeping in [false, true, false]:
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, sleeping)
		await physics_frame
		counts.append(PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_ACTIVE_OBJECTS))
	PhysicsServer3D.space_set_active(space, false)
	await physics_frame
	counts.append(PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_ACTIVE_OBJECTS))
	for rid: RID in [body, fixed, area, space]:
		PhysicsServer3D.free_rid(rid)
	if counts == [0, 1, 0, 1, 0]:
		print("RESULT: PASS - active body count tracks sleep/wake, not areas, statics or inactive spaces")
		quit(0)
	else:
		print("RESULT: FAIL - unexpected active body counts: ", counts)
		quit(1)
