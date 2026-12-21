extends SceneTree
## Directed detection, live subscriptions and per-shape notifications.

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _directional_mask()
	await _queued_enter()
	await _interrupted_enters(false)
	await _interrupted_enters(true)
	await _monitorable()
	await _passive_compound()
	await _monitoring_enable(false)
	await _monitoring_enable(true)
	await _rearm(false)
	await _rearm(true)
	await _late_owner(false)
	await _late_owner(true)
	await _shape_notifications(false)
	await _shape_notifications(true)
	await _unused_queryable_area()
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - directed areas, monitorability, live monitoring and shape-pair notifications")
	quit(1 if failures else 0)


func _ticks(count: int = 4) -> void:
	for tick in count:
		await physics_frame


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _sphere(owner: CollisionObject3D, position: Vector3, radius: float) -> CollisionShape3D:
	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = radius
	collision.shape = shape
	collision.position = position
	owner.add_child(collision)
	return collision


func _area() -> Area3D:
	var area := Area3D.new()
	_sphere(area, Vector3.ZERO, 2.0)
	root.add_child(area)
	return area


func _body() -> RigidBody3D:
	var body := RigidBody3D.new()
	body.freeze = true
	body.gravity_scale = 0.0
	_sphere(body, Vector3.ZERO, 0.3)
	root.add_child(body)
	return body


func _directional_mask() -> void:
	var area := _area()
	area.collision_layer = 1
	area.collision_mask = 0
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3.UP
	area.gravity = 12.0
	var body := _body()
	body.collision_layer = 2
	body.collision_mask = 1
	body.freeze = false
	body.gravity_scale = 1.0
	body.can_sleep = false
	await _ticks(8)
	_check(not area.overlaps_body(body) and body.linear_velocity.y < -0.5,
		"the area's directed mask excludes detection AND gravity even if the body accepts the area")
	area.collision_mask = 2
	await _ticks()
	_check(area.overlaps_body(body), "a live area mask admits an existing stationary overlap")
	body.linear_velocity = Vector3.ZERO
	await _ticks(8)
	_check(body.linear_velocity.y > 0.5, "the admitted body receives area gravity")
	body.collision_mask = 0
	await _ticks()
	_check(area.overlaps_body(body), "body masks do not veto directed area detection")
	body.collision_layer = 4
	await _ticks()
	_check(not area.overlaps_body(body), "a live visitor layer removes an existing overlap")
	body.linear_velocity = Vector3.ZERO
	await _ticks(8)
	_check(body.linear_velocity.y < -0.5, "losing area eligibility restores world gravity")
	body.free()
	area.free()
	await _ticks(2)


func _queued_enter() -> void:
	# Body sync runs after sensor collection but before area event delivery.
	# Restore the filter before the next step: the native pair never left.
	for edit_layer in [false, true]:
		await physics_frame
		var area := _area()
		var body := _body()
		var events: Array = []
		area.body_entered.connect(func(_node): events.append("in"))
		area.body_exited.connect(func(_node): events.append("out"))
		var driver := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_space(driver, root.world_3d.space)
		PhysicsServer3D.body_set_state_sync_callback(driver, func(_state):
			if edit_layer: body.collision_layer = 0
			else: area.collision_mask = 0)
		await physics_frame
		PhysicsServer3D.free_rid(driver)
		_check(body.collision_layer == 0 or area.collision_mask == 0, "filter changed during dispatch")
		body.collision_layer = 1
		area.collision_mask = 1
		await _ticks()
		_check(area.overlaps_body(body) and events == ["in"], "a retained pair still delivers one enter")
		body.position.x = 12
		await _ticks()
		_check(events == ["in", "out"], "a retained pair delivers a matching exit")
		area.free()
		body.free()


