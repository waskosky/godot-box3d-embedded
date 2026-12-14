extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _body(position: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3.ONE
	collision.shape = box
	body.add_child(collision)
	body.position = position
	root.add_child(body)
	return body


func _run() -> void:
	if PhysicsServer3D.get_class() != &"Box3DPhysicsServer3D":
		_check(false, "Box3D backend did not activate")
		quit(1)
		return
	var overlapped: StaticBody3D = _body(Vector3.ZERO)
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.25
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform.origin = Vector3(2, 0, 0)
	query.motion = Vector3.UP
	await physics_frame
	await physics_frame
	var state: PhysicsDirectSpaceState3D = root.world_3d.direct_space_state
	_check(state.cast_motion(query) == PackedFloat32Array([1.0, 1.0]), "an unobstructed cast returns full travel")
	query.motion = Vector3.ZERO
	_check(state.cast_motion(query) == PackedFloat32Array([1.0, 1.0]), "a clear stationary cast returns full travel")
	query.transform.origin = Vector3.ZERO
	query.motion = Vector3(2, 0, 0)
	_check(not state.intersect_shape(query).is_empty(), "the initial pose overlaps the first target")
	_check(state.cast_motion(query) == PackedFloat32Array([1.0, 1.0]), "a cast ignores its initial overlap")
	var blocker: StaticBody3D = _body(Vector3(2, 0, 0))
	await physics_frame
	await physics_frame
	query.motion = Vector3(4, 0, 0)
	var blocked: PackedFloat32Array = state.cast_motion(query)
	_check(blocked.size() == 2 and absf(blocked[1] - 0.3125) < 0.003 and blocked[0] <= blocked[1], "ignoring an initial overlap still finds a later obstacle")
	query.margin = 0.1
	var inflated: PackedFloat32Array = state.cast_motion(query)
	_check(inflated.size() == 2 and absf(inflated[1] - 0.2875) < 0.003 and inflated[0] <= inflated[1], "the later obstacle still honors the query margin")
	query.exclude = [blocker.get_rid()]
	_check(state.cast_motion(query) == PackedFloat32Array([1.0, 1.0]), "excluding the later obstacle leaves full travel")
	_test_surface_fractions(state, overlapped)
	await _test_terrain_fractions(state)
	overlapped.queue_free()
	blocker.queue_free()
	await process_frame
	if failures == 0:
		print("RESULT: PASS - shape casts return full travel, ignore initial overlaps and find later obstacles")
	quit(1 if failures else 0)


func _test_surface_fractions(state: PhysicsDirectSpaceState3D, floor_body: StaticBody3D) -> void:
	var cast := ShapeCast3D.new()
	cast.enabled = false
	root.add_child(cast)
	var query := PhysicsShapeQueryParameters3D.new()
	for shape in [BoxShape3D.new(), CylinderShape3D.new(), SphereShape3D.new(), CapsuleShape3D.new()]:
		var half_height := 1.0 if shape is CylinderShape3D or shape is CapsuleShape3D else 0.5
		cast.shape = shape
		query.shape = shape
		for gap in [1.0, 0.004]:
			cast.position = Vector3.UP * (0.5 + half_height + gap)
			cast.target_position = Vector3.DOWN * 4.0
			cast.force_shapecast_update()
			_check(cast.is_colliding() and cast.get_collider(0) == floor_body, "%s node sweep, gap %s" % [shape, gap])
			query.transform = cast.transform
			query.motion = cast.target_position
			var fractions := state.cast_motion(query)
			_check(fractions[0] <= fractions[1] and absf(fractions[1] * 4.0 - gap) < 0.001, "surface fractions bracket the actual hit")
			query.transform.origin += query.motion * fractions[1]
			_check(state.get_rest_info(query).get("rid") == floor_body.get_rid(), "unsafe pose must produce a contact")
		query.transform.origin = Vector3.UP * (0.5 + half_height + 0.05)
		query.motion = Vector3.DOWN * 0.048
		_check(state.cast_motion(query) == PackedFloat32Array([1.0, 1.0]), "stopping short is clear")
		query.motion = Vector3.DOWN * 0.052
		_check(state.cast_motion(query)[1] < 1.0, "a short crossing still hits")
	cast.free()


func _test_terrain_fractions(state: PhysicsDirectSpaceState3D) -> void:
	var map := HeightMapShape3D.new()
	map.map_width = 9
	map.map_depth = 9
	var heights := PackedFloat32Array()
	heights.resize(81)
	map.map_data = heights
	var terrain := _body(Vector3.ZERO)
	terrain.collision_layer = 16
	(terrain.get_child(0) as CollisionShape3D).shape = map
	await physics_frame
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 16
	query.motion = Vector3.DOWN * 4.0
	for shape in [BoxShape3D.new(), CapsuleShape3D.new()]:
		query.shape = shape
		query.transform.origin = Vector3(0.15, 2.0 if shape is CapsuleShape3D else 1.5, 0.12)
		var hit := state.cast_motion(query)
		_check(absf(hit[1] - 0.25) < 0.00001, "terrain sweep keeps the first true contact")
		query.transform.origin += query.motion * hit[1]
		_check(state.get_rest_info(query).get("rid") == terrain.get_rid(), "terrain contact at unsafe travel")
	terrain.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("RESULT: FAIL - ", message)

