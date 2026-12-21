extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _inside_hits()
	await _mesh_hits()
	await _shared_mesh_faces()
	await _layered_mesh_hits()
	await _heightmap_hits()
	if failures == 0:
		print("RESULT: PASS - ray inside/backface flags, input face indices and filtering")
	quit(1 if failures > 0 else 0)


func _inside_hits() -> void:
	var shapes: Array[Shape3D] = [BoxShape3D.new(), SphereShape3D.new(), CapsuleShape3D.new()]
	for shape in shapes:
		var body: StaticBody3D = StaticBody3D.new()
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		root.add_child(body)
		await physics_frame
		await physics_frame
		var state: PhysicsDirectSpaceState3D = root.world_3d.direct_space_state
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3(2, 0, 0))
		query.hit_from_inside = false
		_check(state.intersect_ray(query).is_empty(), "disabled inside hit: %s" % shape.get_class())
		query.hit_from_inside = true
		var hit: Dictionary = state.intersect_ray(query)
		_check(hit.get("collider") == body and hit.get("position") == Vector3.ZERO and hit.get("normal") == Vector3.ZERO,
				"enabled inside hit has origin and zero normal: %s" % shape.get_class())
		_check(hit.get("face_index", -2) == -1, "convex ray hits have no mesh face index")
		if shape is CapsuleShape3D:
			# Both endpoints are outside. The small transverse component crosses the side halfway.
			query = PhysicsRayQueryParameters3D.create(Vector3(0.5 + 1.0 / 1024, 2, 0), Vector3(0.5 - 1.0 / 1024, -2, 0))
			hit = state.intersect_ray(query)
			_check(hit.get("collider") == body and hit.position.distance_to(Vector3(0.5, 0, 0)) < 0.0001
					and hit.normal.distance_to(Vector3.RIGHT) < 0.0001, "nearly axial capsule ray hits the side")
		body.queue_free()
		await process_frame
		await physics_frame


