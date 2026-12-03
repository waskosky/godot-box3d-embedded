extends SceneTree
## Compare reported properties, principal reconstruction and real impulse response.

var failures := 0
const IMPULSE := Vector3(0.4, -0.2, 0.1)


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("RESULT: FAIL - ", label)


func _sum(a: Basis, b: Basis) -> Basis:
	return Basis(a.x + b.x, a.y + b.y, a.z + b.z)


func _shift(mass: float, offset: Vector3) -> Basis:
	var diagonal := Vector3.ONE * offset.length_squared()
	var outer := offset.outer(offset)
	return Basis((Vector3(diagonal.x, 0, 0) - outer.x) * mass,
		(Vector3(0, diagonal.y, 0) - outer.y) * mass,
		(Vector3(0, 0, diagonal.z) - outer.z) * mass)


func _tensor(half: Vector3, mass: float, poses: Array[Transform3D], center: Vector3) -> Basis:
	var result := Basis.from_scale(Vector3.ZERO)
	var part := mass / poses.size()
	var moments := part / 3 * Vector3(half.y * half.y + half.z * half.z,
		half.x * half.x + half.z * half.z, half.x * half.x + half.y * half.y)
	for pose in poses:
		result = _sum(result, pose.basis * Basis.from_scale(moments) * pose.basis.transposed())
		result = _sum(result, _shift(part, pose.origin - center))
	return result


func _matrix_close(a: Basis, b: Basis) -> bool:
	var error := maxf((a.x - b.x).length(), maxf((a.y - b.y).length(), (a.z - b.z).length()))
	var scale := maxf(b.x.length(), maxf(b.y.length(), b.z.length()))
	return a.is_finite() and error <= 0.0003 * maxf(scale, 0.000001)


func _state(body: RID, local_tensor: Basis, center: Vector3, mass: float, label: String) -> void:
	var state := PhysicsServer3D.body_get_direct_state(body)
	var rotation := state.transform.basis
	var expected := rotation * local_tensor.inverse() * rotation.transposed()
	_check(_matrix_close(state.inverse_inertia_tensor, expected), label + " world tensor")
	var axes := state.principal_inertia_axes
	_check(_matrix_close(axes.transposed() * axes, Basis()) and absf(axes.determinant() - 1) < 0.0003, label + " orthonormal principal axes")
	var reconstructed := axes * Basis.from_scale(state.inverse_inertia) * axes.transposed()
	# Eigenvector signs/order are not unique. Only the reconstructed tensor is a contract.
	_check(_matrix_close(reconstructed, expected), label + " principal reconstruction")
	_check(state.center_of_mass_local.distance_to(center) < 0.0001, label + " local center")
	_check(state.center_of_mass.distance_to(rotation * center) < 0.0001, label + " relative world center")
	_check(absf(state.inverse_mass - 1.0 / mass) < 0.00001, label + " effective inverse mass")
	state.angular_velocity = Vector3.ZERO
	state.apply_torque_impulse(IMPULSE)
	_check(state.angular_velocity.distance_to(expected * IMPULSE) < 0.0003 * maxf(1, (expected * IMPULSE).length()), label + " torque response")
	state.angular_velocity = Vector3.ZERO


func _body(shape: RID, poses: Array[Transform3D]) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	for pose in poses: PhysicsServer3D.body_add_shape(body, shape, pose)
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	return body


