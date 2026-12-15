extends SceneTree

var failures: int = 0
var body_enter_count: int = 0
var area_enter_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for endpoint: String in ["body", "observer", "visitor"]:
		await _test_same_space_preserves_overlaps(endpoint)
	await _test_detach_body_clears_override()
	await _test_shape_disable_clears_override()
	await _test_edited_overlap_field()
	await _test_free_body_during_area_callback()
	await _test_free_area_during_area_callback()
	await _test_shared_fixture_pairs()

	if failures == 0:
		print("RESULT: PASS - same-space assignments, detach and callback frees preserve area lifecycle")
	else:
		print("RESULT: FAIL - ", failures, " area lifecycle assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _test_same_space_preserves_overlaps(endpoint: String) -> void:
	var area := _make_area(Vector3.ZERO)
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3.UP
	area.gravity = 12.0
	area.linear_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.linear_damp = 3.0
	var visitor := _make_area(Vector3.ZERO)
	visitor.monitoring = false
	var body := _make_body(Vector3.ZERO)
	for frame in 6: await physics_frame
	_check(area.overlaps_body(body) and area.overlaps_area(visitor), "initial body and area overlap")

	var events: Array[String] = []
	area.body_entered.connect(func(_body): events.append("body_entered"))
	area.body_exited.connect(func(_body): events.append("body_exited"))
	area.area_entered.connect(func(_area): events.append("area_entered"))
	area.area_exited.connect(func(_area): events.append("area_exited"))
	var space := root.world_3d.space
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	match endpoint:
		"body": PhysicsServer3D.body_set_space(body.get_rid(), space)
		"observer": PhysicsServer3D.area_set_space(area.get_rid(), space)
		"visitor": PhysicsServer3D.area_set_space(visitor.get_rid(), space)
	body.linear_velocity = Vector3.ZERO
	for frame in 6: await physics_frame
	_check(events.is_empty(), "same-space %s assignment emits no overlap events: %s" % [endpoint, events])
	_check(area.overlaps_body(body) and area.overlaps_area(visitor), "same-space %s assignment preserves overlap pairs" % endpoint)
	_check(state.total_gravity.is_equal_approx(Vector3.UP * 12.0) and is_equal_approx(state.total_linear_damp, 3.0)
			and body.linear_velocity.y > 0.5, "same-space %s assignment preserves the effective field" % endpoint)
	for node in [body, visitor, area]: node.queue_free()
	await process_frame
	await physics_frame


func _test_detach_body_clears_override() -> void:
	var area: Area3D = _make_area(Vector3.ZERO)
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity = 0.0
	var body: RigidBody3D = _make_body(Vector3.ZERO)

	for frame in 12:
		await physics_frame
	_check(absf(body.linear_velocity.y) < 0.5, "an overlapping body receives the area override")

	PhysicsServer3D.body_set_space(body.get_rid(), RID())
	PhysicsServer3D.body_set_space(body.get_rid(), root.world_3d.space)
	body.linear_velocity = Vector3.ZERO
	body.global_position = Vector3(100, 0, 0)

	for frame in 15:
		await physics_frame
	_check(body.linear_velocity.y < -1.0, "detach and reattach cannot retain a stale area override")

	body.queue_free()
	area.queue_free()
	await physics_frame


func _test_shape_disable_clears_override() -> void:
	var area: Area3D = _make_area(Vector3.ZERO)
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity = 0.0
	var body: RigidBody3D = _make_body(Vector3.ZERO)
	for frame in 12:
		await physics_frame
	_check(absf(body.linear_velocity.y) < 0.5, "a body starts with the area override before shape removal")

	var collision: CollisionShape3D = area.get_child(0)
	body.linear_velocity = Vector3.ZERO
	collision.disabled = true

	for frame in 15:
		await physics_frame
	_check(body.linear_velocity.y < -1.0, "disabling an area shape cannot retain a stale override")

	body.queue_free()
	area.queue_free()
	await physics_frame


func _test_edited_overlap_field() -> void:
	var area := _make_area(Vector3.ZERO)
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3.UP
	area.gravity = 12.0
	area.linear_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.linear_damp = 12.0
	var body := _make_body(Vector3.ZERO)
	var other := _make_body(Vector3(1, 0, 0))
	var sphere := body.get_child(0).shape as SphereShape3D
	other.get_child(0).shape = sphere
	for frame in 5: await physics_frame
	# Sample actual motion: a lost field can already look correct again after the step.
	for monitoring in [true, false]:
		area.monitoring = monitoring
		for rider in [body, other]: rider.linear_velocity = Vector3.RIGHT * 3
		for frame in 8:
			sphere.radius = 0.35 if frame % 2 == 0 else 0.3
			area.get_child(0).position.y = 0.1 if frame % 2 == 0 else 0.0
			await physics_frame
		for rider in [body, other]:
			_check(rider.linear_velocity.y > 0.5 and rider.linear_velocity.x < 1.0,
					"shared sphere and area pose edits retain gravity and damping (monitoring=%s)" % monitoring)
	for node in [body, other, area]: node.queue_free()
	await process_frame
	await physics_frame


func _test_free_body_during_area_callback() -> void:
	var area: Area3D = _make_area(Vector3.ZERO)
	await physics_frame
	body_enter_count = 0
	area.body_entered.connect(_on_body_entered_and_free)
	var first: RigidBody3D = _make_body(Vector3.ZERO)
	var second: RigidBody3D = _make_body(Vector3(0.5, 0, 0))

	for frame in 8:
		await physics_frame
	_check(body_enter_count >= 1, "body callbacks can immediately free an overlapping body safely")
	_check(not is_instance_valid(first) and not is_instance_valid(second), "callback-freed bodies leave no live instances")

	area.queue_free()
	await physics_frame


func _test_free_area_during_area_callback() -> void:
	var monitor: Area3D = _make_area(Vector3.ZERO)
	monitor.monitorable = true
	await physics_frame
	area_enter_count = 0
	monitor.area_entered.connect(_on_area_entered_and_free)
	var visitor: Area3D = _make_area(Vector3.ZERO)
	visitor.monitorable = true

	for frame in 8:
		await physics_frame
	_check(area_enter_count >= 1, "area callbacks can immediately free an overlapping area safely")
	_check(not is_instance_valid(visitor), "callback-freed area leaves no live instance")

	monitor.queue_free()
	await physics_frame


func _test_shared_fixture_pairs() -> void:
	var a := _make_area(Vector3.ZERO)
	var b := _make_area(Vector3.ZERO)
	var c := _make_area(Vector3.ZERO)
	var visitor := _make_body(Vector3.ZERO)
	visitor.gravity_scale = 0
	var first := visitor.get_child(0) as CollisionShape3D
	var second := CollisionShape3D.new()
	second.shape = first.shape
	second.position.x = 0.5
	visitor.add_child(second)
	var signals := [0, 0]
	a.body_entered.connect(func(_body): signals[0] += 1)
	a.body_exited.connect(func(_body): signals[1] += 1)
	for frame in 3: await physics_frame
	_check(a.overlaps_area(b) and b.overlaps_area(a) and a.overlaps_area(c) and signals == [1, 0], "bidirectional area pairs and one object enter")
	(b.get_child(0) as CollisionShape3D).disabled = true
	first.disabled = true
	for frame in 3: await physics_frame
	_check(not a.overlaps_area(b) and a.overlaps_area(c) and c.overlaps_area(a) and a.overlaps_body(visitor) and signals == [1, 0],
			"removing interleaved fixtures leaves unrelated pairs and the second visitor fixture")
	second.disabled = true
	for frame in 3: await physics_frame
	_check(not a.overlaps_body(visitor) and signals == [1, 1], "only the last fixture produces an exit")
	first.disabled = false
	for frame in 3: await physics_frame
	_check(a.overlaps_body(visitor) and signals == [2, 1], "recreated fixture is a new overlap generation")
	for node in [a, b, c, visitor]: node.queue_free()
	await process_frame
	await physics_frame


func _on_body_entered_and_free(body: Node3D) -> void:
	body_enter_count += 1
	body.free()


func _on_area_entered_and_free(area: Area3D) -> void:
	area_enter_count += 1
	area.free()


func _make_area(position: Vector3) -> Area3D:
	var area: Area3D = Area3D.new()
	area.position = position
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(4, 4, 4)
	collision.shape = box
	area.add_child(collision)
	root.add_child(area)
	return area


func _make_body(position: Vector3) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.position = position
	body.gravity_scale = 1.0
	body.can_sleep = false
	var collision: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.3
	collision.shape = sphere
	body.add_child(collision)
	root.add_child(body)
	return body


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