func _mesh_hits() -> void:
	var terrain: StaticBody3D = StaticBody3D.new()
	terrain.position = Vector3(10, 0, 0)
	terrain.rotation.z = 0.3
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.position = Vector3(1, 0.4, -0.25)
	collision.rotation.x = 0.25
	var mesh: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	mesh.set_faces(PackedVector3Array([
		Vector3(5, 0, -1), Vector3(7, 0, -1), Vector3(6, 0, 1),
		Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(0, 0, 1),
	]))
	mesh.backface_collision = true
	collision.shape = mesh
	terrain.add_child(collision)
	root.add_child(terrain)
	await physics_frame
	await physics_frame
	var data: Dictionary = PhysicsServer3D.shape_get_data(mesh.get_rid())
	_check(data.get("backface_collision", false), "mesh shape data preserves the backface setting")
	var transform: Transform3D = terrain.global_transform * collision.transform
	var point: Vector3 = transform.origin
	var normal: Vector3 = transform.basis * Vector3.UP
	var state: PhysicsDirectSpaceState3D = root.world_3d.direct_space_state
	var front: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(point + normal, point - normal)
	front.hit_back_faces = false
	var front_hit: Dictionary = state.intersect_ray(front)
	_check(front_hit.get("face_index", -1) == 1, "front ray reports the original input triangle index")
	_check(front_hit.get("normal", Vector3.ZERO).distance_to(normal) < 0.01, "front ray has the transformed surface normal")
	var back: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(point - normal, point + normal)
	back.hit_back_faces = false
	_check(state.intersect_ray(back).is_empty(), "disabled backface hit is omitted")
	back.hit_back_faces = true
	var hit: Dictionary = state.intersect_ray(back)
	_check(hit.get("collider") == terrain and hit.get("face_index", -1) == 1,
			"backface ray reports the collider and original input triangle index")
	_check(hit.get("position", Vector3.ZERO).distance_to(point) < 0.01 and hit.get("normal", Vector3.ZERO).distance_to(-normal) < 0.01,
			"backface hit has the transformed position and opposes the ray")
	back.exclude = [terrain.get_rid()]
	_check(state.intersect_ray(back).is_empty(), "backface fallback honors exclusions")
	back.exclude = []
	back.collision_mask = 2
	_check(state.intersect_ray(back).is_empty(), "backface fallback honors collision masks")
	back.collision_mask = 1
	back.collide_with_bodies = false
	_check(state.intersect_ray(back).is_empty(), "backface fallback honors the body filter")
	back.collide_with_bodies = true
	var blocker: StaticBody3D = StaticBody3D.new()
	var blocker_collision: CollisionShape3D = CollisionShape3D.new()
	var blocker_shape: SphereShape3D = SphereShape3D.new()
	blocker_shape.radius = 0.1
	blocker_collision.shape = blocker_shape
	blocker.add_child(blocker_collision)
	blocker.position = point - normal * 0.5
	root.add_child(blocker)
	await physics_frame
	_check(state.intersect_ray(back).get("collider") == blocker, "a farther backface cannot replace a closer convex hit")
	blocker.queue_free()
	await process_frame
	mesh.backface_collision = false
	await physics_frame
	_check(state.intersect_ray(back).is_empty(), "the concave resource must also enable backface collision")
	terrain.queue_free()
	await process_frame
	await physics_frame

	# A sensor can be the only backface candidate in a space.
	var area := PhysicsServer3D.area_create()
	var other := PhysicsServer3D.space_create()
	PhysicsServer3D.area_add_shape(area, mesh.get_rid(), transform)
	PhysicsServer3D.area_add_shape(area, mesh.get_rid(), transform)
	PhysicsServer3D.area_set_space(area, root.world_3d.space)
	back.collide_with_areas = true
	mesh.backface_collision = true
	PhysicsServer3D.area_set_shape_disabled(area, 0, true)
	_check(state.intersect_ray(back).get("shape") == 1, "a flag edit enables every live slot sharing the mesh")
	mesh.backface_collision = false
	_check(state.intersect_ray(back).is_empty(), "a shared mesh stops reporting backfaces immediately")
	PhysicsServer3D.area_remove_shape(area, 0)
	mesh.backface_collision = true
	_check(state.intersect_ray(back).get("rid") == area, "re-enabling backfaces updates the remaining mesh sensor")
	PhysicsServer3D.area_set_space(area, other)
	var other_state := PhysicsServer3D.space_get_direct_state(other)
	_check(state.intersect_ray(back).is_empty() and other_state.intersect_ray(back).get("rid") == area,
			"backface queries follow a mesh sensor between spaces")
	PhysicsServer3D.area_set_shape_disabled(area, 0, true)
	_check(other_state.intersect_ray(back).is_empty(), "disabled mesh is not a ray candidate")
	PhysicsServer3D.area_set_shape_disabled(area, 0, false)
	_check(other_state.intersect_ray(back).get("rid") == area, "reactivating the only mesh restores backface hits")
	PhysicsServer3D.free_rid(area)
	PhysicsServer3D.free_rid(other)


func _shared_mesh_faces() -> void:
	# Adjacent triangles share vertices; a discarded degenerate input face must
	# still count in Godot's face indices. Test both shared and baked mesh copies.
	var first: PackedVector3Array = PackedVector3Array([
		Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1),
	])
	var second: PackedVector3Array = PackedVector3Array([
		Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1),
	])
	var mesh: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	mesh.backface_collision = true
	var bodies: Array[StaticBody3D] = []
	var collisions: Array[CollisionShape3D] = []
	for index in range(2):
		var body: StaticBody3D = StaticBody3D.new()
		body.position = Vector3(40 + index * 6, 0, 0)
		body.rotation.z = 0.2
		var collision: CollisionShape3D = CollisionShape3D.new()
		if index == 1:
			collision.position = Vector3(0.25, 0.3, -0.2)
			collision.rotation.x = 0.3
		collision.shape = mesh
		body.add_child(collision)
		root.add_child(body)
		bodies.append(body)
		collisions.append(collision)
	for edit in range(2):
		var faces: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
		faces.append_array(first if edit == 0 else second)
		faces.append_array(second if edit == 0 else first)
		# Duplicate hits still map to the first identical input after reordering.
		faces.append_array(second)
		mesh.set_faces(faces)
		await physics_frame
		await physics_frame
		for index in range(bodies.size()):
			var transform: Transform3D = bodies[index].global_transform * collisions[index].transform
			var point: Vector3 = transform * Vector3(0.5, 0, 0.5)
			var normal: Vector3 = transform.basis * Vector3.UP
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(point + normal, point - normal)
			var hit: Dictionary = root.world_3d.direct_space_state.intersect_ray(query)
			_check(hit.get("collider") == bodies[index] and hit.get("face_index", -1) == (2 if edit == 0 else 1),
					"adjacency preserves input face after degenerate removal, baking and live edits")
			query.from = point - normal
			query.to = point + normal
			hit = root.world_3d.direct_space_state.intersect_ray(query)
			_check(hit.get("face_index", -1) == (2 if edit == 0 else 1), "backface fallback preserves the same input face")
	for body in bodies:
		body.queue_free()
	await process_frame
	await physics_frame


