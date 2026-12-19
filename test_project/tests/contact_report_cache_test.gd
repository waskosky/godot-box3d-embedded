extends SceneTree
## Complete linear impulses and conservative sleeping report invalidation.

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _ticks(count: int = 4) -> void:
	for tick in count: await physics_frame

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position.y = -0.5
	var floor_collision := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(30, 1, 30)
	floor_collision.shape = floor_shape
	floor_body.add_child(floor_collision)
	root.add_child(floor_body)
	var body := RigidBody3D.new()
	body.position.y = 0.5
	body.lock_rotation = true
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.max_contacts_reported = 8
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	body.add_child(collision)
	root.add_child(body)
	await _ticks(45)
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	body.linear_velocity = Vector3.RIGHT * 2
	var impulse := Vector3.ZERO
	for tick in 60:
		await physics_frame
		for contact in state.get_contact_count():
			impulse += state.get_contact_impulse(contact)
	_check(absf(impulse.x + 2.0) < 0.01 and absf(impulse.y - 9.8) < 0.02,
		"reported normal AND friction impulse sums match the momentum change without point duplication")
	_check(body.linear_velocity.length() < 0.01, "sliding control actually stops through friction")
	body.sleeping = true
	await _ticks()
	var count := state.get_contact_count()
	_check(count > 1, "sleeping cache fixture has compound contact points")
	await _ticks(8)
	_check(state.get_contact_count() == count and body.sleeping, "unchanged sleepers retain their report without waking")
	PhysicsServer3D.body_attach_object_instance_id(floor_body.get_rid(), 0)
	await _ticks()
	_check(state.get_contact_collider_id(0) == 0 and body.sleeping, "a sleeping neighbor observes a cleared collider ID")
	PhysicsServer3D.body_attach_object_instance_id(floor_body.get_rid(), floor_body.get_instance_id())
	await _ticks()
	_check(state.get_contact_collider_id(0) == floor_body.get_instance_id(), "restoring the collider ID refreshes a dormant report")
	PhysicsServer3D.body_set_param(body.get_rid(), PhysicsServer3D.BODY_PARAM_MASS, 2.0)
	PhysicsServer3D.body_set_param(floor_body.get_rid(), PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
	await _ticks()
	_check(state.get_contact_count() == count and body.sleeping, "mass and material edits preserve dormant contacts")
	await _center_edit(body.get_rid(), floor_body.get_rid())
	body.sleeping = true
	await _ticks()
	var area := Area3D.new()
	area.position = Vector3(100, 100, 100)
	area.monitoring = false
	area.monitorable = false
	var area_collision := CollisionShape3D.new()
	var shared_shape := BoxShape3D.new()
	area_collision.shape = shared_shape
	area.add_child(area_collision)
	root.add_child(area)
	for tick in 4:
		area.position.x += 1
		area_collision.position.y += 1
		shared_shape.size += Vector3.ONE * 0.1
		area_collision.disabled = tick % 2 == 0
		await _ticks(2)
		_check(state.get_contact_count() == count and body.sleeping, "sensor mutations preserve valid sleeping reports")
	area.free()
	await _ticks()
	_check(state.get_contact_count() == count, "sensor destruction preserves rigid contact identities")
	body.max_contacts_reported = 1
	await _ticks()
	_check(state.get_contact_count() == 1, "positive report-count edits invalidate a sleeping snapshot")
	body.max_contacts_reported = 8
	await _ticks()
	_check(state.get_contact_count() == count, "increasing the limit refreshes the sleeping snapshot")
	floor_collision.disabled = true
	await _ticks()
	_check(state.get_contact_count() == 0, "removing the other endpoint's fixture clears sleeping reports")
	floor_collision.disabled = false
	body.position = Vector3(0, 0.5, 0)
	await _ticks(20)
	body.sleeping = true
	await _ticks()
	_check(state.get_contact_count() > 0, "a recreated fixture establishes a fresh report")
	PhysicsServer3D.body_add_collision_exception(body.get_rid(), floor_body.get_rid())
	await _ticks()
	_check(state.get_contact_count() == 0, "collision exceptions clear cached contacts")
	_check(not state.sleeping and state.linear_velocity.y < -0.1, "excluding a sleeping support lets the rider fall")
	PhysicsServer3D.body_remove_collision_exception(body.get_rid(), floor_body.get_rid())
	for limit in [8, 0]:
		body.max_contacts_reported = limit
		body.position = Vector3(0, 0.5, 0)
		body.linear_velocity = Vector3.ZERO
		await _ticks(12)
		body.sleeping = true
		await _ticks()
		PhysicsServer3D.body_set_state(floor_body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, floor_body.transform)
		await _ticks(2)
		_check(state.sleeping and (state.get_contact_count() > 0) == (limit > 0), "rewriting a static pose keeps the rider asleep")
		floor_body.rotation.z = -0.000008
		await _ticks(2)
		_check(not state.sleeping, "a small static turn wakes a rider with reporting limit %d" % limit)
		floor_body.rotation.z = 0
		await _ticks(2)
		body.sleeping = true
		await _ticks(2)
		floor_body.position.x += 32
		await _ticks()
		_check(not state.sleeping and state.linear_velocity.y < -0.1 and state.get_contact_count() == 0,
			"moving a static support releases its rider with reporting limit %d" % limit)
		floor_body.position.x -= 32
	body.max_contacts_reported = 8
	body.position = Vector3(0, 0.5, 0)
	await _ticks(20)
	body.sleeping = true
	await _ticks()
	PhysicsServer3D.body_set_space(floor_body.get_rid(), RID())
	await _ticks()
	_check(state.get_contact_count() == 0, "detaching a collider clears its cached identity")
	PhysicsServer3D.body_set_space(floor_body.get_rid(), root.world_3d.space)
	body.position = Vector3(0, 0.5, 0)
	await _ticks(20)
	body.sleeping = true
	await _ticks()
	# A changing support can itself report. Refresh both ends on a mode
	# change, but only the survivor if the support is then freed.
	var support := floor_body.get_rid()
	PhysicsServer3D.body_set_max_contacts_reported(support, 1)
	PhysicsServer3D.body_set_mode(support, PhysicsServer3D.BODY_MODE_KINEMATIC)
	await _ticks()
	var support_state := PhysicsServer3D.body_get_direct_state(support)
	_check(state.get_contact_count() > 0 and state.get_contact_collider(0) == support
			and support_state.get_contact_count() == 1 and support_state.get_contact_collider(0) == body.get_rid(),
			"changing support mode refreshes both reporting endpoints")
	body.sleeping = true
	await _ticks()
	floor_body.free()
	await _ticks()
	_check(state.get_contact_count() == 0, "freeing a collider cannot leave a stale RID in a sleeping report")
	body.max_contacts_reported = 0
	_check(state.get_contact_count() == 0, "disabling reporting clears the snapshot immediately")
	body.free()
	await _ticks(2)
	await _small_contact_caps()
	await _kinematic_contact_updates()
	await _reporter_work_lifecycle()
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - full friction impulse and sleeping contact-report lifecycle")
	quit(1 if failures else 0)


func _center_edit(body: RID, floor_rid: RID) -> void:
	var state := PhysicsServer3D.body_get_direct_state(body)
	var floor_state := PhysicsServer3D.body_get_direct_state(floor_rid)
	PhysicsServer3D.body_set_max_contacts_reported(floor_rid, 8)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.ZERO)
	_check(state.sleeping, "selecting the existing automatic center must not wake the body")
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, Vector3.RIGHT * 0.25)
	_check(not state.sleeping, "a new center must wake the sleeping contact pair")
	await _ticks()
	for endpoint in [state, floor_state]:
		_check(endpoint.get_contact_count() > 0, "moving the center did not move the fixture")
		for index in endpoint.get_contact_count():
			_check(endpoint.get_contact_local_position(index).distance_to(endpoint.get_contact_collider_position(index)) < 0.01,
				"both reports must use anchors relative to the new center")
	state.sleeping = true
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, 1.0)
	_check(state.sleeping, "mass recalculation preserves a custom center without waking")
	PhysicsServer3D.body_set_max_contacts_reported(body, 0)
	PhysicsServer3D.body_set_max_contacts_reported(floor_rid, 0)
	PhysicsServer3D.body_reset_mass_properties(body)
	_check(not state.sleeping, "restoring a different automatic center wakes even without reports")
	await _ticks()
	PhysicsServer3D.body_set_max_contacts_reported(body, 8)


