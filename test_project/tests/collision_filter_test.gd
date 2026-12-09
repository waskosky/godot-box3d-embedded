extends SceneTree

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check(ProjectSettings.get_setting("physics/3d/physics_engine", "") == "Box3D Physics", "test project requests the Box3D backend")
	_check(ClassDB.class_exists(&"Box3DPhysicsServer3D"), "Box3D extension is loaded")
	_check(PhysicsServer3D.get_class() == &"Box3DPhysicsServer3D", "the active server is Box3D")
	if failures > 0:
		quit(1)
		return

	var accepts_floor: StaticBody3D = _make_floor(Vector3(-4, -0.5, 0), 1, 0)
	var floor_accepts: StaticBody3D = _make_floor(Vector3(0, -0.5, 0), 1, 2)
	_make_floor(Vector3(4, -0.5, 0), 1, 0)

	var body_accepts: RigidBody3D = _make_body(Vector3(-4, 3, 0), 2, 1)
	var accepted_by_floor: RigidBody3D = _make_body(Vector3(0, 3, 0), 2, 0)
	var no_match: RigidBody3D = _make_body(Vector3(4, 3, 0), 2, 0)

	for frame in 240:
		await physics_frame

	_check(body_accepts.global_position.y > -1.0, "body mask accepting the floor creates a collision pair")
	_check(accepted_by_floor.global_position.y > -1.0, "floor mask accepting the body creates a collision pair")
	_check(no_match.global_position.y < -5.0, "objects with no layer/mask match do not collide")

	var query_target: StaticBody3D = _make_floor(Vector3(10, 0, 0), 4, 0)
	await physics_frame
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(10, 3, 0), Vector3(10, -3, 0))
	query.collision_mask = 4
	var hit: Dictionary = root.world_3d.direct_space_state.intersect_ray(query)
	_check(not hit.is_empty(), "direct queries match a target layer regardless of the target mask")
	await _verify_live_filters()

	accepts_floor.queue_free()
	floor_accepts.queue_free()
	query_target.queue_free()
	if failures == 0:
		print("RESULT: PASS - collision filters match Godot semantics")
	else:
		print("RESULT: FAIL - ", failures, " collision filter assertion(s) failed")
	quit(1 if failures > 0 else 0)


func _verify_live_filters() -> void:
	var target := _make_floor(Vector3(20, 0, 0), 0, 0)
	var area := Area3D.new()
	area.position = Vector3(24, 0, 0)
	area.collision_layer = 0
	area.collision_mask = 0
	var area_collision := CollisionShape3D.new()
	area_collision.shape = BoxShape3D.new()
	area.add_child(area_collision)
	root.add_child(area)
	await physics_frame
	# These shapes already exist: a property edit must refilter them in place.
	target.collision_layer = 4
	area.collision_layer = 4
	await physics_frame
	_check(_ray_matches(target, 4, false), "live body layer enables an existing shape")
	_check(_ray_matches(area, 4, true), "live area layer enables an existing sensor")
	target.collision_layer = 8
	area.collision_layer = 8
	await physics_frame
	_check(not _ray_matches(target, 4, false) and _ray_matches(target, 8, false), "live body layer removes the old query category")
	_check(not _ray_matches(area, 4, true) and _ray_matches(area, 8, true), "live area layer removes the old query category")
	var collision := target.get_child(0) as CollisionShape3D
	collision.disabled = true
	target.collision_layer = 16
	collision.disabled = false
	await physics_frame
	_check(_ray_matches(target, 16, false), "disabled attachments retain the next filter")
	# Only the floor accepts this body; changing its mask must create and remove
	# the actual contact pair, independently of query-mask semantics.
	var floor_body := _make_floor(Vector3(28, -0.5, 0), 1, 0)
	floor_body.collision_mask = 2
	var body := _make_body(Vector3(28, 3, 0), 2, 0)
	body.max_contacts_reported = 4
	for frame in 150:
		await physics_frame
	_check(body.position.y > -1.0, "live body mask creates contact pairs")
	body.can_sleep = true
	body.sleeping = true
	await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	_check(state.sleeping and state.get_contact_count() > 0, "refilter fixture starts asleep on a real contact")
	floor_body.collision_mask = 2 | 4
	await physics_frame
	_check(state.sleeping and state.get_contact_count() > 0, "unrelated mask edits keep the supporting contact and sleep state")
	floor_body.collision_mask = 0
	_check(not state.sleeping, "removing the supporting pair wakes its body")
	floor_body.collision_mask = 2
	for frame in 3: await physics_frame
	_check(state.get_contact_count() > 0, "newly allowed stationary shapes regain contact")
	floor_body.collision_mask = 0
	for frame in 120:
		await physics_frame
	_check(body.position.y < -5.0, "live body mask removes contact pairs")
	target.free()
	area.free()
	floor_body.free()
	body.free()


func _ray_matches(target: CollisionObject3D, mask: int, areas: bool) -> bool:
	var query := PhysicsRayQueryParameters3D.create(target.position + Vector3.UP * 3, target.position - Vector3.UP * 3, mask)
	query.collide_with_bodies = not areas
	query.collide_with_areas = areas
	return root.world_3d.direct_space_state.intersect_ray(query).get("collider") == target


func _make_floor(position: Vector3, layer: int, mask: int) -> StaticBody3D:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.position = position
	floor_body.collision_layer = layer
	floor_body.collision_mask = mask
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(3, 1, 3)
	collision_shape.shape = shape
	floor_body.add_child(collision_shape)
	root.add_child(floor_body)
	return floor_body


func _make_body(position: Vector3, layer: int, mask: int) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.position = position
	body.collision_layer = layer
	body.collision_mask = mask
	body.can_sleep = false
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = 0.5
	collision_shape.shape = shape
	body.add_child(collision_shape)
	root.add_child(body)
	return body


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
