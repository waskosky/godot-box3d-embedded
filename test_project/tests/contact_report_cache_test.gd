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
	PhysicsServer3D.body_remove_collision_exception(body.get_rid(), floor_body.get_rid())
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
	floor_body.free()
	await _ticks()
	_check(state.get_contact_count() == 0, "freeing a collider cannot leave a stale RID in a sleeping report")
	body.max_contacts_reported = 0
	_check(state.get_contact_count() == 0, "disabling reporting clears the snapshot immediately")
	body.free()
	await _ticks(2)
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - full friction impulse and sleeping contact-report lifecycle")
	quit(1 if failures else 0)
