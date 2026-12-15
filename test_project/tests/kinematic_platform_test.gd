extends SceneTree

class MovingPlatform extends AnimatableBody3D:
	var moving := false
	var speed := 0.6
	var angular_speed := 0.0
	func _physics_process(delta: float) -> void:
		if moving:
			var target := transform
			target.origin.x += speed * delta
			target.basis = Basis(Vector3.UP, angular_speed * delta) * target.basis
			transform = target

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var platform := MovingPlatform.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 1, 8)
	collision.shape = box
	platform.position.y = -0.5
	platform.add_child(collision)
	root.add_child(platform)
	var character := CharacterBody3D.new()
	var solid := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	solid.shape = capsule
	character.add_child(solid)
	character.position.y = 0.9
	root.add_child(character)
	await physics_frame
	await physics_frame
	platform.moving = true
	for frame in 120:
		character.velocity = Vector3(0, -1, 0)
		character.move_and_slide()
		await physics_frame
	if absf(platform.position.x - 1.2) > 0.04:
		_fail("animated target motion was lost or applied twice: %s" % platform.position)
	if absf(character.position.x - platform.position.x) > 0.04 or absf(character.position.y - 0.9) > 0.03 or not character.is_on_floor():
		_fail("grounded character did not ride its platform: %s / %s" % [character.position, platform.position])
	if absf(character.get_platform_velocity().x - 0.6) > 0.03:
		_fail("motion collisions did not report the animated platform velocity")
	platform.moving = false
	await physics_frame
	await physics_frame
	var stopped := platform.position
	for frame in 30:
		character.velocity = Vector3(0, -1, 0)
		character.move_and_slide()
		await physics_frame
	if platform.position.distance_to(stopped) > 0.001 or character.get_platform_velocity().length() > 0.03:
		_fail("a stopped animation retained velocity or drifted")
	var field := Area3D.new()
	field.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	field.gravity_direction = Vector3.RIGHT
	field.gravity = 6.0
	field.linear_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	field.angular_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	field.linear_damp = 30.0
	field.angular_damp = 30.0
	var sensor := CollisionShape3D.new()
	sensor.shape = box
	field.position = stopped
	field.add_child(sensor)
	root.add_child(field)
	for frame in 8:
		await physics_frame
	if not field.overlaps_body(platform) or platform.position.distance_to(stopped) > 0.001:
		_fail("a stopped target-driven platform drifted in local area gravity")
	# Area damping must not shorten the commanded translation or rotation.
	platform.speed = 0.02
	platform.angular_speed = 0.2
	platform.moving = true
	for frame in 60:
		character.velocity = Vector3(0, -1, 0)
		character.move_and_slide()
		await physics_frame
	if absf(platform.position.x - stopped.x - 0.02) > 0.005 or absf(platform.rotation.y - 0.2) > 0.01:
		_fail("small linear or angular target motion was lost")
	if absf(character.get_platform_angular_velocity().y - 0.2) > 0.03:
		_fail("motion collisions did not report angular platform velocity")
	await _check_repeated_targets(platform)
	field.free()
	await _check_velocity_takeover(platform)
	await _check_target_accuracy()
	if failures == 0:
		print("RESULT: PASS - animated kinematic targets move once, carry grounded characters and stop without drift")
	quit(1 if failures else 0)


func _check_repeated_targets(platform: MovingPlatform) -> void:
	platform.moving = false
	for _frame in 3: await physics_frame
	var rid := platform.get_rid()
	var start: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var target := start.translated(Vector3(0.1, 0, 0))
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, start)
	for _frame in 3: await physics_frame
	if not platform.global_transform.is_equal_approx(start):
		_fail("setting the current pose must cancel a different pending target")

	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.UP)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, start)
	for _frame in 3: await physics_frame
	if not platform.global_transform.is_equal_approx(start):
		_fail("setting the current pose must stop velocity-driven travel and rotation")

	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	for _frame in 3: await physics_frame
	var reached: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	if reached.origin.distance_to(target.origin) > 0.001:
		_fail("a repeated pending target must still apply once: %s vs %s" % [reached.origin, target.origin])


