extends SceneTree

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _sphere(body: CollisionObject3D, at: Vector3) -> void:
	body.position = at
	var fixture := CollisionShape3D.new()
	fixture.shape = SphereShape3D.new()
	body.add_child(fixture)
	root.add_child(body)


func _run() -> void:
	await _space_teardown()
	await _spinning_hit()
	await _compound_drag()

	var a := RigidBody3D.new()
	var b := RigidBody3D.new()
	for body: RigidBody3D in [a, b]:
		body.gravity_scale = 0
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		# Opt in before either the shape or the space exists.
		PhysicsServer3D.call("box3d_body_set_hit_events_enabled", body.get_rid(), true)
	_sphere(a, Vector3(-2, 0, 0))
	_sphere(b, Vector3(2, 0, 0))
	a.linear_velocity = Vector3(14, 0, 0)
	b.linear_velocity = Vector3(-6, 0, 0)
	a.angular_velocity = Vector3(0, 3, 0)
	var hit: Dictionary = {}
	for tick in 20:
		await physics_frame
		hit = PhysicsServer3D.call("box3d_body_take_hit", a.get_rid())
		if not hit.is_empty():
			break
	var other: Dictionary = PhysicsServer3D.call("box3d_body_take_hit", b.get_rid())
	_check(not hit.is_empty() and not other.is_empty(), "both listeners receive the impact")
	if not hit.is_empty() and not other.is_empty():
		_check(hit.linear_velocity.is_equal_approx(Vector3.RIGHT * 14) and hit.angular_velocity.is_equal_approx(Vector3.UP * 3), "pre-solver motion")
		_check(hit.collider_linear_velocity == other.linear_velocity and other.collider_angular_velocity == hit.angular_velocity, "sides agree")
		_check(hit.velocity_at_position.z < -0.8 and hit.velocity_at_position == other.collider_velocity_at_position, "rotation contributes at the hit point")
		_check(hit.collider == b.get_rid() and other.collider == a.get_rid(), "collider RID")
		_check(hit.normal.x < -0.99 and other.normal.x > 0.99 and absf(hit.approach_speed - 20) < 0.01, "opposed normals and closing speed")
		_check(a.linear_velocity.x < 10 and a.max_contacts_reported == 0, "separate from post-solver velocity and contact monitoring")
	_check(PhysicsServer3D.call("box3d_body_take_hit", a.get_rid()).is_empty(), "consumed once")
	a.free()
	b.free()

	var field := Area3D.new()
	field.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	field.gravity = 2.0
	field.gravity_direction = Vector3.DOWN
	_sphere(field, Vector3.ZERO)
	(field.get_child(0).shape as SphereShape3D).radius = 5
	var ball := RigidBody3D.new()
	ball.mass = PI / 6.0 # Volume of a radius 0.5 sphere; fluid density 1.
	ball.can_sleep = false
	_sphere(ball, Vector3.ZERO)
	for tick in 5: await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(ball.get_rid())
	_check(state.total_gravity.is_equal_approx(Vector3.DOWN * 2), "local field active")
	ball.linear_velocity = Vector3.ZERO
	for tick in 20:
		PhysicsServer3D.call("box3d_body_apply_buoyancy", ball.get_rid(), Vector3.UP, Vector3.UP * 2, 1.0, Vector3.ZERO, 0.0, 0.0, false)
		await physics_frame
	_check(absf(ball.linear_velocity.y) < 0.005, "equal density stays neutral under replacement gravity")
	ball.free()
	field.free()
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - pre-impact velocities and local buoyancy")
	quit(int(failures != 0))


func _space_teardown() -> void:
	var ps := PhysicsServer3D
	var space := ps.space_create()
	var destination := ps.space_create()
	ps.space_set_active(space, true)
	ps.space_set_active(destination, true)
	var shape := ps.sphere_shape_create()
	ps.shape_set_data(shape, 0.5)
	var a := ps.body_create()
	var b := ps.body_create()
	for body: RID in [a, b]:
		ps.body_set_mode(body, ps.BODY_MODE_RIGID if body == a else ps.BODY_MODE_STATIC)
		ps.body_set_param(body, ps.BODY_PARAM_GRAVITY_SCALE, 0)
		ps.body_add_shape(body, shape)
		ps.body_set_space(body, space)
		ps.call("box3d_body_set_hit_events_enabled", body, true)
	ps.body_set_state(a, ps.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3.LEFT * 1.001))
	ps.body_set_state(a, ps.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT * 12)
	var control: Dictionary = {}
	for tick in 4:
		await physics_frame
		control = ps.call("box3d_body_take_hit", b)
		if not control.is_empty():
			break
	_check(not control.is_empty(), "impact before space teardown")
	ps.free_rid(space)
	ps.body_set_space(a, destination)
	_check(ps.call("box3d_body_take_hit", a).is_empty(), "an unread hit cannot follow a body into a new space")
	for rid: RID in [a, b, shape, destination]:
		ps.free_rid(rid)