# Body sync runs before area callbacks. Removing the visitor either there
# or from the first enter must never emit an exit for an undelivered slot.
func _interrupted_enters(is_area: bool) -> void:
	var ps := PhysicsServer3D
	var other := ps.space_create()
	var sphere := ps.sphere_shape_create()
	ps.shape_set_data(sphere, 1.0)
	for mode in ["transfer", "free", "during", "return"]:
		await physics_frame
		var events := []
		var sensor := ps.area_create()
		ps.area_add_shape(sensor, sphere)
		ps.area_set_space(sensor, root.world_3d.space)
		var visitor := ps.area_create() if is_area else ps.body_create()
		var move := ps.area_set_space if is_area else ps.body_set_space
		if is_area:
			ps.area_set_monitorable(visitor, true)
			ps.area_add_shape(visitor, sphere)
			ps.area_add_shape(visitor, sphere)
		else:
			ps.body_set_mode(visitor, ps.BODY_MODE_STATIC)
			ps.body_add_shape(visitor, sphere)
			ps.body_add_shape(visitor, sphere)
		var monitor := func(status, rid, _instance, slot, _sensor):
			if rid != visitor: return
			events.append([status, slot])
			if mode == "during" and events.size() == 1:
				move.call(visitor, other)
		if is_area:
			ps.area_set_area_monitor_callback(sensor, monitor)
		else:
			ps.area_set_monitor_callback(sensor, monitor)
		move.call(visitor, root.world_3d.space)
		var driver := ps.body_create()
		ps.body_set_space(driver, root.world_3d.space)
		ps.body_set_state_sync_callback(driver, func(_state):
			ps.body_set_state_sync_callback(driver, Callable())
			if mode == "free":
				ps.free_rid(visitor)
			elif mode != "during":
				move.call(visitor, other)
				if mode == "return": move.call(visitor, root.world_3d.space))
		await _ticks()
		ps.free_rid(driver)
		if mode != "free": ps.free_rid(visitor)
		await _ticks(2)
		var label := "area visitor=%s, %s: %s" % [is_area, mode, events]
		if mode == "during":
			_check(events.size() == 2 and events[0][0] == ps.AREA_BODY_ADDED and
				events[1] == [ps.AREA_BODY_REMOVED, events[0][1]], label)
		elif mode == "return":
			_check(events.size() == 4 and events[0][0] == ps.AREA_BODY_ADDED and events[1][0] == ps.AREA_BODY_ADDED and
				events.has([ps.AREA_BODY_REMOVED, 0]) and events.has([ps.AREA_BODY_REMOVED, 1]), label)
		else:
			_check(events.is_empty(), label)
		ps.free_rid(sensor)
	ps.free_rid(sphere)
	ps.free_rid(other)


func _monitorable() -> void:
	var observer := _area()
	observer.collision_mask = 2
	var visitor := _area()
	visitor.monitoring = false
	visitor.monitorable = false
	visitor.collision_layer = 2
	visitor.collision_mask = 4
	var body := _body()
	body.collision_layer = 4
	body.collision_mask = 0 # Only the visitor's own mask can admit this pair.
	var events: Array = []
	observer.area_entered.connect(func(_node): events.append("in"))
	observer.area_exited.connect(func(_node): events.append("out"))
	await _ticks()
	_check(not observer.overlaps_area(visitor), "an unmonitorable visitor is excluded")
	visitor.monitorable = true
	await _ticks()
	_check(observer.overlaps_area(visitor), "a monitoring-disabled but monitorable visitor remains detectable")
	_check(PhysicsServer3D.area_get_collision_mask(visitor.get_rid()) == 4, "passive filtering preserves the requested mask")
	visitor.monitoring = true
	await _ticks()
	_check(visitor.overlaps_body(body), "monitoring restores the directed mask without moving the body")
	visitor.monitoring = false
	await _ticks()
	visitor.gravity_direction = Vector3.UP
	visitor.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	body.freeze = false
	body.gravity_scale = 1.0
	await _ticks(8)
	_check(body.linear_velocity.y > 0.3, "an override alone restores the directed mask")
	visitor.gravity_space_override = Area3D.SPACE_OVERRIDE_DISABLED
	visitor.monitorable = false
	await _ticks()
	_check(not observer.overlaps_area(visitor) and events == ["in", "out"], "changing visitor roles never restarts the observer's overlap")
	body.free()
	visitor.free()
	observer.free()
	await _ticks(2)


