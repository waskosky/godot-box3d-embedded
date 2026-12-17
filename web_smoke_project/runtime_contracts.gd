extends Node3D
## Small live-edit scenarios that finish inside the existing smoke movement window.

class CallbackPayload extends RefCounted:
	var events: Array[String]
	var body: RID
	var destination: RID

	func _init(trace: Array[String], owner_body: RID, other_space: RID) -> void:
		events = trace
		body = owner_body
		destination = other_space

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			events.append("transfer")
			PhysicsServer3D.body_set_space(body, destination)


class GravitySleeper extends RigidBody3D:
	var syncs := 0
	func _integrate_forces(_state: PhysicsDirectBodyState3D) -> void:
		syncs += 1


var complete: bool = false
var materials_ok: bool = true
var joints_ok: bool = true
var hinge_impulse_ok: bool = false
var mesh_contacts_ok: bool = false
var world_joints_ok: bool = false
var ccd_response_ok: bool = false
var ccd_sensors_ok: bool = false
var motion_limits_ok: bool = false
var moving_mesh_ok: bool = false
var transform_wake_ok: bool = false
var callback_userdata_ok: bool = false
var mass_overrides_ok: bool = false
var direct_mass_state_ok: bool = false
var area_gravity_ok: bool = false
var area_detection_ok: bool = false
var area_composition_ok: bool = false
var surface_contacts_ok: bool = false
var body_space_state_ok: bool = false
var constant_load_wake_ok: bool = false
var impact_fluid_ok: bool = false
var callback_sleep_ok: bool = false
var _sleep_callback_counts: Array[int] = [0, 0]
var _sleep_callback_finals: Array[int] = [0, 0]
var _sleep_sync_finals := 0
var _sleep_builtin_calls := 0
var _callback_userdata_events: Array[String] = []


func _ready() -> void:
	position.x = 70
	_world_joint_contract()
	_ccd_response_contract()
	_ccd_sensor_contract()
	_motion_limit_contract()
	_moving_mesh_contract()
	_transform_wake_contract()
	_callback_userdata_contract()
	_mass_overrides_contract()
	_direct_mass_state_contract()
	_area_gravity_contract()
	_area_detection_contract()
	_area_composition_contract()
	_surface_contact_contract()
	_body_space_state_contract()
	_constant_load_wake_contract()
	_impact_fluid_contract()
	_callback_sleep_contract()
	_run()


func _area_composition_contract() -> void:
	var area := Area3D.new()
	area.position = Vector3(-30, 40, -190)
	area.collision_layer = 4096
	area.collision_mask = 4096
	area.add_child(_box(Vector3.ONE * 20))
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE_COMBINE
	area.gravity_direction = Vector3.RIGHT
	area.gravity = 6
	add_child(area)
	var body := RigidBody3D.new()
	body.position = area.position
	body.collision_layer = 4096
	body.collision_mask = 4096
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.add_child(_box(Vector3.ONE))
	add_child(body)
	for tick in 4: await get_tree().physics_frame
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	var expected := Vector3(6, -9.8, 0)
	var ok := area.overlaps_body(body) and state.total_gravity.distance_to(expected) < 0.001
	body.linear_velocity = Vector3.ZERO
	for tick in 6: await get_tree().physics_frame
	area_composition_ok = ok and state.linear_velocity.distance_to(expected * 0.1) < 0.001
	body.free()
	area.free()


