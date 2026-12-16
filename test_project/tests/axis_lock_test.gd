extends SceneTree

const AXES := [
	PhysicsServer3D.BODY_AXIS_LINEAR_X, PhysicsServer3D.BODY_AXIS_LINEAR_Y,
	PhysicsServer3D.BODY_AXIS_LINEAR_Z, PhysicsServer3D.BODY_AXIS_ANGULAR_X,
	PhysicsServer3D.BODY_AXIS_ANGULAR_Y, PhysicsServer3D.BODY_AXIS_ANGULAR_Z,
]
const CENTER := Vector3(0.2, -0.3, 0.1)
const ROTATION := Vector3(0.3, -0.45, 0.64)

var failures := 0
var shape: RID


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _make_body(mask: int, offset: Vector3) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, CENTER)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP_MODE, PhysicsServer3D.BODY_DAMP_MODE_REPLACE)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.from_euler(ROTATION), offset))
	for axis in AXES:
		PhysicsServer3D.body_set_axis_lock(body, axis, (mask & axis) != 0)
	return body


func _linear(body: RID) -> Vector3:
	return PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)


func _angular(body: RID) -> Vector3:
	return PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)


func _center(body: RID, local_center := CENTER) -> Vector3:
	var pose: Transform3D = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	return pose * local_center


func _check_masks(space: RID) -> void:
	var bodies: Array[RID] = []
	var centers: Array[Vector3] = []
	for mask in 64:
		var body := _make_body(mask, Vector3(mask % 8, 20, mask / 8.0) * 4.0)
		PhysicsServer3D.body_set_space(body, space)
		bodies.append(body)
		centers.append(_center(body))
		for axis in AXES:
			_check(PhysicsServer3D.body_is_axis_locked(body, axis) == ((mask & axis) != 0), "lock round-trip %d / %d" % [mask, axis])
		# Impulses enter the native solver, so setter masking alone can't pass.
		PhysicsServer3D.body_apply_central_impulse(body, Vector3(1, 2, 3))
		PhysicsServer3D.body_apply_torque_impulse(body, Vector3(0.4, 0.6, 0.9))

	for tick in 12: await physics_frame
	for mask in bodies.size():
		var body := bodies[mask]
		var displacement := _center(body) - centers[mask]
		var spin := _angular(body)
		_check(displacement.is_finite() and spin.is_finite(), "finite lock state %d" % mask)
		for i in 3:
			_check(absf(displacement[i]) < 0.008 if mask & AXES[i] else displacement[i] > 0.10, "linear lock %d / %d: %s" % [mask, i, displacement])
			_check(absf(spin[i]) < 0.003 if mask & AXES[i + 3] else absf(spin[i]) > 0.08, "angular lock %d / %d: %s" % [mask, i, spin])
		PhysicsServer3D.free_rid(body)


func _check_edits(space: RID) -> void:
	var body := _make_body(PhysicsServer3D.BODY_AXIS_LINEAR_X | PhysicsServer3D.BODY_AXIS_ANGULAR_Z, Vector3.ZERO)
	var other := PhysicsServer3D.space_create()
	PhysicsServer3D.body_set_space(body, other)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	PhysicsServer3D.free_rid(other)
	PhysicsServer3D.body_set_space(body, space)
	_check(PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_SLEEPING), "sleep survives locked body transfer and space destruction")
	var new_center := Vector3(-0.3, 0.1, 0.2)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, new_center)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.from_euler(-ROTATION), Vector3(20, 4, 6)))
	var start := _center(body, new_center)
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID_LINEAR)
	PhysicsServer3D.body_apply_central_impulse(body, Vector3(2, 1, 0))
	PhysicsServer3D.body_apply_torque_impulse(body, Vector3.ONE)
	for tick in 6: await physics_frame
	_check(absf(_center(body, new_center).x - start.x) < 0.008, "lock reanchors after center/pose edits")
	_check(_angular(body).length() < 0.001, "rigid-linear locks all rotation")
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_X, false)
	PhysicsServer3D.body_apply_central_impulse(body, Vector3.RIGHT)
	PhysicsServer3D.body_apply_torque_impulse(body, Vector3(0.4, 0.6, 0.8))
	for tick in 6: await physics_frame
	_check(_center(body, new_center).x > start.x + 0.03, "released axis moves")
	_check(absf(_angular(body).z) < 0.003 and absf(_angular(body).x) > 0.08, "thaw restores only requested angular locks")

	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_X, true)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(2, 1, 0))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(1, 0, 2))
	for tick in 4: await physics_frame
	_check(_linear(body).distance_to(Vector3.UP) < 0.001 and _angular(body).distance_to(Vector3.RIGHT) < 0.001, "kinematic commands respect world locks")
	PhysicsServer3D.body_set_state_sync_callback(body, _ignore_sync)
	var pose: Transform3D = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, pose)
	var target := Transform3D(Basis(Vector3.BACK, 0.3) * pose.basis, pose.origin + Vector3(2, 0.3, 0))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	for tick in 4: await physics_frame
	var reached: Transform3D = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	_check(absf(reached.origin.x - pose.origin.x) < 0.0001 and reached.origin.y > pose.origin.y + 0.2
		and reached.basis.is_equal_approx(pose.basis), "animated kinematic targets respect the same mask")
	PhysicsServer3D.free_rid(body)