func _passive_compound() -> void:
	var observer := _area()
	observer.collision_mask = 2
	var visitor := Area3D.new()
	visitor.monitoring = false
	visitor.monitorable = true
	visitor.collision_layer = 2
	visitor.collision_mask = 0
	_sphere(visitor, Vector3.ZERO, 0.5)
	root.add_child(visitor)
	var events: Array = []
	observer.area_entered.connect(func(_other): events.append("in"))
	observer.area_exited.connect(func(_other): events.append("out"))
	await _ticks()
	var second := _sphere(visitor, Vector3.RIGHT, 0.5)
	await _ticks()
	var ray := PhysicsRayQueryParameters3D.create(Vector3.UP * 3, Vector3.DOWN * 3, 2)
	ray.collide_with_areas = true
	var hit := root.world_3d.direct_space_state.intersect_ray(ray)
	_check(hit.get("collider") == visitor and events == ["in"], "a new passive fixture remains observable and selectable")
	visitor.monitoring = true
	await _ticks()
	_check(not visitor.overlaps_area(observer), "monitoring with an empty mask stays one-way")
	visitor.collision_mask = 1
	await _ticks()
	_check(visitor.overlaps_area(observer), "a live mask activates the reverse direction without motion")
	visitor.collision_mask = 0
	await _ticks()
	_check(not visitor.overlaps_area(observer) and events == ["in"], "only the reverse direction ends on mask removal")
	visitor.monitoring = false
	visitor.get_child(0).disabled = true
	await _ticks()
	_check(events == ["in"] and observer.overlaps_area(visitor), "the later passive fixture holds the overlap")
	second.disabled = true
	await _ticks()
	_check(events == ["in", "out"], "losing the final passive fixture emits one exit")
	visitor.free()
	observer.free()
	await _ticks(2)


func _monitoring_enable(with_override: bool) -> void:
	var area := _area()
	area.monitoring = false
	area.monitorable = false
	if with_override:
		area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
		area.gravity = 0.0
	var body := _body()
	var events: Array = []
	area.body_shape_entered.connect(func(_rid, _node, other_index, local_index): events.append([other_index, local_index]))
	await _ticks()
	area.monitoring = true
	await _ticks()
	_check(area.overlaps_body(body) and events == [[0, 0]], "enabling monitoring reports each existing pair once (override=%s)" % with_override)
	area.monitoring = false
	await _ticks()
	area.monitoring = true
	await _ticks()
	_check(area.overlaps_body(body) and events == [[0, 0], [0, 0]], "re-enabling monitoring does not lose or duplicate existing pairs")
	# Replace subscriptions twice before the next flush; stale queued enters must
	# not be delivered to the latest callback generation.
	area.monitoring = false
	area.monitoring = true
	area.monitoring = false
	area.monitoring = true
	await _ticks()
	_check(events.size() == 3, "rapid subscription replacement invalidates older queued notifications")
	body.free()
	area.free()
	await _ticks(2)


func _rearm(other_is_area: bool) -> void:
	var area := _area()
	var visitor: CollisionObject3D = _area() if other_is_area else _body()
	var events: Array = []
	var enter := func(_node): events.append("enter")
	var exit := func(_node): events.append("exit")
	if other_is_area:
		area.area_entered.connect(enter)
		area.area_exited.connect(exit)
	else:
		area.body_entered.connect(enter)
		area.body_exited.connect(exit)
	await _ticks()
	_check(events == ["enter"], "initial trigger overlap")
	area.monitoring = false
	events.clear()
	area.collision_mask = 0
	area.monitoring = true
	area.collision_mask = 1
	await _ticks()
	_check(events == ["enter"], "rearm uses the mask at the next step (area=%s)" % other_is_area)
	area.monitoring = false
	events.clear()
	visitor.position.x = 100
	area.monitoring = true
	await _ticks()
	_check(events.is_empty(), "rearm does not replay a departed visitor (area=%s)" % other_is_area)
	visitor.position.x = 0
	await _ticks()
	_check(events == ["enter"], "a real return still triggers once (area=%s)" % other_is_area)
	area.free()
	visitor.free()
	await _ticks(2)


func _late_owner(other_is_area: bool) -> void:
	var area := _area()
	var visitor: CollisionObject3D = _area() if other_is_area else _body()
	_sphere(visitor, Vector3.RIGHT, 0.3)
	var attach := PhysicsServer3D.area_attach_object_instance_id if other_is_area else PhysicsServer3D.body_attach_object_instance_id
	attach.call(visitor.get_rid(), 0)
	# An override retains body pairs even before the first subscription.
	# Area pairs survive a same-tick replacement of an existing subscription.
	if not other_is_area:
		area.monitoring = false
		area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	await _ticks()
	attach.call(visitor.get_rid(), visitor.get_instance_id())
	area.monitoring = false
	var events: Array = []
	var shapes: Array = []
	var entered := area.area_entered if other_is_area else area.body_entered
	var exited := area.area_exited if other_is_area else area.body_exited
	var shape_entered := area.area_shape_entered if other_is_area else area.body_shape_entered
	entered.connect(func(node): events.append(["in", node]))
	exited.connect(func(node): events.append(["out", node]))
	shape_entered.connect(func(_rid, node, slot, _local): shapes.append([node, slot]))
	area.monitoring = true
	await _ticks()
	_check(events == [["in", visitor]] and shapes.size() == 2 and shapes.has([visitor, 0]) and shapes.has([visitor, 1]),
		"a new subscription uses the current owner of both retained shapes (area=%s)" % other_is_area)
	attach.call(visitor.get_rid(), 0)
	visitor.position.x = 100
	await _ticks()
	_check(events == [["in", visitor], ["out", visitor]], "exit pairs with the owner reported at enter (area=%s)" % other_is_area)
	attach.call(visitor.get_rid(), visitor.get_instance_id())
	visitor.free()
	area.free()
	await _ticks(2)