func _surface_contact_contract() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(40, 25, -180)
	floor_body.collision_layer = 8192
	floor_body.collision_mask = 8192
	floor_body.constant_linear_velocity = Vector3.RIGHT * 2
	var floor_collision := _box(Vector3(20, 1, 20))
	floor_body.add_child(floor_collision)
	add_child(floor_body)
	var body := RigidBody3D.new()
	body.position = floor_body.position + Vector3.UP
	body.collision_layer = 8192
	body.collision_mask = 8192
	body.lock_rotation = true
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.max_contacts_reported = 8
	body.add_child(_box(Vector3.ONE))
	add_child(body)
	for tick in 60: await get_tree().physics_frame
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	var floor_state := PhysicsServer3D.body_get_direct_state(floor_body.get_rid())
	var ok := body.linear_velocity.x > 1.8 and body.position.x > floor_body.position.x + 1
	ok = ok and floor_state.get_velocity_at_local_position(Vector3.RIGHT).x == 2
	ok = ok and state.get_contact_count() > 0 and state.get_contact_collider_velocity_at_position(0).x == 2
	floor_body.constant_linear_velocity = Vector3.ZERO
	body.linear_velocity = Vector3.RIGHT * 2
	var impulse := Vector3.ZERO
	for tick in 60:
		await get_tree().physics_frame
		for contact in state.get_contact_count(): impulse += state.get_contact_impulse(contact)
	ok = ok and absf(impulse.x + 2) < 0.02 and absf(impulse.y - 9.8) < 0.03
	body.position = floor_body.position + Vector3(2, 1, 0)
	body.linear_velocity = Vector3.ZERO
	floor_body.constant_angular_velocity = Vector3.UP
	for tick in 30: await get_tree().physics_frame
	var expected := Vector3.UP.cross(body.position - floor_body.position)
	ok = ok and Vector3(body.linear_velocity.x, 0, body.linear_velocity.z).dot(expected) > 0.5
	ok = ok and floor_state.get_velocity_at_local_position(Vector3.RIGHT * 2).distance_to(Vector3(0, 0, -2)) < 0.001
	floor_body.constant_angular_velocity = Vector3.ZERO
	body.linear_velocity = Vector3.ZERO
	body.sleeping = true
	for tick in 2: await get_tree().physics_frame
	ok = ok and state.sleeping and state.get_contact_count() > 0
	PhysicsServer3D.body_set_param(body.get_rid(), PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.RIGHT * 0.25)
	for tick in 2: await get_tree().physics_frame
	ok = ok and not state.sleeping and state.get_contact_count() > 0
	for index in state.get_contact_count():
		ok = ok and state.get_contact_local_position(index).distance_to(state.get_contact_collider_position(index)) < 0.01
	PhysicsServer3D.body_reset_mass_properties(body.get_rid())
	for tick in 2: await get_tree().physics_frame
	body.sleeping = true
	PhysicsServer3D.body_set_max_contacts_reported(floor_body.get_rid(), 8)
	for tick in 2: await get_tree().physics_frame
	ok = ok and floor_state.get_contact_count() > 0
	PhysicsServer3D.body_set_max_contacts_reported(floor_body.get_rid(), 1)
	for tick in 2: await get_tree().physics_frame
	ok = ok and floor_state.get_contact_count() == 1 and floor_state.get_contact_collider(0) == body.get_rid()
	floor_body.collision_mask = 8192 | 4
	for tick in 2: await get_tree().physics_frame
	ok = ok and state.sleeping and state.get_contact_count() > 0
	floor_collision.disabled = true
	for tick in 4: await get_tree().physics_frame
	ok = ok and state.get_contact_count() == 0 and floor_body.position == Vector3(40, 25, -180)
	var floor_rid := floor_body.get_rid()
	PhysicsServer3D.body_set_mode(floor_rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_max_contacts_reported(floor_rid, 0)
	floor_collision.disabled = false
	body.position = floor_body.position + Vector3.UP
	body.linear_velocity = Vector3.ZERO
	for tick in 6: await get_tree().physics_frame
	body.sleeping = true
	for tick in 2: await get_tree().physics_frame
	ok = ok and state.sleeping and state.get_contact_count() > 0 and state.get_contact_collider(0) == floor_rid
	PhysicsServer3D.body_apply_central_force(floor_rid, Vector3.ZERO)
	PhysicsServer3D.body_apply_central_impulse(floor_rid, Vector3.UP)
	await get_tree().physics_frame
	ok = ok and state.sleeping and state.get_contact_count() > 0
	var floor_pose: Transform3D = PhysicsServer3D.body_get_state(floor_rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var moved_pose := floor_pose.translated(Vector3.RIGHT * 40)
	PhysicsServer3D.body_set_state(floor_rid, PhysicsServer3D.BODY_STATE_TRANSFORM, moved_pose)
	for tick in 2: await get_tree().physics_frame
	ok = ok and state.get_contact_count() == 0 and state.linear_velocity.y < 0
	surface_contacts_ok = ok
	body.free()
	floor_body.free()


func _area_detection_contract() -> void:
	var area := Area3D.new()
	area.position = Vector3(0, 30, -100)
	area.collision_layer = 4096
	area.collision_mask = 0
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3.UP
	area.gravity = 12
	var unused := _box(Vector3.ONE)
	unused.position.x = 50
	area.add_child(unused)
	add_child(area)
	area.add_child(_box(Vector3.ONE * 4)) # Live append; the sensor must see both visitors.
	var body := RigidBody3D.new()
	body.position = area.position
	body.collision_layer = 4096
	body.collision_mask = 4096
	var far_shape := _box(Vector3.ONE)
	far_shape.position.x = 100
	body.add_child(far_shape)
	var first := _box(Vector3.ONE * 0.3)
	var second := _box(Vector3.ONE * 0.3)
	second.position.x = 0.5
	body.add_child(first)
	body.add_child(second)
	var enters: Array = []
	var exits: Array = []
	area.body_shape_entered.connect(func(_rid, _node, other_shape, local_shape): enters.append([other_shape, local_shape]))
	area.body_shape_exited.connect(func(_rid, _node, other_shape, local_shape): exits.append([other_shape, local_shape]))
	add_child(body)
	for tick in 4: await get_tree().physics_frame
	var ok := not area.overlaps_body(body) and body.linear_velocity.y < 0
	area.collision_mask = 4096
	# A transient filter edit between sensor collection and signal delivery
	# must not lose either enter while the native pairs are retained.
	var driver := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_space(driver, get_world_3d().space)
	PhysicsServer3D.body_set_state_sync_callback(driver, func(_state): area.collision_mask = 0)
	await get_tree().physics_frame
	PhysicsServer3D.free_rid(driver)
	ok = ok and area.collision_mask == 0
	area.collision_mask = 4096
	for tick in 3: await get_tree().physics_frame
	ok = ok and area.overlaps_body(body) and enters.size() == 2 and enters.has([1, 1]) and enters.has([2, 1])
	var space := get_world_3d().space
	PhysicsServer3D.body_set_space(body.get_rid(), space)
	PhysicsServer3D.area_set_space(area.get_rid(), space)
	# Editing the local shape while still inside must not restart the pairs
	# or lose even one tick of upward gravity.
	body.linear_velocity = Vector3.ZERO
	for tick in 2:
		area.get_child(1).position.y = 0.1 * (tick + 1)
		await get_tree().physics_frame
	var body_state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	ok = ok and body_state.linear_velocity.y > 0.3
	ok = ok and area.overlaps_body(body) and enters.size() == 2 and exits.is_empty() and body_state.total_gravity.is_equal_approx(Vector3.UP * 12)
	body.gravity_scale = 0
	body.linear_velocity = Vector3.ZERO
	area.monitoring = false
	for tick in 2: await get_tree().physics_frame
	# The gravity field retains both pairs. Rearm before restoring the mask.
	area.collision_mask = 0
	area.monitoring = true
	area.collision_mask = 4096
	for tick in 2: await get_tree().physics_frame
	ok = ok and area.overlaps_body(body) and enters.size() == 4
	# Turning monitoring off emits Node-level cleanup signals; measure only the
	# fixture transitions after the new subscription is established.
	exits.clear()
	first.disabled = true
	for tick in 2: await get_tree().physics_frame
	ok = ok and area.overlaps_body(body) and exits == [[1, 1]]
	second.disabled = true
	for tick in 2: await get_tree().physics_frame
	ok = ok and not area.overlaps_body(body) and exits == [[1, 1], [2, 1]]
	var visitor := Area3D.new()
	visitor.position = area.position
	visitor.collision_layer = 4096
	visitor.collision_mask = 8192
	visitor.monitoring = false
	visitor.monitorable = false
	visitor.add_child(_box(Vector3.ONE))
	add_child(visitor)
	for tick in 2: await get_tree().physics_frame
	ok = ok and not area.overlaps_area(visitor)
	visitor.monitorable = true
	for tick in 2: await get_tree().physics_frame
	ok = ok and area.overlaps_area(visitor)
	# Only the previously passive visitor's mask can admit this body.
	body.collision_layer = 8192
	body.collision_mask = 0
	first.disabled = false
	visitor.monitoring = true
	for tick in 2: await get_tree().physics_frame
	ok = ok and area.overlaps_area(visitor) and visitor.overlaps_body(body)
	visitor.monitoring = false
	visitor.monitorable = false
	for tick in 2: await get_tree().physics_frame
	ok = ok and not area.overlaps_area(visitor)
	visitor.free()
	body.free()
	area.monitoring = false
	area.monitorable = false
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_DISABLED
	for tick in 2: await get_tree().physics_frame
	var center := area.global_position
	var query := PhysicsRayQueryParameters3D.create(center + Vector3.UP * 4, center - Vector3.UP * 4, 4096)
	query.collide_with_bodies = false
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	area_detection_ok = ok and not hit.is_empty() and hit.collider == area
	area.free()


func _state_contract_body() -> RigidBody3D:
	var body := RigidBody3D.new()
	body.gravity_scale = 0
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.collision_layer = 0
	body.collision_mask = 0
	body.add_child(_box(Vector3.ONE))
	return body


func _impact_fluid_contract() -> void:
	var car := _state_contract_body()
	(car.get_child(0) as CollisionShape3D).shape = SphereShape3D.new()
	var wall := StaticBody3D.new()
	wall.add_child(_box(Vector3(1, 10, 1)))
	wall.position = Vector3(2, 80, 0)
	car.position = Vector3(0, 80, 0)
	car.collision_layer = 1 << 27
	wall.collision_layer = car.collision_layer
	car.collision_mask = car.collision_layer
	wall.collision_mask = car.collision_layer
	add_child(wall)
	add_child(car)
	PhysicsServer3D.call("box3d_body_set_hit_events_enabled", car.get_rid(), true)
	car.linear_velocity = Vector3(12, 8, 0)
	car.angular_velocity = Vector3.BACK * 20
	var hit: Dictionary = {}
	var incoming_y := 0.0
	for tick in 15:
		incoming_y = car.global_position.y
		await get_tree().physics_frame
		hit = PhysicsServer3D.call("box3d_body_take_hit", car.get_rid())
		if not hit.is_empty():
			break
	var ok: bool = not hit.is_empty() and hit.normal.x < -0.99 and absf(hit.linear_velocity.x - 12) < 0.01
	if ok:
		var relative: Vector3 = hit.velocity_at_position - hit.collider_velocity_at_position
		ok = absf(hit.approach_speed - 12) < 0.01 and absf(relative.dot(hit.normal) + hit.approach_speed) < 0.01
		ok = ok and absf(hit.position.y - incoming_y) < 0.001
	ok = ok and PhysicsServer3D.call("box3d_body_take_hit", wall.get_rid()).is_empty()
	car.free()
	wall.free()
	var box := _state_contract_body()
	box.gravity_scale = 1
	box.position = Vector3(0, 85, 0)
	add_child(box)
	for tick in 8:
		PhysicsServer3D.call("box3d_body_apply_buoyancy", box.get_rid(), Vector3.UP, Vector3.UP * 90, 2.0, Vector3.ZERO, 0.0, 0.0, true)
		await get_tree().physics_frame
	impact_fluid_ok = ok and box.linear_velocity.y > 0.5
	box.free()
	var raft := _state_contract_body()
	raft.position = Vector3(0, 85, 0)
	for i in 8:
		var fixture := raft.get_child(0) as CollisionShape3D if i == 0 else _box(Vector3.ONE)
		fixture.position = Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
		if i != 0:
			raft.add_child(fixture)
	add_child(raft)
	raft.linear_velocity = Vector3.RIGHT
	PhysicsServer3D.call("box3d_body_apply_buoyancy", raft.get_rid(), Vector3.UP, Vector3.UP * 90, 1000.0, Vector3.ZERO, 2.0, 0.0, true)
	await get_tree().physics_frame
	impact_fluid_ok = impact_fluid_ok and raft.linear_velocity.x >= -0.001 and raft.linear_velocity.x < 0.9
	raft.free()


func _body_space_state_contract() -> void:
	var body := _state_contract_body()
	add_child(body)
	for tick in 3: await get_tree().physics_frame
	body.apply_central_impulse(Vector3(3, 0, 0))
	body.apply_torque_impulse(Vector3(0, 0.5, 0))
	for tick in 3: await get_tree().physics_frame
	var rid := body.get_rid()
	var linear: Vector3 = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	var angular: Vector3 = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	remove_child(body)
	add_child(body)
	var state := PhysicsServer3D.body_get_direct_state(rid)
	var ok := linear.x > 2.9 and angular.length() > 0.1
	ok = ok and state.linear_velocity.distance_to(linear) < 0.0001 and state.angular_velocity.distance_to(angular) < 0.0001
	body.process_mode = Node.PROCESS_MODE_DISABLED
	body.process_mode = Node.PROCESS_MODE_INHERIT
	ok = ok and state.linear_velocity.distance_to(linear) < 0.0001 and state.angular_velocity.distance_to(angular) < 0.0001
	var other := PhysicsServer3D.space_create()
	PhysicsServer3D.body_set_space(rid, other)
	ok = ok and state.linear_velocity.distance_to(linear) < 0.0001 and state.angular_velocity.distance_to(angular) < 0.0001
	PhysicsServer3D.body_set_space(rid, get_viewport().world_3d.space)
	var freeze_pose := state.transform
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	for tick in 3: await get_tree().physics_frame
	ok = ok and state.linear_velocity.is_zero_approx() and state.angular_velocity.is_zero_approx()
	ok = ok and state.transform.is_equal_approx(freeze_pose)
	body.freeze = false
	body.sleeping = true
	remove_child(body)
	add_child(body)
	ok = ok and state.sleeping and state.linear_velocity == Vector3.ZERO and state.angular_velocity == Vector3.ZERO
	body.lock_rotation = true
	ok = ok and not state.sleeping
	body.sleeping = true
	body.lock_rotation = false
	ok = ok and not state.sleeping
	body.free()
	PhysicsServer3D.free_rid(other)
	body = _state_contract_body()
	body.sleeping = true
	add_child(body)
	for tick in 3: await get_tree().physics_frame
	ok = ok and PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
	var collision := body.get_child(0) as CollisionShape3D
	collision.position.x = 0.2
	collision.force_update_transform()
	ok = ok and not PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
	body.sleeping = true
	var shape := collision.shape as BoxShape3D
	shape.size *= 1.1
	body_space_state_ok = ok and not PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
	body.free()


func _constant_load_wake_contract() -> void:
	var ok := true
	for operation in 5:
		var body := _state_contract_body()
		body.sleeping = true
		add_child(body)
		var rid := body.get_rid()
		var state := PhysicsServer3D.body_get_direct_state(rid)
		for tick in 3: await get_tree().physics_frame
		match operation:
			0: PhysicsServer3D.body_set_constant_force(rid, Vector3(6, 0, 0))
			1: state.set_constant_torque(Vector3(0, 6, 0))
			2: state.add_constant_central_force(Vector3(6, 0, 0))
			3: PhysicsServer3D.body_add_constant_force(rid, Vector3(6, 0, 0), Vector3.UP)
			4: PhysicsServer3D.body_add_constant_torque(rid, Vector3(0, 6, 0))
		ok = ok and not state.sleeping
		for tick in 4: await get_tree().physics_frame
		ok = ok and state.linear_velocity.length() + state.angular_velocity.length() > 0.1
		state.sleeping = true
		for tick in 6: await get_tree().physics_frame
		ok = ok and state.sleeping
		if operation == 0:
			state.apply_central_impulse(Vector3(0, 0, 0.01))
			for tick in 4: await get_tree().physics_frame
			ok = ok and absf(state.linear_velocity.x - 0.4) < 0.001
			state.sleeping = true
			# The transient queue and awake-load traversal must not apply twice.
			state.apply_central_force(Vector3(-6, 0, 0))
			await get_tree().physics_frame
			ok = ok and state.linear_velocity.is_zero_approx()
			await get_tree().physics_frame
			ok = ok and absf(state.linear_velocity.x - 0.1) < 0.001
			state.sleeping = true
			state.set_constant_force(Vector3(6, 0, 0))
			ok = ok and not state.sleeping
			state.sleeping = true
		state.set_constant_force(Vector3.ZERO)
		state.set_constant_torque(Vector3.ZERO)
		ok = ok and state.sleeping
		state.add_constant_central_force(Vector3.ZERO)
		state.apply_force(Vector3.ZERO, Vector3.UP)
		state.apply_torque_impulse(Vector3.ZERO)
		ok = ok and state.sleeping
		state.add_constant_central_force(Vector3(1e-10, 0, 0))
		ok = ok and not state.sleeping
		body.free()
	# A single sleep request must not stop an entire moving pin joint.
	var a := _state_contract_body()
	var b := _state_contract_body()
	add_child(a)
	add_child(b)
	var joint := PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_pin(joint, a.get_rid(), Vector3.ZERO, b.get_rid(), Vector3.ZERO)
	var first := PhysicsServer3D.body_get_direct_state(a.get_rid())
	var peer := PhysicsServer3D.body_get_direct_state(b.get_rid())
	first.linear_velocity = Vector3.RIGHT * 3
	peer.linear_velocity = Vector3.RIGHT * 3
	for tick in 2: await get_tree().physics_frame
	first.sleeping = true
	ok = ok and first.linear_velocity.is_zero_approx() and not peer.sleeping and peer.linear_velocity.x > 2.9
	peer.sleeping = true
	a.apply_central_impulse(Vector3.ZERO)
	var disabled := PhysicsServer3D.joint_is_disabled_collisions_between_bodies(joint)
	PhysicsServer3D.joint_disable_collisions_between_bodies(joint, disabled)
	ok = ok and first.sleeping and peer.sleeping
	PhysicsServer3D.free_rid(joint)
	# Unlike the pin, an exception must not keep two sleepers connected.
	a.add_collision_exception_with(b)
	first.sleeping = true
	peer.sleeping = true
	a.apply_central_impulse(Vector3.RIGHT)
	ok = ok and not first.sleeping and peer.sleeping
	a.remove_collision_exception_with(b)
	constant_load_wake_ok = ok and peer.sleeping
	a.free()
	b.free()


func _sleep_integration(state: PhysicsDirectBodyState3D, index: int) -> void:
	_sleep_callback_counts[index] += 1
	if state.sleeping: _sleep_callback_finals[index] += 1


func _sleep_sync(state: PhysicsDirectBodyState3D) -> void:
	if state.sleeping: _sleep_sync_finals += 1


func _sleep_builtin(state: PhysicsDirectBodyState3D) -> void:
	_sleep_builtin_calls += 1
	state.integrate_forces()


func _callback_sleep_contract() -> void:
	var bodies: Array[RigidBody3D] = []
	for index in 2:
		var body := _state_contract_body()
		body.sleeping = true
		add_child(body)
		bodies.append(body)
		PhysicsServer3D.body_set_force_integration_callback(body.get_rid(), _sleep_integration.bind(index))
		if index == 1: PhysicsServer3D.body_set_state_sync_callback(body.get_rid(), _sleep_sync)
	for tick in 30: await get_tree().physics_frame
	var ok := _sleep_callback_counts == [0, 0] and _sleep_sync_finals == 0
	for body in bodies: PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING, false)
	for tick in 4: await get_tree().physics_frame
	ok = ok and _sleep_callback_counts[0] >= 3 and _sleep_callback_counts[1] >= 3
	for tick in 120:
		await get_tree().physics_frame
		if PhysicsServer3D.body_get_state(bodies[0].get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING) and PhysicsServer3D.body_get_state(bodies[1].get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING):
			break
	await get_tree().physics_frame
	ok = ok and _sleep_callback_finals == [1, 1] and _sleep_sync_finals == 1
	var previous := _sleep_callback_counts.duplicate()
	for tick in 30: await get_tree().physics_frame
	ok = ok and _sleep_callback_counts == previous
	# Wake after the simulation step: the next flush must not rely solely on
	# the previous step's move events, and the other sleeper stays idle.
	await get_tree().process_frame
	PhysicsServer3D.body_set_state(bodies[0].get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING, false)
	await get_tree().physics_frame
	ok = ok and _sleep_callback_counts[0] == previous[0] + 1 and _sleep_callback_counts[1] == previous[1]
	for body in bodies: body.free()
	var custom := _state_contract_body()
	custom.custom_integrator = true
	custom.gravity_scale = 1
	custom.sleeping = true
	add_child(custom)
	PhysicsServer3D.body_set_force_integration_callback(custom.get_rid(), _sleep_builtin)
	for tick in 6: await get_tree().physics_frame
	callback_sleep_ok = ok and _sleep_builtin_calls == 0 and PhysicsServer3D.body_get_state(custom.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
	custom.free()
	# A space may be destroyed while its bodies survive and move notifications
	# are still queued. Detachment must unlink them before the space goes away.
	var space := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(space, true)
	var surviving: Array[RID] = []
	for index in 4:
		var rid := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_state_sync_callback(rid, _sleep_sync)
		PhysicsServer3D.body_set_space(rid, space)
		surviving.append(rid)
	for tick in 3: await get_tree().physics_frame
	# The already-stepped destination must not dispatch this body again.
	var moving := PhysicsServer3D.body_create()
	var transfers := []
	PhysicsServer3D.body_set_space(moving, get_world_3d().space)
	PhysicsServer3D.body_set_state_sync_callback(moving, func(_state):
		transfers.append(true)
		PhysicsServer3D.body_set_space(moving, space))
	await get_tree().physics_frame
	callback_sleep_ok = callback_sleep_ok and transfers.size() == 1 and PhysicsServer3D.body_get_space(moving) == space
	PhysicsServer3D.free_rid(moving)
	await get_tree().process_frame
	PhysicsServer3D.free_rid(space)
	for rid in surviving:
		callback_sleep_ok = callback_sleep_ok and not PhysicsServer3D.body_get_space(rid).is_valid()
		PhysicsServer3D.free_rid(rid)


func _area_gravity_contract() -> void:
	var area := Area3D.new()
	area.position = Vector3(0, 0, 60)
	area.add_child(_box(Vector3(8, 30, 8)))
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity = 9.8
	add_child(area)
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(0, -0.5, 60)
	floor_body.add_child(_box(Vector3(6, 1, 6)))
	add_child(floor_body)
	var sleeper := GravitySleeper.new()
	sleeper.position = Vector3(0, 0.5, 60)
	sleeper.add_child(_box(Vector3.ONE))
	add_child(sleeper)
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.25)
	var kinematic := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_param(kinematic, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.RIGHT)
	PhysicsServer3D.body_set_collision_mask(kinematic, 0)
	var initial := global_position + Vector3(0, 6, 60)
	PhysicsServer3D.body_set_state(kinematic, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), initial))
	PhysicsServer3D.body_set_space(kinematic, get_viewport().world_3d.space)
	PhysicsServer3D.body_set_mode(kinematic, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_add_shape(kinematic, shape)
	# Before the first step the old rigid center must no longer affect point velocities.
	var platform_state := PhysicsServer3D.body_get_direct_state(kinematic)
	platform_state.angular_velocity = Vector3.UP
	var origin_velocity := platform_state.get_velocity_at_local_position(Vector3.ZERO)
	platform_state.angular_velocity = Vector3.ZERO
	var falling_area := Area3D.new()
	falling_area.position = Vector3(10, 0, 80)
	falling_area.add_child(_box(Vector3(8, 100, 8)))
	falling_area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	falling_area.gravity = 9.8
	add_child(falling_area)
	var falling: Array[RigidBody3D] = []
	for x in [0, 10]:
		var body := RigidBody3D.new()
		body.position = Vector3(x, 10, 80)
		body.mass = 5
		body.lock_rotation = true
		body.gravity_scale = 0
		body.can_sleep = false
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.linear_damp = 4
		body.add_child(_box(Vector3.ONE))
		add_child(body)
		falling.append(body)
	for tick in 4: await get_tree().physics_frame
	for body in falling: body.gravity_scale = 0.4
	for tick in 60: await get_tree().physics_frame
	var ok := falling_area.overlaps_body(falling[1]) and area.overlaps_body(sleeper)
	ok = ok and absf(falling[0].position.y - falling[1].position.y) < 0.0002
	ok = ok and falling[0].linear_velocity.distance_to(falling[1].linear_velocity) < 0.0002
	for body in falling: body.free()
	falling_area.free()
	for tick in 56: await get_tree().physics_frame
	sleeper.syncs = 0
	for tick in 30:
		await get_tree().physics_frame
		ok = ok and sleeper.sleeping
	ok = ok and sleeper.syncs == 0
	var pose: Transform3D = PhysicsServer3D.body_get_state(kinematic, PhysicsServer3D.BODY_STATE_TRANSFORM)
	ok = ok and origin_velocity.is_zero_approx() and pose.origin.distance_to(initial) < 0.00001
	area.gravity_direction = Vector3.UP
	sleeper.apply_central_impulse(Vector3.UP)
	for tick in 6: await get_tree().physics_frame
	area_gravity_ok = ok and not sleeper.sleeping and sleeper.linear_velocity.y > 1.0
	PhysicsServer3D.free_rid(kinematic)
	PhysicsServer3D.free_rid(shape)
	sleeper.free()
	floor_body.free()
	area.free()


func _basis_close(a: Basis, b: Basis) -> bool:
	return maxf((a.x - b.x).length(), maxf((a.y - b.y).length(), (a.z - b.z).length())) < 0.0003


func _direct_mass_state_contract() -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3(1, 0.5, 0.25))
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	var local_rotation := Basis(Vector3.FORWARD, PI / 4)
	var center := Vector3(1, 0.2, -0.3)
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(local_rotation, center))
	var rotation := Basis(Vector3.RIGHT, 0.4)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(rotation, Vector3(10, 20, 30)))
	PhysicsServer3D.body_set_space(body, get_viewport().world_3d.space)
	var state := PhysicsServer3D.body_get_direct_state(body)
	var axes := rotation * local_rotation
	var expected := axes * Basis.from_scale(Vector3.ONE / (2.0 / 3 * Vector3(0.3125, 1.0625, 1.25))) * axes.transposed()
	var principal := state.principal_inertia_axes
	var reconstructed := principal * Basis.from_scale(state.inverse_inertia) * principal.transposed()
	direct_mass_state_ok = _basis_close(state.inverse_inertia_tensor, expected) and _basis_close(reconstructed, expected)
	direct_mass_state_ok = direct_mass_state_ok and state.center_of_mass.distance_to(rotation * center) < 0.0001
	var impulse := Vector3(0.4, -0.2, 0.1)
	state.apply_torque_impulse(impulse)
	direct_mass_state_ok = direct_mass_state_ok and state.angular_velocity.distance_to(expected * impulse) < 0.0003
	for mode in [PhysicsServer3D.BODY_MODE_STATIC, PhysicsServer3D.BODY_MODE_KINEMATIC]:
		PhysicsServer3D.body_set_mode(body, mode)
		direct_mass_state_ok = direct_mass_state_ok and state.inverse_mass == 0 and state.inverse_inertia == Vector3.ZERO
		direct_mass_state_ok = direct_mass_state_ok and _basis_close(state.inverse_inertia_tensor, Basis.from_scale(Vector3.ZERO))
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _mass_overrides_contract() -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3(1, 0.5, 0.25))
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_collision_layer(body, 0)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_set_space(body, get_viewport().world_3d.space)
	var impulse := Vector3(0.4, -0.2, 0.1)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(1, 0, 0))
	PhysicsServer3D.body_apply_torque_impulse(body, impulse)
	var spin: Vector3 = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	mass_overrides_ok = spin.distance_to(Vector3(0.4, -0.2 / (2.0 * 1.0625 / 3), 0.12)) < 0.0002
	PhysicsServer3D.body_reset_mass_properties(body)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.UP)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_apply_torque_impulse(body, impulse)
	spin = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	var expected := impulse / Vector3(2.0 * 0.3125 / 3 + 2, 2.0 * 1.0625 / 3, 2.0 * 1.25 / 3 + 2)
	mass_overrides_ok = mass_overrides_ok and spin.distance_to(expected) < 0.0002
	PhysicsServer3D.body_reset_mass_properties(body)
	# Reapplying the same values after reset must reactivate custom modes.
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.UP)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(1, 0, 0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(1, 0, 0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.UP)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_apply_torque_impulse(body, impulse)
	spin = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	expected = impulse / Vector3(1, 2.0 * 1.0625 / 3, 2.0 * 1.25 / 3 + 2)
	mass_overrides_ok = mass_overrides_ok and spin.distance_to(expected) < 0.0002
	# A small partial override must not retain an incompatible automatic coupling.
	PhysicsServer3D.body_reset_mass_properties(body)
	PhysicsServer3D.body_set_shape_transform(body, 0, Transform3D(Basis(Vector3.FORWARD, PI / 4), Vector3.ZERO))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3(1, 1, 0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(0.01, 0, 0))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_apply_torque_impulse(body, Vector3(0.01, 0, 0))
	spin = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	mass_overrides_ok = mass_overrides_ok and spin.distance_to(Vector3.RIGHT) < 0.001
	# Restore the established lock fixture before its impulse/drift controls.
	PhysicsServer3D.body_reset_mass_properties(body)
	PhysicsServer3D.body_set_shape_transform(body, 0, Transform3D.IDENTITY)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.UP)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_INERTIA, Vector3(1, 0, 0))

	# Exercise both lock kinds on the rotated, shifted center from this mass test.
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.from_euler(Vector3(0.3, -0.45, 0.64)), Vector3(10, 20, 30)))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_Y, true)
	PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_ANGULAR_Z, true)
	var state := PhysicsServer3D.body_get_direct_state(body)
	var start_center := state.transform.origin + state.center_of_mass
	state.apply_central_impulse(Vector3(2, 2, 0))
	state.apply_torque_impulse(Vector3(0.4, 0.2, 0.7))
	for tick in 12: await get_tree().physics_frame
	var travel := state.transform.origin + state.center_of_mass - start_center
	mass_overrides_ok = mass_overrides_ok and absf(travel.y) < 0.008 and travel.x > 0.1
	mass_overrides_ok = mass_overrides_ok and absf(state.angular_velocity.z) < 0.003 and absf(state.angular_velocity.x) > 0.1
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 1.0)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	state.linear_velocity = Vector3.ZERO
	state.angular_velocity = Vector3.ZERO
	var anchor := state.transform.origin + state.center_of_mass
	for tick in 96:
		PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_LINEAR_X, tick % 2 == 0)
		PhysicsServer3D.body_set_axis_lock(body, PhysicsServer3D.BODY_AXIS_ANGULAR_Z, tick % 4 < 2)
		await get_tree().physics_frame
	# Repeated unrelated edits must not turn finite Y-lock compliance into drift.
	mass_overrides_ok = mass_overrides_ok and absf((state.transform.origin + state.center_of_mass).y - anchor.y) < 0.0002
	PhysicsServer3D.body_set_space(body, RID())
	PhysicsServer3D.body_reset_mass_properties(body)
	PhysicsServer3D.body_add_constant_force(body, Vector3.RIGHT, Vector3.ZERO)
	mass_overrides_ok = mass_overrides_ok and PhysicsServer3D.body_get_constant_torque(body) == Vector3.ZERO
	mass_overrides_ok = mass_overrides_ok and PhysicsServer3D.body_get_param(body, PhysicsServer3D.BODY_PARAM_INERTIA) == Vector3.ZERO
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)


