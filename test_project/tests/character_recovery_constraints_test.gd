extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _box(size: Vector3) -> CollisionShape3D:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	return collision


func _query(body: CharacterBody3D, from: Transform3D, motion: Vector3 = Vector3.ZERO) -> PhysicsTestMotionResult3D:
	var parameters := PhysicsTestMotionParameters3D.new()
	parameters.from = from
	parameters.motion = motion
	parameters.margin = 0.001
	parameters.max_collisions = 8
	parameters.recovery_as_collision = true
	var result := PhysicsTestMotionResult3D.new()
	PhysicsServer3D.body_test_motion(body.get_rid(), parameters, result)
	return result


func _run() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.position.y = -0.5
	floor_body.add_child(_box(Vector3(8, 1, 8)))
	root.add_child(floor_body)
	var wall := StaticBody3D.new()
	wall.position = Vector3(-0.5, 2, 0)
	wall.add_child(_box(Vector3(1, 4, 8)))
	root.add_child(wall)
	var character := CharacterBody3D.new()
	character.position = Vector3(0.48, 0.48, 0)
	var disabled := _box(Vector3(10, 10, 10))
	disabled.disabled = true
	character.add_child(disabled)
	# Local offset is baked into the live hull and must also apply to the
	# hypothetical query transform. Both attachments share the same resource.
	var collision := _box(Vector3.ONE)
	collision.position.z = 0.25
	character.add_child(collision)
	var second := CollisionShape3D.new()
	second.shape = collision.shape
	second.position.z = -0.75
	character.add_child(second)
	root.add_child(character)
	var left := StaticBody3D.new()
	left.position = Vector3(18.55, 1, 0)
	left.add_child(_box(Vector3(1, 4, 4)))
	root.add_child(left)
	var right := StaticBody3D.new()
	right.position = Vector3(21.45, 1, 0)
	right.add_child(_box(Vector3(1, 4, 4)))
	root.add_child(right)
	var trapped := CharacterBody3D.new()
	trapped.position = Vector3(20, 1, 0)
	trapped.add_child(_box(Vector3(2, 1, 1)))
	root.add_child(trapped)
	var corner := StaticBody3D.new()
	corner.position.x = 40.0
	var faces := PackedVector3Array()
	for part in [{"size": Vector3(8, 1, 8), "offset": Vector3(0, -0.5, 0)}, {"size": Vector3(1, 4, 8), "offset": Vector3(-0.5, 2, 0)}]:
		var mesh := BoxMesh.new()
		mesh.size = part.size
		for vertex in mesh.get_faces():
			faces.append(vertex + part.offset)
	var corner_shape := ConcavePolygonShape3D.new()
	corner_shape.set_faces(faces)
	var corner_collision := CollisionShape3D.new()
	corner_collision.shape = corner_shape
	corner.add_child(corner_collision)
	root.add_child(corner)
	var mesh_character := CharacterBody3D.new()
	mesh_character.position = Vector3(40.48, 0.48, 0)
	mesh_character.add_child(_box(Vector3.ONE))
	root.add_child(mesh_character)
	await physics_frame
	await physics_frame
	var original := character.global_transform
	var result := _query(character, original)
	if result.get_travel().x < 0.018 or result.get_travel().y < 0.018 or result.get_travel().length() > 0.05:
		_fail("floor/wall compound recovery did not satisfy both surfaces: %s" % result.get_travel())
	var floor_found := false
	var wall_found := false
	for index in result.get_collision_count():
		if result.get_collision_local_shape(index) not in [1, 2]:
			_fail("recovery reported a disabled or incorrect local shape")
		floor_found = floor_found or result.get_collider_rid(index) == floor_body.get_rid()
		wall_found = wall_found or result.get_collider_rid(index) == wall.get_rid()
	if not floor_found or not wall_found:
		_fail("compound recovery did not report floor and wall contacts")
	var corner_result := _query(mesh_character, mesh_character.global_transform)
	var corner_floor := false
	var corner_wall := false
	for index in corner_result.get_collision_count():
		corner_floor = corner_floor or corner_result.get_collision_normal(index).dot(Vector3.UP) > 0.99
		corner_wall = corner_wall or corner_result.get_collision_normal(index).dot(Vector3.RIGHT) > 0.99
	if not corner_floor or not corner_wall:
		_fail("one concave collider must preserve distinct floor and wall recovery normals")
	# The same pair produces both normals. Only the face still touching at
	# the end of each move belongs in the recovery report.
	for away: Vector3 in [Vector3.UP, Vector3.RIGHT]:
		var slide := _query(mesh_character, mesh_character.global_transform, away * 0.25)
		var expected := Vector3.RIGHT if away == Vector3.UP else Vector3.UP
		if slide.get_collision_count() != 1 or slide.get_collision_normal().dot(expected) < 0.99:
			_fail("sliding away from one face of a mesh must retain only the other recovery normal")
	for repeat in 20:
		var repeated := _query(character, original)
		if not repeated.get_travel().is_equal_approx(result.get_travel()) or not character.global_transform.is_equal_approx(original):
			_fail("read-only recovery changed the live body or was not repeatable")
	PhysicsServer3D.body_set_collision_priority(left.get_rid(), 5.0)
	if PhysicsServer3D.body_get_collision_priority(left.get_rid()) != 5.0:
		_fail("collision priority was not stored")
	var prefer_left := _query(trapped, trapped.global_transform)
	PhysicsServer3D.body_set_collision_priority(left.get_rid(), 1.0)
	PhysicsServer3D.body_set_collision_priority(right.get_rid(), 5.0)
	var prefer_right := _query(trapped, trapped.global_transform)
	if prefer_left.get_travel().x < 0.02 or prefer_right.get_travel().x > -0.02:
		_fail("higher-priority walls did not receive stronger recovery protection: %s / %s" % [prefer_left.get_travel(), prefer_right.get_travel()])
	if not prefer_left.get_travel().is_finite() or not prefer_right.get_travel().is_finite() or prefer_left.get_travel().length() > 0.11 or prefer_right.get_travel().length() > 0.11:
		_fail("impossible opposing contacts caused unbounded recovery")
	_test_crowded_recovery()
	_test_corner_sweep()
	_test_staggered_sweep()
	if failures == 0:
		print("RESULT: PASS - compound floor/wall recovery, read-only queries and bounded priority-aware opposing contacts")
	quit(1 if failures else 0)