func _shape_notifications(other_is_area: bool) -> void:
	var area := _area()
	area.get_child(0).position = Vector3(100, 0, 0)
	_sphere(area, Vector3.ZERO, 2.0)
	var other: CollisionObject3D = _area() if other_is_area else _body()
	other.get_child(0).position = Vector3(200, 0, 0)
	var first := _sphere(other, Vector3.ZERO, 0.3)
	var gap := _sphere(other, Vector3(300, 0, 0), 0.3)
	var second := _sphere(other, Vector3(0.5, 0, 0), 0.3)
	var enters: Array = []
	var exits: Array = []
	var object_events: Array = []
	var enter := func(_rid, _node, other_index, local_index): enters.append([other_index, local_index])
	var exit := func(_rid, _node, other_index, local_index): exits.append([other_index, local_index])
	if other_is_area:
		area.area_shape_entered.connect(enter)
		area.area_shape_exited.connect(exit)
		area.area_entered.connect(func(_node): object_events.append("enter"))
		area.area_exited.connect(func(_node): object_events.append("exit"))
	else:
		area.body_shape_entered.connect(enter)
		area.body_shape_exited.connect(exit)
		area.body_entered.connect(func(_node): object_events.append("enter"))
		area.body_exited.connect(func(_node): object_events.append("exit"))
	await _ticks()
	_check(enters.size() == 2 and enters.has([1, 1]) and enters.has([3, 1]), "real indices are reported for both compound pairs (area=%s)" % other_is_area)
	enters.clear()
	gap.free()
	await _ticks()
	_check(enters == [[2, 1]] and exits == [[3, 1]] and object_events == ["enter"],
		"removing an interior slot rebinds only the shifted visitor")
	exits.clear()
	first.disabled = true
	await _ticks()
	_check(exits == [[1, 1]] and object_events == ["enter"], "partial shape exit preserves the object-level overlap")
	second.disabled = true
	await _ticks()
	_check(exits == [[1, 1], [2, 1]] and object_events == ["enter", "exit"], "last pair emits its own shape exit and one object exit")
	first.disabled = false
	second.disabled = false
	await _ticks()
	enters.clear()
	exits.clear()
	object_events.clear()
	# Removing unused index-zero attachments must renumber the surviving pairs
	# without rebuilding geometry or losing object-level ownership.
	var unused_other := other.get_child(0)
	other.remove_child(unused_other)
	unused_other.free()
	await _ticks()
	_check(enters.has([0, 1]) and enters.has([1, 1]) and object_events.is_empty(), "visitor slot compaction rebinds indices without an object exit")
	enters.clear()
	var unused_area := area.get_child(0)
	area.remove_child(unused_area)
	unused_area.free()
	await _ticks()
	_check(enters.has([0, 0]) and enters.has([1, 0]) and object_events.is_empty(), "sensor slot compaction rebinds local indices without an object exit")
	exits.clear()
	first.disabled = true
	await _ticks()
	second.disabled = true
	await _ticks()
	_check(exits == [[0, 0], [1, 0]] and object_events == ["exit"], "compacted pairs retain balanced final exits")
	other.free()
	area.free()
	await _ticks(2)


func _unused_queryable_area() -> void:
	var area := _area()
	area.monitoring = false
	area.monitorable = false
	await _ticks()
	var query := PhysicsRayQueryParameters3D.create(Vector3.UP * 4, Vector3.DOWN * 4)
	query.collide_with_bodies = false
	query.collide_with_areas = true
	var hit := root.world_3d.direct_space_state.intersect_ray(query)
	_check(not hit.is_empty() and hit.collider == area, "suspending unused sensor events does not hide the fixture from direct queries")
	area.free()
	await _ticks(2)