func _callback_userdata_integration(_state: PhysicsDirectBodyState3D, _payload: CallbackPayload, body: RID) -> void:
	_callback_userdata_events.append("integration")
	PhysicsServer3D.body_set_force_integration_callback(body, Callable())


func _callback_userdata_sync(_state: PhysicsDirectBodyState3D) -> void:
	_callback_userdata_events.append("unexpected sync")


func _callback_userdata_contract() -> void:
	var other := PhysicsServer3D.space_create() # Keep the destination inactive.
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_space(body, get_viewport().world_3d.space)
	PhysicsServer3D.body_set_state_sync_callback(body, _callback_userdata_sync)
	PhysicsServer3D.body_set_force_integration_callback(body, _callback_userdata_integration.bind(body), CallbackPayload.new(_callback_userdata_events, body, other))
	for frame in 4:
		await get_tree().physics_frame
	callback_userdata_ok = _callback_userdata_events == ["integration", "transfer"] and PhysicsServer3D.body_get_space(body) == other
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(other)


func _moving_mesh_contract() -> void:
	# Start with a gap: a platform already touching the cube can hide a stale triangle cache.
	var lift := AnimatableBody3D.new()
	lift.position.z = -40.0
	lift.collision_layer = 512
	lift.collision_mask = 512
	var mesh := ConcavePolygonShape3D.new()
	mesh.set_faces(PackedVector3Array([
		Vector3(-3, 0, -3), Vector3(3, 0, -3), Vector3(-3, 0, 3),
		Vector3(3, 0, -3), Vector3(3, 0, 3), Vector3(-3, 0, 3),
	]))
	var surface := CollisionShape3D.new()
	surface.shape = mesh
	lift.add_child(surface)
	add_child(lift)
	var cube := RigidBody3D.new()
	cube.position = lift.position + Vector3.UP * 0.8
	cube.gravity_scale = 0.0
	cube.can_sleep = false
	cube.lock_rotation = true
	cube.collision_layer = 512
	cube.collision_mask = 512
	cube.add_child(_box(Vector3.ONE))
	add_child(cube)
	await get_tree().physics_frame
	await get_tree().physics_frame
	for tick in range(1, 61):
		lift.position.y = 2.0 * tick / 60.0
		await get_tree().physics_frame
	await get_tree().physics_frame
	moving_mesh_ok = absf(lift.position.y - 2.0) < 0.05 and absf(cube.position.y - 2.5) < 0.15
	lift.queue_free()
	cube.queue_free()


