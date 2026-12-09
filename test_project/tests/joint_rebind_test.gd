extends SceneTree
## Generic joint policy belongs to the RID, not the current native joint type.

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _make(joint: RID, a: RID, b: RID, kind: String) -> void:
	var anchor := Vector3(3, 0, 0)
	match kind:
		"pin": PhysicsServer3D.joint_make_pin(joint, a, anchor, b, Vector3.ZERO)
		"hinge": PhysicsServer3D.joint_make_hinge(joint, a, Transform3D(Basis(), anchor), b, Transform3D.IDENTITY)
		"slider": PhysicsServer3D.joint_make_slider(joint, a, Transform3D(Basis(), anchor), b, Transform3D.IDENTITY)


func _check_policy(joint: RID, body: RID, disabled: bool, label: String) -> void:
	_check(PhysicsServer3D.joint_is_disabled_collisions_between_bodies(joint) == disabled, label + ": collision policy retained")
	_check_motion(body, disabled, label)


func _check_motion(body: RID, disabled: bool, label: String) -> void:
	for recover in [false, true]:
		var parameters := PhysicsTestMotionParameters3D.new()
		parameters.from = Transform3D(Basis(), Vector3(-0.4 if recover else -3.0, 0, 0))
		parameters.motion = Vector3.ZERO if recover else Vector3(4, 0, 0)
		parameters.recovery_as_collision = true
		var result := PhysicsTestMotionResult3D.new()
		var hit := PhysicsServer3D.body_test_motion(body, parameters, result)
		_check(hit != disabled and PhysicsServer3D.body_test_motion(body, parameters) == hit,
			label + ": cast/recovery and optional result obey the policy")


func _run() -> void:
	var shape := BoxShape3D.new()
	var a := PhysicsServer3D.body_create()
	var b := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(a, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
	for body in [a, b]: PhysicsServer3D.body_add_shape(body, shape.get_rid())
	PhysicsServer3D.body_set_state(a, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(-3, 0, 0)))
	for body in [a, b]: PhysicsServer3D.body_set_space(body, root.world_3d.space)
	await physics_frame
	var joint := PhysicsServer3D.joint_create()
	for disabled in [true, false]:
		PhysicsServer3D.joint_disable_collisions_between_bodies(joint, disabled)
		for kind in ["pin", "pin", "hinge", "slider", "pin"]:
			_make(joint, a, b, kind)
			_check_policy(joint, a, disabled, kind)
		# Explicit clear removes the constraint but preserves supported generic settings,
		# as Godot's empty joint does. Repeated clear must keep the RID reusable.
		PhysicsServer3D.joint_clear(joint)
		PhysicsServer3D.joint_clear(joint)
		_check(PhysicsServer3D.joint_get_type(joint) == PhysicsServer3D.JOINT_TYPE_MAX, "clear removes the joint type")
		_check(PhysicsServer3D.joint_is_disabled_collisions_between_bodies(joint) == disabled, "clear retains generic policy")
		var motion := PhysicsTestMotionParameters3D.new()
		motion.from = Transform3D(Basis(), Vector3(-3, 0, 0))
		motion.motion = Vector3(4, 0, 0)
		_check(PhysicsServer3D.body_test_motion(a, motion), "clear removes the live collision exclusion")
		_make(joint, a, b, "slider")
		_check_policy(joint, a, disabled, "after clear")
	PhysicsServer3D.joint_disable_collisions_between_bodies(joint, true)
	PhysicsServer3D.body_set_space(b, RID())
	_make(joint, a, b, "hinge") # Policy also survives deferred native construction.
	PhysicsServer3D.body_set_space(b, root.world_3d.space)
	_check_policy(joint, a, true, "after deferred rebuild")
	# A replacement must stop excluding the former endpoint, not leave an old joint.
	var c := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(c, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(c, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(20, 0, 0)))
	PhysicsServer3D.body_set_space(c, root.world_3d.space)
	_make(joint, a, c, "pin")
	_check(PhysicsServer3D.joint_is_disabled_collisions_between_bodies(joint), "new endpoints retain generic policy")
	_check_motion(a, false, "replacement no longer excludes the old endpoint")
	PhysicsServer3D.free_rid(c)
	_check(PhysicsServer3D.joint_is_disabled_collisions_between_bodies(joint), "endpoint destruction retains requested policy")
	_make(joint, a, b, "pin")
	_check_policy(joint, a, true, "rebind after endpoint destruction")
	PhysicsServer3D.free_rid(joint)
	PhysicsServer3D.free_rid(a)
	PhysicsServer3D.free_rid(b)
	# Free a never-configured RID and a cleared RID as well as a live joint.
	joint = PhysicsServer3D.joint_create()
	PhysicsServer3D.free_rid(joint)
	joint = PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_clear(joint)
	PhysicsServer3D.free_rid(joint)
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - joint policy across type changes, clear, deferred construction and endpoint replacement")
	quit(1 if failures else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
