extends SceneTree
## Area gravity must use native force integration without waking sleepers or moving kinematics.

class TrackedBody extends RigidBody3D:
	var syncs := 0
	func _integrate_forces(_state: PhysicsDirectBodyState3D) -> void:
		syncs += 1

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _box(size: Vector3) -> CollisionShape3D:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	return collision


func _area(at: Vector3) -> Area3D:
	var area := Area3D.new()
	area.position = at
	area.add_child(_box(Vector3(8, 200, 12)))
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity = 9.8
	root.add_child(area)
	return area


func _run() -> void:
	await _equivalent_gravity()
	await _sleep_and_modes()
	await _ccd()
	await _clipped_gravity()
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - area gravity substeps, damping, mass, modes, sleep/wake, locks and CCD")
	quit(1 if failures else 0)


func _equivalent_gravity() -> void:
	var fixtures: Array[Dictionary] = []
	for damp in [0.0, 4.0]:
		for linear_only in [false, true]:
			var x := fixtures.size() * 30.0
			var area := _area(Vector3(x + 10, 0, 0))
			var bodies: Array[RigidBody3D] = []
			for offset in [0, 10]:
				var body := RigidBody3D.new()
				body.position = Vector3(x + offset, 10, 0)
				body.mass = 5.0 if linear_only else 2.0
				body.lock_rotation = linear_only
				body.gravity_scale = 0
				body.can_sleep = false
				body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
				body.linear_damp = damp
				body.add_child(_box(Vector3.ONE))
				root.add_child(body)
				bodies.append(body)
			fixtures.append({"area": area, "bodies": bodies, "scale": 0.4 if linear_only else 1.0})
	for tick in 4: await physics_frame
	for fixture in fixtures:
		_check(fixture.area.overlaps_body(fixture.bodies[1]), "equivalence fixture is inside its area")
		for body in fixture.bodies: body.gravity_scale = fixture.scale
	for tick in 60: await physics_frame
	for fixture in fixtures:
		var a: RigidBody3D = fixture.bodies[0]
		var b: RigidBody3D = fixture.bodies[1]
		_check(absf(a.position.y - b.position.y) < 0.0002 and a.linear_velocity.distance_to(b.linear_velocity) < 0.0002,
			"identical world/area gravity agrees with damping, non-unit mass and rigid-linear mode")
		for body in fixture.bodies: body.free()
		fixture.area.free()


