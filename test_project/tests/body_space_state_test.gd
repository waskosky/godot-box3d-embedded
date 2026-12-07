extends SceneTree

var failures := 0
var shape: RID


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _body(mode := PhysicsServer3D.BODY_MODE_RIGID) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, mode)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	# Offset fixtures catch COM-rebuild changes to the restored linear velocity.
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis(), Vector3(0.4, 0.2, 0)))
	return body


func _motion(body: RID, linear: Vector3, angular: Vector3, label: String) -> void:
	var actual_linear: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	var actual_angular: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	_check(actual_linear.distance_to(linear) < 0.0001, label + ": current linear velocity")
	_check(actual_angular.distance_to(angular) < 0.0001, label + ": current angular velocity")


func _node() -> RigidBody3D:
	var body := RigidBody3D.new()
	body.gravity_scale = 0
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.collision_layer = 0
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	body.add_child(collision)
	return body


func _check_kinematic_freeze() -> void:
	var body := _node()
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	root.add_child(body)
	var rid := body.get_rid()
	body.linear_velocity = Vector3.RIGHT * 3
	body.angular_velocity = Vector3.UP * 2
	for tick in 3: await physics_frame
	_motion(rid, Vector3.RIGHT * 3, Vector3.UP * 2, "before freeze")
	var frozen_pose: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	body.freeze = true
	_motion(rid, Vector3.ZERO, Vector3.ZERO, "entering kinematic freeze")
	for tick in 8: await physics_frame
	_check(body.global_transform.is_equal_approx(frozen_pose), "kinematic freeze stops both travel and spin")
	body.freeze = false
	for tick in 3: await physics_frame
	_check(body.global_transform.is_equal_approx(frozen_pose), "thaw does not restore pre-freeze momentum")
	body.freeze = true
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
	for tick in 8: await physics_frame
	_check(body.global_position.x > frozen_pose.origin.x + 0.02, "explicit kinematic velocity still moves the body")
	body.free()


func _run() -> void:
	await physics_frame
	var home := root.world_3d.space
	var other := PhysicsServer3D.space_create() # Inactive: inspect before another simulation step.
	shape = PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.5)
	var body := _body()
	PhysicsServer3D.body_set_space(body, home)
	for tick in 3: await physics_frame
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(7, 0, 0))
	PhysicsServer3D.body_apply_central_impulse(body, Vector3(2, 0, 0))
	PhysicsServer3D.body_apply_torque_impulse(body, Vector3(0, 0.5, 0))
	for tick in 3: await physics_frame
	var linear: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	var angular: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	_check(linear.x > 8.9 and angular.length() > 0.1, "probe has simulated motion, not just setter values")
	PhysicsServer3D.body_set_space(body, RID())
	_motion(body, linear, angular, "detached")
	PhysicsServer3D.body_set_space(body, home)
	_motion(body, linear, angular, "reattached")
	PhysicsServer3D.body_set_space(body, other)
	_motion(body, linear, angular, "transferred")
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(4, 2, 1))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(0.2, 0.3, 0.4))
	PhysicsServer3D.body_set_space(body, home)
	_motion(body, Vector3(4, 2, 1), Vector3(0.2, 0.3, 0.4), "detached edits")
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	PhysicsServer3D.body_set_space(body, RID())
	_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached sleeper stays asleep")
	_motion(body, Vector3.ZERO, Vector3.ZERO, "sleep clears motion")
	PhysicsServer3D.body_set_space(body, home)
	_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "reattached sleeper stays asleep")
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_set_space(body, home)
	_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "disabling sleep while detached wakes on attachment")
	PhysicsServer3D.free_rid(body)
	for mode in [PhysicsServer3D.BODY_MODE_RIGID, PhysicsServer3D.BODY_MODE_RIGID_LINEAR]:
		body = _body(mode)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "sleep can be configured before attachment")
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(10, 20, 30)))
		_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "initial detached placement does not wake")
		PhysicsServer3D.body_set_space(body, home)
		for tick in 3: await physics_frame
		_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "initial rigid sleeper remains asleep")
		PhysicsServer3D.body_set_space(body, RID())
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
		PhysicsServer3D.body_set_space(body, home)
		_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached velocity edit wakes a sleeper")
		PhysicsServer3D.free_rid(body)
	body = _body()
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT)
	PhysicsServer3D.body_set_space(body, home)
	_check(not PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "detached mode change does not retain rigid sleep")
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID_LINEAR)
	PhysicsServer3D.body_set_space(body, home)
	_motion(body, Vector3.RIGHT, Vector3.ZERO, "detached rigid-linear mode")
	PhysicsServer3D.free_rid(body)
	var node := _node()
	root.add_child(node)
	for tick in 3: await physics_frame
	node.apply_central_impulse(Vector3(3, 0, 0))
	node.apply_torque_impulse(Vector3(0, 0.5, 0))
	for tick in 3: await physics_frame
	linear = PhysicsServer3D.body_get_state(node.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	angular = PhysicsServer3D.body_get_state(node.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	root.remove_child(node)
	root.add_child(node)
	_motion(node.get_rid(), linear, angular, "node remove/re-add")
	node.process_mode = Node.PROCESS_MODE_DISABLED
	for tick in 2: await physics_frame
	node.process_mode = Node.PROCESS_MODE_INHERIT
	_motion(node.get_rid(), linear, angular, "node disable/re-enable")
	node.free()
	node = _node()
	var parent := Node3D.new()
	parent.position = Vector3(10, 20, 30)
	root.add_child(parent)
	node.position = Vector3(1, 2, 3)
	node.sleeping = true
	parent.add_child(node)
	for tick in 3: await physics_frame
	_check(PhysicsServer3D.body_get_state(node.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING), "node starts asleep under a translated parent")
	_check(node.global_position.is_equal_approx(Vector3(11, 22, 33)), "initial sleeping node keeps its placement")
	node.free()
	parent.free()
	PhysicsServer3D.free_rid(other)
	PhysicsServer3D.free_rid(shape)
	await _check_kinematic_freeze()
	if failures == 0:
		print("RESULT: PASS - body space/node lifecycle, sleep and kinematic freeze")
	quit(1 if failures else 0)
