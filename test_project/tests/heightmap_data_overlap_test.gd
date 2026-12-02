extends SceneTree

var events: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _settle() -> void:
	for frame in 5:
		await physics_frame


func _run() -> void:
	var terrain := HeightMapShape3D.new()
	terrain.map_width = 3
	terrain.map_depth = 3
	var heights := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, NAN])
	terrain.map_data = heights
	var sensor := Area3D.new()
	var surface := CollisionShape3D.new()
	surface.shape = terrain
	sensor.add_child(surface)
	var body := CharacterBody3D.new()
	body.position = Vector3(-0.5, 0.1, -0.5)
	var collision := CollisionShape3D.new()
	collision.shape = SphereShape3D.new()
	body.add_child(collision)
	sensor.body_entered.connect(func(_b): events.append("enter"))
	sensor.body_exited.connect(func(_b): events.append("exit"))
	root.add_child(sensor)
	root.add_child(body)
	await _settle()
	var entered := events == ["enter"]
	events.clear()
	terrain.map_data = heights.duplicate()
	# The server also accepts double samples, but the geometry stores floats.
	PhysicsServer3D.shape_set_data(terrain.get_rid(), {"width": 3, "depth": 3, "heights": PackedFloat64Array(Array(heights))})
	await _settle()
	var preserved := events.is_empty() and sensor.overlaps_body(body)
	heights.fill(NAN)
	terrain.map_data = heights
	await _settle()
	var removed := events == ["exit"] and not sensor.overlaps_body(body)
	sensor.free()
	body.free()
	if entered and preserved and removed:
		print("RESULT: PASS - equal height samples preserve the overlap; a real hole removes it")
		quit()
	else:
		print("RESULT: FAIL - heightmap overlap entered/preserved/removed: ", [entered, preserved, removed])
		quit(1)