func _sleep_and_modes() -> void:
	var area := _area(Vector3(10, 0, 0))
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(10, -0.5, 0)
	floor_body.add_child(_box(Vector3(6, 1, 6)))
	root.add_child(floor_body)
	var body := TrackedBody.new()
	body.position = Vector3(10, 0.5, 0)
	body.add_child(_box(Vector3.ONE))
	root.add_child(body)
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.25)
	var kinematic := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(kinematic, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_collision_mask(kinematic, 0)
	PhysicsServer3D.body_add_shape(kinematic, shape)
	var initial := Transform3D(Basis(), Vector3(10, 6, 2))
	PhysicsServer3D.body_set_state(kinematic, PhysicsServer3D.BODY_STATE_TRANSFORM, initial)
	PhysicsServer3D.body_set_space(kinematic, root.world_3d.space)
	var locked := RigidBody3D.new()
	locked.position = Vector3(10, 8, -2)
	locked.axis_lock_linear_y = true
	locked.can_sleep = false
	locked.add_child(_box(Vector3.ONE))
	root.add_child(locked)
	for tick in 120: await physics_frame
	var locked_y_at_120 := locked.position.y
	body.syncs = 0
	var sleeping_ticks := 0
	for tick in 60:
		await physics_frame
		if body.sleeping: sleeping_ticks += 1
	_check(sleeping_ticks == 60 and body.syncs == 0, "area gravity leaves a resting body asleep without sync callbacks")
	var pose: Transform3D = PhysicsServer3D.body_get_state(kinematic, PhysicsServer3D.BODY_STATE_TRANSFORM)
	_check(pose.origin.distance_to(initial.origin) < 0.00001, "raw kinematic body is not accelerated by area gravity")
	# The native joint settles with finite compliance, not accumulating motion.
	_check(absf(locked.position.y - 8) < 0.0002 and absf(locked.position.y - locked_y_at_120) < 0.00001
		and absf(locked.linear_velocity.y) < 0.0001, "area gravity respects linear motion locks")
	# Like world gravity, changing a field does not implicitly wake an existing sleeper.
	area.gravity_direction = Vector3.UP
	for tick in 3: await physics_frame
	_check(body.sleeping, "editing area gravity does not continually wake a resting body")
	body.apply_central_impulse(Vector3.UP)
	for tick in 6: await physics_frame
	_check(not body.sleeping and body.linear_velocity.y > 1.0, "an impulse wakes the sleeper and the edited field takes effect")
	area.gravity_direction = Vector3.DOWN
	PhysicsServer3D.body_set_mode(kinematic, PhysicsServer3D.BODY_MODE_RIGID_LINEAR)
	PhysicsServer3D.body_set_state(kinematic, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	for tick in 6: await physics_frame
	var velocity: Vector3 = PhysicsServer3D.body_get_state(kinematic, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	_check(velocity.y < -0.5, "a body switched to rigid-linear receives area gravity")
	PhysicsServer3D.body_set_mode(kinematic, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_state(kinematic, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	for tick in 6: await physics_frame
	velocity = PhysicsServer3D.body_get_state(kinematic, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	_check(velocity == Vector3.ZERO, "switching back to kinematic stops area acceleration")
	PhysicsServer3D.body_set_param(kinematic, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 12.0)
	PhysicsServer3D.body_set_state(kinematic, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
	for tick in 3: await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(kinematic)
	_check(state.linear_velocity.is_equal_approx(Vector3.RIGHT), "commanded kinematic velocity ignores damping")
	PhysicsServer3D.body_set_mode(kinematic, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(kinematic, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
	for tick in 3: await physics_frame
	_check(state.linear_velocity.x > 0.4 and state.linear_velocity.x < 0.7, "configured damping resumes in rigid mode")
	PhysicsServer3D.free_rid(kinematic)
	PhysicsServer3D.free_rid(shape)
	body.free()
	locked.free()
	floor_body.free()
	area.free()


func _ccd() -> void:
	var fixtures: Array[Dictionary] = []
	for rotation in [Basis(), Basis(Vector3.FORWARD, PI / 2), Basis(Vector3.RIGHT, PI)]:
		var at := Vector3(fixtures.size() * 30, 0, 0)
		var area := _area(at)
		area.gravity_direction = rotation * Vector3.DOWN
		var surface := StaticBody3D.new()
		surface.transform = Transform3D(rotation, at)
		var collision := _box(Vector3(6, 0.025, 6))
		collision.position.y = -0.0125
		surface.add_child(collision)
		root.add_child(surface)
		var body := RigidBody3D.new()
		body.position = at + rotation * Vector3(0, 2, 0)
		body.gravity_scale = 0
		body.continuous_cd = true
		body.lock_rotation = true
		body.can_sleep = false
		var sphere := SphereShape3D.new()
		sphere.radius = 0.1
		collision = CollisionShape3D.new()
		collision.shape = sphere
		body.add_child(collision)
		root.add_child(body)
		fixtures.append({"body": body, "area": area, "surface": surface, "at": at, "rotation": rotation})
	for tick in 4: await physics_frame
	for fixture in fixtures:
		fixture.body.gravity_scale = 1
		fixture.body.linear_velocity = fixture.rotation * Vector3(0, -600, 0)
	for tick in 10:
		await physics_frame
		for fixture in fixtures:
			var body: RigidBody3D = fixture.body
			var local: Vector3 = fixture.rotation.inverse() * (body.position - fixture.at)
			_check(local.is_finite() and body.linear_velocity.is_finite() and local.y > 0.095,
				"area gravity CCD does not cross a thin floor, wall or ceiling")
	for fixture in fixtures:
		fixture.body.free()
		fixture.surface.free()
		fixture.area.free()


func _clipped_gravity() -> void:
	var wall := StaticBody3D.new()
	var panel := _box(Vector3(0.025, 6, 20))
	panel.position.x = 0.0125
	wall.add_child(panel)
	root.add_child(wall)
	var bodies: Array[RigidBody3D] = []
	for i in 4:
		var body := RigidBody3D.new()
		body.position = Vector3(-0.19, 0, -6 + 4 * i)
		body.continuous_cd = true
		body.can_sleep = false
		body.gravity_scale = 0
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.friction = 0
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.1
		shape.shape = sphere
		body.add_child(shape)
		root.add_child(body)
		bodies.append(body)
	var area := _area(bodies[3].position)
	area.get_child(0).shape.size.z = 2
	for tick in 4: await physics_frame
	_check(area.overlaps_body(bodies[3]) and not area.overlaps_body(bodies[2]), "separate area and world gravity lanes")
	bodies[0].constant_force = Vector3.UP * 9.8
	bodies[1].axis_lock_linear_y = true
	for body in bodies:
		body.gravity_scale = 1
		body.linear_velocity = Vector3.RIGHT * 30
	await physics_frame
	var speeds: Array[float] = []
	for body in bodies:
		var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
		_check(state.transform.origin.x < -0.09 and state.transform.origin.x > -0.15, "sweep stopped at the wall")
		speeds.append(state.linear_velocity.y)
	_check(absf(speeds[0]) < 0.0001 and absf(speeds[1]) < 0.0001, "CCD respects balanced loads and locked axes")
	_check(speeds[2] < 0 and absf(speeds[2] - speeds[3]) < 0.0001, "CCD clips equal world and area gravity equally")
	for body in bodies: body.free()
	area.free()
	wall.free()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("RESULT: FAIL - ", label)