func _transform_wake_contract() -> void:
	var suspended := RigidBody3D.new()
	suspended.position = Vector3(0, 10, -20)
	suspended.collision_layer = 0
	suspended.collision_mask = 0
	suspended.axis_lock_linear_y = true
	suspended.add_child(_box(Vector3.ONE))
	add_child(suspended)
	suspended.sleeping = true
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(0, -0.5, -20)
	floor_body.collision_layer = 512
	floor_body.collision_mask = 512
	floor_body.add_child(_box(Vector3(3, 1, 3)))
	add_child(floor_body)
	var brick := RigidBody3D.new()
	brick.position = floor_body.position + Vector3.UP * 1.5
	brick.collision_layer = 512
	brick.collision_mask = 512
	brick.add_child(_box(Vector3.ONE))
	add_child(brick)
	var rid: RID = brick.get_rid()
	for tick in 120:
		await get_tree().physics_frame
		if PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_SLEEPING):
			break
	var asleep: bool = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_SLEEPING)
	var pose: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, pose)
	var stayed_asleep: bool = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_SLEEPING)
	var raised_y: float = brick.global_position.y + 2.0
	brick.global_position.y = raised_y
	brick.force_update_transform()
	suspended.axis_lock_linear_y = true
	var lock_noop_asleep: bool = PhysicsServer3D.body_get_state(suspended.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
	suspended.axis_lock_linear_y = false
	var unlock_awake: bool = not PhysicsServer3D.body_get_state(suspended.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
	for tick in 20:
		await get_tree().physics_frame
	transform_wake_ok = asleep and stayed_asleep and brick.global_position.y < raised_y - 0.15 and brick.linear_velocity.y < -0.5
	transform_wake_ok = transform_wake_ok and lock_noop_asleep and unlock_awake and suspended.position.y < 9.8 and suspended.linear_velocity.y < -0.5
	# Reuse the original resting pose, with contact reporting still off.
	brick.global_transform = pose
	brick.linear_velocity = Vector3.ZERO
	for tick in 6: await get_tree().physics_frame
	brick.sleeping = true
	for tick in 2: await get_tree().physics_frame
	transform_wake_ok = transform_wake_ok and brick.sleeping
	floor_body.position.x += 4.0
	for tick in 6: await get_tree().physics_frame
	transform_wake_ok = transform_wake_ok and not brick.sleeping and brick.linear_velocity.y < -0.3
	# Restore a filtered-out support intersecting a sleeper, with no reports.
	floor_body.collision_layer = 0
	floor_body.collision_mask = 0
	floor_body.position.x -= 4.0
	brick.global_position = pose.origin - Vector3.UP * 0.2
	brick.force_update_transform()
	brick.sleeping = true
	await get_tree().physics_frame
	transform_wake_ok = transform_wake_ok and brick.sleeping
	floor_body.collision_mask = 512
	for tick in 8: await get_tree().physics_frame
	transform_wake_ok = transform_wake_ok and brick.global_position.y > pose.origin.y - 0.1
	suspended.queue_free()
	brick.queue_free()
	floor_body.queue_free()


func _ccd_sensor_contract() -> void:
	var ok := true
	for mode in ["decoys", "overflow"]:
		var areas: Array[Area3D] = []
		var entered: Array = []
		for index in 12:
			var area := Area3D.new()
			area.monitorable = false
			area.collision_layer = 32768
			area.collision_mask = 32768
			area.position = Vector3(90 - 2.0 + 4.0 * index / 12, 50.45, -199.55)
			if index == 0 or mode == "overflow": area.position.y = 50; area.position.z = -200
			var shape := SphereShape3D.new()
			shape.radius = 0.05
			var collision := CollisionShape3D.new()
			collision.shape = shape
			area.add_child(collision)
			area.body_entered.connect(func(_body): entered.append(index))
			add_child(area)
			areas.append(area)
		var body := _state_contract_body()
		body.position = Vector3(86, 50, -200)
		body.get_child(0).free() # CCD fixture must be a sphere, not the helper's box.
		body.collision_layer = 32768
		body.collision_mask = 32768
		body.continuous_cd = true
		var collision := CollisionShape3D.new()
		collision.shape = SphereShape3D.new()
		body.add_child(collision)
		add_child(body)
		for tick in 3: await get_tree().physics_frame
		body.linear_velocity = Vector3(390, 0, 0)
		for tick in 3: await get_tree().physics_frame
		ok = ok and entered.size() == (12 if mode == "overflow" else 1) and body.position.x > 94
		body.free()
		for area in areas: area.free()
		await get_tree().physics_frame
	ccd_sensors_ok = ok


func _motion_limit_contract() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position = Vector3(0, 39.5, -230)
	floor_body.collision_layer = 16384
	floor_body.collision_mask = 16384
	floor_body.add_child(_box(Vector3(10, 1, 10)))
	add_child(floor_body)
	var character := CharacterBody3D.new()
	character.position = floor_body.position + Vector3.UP * 2.5
	character.collision_layer = 16384
	character.collision_mask = 16384
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	collision.shape = sphere
	character.add_child(collision)
	add_child(character)
	await get_tree().physics_frame
	var ok := true
	for recovery in [false, true]:
		var params := PhysicsTestMotionParameters3D.new()
		params.from = character.global_transform
		if recovery: params.from.origin.y = floor_body.global_position.y + 0.6
		params.motion = Vector3.ZERO if recovery else Vector3(0, -3, 0)
		params.recovery_as_collision = true
		ok = ok and PhysicsServer3D.body_test_motion(character.get_rid(), params, PhysicsTestMotionResult3D.new())
		ok = ok and PhysicsServer3D.body_test_motion(character.get_rid(), params)
		floor_body.add_collision_exception_with(character)
		ok = ok and not PhysicsServer3D.body_test_motion(character.get_rid(), params, PhysicsTestMotionResult3D.new())
		ok = ok and not PhysicsServer3D.body_test_motion(character.get_rid(), params)
		floor_body.remove_collision_exception_with(character)
	var pin := PhysicsServer3D.joint_create()
	var rid := character.get_rid()
	PhysicsServer3D.joint_make_pin(pin, floor_body.get_rid(), Vector3.UP * 2.5, rid, Vector3.ZERO)
	PhysicsServer3D.joint_disable_collisions_between_bodies(pin, true)
	var sweep := PhysicsTestMotionParameters3D.new()
	sweep.from = character.global_transform
	sweep.motion = Vector3.DOWN * 3
	ok = ok and not PhysicsServer3D.body_test_motion(rid, sweep)
	for kind in ["pin", "hinge", "slider"]:
		var frame := Transform3D(Basis(), Vector3.UP * 2.5)
		match kind:
			"pin": PhysicsServer3D.joint_make_pin(pin, floor_body.get_rid(), frame.origin, rid, Vector3.ZERO)
			"hinge": PhysicsServer3D.joint_make_hinge(pin, floor_body.get_rid(), frame, rid, Transform3D.IDENTITY)
			"slider": PhysicsServer3D.joint_make_slider(pin, floor_body.get_rid(), frame, rid, Transform3D.IDENTITY)
		ok = ok and PhysicsServer3D.joint_is_disabled_collisions_between_bodies(pin) and not PhysicsServer3D.body_test_motion(rid, sweep)
	PhysicsServer3D.joint_clear(pin)
	ok = ok and PhysicsServer3D.joint_is_disabled_collisions_between_bodies(pin) and PhysicsServer3D.body_test_motion(rid, sweep)
	PhysicsServer3D.joint_make_pin(pin, floor_body.get_rid(), Vector3.UP * 2.5, rid, Vector3.ZERO)
	ok = ok and not PhysicsServer3D.body_test_motion(rid, sweep)
	PhysicsServer3D.free_rid(pin)
	ok = ok and PhysicsServer3D.body_test_motion(rid, sweep)
	character.free()
	floor_body.free()
	for kind in ["slider", "hinge"]:
		var anchor := StaticBody3D.new()
		add_child(anchor)
		var body := _state_contract_body()
		add_child(body)
		var joint: Joint3D = SliderJoint3D.new() if kind == "slider" else HingeJoint3D.new()
		add_child(joint)
		joint.node_a = joint.get_path_to(anchor)
		joint.node_b = joint.get_path_to(body)
		if kind == "slider":
			(joint as SliderJoint3D).set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_LOWER, 0.25)
			(joint as SliderJoint3D).set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_UPPER, -0.25)
		else:
			(joint as HingeJoint3D).set_param(HingeJoint3D.PARAM_LIMIT_LOWER, 0.25)
			(joint as HingeJoint3D).set_param(HingeJoint3D.PARAM_LIMIT_UPPER, -0.25)
			(joint as HingeJoint3D).set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		PhysicsServer3D.body_set_space(body.get_rid(), RID())
		PhysicsServer3D.body_set_space(body.get_rid(), get_world_3d().space)
		for tick in 3: await get_tree().physics_frame
		if kind == "slider": body.linear_velocity = Vector3(3, 0, 0)
		else: body.angular_velocity = Vector3(0, 0, 3)
		for tick in 30: await get_tree().physics_frame
		var displacement: float = body.position.x if kind == "slider" else body.rotation.z
		ok = ok and absf(displacement - 1.5) < 0.06
		joint.free()
		body.free()
		anchor.free()
	motion_limits_ok = ok


