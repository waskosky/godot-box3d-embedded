extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_jointed_targets()
	var floor_body := StaticBody3D.new()
	floor_body.position.y = -0.5
	var floor_collision := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(20, 1, 20)
	floor_collision.shape = floor_shape
	floor_body.add_child(floor_collision)
	root.add_child(floor_body)
	var character := CharacterBody3D.new()
	character.position.y = 1.6
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	collision.shape = sphere
	character.add_child(collision)
	root.add_child(character)
	await physics_frame
	await physics_frame
	for recovery in [false, true]:
		for exclusion in ["body", "object", "none"]:
			var parameters := PhysicsTestMotionParameters3D.new()
			parameters.from = character.global_transform
			parameters.from.origin.y = 0.2 if recovery else 1.6
			parameters.motion = Vector3.ZERO if recovery else Vector3(0, -2, 0)
			parameters.recovery_as_collision = true
			if exclusion == "body":
				parameters.exclude_bodies = [floor_body.get_rid()]
			elif exclusion == "object":
				parameters.exclude_objects = [floor_body.get_instance_id()]
			var result := PhysicsTestMotionResult3D.new()
			var hit := PhysicsServer3D.body_test_motion(character.get_rid(), parameters, result)
			if PhysicsServer3D.body_test_motion(character.get_rid(), parameters) != hit:
				_fail("omitting the result changed the %s hit decision (%s exclusion)" % ["recovery" if recovery else "cast", exclusion])
			if exclusion == "none":
				if not hit or result.get_collision_count() == 0:
					_fail("an earlier exclusion leaked into the next motion query")
			elif hit or result.get_collision_count() or not result.get_travel().is_equal_approx(parameters.motion) or not result.get_remainder().is_zero_approx():
				_fail("%s exclusion was ignored during %s" % [exclusion, "recovery" if recovery else "casting"])
	# Zero motion can still depenetrate without a reported collision.
	var stationary := PhysicsTestMotionParameters3D.new()
	stationary.from.origin = Vector3(0, 0.2, 0)
	stationary.motion = Vector3.ZERO
	stationary.recovery_as_collision = false
	var recovery_result := PhysicsTestMotionResult3D.new()
	if PhysicsServer3D.body_test_motion(character.get_rid(), stationary, recovery_result):
		_fail("stationary recovery was reported despite recovery_as_collision being disabled")
	if recovery_result.get_travel().y < 0.049 or recovery_result.get_collision_count() != 0:
		_fail("stationary recovery lost its displacement or retained contacts")
	if failures == 0:
		print("RESULT: PASS - motion handles optional results and exclusions for casts and recovery")
	quit(1 if failures else 0)


func _test_jointed_targets() -> void:
	var ps := PhysicsServer3D
	var space := ps.space_create()
	ps.space_set_active(space, true)
	var shape := BoxShape3D.new()
	var actor := ps.body_create()
	var near := ps.body_create()
	var far := ps.body_create()
	for body in [actor, near, far]:
		ps.body_set_mode(body, ps.BODY_MODE_KINEMATIC if body == actor else ps.BODY_MODE_RIGID)
		ps.body_add_shape(body, shape.get_rid())
		ps.body_set_space(body, space)
	ps.body_set_state(near, ps.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, Vector3.RIGHT * 3))
	ps.body_set_state(far, ps.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, Vector3.RIGHT * 6))
	ps.body_add_shape(near, shape.get_rid(), Transform3D(Basis.IDENTITY, Vector3.RIGHT))
	var link := ps.joint_create()
	var extra := ps.joint_create()
	ps.joint_make_pin(link, near, Vector3.ZERO, actor, Vector3.RIGHT * 3)
	ps.joint_disable_collisions_between_bodies(link, true)
	var params := PhysicsTestMotionParameters3D.new()
	params.motion = Vector3.RIGHT * 8
	var result := PhysicsTestMotionResult3D.new()

	# The near body starts with one link, then has more links than the mover.
	# Skipping both of its shapes must never hide the unrelated far body.
	for stacked in [false, true]:
		if stacked:
			ps.joint_make_pin(extra, near, Vector3.RIGHT * 3, far, Vector3.ZERO)
			ps.joint_disable_collisions_between_bodies(extra, true)
		if not ps.body_test_motion(actor, params, result) or result.get_collider_rid() != far:
			_fail("joint exclusion did not leave the later hit intact")
		params.exclude_bodies = [far]
		if ps.body_test_motion(actor, params):
			_fail("joint and per-call exclusions did not combine")
		params.exclude_bodies = []

	ps.joint_disable_collisions_between_bodies(link, false)
	if not ps.body_test_motion(actor, params, result) or result.get_collider_rid() != near:
		_fail("the next motion query retained an old joint exclusion")
	ps.body_add_collision_exception(near, actor)
	if not ps.body_test_motion(actor, params, result) or result.get_collider_rid() != far:
		_fail("reverse exception did not override the enabled joint")
	for rid in [extra, link, actor, near, far, space]:
		ps.free_rid(rid)


func _fail(message: String) -> void:
	failures += 1
	print("RESULT: FAIL - ", message)
