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