func _ccd_response_contract() -> void:
	# Small, fast rounded shapes expose the post-TOI failure even at 60/120 Hz.
	# Keep the smoke scene's tick rate unchanged so its other contracts stay valid.
	var cases: Array[Dictionary] = []
	for surface in 6:
		var orientation: int = surface % 3
		for kind in 3:
			var basis: Basis = [Basis(), Basis(Vector3.FORWARD, PI / 2), Basis(Vector3.RIGHT, PI)][orientation]
			var frame := Transform3D(basis, Vector3(150 + 60 * cases.size(), 100, 0))
			var wall := StaticBody3D.new()
			wall.transform = frame
			wall.collision_layer = 256
			wall.collision_mask = 256
			var collision: CollisionShape3D
			if surface >= 3:
				collision = CollisionShape3D.new()
				var mesh := ConcavePolygonShape3D.new()
				mesh.set_faces(PackedVector3Array([Vector3(-20, 0, -20), Vector3(20, 0, -20), Vector3(-20, 0, 20), Vector3(20, 0, -20), Vector3(20, 0, 20), Vector3(-20, 0, 20)]))
				collision.shape = mesh
			else:
				collision = _box(Vector3(40, 0.025, 40))
				collision.position.y = -0.0125
			wall.add_child(collision)
			add_child(wall)
			var body := RigidBody3D.new()
			body.transform = frame * Transform3D(Basis(), Vector3(-1, 2, 0))
			body.collision_layer = 256
			body.collision_mask = 256
			body.continuous_cd = true
			body.can_sleep = false
			body.gravity_scale = 0.0
			body.lock_rotation = true
			body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
			body.linear_damp = 0.0
			var material := PhysicsMaterial.new()
			material.friction = 0.0
			body.physics_material_override = material
			collision = CollisionShape3D.new()
			if kind == 0:
				var sphere := SphereShape3D.new()
				sphere.radius = 0.01
				collision.shape = sphere
			elif kind == 1:
				var capsule := CapsuleShape3D.new()
				capsule.radius = 0.01
				capsule.height = 0.04
				collision.shape = capsule
			else:
				var box := BoxShape3D.new()
				box.size = Vector3.ONE * 0.02
				collision.shape = box
			body.add_child(collision)
			add_child(body)
			cases.append({"body": body, "wall": wall, "frame": frame})
	await get_tree().physics_frame
	await get_tree().physics_frame
	for item in cases:
		item.body.linear_velocity = item.frame.basis * Vector3(30, -300, 0)
	var ok := true
	for tick in 8:
		await get_tree().physics_frame
		for item in cases:
			var state := PhysicsServer3D.body_get_direct_state(item.body.get_rid())
			# The fixtures are children of this translated contract node.
			var local: Vector3 = (global_transform * item.frame).affine_inverse() * state.transform.origin
			ok = ok and local.is_finite() and state.linear_velocity.is_finite() and local.y > 0.007
	for item in cases:
		var state := PhysicsServer3D.body_get_direct_state(item.body.get_rid())
		var local: Vector3 = (global_transform * item.frame).affine_inverse() * state.transform.origin
		var velocity: Vector3 = item.frame.basis.inverse() * state.linear_velocity
		ok = ok and local.y < 0.03 and local.x > -0.5 and absf(velocity.y) < 1.0 and velocity.x > 20.0
		item.body.queue_free()
		item.wall.queue_free()
	ccd_response_ok = ok


