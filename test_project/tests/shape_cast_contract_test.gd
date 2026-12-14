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
	await _test_translated_walls(state)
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


func _test_translated_walls(state: PhysicsDirectSpaceState3D) -> void:
	var wall := _body(Vector3(0, 12, 0))
	(wall.get_child(0).shape as BoxShape3D).size = Vector3(1, 8, 8)
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * 0.6
	var sphere := SphereShape3D.new()
	sphere.radius = 0.3
	var query := PhysicsShapeQueryParameters3D.new()
	var cast := ShapeCast3D.new()
	cast.enabled = false
	root.add_child(cast)
	for x in [0, 256, 1024]:
		wall.position.x = x
		wall.rotation.z = 0.3 if x != 1024 else 0.0
		await physics_frame
		for shape in [box, sphere]:
			var label := "%s at x=%d" % [shape.get_class(), x]
			cast.shape = shape
			cast.transform = wall.transform.translated_local(Vector3.RIGHT * 0.85)
			cast.target_position = Vector3.LEFT * 0.052
			cast.force_shapecast_update()
			_check(cast.is_colliding() and cast.get_collider(0) == wall, label + ": node finds wall")
			query.shape = shape
			query.transform = cast.transform
			query.motion = -wall.basis.x * 0.048
			_check(state.cast_motion(query)[1] == 1.0, label + ": stopping short is clear")
			query.motion = -wall.basis.x * 0.052
			var f := state.cast_motion(query)
			_check(f[0] <= f[1] and absf(f[1] * 0.052 - 0.05) < 0.0002, label + ": first crossing")
			query.transform.origin += query.motion * f[1]
			_check(state.get_rest_info(query).get("rid") == wall.get_rid(), label + ": unsafe pose touches")
	cast.free()
	wall.free()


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
	# The lower cap reaches the rim before the shaft clips the top face.
	query.shape = CapsuleShape3D.new()
	query.transform = Transform3D(Basis(Vector3.BACK, 0.31), Vector3(4.1, 3, -1.185))
	var edge := state.cast_motion(query)
	var cast := ShapeCast3D.new()
	cast.enabled = false
	cast.shape = query.shape
	cast.collision_mask = query.collision_mask
	cast.transform = query.transform
	cast.target_position = cast.basis.inverse() * query.motion
	root.add_child(cast)
	cast.force_shapecast_update()
	_check(cast.is_colliding() and cast.get_collider(0) == terrain, "tilted capsule finds the rim through ShapeCast3D")
	cast.free()
	query.transform.origin += query.motion * edge[1]
	var rest := state.get_rest_info(query)
	_check(rest.get("rid") == terrain.get_rid() and rest.normal.x > 0.45 and rest.normal.y > 0.8,
			"unsafe pose returns the rounded rim normal, not a face contact")
	query.transform.origin = Vector3(2.975, 0.504, -1.185)
	_check(not state.get_rest_info(query).is_empty(), "the capsule starts inside the terrain")
	_check(state.cast_motion(query) == PackedFloat32Array([1.0, 1.0]), "a later triangle of the overlapping mesh is not a new hit")
	var lower := _body(Vector3(2.975, -3.0, -1.185))
	lower.collision_layer = 16
	await physics_frame
	var later := state.cast_motion(query)
	_check(later[1] > 0.49 and later[1] < 0.53, "ignoring overlapping terrain still finds a different obstacle")
	lower.free()
	# The slop-expanded candidate can graze the upper shelf without
	# touching it. A different triangle in this same mesh still blocks.
	var shelves := ConcavePolygonShape3D.new()
	shelves.set_faces(PackedVector3Array([
		Vector3(-2, 1, -2), Vector3(0, 1, -2), Vector3(0, 1, 2),
		Vector3(-3, 0, -3), Vector3(3, 0, -3), Vector3(0, 0, 3)]))
	(terrain.get_child(0) as CollisionShape3D).shape = shelves
	query.shape = BoxShape3D.new()
	query.transform = Transform3D(Basis(), Vector3(0.503, 2, 0))
	_check(absf(state.cast_motion(query)[1] - 0.375) < 0.00001, "rejecting a near miss still finds the lower shelf")
	terrain.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("RESULT: FAIL - ", message)