func _test_corner_sweep() -> void:
	var mover := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(mover, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_collision_layer(mover, 0)
	PhysicsServer3D.body_set_collision_mask(mover, 16)
	var capsule := CapsuleShape3D.new()
	PhysicsServer3D.body_add_shape(mover, capsule.get_rid())
	PhysicsServer3D.body_set_space(mover, root.world_3d.space)
	var p := PhysicsTestMotionParameters3D.new()
	p.from.origin = Vector3(0.45, 0.05, 0)
	p.motion = Vector3(0.1, -0.1, 0)
	p.margin = 0.001
	p.max_collisions = 4
	var wall := PackedVector3Array([Vector3(1, -4, -4), Vector3(1, 4, -4), Vector3(1, 0, 4)])
	var floor_faces := PackedVector3Array([Vector3(-4, -1, -4), Vector3(4, -1, -4), Vector3(0, -1, 4)])
	for parts in [[wall, floor_faces], [floor_faces, wall], [wall + floor_faces]]:
		var bodies := []
		var shapes := []
		for faces in parts:
			var mesh := ConcavePolygonShape3D.new()
			mesh.set_faces(faces)
			shapes.append(mesh)
			var target := PhysicsServer3D.body_create()
			PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_collision_layer(target, 16)
			PhysicsServer3D.body_add_shape(target, mesh.get_rid())
			PhysicsServer3D.body_set_space(target, root.world_3d.space)
			bodies.append(target)
		var result := PhysicsTestMotionResult3D.new()
		PhysicsServer3D.body_test_motion(mover, p, result)
		if result.get_collision_count() != 2 or (result.get_collision_normal(0) + result.get_collision_normal(1)).distance_to(Vector3.LEFT + Vector3.UP) > 0.001:
			_fail("a simultaneous capsule sweep must report both faces (body count: %d)" % bodies.size())
		p.max_collisions = 1
		var single := PhysicsTestMotionResult3D.new()
		if not PhysicsServer3D.body_test_motion(mover, p, single) or single.get_collision_count() != 1 or not single.get_travel().is_equal_approx(result.get_travel()) or single.get_collision_normal() != result.get_collision_normal():
			_fail("reporting both faces changed the first hit or travel")
		p.max_collisions = 4
		for target in bodies:
			PhysicsServer3D.free_rid(target)
	PhysicsServer3D.free_rid(mover)


func _test_staggered_sweep() -> void:
	# Each local shape meets only one obstacle. The floor is 0.05 beyond
	# the wall, even when the requested motion is much longer than the gap.
	var target := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(target, 16)
	var wall := BoxShape3D.new()
	wall.size = Vector3(1, 8, 1)
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(8, 1, 1)
	PhysicsServer3D.body_add_shape(target, wall.get_rid(), Transform3D(Basis(), Vector3(1.5, 0, -1)))
	PhysicsServer3D.body_add_shape(target, floor_shape.get_rid(), Transform3D(Basis(), Vector3(0, -1.55, 1)))
	PhysicsServer3D.body_set_space(target, root.world_3d.space)
	var mover := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(mover, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_collision_layer(mover, 0)
	PhysicsServer3D.body_set_collision_mask(mover, 16)
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	for z in [-1, 1]:
		PhysicsServer3D.body_add_shape(mover, sphere.get_rid(), Transform3D(Basis(), Vector3(0, 0, z)))
	PhysicsServer3D.body_set_space(mover, root.world_3d.space)
	var p := PhysicsTestMotionParameters3D.new()
	p.max_collisions = 4
	for length in [1, 64]:
		p.motion = Vector3(length, -length, 0)
		var result := PhysicsTestMotionResult3D.new()
		if not PhysicsServer3D.body_test_motion(mover, p, result) or result.get_collision_count() != 1 or result.get_collision_local_shape() != 0 or result.get_collider_shape() != 0:
			_fail("a later floor was reported at the wall for motion length %d" % length)
	PhysicsServer3D.free_rid(mover)
	PhysicsServer3D.free_rid(target)


func _test_crowded_recovery() -> void:
	var target := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(target, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(80, 0, 0)))
	var tile := BoxShape3D.new()
	for x in range(-4, 5):
		for z in range(-4, 5):
			PhysicsServer3D.body_add_shape(target, tile.get_rid(), Transform3D(Basis(), Vector3(x, -0.5, z)))
	var wall := BoxShape3D.new()
	wall.size = Vector3(1, 3, 12)
	PhysicsServer3D.body_add_shape(target, wall.get_rid(), Transform3D(Basis(), Vector3(-5.48, 1, 0)))
	PhysicsServer3D.body_set_space(target, root.world_3d.space)
	var mover := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(mover, PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_collision_layer(mover, 0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(10, 1, 10)
	PhysicsServer3D.body_add_shape(mover, shape.get_rid())
	PhysicsServer3D.body_set_space(mover, root.world_3d.space)
	var parameters := PhysicsTestMotionParameters3D.new()
	parameters.from.origin = Vector3(80, 0.49, 0)
	parameters.margin = 0.001
	parameters.recovery_as_collision = true
	parameters.max_collisions = 32
	var full := PhysicsTestMotionResult3D.new()
	var initial: Transform3D = PhysicsServer3D.body_get_state(mover, PhysicsServer3D.BODY_STATE_TRANSFORM)
	if not PhysicsServer3D.body_test_motion(mover, parameters, full) or full.get_collision_count() != 32:
		_fail("crowded recovery did not fill the requested contact prefix")
	if full.get_travel().x < 0.015 or full.get_travel().y < 0.01 or full.get_travel().length() > 0.05:
		_fail("crowded recovery dropped a floor/wall constraint: %s" % full.get_travel())
	for limit in [1, 2, 8, 32]:
		parameters.max_collisions = limit
		var result := PhysicsTestMotionResult3D.new()
		if not PhysicsServer3D.body_test_motion(mover, parameters, result) or result.get_collision_count() != limit or not result.get_travel().is_equal_approx(full.get_travel()):
			_fail("crowded report limit changed recovery or lost contacts")
		for index in mini(result.get_collision_count(), full.get_collision_count()):
			if result.get_collider_rid(index) != target or result.get_collision_local_shape(index) != full.get_collision_local_shape(index) or result.get_collider_shape(index) != full.get_collider_shape(index):
				_fail("crowded report prefix changed collider/shape order")
			if not result.get_collision_point(index).is_equal_approx(full.get_collision_point(index)) or not result.get_collision_normal(index).is_equal_approx(full.get_collision_normal(index)) or not is_equal_approx(result.get_collision_depth(index), full.get_collision_depth(index)):
				_fail("crowded report prefix changed point, normal or depth")
	if not PhysicsServer3D.body_test_motion(mover, parameters) or PhysicsServer3D.body_get_state(mover, PhysicsServer3D.BODY_STATE_TRANSFORM) != initial:
		_fail("crowded boolean recovery disagreed or changed the live body")
	parameters.recovery_as_collision = false
	var unreported := PhysicsTestMotionResult3D.new()
	if PhysicsServer3D.body_test_motion(mover, parameters, unreported) or unreported.get_collision_count() != 0 or not unreported.get_travel().is_equal_approx(full.get_travel()):
		_fail("disabling crowded recovery reports must keep every displacement constraint")
	parameters.recovery_as_collision = true
	parameters.exclude_bodies = [target]
	if PhysicsServer3D.body_test_motion(mover, parameters):
		_fail("crowded recovery ignored a per-query exclusion")
	parameters.exclude_bodies = []
	PhysicsServer3D.free_rid(target)
	if PhysicsServer3D.body_test_motion(mover, parameters):
		_fail("crowded query retained a deleted collider")
	PhysicsServer3D.free_rid(mover)


func _fail(message: String) -> void:
	failures += 1
	print("RESULT: FAIL - ", message)