func _world_joint_contract() -> void:
	var bodies: Array[RigidBody3D] = []
	var joints: Array[Joint3D] = []
	var frames: Array[Transform3D] = []
	for kind in 3:
		var body := RigidBody3D.new()
		body.position = Vector3(kind * 4, 5, 40)
		body.rotation.y = 0.6
		body.gravity_scale = 0.0
		body.can_sleep = false
		body.collision_layer = 0
		body.collision_mask = 0
		body.add_child(_box(Vector3.ONE))
		add_child(body)
		var joint: Joint3D
		if kind == 0:
			joint = PinJoint3D.new()
			body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
			body.angular_velocity = Vector3(1, 2, 3)
		elif kind == 1:
			joint = HingeJoint3D.new()
		else:
			joint = SliderJoint3D.new()
		joint.transform = body.transform
		add_child(joint)
		joint.node_b = joint.get_path_to(body)
		if kind == 1:
			joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -0.2)
			joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.35)
			joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
			joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, 1.0)
			joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, 2.0)
			joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
		elif kind == 2:
			joint.set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_LOWER, -0.4)
			joint.set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_UPPER, 0.4)
		bodies.append(body)
		joints.append(joint)
		frames.append(body.global_transform)
	await get_tree().physics_frame
	for index in bodies.size():
		bodies[index].apply_central_impulse(frames[index].basis * Vector3(3, 2, 1))
	var ok := true
	for frame in 150:
		await get_tree().physics_frame
		if frame == 70:
			var hinge_relative := frames[1].affine_inverse() * bodies[1].global_transform
			var slider_relative := frames[2].affine_inverse() * bodies[2].global_transform
			ok = bodies[0].global_position.distance_to(frames[0].origin) < 0.04 and bodies[0].angular_velocity.distance_to(Vector3(1, 2, 3)) < 0.002 and absf(hinge_relative.basis.get_euler().z + 0.35) < 0.04 and absf(slider_relative.origin.x - 0.4) < 0.04
			PhysicsServer3D.pin_joint_set_local_b(joints[0].get_rid(), frames[0].origin + Vector3.UP)
			joints[1].set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, -2.0)
			bodies[2].apply_central_impulse(frames[2].basis * Vector3(-8, 0, 0))
	var hinge_relative := frames[1].affine_inverse() * bodies[1].global_transform
	var slider_relative := frames[2].affine_inverse() * bodies[2].global_transform
	world_joints_ok = ok and bodies[0].global_position.distance_to(frames[0].origin + Vector3.UP) < 0.04 and bodies[0].angular_velocity.distance_to(Vector3(1, 2, 3)) < 0.002 and hinge_relative.origin.length() < 0.04 and absf(hinge_relative.basis.get_euler().z - 0.2) < 0.04 and absf(slider_relative.origin.x + 0.4) < 0.04 and Vector2(slider_relative.origin.y, slider_relative.origin.z).length() < 0.04
	print("World joints: pin=", bodies[0].global_position, " hinge=", hinge_relative.basis.get_euler(), " slider=", slider_relative.origin)


