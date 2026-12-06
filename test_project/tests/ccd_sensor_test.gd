extends SceneTree
## Native overflow coverage also needs an actual Area3D notification regression.

var failures := 0
var enters := 0

func _initialize() -> void:
	call_deferred("_run")

func _shape(owner: CollisionObject3D, radius: float) -> void:
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	collision.shape = sphere
	owner.add_child(collision)

func _run() -> void:
	for mode in ["single", "decoys", "overflow"]:
		var count := 1 if mode == "single" else 12
		var areas: Array[Area3D] = []
		for index in count:
			var area := Area3D.new()
			area.monitorable = false
			area.collision_layer = 2
			area.collision_mask = 1
			area.position = Vector3(-2.0 + 4.0 * index / count, 0.45, 0.45)
			if index == 0 or mode == "overflow": area.position.y = 0; area.position.z = 0
			area.body_entered.connect(func(_body: Node3D): enters += 1)
			_shape(area, 0.05)
			root.add_child(area)
			areas.append(area)
		var body := RigidBody3D.new()
		body.gravity_scale = 0
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.can_sleep = false
		body.continuous_cd = true
		body.position = Vector3(-4, 0, 0)
		body.collision_layer = 1
		body.collision_mask = 2
		_shape(body, 0.5)
		root.add_child(body)
		for tick in 3: await physics_frame
		enters = 0
		body.linear_velocity = Vector3(390, 0, 0)
		for tick in 3: await physics_frame
		var expected := count if mode == "overflow" else 1
		if enters != expected or body.position.x < 4:
			failures += 1
			push_error("CCD sensor %s: expected %d crossings, got %d at %s" % [mode, expected, enters, body.position])
		body.free()
		for area in areas: area.free()
		for tick in 2: await physics_frame
	print("RESULT: ", "PASS" if failures == 0 else "FAIL", " - CCD sensor decoys and overflow deliver Area3D notifications")
	quit(1 if failures else 0)