func _small_contact_caps() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position.x = 60
	PhysicsServer3D.body_set_max_contacts_reported(floor_body.get_rid(), 64)
	var spare := CollisionShape3D.new()
	spare.disabled = true
	spare.shape = BoxShape3D.new()
	floor_body.add_child(spare)
	for offset in [-5.0, 0.0, 5.0]:
		var collision := CollisionShape3D.new()
		collision.position = Vector3(offset, -0.5, 0)
		if offset == 5.0:
			var mesh := ConcavePolygonShape3D.new()
			mesh.set_faces(PackedVector3Array([
				Vector3(-2, 0.5, -2), Vector3(2, 0.5, -2), Vector3(-2, 0.5, 2),
				Vector3(2, 0.5, -2), Vector3(2, 0.5, 2), Vector3(-2, 0.5, 2)]))
			collision.shape = mesh
		else:
			var box := BoxShape3D.new()
			box.size = Vector3(4, 1, 4)
			collision.shape = box
		floor_body.add_child(collision)
	root.add_child(floor_body)
	var bodies: Array[RigidBody3D] = []
	for index in 4:
		var body := RigidBody3D.new()
		body.position = floor_body.position + Vector3(-5 + 5 * mini(index, 2), 0.55, 1.4 if index == 3 else 0.0)
		body.lock_rotation = true
		body.max_contacts_reported = 8
		var collision := CollisionShape3D.new()
		collision.shape = SphereShape3D.new() if index == 3 else BoxShape3D.new()
		body.add_child(collision)
		root.add_child(body)
		bodies.append(body)
	await _ticks(160)
	var state := PhysicsServer3D.body_get_direct_state(floor_body.get_rid())
	var full: Array[Dictionary] = []
	var slots: Array[int] = []
	for contact in state.get_contact_count():
		full.append({"rid":state.get_contact_collider(contact), "shape":state.get_contact_local_shape(contact),
			"point":state.get_contact_local_position(contact), "normal":state.get_contact_local_normal(contact),
			"impulse":state.get_contact_impulse(contact)})
		if not slots.has(state.get_contact_local_shape(contact)): slots.append(state.get_contact_local_shape(contact))
	_check(full.size() > 5 and slots.size() == 3, "bounded reporting fixture has multiple primitive and mesh contacts")
	for body in bodies: _check(body.sleeping, "bounded reporting controls are settled")
	for limit in [1, 2, 3, 5, 64, 0, 2]:
		PhysicsServer3D.body_set_max_contacts_reported(floor_body.get_rid(), limit)
		await _ticks(2)
		_check(state.get_contact_count() == mini(limit, full.size()), "small contact limits retain all requested points")
		for contact in state.get_contact_count():
			var expected := full[contact]
			_check(state.get_contact_collider(contact) == expected.rid and state.get_contact_local_shape(contact) == expected.shape,
				"bounding pairs preserves collider and compound slot order")
			_check(state.get_contact_local_position(contact).is_equal_approx(expected.point)
				and state.get_contact_local_normal(contact).is_equal_approx(expected.normal)
				and state.get_contact_impulse(contact).is_equal_approx(expected.impulse), "truncation preserves the selected points and impulse shares")
	PhysicsServer3D.body_set_max_contacts_reported(floor_body.get_rid(), 64)
	var lifted := bodies[0]
	var lifted_state := PhysicsServer3D.body_get_direct_state(lifted.get_rid())
	_check(lifted_state.get_contact_count() > 0, "final sleep retains the reporter's last contact snapshot")
	lifted.apply_central_impulse(Vector3.UP * 3)
	await _ticks(8)
	_check(lifted_state.get_contact_count() == 0, "an impulse wake retires the old sleeping snapshot")
	var contains_lifted := false
	for contact in state.get_contact_count(): contains_lifted = contains_lifted or state.get_contact_collider(contact) == lifted.get_rid()
	_check(not contains_lifted and state.get_contact_count() > 0, "static reporters track moving endpoints while other bodies sleep")
	# Removing an unused slot still changes the index of a surviving sleeping pair.
	var remaining := PhysicsServer3D.body_get_direct_state(bodies[1].get_rid())
	spare.position = Vector3.RIGHT * 12
	var sphere := SphereShape3D.new()
	# Replacing the node resource removes and appends a slot. Test an in-place edit.
	PhysicsServer3D.body_set_shape(floor_body.get_rid(), 0, sphere.get_rid())
	sphere.radius = 0.75
	await _ticks(2)
	var origin := spare.global_position
	var ray := PhysicsRayQueryParameters3D.create(origin + Vector3.UP * 2, origin - Vector3.UP * 2)
	var space := root.world_3d.direct_space_state
	_check(space.intersect_ray(ray).is_empty() and remaining.sleeping and remaining.get_contact_collider_shape(0) == 2,
		"editing a disabled slot leaves the fixture absent and the rider asleep")
	spare.disabled = false
	var hit := space.intersect_ray(ray)
	_check(hit.get("rid") == floor_body.get_rid() and absf(hit.position.y - 0.75) < 0.001,
		"re-enable uses the saved transform and latest replacement geometry")
	spare.disabled = true
	await _ticks(2)
	# Two full invalidations before the step must publish the final identity
	# and slot. The next step must be able to invalidate the same body again.
	PhysicsServer3D.body_attach_object_instance_id(floor_body.get_rid(), 0)
	spare.free()
	await _ticks(2)
	_check(remaining.sleeping and remaining.get_contact_count() > 0 and remaining.get_contact_collider_shape(0) == 1
			and remaining.get_contact_collider_id(0) == 0, "removing a disabled slot renumbers a sleeping contact")
	PhysicsServer3D.body_attach_object_instance_id(floor_body.get_rid(), floor_body.get_instance_id())
	floor_body.get_child(0).free()
	await _ticks(2)
	_check(remaining.sleeping and remaining.get_contact_count() > 0 and remaining.get_contact_collider_shape(0) == 0
			and remaining.get_contact_collider_id(0) == floor_body.get_instance_id(),
		"removing a different fixture updates sleeping collider slots")
	var released := PhysicsServer3D.body_get_direct_state(bodies[2].get_rid())
	_check(released.sleeping and released.get_contact_count() > 0 and released.get_contact_collider_shape(0) == 1,
		"the other static slot supports its own sleeping rider")
	floor_body.get_child(1).position.y -= 2
	await _ticks(3)
	_check(released.get_contact_count() == 0 and released.linear_velocity.y < 0 and remaining.sleeping
			and remaining.get_contact_count() > 0 and remaining.get_contact_collider_shape(0) == 0,
			"moving one static slot releases its rider and preserves the other sleeping contact")
	# A small static move should refresh the report while support remains.
	var old_point := remaining.get_contact_collider_position(0)
	floor_body.position.x += 0.02
	await _ticks(2)
	_check(remaining.get_contact_count() > 0 and remaining.get_contact_collider_position(0).is_equal_approx(old_point + Vector3.RIGHT * 0.02),
		"moving a static collider refreshes its resting neighbor's contact position")
	bodies[1].position.y += 3
	await _ticks(2)
	_check(remaining.get_contact_count() == 0, "teleporting the rigid reporter updates its own contacts")
	# Append another fixture, then mutate the sole attachment of its resource
	# while the existing rider sleeps. Removing the last slot cannot shift it.
	var extra := CollisionShape3D.new()
	var support := BoxShape3D.new()
	extra.shape = support
	extra.position = Vector3(10, -0.5, 0)
	floor_body.add_child(extra)
	bodies[1].position = extra.global_position + Vector3.UP
	bodies[1].linear_velocity = Vector3.ZERO
	await _ticks(20)
	bodies[1].sleeping = true
	await _ticks(2)
	_check(remaining.get_contact_count() > 0 and remaining.get_contact_collider_shape(0) == 2,
		"appending a static slot establishes the new pair")
	support.size.y = 0.25
	await _ticks(3)
	_check(remaining.get_contact_count() == 0 and remaining.linear_velocity.y < 0,
		"editing a single-use shape clears its old sleeping pair")
	await _ticks(35)
	bodies[1].sleeping = true
	await _ticks(2)
	_check(remaining.get_contact_count() > 0 and remaining.get_contact_collider_shape(0) == 2,
		"the resized fixture supports the rider again")
	extra.free()
	await _ticks(3)
	_check(remaining.get_contact_count() == 0 and remaining.linear_velocity.y < 0,
		"removing the final slot releases the sleeping rider")
	for body in bodies: body.free()
	floor_body.free()