func _box(size: Vector3) -> CollisionShape3D:
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	return collision


func _run() -> void:
	var mesh_bodies: Array[RigidBody3D] = _mesh_contract()
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.position.y = -0.5
	floor_body.collision_layer = 128
	floor_body.collision_mask = 128
	floor_body.add_child(_box(Vector3(40, 1, 10)))
	var floor_material: PhysicsMaterial = PhysicsMaterial.new()
	floor_material.friction = 0.0
	floor_body.physics_material_override = floor_material
	add_child(floor_body)
	var slider_body: RigidBody3D = RigidBody3D.new()
	slider_body.position.y = 0.5
	slider_body.collision_layer = 128
	slider_body.collision_mask = 128
	slider_body.lock_rotation = true
	slider_body.can_sleep = false
	slider_body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	slider_body.linear_damp = 0.0
	slider_body.add_child(_box(Vector3.ONE))
	var slider_material: PhysicsMaterial = PhysicsMaterial.new()
	slider_body.physics_material_override = slider_material
	add_child(slider_body)
	var balls: Array[RigidBody3D] = []
	var ball_materials: Array[PhysicsMaterial] = []
	for index in 2:
		var ball: RigidBody3D = RigidBody3D.new()
		ball.position = Vector3(-5 + index * 3, 4, 3)
		ball.collision_layer = 128
		ball.collision_mask = 128
		var collision: CollisionShape3D = CollisionShape3D.new()
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = 0.4
		collision.shape = sphere
		ball.add_child(collision)
		var material: PhysicsMaterial = PhysicsMaterial.new()
		material.bounce = 0.8 if index == 1 else 0.0
		material.absorbent = index == 1
		ball.physics_material_override = material
		add_child(ball)
		balls.append(ball)
		ball_materials.append(material)
	var anchor: StaticBody3D = StaticBody3D.new()
	anchor.position.z = 10
	add_child(anchor)
	var rotor: RigidBody3D = RigidBody3D.new()
	rotor.position = anchor.position
	rotor.gravity_scale = 0.0
	rotor.collision_layer = 0
	rotor.collision_mask = 0
	rotor.add_child(_box(Vector3.ONE))
	add_child(rotor)
	var hinge: HingeJoint3D = HingeJoint3D.new()
	hinge.position = anchor.position
	add_child(hinge)
	hinge.node_a = hinge.get_path_to(anchor)
	hinge.node_b = hinge.get_path_to(rotor)
	hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -0.3)
	hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.3)
	hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# Preserve the fixture's original 100 Nm strength at its default 60 Hz.
	hinge.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, 100.0 / 60.0)
	hinge.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, 2.0)
	hinge.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	var weak_rotor: RigidBody3D = RigidBody3D.new()
	weak_rotor.position = Vector3(0, 0, 14)
	weak_rotor.gravity_scale = 0.0
	weak_rotor.can_sleep = false
	weak_rotor.collision_layer = 0
	weak_rotor.collision_mask = 0
	weak_rotor.inertia = Vector3.ONE
	weak_rotor.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	weak_rotor.angular_damp = 0.0
	weak_rotor.add_child(_box(Vector3.ONE))
	add_child(weak_rotor)
	var weak_hinge: HingeJoint3D = HingeJoint3D.new()
	weak_hinge.position = weak_rotor.position
	add_child(weak_hinge)
	weak_hinge.node_a = weak_hinge.get_path_to(anchor)
	weak_hinge.node_b = weak_hinge.get_path_to(weak_rotor)
	weak_hinge.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, 10.0)
	weak_hinge.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, 0.001)
	weak_hinge.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	var initial_spin: float = 0.0
	var carriage: RigidBody3D = RigidBody3D.new()
	carriage.position = Vector3(0, 0, 12)
	carriage.gravity_scale = 0.0
	carriage.collision_layer = 0
	carriage.collision_mask = 0
	carriage.add_child(_box(Vector3.ONE))
	add_child(carriage)
	var slider: SliderJoint3D = SliderJoint3D.new()
	slider.position = carriage.position
	add_child(slider)
	slider.node_a = slider.get_path_to(anchor)
	slider.node_b = slider.get_path_to(carriage)
	slider.set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_LOWER, -0.4)
	slider.set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_UPPER, 0.4)
	var bounced: Array[bool] = [false, false]
	for frame in 150:
		await get_tree().physics_frame
		for index in balls.size():
			bounced[index] = bounced[index] or balls[index].linear_velocity.y > 2.0
		if frame == 10:
			for index in range(1, mesh_bodies.size()):
				mesh_bodies[index].linear_velocity = Basis(Vector3.UP, 0.14) * Vector3(3, 0, 0)
			initial_spin = weak_rotor.angular_velocity.z
			slider_body.linear_velocity = Vector3(4, 0, 0)
			ball_materials[0].bounce = 0.8
			carriage.linear_velocity.x = 3.0
		elif frame == 40:
			hinge_impulse_ok = absf(weak_rotor.angular_velocity.z - initial_spin - 0.03) < 0.002
			materials_ok = materials_ok and slider_body.linear_velocity.x > 3.5
			floor_material.friction = 1.0
		elif frame == 70:
			weak_hinge.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
			weak_hinge.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, 0.002)
			weak_hinge.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
			PhysicsServer3D.body_set_space(weak_rotor.get_rid(), RID())
			PhysicsServer3D.body_set_space(weak_rotor.get_rid(), get_world_3d().space)
		elif frame == 85:
			materials_ok = materials_ok and absf(slider_body.linear_velocity.x) < 0.2
			floor_material.friction = 0.0
			slider_material.rough = true
			slider_body.linear_velocity = Vector3(4, 0, 0)
			joints_ok = rotor.rotation.z > 0.2 and rotor.rotation.z < 0.4 and carriage.position.x > 0.3 and carriage.position.x < 0.5
			print("Live joints forward: hinge=", rotor.rotation.z, " slider=", carriage.position)
			hinge.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, -2.0)
			carriage.linear_velocity.x = -3.0
		elif frame == 100:
			initial_spin = weak_rotor.angular_velocity.z
		elif frame == 130:
			hinge_impulse_ok = hinge_impulse_ok and absf(weak_rotor.angular_velocity.z - initial_spin - 0.06) < 0.002
	materials_ok = materials_ok and absf(slider_body.linear_velocity.x) < 0.2 and bounced[0] and not bounced[1]
	joints_ok = joints_ok and rotor.rotation.z < -0.2 and rotor.rotation.z > -0.4 and carriage.position.x < -0.3 and carriage.position.x > -0.5
	print("Live joints reverse: hinge=", rotor.rotation.z, " slider=", carriage.position)
	mesh_contacts_ok = absf(mesh_bodies[0].position.y - 0.5) < 0.04
	for index in range(1, mesh_bodies.size()):
		var local: Vector3 = Basis(Vector3.UP, -0.14) * (mesh_bodies[index].position - Vector3(0, 0, 30))
		mesh_contacts_ok = mesh_contacts_ok and local.x > 1.8 and absf(local.y - 0.5) < 0.08
	complete = true