func _spinning_hit() -> void:
	var wall := StaticBody3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(1, 1, 10)
	var fixture := CollisionShape3D.new()
	fixture.shape = slab
	wall.add_child(fixture)
	root.add_child(wall)
	var ball := RigidBody3D.new()
	ball.gravity_scale = 0
	ball.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.linear_velocity = Vector3(8, 20, 0)
	ball.angular_velocity = Vector3.BACK * 50
	_sphere(ball, Vector3(-1.001, 0.49, 0))
	PhysicsServer3D.call("box3d_body_set_hit_events_enabled", ball.get_rid(), true)
	var hit: Dictionary = {}
	for tick in 5:
		await physics_frame
		hit = PhysicsServer3D.call("box3d_body_take_hit", ball.get_rid())
		if not hit.is_empty():
			break
	_check(not hit.is_empty(), "rotating glancing impact")
	if not hit.is_empty():
		_check(absf(hit.position.y - 0.49) < 0.001, "glancing hit stays on the incoming wall face")
		var relative: Vector3 = hit.velocity_at_position - hit.collider_velocity_at_position
		_check(absf(hit.approach_speed - 8) < 0.01 and absf(relative.dot(hit.normal) + 8) < 0.01, "incoming anchor velocities preserve closing speed")
	ball.free()
	wall.free()


func _compound_drag() -> void:
	var body := RigidBody3D.new()
	body.mass = 50
	body.gravity_scale = 0
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	for i in 8:
		var fixture := CollisionShape3D.new()
		fixture.shape = SphereShape3D.new()
		fixture.position = Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
		body.add_child(fixture)
	root.add_child(body)
	body.linear_velocity = Vector3.RIGHT
	for tick in 4:
		var speed := body.linear_velocity.x
		PhysicsServer3D.call("box3d_body_apply_buoyancy", body.get_rid(), Vector3.UP, Vector3.UP * 10, 1000.0, Vector3.ZERO, 2.0, 0.0, false)
		await physics_frame
		_check(body.linear_velocity.x >= -0.0001 and body.linear_velocity.x <= speed + 0.0001, "compound drag cannot reverse or accelerate a symmetric body")
	_check(body.linear_velocity.x < 0.5, "compound drag slows a moving body")

	# Resume from slow motion. The first long step used to reverse this body.
	var ps := PhysicsServer3D
	var state := ps.body_get_direct_state(body.get_rid())
	var scale_before := Engine.time_scale
	var normal_step := scale_before / Engine.physics_ticks_per_second
	Engine.time_scale = scale_before * 0.25
	for tick in 12:
		await physics_frame
		if state.step < normal_step * 0.5:
			break
	_check(state.step < normal_step * 0.5, "entered slow motion")
	Engine.time_scale = scale_before
	for tick in 12:
		body.linear_velocity = Vector3.RIGHT
		ps.call("box3d_body_apply_buoyancy", body.get_rid(), Vector3.UP, Vector3.UP * 10, 1000.0, Vector3.ZERO, 2.0, 0.0, false)
		await physics_frame
		if state.step > normal_step * 0.5:
			break
	_check(is_equal_approx(state.step, normal_step) and absf(state.linear_velocity.x) < 0.001,
			"drag uses the first resumed step, not the previous slow tick")

	# Even the same RID reattached immediately has a new native generation.
	body.linear_velocity = Vector3.RIGHT
	ps.call("box3d_body_apply_buoyancy", body.get_rid(), Vector3.UP, Vector3.UP * 10, 1000.0, Vector3.ZERO, 2.0, 0.0, false)
	ps.body_set_space(body.get_rid(), RID())
	ps.body_set_space(body.get_rid(), root.world_3d.space)
	await physics_frame
	_check(is_equal_approx(body.linear_velocity.x, 1.0), "queued drag does not follow a detached body")
	body.free()
