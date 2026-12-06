extends SceneTree
## Surface motion changes response and query velocity, never the static geometry.

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _ticks(count: int) -> void:
	for tick in count: await physics_frame

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _box(owner: CollisionObject3D, size: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	owner.add_child(collision)

func _run() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(0, -0.5, 0)
	floor_body.constant_linear_velocity = Vector3.RIGHT * 2
	_box(floor_body, Vector3(30, 1, 30))
	root.add_child(floor_body)
	var body := RigidBody3D.new()
	body.position = Vector3(0, 0.5, 0)
	body.lock_rotation = true
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.max_contacts_reported = 8
	_box(body, Vector3.ONE)
	root.add_child(body)
	var rider := CharacterBody3D.new()
	rider.position = Vector3(0, 0.5, 4)
	_box(rider, Vector3.ONE)
	root.add_child(rider)
	for tick in 120:
		rider.velocity = Vector3.DOWN
		rider.move_and_slide()
		await physics_frame
	_check(body.position.x > 3.2 and body.linear_velocity.x > 1.8, "linear conveyor physically carries a rigid passenger")
	_check(rider.position.x > 3.8 and rider.get_platform_velocity().distance_to(Vector3.RIGHT * 2) < 0.01,
		"linear conveyor carries a character and reports surface velocity")
	var floor_state := PhysicsServer3D.body_get_direct_state(floor_body.get_rid())
	_check(floor_state.get_velocity_at_local_position(Vector3.RIGHT * 2).distance_to(Vector3.RIGHT * 2) < 0.001,
		"direct state uses the same surface point velocity")
	var query := PhysicsShapeQueryParameters3D.new()
	var query_box := BoxShape3D.new()
	query_box.size = Vector3.ONE
	query.shape = query_box
	query.transform.origin = Vector3(8, 0.45, 0)
	var hit := root.world_3d.direct_space_state.get_rest_info(query)
	_check(hit.get("rid") == floor_body.get_rid() and hit.linear_velocity.distance_to(Vector3.RIGHT * 2) < 0.001,
		"rest queries include conveyor velocity")
	var body_state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	_check(body_state.get_contact_count() > 0 and body_state.get_contact_collider_velocity_at_position(0).x > 1.8,
		"contact reports include conveyor velocity")
	# Stop and edit a sleeping pair: live surface edits must wake its occupant.
	floor_body.constant_linear_velocity = Vector3.ZERO
	body.linear_velocity = Vector3.ZERO
	body.sleeping = true
	await _ticks(4)
	floor_body.constant_linear_velocity = Vector3.LEFT * 2
	_check(not body_state.sleeping, "editing a static surface wakes touching sleepers")
	await _ticks(40)
	_check(body.linear_velocity.x < -1.8, "live conveyor reversal changes physical response")
	floor_body.constant_linear_velocity = Vector3.ZERO
	body.linear_velocity = Vector3.ZERO
	body.position = Vector3(2, 0.5, 0)
	floor_body.constant_angular_velocity = Vector3.UP
	await _ticks(35)
	var center := floor_body.position
	var expected := Vector3.UP.cross(body.position - center)
	_check(Vector3(body.linear_velocity.x, 0, body.linear_velocity.z).dot(expected) > 0.5,
		"an angular surface physically carries an offset rigid passenger")
	_check(floor_state.get_velocity_at_local_position(Vector3.RIGHT * 2).distance_to(Vector3(0, 0, -2)) < 0.001,
		"angular point velocity varies with position")
	var original := floor_body.transform
	PhysicsServer3D.body_set_space(floor_body.get_rid(), RID())
	PhysicsServer3D.body_set_space(floor_body.get_rid(), root.world_3d.space)
	_check(floor_state.get_velocity_at_local_position(Vector3.RIGHT * 2).distance_to(Vector3(0, 0, -2)) < 0.001,
		"surface settings survive detach and reattachment")
	await _ticks(4)
	_check(floor_body.transform == original and floor_body.rotation.is_zero_approx(), "surface velocities never translate or rotate static geometry")
	PhysicsServer3D.body_set_mode(floor_body.get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_mode(floor_body.get_rid(), PhysicsServer3D.BODY_MODE_STATIC)
	_check(floor_state.get_velocity_at_local_position(Vector3.RIGHT * 2).is_zero_approx(), "mode transitions discard obsolete surface velocity")
	for node in [body, rider, floor_body]: node.free()
	await _ticks(2)
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - stationary linear/angular surfaces, shared point velocity and live lifecycle")
	quit(1 if failures else 0)