func _layered_mesh_hits() -> void:
	var body := StaticBody3D.new()
	body.position.x = 45
	var mesh := ConcavePolygonShape3D.new()
	mesh.set_faces(PackedVector3Array([
		Vector3(-1,0,-1), Vector3(1,0,-1), Vector3(0,0,1),
		Vector3(-1,2,-1), Vector3(0,2,1), Vector3(1,2,-1)]))
	mesh.backface_collision = true
	var collision := CollisionShape3D.new()
	collision.shape = mesh
	body.add_child(collision)
	root.add_child(body)
	await physics_frame
	await physics_frame
	var state := root.world_3d.direct_space_state
	for up: bool in [true, false]:
		var near_face := 0 if up else 1
		var start := body.position + Vector3.UP * (-1 if up else 3)
		var direction := Vector3.UP if up else Vector3.DOWN
		var q := PhysicsRayQueryParameters3D.create(start, start + direction * 4)
		q.hit_back_faces = false
		_check(state.intersect_ray(q).get("face_index", -1) == 1 - near_face, "front-only layered ray reaches the far front face")
		q.to = start + direction * 3
		var endpoint := state.intersect_ray(q)
		_check(endpoint.get("face_index", -1) == 1 - near_face and endpoint.get("position") == q.to,
				"one-sided ray includes the exact endpoint past a backface")
		q.to = start + direction * 2.999
		_check(state.intersect_ray(q).is_empty(), "one-sided ray does not extend past its endpoint")
		q.hit_back_faces = true
		for length: float in [4.0, 1.0]:
			q.to = start + direction * length
			var hit := state.intersect_ray(q)
			_check(hit.get("face_index", -1) == near_face and hit.get("normal") == -direction
					and hit.get("position") == start + direction, "two-sided layered ray keeps nearest input face and endpoint")
	body.queue_free()
	await process_frame
	await physics_frame


func _heightmap_hits() -> void:
	var terrain: StaticBody3D = StaticBody3D.new()
	terrain.position = Vector3(30, 0, 0)
	var collision: CollisionShape3D = CollisionShape3D.new()
	var heights: HeightMapShape3D = HeightMapShape3D.new()
	heights.map_width = 3
	heights.map_depth = 3
	heights.map_data = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0])
	collision.shape = heights
	terrain.add_child(collision)
	root.add_child(terrain)
	await physics_frame
	await physics_frame
	var state: PhysicsDirectSpaceState3D = root.world_3d.direct_space_state
	var point: Vector3 = terrain.position + Vector3(0.5, 0, 0.25)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(point - Vector3.UP, point + Vector3.UP)
	query.hit_back_faces = true
	var hit: Dictionary = state.intersect_ray(query)
	_check(hit.get("collider") == terrain and hit.get("normal", Vector3.ZERO).distance_to(Vector3.DOWN) < 0.01,
			"heightmap backface hits oppose the ray")
	_check(hit.get("face_index", -2) == -1, "heightmap hits have no concave input face index")
	query.hit_back_faces = false
	_check(state.intersect_ray(query).is_empty(), "heightmap backface hits honor the query flag")
	query.from = point + Vector3.UP
	query.to = point
	_check(state.intersect_ray(query).get("position") == point, "front-only ray includes the heightmap endpoint")
	terrain.queue_free()
	await process_frame
	await physics_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("RESULT: FAIL - ", message)