func _geometry_contract(half: Vector3, poses: Array[Transform3D], label: String) -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, half)
	var body := _body(shape, poses)
	var center := Vector3.ZERO
	for pose in poses: center += pose.origin / poses.size()
	var tensor := _tensor(half, 2, poses, center)
	_state(body, tensor, center, 2, label + " initial")
	var rotation := Basis(Vector3(1, 2, 3).normalized(), 0.47)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(rotation, Vector3(10, 20, 30)))
	_state(body, tensor, center, 2, label + " rotated/translated")
	# Read again after native integration has changed the world orientation.
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(0.1, 0.2, 0.3))
	await physics_frame
	await physics_frame
	_state(body, tensor, center, 2, label + " stepped")
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _live_contract() -> void:
	var shape := PhysicsServer3D.box_shape_create()
	var half := Vector3(1, 0.5, 0.25)
	PhysicsServer3D.shape_set_data(shape, half)
	var poses: Array[Transform3D] = [Transform3D(Basis(Vector3.FORWARD, 0.6), Vector3(0.2, 0.3, 0))]
	var body := _body(shape, poses)
	_state(body, _tensor(half, 2, poses, poses[0].origin), poses[0].origin, 2, "live initial")
	poses[0] = Transform3D(Basis(Vector3.RIGHT, 0.4), Vector3(1, -0.3, 0.4))
	PhysicsServer3D.body_set_shape_transform(body, 0, poses[0])
	_state(body, _tensor(half, 2, poses, poses[0].origin), poses[0].origin, 2, "local pose edit")
	half *= 1.3
	PhysicsServer3D.shape_set_data(shape, half)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 4.0)
	_state(body, _tensor(half, 4, poses, poses[0].origin), poses[0].origin, 4, "resize/mass edit")
	var center := Vector3(0.2, 0.4, -0.6)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
	_state(body, _tensor(half, 4, poses, center), center, 4, "center edit")
	var custom := Vector3(8, 9, 10)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, custom)
	_state(body, Basis.from_scale(custom), center, 4, "custom tensor")
	PhysicsServer3D.body_reset_mass_properties(body)
	var automatic := _tensor(half, 4, poses, poses[0].origin)
	_state(body, automatic, poses[0].origin, 4, "reset")
	for mode in [PhysicsServer3D.BODY_MODE_STATIC, PhysicsServer3D.BODY_MODE_KINEMATIC, PhysicsServer3D.BODY_MODE_RIGID_LINEAR]:
		PhysicsServer3D.body_set_mode(body, mode)
		var state := PhysicsServer3D.body_get_direct_state(body)
		var inverse_mass := 0.25 if mode == PhysicsServer3D.BODY_MODE_RIGID_LINEAR else 0.0
		_check(absf(state.inverse_mass - inverse_mass) < 0.00001, "mode inverse mass")
		_check(_matrix_close(state.inverse_inertia_tensor, Basis.from_scale(Vector3.ZERO)), "mode zero tensor")
		_check(state.inverse_inertia == Vector3.ZERO, "mode zero principal inertia")
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
		_state(body, automatic, poses[0].origin, 4, "rigid mode restored")
	for axis in [PhysicsServer3D.BODY_AXIS_ANGULAR_X, PhysicsServer3D.BODY_AXIS_ANGULAR_Y, PhysicsServer3D.BODY_AXIS_ANGULAR_Z]:
		PhysicsServer3D.body_set_axis_lock(body, axis, true)
	var locked := PhysicsServer3D.body_get_direct_state(body)
	_check(locked.inverse_inertia == Vector3.ZERO and _matrix_close(locked.inverse_inertia_tensor, Basis.from_scale(Vector3.ZERO)), "fully locked zero inertia")
	for axis in [PhysicsServer3D.BODY_AXIS_ANGULAR_X, PhysicsServer3D.BODY_AXIS_ANGULAR_Y, PhysicsServer3D.BODY_AXIS_ANGULAR_Z]:
		PhysicsServer3D.body_set_axis_lock(body, axis, false)
	_state(body, automatic, poses[0].origin, 4, "unlocked")
	PhysicsServer3D.body_set_shape_disabled(body, 0, true)
	_check(PhysicsServer3D.body_get_direct_state(body).inverse_inertia == Vector3.ZERO, "disabled final fixture")
	PhysicsServer3D.body_set_shape_disabled(body, 0, false)
	_state(body, automatic, poses[0].origin, 4, "fixture reenabled")
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	_state(body, automatic, poses[0].origin, 4, "reattachment")
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _run() -> void:
	await _geometry_contract(Vector3(1, 0.5, 0.25), [Transform3D.IDENTITY], "aligned")
	await _geometry_contract(Vector3(1, 0.5, 0.25), [Transform3D(Basis(Vector3.FORWARD, PI / 4), Vector3(1, 2, 0.3))], "local rotation")
	await _geometry_contract(Vector3(1, 0.5, 0.25), [Transform3D(Basis(Vector3.FORWARD, 0.6), Vector3(-1, 0, 0.2)),
		Transform3D(Basis(Vector3.RIGHT, -0.3), Vector3(1, 0.7, -0.2))], "compound")
	await _geometry_contract(Vector3.ONE, [Transform3D(Basis(Vector3.UP, 0.4), Vector3.ZERO)], "repeated moments")
	await _geometry_contract(Vector3(0.01, 0.005, 0.0025), [Transform3D(Basis(Vector3.FORWARD, 0.6), Vector3.ZERO)], "small tensor")
	_live_contract()
	if failures == 0:
		print("RESULT: PASS - direct mass/center/tensor reporting and principal reconstruction")
	quit(1 if failures else 0)