func _kinematic_contact_updates() -> void:
	var platform := PhysicsServer3D.body_create()
	var platform_shape := BoxShape3D.new()
	platform_shape.size = Vector3(4, 1, 4)
	var start := Transform3D(Basis.IDENTITY, Vector3(0, -0.5, 0))
	PhysicsServer3D.body_set_mode(platform, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_add_shape(platform, platform_shape.get_rid())
	PhysicsServer3D.body_set_state(platform, PhysicsServer3D.BODY_STATE_TRANSFORM, start)
	PhysicsServer3D.body_set_space(platform, root.world_3d.space)
	var riders: Array[RigidBody3D] = []
	for x: float in [0.0, 8.0]:
		var rider := RigidBody3D.new()
		rider.position = Vector3(x, 0.499, 0)
		rider.lock_rotation = true
		rider.gravity_scale = 1.0 if x == 0.0 else 0.0
		rider.max_contacts_reported = 4
		var collision := CollisionShape3D.new()
		collision.shape = BoxShape3D.new()
		rider.add_child(collision)
		root.add_child(rider)
		riders.append(rider)
	await _ticks(90)
	var previous := PhysicsServer3D.body_get_direct_state(riders[0].get_rid())
	var incoming := PhysicsServer3D.body_get_direct_state(riders[1].get_rid())
	_check(previous.sleeping and previous.get_contact_count() > 0 and previous.get_contact_collider(0) == platform
			and PhysicsServer3D.body_get_state(platform, PhysicsServer3D.BODY_STATE_SLEEPING),
			"platform and rider are dormant with a contact snapshot before the pose edit")
	_check(incoming.sleeping and incoming.get_contact_count() == 0, "future rider is dormant without contacts")

	PhysicsServer3D.body_set_state(platform, PhysicsServer3D.BODY_STATE_TRANSFORM, start)
	await _ticks(2)
	_check(previous.sleeping and PhysicsServer3D.body_get_state(platform, PhysicsServer3D.BODY_STATE_SLEEPING),
			"rewriting the current pose leaves the sleeping island alone")

	# Transient loads cannot move a kinematic support. None should wake its island.
	PhysicsServer3D.body_apply_central_force(platform, Vector3.ZERO)
	PhysicsServer3D.body_apply_force(platform, Vector3.UP, Vector3.RIGHT)
	PhysicsServer3D.body_apply_torque(platform, Vector3.UP)
	PhysicsServer3D.body_apply_central_impulse(platform, Vector3.UP)
	PhysicsServer3D.body_apply_impulse(platform, Vector3.UP, Vector3.RIGHT)
	PhysicsServer3D.body_apply_torque_impulse(platform, Vector3.UP)
	await _ticks(2)
	_check(previous.sleeping and previous.get_contact_count() > 0 and
			PhysicsServer3D.body_get_state(platform, PhysicsServer3D.BODY_STATE_SLEEPING),
			"ineffective forces and impulses on the support leave the rider asleep")

	var tilt := Transform3D(Basis(Vector3.FORWARD, 0.000008), start.origin)
	PhysicsServer3D.body_set_state(platform, PhysicsServer3D.BODY_STATE_TRANSFORM, tilt)
	await _ticks(2)
	_check(not previous.sleeping, "a small direct kinematic turn wakes the sleeping island")
	await _ticks(60)
	_check(previous.sleeping and previous.get_contact_count() > 0, "rider settles again on the tilted support")

	# Both ends must update on the pose change alone, before any velocity command.
	var destination := start.translated(Vector3.RIGHT * 8)
	PhysicsServer3D.body_set_state(platform, PhysicsServer3D.BODY_STATE_TRANSFORM, destination)
	await _ticks(2)
	_check(previous.get_contact_count() == 0 and previous.linear_velocity.y < 0,
			"a displaced kinematic support releases its sleeping rider")
	_check(not incoming.sleeping and incoming.get_contact_count() > 0 and incoming.get_contact_collider(0) == platform,
			"the moved kinematic contacts a previously unrelated sleeper")

	PhysicsServer3D.body_set_state(platform, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.RIGHT * 0.25)
	await _ticks(6)
	_check(previous.get_contact_count() == 0, "old platform contacts disappear after the mover wakes")
	_check(not incoming.sleeping and incoming.get_contact_count() > 0 and incoming.get_contact_collider(0) == platform
			and absf(incoming.get_contact_collider_velocity_at_position(0).x - 0.25) < 0.01, "new rider reports the moving platform and its velocity")
	PhysicsServer3D.body_set_state(platform, PhysicsServer3D.BODY_STATE_TRANSFORM, destination)
	riders[1].free()
	PhysicsServer3D.free_rid(platform)
	await _ticks(2)
	_check(previous.get_contact_count() == 0, "pending neighbor refreshes survive rider and platform deletion")
	riders[0].free()


func _reporter_work_lifecycle() -> void:
	var space := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(space, true)
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3.ONE * 0.25)
	var bodies: Array[RID] = []
	for index in 4:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_add_shape(body, shape)
		PhysicsServer3D.body_set_collision_layer(body, 0)
		PhysicsServer3D.body_set_collision_mask(body, 0)
		PhysicsServer3D.body_set_max_contacts_reported(body, 1)
		PhysicsServer3D.body_set_space(body, space)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
		bodies.append(body)
	await _ticks()
	for body in bodies: PhysicsServer3D.body_set_max_contacts_reported(body, 2)
	# Pending refreshes must not keep pointers to freed or transferred bodies.
	PhysicsServer3D.free_rid(bodies.pop_back())
	PhysicsServer3D.body_set_space(bodies[0], root.world_3d.space)
	PhysicsServer3D.body_set_max_contacts_reported(bodies[1], 0)
	PhysicsServer3D.free_rid(space)
	for body in bodies:
		PhysicsServer3D.body_set_space(body, root.world_3d.space)
		PhysicsServer3D.body_set_max_contacts_reported(body, 2)
	await _ticks()
	for body in bodies:
		var state := PhysicsServer3D.body_get_direct_state(body)
		_check(state.sleeping and state.get_contact_count() == 0, "surviving reporters reattach quietly after queued space teardown")
		PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)
	await _ticks(2)