func _ignore_sync(_state: PhysicsDirectBodyState3D) -> void:
	pass


func _check_linear_anchors(space: RID) -> void:
	var bodies: Array[RID] = []
	var starts: Array[Vector3] = []
	for index in 3:
		var body := _make_body(PhysicsServer3D.BODY_AXIS_LINEAR_Y, Vector3(index * 4, 10, 0))
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 1.0)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
		PhysicsServer3D.body_set_space(body, space)
		bodies.append(body)
		starts.append(_center(body))
	# Finite solver deflection must not accumulate when another lock changes.
	# Include full/partial/free rotation transitions without a body mode change.
	const ANGULAR_MASKS := [0, 4, 7, 3]
	for tick in 120:
		var mask: int = ANGULAR_MASKS[tick % ANGULAR_MASKS.size()]
		for axis in 3:
			PhysicsServer3D.body_set_axis_lock(bodies[0], AXES[axis + 3], (mask & (1 << axis)) != 0)
		PhysicsServer3D.body_set_axis_lock(bodies[1], PhysicsServer3D.BODY_AXIS_LINEAR_X, tick % 2 == 0)
		await physics_frame
	for index in bodies.size():
		_check(absf(_center(bodies[index]).y - starts[index].y) < 0.0002, "unrelated lock edits preserve Y anchor: %d / %s" % [index, _center(bodies[index]) - starts[index]])

	var moving := bodies[2]
	PhysicsServer3D.body_set_state(moving, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(2, 0, 3))
	for tick in 12: await physics_frame
	var lock_at := _center(moving)
	_check(lock_at.x > starts[2].x + 0.3 and lock_at.z > starts[2].z + 0.4, "unlocked coordinates travel before enabling locks")
	PhysicsServer3D.body_set_axis_lock(moving, PhysicsServer3D.BODY_AXIS_LINEAR_X, true)
	PhysicsServer3D.body_set_axis_lock(moving, PhysicsServer3D.BODY_AXIS_LINEAR_Z, true)
	for tick in 12: await physics_frame
	_check(_center(moving).distance_to(lock_at) < 0.0002, "newly locked axes capture their current coordinates")
	PhysicsServer3D.body_set_axis_lock(moving, PhysicsServer3D.BODY_AXIS_LINEAR_X, false)
	PhysicsServer3D.body_set_axis_lock(moving, PhysicsServer3D.BODY_AXIS_LINEAR_Z, false)
	PhysicsServer3D.body_set_state(moving, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(2, 0, -3))
	for tick in 12: await physics_frame
	var relock_at := _center(moving)
	_check(relock_at.x > lock_at.x + 0.3 and relock_at.z < lock_at.z - 0.4, "released axes move independently of the remaining lock")
	PhysicsServer3D.body_set_axis_lock(moving, PhysicsServer3D.BODY_AXIS_LINEAR_X, true)
	PhysicsServer3D.body_set_axis_lock(moving, PhysicsServer3D.BODY_AXIS_LINEAR_Z, true)
	for tick in 12: await physics_frame
	_check(_center(moving).distance_to(relock_at) < 0.0002, "re-enabled axes use the new coordinates, not stale anchors")
	_check(absf(_center(moving).y - starts[2].y) < 0.0002, "newly enabled axes do not reanchor the continuously locked axis")
	for body in bodies: PhysicsServer3D.free_rid(body)


func _check_center_before_linear_lock(space: RID) -> void:
	const OFFSET := Vector3(0.5, 0.25, 0)
	for automatic in [false, true]:
		var body := _make_body(PhysicsServer3D.BODY_AXIS_ANGULAR_Y, Vector3.ZERO)
		PhysicsServer3D.body_set_space(body, space)
		if automatic:
			PhysicsServer3D.body_reset_mass_properties(body)
			PhysicsServer3D.body_set_shape_transform(body, 0, Transform3D(Basis(), OFFSET))
		else:
			PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, OFFSET)
		var start := _center(body, OFFSET)
		PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_X, true)
		for tick in 12: await physics_frame
		_check(_center(body, OFFSET).distance_to(start) < 0.0002 and _angular(body).length() < 0.0002,
				"first linear lock after center edit must not move or spin a resting body (automatic=%s)" % automatic)
		PhysicsServer3D.free_rid(body)


func _run() -> void:
	await physics_frame
	shape = PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3(0.5, 0.7, 0.9))
	await _check_masks(root.world_3d.space)
	await _check_edits(root.world_3d.space)
	await _check_linear_anchors(root.world_3d.space)
	await _check_center_before_linear_lock(root.world_3d.space)
	PhysicsServer3D.free_rid(shape)
	print("Axis-lock migration: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures > 0))