func _check_velocity_takeover(platform: MovingPlatform) -> void:
	var rid := platform.get_rid()
	var start := platform.transform
	# A redundant angular write used to cancel the scheduled linear stop.
	platform.transform = start.translated(Vector3(0.1, 0, 0))
	await physics_frame
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	for tick in 3: await physics_frame
	if platform.position.distance_to(start.origin + Vector3(0.1, 0, 0)) > 0.001:
		_fail("an angular write left a target-driven translation running")

	var turn := Basis(Vector3.UP, 0.05) * platform.basis
	platform.transform = Transform3D(turn, platform.position)
	await physics_frame
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
	for tick in 3: await physics_frame
	var linear: Vector3 = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	if platform.basis.x.distance_to(turn.x) > 0.0001 or not linear.is_equal_approx(Vector3.RIGHT):
		_fail("target rotation must stop without clearing an explicit linear velocity")
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)

	# Even an unchanged velocity command must supersede a not-yet-applied pose.
	start = platform.transform
	platform.transform = start.translated(Vector3.RIGHT)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	for tick in 2: await physics_frame
	if not platform.transform.is_equal_approx(start):
		_fail("an explicit zero failed to cancel a pending target")


func _check_target_accuracy() -> void:
	var platform := AnimatableBody3D.new()
	platform.sync_to_physics = false
	platform.position.y = 20
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 0.5, 0.04)
	collision.shape = box
	platform.add_child(collision)
	root.add_child(platform)
	for tick in 2: await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(platform.get_rid())
	var settled := Transform3D(Basis(Vector3.UP, PI / 4), platform.position)
	platform.transform = settled
	for tick in 60: await physics_frame
	if not state.sleeping:
		_fail("a completed turn must settle before the repeat check")
	PhysicsServer3D.body_set_state(platform.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, settled)
	await physics_frame
	if not state.sleeping or state.angular_velocity != Vector3.ZERO:
		_fail("repeating an authored rotation woke the platform")
	# Smaller than a typical approximate-equality tolerance, but a different command.
	platform.transform = Transform3D(Basis(Vector3.UP, PI / 4 + 0.000002), settled.origin)
	await physics_frame
	if state.sleeping or state.angular_velocity.y < 0.00005:
		_fail("a genuine small turn was treated as a repeated target")

	# A sub-limit rotation used to miss the last few centimeters of a thin platform.
	var turn := Transform3D(Basis(Vector3.UP, PI / 6), platform.position)
	platform.transform = turn
	await physics_frame
	var tip := turn * Vector3(4.9, 0, 0)
	var ray := PhysicsRayQueryParameters3D.create(tip + Vector3.UP, tip - Vector3.UP)
	if not state.transform.is_equal_approx(turn) or root.world_3d.direct_space_state.intersect_ray(ray).get("collider") != platform:
		_fail("one-step rotation missed the requested collision surface")

	var target := Transform3D(Basis(Vector3.UP, PI / 2) * turn.basis, turn.origin + Vector3(12, 0, 0))
	platform.transform = target
	await physics_frame
	if state.transform.origin.x <= 0 or state.transform.origin.x > 6.67 or state.angular_velocity.length() > PI * 15 + 0.001:
		_fail("a large target bypassed the native speed limits")
	for tick in 4: await physics_frame
	if not state.transform.is_equal_approx(target) or state.linear_velocity.length() > 0.001 or state.angular_velocity.length() > 0.001:
		_fail("a capped target must finish and stop without another write")

	platform.transform = turn
	await physics_frame
	var interrupt := state.transform
	platform.transform = interrupt
	for tick in 3: await physics_frame
	if not state.transform.is_equal_approx(interrupt):
		_fail("a new pose failed to cancel the remainder of a capped move")

	PhysicsServer3D.body_set_axis_lock(platform.get_rid(), PhysicsServer3D.BODY_AXIS_LINEAR_X, true)
	platform.transform = interrupt.translated(Vector3(100, 0, 1))
	await physics_frame
	PhysicsServer3D.body_set_axis_lock(platform.get_rid(), PhysicsServer3D.BODY_AXIS_LINEAR_X, false)
	for tick in 2: await physics_frame
	if not state.transform.is_equal_approx(interrupt.translated(Vector3.BACK)):
		_fail("blocked motion consumed the free axis budget or resumed after unlocking")

	# Direct edits while detached cancel travel but must not convert a single
	# target step's cached velocity into a permanent velocity command.
	var rid := platform.get_rid()
	platform.transform = turn
	await physics_frame
	PhysicsServer3D.body_set_space(rid, RID())
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, interrupt)
	PhysicsServer3D.body_set_space(rid, root.world_3d.space)
	for tick in 2: await physics_frame
	if not state.transform.is_equal_approx(interrupt):
		_fail("a detached pose edit lost the target's stop")
	platform.free()


func _fail(message: String) -> void:
	failures += 1
	print("RESULT: FAIL - ", message)