func _mesh_contract() -> Array[RigidBody3D]:
	var bodies: Array[RigidBody3D] = []
	for floor_index in range(2):
		var floor_body: StaticBody3D = StaticBody3D.new()
		floor_body.position.z = 20 + floor_index * 10
		floor_body.rotation.y = 0.14 if floor_index == 1 else 0
		floor_body.collision_layer = 256
		floor_body.collision_mask = 256
		var faces: PackedVector3Array = PackedVector3Array()
		var cells: int = 64 if floor_index == 0 else 12
		var size: float = 2.0 if floor_index == 0 else 12.0
		for z in range(cells):
			for x in range(cells):
				var a: Vector3 = Vector3(size * (float(x) / cells - 0.5), 0, size * (float(z) / cells - 0.5))
				var b: Vector3 = a + Vector3(size / cells, 0, 0)
				var c: Vector3 = a + Vector3(0, 0, size / cells)
				var d: Vector3 = a + Vector3(size / cells, 0, size / cells)
				faces.append_array(PackedVector3Array([a, b, c, b, d, c]))
		var mesh: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
		mesh.set_faces(faces)
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.shape = mesh
		floor_body.add_child(collision)
		add_child(floor_body)
	for index in range(3):
		var body: RigidBody3D = RigidBody3D.new()
		body.position = Vector3(0, 1.25, 20) if index == 0 else Basis(Vector3.UP, 0.14) * Vector3(-4, 0.51, -1 if index == 1 else 1) + Vector3(0, 0, 30)
		body.lock_rotation = true
		body.can_sleep = false
		body.collision_layer = 256
		body.collision_mask = 256
		var material: PhysicsMaterial = PhysicsMaterial.new()
		material.friction = 0
		body.physics_material_override = material
		var collision: CollisionShape3D = CollisionShape3D.new()
		if index == 0:
			collision.shape = SphereShape3D.new()
		elif index == 1:
			var capsule: CapsuleShape3D = CapsuleShape3D.new()
			capsule.radius = 0.25
			capsule.height = 1.0
			collision.shape = capsule
		else:
			collision.shape = BoxShape3D.new()
		body.add_child(collision)
		add_child(body)
		bodies.append(body)
	return bodies
