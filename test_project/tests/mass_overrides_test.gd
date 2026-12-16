extends SceneTree
## Analytic torque-response checks, independent of the direct-state tensor getters.

const IMPULSE := Vector3(0.4, -0.2, 0.1)
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _sum(a: Basis, b: Basis) -> Basis:
	return Basis(a.x + b.x, a.y + b.y, a.z + b.z)


func _shift(mass: float, offset: Vector3) -> Basis:
	var diagonal := Vector3.ONE * offset.length_squared()
	var outer := offset.outer(offset)
	return Basis((Vector3(diagonal.x, 0, 0) - outer.x) * mass,
		(Vector3(0, diagonal.y, 0) - outer.y) * mass,
		(Vector3(0, 0, diagonal.z) - outer.z) * mass)


func _tensor(half: Vector3, mass: float, poses: Array[Transform3D], center: Vector3, custom: Vector3 = Vector3.ZERO) -> Basis:
	if custom.x > 0 and custom.y > 0 and custom.z > 0:
		return Basis.from_scale(custom)
	var tensor := Basis.from_scale(Vector3.ZERO)
	var part_mass := mass / poses.size()
	var moments := part_mass / 3.0 * Vector3(half.y * half.y + half.z * half.z,
		half.x * half.x + half.z * half.z, half.x * half.x + half.y * half.y)
	for pose in poses:
		tensor = _sum(tensor, pose.basis * Basis.from_scale(moments) * pose.basis.transposed())
		tensor = _sum(tensor, _shift(part_mass, pose.origin - center))
	# An explicit axis is decoupled; the untouched automatic block is retained.
	for axis in 3:
		if custom[axis] <= 0: continue
		for other in 3:
			tensor[axis][other] = custom[axis] if other == axis else 0.0
			tensor[other][axis] = tensor[axis][other]
	return tensor


func _response(body: RID, tensor: Basis, rotation: Basis, label: String) -> void:
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_apply_torque_impulse(body, IMPULSE)
	var actual: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	var expected := rotation * tensor.inverse() * rotation.transposed() * IMPULSE
	if not actual.is_finite() or actual.distance_to(expected) > 0.0002 * maxf(1.0, expected.length()):
		failures += 1
		print("RESULT: FAIL - ", label, ": spin=", actual, " expected=", expected)


func _exercise(poses: Array[Transform3D], label: String) -> void:
	var shape := PhysicsServer3D.box_shape_create()
	var half := Vector3(1, 0.5, 0.25)
	PhysicsServer3D.shape_set_data(shape, half)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	var rotation := Basis(Vector3(1, 2, 3).normalized(), 0.47)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(rotation, Vector3(10, 20, 30)))
	for pose in poses:
		PhysicsServer3D.body_add_shape(body, shape, pose)
	var natural_center := Vector3.ZERO
	for pose in poses: natural_center += pose.origin / poses.size()
	# An override supplied before attachment must work on the very first impulse.
	var center := natural_center + Vector3(0.2, 1, -0.3)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
	_response(body, _tensor(half, 2, poses, center), rotation, label + " detached center")
	PhysicsServer3D.body_reset_mass_properties(body)
	_response(body, _tensor(half, 2, poses, natural_center), rotation, label + " automatic reset")
	for custom in [Vector3(8, 0, 0), Vector3(0, 9, 0), Vector3(0, 0, 10), Vector3(8, 9, 0), Vector3(8, 9, 10),
			Vector3(0.01, 0, 0), Vector3(0, 0.01, 0), Vector3(0, 0, 0.01), Vector3(0.01, 0.02, 0)]:
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, custom)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, custom)
		_response(body, _tensor(half, 2, poses, natural_center, custom), rotation, label + " custom " + str(custom))
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
		_response(body, _tensor(half, 2, poses, center, custom), rotation, label + " custom + center")
		PhysicsServer3D.body_reset_mass_properties(body)
		# Reapplying the same values after reset must restore the overrides.
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, custom)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
		_response(body, _tensor(half, 2, poses, center, custom), rotation, label + " same values after reset")
		PhysicsServer3D.body_reset_mass_properties(body)
	# Exact single-axis reproducer, with the two other axes automatic.
	if poses.size() == 1:
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(1, 0, 0))
		_response(body, _tensor(half, 2, poses, natural_center, Vector3(1, 0, 0)), rotation, "single-axis regression")
	PhysicsServer3D.body_reset_mass_properties(body)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
	var small_override := Vector3(0.01, 0, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, small_override)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 4.0)
	_response(body, _tensor(half, 4, poses, center, small_override), rotation, label + " mass edit")
	half *= 1.2
	PhysicsServer3D.shape_set_data(shape, half)
	_response(body, _tensor(half, 4, poses, center, small_override), rotation, label + " shared resize")
	for axis in [PhysicsServer3D.BODY_AXIS_ANGULAR_X, PhysicsServer3D.BODY_AXIS_ANGULAR_Y, PhysicsServer3D.BODY_AXIS_ANGULAR_Z]:
		PhysicsServer3D.body_set_axis_lock(body, axis, true)
	for axis in [PhysicsServer3D.BODY_AXIS_ANGULAR_X, PhysicsServer3D.BODY_AXIS_ANGULAR_Y, PhysicsServer3D.BODY_AXIS_ANGULAR_Z]:
		PhysicsServer3D.body_set_axis_lock(body, axis, false)
	_response(body, _tensor(half, 4, poses, center, small_override), rotation, label + " lock/unlock preserves overrides")
	PhysicsServer3D.body_reset_mass_properties(body)
	_response(body, _tensor(half, 4, poses, natural_center), rotation, label + " final reset")
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _detached_reset() -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.5)
	for reset_live in [false, true]:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(body, shape)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.RIGHT * 0.5)
		PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(3, 4, 5))
		if reset_live: PhysicsServer3D.body_set_space(body, root.world_3d.space)
		PhysicsServer3D.body_reset_mass_properties(body)
		if reset_live: PhysicsServer3D.body_set_space(body, RID())
		PhysicsServer3D.body_add_constant_force(body, Vector3.UP * 2, Vector3.ZERO)
		if PhysicsServer3D.body_get_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS) != Vector3.ZERO \
				or PhysicsServer3D.body_get_param(body, PhysicsServer3D.BODY_PARAM_INERTIA) != Vector3.ZERO \
				or PhysicsServer3D.body_get_param(body, PhysicsServer3D.BODY_PARAM_MASS) != 2.0 \
				or PhysicsServer3D.body_get_constant_torque(body) != Vector3.ZERO:
			failures += 1
			print("RESULT: FAIL - detached force used stale mass properties (reset live: ", reset_live, ")")
		PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _run() -> void:
	_detached_reset()
	_exercise([Transform3D.IDENTITY], "box")
	_exercise([Transform3D(Basis(Vector3.FORWARD, 0.6), Vector3(-1, 0, 0.2)),
		Transform3D(Basis(Vector3.RIGHT, -0.3), Vector3(1, 0.7, -0.2))], "compound")
	if failures == 0:
		print("RESULT: PASS - partial/full inertia, shifted centers and live mass overrides")
	quit(1 if failures else 0)
