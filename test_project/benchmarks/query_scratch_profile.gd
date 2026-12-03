extends Node3D
## Opt-in query-heavy diagnostic; no machine-dependent timing gate.
## Run: godot --headless --path test_project res://benchmarks/query_scratch_profile.tscn

const LAYER := 1024
const BATCH := 192
var _ok := true


func _ready() -> void:
	call_deferred("_run")


func _shape(kind: String) -> Shape3D:
	if kind == "capsule":
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.35
		capsule.height = 1.8
		return capsule
	if kind == "cylinder":
		var cylinder := CylinderShape3D.new()
		cylinder.radius = 0.35
		cylinder.height = 1.8
		return cylinder
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 1.8, 0.7)
	return box


func _box(body: RID, size: Vector3, at: Vector3, owners: Array[Shape3D]) -> void:
	var box := BoxShape3D.new()
	box.size = size
	owners.append(box)
	PhysicsServer3D.body_add_shape(body, box.get_rid(), Transform3D(Basis(), at))


func _run() -> void:
	await get_tree().physics_frame
	var rows := []
	var trace := []
	for terrain in ["box", "tiles", "mesh"]:
		var target := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(target, LAYER)
		var owners: Array[Shape3D] = []
		if terrain == "mesh":
			var mesh := ConcavePolygonShape3D.new()
			mesh.set_faces(PackedVector3Array([Vector3(-5, 0, -5), Vector3(5, 0, -5), Vector3(-5, 0, 5),
				Vector3(5, 0, -5), Vector3(5, 0, 5), Vector3(-5, 0, 5)]))
			owners.append(mesh)
			PhysicsServer3D.body_add_shape(target, mesh.get_rid())
		elif terrain == "tiles":
			for x in [-0.5, 0.5]:
				for z in [-0.5, 0.5]:
					_box(target, Vector3(1, 1, 1), Vector3(x, -0.5, z), owners)
		else:
			_box(target, Vector3(10, 1, 10), Vector3(0, -0.5, 0), owners)
		_box(target, Vector3(0.5, 4, 6), Vector3(-0.9, 1, 0), owners)
		_box(target, Vector3(6, 4, 0.5), Vector3(0, 1, -0.9), owners)
		PhysicsServer3D.body_set_space(target, get_world_3d().space)
		for kind in ["box", "capsule", "cylinder"]:
			var shape := _shape(kind)
			var mover := PhysicsServer3D.body_create()
			PhysicsServer3D.body_set_mode(mover, PhysicsServer3D.BODY_MODE_KINEMATIC)
			PhysicsServer3D.body_set_collision_layer(mover, 0)
			PhysicsServer3D.body_set_collision_mask(mover, LAYER)
			PhysicsServer3D.body_add_shape(mover, shape.get_rid())
			PhysicsServer3D.body_set_space(mover, get_world_3d().space)
			var parameters := PhysicsTestMotionParameters3D.new()
			parameters.motion = Vector3(0.07, -0.2, 0.03)
			parameters.margin = 0.03
			parameters.recovery_as_collision = true
			parameters.max_collisions = 8
			var result := PhysicsTestMotionResult3D.new()
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = shape
			query.collision_mask = LAYER
			query.margin = 0.03
			var timings := {"motion_us": [], "contacts_us": []}
			for batch in 10:
				var started := Time.get_ticks_usec()
				for index in BATCH:
					parameters.from.origin = [Vector3(0, 0.88, 0), Vector3(-0.38, 0.88, -0.38), Vector3(3, 3, 3)][index % 3]
					var hit := PhysicsServer3D.body_test_motion(mover, parameters, result)
					if batch == 0 and index < 3:
						_ok = _ok and hit == (index != 2) and result.get_travel().is_finite()
						trace.append([terrain, kind, hit, result.get_collision_count(),
							result.get_travel().x, result.get_travel().y, result.get_travel().z])
				if batch > 1: timings.motion_us.append(float(Time.get_ticks_usec() - started) / BATCH)
				started = Time.get_ticks_usec()
				for index in BATCH:
					query.transform.origin = [Vector3(0, 0.88, 0), Vector3(-0.38, 0.88, -0.38), Vector3(3, 3, 3)][index % 3]
					var pairs := get_world_3d().direct_space_state.collide_shape(query, 16)
					if batch == 0 and index < 3:
						_ok = _ok and pairs.is_empty() == (index == 2)
						var signature := Vector3.ZERO
						for point in pairs: signature += point
						trace.append([terrain, kind, pairs.size(), signature.x, signature.y, signature.z])
				if batch > 1: timings.contacts_us.append(float(Time.get_ticks_usec() - started) / BATCH)
			rows.append({"terrain": terrain, "shape": kind, "timings": timings})
			PhysicsServer3D.free_rid(mover)
		PhysicsServer3D.free_rid(target)
	print("QUERY_SCRATCH ", JSON.stringify({"ok": _ok, "backend": PhysicsServer3D.get_class(),
		"workers": ProjectSettings.get_setting("physics/box3d/worker_count"), "rows": rows, "trace": trace}))
	if not OS.has_feature("web"): get_tree().quit(0 if _ok else 1)
